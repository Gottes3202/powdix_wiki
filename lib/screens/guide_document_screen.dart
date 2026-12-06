import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/guide_document.dart';
import '../services/manuals_repository.dart';
import '../utils/format.dart';
import '../widgets/manuals_download_buttons.dart';
import '../widgets/wiki_app_bar.dart';
import 'pdf_viewer_screen.dart';

/// Screen of a single manual of the "Руководства" section.
///
/// The document itself comes from the downloaded manuals set: it shows the
/// description, revision and size of the manual and opens the PDF when the file
/// is already on the device; otherwise it offers to download the set.
class GuideDocumentScreen extends StatelessWidget {
  const GuideDocumentScreen({super.key, required this.document});

  /// Manual whose details are shown.
  final GuideDocument document;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ManualsRepository repository = ManualsRepository.instance;

    return Scaffold(
      appBar: WikiAppBar(title: document.title),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: repository,
          builder: (BuildContext context, Widget? child) {
            final bool installed = repository.isInstalled(document);

            return ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                if (document.description.isNotEmpty) ...<Widget>[
                  Text(
                    document.description,
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 16),
                ],
                _Details(document: document),
                const SizedBox(height: 16),
                if (installed)
                  _OpenButton(document: document)
                else
                  _NotInstalledNotice(document: document),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Revision, date and size of the document.
class _Details extends StatelessWidget {
  const _Details({required this.document});

  final GuideDocument document;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<Widget> rows = <Widget>[
      if (document.revision.isNotEmpty)
        _DetailRow(label: 'Редакция', value: document.revision),
      if (document.createdAt != null)
        _DetailRow(
          label: 'Дата редакции',
          value: formatDate(document.createdAt!),
        ),
      if (document.sizeBytes > 0)
        _DetailRow(label: 'Размер', value: formatSize(document.sizeBytes)),
    ];

    if (rows.isEmpty) return const SizedBox.shrink();

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: DefaultTextStyle.merge(
          style: theme.textTheme.bodyMedium ?? const TextStyle(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: rows,
          ),
        ),
      ),
    );
  }
}

/// One "label — value" line of [_Details].
class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 12),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// Opens the PDF of a document that is already on the device.
///
/// The button is drawn like the home screen buttons (full width, saturated
/// `primary` fill): reading the manual is the reason the screen exists, and it
/// must be the most visible thing on it.
class _OpenButton extends StatelessWidget {
  const _OpenButton({required this.document});

  final GuideDocument document;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return FilledButton.icon(
      onPressed: () => _open(context),
      icon: const Icon(Icons.menu_book_outlined),
      label: const Text('Открыть руководство'),
      style: FilledButton.styleFrom(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        minimumSize: const Size.fromHeight(56),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: theme.textTheme.titleMedium,
      ),
    );
  }

  /// Resolves the PDF once more before opening it.
  ///
  /// The set can be replaced (an update) or removed between the download and
  /// the tap, so a missing file is reported instead of opening an empty screen.
  Future<void> _open(BuildContext context) async {
    final ManualsRepository repository = ManualsRepository.instance;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final File? file = repository.manualFile(document);

    if (file == null || !await file.exists()) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Файл руководства не найден на устройстве. Загрузите руководства заново.',
          ),
        ),
      );
      return;
    }

    if (!context.mounted) return;

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            PdfViewerScreen(title: document.title, file: file),
      ),
    );
  }
}

/// State of a document that is not part of the downloaded set.
class _NotInstalledNotice extends StatelessWidget {
  const _NotInstalledNotice({required this.document});

  final GuideDocument document;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(
              Icons.download_outlined,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Руководство не загружено на устройство.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const ManualsDownloadButtons(),
      ],
    );
  }
}
