import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';
import '../game_formatting.dart';
import '../widgets/building_visuals.dart';
import '../widgets/game_button.dart';
import '../widgets/game_dialog_frame.dart';
import 'dialog_parts.dart';

/// Confirmation step before constructing or upgrading a building.
///
/// The dialog re-runs the engine's assessment against the current [state] so
/// the numbers shown are always the live rules. It never mutates anything
/// itself: confirming pops `true` and the caller sends the command through
/// `GameController`, which validates again and applies the transition.
class ActionConfirmDialog extends StatelessWidget {
  const ActionConfirmDialog({
    super.key,
    required this.state,
    required this.playerId,
    required this.settlementId,
    required this.type,
  });

  final GameState state;
  final String playerId;
  final String settlementId;
  final BuildingType type;

  @override
  Widget build(BuildContext context) {
    final definition = BuildingCatalog.byType(type);
    final settlement = state.settlementById(settlementId);
    final settlementName = settlement?.name ?? settlementId;
    final player = state.playerById(playerId);
    final owned = player?.resources ?? ResourceInventory.zero();
    final building = settlement?.buildingOf(type);
    final isConstruct = building == null;
    final assessment = isConstruct
        ? ConstructionRules.assessConstruction(
            state,
            playerId: playerId,
            settlementId: settlementId,
            type: type,
          )
        : ConstructionRules.assessUpgrade(
            state,
            playerId: playerId,
            settlementId: settlementId,
            type: type,
          );
    final reason = blockedReason(assessment);
    final targetLevel = assessment.targetLevel;
    final target = assessment.targetLevelData;
    final title = isConstruct
        ? AppStrings.dialogConfirmConstruct(definition.name)
        : AppStrings.dialogConfirmUpgrade(
            definition.name,
            targetLevel ?? (building.level + 1),
          );
    final actorLabel = player == null
        ? ''
        : '${player.displayName}  ·  ${player.faction.name}';

    return GameDialogFrame(
      title: title,
      subtitle: '$settlementName  ·  $actorLabel',
      icon: buildingIcon(type),
      maxWidth: 620,
      actions: [
        GameButton(
          key: const Key('confirm-action-cancel'),
          label: AppStrings.dialogCancel,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        GameButton(
          key: const Key('confirm-action-button'),
          label: isConstruct
              ? AppStrings.dialogProceedConstruct
              : AppStrings.dialogProceedUpgrade(
                  targetLevel ?? (building.level + 1),
                ),
          icon: isConstruct ? Icons.add_rounded : Icons.arrow_upward_rounded,
          isPrimary: true,
          onPressed: assessment.isAllowed
              ? () => Navigator.of(context).pop(true)
              : null,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (target != null) ...[
            DialogSectionTitle(
              targetLevel == null
                  ? AppStrings.dialogEffectsTitle
                  : '${AppStrings.dialogEffectsTitle} — '
                        '${AppStrings.dialogLevel(targetLevel)}',
            ),
            EffectBulletList(lines: levelEffectLines(target)),
            const SizedBox(height: 14),
          ],
          const DialogSectionTitle(AppStrings.dialogCostTitle),
          CostBreakdown(
            cost: assessment.cost,
            shortfall: assessment.shortfall,
            owned: owned,
            affordableKey: const Key('confirm-affordable'),
          ),
          const SizedBox(height: 14),
          const DialogSectionTitle(AppStrings.dialogRequirementsTitle),
          RequirementChecklist(evaluations: assessment.requirementEvaluations),
          if (assessment.isAllowed) ...[
            const SizedBox(height: 14),
            const DialogSectionTitle(AppStrings.dialogHoldingsAfter),
            Wrap(
              key: const Key('confirm-holdings-after'),
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final entry in resourceEntries(owned))
                  _HoldingChip(
                    type: entry.type,
                    before: entry.amount,
                    after: entry.amount - assessment.cost[entry.type],
                  ),
              ],
            ),
          ],
          if (reason != null) ...[
            const SizedBox(height: 14),
            DialogNotice(key: const Key('confirm-blocked'), message: reason),
          ],
          const SizedBox(height: 12),
          Text(
            AppStrings.dialogEffectsNote,
            style: AppTextStyles.body(
              size: 13,
              color: AppColors.ash,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _HoldingChip extends StatelessWidget {
  const _HoldingChip({
    required this.type,
    required this.before,
    required this.after,
  });

  final ResourceType type;
  final int before;
  final int after;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Text(
        '${type.displayName} $before → $after',
        style: AppTextStyles.body(
          size: 13,
          color: after == before
              ? AppColors.parchmentMuted
              : AppColors.goldPale,
          height: 1.2,
        ),
      ),
    );
  }
}
