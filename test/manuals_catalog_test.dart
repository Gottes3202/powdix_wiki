import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:powdix_wiki/models/guide_document.dart';
import 'package:powdix_wiki/models/guide_group.dart';
import 'package:powdix_wiki/models/manuals_catalog.dart';

/// Minimal manifest with one group and one document.
Map<String, Object?> _manifest({
  Object? schema = 1,
  Object? setVersion = 3,
  List<Object?>? groups,
  List<Object?>? documents,
}) {
  return <String, Object?>{
    'schema': schema,
    'manualsSetVersion': setVersion,
    'groups': groups ??
        <Object?>[
          <String, Object?>{'id': 'diffractometer', 'title': 'Дифрактометр'},
        ],
    'documents': documents ??
        <Object?>[
          <String, Object?>{
            'id': 'diffractometer-powdix',
            'groupId': 'diffractometer',
            'title': 'Руководство по эксплуатации',
            'path': 'manuals/diffractometer-powdix/manual.pdf',
            'sha256': 'abc',
          },
        ],
  };
}

void main() {
  group('ManualsCatalog.fromJson', () {
    test('reads version, groups and documents', () {
      final ManualsCatalog catalog = ManualsCatalog.fromJson(_manifest());

      expect(catalog.setVersion, 3);
      expect(catalog.groups, hasLength(1));
      expect(catalog.groups.single.title, 'Дифрактометр');
      expect(catalog.documentCount, 1);

      final GuideDocument document = catalog.documents.single;
      expect(document.id, 'diffractometer-powdix');
      expect(document.title, 'Руководство по эксплуатации');
      expect(document.hasFile, isTrue);
      expect(catalog.documentById('diffractometer-powdix'), same(document));
      expect(catalog.documentById('unknown'), isNull);
    });

    test('sorts groups and documents by sortOrder', () {
      final ManualsCatalog catalog = ManualsCatalog.fromJson(_manifest(
        groups: <Object?>[
          <String, Object?>{'id': 'software', 'title': 'ПО', 'sortOrder': 2},
          <String, Object?>{'id': 'accessories', 'title': 'Аксессуары', 'sortOrder': 1},
        ],
        documents: <Object?>[
          <String, Object?>{
            'id': 'software-b',
            'groupId': 'software',
            'title': 'B',
            'path': 'manuals/software-b/manual.pdf',
            'sortOrder': 2,
          },
          <String, Object?>{
            'id': 'software-a',
            'groupId': 'software',
            'title': 'A',
            'path': 'manuals/software-a/manual.pdf',
            'sortOrder': 1,
          },
          <String, Object?>{
            'id': 'accessory',
            'groupId': 'accessories',
            'title': 'C',
            'path': 'manuals/accessory/manual.pdf',
          },
        ],
      ));

      expect(
        catalog.groups.map((GuideGroup group) => group.id),
        <String>['accessories', 'software'],
      );
      expect(
        catalog.groups.last.documents.map((GuideDocument document) => document.id),
        <String>['software-a', 'software-b'],
      );
    });

    test('rejects an unknown schema', () {
      expect(
        () => ManualsCatalog.fromJson(_manifest(schema: 99)),
        throwsFormatException,
      );
    });

    test('rejects a manifest without manualsSetVersion', () {
      expect(
        () => ManualsCatalog.fromJson(_manifest(setVersion: null)),
        throwsFormatException,
      );
    });

    test('rejects a document of an unknown group', () {
      expect(
        () => ManualsCatalog.fromJson(_manifest(
          documents: <Object?>[
            <String, Object?>{
              'id': 'orphan',
              'groupId': 'missing',
              'title': 'Сирота',
              'path': 'manuals/orphan/manual.pdf',
            },
          ],
        )),
        throwsFormatException,
      );
    });

    test('rejects a document without a file path', () {
      expect(
        () => ManualsCatalog.fromJson(_manifest(
          documents: <Object?>[
            <String, Object?>{
              'id': 'no-file',
              'groupId': 'diffractometer',
              'title': 'Без файла',
            },
          ],
        )),
        throwsFormatException,
      );
    });

    test('the empty catalogue holds nothing', () {
      expect(ManualsCatalog.empty.isEmpty, isTrue);
      expect(ManualsCatalog.empty.setVersion, 0);
      expect(ManualsCatalog.empty.groups, isEmpty);
    });
  });

  group('dist/manifest.json', () {
    final File manifest = File('dist/manifest.json');

    test(
      'parses the manifest produced by tool/build_manuals.ps1',
      () {
        final Map<String, Object?> json = Map<String, Object?>.from(
          jsonDecode(manifest.readAsStringSync()) as Map<Object?, Object?>,
        );
        final ManualsCatalog catalog = ManualsCatalog.fromJson(json);

        expect(catalog.setVersion, greaterThanOrEqualTo(1));
        expect(
          catalog.groups.map((GuideGroup group) => group.id),
          <String>['diffractometer', 'accessories', 'software'],
        );
        expect(catalog.documentCount, 12);
        for (final GuideDocument document in catalog.documents) {
          expect(document.hasFile, isTrue, reason: '${document.id} без path');
          expect(document.sha256, hasLength(64), reason: '${document.id} без sha256');
          expect(document.createdAt, isNotNull, reason: '${document.id} без даты');
        }
      },
      skip: manifest.existsSync()
          ? false
          : 'dist/manifest.json ещё не собран (pwsh tool/build_manuals.ps1)',
    );
  });
}
