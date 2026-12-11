import 'package:material_ui/material_ui.dart';

/// Calm teal/green with warm accents. Large type, big tap targets, high contrast.
class SaathiColors {
  static const teal = Color(0xFF1F7A70);
  static const tealLight = Color(0xFFDDF1EE);
  static const warm = Color(0xFFE9893A);
  static const warmLight = Color(0xFFFFEBD8);
  static const sos = Color(0xFFC62828);
  static const good = Color(0xFF2E7D32);
  static const caution = Color(0xFFB26A00);
}

ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: SaathiColors.teal,
    brightness: brightness,
    primary: brightness == Brightness.light ? SaathiColors.teal : const Color(0xFF7FD3C7),
    secondary: SaathiColors.warm,
    error: SaathiColors.sos,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: brightness);
  final onSurface = scheme.onSurface;

  final text = base.textTheme.copyWith(
    displaySmall: TextStyle(fontSize: 36, fontWeight: FontWeight.w700, color: onSurface, height: 1.2),
    headlineMedium: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: onSurface, height: 1.2),
    headlineSmall: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: onSurface, height: 1.25),
    titleLarge: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: onSurface),
    titleMedium: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: onSurface),
    bodyLarge: TextStyle(fontSize: 22, color: onSurface, height: 1.4),
    bodyMedium: TextStyle(fontSize: 20, color: onSurface, height: 1.4),
    bodySmall: TextStyle(fontSize: 20, color: onSurface.withValues(alpha: 0.8), height: 1.35),
    labelLarge: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
  );

  const minTap = Size(64, 64);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(20));

  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: brightness == Brightness.light ? const Color(0xFFF7FAF9) : const Color(0xFF101615),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: onSurface,
      elevation: 0,
      centerTitle: false,
      toolbarHeight: 76,
      titleTextStyle: text.headlineSmall,
    ),
    cardTheme: CardThemeData(
      elevation: 2,
      shadowColor: Colors.black26,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      margin: const EdgeInsets.symmetric(vertical: 8),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: minTap, shape: shape, textStyle: text.labelLarge, padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16)),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(minimumSize: minTap, shape: shape, textStyle: text.labelLarge),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: minTap, shape: shape, textStyle: text.labelLarge, side: BorderSide(color: scheme.primary, width: 2)),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: minTap, textStyle: text.labelLarge),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      labelStyle: const TextStyle(fontSize: 20),
      hintStyle: const TextStyle(fontSize: 20),
    ),
    switchTheme: SwitchThemeData(
      materialTapTargetSize: MaterialTapTargetSize.padded,
    ),
    listTileTheme: ListTileThemeData(
      minVerticalPadding: 16,
      titleTextStyle: text.titleMedium,
      subtitleTextStyle: text.bodySmall,
    ),
    snackBarTheme: SnackBarThemeData(contentTextStyle: const TextStyle(fontSize: 20), behavior: SnackBarBehavior.floating, shape: shape),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
    }),
  );
}
