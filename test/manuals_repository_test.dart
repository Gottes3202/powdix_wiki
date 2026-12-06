import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:powdix_wiki/models/guide_document.dart';
import 'package:powdix_wiki/services/manuals_repository.dart';

/// Content of the PDF inside the test archive; the bytes themselves do not
/// matter, only that they are read back unchanged.
final List<int> _pdfBytes = utf8.encode('%PDF-1.4 test manual');

String _sha256(List<int> bytes) => sha256.convert(bytes).toString();

/// A checksum that can never match, for the "corrupted file" cases.
final String _zeros = ''.padRight(64, '0');

/// Packs [files] (entry name -> content) into a zip.
List<int> _zip(Map<String, List<int>> files) {
  final Archive archive = Archive();
  files.forEach((String name, List<int> bytes) {
    archive.addFile(ArchiveFile.bytes(name, bytes));
  });
  return ZipEncoder().encode(archive);
}

/// Archive with one group and one document.
///
/// [path] is the path declared by the manifest and written into the zip, so a
/// test can pass a path that tries to escape the target directory.
/// [declaredSha256] lets a test put a wrong checksum into the manifest.
/// [withManifest] drops `manifest.json` to simulate a foreign zip.
List<int> _archiveBytes({
  int setVersion = 2,
  String path = 'manuals/diffractometer-powdix/manual.pdf',
  String? declaredSha256,
  bool withManifest = true,
  Map<String, List<int>> extraFiles = const <String, List<int>>{},
}) {
  final String sha = declaredSha256 ?? _sha256(_pdfBytes);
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
        'sha256': sha,
      },
    ],
  };

  return _zip(<String, List<int>>{
    if (withManifest) 'manifest.json': utf8.encode(jsonEncode(manifest)),
    path: _pdfBytes,
    ...extraFiles,
  });
}

void main() {
  late Directory root;
  late ManualsRepository repository;

  setUp(() {
    root = Directory.systemTemp.createTempSync('powdix_manuals_test_');
    repository = ManualsRepository(root: root);
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('installs an archive and exposes the installed file', () async {
    await repository.installFromBytes(
      Uint8List.fromList(_archiveBytes(setVersion: 2)),
      expectedArchiveSha256: _sha256(_archiveBytes(setVersion: 2)),
    );

    expect(repository.hasManuals, isTrue);
    expect(repository.setVersion, 2);
    expect(repository.catalog.documentCount, 1);
    expect(repository.error, isNull);

    final GuideDocument document = repository.catalog.documents.single;
    expect(repository.isInstalled(document), isTrue);
    expect(repository.manualFile(document)?.readAsBytesSync(), _pdfBytes);
  });

  test('reads the installed set back from disk', () async {
    await repository.installFromBytes(Uint8List.fromList(_archiveBytes()));

    final ManualsRepository reopened = ManualsRepository(root: root);
    await reopened.load();

    expect(reopened.hasManuals, isTrue);
    final GuideDocument document = reopened.catalog.documents.single;
    expect(reopened.isInstalled(document), isTrue);
  });

  test('reports an empty device without an error', () async {
    await repository.load();

    expect(repository.hasManuals, isFalse);
    expect(repository.catalog.documentCount, 0);
    expect(repository.error, isNull);
  });

  test('ensureLoaded reads the catalogue only once', () async {
    int notifications = 0;
    repository.addListener(() => notifications++);

    await repository.ensureLoaded();
    final int afterFirst = notifications;
    await repository.ensureLoaded();

    expect(notifications, afterFirst);
  });

  test('rejects an archive without manifest.json', () async {
    await expectLater(
      repository.installFromBytes(
        Uint8List.fromList(_archiveBytes(withManifest: false)),
      ),
      throwsA(isA<ManualsException>()),
    );

    expect(repository.hasManuals, isFalse);
    expect(Directory(p.join(root.path, 'current')).existsSync(), isFalse);
    expect(Directory(p.join(root.path, 'incoming')).existsSync(), isFalse);
  });

  test('rejects a corrupt document', () async {
    await expectLater(
      repository.installFromBytes(
        Uint8List.fromList(_archiveBytes(declaredSha256: _zeros)),
      ),
      throwsA(isA<ManualsException>()),
    );

    expect(repository.hasManuals, isFalse);
  });

  test('rejects a truncated download by its archive checksum', () async {
    await expectLater(
      repository.installFromBytes(
        Uint8List.fromList(_archiveBytes()),
        expectedArchiveSha256: ''.padRight(64, 'f'),
      ),
      throwsA(isA<ManualsException>()),
    );

    expect(repository.hasManuals, isFalse);
  });

  test('refuses a path that escapes the target directory', () async {
    await expectLater(
      repository.installFromBytes(
        Uint8List.fromList(_archiveBytes(path: '../evil.pdf')),
      ),
      throwsA(isA<ManualsException>()),
    );

    expect(File(p.join(root.path, 'evil.pdf')).existsSync(), isFalse);
    expect(repository.hasManuals, isFalse);
  });

  test('keeps the installed set when a new archive is broken', () async {
    await repository.installFromBytes(
      Uint8List.fromList(_archiveBytes(setVersion: 2)),
    );
    expect(repository.setVersion, 2);

    await expectLater(
      repository.installFromBytes(
        Uint8List.fromList(_archiveBytes(setVersion: 3, declaredSha256: _zeros)),
      ),
      throwsA(isA<ManualsException>()),
    );

    expect(repository.setVersion, 2);
    final GuideDocument document = repository.catalog.documents.single;
    expect(repository.manualFile(document)?.readAsBytesSync(), _pdfBytes);
  });

  test('clear removes the installed set', () async {
    await repository.installFromBytes(Uint8List.fromList(_archiveBytes()));
    await repository.clear();

    expect(repository.hasManuals, isFalse);
    expect(Directory(p.join(root.path, 'current')).existsSync(), isFalse);
  });
}
