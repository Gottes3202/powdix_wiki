import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../services/manuals_repository.dart';

/// Button that takes a manuals archive from the device storage.
///
/// The archive is the zip produced by `tool/build_manuals.ps1`; it can be copied
/// to the phone by any means (USB, messenger, file manager) and loaded without a
/// network connection, which is the way out when the update server is not
/// reachable.
///
/// The button is deliberately a plain `FilledButton.icon` with the default
/// style, the same one the cloud download uses in `ManualsDownloadButtons`: the
/// two sit next to each other and must look like one control.
class ManualsImportButton extends StatelessWidget {
  const ManualsImportButton({
    super.key,
    this.label = 'Из файла',
    this.icon = Icons.folder_open_outlined,
  });

  /// Text of the button, kept short so that it stays on one line.
  final String label;

  /// Icon shown before the label.
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final ManualsRepository repository = ManualsRepository.instance;

    return AnimatedBuilder(
      animation: repository,
      builder: (BuildContext context, Widget? child) {
        return FilledButton.icon(
          onPressed: repository.isBusy ? null : () => _pickAndInstall(context),
          icon: Icon(icon),
          label: Text(label),
        );
      },
    );
  }

  /// Asks for a zip archive and installs it.
  ///
  /// Nothing is reported when the user closes the picker: cancelling is a
  /// normal way out of this flow.
  static Future<void> _pickAndInstall(BuildContext context) async {
    final ManualsRepository repository = ManualsRepository.instance;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

    final PlatformFile? picked;
    try {
      picked = await FilePicker.pickFile(
        dialogTitle: 'Архив руководств (zip)',
        type: FileType.custom,
        allowedExtensions: <String>['zip'],
      );
    } on Object catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Не удалось открыть файл: $error')),
      );
      return;
    }

    if (picked == null) return;

    try {
      // Android may hand over a content:// uri instead of a real path, so the
      // bytes are used as a fallback.
      final String? path = picked.path;
      if (path != null) {
        await repository.installFromZipFile(File(path));
      } else {
        await repository.installFromBytes(await picked.readAsBytes());
      }

      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Руководства загружены: '
            '${repository.catalog.documentCount} документов, '
            'версия ${repository.setVersion}.',
          ),
        ),
      );
    } on Object catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Не удалось загрузить руководства: $error')),
      );
    }
  }
}
