import 'package:flutter/painting.dart';

/// Palette of the dark medieval fantasy theme.
///
/// Near-black warm tones form the night, ember reds supply the heat, and
/// antique gold and parchment carry the heraldic accents.
abstract final class AppColors {
  // Night tones.
  static const Color abyss = Color(0xFF070605);
  static const Color ink = Color(0xFF0D0B09);
  static const Color charcoal = Color(0xFF17130F);
  static const Color soot = Color(0xFF231C16);

  // Ember accents.
  static const Color emberDeep = Color(0xFF4A1A10);
  static const Color ember = Color(0xFFB9502F);
  static const Color emberBright = Color(0xFFE88A4C);

  // Antique gold accents.
  static const Color goldDeep = Color(0xFF7A5C2B);
  static const Color gold = Color(0xFFC9A45C);
  static const Color goldBright = Color(0xFFF0D695);
  static const Color goldPale = Color(0xFFF8E9C4);

  // Parchment and muted text tones.
  static const Color parchment = Color(0xFFEFE3CA);
  static const Color parchmentMuted = Color(0xFFB6A88E);
  static const Color ash = Color(0xFF8A7F70);
  static const Color hairline = Color(0xFF3B3127);

  // Muted heraldic tints that harmonise with the night palette and are used
  // only for small role markers and status accents.
  static const Color sage = Color(0xFFA7B58C);
  static const Color steel = Color(0xFF9CB4C6);
  static const Color danger = Color(0xFFD9764E);
}
