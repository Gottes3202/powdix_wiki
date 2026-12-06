import 'package:material_ui/material_ui.dart';

import '../models/guide_document.dart';
import '../services/manuals_repository.dart';
import '../widgets/manuals_import_button.dart';
import '../widgets/wiki_app_bar.dart';

/// Screen of a single manual of the "Руководства" section.
///
/// The document itself comes from the installed manuals set: it shows the
/// description, revision and size of the manual and tells whether its file is
/// already stored on the device.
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
                  const _InstalledNotice()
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
        _DetailRow(label: 'Дата редакции', value: _formatDate(document.createdAt!)),
      if (document.sizeBytes > 0)
        _DetailRow(label: 'Размер', value: _formatSize(document.sizeBytes)),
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

/// State of a document whose file is already on the device.
class _InstalledNotice extends StatelessWidget {
  const _InstalledNotice();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(Icons.check_circle_outline, color: theme.colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Руководство сохранено на устройстве и доступно без интернета.',
            style: theme.textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}

/// State of a document that is not part of the installed set.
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
                'Руководство не загружено на устройство. Установите архив '
                'руководств — после этого документ открывается без интернета.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const ManualsImportButton(),
      ],
    );
  }
}

/// `dd.MM.yyyy` in local time.
String _formatDate(DateTime date) {
  final DateTime local = date.toLocal();
  final String day = local.day.toString().padLeft(2, '0');
  final String month = local.month.toString().padLeft(2, '0');
  return '$day.$month.${local.year}';
}

/// Size in megabytes, or in kilobytes for tiny files.
String _formatSize(int bytes) {
  const double kilobytes = 1024;
  const double megabytes = kilobytes * 1024;

  if (bytes >= megabytes) {
    return '${(bytes / megabytes).toStringAsFixed(1).replaceAll('.', ',')} МБ';
  }
  return '${(bytes / kilobytes).round()} КБ';
}
