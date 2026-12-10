import 'package:flutter/material.dart';

/// Exact Stitch "ANDX Lab Monochrome" design tokens.
class AndxColors {
  AndxColors._();

  // Light palette
  static const primary = Color(0xFF000000);
  static const onPrimary = Color(0xFFFFFFFF);
  static const primaryContainer = Color(0xFF1C1B1B);
  static const onPrimaryContainer = Color(0xFFFFFFFF);
  static const secondary = Color(0xFF5F5E5E);
  static const secondaryContainer = Color(0xFFEBEBEB);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceContainerLow = Color(0xFFF7F7F7);
  static const surfaceContainer = Color(0xFFF1F1F1);
  static const surfaceContainerHigh = Color(0xFFEBEBEB);
  static const surfaceContainerHighest = Color(0xFFE2E2E2);
  static const onSurface = Color(0xFF1C1B1B);
  static const onSurfaceVariant = Color(0xFF444748);
  static const outline = Color(0xFF747878);
  static const outlineVariant = Color(0xFFDCDCDC);
  static const error = Color(0xFFBA1A1A);
  static const errorContainer = Color(0xFFFFDAD6);
  static const onErrorContainer = Color(0xFF93000A);
}

class AndxTheme {
  AndxTheme._();

  static const TextStyle tabularStyle = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: AndxColors.primary,
      onPrimary: AndxColors.onPrimary,
      primaryContainer: AndxColors.primaryContainer,
      onPrimaryContainer: AndxColors.onPrimaryContainer,
      secondary: AndxColors.secondary,
      onSecondary: AndxColors.onPrimary,
      secondaryContainer: AndxColors.secondaryContainer,
      onSecondaryContainer: AndxColors.onSurface,
      tertiary: AndxColors.primary,
      onTertiary: AndxColors.onPrimary,
      tertiaryContainer: AndxColors.surfaceContainerLow,
      onTertiaryContainer: AndxColors.onSurface,
      error: AndxColors.error,
      onError: AndxColors.onPrimary,
      errorContainer: AndxColors.errorContainer,
      onErrorContainer: AndxColors.onErrorContainer,
      surface: AndxColors.surface,
      onSurface: AndxColors.onSurface,
      onSurfaceVariant: AndxColors.onSurfaceVariant,
      outline: AndxColors.outline,
      outlineVariant: AndxColors.outlineVariant,
      surfaceContainerLowest: AndxColors.surface,
      surfaceContainerLow: AndxColors.surfaceContainerLow,
      surfaceContainer: AndxColors.surfaceContainer,
      surfaceContainerHigh: AndxColors.surfaceContainerHigh,
      surfaceContainerHighest: AndxColors.surfaceContainerHighest,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: AndxColors.surface,
      fontFamily: 'Poppins',
      textTheme: const TextTheme(
        displayLarge: TextStyle(
          fontSize: 40,
          fontWeight: FontWeight.w700,
          height: 46 / 40,
          letterSpacing: -0.75,
          color: AndxColors.onSurface,
        ),
        displaySmall: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w700,
          height: 36 / 30,
          letterSpacing: -0.5,
          color: AndxColors.onSurface,
        ),
        headlineLarge: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w600,
          height: 34 / 28,
          letterSpacing: -0.4,
          color: AndxColors.onSurface,
        ),
        headlineMedium: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w600,
          height: 28 / 22,
          letterSpacing: -0.25,
          color: AndxColors.onSurface,
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          height: 24 / 18,
          letterSpacing: -0.1,
          color: AndxColors.onSurface,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          height: 22 / 16,
          color: AndxColors.onSurface,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          height: 22 / 15,
          color: AndxColors.onSurface,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          height: 20 / 14,
          color: AndxColors.onSurface,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w400,
          height: 18 / 12,
          letterSpacing: 0.1,
          color: AndxColors.onSurfaceVariant,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          height: 20 / 14,
          letterSpacing: 0.1,
          color: AndxColors.onSurface,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          height: 16 / 12,
          letterSpacing: 0.2,
          color: AndxColors.onSurface,
        ),
        labelSmall: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          height: 14 / 11,
          letterSpacing: 0.25,
          color: AndxColors.onSurfaceVariant,
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AndxColors.surface,
        foregroundColor: AndxColors.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AndxColors.primary,
          foregroundColor: AndxColors.onPrimary,
          disabledBackgroundColor: AndxColors.surfaceContainerHighest,
          disabledForegroundColor: AndxColors.onSurfaceVariant,
          shape: const StadiumBorder(),
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AndxColors.onSurface,
          side: const BorderSide(color: AndxColors.onSurface, width: 1),
          shape: const StadiumBorder(),
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AndxColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AndxColors.outline, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AndxColors.outline, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AndxColors.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AndxColors.error, width: 2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AndxColors.error, width: 2),
        ),
      ),
    );
  }
}
