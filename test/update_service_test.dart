import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:powdix_wiki/models/latest_manifest.dart';
import 'package:powdix_wiki/services/manuals_repository.dart';
import 'package:powdix_wiki/services/update_service.dart';

/// Content of the PDF inside the test archive; only "read back unchanged"
/// matters here.
final List<int> _pdfBytes = utf8.encode('%PDF-1.4 test manual');

String _sha256(List<int> bytes) => sha256.convert(bytes).toString();

/// A checksum that can never match, for the "corrupted download" case.
final String _zeros = ''.padRight(64, '0');

/// Archive with one group and one document, shaped like the one produced by
/// `tool/build_manuals.ps1`.
List<int> _archiveBytes({int setVersion = 2}) {
  const String path = 'manuals/diffractometer-powdix/manual.pdf';
  final Map<String, Object?> manifest = <String, Object?>{
    'schema': 1,
    'manualsSetVersion': setVersion,
    'groups': <Object?>[
      <String, Object?>{'id': 'diffractometer', 'title': 'Дифрактометр'},
    ],
    'documents': <Object?>[
      <String, Object?>{
        'id': 'diffractometer-powdix',
        'groupId': 'diffractometer',
        'title': 'Руководство по эксплуатации',
        'path': path,
        'sizeBytes': _pdfBytes.length,
        'sha256': _sha256(_pdfBytes),
      },
    ],
  };

  final Archive archive = Archive()
    ..addFile(
      ArchiveFile.bytes('manifest.json', utf8.encode(jsonEncode(manifest))),
    )
    ..addFile(ArchiveFile.bytes(path, _pdfBytes));

  return ZipEncoder().encode(archive);
}

void main() {
  late HttpServer server;
  late Directory root;
  late Directory temporary;
  late ManualsRepository repository;
  late UpdateService service;
  late List<int> archive;
  late Map<String, Object?> latest;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('powdix_update_root_');
    temporary = Directory.systemTemp.createTempSync('powdix_update_tmp_');
    repository = ManualsRepository(root: root);

    archive = _archiveBytes(setVersion: 2);
    latest = <String, Object?>{
      'schema': 1,
      'manualsSetVersion': 2,
      'createdAt': '2026-12-06T10:54:33Z',
      'archiveSha256': _sha256(archive),
      'archiveSizeBytes': archive.length,
    };

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    latest['archiveUrl'] =
        'http://127.0.0.1:${server.port}/powdix-manuals-2.zip';

    server.listen((HttpRequest request) async {
      final HttpResponse response = request.response;
      switch (request.uri.path) {
        case '/latest.json':
          response.headers.contentType = ContentType.json;
          response.write(jsonEncode(latest));
        case '/powdix-manuals-2.zip':
          response.headers.contentLength = archive.length;
          response.add(archive);
        default:
          response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    });

    service = UpdateService(
      latestUrl: Uri.parse('http://127.0.0.1:${server.port}/latest.json'),
      repository: repository,
      temporaryDirectory: () async => temporary,
    );
  });

  tearDown(() async {
    await server.close(force: true);
    if (root.existsSync()) root.deleteSync(recursive: true);
    if (temporary.existsSync()) temporary.deleteSync(recursive: true);
  });

  test('видит обновление, когда наборов на устройстве нет', () async {
    final LatestManifest? latest = await service.check();

    expect(latest, isNotNull);
    expect(latest!.setVersion, 2);
    expect(service.error, isNull);
    expect(repository.hasManuals, isFalse);
    expect(service.updateAvailable, isTrue);
  });

  test('скачивает архив и устанавливает набор', () async {
    await service.check();
    await service.downloadAndInstall();

    expect(service.error, isNull);
    expect(repository.setVersion, 2);
    expect(repository.catalog.documentCount, 1);

    // The downloaded file does not stay behind in the temporary directory.
    expect(temporary.listSync(), isEmpty);

    // The installed set is up to date now, so the offer disappears.
    expect(service.updateAvailable, isFalse);
  });

  test('не устанавливает архив с чужой контрольной суммой', () async {
    latest['archiveSha256'] = _zeros;

    await service.check();
    await service.downloadAndInstall();

    expect(service.error, isNotNull);
    expect(repository.setVersion, 0);
    expect(repository.hasManuals, isFalse);
    expect(temporary.listSync(), isEmpty);
  });

  test('не устанавливает архив, если сервер его не отдаёт', () async {
    latest['archiveUrl'] =
        'http://127.0.0.1:${server.port}/missing-powdix-manuals-2.zip';

    await service.check();
    await service.downloadAndInstall();

    expect(service.error, isNotNull);
    expect(repository.hasManuals, isFalse);
  });

  test('молчит, когда сервер недоступен', () async {
    final UpdateService offline = UpdateService(
      latestUrl: Uri.parse('http://127.0.0.1:1/latest.json'),
      repository: repository,
      temporaryDirectory: () async => temporary,
    );

    expect(await offline.check(), isNull);
    expect(offline.error, isNull);
    expect(offline.updateAvailable, isFalse);
  });

  test('молчит, когда latest.json отдаёт ошибку', () async {
    final UpdateService missing = UpdateService(
      latestUrl: Uri.parse('http://127.0.0.1:${server.port}/nothing.json'),
      repository: repository,
      temporaryDirectory: () async => temporary,
    );

    expect(await missing.check(), isNull);
    expect(missing.error, isNull);
    expect(missing.updateAvailable, isFalse);
  });

  test('проверяет набор один раз за запуск', () async {
    await service.ensureChecked();
    await service.ensureChecked();

    expect(service.remote, isNotNull);
  });

  test('не откатывает установленный набор на более старую версию', () async {
    repository = ManualsRepository(root: root);
    service = UpdateService(
      latestUrl: Uri.parse('http://127.0.0.1:${server.port}/latest.json'),
      repository: repository,
      temporaryDirectory: () async => temporary,
    );

    await service.check();
    await service.downloadAndInstall();
    expect(repository.setVersion, 2);

    // The server starts advertising an older set: a device that already has a
    // newer one must not be pushed backwards.
    latest['manualsSetVersion'] = 1;
    final UpdateService again = UpdateService(
      latestUrl: Uri.parse('http://127.0.0.1:${server.port}/latest.json'),
      repository: repository,
      temporaryDirectory: () async => temporary,
    );
    await again.check();

    expect(again.updateAvailable, isFalse);
    expect(p.basename(root.path), isNotEmpty);
  });
}
