import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_text_styles.dart';

/// Builds the dark medieval fantasy [ThemeData] used across the application.
abstract final class AppTheme {
  static ThemeData dark() {
    const colorScheme = ColorScheme.dark(
      primary: AppColors.gold,
      onPrimary: AppColors.ink,
      primaryContainer: AppColors.goldDeep,
      onPrimaryContainer: AppColors.goldPale,
      secondary: AppColors.ember,
      onSecondary: AppColors.parchment,
      secondaryContainer: AppColors.emberDeep,
      onSecondaryContainer: AppColors.parchment,
      surface: AppColors.charcoal,
      onSurface: AppColors.parchment,
      onSurfaceVariant: AppColors.parchmentMuted,
      outline: AppColors.goldDeep,
      outlineVariant: AppColors.hairline,
    );

    final textTheme = TextTheme(
      displayLarge: AppTextStyles.display(
        size: 56,
        weight: FontWeight.w700,
        letterSpacing: 8,
        height: 1.05,
      ),
      displayMedium: AppTextStyles.display(
        size: 40,
        weight: FontWeight.w700,
        letterSpacing: 6,
        height: 1.05,
      ),
      displaySmall: AppTextStyles.display(
        size: 32,
        weight: FontWeight.w600,
        letterSpacing: 4,
        height: 1.1,
      ),
      headlineLarge: AppTextStyles.display(
        size: 28,
        weight: FontWeight.w600,
        letterSpacing: 2.4,
        height: 1.2,
      ),
      headlineMedium: AppTextStyles.display(
        size: 24,
        weight: FontWeight.w600,
        letterSpacing: 1.8,
        height: 1.25,
      ),
      headlineSmall: AppTextStyles.display(
        size: 20,
        weight: FontWeight.w600,
        letterSpacing: 1.4,
        height: 1.3,
      ),
      titleLarge: AppTextStyles.display(
        size: 18,
        weight: FontWeight.w600,
        letterSpacing: 1.0,
        height: 1.3,
      ),
      titleMedium: AppTextStyles.display(
        size: 16,
        weight: FontWeight.w600,
        letterSpacing: 0.8,
        height: 1.3,
      ),
      titleSmall: AppTextStyles.display(
        size: 14,
        weight: FontWeight.w600,
        letterSpacing: 0.6,
        height: 1.3,
      ),
      bodyLarge: AppTextStyles.body(size: 18),
      bodyMedium: AppTextStyles.body(size: 16),
      bodySmall: AppTextStyles.body(size: 14, color: AppColors.parchmentMuted),
      labelLarge: AppTextStyles.display(
        size: 15,
        weight: FontWeight.w600,
        letterSpacing: 1.6,
      ),
      labelMedium: AppTextStyles.display(
        size: 13,
        weight: FontWeight.w600,
        letterSpacing: 1.2,
      ),
      labelSmall: AppTextStyles.display(
        size: 11,
        weight: FontWeight.w500,
        letterSpacing: 1.0,
        color: AppColors.parchmentMuted,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.abyss,
      canvasColor: AppColors.ink,
      fontFamily: AppFonts.body,
      fontFamilyFallback: AppFonts.fallback,
      textTheme: textTheme,
      iconTheme: const IconThemeData(color: AppColors.gold, size: 22),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.soot.withValues(alpha: 0.97),
        elevation: 12,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: AppColors.gold.withValues(alpha: 0.35)),
        ),
        contentTextStyle: AppTextStyles.body(
          size: 16,
          color: AppColors.parchment,
          height: 1.3,
        ),
        actionTextColor: AppColors.goldBright,
        closeIconColor: AppColors.parchmentMuted,
      ),
    );
  }
}
