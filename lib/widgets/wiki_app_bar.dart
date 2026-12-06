import 'package:material_ui/material_ui.dart';

/// App bar shared by every screen of the app.
///
/// Keeps the title left aligned with a consistent horizontal padding instead of
/// relying on the platform default (iOS centres the title).
class WikiAppBar extends StatelessWidget implements PreferredSizeWidget {
  const WikiAppBar({super.key, required this.title, this.actions});

  final String title;
  final List<Widget>? actions;

  /// Horizontal padding between the window edge and the title.
  static const double titleSpacing = 16;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: Text(title),
      centerTitle: false,
      titleSpacing: titleSpacing,
      actions: actions,
    );
  }
}
