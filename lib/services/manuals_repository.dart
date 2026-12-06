import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/guide_document.dart';
import '../models/manuals_catalog.dart';

/// Problem while installing or reading the manuals.
///
/// The message is ready to be shown to the user, so screens can pass it to a
/// `SnackBar` as is.
class ManualsException implements Exception {
  const ManualsException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Local storage of the manuals and the only place that touches their files.
///
/// Layout below the app support directory:
///
/// ```text
/// manuals/
///   current/    installed set: manifest.json + manuals/<id>/manual.pdf
///   incoming/   archive being unpacked and verified
///   previous/   previous set, kept until the new one is in place
/// ```
///
/// Installation is all or nothing: the archive is unpacked into `incoming`,
/// every file is checked against the SHA-256 from the manifest, and only then
/// `incoming` replaces `current`. A broken download or an interrupted unpack
/// therefore never leaves the client without manuals.
class ManualsRepository extends ChangeNotifier {
  ManualsRepository({Directory? root}) : _rootOverride = root;

  /// Repository used by the screens.
  static final ManualsRepository instance = ManualsRepository();

  final Directory? _rootOverride;

  ManualsCatalog _catalog = ManualsCatalog.empty;
  Set<String> _installedIds = <String>{};
  Directory? _root;
  String? _currentPath;
  bool _isLoading = false;
  bool _isInstalling = false;
  bool _hasLoadedOnce = false;
  String _status = '';
  String? _error;

  /// Maximum number of entries in an archive; protects against zip bombs.
  static const int _maxEntries = 2000;

  /// Maximum total size after unpacking.
  static const int _maxUncompressedBytes = 1024 * 1024 * 1024;

  /// Installed manuals, or [ManualsCatalog.empty] when nothing is installed.
  ManualsCatalog get catalog => _catalog;

  /// Whether a read or an install is running right now.
  bool get isBusy => _isLoading || _isInstalling;

  /// Whether the installed catalogue is being read.
  bool get isLoading => _isLoading;

  /// Whether an archive is being unpacked.
  bool get isInstalling => _isInstalling;

  /// Human readable stage of the current operation, empty when idle.
  String get status => _status;

  /// Last problem, cleared by the next successful operation.
  String? get error => _error;

  /// Whether manuals have been installed.
  bool get hasManuals => !_catalog.isEmpty;

  /// Version of the installed set, 0 when nothing is installed.
  int get setVersion => _catalog.setVersion;

  /// Whether the PDF of [document] is present on the device.
  bool isInstalled(GuideDocument document) =>
      _installedIds.contains(document.id);

  /// Local PDF of [document], or null when it is not installed.
  File? manualFile(GuideDocument document) =>
      isInstalled(document) ? _fileFor(document.path) : null;

  /// Local preview image of [document]; the file may be missing.
  File? previewFile(GuideDocument document) => _fileFor(document.imagePath);

