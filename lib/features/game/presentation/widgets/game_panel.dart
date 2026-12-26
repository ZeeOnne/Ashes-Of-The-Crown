import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';

/// Dark lacquer panel with a gold hairline border and an engraved heading,
/// shared by the management dashboard and setup steps.
class GamePanel extends StatelessWidget {
  const GamePanel({
    super.key,
    required this.title,
    required this.child,
    this.icon,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 16),
  });

  final String title;
  final IconData? icon;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: panelDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PanelHeader(title: title, icon: icon, trailing: trailing),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// Standard dark lacquer surface used for panels and cards.
BoxDecoration get panelDecoration => BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      AppColors.soot.withValues(alpha: 0.94),
      AppColors.ink.withValues(alpha: 0.96),
    ],
  ),
  borderRadius: BorderRadius.circular(10),
  border: Border.all(color: AppColors.gold.withValues(alpha: 0.26)),
  boxShadow: [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.42),
      blurRadius: 16,
      offset: const Offset(0, 8),
    ),
  ],
);

/// Lighter inset surface used for cards and rows inside panels.
BoxDecoration get cardDecoration => BoxDecoration(
  color: AppColors.charcoal.withValues(alpha: 0.72),
  borderRadius: BorderRadius.circular(8),
  border: Border.all(color: AppColors.hairline),
);

/// Small diamond bullet with an engraved section label and optional count.
class GameSectionHeading extends StatelessWidget {
  const GameSectionHeading(this.text, {super.key, this.count});

  final String text;
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Transform.rotate(
          angle: 0.785398,
          child: Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: AppColors.gold.withValues(alpha: 0.85),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text.toUpperCase(),
            style: AppTextStyles.display(
              size: 10.5,
              weight: FontWeight.w700,
              letterSpacing: 1.6,
              color: AppColors.gold,
            ),
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 8),
          GameCountBadge(count: count!),
        ],
      ],
    );
  }
}

/// Small pill showing how many entries a panel section contains.
class GameCountBadge extends StatelessWidget {
  const GameCountBadge({super.key, required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.35)),
      ),
      child: Text(
        '$count',
        style: AppTextStyles.display(
          size: 11,
          weight: FontWeight.w700,
          color: AppColors.goldBright,
        ),
      ),
    );
  }
}

class _PanelHeader extends StatelessWidget {
  const _PanelHeader({required this.title, this.icon, this.trailing});

  final String title;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 11),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.55),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(9)),
        border: Border(
          bottom: BorderSide(color: AppColors.gold.withValues(alpha: 0.22)),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            transform: Matrix4.rotationZ(0.785398),
            decoration: BoxDecoration(
              color: AppColors.gold.withValues(alpha: 0.85),
              border: Border.all(color: AppColors.goldBright, width: 0.8),
            ),
          ),
          const SizedBox(width: 10),
          if (icon != null) ...[
            Icon(icon, size: 16, color: AppColors.gold),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              title.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.display(
                size: 12.5,
                weight: FontWeight.w700,
                letterSpacing: 2.0,
                color: AppColors.gold,
              ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}

/// Small labelled value used in ledgers and setup summaries.
class GameStatTile extends StatelessWidget {
  const GameStatTile({
    super.key,
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.display(
              size: 9.5,
              weight: FontWeight.w600,
              letterSpacing: 1.2,
              color: AppColors.ash,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.display(
              size: 16,
              weight: FontWeight.w700,
              letterSpacing: 0.4,
              color: emphasize ? AppColors.goldBright : AppColors.parchment,
            ),
          ),
        ],
      ),
    );
  }
}
