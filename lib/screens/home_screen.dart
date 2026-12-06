import 'package:material_ui/material_ui.dart';

import '../models/wiki_section.dart';
import '../widgets/wiki_app_bar.dart';
import 'wiki_section_screen.dart';

/// Start screen: the four main sections of the wiki.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  /// Name of the app, shown in the home app bar.
  static const String appTitle = 'POWDIX WIKI Mobile';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const WikiAppBar(title: appTitle),
      body: SafeArea(
        child: ListView.separated(
          padding: const EdgeInsets.all(24),
          itemCount: wikiSections.length,
          separatorBuilder: (BuildContext context, int index) =>
              const SizedBox(height: 16),
          itemBuilder: (BuildContext context, int index) {
            final WikiSection section = wikiSections[index];
            return _SectionButton(section: section);
          },
        ),
      ),
    );
  }
}

/// Full width button that opens [section].
class _SectionButton extends StatelessWidget {
  const _SectionButton({required this.section});

  final WikiSection section;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    // `FilledButton.icon` (not `.tonalIcon`) so the fill is the saturated
    // `primary` blue instead of the pale `secondaryContainer` tint.
    return FilledButton.icon(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) =>
              WikiSectionScreen(section: section),
        ),
      ),
      icon: Icon(section.icon),
      label: Text(section.title, textAlign: TextAlign.center),
      style: FilledButton.styleFrom(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        minimumSize: const Size.fromHeight(56),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: Theme.of(context).textTheme.titleMedium,
      ),
    );
  }
}