  /// Reads the installed catalogue from disk.
  ///
  /// Safe to call on every screen build: a second call while the first one is
  /// still running does nothing.
  Future<void> load() async {
    if (_isLoading) return;

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final Directory root = await _ensureRoot();
      await _deleteQuietly(Directory(p.join(root.path, 'incoming')));

      final File manifest =
          File(p.join(root.path, 'current', 'manifest.json'));

      _catalog = await manifest.exists()
          ? ManualsCatalog.fromJson(
              _decodeManifest(await manifest.readAsString()),
            )
          : ManualsCatalog.empty;
      await _refreshInstalledFiles();
      _hasLoadedOnce = true;
    } on Object catch (error) {
      _catalog = ManualsCatalog.empty;
      _installedIds = <String>{};
      _error = _describe(error, 'Не удалось прочитать руководства');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Reads the installed catalogue, but only once per run of the app.
  ///
  /// This is what screens call: opening the section again must not re-read the
  /// manifest from disk. A failed read is not remembered, so the next call
  /// retries instead of leaving the section empty forever.
  Future<void> ensureLoaded() async {
    if (_hasLoadedOnce || _isLoading) return;
    await load();
  }

  /// Installs the manuals set from a zip [archive].
  ///
  /// [expectedArchiveSha256], when given, is checked before unpacking: it comes
  /// from `latest.json`, so a truncated download is rejected early.
  Future<void> installFromZipFile(
    File archive, {
    String? expectedArchiveSha256,
  }) async {
    if (_isInstalling) {
      throw const ManualsException('Загрузка руководств уже выполняется.');
    }

    _isInstalling = true;
    _error = null;
    _status = 'Проверка архива…';
    notifyListeners();

    final Directory root = await _ensureRoot();
    final Directory incoming = Directory(p.join(root.path, 'incoming'));
    final Directory current = Directory(p.join(root.path, 'current'));
    final Directory previous = Directory(p.join(root.path, 'previous'));

    try {
      if (!await archive.exists()) {
        throw ManualsException('Файл архива не найден: ${archive.path}');
      }

      final String? expected = expectedArchiveSha256?.toLowerCase();
      if (expected != null && expected.isNotEmpty) {
        if (await _sha256OfFile(archive) != expected) {
          throw const ManualsException(
            'Контрольная сумма архива не совпала: файл скачан не полностью.',
          );
        }
      }

      _status = 'Распаковка архива…';
      notifyListeners();

      await _deleteQuietly(incoming);
      await incoming.create(recursive: true);
      await _unpack(archive, incoming);

      _status = 'Проверка файлов…';
      notifyListeners();

      final File manifest = File(p.join(incoming.path, 'manifest.json'));
      if (!await manifest.exists()) {
        throw const ManualsException(
          'В архиве нет manifest.json в корне — это не архив руководств.',
        );
      }

      final ManualsCatalog catalog =
          ManualsCatalog.fromJson(_decodeManifest(await manifest.readAsString()));
      if (catalog.isEmpty) {
        throw const ManualsException('В манифесте нет ни одного руководства.');
      }

      for (final GuideDocument document in catalog.documents) {
        final File file = _child(incoming, document.path);
        if (!await file.exists()) {
          throw ManualsException(
            'В архиве нет файла ${document.path} '
            '(«${document.title}»).',
          );
        }
        if (document.sha256.isEmpty) continue;

        final String actual = await _sha256OfFile(file);
        if (actual != document.sha256.toLowerCase()) {
          throw ManualsException(
            'Файл ${document.path} повреждён: контрольная сумма не совпала.',
          );
        }
      }

      _status = 'Сохранение на устройство…';
      notifyListeners();

      await _replace(
        current: current,
        incoming: incoming,
        previous: previous,
      );

      _catalog = catalog;
      await _refreshInstalledFiles();
      _status = '';
      _error = null;
    } on Object catch (error) {
      await _deleteQuietly(incoming);
      _status = '';
      _error = _describe(error, 'Не удалось загрузить руководства');
      rethrow;
    } finally {
      _isInstalling = false;
      notifyListeners();
    }
  }

  /// Installs the manuals set from [bytes] of a zip archive.
  ///
  /// Used when the platform hands over a picked file as bytes instead of a
  /// path; the bytes are written to a temporary file first so that unpacking
  /// still works on a file instead of keeping everything in memory.
  Future<void> installFromBytes(
    Uint8List bytes, {
    String? expectedArchiveSha256,
  }) async {
    final Directory temp = await Directory.systemTemp.createTemp('powdix_zip_');
    try {
      final File archive = File(p.join(temp.path, 'manuals.zip'));
      await archive.writeAsBytes(bytes, flush: true);
      await installFromZipFile(
        archive,
        expectedArchiveSha256: expectedArchiveSha256,
      );
    } finally {
      await _deleteQuietly(temp);
    }
  }

  /// Removes the installed manuals from the device.
  Future<void> clear() async {
    final Directory root = await _ensureRoot();
    await _deleteQuietly(Directory(p.join(root.path, 'current')));
    await _deleteQuietly(Directory(p.join(root.path, 'previous')));
    _catalog = ManualsCatalog.empty;
    _installedIds = <String>{};
    _error = null;
    notifyListeners();
  }

  /// Resolves the storage root and remembers the path of the active set.
  Future<Directory> _ensureRoot() async {
    final Directory? cached = _root;
    if (cached != null) return cached;

    final Directory? override = _rootOverride;
    final Directory root = override ??
        Directory(
          p.join((await getApplicationSupportDirectory()).path, 'manuals'),
        );
    await root.create(recursive: true);

    _root = root;
    _currentPath = p.join(root.path, 'current');
    return root;
  }

  /// Recomputes which documents actually have a file on disk.
  Future<void> _refreshInstalledFiles() async {
    final Set<String> installed = <String>{};
    for (final GuideDocument document in _catalog.documents) {
      final File? file = _fileFor(document.path);
      if (file != null && await file.exists()) installed.add(document.id);
    }
    _installedIds = installed;
  }

  /// File inside the installed set for an archive-relative [path].
  File? _fileFor(String? path) {
    final String? current = _currentPath;
    if (current == null || path == null || path.isEmpty) return null;

    try {
      return File(p.joinAll(<String>[current, ..._splitRelative(path)]));
    } on ManualsException {
      return null;
    }
  }

  /// File inside [directory] for an archive-relative [path].
  static File _child(Directory directory, String? path) {
    if (path == null || path.isEmpty) {
      throw const ManualsException('В манифесте не указан путь к файлу.');
    }
    return File(p.joinAll(<String>[directory.path, ..._splitRelative(path)]));
  }

  /// Unpacks [archive] into [target], refusing anything that escapes [target].
  static Future<void> _unpack(File archive, Directory target) async {
    final InputFileStream input = InputFileStream(archive.path);
    try {
      final Archive zip;
      try {
        zip = ZipDecoder().decodeStream(input);
      } on Object catch (error) {
        throw ManualsException('Не удалось прочитать архив: $error');
      }

      int entries = 0;
      int totalBytes = 0;

      for (final ArchiveFile entry in zip) {
        if (!entry.isFile) continue;
        // A link inside an archive can point anywhere on the device; such
        // entries are never followed.
        if (entry.isSymbolicLink) continue;
        if (_isJunk(entry.name)) continue;

        if (++entries > _maxEntries) {
          throw const ManualsException('В архиве слишком много файлов.');
        }

        totalBytes += entry.size;
        if (totalBytes > _maxUncompressedBytes) {
          throw const ManualsException('Архив слишком большой после распаковки.');
        }

        final Uint8List? bytes = entry.readBytes();
        if (bytes == null) {
          throw ManualsException('Не удалось прочитать ${entry.name} из архива.');
        }

        final File output = File(
          p.joinAll(<String>[target.path, ..._splitRelative(entry.name)]),
        );
        await output.parent.create(recursive: true);
        await output.writeAsBytes(bytes, flush: true);
      }
    } finally {
      input.closeSync();
    }
  }

  /// Puts [incoming] in place of [current], keeping the old set until the new
  /// one is in place.
  static Future<void> _replace({
    required Directory current,
    required Directory incoming,
    required Directory previous,
  }) async {
    await _deleteQuietly(previous);
    final bool hadCurrent = await current.exists();
    if (hadCurrent) await current.rename(previous.path);

    try {
      await incoming.rename(current.path);
    } on Object {
      // Roll back so that the client keeps the manuals that worked.
      if (hadCurrent && await previous.exists()) {
        await previous.rename(current.path);
      }
      rethrow;
    }

    await _deleteQuietly(previous);
  }

  /// Splits an archive path, rejecting absolute paths, `..` and drive letters.
  static List<String> _splitRelative(String rawPath) {
    final String normalized = rawPath.replaceAll('\\', '/');
    if (normalized.startsWith('/') || normalized.contains(':')) {
      throw ManualsException('Недопустимый путь в архиве: $rawPath');
    }

    final List<String> parts = normalized
        .split('/')
        .where((String part) => part.isNotEmpty && part != '.')
        .toList(growable: false);

    if (parts.isEmpty) {
      throw ManualsException('Недопустимый путь в архиве: $rawPath');
    }
    if (parts.contains('..')) {
      throw ManualsException('Недопустимый путь в архиве: $rawPath');
    }

    return parts;
  }

  /// Service files of archivers that must never reach the device.
  static bool _isJunk(String name) {
    final String normalized = name.replaceAll('\\', '/');
    return normalized.startsWith('__MACOSX/') ||
        normalized == '.DS_Store' ||
        normalized.endsWith('/.DS_Store') ||
        normalized == 'Thumbs.db' ||
        normalized.endsWith('/Thumbs.db');
  }

  /// SHA-256 of [file] as lowercase hex, read in chunks.
  static Future<String> _sha256OfFile(File file) async {
    final _DigestSink output = _DigestSink();
    final ByteConversionSink input = sha256.startChunkedConversion(output);

    await for (final List<int> chunk in file.openRead()) {
      input.add(chunk);
    }
    input.close();

    return output.value.toString();
  }

  /// Decodes `manifest.json` into a map.
  static Map<String, Object?> _decodeManifest(String source) {
    final Object? decoded = jsonDecode(source);
    if (decoded is! Map) {
      throw const ManualsException(
        'manifest.json повреждён: ожидался JSON-объект.',
      );
    }
    return Map<String, Object?>.from(decoded);
  }

  /// Message for the user, prefixed with what was being done.
  static String _describe(Object error, String prefix) {
    if (error is ManualsException) return error.message;
    if (error is FormatException) return '$prefix: ${error.message}';
    return '$prefix: $error';
  }

  static Future<void> _deleteQuietly(Directory directory) async {
    try {
      if (await directory.exists()) await directory.delete(recursive: true);
    } on FileSystemException {
      // Leftovers of an interrupted run are removed on the next attempt.
    }
  }
}

/// Collects the digest of a chunked [sha256] conversion.
class _DigestSink implements Sink<Digest> {
  Digest? _value;

  /// Digest of everything that was added to the sink.
  Digest get value {
    final Digest? digest = _value;
    if (digest == null) {
      throw const ManualsException('Не удалось вычислить контрольную сумму.');
    }
    return digest;
  }

  @override
  void add(Digest data) => _value = data;

  @override
  void close() {}
}
