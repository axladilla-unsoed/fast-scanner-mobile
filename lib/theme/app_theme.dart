import 'package:material_ui/material_ui.dart';

/// Palet tema cerah (dari prototype).
abstract final class AppColors {
  static const bg = Color(0xFFF5F8FC);
  static const surface = Color(0xFFFFFFFF);
  static const surface2 = Color(0xFFEAF0F7);
  static const line = Color(0xFFD7E0EC);
  static const text = Color(0xFF132033);
  static const muted = Color(0xFF5D6B80);
  static const accent = Color(0xFF1677FF);
  static const ok = Color(0xFF12B76A);
  static const warn = Color(0xFFF59E0B);
  static const danger = Color(0xFFEF4444);
}

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.accent,
    brightness: Brightness.light,
  ).copyWith(
    primary: AppColors.accent,
    onPrimary: Colors.white,
    surface: AppColors.surface,
    onSurface: AppColors.text,
    error: AppColors.danger,
    outline: AppColors.line,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: Brightness.light,
    scaffoldBackgroundColor: AppColors.bg,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.bg,
      foregroundColor: AppColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.text),
    ),
    cardTheme: const CardThemeData(
      color: AppColors.surface,
      elevation: 1,
      shadowColor: Color(0x22142850),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
      margin: EdgeInsets.only(bottom: 10),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: AppColors.accent,
      foregroundColor: Colors.white,
      extendedTextStyle: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: AppColors.surface2,
        selectedBackgroundColor: AppColors.surface,
        selectedForegroundColor: AppColors.accent,
        foregroundColor: AppColors.muted,
        side: BorderSide.none,
      ),
    ),
  );
}
