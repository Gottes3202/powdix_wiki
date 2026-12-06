import 'package:material_ui/material_ui.dart';

import '../models/guide_document.dart';
import '../models/guide_group.dart';
import '../models/wiki_section.dart';
import '../services/manuals_repository.dart';
import '../services/update_service.dart';
import '../utils/format.dart';
import '../widgets/manuals_download_buttons.dart';
import '../widgets/wiki_app_bar.dart';
import 'guide_document_screen.dart';

/// Screen of a single wiki [section].
///
/// The section title is repeated in the app bar so the user always knows which
/// part of the wiki is open. Sections that are made of [WikiSection.groups]
/// show only the collapsible list of documents; the others show a short
/// overview built from their icon, title and description.
class WikiSectionScreen extends StatelessWidget {
  const WikiSectionScreen({super.key, required this.section});

  final WikiSection section;

  @override
  Widget build(BuildContext context) {
    final List<GuideGroup>? groups = section.groups;

    return Scaffold(
      appBar: WikiAppBar(title: section.title),
      body: SafeArea(
        child: groups != null
            ? _GroupList(fallbackGroups: groups)
            : _SectionOverview(section: section),
      ),
    );
  }
}

/// Collapsible list of document groups.
///
/// Groups and documents come from the installed manuals set; until an archive
/// is installed the built-in [fallbackGroups] are shown, so the section lists
/// the manuals that exist even on a device without the archive.
class _GroupList extends StatefulWidget {
  const _GroupList({required this.fallbackGroups});

  /// Groups shown while no archive has been installed.
  final List<GuideGroup> fallbackGroups;

  @override
  State<_GroupList> createState() => _GroupListState();
}

class _GroupListState extends State<_GroupList> {
  @override
  void initState() {
    super.initState();
    // `ManualsRepository.load()` notifies its listeners synchronously, and this
    // widget is still inside its first build here, so the read is started once
    // the frame is done instead of during the build.
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted) return;
      ManualsRepository.instance.ensureLoaded();
      // Whether a newer set exists is asked once per run, in the background:
      // without a network this fails silently and the section works offline.
      UpdateService.instance.ensureChecked();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ManualsRepository repository = ManualsRepository.instance;
    final UpdateService update = UpdateService.instance;

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[repository, update]),
      builder: (BuildContext context, Widget? child) {
        final bool installed = repository.hasManuals;
        final bool hasUpdate = update.updateAvailable;
        final List<GuideGroup> groups = installed
            ? repository.catalog.groups
            : widget.fallbackGroups;

        return ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            // One notice only: before the first download it offers both ways of
            // getting the manuals, afterwards it offers the newer set.
            if (!installed) ...<Widget>[
              const _NotInstalledNotice(),
              const SizedBox(height: 12),
            ] else if (hasUpdate) ...<Widget>[
              _UpdateNotice(update: update),
              const SizedBox(height: 12),
            ],
            for (final GuideGroup group in groups) _GroupCard(group: group),
          ],
        );
      },
    );
  }
}

/// Hint that the manuals set has not been downloaded yet.
///
/// The list below stays usable: the fallback catalogue still opens each
/// document screen, where the set can be downloaded as well. Both sources are
/// offered at once — the update server and a file from the device — so the
/// card does not depend on the network having answered.
class _NotInstalledNotice extends StatelessWidget {
  const _NotInstalledNotice();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Руководства не загружены',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            const ManualsDownloadButtons(),
          ],
        ),
      ),
    );
  }
}

/// Card offering a published set that is newer than the downloaded one.
class _UpdateNotice extends StatelessWidget {
  const _UpdateNotice({required this.update});

  final UpdateService update;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final int remoteVersion = update.remote?.setVersion ?? 0;
    final int remoteSize = update.remote?.archiveSizeBytes ?? 0;
    final int localVersion = update.repository.setVersion;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Доступно обновление руководств',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Версия $remoteVersion'
              '${_sizeSuffix(remoteSize)}, '
              'на устройстве — версия $localVersion.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            const ManualsDownloadButtons(),
          ],
        ),
      ),
    );
  }

  /// " — 47,5 МБ" for a known size, empty string otherwise.
  static String _sizeSuffix(int bytes) =>
      bytes > 0 ? ' — ${formatSize(bytes)}' : '';
}

/// One group of documents: a blue header that expands into the documents.
class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.group});

  final GuideGroup group;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        // The card already frames the tile, so the default top/bottom
        // divider lines of `ExpansionTile` are dropped.
        shape: const Border(),
        collapsedShape: const Border(),
        // Only the header keeps the saturated `primary`/`onPrimary` pair of
        // the home screen buttons, so a group looks like a button that
        // opens. `ExpansionTile` paints the whole tile (header *and*
        // children) with this colour, so the documents are put back on the
        // card surface below.
        backgroundColor: colors.primary,
        collapsedBackgroundColor: colors.primary,
        textColor: colors.onPrimary,
        collapsedTextColor: colors.onPrimary,
        iconColor: colors.onPrimary,
        collapsedIconColor: colors.onPrimary,
        title: Text(
          group.title,
          style: theme.textTheme.titleMedium?.copyWith(
            color: colors.onPrimary,
          ),
        ),
        children: <Widget>[
          Material(
            // Surface-coloured (white) area of the expanded documents. It is
            // a `Material` rather than a `ColoredBox` so that it also hosts
            // the ink ripples of the document rows, which would otherwise be
            // drawn underneath the blue colour of the tile.
            color: colors.surfaceContainerLow,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final GuideDocument document in group.documents)
                  _DocumentButton(document: document),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Tappable document of a [GuideGroup].
///
/// Looks like a plain list item but behaves as a button: the whole row is
/// clickable, shows the ink ripple and opens the screen of the manual.
class _DocumentButton extends StatelessWidget {
  const _DocumentButton({required this.document});

  final GuideDocument document;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return ListTile(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) =>
              GuideDocumentScreen(document: document),
        ),
      ),
      title: Text(document.title, style: theme.textTheme.bodyLarge),
      trailing: Icon(
        Icons.chevron_right,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Icon, heading and description of a section without [WikiSection.groups].
class _SectionOverview extends StatelessWidget {
  const _SectionOverview({required this.section});

  final WikiSection section;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String? description = section.description;

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(section.icon, size: 48, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text(section.title, style: theme.textTheme.headlineSmall),
          if (description != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              description,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
