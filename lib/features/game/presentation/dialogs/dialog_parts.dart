import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';
import '../game_formatting.dart';
import '../widgets/resource_visuals.dart';

/// Lists the resources required by an action, marking any amount the player's
/// stores cannot cover.
class CostBreakdown extends StatelessWidget {
  const CostBreakdown({
    super.key,
    required this.cost,
    required this.shortfall,
    required this.owned,
    this.affordableKey,
  });

  final ResourceInventory cost;
  final ResourceInventory shortfall;
  final ResourceInventory owned;
  final Key? affordableKey;

  @override
  Widget build(BuildContext context) {
    final entries = resourceEntries(cost);
    final affordable = shortfall.totalUnits == 0;
    if (entries.isEmpty) {
      return Text(
        AppStrings.dialogRequirementNone,
        style: AppTextStyles.body(size: 15, color: AppColors.parchmentMuted),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final entry in entries)
              _CostChip(
                type: entry.type,
                cost: entry.amount,
                owned: owned[entry.type],
                short: shortfall[entry.type],
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          key: affordableKey,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              affordable
                  ? Icons.check_circle_outline_rounded
                  : Icons.error_outline_rounded,
              size: 15,
              color: affordable ? AppColors.sage : AppColors.danger,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                affordable
                    ? AppStrings.dialogAffordable
                    : '${AppStrings.dialogShortfallLabel}: '
                          '${formatResourceList(shortfall)}',
                style: AppTextStyles.body(
                  size: 14.5,
                  color: affordable ? AppColors.sage : AppColors.danger,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CostChip extends StatelessWidget {
  const _CostChip({
    required this.type,
    required this.cost,
    required this.owned,
    required this.short,
  });

  final ResourceType type;
  final int cost;
  final int owned;
  final int short;

  @override
  Widget build(BuildContext context) {
    final accent = resourceColor(type);
    final lacking = short > 0;
    final border = lacking ? AppColors.danger : accent.withValues(alpha: 0.4);
    return Container(
      key: Key('cost-${type.name}'),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: lacking
            ? AppColors.danger.withValues(alpha: 0.12)
            : accent.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border.withValues(alpha: 0.75)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(resourceIcon(type), size: 14, color: accent),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$cost ${type.displayName}',
                style: AppTextStyles.body(
                  size: 14.5,
                  weight: FontWeight.w600,
                  color: AppColors.parchment,
                  height: 1.15,
                ),
              ),
              Text(
                lacking ? 'You hold $owned · short $short' : 'You hold $owned',
                style: AppTextStyles.body(
                  size: 12.5,
                  color: lacking ? AppColors.danger : AppColors.parchmentMuted,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Checklist of every prerequisite for an action with its live status.
class RequirementChecklist extends StatelessWidget {
  const RequirementChecklist({super.key, required this.evaluations});

  final List<RequirementEvaluation> evaluations;

  @override
  Widget build(BuildContext context) {
    if (evaluations.isEmpty) {
      return Text(
        AppStrings.dialogNoRequirements,
        style: AppTextStyles.body(size: 15, color: AppColors.parchmentMuted),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < evaluations.length; i++) ...[
          if (i > 0) const SizedBox(height: 6),
          _RequirementRow(evaluation: evaluations[i]),
        ],
      ],
    );
  }
}

class _RequirementRow extends StatelessWidget {
  const _RequirementRow({required this.evaluation});

  final RequirementEvaluation evaluation;

  @override
  Widget build(BuildContext context) {
    final satisfied = evaluation.satisfied;
    return Row(
      key: Key('requirement-${evaluation.label}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            satisfied ? Icons.check_circle_rounded : Icons.cancel_rounded,
            size: 16,
            color: satisfied ? AppColors.sage : AppColors.danger,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            formatRequirement(evaluation),
            style: AppTextStyles.body(
              size: 15,
              color: AppColors.parchment,
              height: 1.3,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          satisfied
              ? AppStrings.dialogRequirementMet
              : AppStrings.dialogRequirementMissing,
          style: AppTextStyles.display(
            size: 9.5,
            weight: FontWeight.w700,
            letterSpacing: 1.0,
            color: satisfied ? AppColors.sage : AppColors.danger,
          ),
        ),
      ],
    );
  }
}

/// Bulleted list of effect lines.
class EffectBulletList extends StatelessWidget {
  const EffectBulletList({
    super.key,
    required this.lines,
    this.color = AppColors.parchment,
  });

  final List<String> lines;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < lines.length; i++) ...[
          if (i > 0) const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Transform.rotate(
                  angle: 0.785398,
                  child: Container(
                    width: 5,
                    height: 5,
                    color: AppColors.gold.withValues(alpha: 0.8),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  lines[i],
                  style: AppTextStyles.body(
                    size: 15,
                    color: color,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Inline notice used inside dialogs for validation or blocking messages.
class DialogNotice extends StatelessWidget {
  const DialogNotice({
    super.key,
    required this.message,
    this.icon = Icons.warning_amber_rounded,
    this.color = AppColors.danger,
  });

  final String message;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 15, color: color),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              message,
              style: AppTextStyles.body(
                size: 14.5,
                color: AppColors.parchment,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
