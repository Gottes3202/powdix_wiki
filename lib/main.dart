import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import 'screens/home_screen.dart';
import 'services/manuals_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // PDFium, its cache directory and its worker are prepared once, before the
  // first frame. Initialising them lazily on the first tap on a manual meant
  // that the work happened while the viewer screen was being pushed, and on
  // Android the reader never came up.
  try {
    await pdfrxFlutterInitialize();
  } catch (error, stackTrace) {
    // The viewer reports the failure on its own banner; the rest of the app
    // (sections, catalogue, downloading) has to keep working regardless.
    debugPrint('pdfrx initialization failed: $error\n$stackTrace');
  }

  // Reading the installed catalogue is a few file system calls, but it must
  // never delay the first frame: the start screen does not depend on it and
  // the section screen picks the result up through the repository.
  unawaited(ManualsRepository.instance.ensureLoaded());

  runApp(const MainApp());
}

class MainApp extends StatelessWidget {
  const MainApp({super.key});

  /// Base colour the whole blue palette is generated from.
  static const Color seedColor = Color(0xFF1565C0);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: HomeScreen.appTitle,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: MainApp.seedColor,
        brightness: Brightness.light,
      ),
      home: const HomeScreen(),
    );
  }
}
