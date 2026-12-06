import 'package:material_ui/material_ui.dart';

import 'guide_document.dart';
import 'guide_group.dart';

/// Content of a `manifest.json` file: the whole set of manuals of one release.
///
/// The catalogue is the single source of truth for the "Руководства" section:
/// groups, documents, their order and the files that belong to them. It is read
/// from the locally installed archive and never edited at runtime.
@immutable
class ManualsCatalog {
  const ManualsCatalog({
    required this.setVersion,
    required this.groups,
    this.createdAt,
  });

  /// An empty catalogue: nothing has been installed yet.
  static const ManualsCatalog empty = ManualsCatalog(
    setVersion: 0,
    groups: <GuideGroup>[],
  );

  /// Version of the whole manuals set, used to tell an installed copy from a
  /// newer release.
  final int setVersion;

  /// When the archive was built.
  final DateTime? createdAt;

  /// Groups with their documents, both in display order.
  final List<GuideGroup> groups;

  /// Version of the manifest format this app understands.
  static const int schema = 1;

  /// Parses a decoded `manifest.json`.
  ///
  /// Throws [FormatException] on anything unexpected: the manifest comes from
  /// the network, so a wrong document is better than a half-installed set.
  factory ManualsCatalog.fromJson(Map<String, Object?> json) {
    final Object? schemaValue = json['schema'];
    if (schemaValue != null && schemaValue != schema) {
      throw FormatException(
        'Неподдерживаемый формат манифеста: $schemaValue (ожидается $schema).',
      );
    }

    final Object? setVersionValue = json['manualsSetVersion'];
    if (setVersionValue is! int || setVersionValue < 1) {
      throw const FormatException('Манифест без корректного "manualsSetVersion".');
    }

    final Object? rawGroups = json['groups'];
    final Object? rawDocuments = json['documents'];
    if (rawGroups is! List || rawDocuments is! List) {
      throw const FormatException('Манифест без списков "groups" и "documents".');
    }

    final Map<String, List<_DocumentEntry>> documentsByGroup =
        <String, List<_DocumentEntry>>{};

    for (final Object? rawDocument in rawDocuments) {
      if (rawDocument is! Map) {
        throw const FormatException('Элемент "documents" не является объектом.');
      }
      final Map<String, Object?> documentJson =
          Map<String, Object?>.from(rawDocument);
      final GuideDocument document = GuideDocument.fromJson(documentJson);

      final Object? groupId = documentJson['groupId'];
      if (groupId is! String || groupId.isEmpty) {
        throw FormatException('Документ "${document.id}" без поля "groupId".');
      }
      if (!document.hasFile) {
        throw FormatException('Документ "${document.id}" без поля "path".');
      }

      documentsByGroup
          .putIfAbsent(groupId, () => <_DocumentEntry>[])
          .add(_DocumentEntry(
            sortOrder: _sortOrder(documentJson),
            document: document,
          ));
    }

    final List<_GroupEntry> groups = <_GroupEntry>[];
    for (final Object? rawGroup in rawGroups) {
      if (rawGroup is! Map) {
        throw const FormatException('Элемент "groups" не является объектом.');
      }
      final Map<String, Object?> groupJson = Map<String, Object?>.from(rawGroup);
      final Object? groupId = groupJson['id'];
      if (groupId is! String) {
        throw const FormatException('Группа без поля "id".');
      }

      final List<_DocumentEntry> entries =
          documentsByGroup.remove(groupId) ?? <_DocumentEntry>[];
      entries.sort((_DocumentEntry a, _DocumentEntry b) =>
          a.sortOrder.compareTo(b.sortOrder));

      groups.add(
        _GroupEntry(
          sortOrder: _sortOrder(groupJson),
          group: GuideGroup.fromJson(
            groupJson,
            List<GuideDocument>.unmodifiable(
              entries.map((_DocumentEntry entry) => entry.document),
            ),
          ),
        ),
      );
    }

    if (documentsByGroup.isNotEmpty) {
      throw FormatException(
        'В манифесте есть документы неизвестных групп: '
        '${documentsByGroup.keys.join(', ')}.',
      );
    }

    groups.sort((_GroupEntry a, _GroupEntry b) =>
        a.sortOrder.compareTo(b.sortOrder));

    return ManualsCatalog(
      setVersion: setVersionValue,
      createdAt: _date(json['createdAt']),
      groups: List<GuideGroup>.unmodifiable(
        groups.map((_GroupEntry entry) => entry.group),
      ),
    );
  }

  /// Whether nothing has been installed yet.
  bool get isEmpty => documents.isEmpty;

  /// All documents of the catalogue, in display order.
  Iterable<GuideDocument> get documents =>
      groups.expand((GuideGroup group) => group.documents);

  /// Total number of manuals in the catalogue.
  int get documentCount => documents.length;

  /// Document with the given [id], or null when it does not exist.
  GuideDocument? documentById(String id) {
    for (final GuideDocument document in documents) {
      if (document.id == id) return document;
    }
    return null;
  }

  static int _sortOrder(Map<String, Object?> json) {
    final Object? value = json['sortOrder'];
    return value is int ? value : 0;
  }

  static DateTime? _date(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;
}

/// Document together with the sort order declared by the manifest.
@immutable
class _DocumentEntry {
  const _DocumentEntry({required this.sortOrder, required this.document});

  final int sortOrder;
  final GuideDocument document;
}

/// Group together with the sort order declared by the manifest.
@immutable
class _GroupEntry {
  const _GroupEntry({required this.sortOrder, required this.group});

  final int sortOrder;
  final GuideGroup group;
}
