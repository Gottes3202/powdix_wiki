import 'package:flutter_test/flutter_test.dart';
import 'package:powdix_wiki/models/latest_manifest.dart';

/// SHA-256 of the archive in the tests below; the value itself does not matter,
/// only its shape.
const String _sha =
    'ccb4cef6cc3377b3972723e28bff4744540e2b173e4a415f931d1103257ae8c6';

Map<String, Object?> _validJson() => <String, Object?>{
  'schema': 1,
  'manualsSetVersion': 3,
  'createdAt': '2026-12-06T10:54:33Z',
  'manifestUrl': 'https://example.com/manuals/manifest.json',
  'archiveUrl': 'https://example.com/manuals/powdix-manuals-3.zip',
  'archiveSha256': _sha,
  'archiveSizeBytes': 49783384,
};

void main() {
  test('читает latest.json', () {
    final LatestManifest latest = LatestManifest.fromJson(_validJson());

    expect(latest.setVersion, 3);
    expect(
      latest.archiveUrl.toString(),
      'https://example.com/manuals/powdix-manuals-3.zip',
    );
    expect(latest.archiveSha256, _sha);
    expect(latest.archiveSizeBytes, 49783384);
    expect(
      latest.manifestUrl.toString(),
      'https://example.com/manuals/manifest.json',
    );
    expect(latest.createdAt, DateTime.utc(2026, 12, 6, 10, 54, 33));
  });

  test('без размера и дополнительных ссылок файл остаётся годным', () {
    final Map<String, Object?> json = _validJson()
      ..remove('archiveSizeBytes')
      ..remove('manifestUrl')
      ..remove('createdAt');

    final LatestManifest latest = LatestManifest.fromJson(json);

    expect(latest.archiveSizeBytes, 0);
    expect(latest.manifestUrl, isNull);
    expect(latest.createdAt, isNull);
  });

  test('отклоняет неизвестный формат', () {
    final Map<String, Object?> json = _validJson()..['schema'] = 2;

    expect(
      () => LatestManifest.fromJson(json),
      throwsA(isA<FormatException>()),
    );
  });

  test('отклоняет файл без версии набора', () {
    for (final Object? version in <Object?>[null, 0, '3', 3.5]) {
      final Map<String, Object?> json = _validJson()
        ..['manualsSetVersion'] = version;

      expect(
        () => LatestManifest.fromJson(json),
        throwsA(isA<FormatException>()),
        reason: 'версия $version',
      );
    }
  });

  test('отклоняет ссылку на архив, если это не URL', () {
    for (final Object? url in <Object?>[
      null,
      '',
      'manuals-3.zip',
      'ftp://example.com/manuals-3.zip',
      42,
    ]) {
      final Map<String, Object?> json = _validJson()..['archiveUrl'] = url;

      expect(
        () => LatestManifest.fromJson(json),
        throwsA(isA<FormatException>()),
        reason: 'ссылка $url',
      );
    }
  });

  test('отклоняет файл без корректной контрольной суммы', () {
    for (final Object? sha in <Object?>[
      null,
      '',
      'abc',
      _sha.substring(1),
      42,
    ]) {
      final Map<String, Object?> json = _validJson()..['archiveSha256'] = sha;

      expect(
        () => LatestManifest.fromJson(json),
        throwsA(isA<FormatException>()),
        reason: 'сумма $sha',
      );
    }
  });
}
