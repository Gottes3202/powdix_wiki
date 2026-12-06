import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../services/manuals_repository.dart';

/// Button that installs a manuals archive picked from the device storage.
///
/// The archive is the zip produced by `tool/build_manuals.ps1`; it can be copied
/// to the phone by any means (USB, messenger, file manager) and installed
/// without a network connection, which is how the manuals are delivered before
/// the update server exists.
class ManualsImportButton extends StatelessWidget {
  const ManualsImportButton({
    super.key,
    this.label = 'Загрузить из файла',
    this.icon = Icons.folder_open_outlined,
    this.isSecondary = false,
  });

  /// Text of the button.
  final String label;

  /// Icon shown before the label.
  final IconData icon;

  /// Draw a text button instead of a filled one.
  ///
  /// Used where downloading from the update server is the main action and
  /// picking a file is only the fallback for a device without internet.
  final bool isSecondary;

  @override
  Widget build(BuildContext context) {
    final ManualsRepository repository = ManualsRepository.instance;

    return AnimatedBuilder(
      animation: repository,
      builder: (BuildContext context, Widget? child) {
        final VoidCallback? onPressed = repository.isBusy
            ? null
            : () => _pickAndInstall(context);
        final Widget iconWidget = Icon(icon);
        final Widget labelWidget = Text(label);

        if (isSecondary) {
          return TextButton.icon(
            onPressed: onPressed,
            icon: iconWidget,
            label: labelWidget,
          );
        }

        return FilledButton.icon(
          onPressed: onPressed,
          icon: iconWidget,
          label: labelWidget,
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
            'Руководства установлены: '
            '${repository.catalog.documentCount} документов, '
            'версия ${repository.setVersion}.',
          ),
        ),
      );
    } on Object catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Не удалось установить руководства: $error')),
      );
    }
  }
}
