import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';

/// Themed main-menu button used for every entry in the main menu.
///
/// Built on [FilledButton] (primary) and [OutlinedButton] (secondary) so
/// keyboard focus, Enter/Space activation, semantics, and mouse cursors behave
/// as users expect on every platform.
class MenuButton extends StatelessWidget {
  const MenuButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.isPrimary = false,
    this.autofocus = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  /// Whether this is the single primary action, rendered as solid gold.
  final bool isPrimary;

  /// Requests focus when the menu first appears.
  final bool autofocus;

  static const double _height = 48;

  @override
  Widget build(BuildContext context) {
    final labelStyle = AppTextStyles.display(
      size: 15.5,
      weight: isPrimary ? FontWeight.w700 : FontWeight.w600,
      letterSpacing: 1.8,
      height: 1.0,
    );

    // The leading icon and trailing spacer share a width so the label sits on
    // the true centre line of the button.
    final content = Row(
      children: [
        Icon(icon, size: 19),
        Expanded(
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 19),
      ],
    );

    return SizedBox(
      width: double.infinity,
      height: _height,
      child: isPrimary
          ? FilledButton(
              onPressed: onPressed,
              autofocus: autofocus,
              style: _buildStyle(labelStyle),
              child: content,
            )
          : OutlinedButton(
              onPressed: onPressed,
              autofocus: autofocus,
              style: _buildStyle(labelStyle),
              child: content,
            ),
    );
  }

  ButtonStyle _buildStyle(TextStyle labelStyle) {
    return ButtonStyle(
      textStyle: WidgetStatePropertyAll(labelStyle),
      foregroundColor: WidgetStateProperty.resolveWith(_foregroundColor),
      backgroundColor: WidgetStateProperty.resolveWith(_backgroundColor),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      side: WidgetStateProperty.resolveWith(_side),
      elevation: WidgetStateProperty.resolveWith(_elevation),
      shadowColor: WidgetStatePropertyAll(
        isPrimary ? const Color(0x73C9A45C) : const Color(0x59C9A45C),
      ),
      shape: const WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(6)),
        ),
      ),
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(_height)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 18),
      ),
      animationDuration: const Duration(milliseconds: 160),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      iconColor: WidgetStateProperty.resolveWith(_foregroundColor),
      mouseCursor: const WidgetStatePropertyAll(SystemMouseCursors.click),
    );
  }

  static bool _isHighlighted(Set<WidgetState> states) =>
      states.contains(WidgetState.hovered) ||
      states.contains(WidgetState.focused);

  Color? _foregroundColor(Set<WidgetState> states) {
    if (isPrimary) return AppColors.ink;
    if (states.contains(WidgetState.pressed) || _isHighlighted(states)) {
      return AppColors.goldPale;
    }
    return AppColors.parchment;
  }

  Color? _backgroundColor(Set<WidgetState> states) {
    if (isPrimary) {
      if (states.contains(WidgetState.pressed)) return const Color(0xFFB58F4A);
      if (_isHighlighted(states)) return AppColors.goldBright;
      return AppColors.gold;
    }
    if (states.contains(WidgetState.pressed)) {
      return AppColors.gold.withValues(alpha: 0.24);
    }
    if (_isHighlighted(states)) {
      return AppColors.gold.withValues(alpha: 0.14);
    }
    return AppColors.ink.withValues(alpha: 0.62);
  }

  BorderSide? _side(Set<WidgetState> states) {
    if (isPrimary) {
      return BorderSide(
        color: _isHighlighted(states)
            ? AppColors.goldPale
            : AppColors.goldBright.withValues(alpha: 0.75),
        width: 1.1,
      );
    }
    if (states.contains(WidgetState.pressed)) {
      return const BorderSide(color: AppColors.goldBright, width: 1.4);
    }
    if (_isHighlighted(states)) {
      return BorderSide(
        color: AppColors.goldBright.withValues(alpha: 0.95),
        width: 1.3,
      );
    }
    return BorderSide(
      color: AppColors.gold.withValues(alpha: 0.38),
      width: 1.0,
    );
  }

  double? _elevation(Set<WidgetState> states) {
    if (isPrimary) return _isHighlighted(states) ? 10 : 4;
    return _isHighlighted(states) ? 6 : 0;
  }
}
