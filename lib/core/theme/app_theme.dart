/**
 * WHAT:
 * AppTheme builds the shared Material theme for Focus Mission.
 * WHY:
 * A single theme boundary keeps the app playful, readable, and consistent
 * across student, teacher, and mentor experiences.
 * HOW:
 * Compose a Material 3 theme, plug in the typography palette, and standardize
 * card, input, and scaffold styling.
 */
// ignore_for_file: dangling_library_doc_comments, slash_for_doc_comments

import 'package:flutter/material.dart';

import '../constants/app_palette.dart';
import '../constants/app_spacing.dart';

abstract final class AppTheme {
  static ThemeData get lightTheme {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppPalette.primaryBlue,
        brightness: Brightness.light,
      ),
    );

    final textTheme = base.textTheme.copyWith(
      headlineLarge: const TextStyle(
        fontSize: 34,
        fontWeight: FontWeight.w900,
        color: AppPalette.navy,
      ),
      headlineMedium: const TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w800,
        color: AppPalette.navy,
      ),
      titleLarge: const TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w800,
        color: AppPalette.navy,
      ),
      titleMedium: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w800,
        color: AppPalette.navy,
      ),
      bodyLarge: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: AppPalette.navy,
      ),
      bodyMedium: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: AppPalette.textMuted,
      ),
      labelLarge: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        color: Colors.white,
      ),
    );

    return base.copyWith(
      scaffoldBackgroundColor: AppPalette.backgroundTop,
      textTheme: textTheme,
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.72),
        hintStyle: textTheme.bodyMedium,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          borderSide: const BorderSide(
            color: AppPalette.primaryBlue,
            width: 1.2,
          ),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 16,
        ),
      ),
    );
  }

  /// Scoped to learning and authoring; other role dashboards keep their theme.
  static ThemeData learningTheme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    // WHY: Dark mode keeps a navy canvas while reading/writing cards stay light.
    // Dark text on those cards avoids the former wall of dark blue and brown.
    final base = lightTheme;
    const ink = Color(0xFF244371);
    final muted = dark ? const Color(0xFF526680) : const Color(0xFF6D81A3);
    final surface = dark ? const Color(0xFFF7F9FD) : Colors.white;
    final border = dark ? const Color(0xFFC5D5E8) : const Color(0xFFD7E6F4);
    return base.copyWith(
      brightness: brightness,
      colorScheme: dark
          ? base.colorScheme.copyWith(
              brightness: brightness,
              surface: surface,
              onSurface: ink,
              onSurfaceVariant: muted,
              surfaceContainerHighest: const Color(0xFFE4EDF7),
              primary: const Color(0xFF2876B8),
              onPrimary: Colors.white,
              outline: const Color(0xFF7B90AA),
            )
          : base.colorScheme,
      iconTheme: IconThemeData(color: ink),
      extensions: const [LearningWorkspaceStyle()],
      scaffoldBackgroundColor: dark
          ? const Color(0xFF142136)
          : const Color(0xFFEAF4FF),
      textTheme: base.textTheme
          .apply(bodyColor: ink, displayColor: ink)
          .copyWith(
            headlineSmall: TextStyle(
              fontSize: 25,
              height: 1.3,
              fontWeight: FontWeight.w800,
              color: ink,
            ),
            titleLarge: TextStyle(
              fontSize: 20,
              height: 1.3,
              fontWeight: FontWeight.w800,
              color: ink,
            ),
            titleMedium: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
            titleSmall: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
            bodyLarge: TextStyle(
              fontSize: 14,
              height: 1.5,
              fontWeight: FontWeight.w400,
              color: ink,
            ),
            bodyMedium: TextStyle(
              fontSize: 14,
              height: 1.45,
              fontWeight: FontWeight.w400,
              color: muted,
            ),
          )
          .apply(fontFamily: 'Inter'),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: Color(0xFF3B8ED8), width: 2),
        ),
      ),
    );
  }
}

/// Marks the opt-in shared assessment design without restyling other dashboards.
class LearningWorkspaceStyle extends ThemeExtension<LearningWorkspaceStyle> {
  const LearningWorkspaceStyle();
  @override
  LearningWorkspaceStyle copyWith() => this;
  @override
  LearningWorkspaceStyle lerp(
    covariant LearningWorkspaceStyle? other,
    double t,
  ) => this;
}

/// Shared readable surfaces for both learning and teacher authoring.
abstract final class LearningColors {
  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;
  static Color ink(BuildContext context) => const Color(0xFF244371);
  static Color muted(BuildContext context) =>
      isDark(context) ? const Color(0xFF526680) : const Color(0xFF6D81A3);
  static Color surface(BuildContext context) =>
      isDark(context) ? const Color(0xFFF7F9FD) : Colors.white;
  static Color border(BuildContext context) =>
      isDark(context) ? const Color(0xFFC5D5E8) : const Color(0xFFD7E6F4);
  static Color cream(BuildContext context) =>
      isDark(context) ? const Color(0xFFFFF3CE) : const Color(0xFFFFF7E6);
  static Color canvasInk(BuildContext context) =>
      isDark(context) ? const Color(0xFFF5F8FF) : ink(context);
  static Color canvasMuted(BuildContext context) =>
      isDark(context) ? const Color(0xFFBDCEE4) : muted(context);
  static Color primary(BuildContext context) =>
      isDark(context) ? const Color(0xFF2876B8) : const Color(0xFF3B8ED8);
}
