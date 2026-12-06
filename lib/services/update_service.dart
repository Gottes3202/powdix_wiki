import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/latest_manifest.dart';
import 'manuals_repository.dart';

/// Checks whether a newer manuals set is published and downloads it.
///
/// The service only talks to the network: verifying the archive, unpacking it
/// and swapping the installed set is [ManualsRepository.installFromZipFile].
///
/// Offline is the normal state of the app, so a failed check is silent — the
/// manuals already on the device keep working and the user is never asked to
/// wait. Only an explicit "download" reports problems.
class UpdateService extends ChangeNotifier {
  UpdateService({
    Uri? latestUrl,
    ManualsRepository? repository,
    HttpClient Function()? clientFactory,
    Future<Directory> Function()? temporaryDirectory,
  }) : latestUrl = latestUrl ?? Uri.parse(defaultLatestUrl),
       repository = repository ?? ManualsRepository.instance,
       _clientFactory = clientFactory ?? HttpClient.new,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory;

  /// Service used by the screens.
  static final UpdateService instance = UpdateService();

  /// Address the app asks for the current version of the manuals set.
  ///
  /// `manuals/latest.json` is a small file committed to the repository by the
  /// release workflow (`tool/build_manuals.ps1` writes `dist/latest.json`), so
  /// this address never changes: the archive itself is downloaded from the
  /// `archiveUrl` inside the answer. Moving the manuals to another hosting
  /// therefore means editing this one line, or building the app with
  /// `--dart-define=MANUALS_LATEST_URL=<new address>`.
  static const String defaultLatestUrl = String.fromEnvironment(
    'MANUALS_LATEST_URL',
    defaultValue: 'https://raw.githubusercontent.com/Gottes3202/powdix_wiki/main/manuals/latest.json',
  );

  /// How long a single network step may take before it counts as "no network".
  static const Duration _timeout = Duration(seconds: 8);

  /// Where the current version is read from.
  final Uri latestUrl;

  /// Repository the downloaded archive is installed into.
  final ManualsRepository repository;

  final HttpClient Function() _clientFactory;
  final Future<Directory> Function() _temporaryDirectory;

  LatestManifest? _remote;
  bool _isChecking = false;
  bool _isDownloading = false;
  bool _checkedOnce = false;
  double? _progress;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _error;

  /// What the server says about the published set, or null until it answered.
  LatestManifest? get remote => _remote;

  /// Whether the server is being asked for the current version.
  bool get isChecking => _isChecking;

  /// Whether the archive is being downloaded and installed.
  bool get isDownloading => _isDownloading;

  /// Whether the check or the download is running right now.
  bool get isBusy => _isChecking || _isDownloading;

  /// Fraction of the archive already downloaded, 0…1, or null when idle.
  double? get progress => _progress;

  /// Bytes downloaded so far.
  int get receivedBytes => _receivedBytes;

  /// Size of the archive being downloaded, 0 while it is unknown.
  int get totalBytes => _totalBytes;

  /// Problem of the last download, ready to be shown to the user.
  String? get error => _error;

  /// Whether the published set is newer than the installed one.
  ///
  /// Nothing installed counts as version 0, so the first install is an update
  /// as well. The comparison is `>` on purpose: a server that repeats an older
  /// version must never push an installed set backwards.
  bool get updateAvailable {
    final LatestManifest? latest = _remote;
    return latest != null && latest.setVersion > repository.setVersion;
  }

  /// Asks for the published version once per run of the app.
  Future<void> ensureChecked() async {
    if (_checkedOnce || _isChecking) return;
    await check();
  }

  /// Reads `latest.json`.
  ///
  /// Returns null when the server is unreachable or answers with something
  /// unexpected; the caller is expected to keep working with what is on disk.
  Future<LatestManifest?> check() async {
    if (_isChecking) return _remote;

    _isChecking = true;
    notifyListeners();

    final HttpClient client = _clientFactory()
      ..connectionTimeout = const Duration(seconds: 5);

    try {
      final HttpClientRequest request = await client
          .getUrl(latestUrl)
          .timeout(_timeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'powdix-wiki');

      final HttpClientResponse response = await request.close().timeout(
        _timeout,
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}', uri: latestUrl);
      }

      final String body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      final Object? decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw const FormatException(
          'latest.json повреждён: ожидался JSON-объект.',
        );
      }

