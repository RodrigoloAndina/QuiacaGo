import 'package:flutter/material.dart';
import 'tokens.dart';

abstract final class AppTheme {
  static final lightTheme = ThemeData(
    useMaterial3: true,
    fontFamily: BrandType.bodyFont,
    scaffoldBackgroundColor: BrandColors.surface,
    colorScheme: const ColorScheme.light(
      primary: BrandColors.primaryPressed,
      onPrimary: BrandColors.card,
      primaryContainer: BrandColors.dangerSoft,
      onPrimaryContainer: BrandColors.ink,
      secondary: BrandColors.secondary,
      onSecondary: BrandColors.card,
      secondaryContainer: BrandColors.secondarySoft,
      onSecondaryContainer: BrandColors.secondaryPressed,
      surface: BrandColors.surface,
      onSurface: BrandColors.ink,
      onSurfaceVariant: BrandColors.inkSoft,
      outline: BrandColors.inkSoft,
      outlineVariant: BrandColors.border,
      error: BrandColors.danger,
      scrim: BrandColors.overlay,
      shadow: BrandColors.ink,
    ),
    textTheme: TextTheme(
      displayLarge: BrandType.heading(32),
      displayMedium: BrandType.heading(32),
      displaySmall: BrandType.heading(24),
      headlineLarge: BrandType.heading(32),
      headlineMedium: BrandType.heading(24),
      headlineSmall: BrandType.heading(20),
      titleLarge: BrandType.heading(20),
      titleMedium: BrandType.heading(16, weight: FontWeight.w600),
      titleSmall: BrandType.heading(14, weight: FontWeight.w600),
      bodyLarge: BrandType.body(16),
      bodyMedium: BrandType.body(14),
      bodySmall: BrandType.body(12),
      labelLarge: BrandType.body(16, weight: FontWeight.w600),
      labelMedium: BrandType.body(14, weight: FontWeight.w600),
      labelSmall: BrandType.body(12, weight: FontWeight.w600),
    ),
    iconTheme: const IconThemeData(color: BrandColors.ink, size: 20),
    appBarTheme: AppBarTheme(
      backgroundColor: BrandColors.surface,
      foregroundColor: BrandColors.ink,
      surfaceTintColor: BrandColors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: BrandType.heading(20).copyWith(color: BrandColors.ink),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
        style: FilledButton.styleFrom(
      backgroundColor: BrandColors.secondary,
      foregroundColor: BrandColors.card,
      minimumSize: const Size(48, 52),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BrandRadius.lg)),
    )),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
      minimumSize: const Size(48, 52),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BrandRadius.lg)),
    )),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
      foregroundColor: BrandColors.primaryPressed,
      minimumSize: const Size(48, 52),
      side: const BorderSide(color: BrandColors.border),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BrandRadius.lg)),
    )),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: BrandColors.card,
      contentPadding: const EdgeInsets.all(BrandSpace.md),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(BrandRadius.md)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(BrandRadius.md),
          borderSide: const BorderSide(color: BrandColors.border)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(BrandRadius.md),
          borderSide: const BorderSide(color: BrandColors.secondary)),
    ),
    cardTheme: CardThemeData(
      color: BrandColors.card,
      elevation: 2,
      shadowColor: BrandColors.ink.withValues(alpha: .06),
      surfaceTintColor: BrandColors.transparent,
      margin: const EdgeInsets.only(bottom: BrandSpace.sm),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BrandRadius.lg)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: BrandColors.card,
      surfaceTintColor: BrandColors.transparent,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BrandRadius.xl)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: BrandColors.card,
      surfaceTintColor: BrandColors.transparent,
      modalBarrierColor: BrandColors.overlay,
      shape: RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(BrandRadius.xl))),
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      backgroundColor: BrandColors.surface,
      selectedItemColor: BrandColors.primaryPressed,
      unselectedItemColor: BrandColors.inkSoft,
      selectedIconTheme: IconThemeData(size: 24),
      unselectedIconTheme: IconThemeData(size: 24),
    ),
    dividerTheme: const DividerThemeData(
        color: BrandColors.border, thickness: 1, space: BrandSpace.section),
  );
}
