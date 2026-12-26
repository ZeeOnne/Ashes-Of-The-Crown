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

/// Read-only inspection of one building type in a settlement: its role,
/// current standing, every development level, and the next action with its
/// live cost and requirements from the engine's assessment.
///
/// Resolves to `true` when the user asks to proceed with the next action.
class BuildingDetailDialog extends StatelessWidget {
  const BuildingDetailDialog({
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
    final building = settlement?.buildingOf(type);
    final currentLevel = building?.level ?? 0;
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

    final actions = <Widget>[
      GameButton(
        key: const Key('building-detail-close'),
        label: AppStrings.gameClose,
        onPressed: () => Navigator.of(context).pop(false),
      ),
      if (assessment.isAllowed && targetLevel != null)
        GameButton(
          key: const Key('building-detail-action'),
          label: isConstruct
              ? AppStrings.dialogProceedConstruct
              : AppStrings.dialogProceedUpgrade(targetLevel),
          icon: isConstruct ? Icons.add_rounded : Icons.arrow_upward_rounded,
          isPrimary: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
    ];

    return GameDialogFrame(
      title: definition.name,
      subtitle: '${definition.role.displayName}  ·  $settlementName',
      icon: buildingIcon(type),
      maxWidth: 640,
      actions: actions,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BuildingIconBadge(type: type, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  definition.description,
                  style: AppTextStyles.body(
                    size: 15.5,
                    color: AppColors.parchment,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const DialogSectionTitle(AppStrings.dialogCurrentEffects),
          if (building == null)
            Text(
              AppStrings.dialogNotBuilt,
              key: const Key('building-detail-standing'),
              style: AppTextStyles.body(
                size: 15.5,
                color: AppColors.parchmentMuted,
                height: 1.3,
              ),
            )
          else
            Column(
              key: const Key('building-detail-standing'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    LevelPips(
                      level: currentLevel,
                      maxLevel: definition.maxLevel,
                    ),
                    Text(
                      AppStrings.dialogLevelOf(
                        currentLevel,
                        definition.maxLevel,
                      ),
                      style: AppTextStyles.display(
                        size: 11.5,
                        weight: FontWeight.w700,
                        letterSpacing: 0.9,
                        color: AppColors.goldBright,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                EffectBulletList(
                  lines: levelEffectLines(
                    definition.levelDefinition(currentLevel),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 16),
          const DialogSectionTitle(AppStrings.dialogDevelopmentPath),
          for (final level in definition.levels) ...[
            _LevelRow(
              key: Key('detail-level-${level.level}'),
              definition: definition,
              level: level,
              isCurrent: level.level == currentLevel,
              isNext: level.level == (building == null ? 1 : currentLevel + 1),
            ),
            if (level.level != definition.maxLevel) const SizedBox(height: 6),
          ],
          const SizedBox(height: 16),
          DialogSectionTitle(
            isConstruct
                ? AppStrings.dialogNextStep
                : AppStrings.dialogEffectsTitle,
          ),
          if (targetLevel != null && assessment.targetLevelData != null) ...[
            Row(
              children: [
                Text(
                  AppStrings.dialogLevel(targetLevel),
                  style: AppTextStyles.display(
                    size: 13,
                    weight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: AppColors.goldPale,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    AppStrings.gameCostLine(
                      formatResourceList(assessment.cost),
                    ),
                    style: AppTextStyles.body(
                      size: 14.5,
                      color: AppColors.parchment,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            EffectBulletList(
              lines: levelEffectLines(assessment.targetLevelData!),
            ),
            const SizedBox(height: 10),
            const DialogSectionTitle(AppStrings.dialogCostTitle),
            CostBreakdown(
              cost: assessment.cost,
              shortfall: assessment.shortfall,
              owned:
                  state.playerById(playerId)?.resources ??
                  ResourceInventory.zero(),
              affordableKey: const Key('building-detail-affordable'),
            ),
            const SizedBox(height: 12),
            const DialogSectionTitle(AppStrings.dialogRequirementsTitle),
            RequirementChecklist(
              evaluations: assessment.requirementEvaluations,
            ),
            if (reason != null) ...[
              const SizedBox(height: 12),
              DialogNotice(
                key: const Key('building-detail-blocked'),
                message: reason,
              ),
            ],
          ] else
            const DialogNotice(
              message: AppStrings.gameMaxLevelReached,
              icon: Icons.verified_rounded,
              color: AppColors.ash,
            ),
          const SizedBox(height: 4),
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

class _LevelRow extends StatelessWidget {
  const _LevelRow({
    super.key,
    required this.definition,
    required this.level,
    required this.isCurrent,
    required this.isNext,
  });

  final BuildingDefinition definition;
  final BuildingLevelDefinition level;
  final bool isCurrent;
  final bool isNext;

  @override
  Widget build(BuildContext context) {
    final accent = isCurrent
        ? AppColors.gold
        : isNext
        ? AppColors.goldBright
        : AppColors.ash;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: isCurrent
            ? AppColors.gold.withValues(alpha: 0.10)
            : AppColors.ink.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: isCurrent
              ? AppColors.gold.withValues(alpha: 0.55)
              : AppColors.hairline,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.dialogLevel(level.level),
                  style: AppTextStyles.display(
                    size: 12,
                    weight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: accent,
                  ),
                ),
                if (isCurrent) ...[
                  const SizedBox(height: 2),
                  Text(
                    AppStrings.gameActiveLabel,
                    style: AppTextStyles.display(
                      size: 7.5,
                      weight: FontWeight.w700,
                      letterSpacing: 1.0,
                      color: AppColors.goldBright,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatResourceList(level.cost),
                  style: AppTextStyles.body(
                    size: 14,
                    weight: FontWeight.w600,
                    color: AppColors.goldPale,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  levelEffectSummary(level),
                  style: AppTextStyles.body(
                    size: 13.5,
                    color: AppColors.parchmentMuted,
                    height: 1.3,
                  ),
                ),
                if (level.level > 1) ...[
                  const SizedBox(height: 3),
                  Text(
                    'Requires: ${formatRequirementSummary(level.requirements)}',
                    style: AppTextStyles.body(
                      size: 13,
                      color: AppColors.ash,
                      height: 1.3,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