      _remote = LatestManifest.fromJson(Map<String, Object?>.from(decoded));
      _checkedOnce = true;

      return _remote;
    } on Object catch (error) {
      // No network, no server, or a wrong answer: nothing to report, because
      // the manuals on the device stay usable.
      debugPrint('Проверка обновлений руководств не удалась: $error');
      return null;
    } finally {
      client.close(force: true);
      _isChecking = false;
      notifyListeners();
    }
  }

  /// Downloads the published archive and installs it.
  ///
  /// The file is streamed to disk instead of being held in memory, so the
  /// progress can be shown and a 50 MB archive does not risk the app on a
  /// budget phone. Every check happens inside
  /// [ManualsRepository.installFromZipFile]: a broken download leaves the
  /// installed set untouched.
  Future<void> downloadAndInstall() async {
    if (_isDownloading) return;

    final LatestManifest? latest = _remote;
    if (latest == null) {
      _error = 'Список обновлений ещё не загружен.';
      notifyListeners();
      return;
    }
    if (repository.isInstalling) return;

    _isDownloading = true;
    _error = null;
    _progress = 0;
    _receivedBytes = 0;
    _totalBytes = latest.archiveSizeBytes;
    notifyListeners();

    final HttpClient client = _clientFactory()
      ..connectionTimeout = const Duration(seconds: 10);
    File? file;

    try {
      final Directory directory = await _temporaryDirectory();
      file = File(
        p.join(directory.path, 'powdix-manuals-${latest.setVersion}.zip'),
      );

      final HttpClientRequest request = await client
          .getUrl(latest.archiveUrl)
          .timeout(_timeout);
      request.headers.set(HttpHeaders.userAgentHeader, 'powdix-wiki');

      final HttpClientResponse response = await request.close().timeout(
        _timeout,
      );
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'HTTP ${response.statusCode}',
          uri: latest.archiveUrl,
        );
      }

      final int declared = response.contentLength;
      _totalBytes = declared > 0 ? declared : latest.archiveSizeBytes;

      final IOSink sink = file.openWrite();
      int received = 0;
      try {
        await for (final List<int> chunk in response) {
          sink.add(chunk);
          received += chunk.length;
          _report(received);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (_totalBytes > 0 && received != _totalBytes) {
        throw const ManualsException(
          'Файл скачан не полностью: размер не совпал.',
        );
      }

      // From here on the repository owns the file: it checks the archive
      // checksum, unpacks it and swaps the sets atomically.
      _progress = null;
      notifyListeners();

      await repository.installFromZipFile(
        file,
        expectedArchiveSha256: latest.archiveSha256,
      );
    } on Object catch (error) {
      _error = error is ManualsException ? error.message : '$error';
    } finally {
      client.close(force: true);

      final File? downloaded = file;
      if (downloaded != null) {
        try {
          if (await downloaded.exists()) await downloaded.delete();
        } on FileSystemException {
          // The temporary directory is cleaned up by the system anyway.
        }
      }

      _isDownloading = false;
      _progress = null;
      notifyListeners();
    }
  }

  /// Publishes the download progress, but not on every chunk.
  void _report(int received) {
    _receivedBytes = received;

    final int total = _totalBytes;
    final double? next = total > 0 ? (received / total).clamp(0.0, 1.0) : null;

    // One rebuild per percent is enough for a progress bar and keeps the UI
    // thread free while megabytes are arriving.
    final double? previous = _progress;
    if (next == null) {
      _progress = next;
      notifyListeners();
      return;
    }
    if (previous != null && (next - previous).abs() < 0.01) return;

    _progress = next;
    notifyListeners();
  }
}
