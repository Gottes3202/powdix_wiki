import 'package:material_ui/material_ui.dart';

import 'guide_group.dart';

/// A top level section of the mobile wiki.
///
/// Every section is shown as a button on the home screen and opens its own
/// screen whose app bar uses [title] as the headline.
@immutable
class WikiSection {
  const WikiSection({
    required this.title,
    required this.icon,
    this.description,
    this.groups,
  });

  /// Heading used both on the home screen button and in the section app bar.
  final String title;

  /// Icon shown next to the button label.
  final IconData icon;

  /// Short explanation of what the section contains.
  ///
  /// Sections that are built from [groups] have nothing to explain, so it is
  /// optional.
  final String? description;

  /// Collapsible groups of documents, used instead of [description] when the
  /// section is a list of manuals.
  final List<GuideGroup>? groups;
}

/// The sections available in the mobile app, in display order.
const List<WikiSection> wikiSections = <WikiSection>[
  WikiSection(
    title: 'Руководства',
    icon: Icons.menu_book_outlined,
    groups: guideGroups,
  ),
  WikiSection(
    title: 'Методики измерений',
    icon: Icons.straighten,
    description: 'Методики выполнения измерений и аттестованные процедуры.',
  ),
  WikiSection(
    title: 'Пробоподготовка',
    icon: Icons.science_outlined,
    description: 'Правила и этапы подготовки проб перед измерением.',
  ),
  WikiSection(
    title: 'Частые вопросы',
    icon: Icons.help_outline,
    description: 'Ответы на часто задаваемые вопросы пользователей.',
  ),
];
