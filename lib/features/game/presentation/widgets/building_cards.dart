import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';
import '../game_formatting.dart';
import 'building_visuals.dart';
import 'game_button.dart';
import 'game_panel.dart';

/// A building standing in the selected settlement with its current level,
/// effects, and an upgrade action gated by the engine's assessment.
class StandingBuildingCard extends StatelessWidget {
  const StandingBuildingCard({
    super.key,
    required this.definition,
    required this.building,
    required this.assessment,
    required this.onInspect,
    required this.onUpgrade,
  });

  final BuildingDefinition definition;
  final Building building;
  final BuildingActionAssessment assessment;
  final VoidCallback onInspect;
  final VoidCallback onUpgrade;

  @override
  Widget build(BuildContext context) {
    return _BuildingCardLayout(
      definition: definition,
      assessment: assessment,
      leading: Wrap(
        spacing: 6,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          LevelPips(level: building.level, maxLevel: definition.maxLevel),
          Text(
            AppStrings.dialogLevelOf(building.level, definition.maxLevel),
            key: Key('level-${definition.type.name}'),
            style: AppTextStyles.display(
              size: 9,
              weight: FontWeight.w600,
              letterSpacing: 0.7,
              color: AppColors.parchmentMuted,
            ),
          ),
        ],
      ),
      costLine: null,
      effectSummary: levelEffectSummary(BuildingCatalog.levelOf(building)),
      actionKey: Key('upgrade-${definition.type.name}'),
      blockedKey: Key('blocked-upgrade-${definition.type.name}'),
      actionLabel: AppStrings.gameUpgrade,
      actionIcon: Icons.arrow_upward_rounded,
      onInspect: onInspect,
      onAction: onUpgrade,
    );
  }
}

/// A building type that is not yet present in the selected settlement. Its
/// construct action is enabled only when the engine assessment allows it.
class AvailableBuildingCard extends StatelessWidget {
  const AvailableBuildingCard({
    super.key,
    required this.definition,
    required this.assessment,
    required this.onInspect,
    required this.onConstruct,
  });

  final BuildingDefinition definition;
  final BuildingActionAssessment assessment;
  final VoidCallback onInspect;
  final VoidCallback onConstruct;

  @override
  Widget build(BuildContext context) {
    return _BuildingCardLayout(
      definition: definition,
      assessment: assessment,
      leading: null,
      costLine: AppStrings.gameCostLine(formatResourceList(assessment.cost)),
      effectSummary: levelEffectSummary(definition.construction),
      actionKey: Key('construct-${definition.type.name}'),
      blockedKey: Key('blocked-construct-${definition.type.name}'),
      actionLabel: AppStrings.gameConstruct,
      actionIcon: Icons.add_rounded,
      onInspect: onInspect,
      onAction: onConstruct,
    );
  }
}

class _BuildingCardLayout extends StatelessWidget {
  const _BuildingCardLayout({
    required this.definition,
    required this.assessment,
    required this.leading,
    required this.costLine,
    required this.effectSummary,
    required this.actionKey,
    required this.blockedKey,
    required this.actionLabel,
    required this.actionIcon,
    required this.onInspect,
    required this.onAction,
  });

  final BuildingDefinition definition;
  final BuildingActionAssessment assessment;
  final Widget? leading;
  final String? costLine;
  final String effectSummary;
  final Key actionKey;
  final Key blockedKey;
  final String actionLabel;
  final IconData actionIcon;
  final VoidCallback onInspect;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final reason = blockedReason(assessment);
    final blockedColor =
        assessment.blockingError == ConstructionError.maximumLevelReached
        ? AppColors.ash
        : AppColors.emberBright;
    final info = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BuildingIconBadge(type: definition.type, size: 40),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    definition.name,
                    style: AppTextStyles.display(
                      size: 15.5,
                      weight: FontWeight.w700,
                      letterSpacing: 0.3,
                      color: AppColors.parchment,
                    ),
                  ),
                  ?leading,
                ],
              ),
              if (costLine != null) ...[
                const SizedBox(height: 3),
                Text(
                  costLine!,
                  style: AppTextStyles.body(
                    size: 13.5,
                    weight: FontWeight.w600,
                    color: AppColors.goldPale,
                    height: 1.3,
                  ),
                ),
              ],
              const SizedBox(height: 3),
              Text(
                effectSummary,
                style: AppTextStyles.body(
                  size: 13.5,
                  color: AppColors.parchmentMuted,
                  height: 1.3,
                ),
              ),
              if (reason != null) ...[
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.lock_outline_rounded,
                        size: 13,
                        color: blockedColor,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        reason,
                        key: blockedKey,
                        style: AppTextStyles.body(
                          size: 13,
                          color: blockedColor,
                          height: 1.25,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );

    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GameButton(
          key: Key('inspect-${definition.type.name}'),
          label: AppStrings.gameInspect,
          icon: Icons.search_rounded,
          dense: true,
          onPressed: onInspect,
        ),
        const SizedBox(width: 8),
        GameButton(
          key: actionKey,
          label: actionLabel,
          icon: actionIcon,
          isPrimary: true,
          dense: true,
          onPressed: assessment.isAllowed ? onAction : null,
        ),
      ],
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: cardDecoration,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 470;
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerRight, child: buttons),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: info),
              const SizedBox(width: 10),
              buttons,
            ],
          );
        },
      ),
    );
  }
}
