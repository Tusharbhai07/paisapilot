import 'package:flutter/material.dart';

const Color kBrandTeal = Color(0xFF0F7B6C);

/// App-wide look: soft background, white rounded cards, bold titles.
ThemeData buildTheme(Brightness brightness) {
  final light = brightness == Brightness.light;
  final cs = ColorScheme.fromSeed(seedColor: kBrandTeal, brightness: brightness);
  final cardColor = light ? Colors.white : cs.surfaceContainer;
  final r14 = BorderRadius.circular(14);

  return ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    scaffoldBackgroundColor: light ? const Color(0xFFF3F6F5) : cs.surface,
    cardTheme: CardThemeData(
      elevation: 0,
      color: cardColor,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
          fontSize: 24, fontWeight: FontWeight.w800, color: cs.onSurface),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 70,
      elevation: 0,
      backgroundColor: cardColor,
      indicatorColor: cs.primaryContainer,
      labelTextStyle: const WidgetStatePropertyAll(
          TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: light ? const Color(0xFFF3F6F5) : cs.surfaceContainerHighest,
      border: OutlineInputBorder(borderRadius: r14),
      enabledBorder: OutlineInputBorder(
          borderRadius: r14, borderSide: BorderSide(color: cs.outlineVariant)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: r14),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: r14)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    chipTheme: const ChipThemeData(shape: StadiumBorder()),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dividerTheme: DividerThemeData(color: cs.outlineVariant.withValues(alpha: 0.5)),
  );
}
