import 'package:flutter/painting.dart';

import 'app_colors.dart';

/// Font families bundled with the application (see `pubspec.yaml`).
abstract final class AppFonts {
  /// Cinzel: engraved Roman capitals for titles, labels, and buttons.
  static const String display = 'Cinzel';

  /// EB Garamond: old-style serif for body copy and taglines.
  static const String body = 'EB Garamond';

  /// System serif fallbacks, used until the bundled fonts finish loading or
  /// if glyphs are missing.
  static const List<String> fallback = ['Georgia', 'Times New Roman', 'serif'];
}

/// Convenience factories for the two application typefaces.
///
/// Both bundled families are variable fonts, so weights are supplied through
/// `fontVariations` in addition to [FontWeight]. The [FontWeight] value is
/// still set so fallback fonts pick an appropriate face.
abstract final class AppTextStyles {
  static TextStyle display({
    required double size,
    FontWeight weight = FontWeight.w600,
    double letterSpacing = 0,
    double height = 1.0,
    Color? color,
    List<Shadow>? shadows,
  }) {
    return TextStyle(
      fontFamily: AppFonts.display,
      fontFamilyFallback: AppFonts.fallback,
      fontSize: size,
      fontWeight: weight,
      fontVariations: [FontVariation('wght', weight.value.toDouble())],
      letterSpacing: letterSpacing,
      height: height,
      color: color ?? AppColors.parchment,
      shadows: shadows,
    );
  }

  static TextStyle body({
    required double size,
    FontWeight weight = FontWeight.w400,
    FontStyle fontStyle = FontStyle.normal,
    double letterSpacing = 0,
    double height = 1.4,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: AppFonts.body,
      fontFamilyFallback: AppFonts.fallback,
      fontSize: size,
      fontWeight: weight,
      fontVariations: [FontVariation('wght', weight.value.toDouble())],
      fontStyle: fontStyle,
      letterSpacing: letterSpacing,
      height: height,
      color: color ?? AppColors.parchment,
    );
  }
}
