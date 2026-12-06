import 'package:material_ui/material_ui.dart';

import '../services/manuals_repository.dart';
import '../services/update_service.dart';
import '../utils/format.dart';
import 'manuals_import_button.dart';

/// The two ways of getting the manuals: one row, one style.
///
/// The archive can be downloaded from the update server or picked from the
/// device storage; neither is "the" way, so both buttons are always shown, as
/// equal halves of a single row. Both are drawn by `FilledButton.icon` with the
/// default style and short labels, so the row reads as one control with two
/// sources instead of a main action plus a link, and it stays on one line on a
/// narrow phone.
///
/// Only one way can run at a time: while a download or an import is running the
/// row is replaced with a progress bar, because a second tap must not start a
/// second download.
class ManualsDownloadButtons extends StatelessWidget {
  const ManualsDownloadButtons({super.key});

  @override
  Widget build(BuildContext context) {
    final ManualsRepository repository = ManualsRepository.instance;
    final UpdateService update = UpdateService.instance;

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[repository, update]),
      builder: (BuildContext context, Widget? child) {
        // The cloud download owns the progress until the archive is on disk;
        // afterwards the repository reports the unpacking stages.
        if (update.isDownloading) {
          return _Progress(
            progress: update.progress,
            status: _downloadStatus(update),
          );
        }
        if (repository.isBusy) {
          return _Progress(
            progress: null,
            status: repository.status.isEmpty ? 'Загрузка…' : repository.status,
          );
        }

        // `Expanded` on both sides gives each button the same width whatever
        // the phone is, and keeps the two labels side by side.
        return Row(
          children: <Widget>[
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _download(context, repository),
                icon: const Icon(Icons.cloud_download_outlined),
                label: const Text('Из облака'),
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(child: ManualsImportButton()),
          ],
        );
      },
    );
  }

  /// "47 % · 22,4 МБ из 47,5 МБ", or the current stage when the size is
  /// unknown.
  static String _downloadStatus(UpdateService update) {
    final double? progress = update.progress;
    if (progress == null) return 'Проверка и сохранение…';

    return '${(progress * 100).round()} % · '
        '${formatSize(update.receivedBytes)} из '
        '${formatSize(update.totalBytes)}';
  }

  /// Downloads the published set and saves it on the device.
  ///
  /// When the server has not been asked yet (a slow start, or a check that
  /// failed earlier), the version is requested here instead of downloading
  /// blindly.
  Future<void> _download(
    BuildContext context,
    ManualsRepository repository,
  ) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final UpdateService update = UpdateService.instance;

    if (update.remote == null) await update.check();

    if (update.remote == null) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Нет связи с сервером руководств. Загрузите архив из файла.',
          ),
        ),
      );
      return;
    }

    await update.downloadAndInstall();

    final String? error = update.error;
    if (error != null) {
      messenger.showSnackBar(
        SnackBar(content: Text('Не удалось загрузить руководства: $error')),
      );
      return;
    }

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Руководства загружены: ${repository.catalog.documentCount} '
          'документов, версия ${repository.setVersion}.',
        ),
      ),
    );
  }
}

/// Stage of the running download, shown in place of the buttons.
class _Progress extends StatelessWidget {
  const _Progress({required this.progress, required this.status});

  /// Fraction already downloaded, or null when only the stage is known.
  final double? progress;

  /// Line of text under the bar.
  final String status;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        LinearProgressIndicator(value: progress),
        const SizedBox(height: 8),
        Text(
          status,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
