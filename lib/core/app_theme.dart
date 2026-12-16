import 'package:material_ui/material_ui.dart';

/// Clean dark translucent theme optimized for full-screen camera overlays.
abstract final class AppTheme {
  static const Color snapYellow = Color(0xFFFFFC00);
  static const Color accentCyan = Color(0xFF00E5FF);
  static const Color recordRed = Color(0xFFFF3B5C);
  static const Color glassDark = Color(0x73000000);
  static const Color glassBorder = Color(0x3DFFFFFF);

  static ThemeData darkTheme() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: Colors.black,
      colorScheme: const ColorScheme.dark(
        primary: snapYellow,
        secondary: accentCyan,
        surface: Color(0xFF141418),
        error: recordRed,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xE61C1C22),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }
}
