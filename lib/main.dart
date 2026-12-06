import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'services/manuals_repository.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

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
