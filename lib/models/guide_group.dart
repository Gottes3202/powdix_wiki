import 'package:material_ui/material_ui.dart';

import 'guide_document.dart';

/// A collapsible group of documents inside the "Руководства" section.
///
/// Groups are rendered as expandable tiles: the group [title] is the tile
/// header, [documents] are the items revealed when it is expanded.
@immutable
class GuideGroup {
  const GuideGroup({
    required this.id,
    required this.title,
    required this.documents,
  });

  /// Builds a group from a `manifest.json` entry and the documents that belong
  /// to it.
  factory GuideGroup.fromJson(
    Map<String, Object?> json,
    List<GuideDocument> documents,
  ) {
    final Object? id = json['id'];
    final Object? title = json['title'];

    if (id is! String || id.isEmpty) {
      throw const FormatException('Группа без поля "id".');
    }
    if (title is! String || title.isEmpty) {
      throw FormatException('Группа "$id" без поля "title".');
    }

    return GuideGroup(id: id, title: title, documents: documents);
  }

  /// Stable identifier of the group, for example `accessories`.
  final String id;

  /// Header of the expandable tile.
  final String title;

  /// Documents listed inside the group, in display order.
  final List<GuideDocument> documents;
}

/// Manuals that exist for the app, in display order.
///
/// This is the built-in fallback catalogue: it describes which manuals the app
/// supports and is used while nothing has been downloaded yet. As soon as an
/// archive is installed, the groups and documents come from its
/// `manifest.json` instead.
const List<GuideGroup> guideGroups = <GuideGroup>[
  GuideGroup(
    id: 'diffractometer',
    title: 'Дифрактометр',
    documents: <GuideDocument>[
      GuideDocument(
        id: 'diffractometer-powdix',
        title: 'Руководство по эксплуатации дифрактометра рентгеновского POWDIX',
      ),
    ],
  ),
  GuideGroup(
    id: 'accessories',
    title: 'Аксессуары',
    documents: <GuideDocument>[
      GuideDocument(
        id: 'accessory-auto-sample-changer',
        title: 'Руководство по эксплуатации автоматического сменщика образцов',
      ),
      GuideDocument(
        id: 'accessory-sample-rotator',
        title: 'Руководство по эксплуатации вращателя образца',
      ),
      GuideDocument(
        id: 'accessory-knife-collimator',
        title: 'Руководство по эксплуатации электромеханического коллиматора-ножа',
      ),
      GuideDocument(
        id: 'accessory-z-phi-stage',
        title: 'Руководство по эксплуатации двухосевого столика',
      ),
      GuideDocument(
        id: 'accessory-graphite-monochromator',
        title: 'Руководство по эксплуатации монохроматора',
      ),
      GuideDocument(
        id: 'accessory-transmission-holder',
        title: 'Руководство по эксплуатации держателя для измерений на просвет',
      ),
      GuideDocument(
        id: 'accessory-ht-chamber',
        title: 'Руководство по эксплуатации высокотемпературной приставки',
      ),
      GuideDocument(
        id: 'accessory-auto-sample-feeder',
        title: 'Руководство по эксплуатации автоматического пробоподатчика',
      ),
    ],
  ),
  GuideGroup(
    id: 'software',
    title: 'Программное обеспечение',
    documents: <GuideDocument>[
      GuideDocument(
        id: 'software-powdixcon',
        title: 'Руководство оператора POWDIXCON (программа управления)',
      ),
      GuideDocument(
        id: 'software-thermal-chamber',
        title: 'Руководство оператора Thermal Chamber (Высокотемпературная приставка)',
      ),
      GuideDocument(
        id: 'software-almaz',
        title: 'Руководство пользователя Almaz (аналитическая программа)',
      ),
    ],
  ),
];
