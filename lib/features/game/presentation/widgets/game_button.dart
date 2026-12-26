import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';

/// Themed action button used throughout the setup and management screens.
///
/// Primary buttons are solid gold; secondary buttons are outlined dark
/// lacquer. Built on [FilledButton] and [OutlinedButton] so keyboard focus,
/// Enter/Space activation, semantics, and mouse cursors behave as expected.
class GameButton extends StatelessWidget {
  const GameButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.isPrimary = false,
    this.dense = false,
    this.autofocus = false,
  });

  final String label;

  /// `null` renders the button disabled.
  final VoidCallback? onPressed;

  final IconData? icon;
  final bool isPrimary;

  /// Compact height and type for cards, dialogs, and toolbars.
  final bool dense;

  final bool autofocus;

  double get _height => dense ? 36 : 44;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final labelStyle = AppTextStyles.display(
      size: dense ? 11.5 : 13.5,
      weight: isPrimary ? FontWeight.w700 : FontWeight.w600,
      letterSpacing: dense ? 1.1 : 1.6,
      height: 1.0,
    );
    final foreground = enabled
        ? (isPrimary ? AppColors.ink : AppColors.parchment)
        : AppColors.ash;
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: dense ? 15 : 17),
          SizedBox(width: dense ? 6 : 8),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: labelStyle,
          ),
        ),
      ],
    );

    final style = ButtonStyle(
      textStyle: WidgetStatePropertyAll(labelStyle),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (!enabled) return AppColors.ash;
        if (isPrimary) return AppColors.ink;
        if (states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.focused)) {
          return AppColors.goldPale;
        }
        return AppColors.parchment;
      }),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (!enabled) {
          return isPrimary
              ? AppColors.goldDeep.withValues(alpha: 0.28)
              : AppColors.ink.withValues(alpha: 0.45);
        }
        if (isPrimary) {
          if (states.contains(WidgetState.pressed)) {
            return const Color(0xFFB58F4A);
          }
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.focused)) {
            return AppColors.goldBright;
          }
          return AppColors.gold;
        }
        if (states.contains(WidgetState.pressed)) {
          return AppColors.gold.withValues(alpha: 0.24);
        }
        if (states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.focused)) {
          return AppColors.gold.withValues(alpha: 0.14);
        }
        return AppColors.ink.withValues(alpha: 0.62);
      }),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      side: WidgetStateProperty.resolveWith((states) {
        if (!enabled) {
          return BorderSide(color: AppColors.hairline.withValues(alpha: 0.8));
        }
        final highlighted =
            states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.focused);
        if (isPrimary) {
          return BorderSide(
            color: highlighted
                ? AppColors.goldPale
                : AppColors.goldBright.withValues(alpha: 0.75),
            width: 1.0,
          );
        }
        if (highlighted || states.contains(WidgetState.pressed)) {
          return BorderSide(
            color: AppColors.goldBright.withValues(alpha: 0.95),
            width: 1.2,
          );
        }
        return BorderSide(
          color: AppColors.gold.withValues(alpha: 0.38),
          width: 1.0,
        );
      }),
      elevation: WidgetStateProperty.resolveWith((states) {
        if (!enabled) return 0;
        if (isPrimary) {
          return states.contains(WidgetState.hovered) ? 8 : 3;
        }
        return states.contains(WidgetState.hovered) ? 4 : 0;
      }),
      shadowColor: const WidgetStatePropertyAll(Color(0x66C9A45C)),
      shape: const WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
        ),
      ),
      minimumSize: WidgetStatePropertyAll(Size(0, _height)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: dense ? 12 : 18),
      ),
      animationDuration: const Duration(milliseconds: 150),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      iconColor: WidgetStatePropertyAll(foreground),
      mouseCursor: WidgetStatePropertyAll(
        enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      ),
    );

    final effectiveForeground = enabled
        ? (isPrimary ? AppColors.ink : AppColors.parchment)
        : AppColors.ash;
    final themedChild = IconTheme.merge(
      data: IconThemeData(color: effectiveForeground, size: dense ? 15 : 17),
      child: child,
    );

    return isPrimary
        ? FilledButton(
            onPressed: onPressed,
            autofocus: autofocus,
            style: style,
            child: themedChild,
          )
        : OutlinedButton(
            onPressed: onPressed,
            autofocus: autofocus,
            style: style,
            child: themedChild,
          );
  }
}
