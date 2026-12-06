import 'package:material_ui/material_ui.dart';

/// Content of `latest.json`: which manuals set is current and where to get it.
///
/// The file is small (a few hundred bytes) and lies next to the archive, so the
/// app can ask "is a newer set published?" without downloading tens of
/// megabytes first. Parsing is strict, like in `ManualsCatalog`: an unexpected
/// answer from the network must never turn into a broken local set.
@immutable
class LatestManifest {
  const LatestManifest({
    required this.setVersion,
    required this.archiveUrl,
    required this.archiveSha256,
    this.archiveSizeBytes = 0,
    this.manifestUrl,
    this.createdAt,
  });

  /// Version of the manifest format this app understands.
  static const int schema = 1;

  /// Version of the published manuals set.
  final int setVersion;

  /// Direct link to the zip archive.
  ///
  /// Must return the bytes themselves, not an HTML page: the same address is
  /// used by `HttpClient`, which cannot open a download page.
  final Uri archiveUrl;

  /// SHA-256 of the whole archive, checked before unpacking.
  final String archiveSha256;

  /// Size of the archive in bytes, 0 when the publisher did not state it.
  final int archiveSizeBytes;

  /// Link to `manifest.json`, kept for diagnostics; the app reads the manifest
  /// from the archive itself.
  final Uri? manifestUrl;

  /// When the set was built.
  final DateTime? createdAt;

  /// Parses a decoded `latest.json`.
  ///
  /// Throws [FormatException] on anything unexpected, including an `http://`
  /// link: the manuals are always fetched over HTTPS.
  factory LatestManifest.fromJson(Map<String, Object?> json) {
    final Object? schemaValue = json['schema'];
    if (schemaValue != null && schemaValue != schema) {
      throw FormatException(
        'Неподдерживаемый формат latest.json: $schemaValue (ожидается $schema).',
      );
    }

    final Object? setVersion = json['manualsSetVersion'];
    if (setVersion is! int || setVersion < 1) {
      throw const FormatException(
        'latest.json без корректного "manualsSetVersion".',
      );
    }

    final Uri? archiveUrl = _url(json['archiveUrl']);
    if (archiveUrl == null) {
      throw const FormatException('latest.json без ссылки "archiveUrl".');
    }

    final Object? archiveSha256 = json['archiveSha256'];
    if (archiveSha256 is! String || !_isSha256(archiveSha256)) {
      throw const FormatException(
        'latest.json без корректной контрольной суммы "archiveSha256".',
      );
    }

    final Object? archiveSizeBytes = json['archiveSizeBytes'];
    final Object? createdAt = json['createdAt'];

    return LatestManifest(
      setVersion: setVersion,
      archiveUrl: archiveUrl,
      archiveSha256: archiveSha256.toLowerCase(),
      archiveSizeBytes: archiveSizeBytes is int && archiveSizeBytes > 0
          ? archiveSizeBytes
          : 0,
      manifestUrl: _url(json['manifestUrl']),
      createdAt: createdAt is String ? DateTime.tryParse(createdAt) : null,
    );
  }

  /// HTTPS URL from [value], or null when it is missing or not usable.
  static Uri? _url(Object? value) {
    if (value is! String || value.trim().isEmpty) return null;

    final Uri? uri = Uri.tryParse(value.trim());
    if (uri == null || uri.host.isEmpty) return null;
    if (uri.scheme != 'https' && uri.scheme != 'http') return null;

    return uri;
  }

  static bool _isSha256(String value) =>
      RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(value);
}
