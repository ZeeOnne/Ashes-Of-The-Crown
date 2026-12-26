import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';

/// Stacked wordmark for "Ashes of the Crown" with its tagline.
class GameTitle extends StatelessWidget {
  const GameTitle({super.key});

  static const double _topTracking = 12;
  static const double _middleTracking = 4;
  static const double _bottomTracking = 14;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          label: AppStrings.appTitle,
          child: ExcludeSemantics(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Letter spacing also trails the final glyph; pad the leading
                // side so tracked lines stay optically centred.
                Padding(
                  padding: const EdgeInsets.only(left: _topTracking),
                  child: Text(
                    AppStrings.titleTop,
                    textAlign: TextAlign.center,
                    style: AppTextStyles.display(
                      size: 36,
                      weight: FontWeight.w600,
                      letterSpacing: _topTracking,
                      height: 1.0,
                      color: AppColors.parchment,
                      shadows: const [
                        Shadow(
                          color: Color(0xAA000000),
                          blurRadius: 16,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _Wing(reverse: false),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Padding(
                        padding: const EdgeInsets.only(left: _middleTracking),
                        child: Text(
                          AppStrings.titleMiddle,
                          style: AppTextStyles.display(
                            size: 11.5,
                            weight: FontWeight.w600,
                            letterSpacing: _middleTracking,
                            height: 1.0,
                            color: AppColors.gold.withValues(alpha: 0.92),
                          ),
                        ),
                      ),
                    ),
                    const _Wing(reverse: true),
                  ],
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(left: _bottomTracking),
                  child: ShaderMask(
                    shaderCallback: (bounds) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        AppColors.goldPale,
                        AppColors.gold,
                        Color(0xFF9A7838),
                      ],
                      stops: [0.0, 0.52, 1.0],
                    ).createShader(bounds),
                    child: Text(
                      AppStrings.titleBottom,
                      textAlign: TextAlign.center,
                      style: AppTextStyles.display(
                        size: 58,
                        weight: FontWeight.w700,
                        letterSpacing: _bottomTracking,
                        height: 1.0,
                        // The shader supplies the colour; white keeps the
                        // glyph mask fully opaque.
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          AppStrings.tagline,
          textAlign: TextAlign.center,
          style: AppTextStyles.body(
            size: 17.5,
            fontStyle: FontStyle.italic,
            color: AppColors.parchmentMuted,
            height: 1.25,
          ),
        ),
      ],
    );
  }
}

class _Wing extends StatelessWidget {
  const _Wing({required this.reverse});

  final bool reverse;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 1,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: reverse ? Alignment.centerRight : Alignment.centerLeft,
          end: reverse ? Alignment.centerLeft : Alignment.centerRight,
          colors: [
            AppColors.gold.withValues(alpha: 0),
            AppColors.gold.withValues(alpha: 0.75),
          ],
        ),
      ),
    );
  }
}
