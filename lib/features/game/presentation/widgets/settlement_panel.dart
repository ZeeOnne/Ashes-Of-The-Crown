import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';
import 'building_cards.dart';
import 'game_button.dart';
import 'game_panel.dart';

/// Centre column: the selected settlement's ledger of standing buildings and
/// the building types available to construct.
class SettlementPanel extends StatelessWidget {
  const SettlementPanel({
    super.key,
    required this.state,
    required this.domain,
    required this.selectedSettlementId,
    required this.onSelectSettlement,
    required this.onManageSettlement,
    required this.onInspect,
    required this.onConstruct,
    required this.onUpgrade,
  });

  final GameState state;
  final PlayerDomain domain;
  final String? selectedSettlementId;
  final ValueChanged<String> onSelectSettlement;
  final ValueChanged<String> onManageSettlement;
  final void Function(String settlementId, BuildingType type) onInspect;
  final void Function(String settlementId, BuildingType type) onConstruct;
  final void Function(String settlementId, BuildingType type) onUpgrade;

  Settlement? _resolveSelected() {
    if (domain.settlements.isEmpty) return null;
    for (final settlement in domain.settlements) {
      if (settlement.id == selectedSettlementId) return settlement;
    }
    return domain.settlements.first;
  }

  @override
  Widget build(BuildContext context) {
    final settlement = _resolveSelected();
    return GamePanel(
      title: AppStrings.gameSettlementTitle,
      icon: Icons.castle_rounded,
      trailing: settlement == null
          ? null
          : GameCountBadge(count: settlement.buildingCount),
      child: settlement == null
          ? Text(
              AppStrings.gameNoSettlements,
              style: AppTextStyles.body(
                size: 15,
                color: AppColors.parchmentMuted,
              ),
            )
          : _SettlementBody(
              state: state,
              playerId: domain.playerId,
              settlements: domain.settlements,
              settlement: settlement,
              onSelectSettlement: onSelectSettlement,
              onManageSettlement: onManageSettlement,
              onInspect: onInspect,
              onConstruct: onConstruct,
              onUpgrade: onUpgrade,
            ),
    );
  }
}

class _SettlementBody extends StatelessWidget {
  const _SettlementBody({
    required this.state,
    required this.playerId,
    required this.settlements,
    required this.settlement,
    required this.onSelectSettlement,
    required this.onManageSettlement,
    required this.onInspect,
    required this.onConstruct,
    required this.onUpgrade,
  });

  final GameState state;
  final String playerId;
  final List<Settlement> settlements;
  final Settlement settlement;
  final ValueChanged<String> onSelectSettlement;
  final ValueChanged<String> onManageSettlement;
  final void Function(String settlementId, BuildingType type) onInspect;
  final void Function(String settlementId, BuildingType type) onConstruct;
  final void Function(String settlementId, BuildingType type) onUpgrade;

  @override
  Widget build(BuildContext context) {
    final region = state.world.regionById(settlement.regionId);
    final available = [
      for (final type in BuildingType.values)
        if (!settlement.hasBuilding(type)) type,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (settlements.length > 1) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final candidate in settlements)
                _SettlementTab(
                  key: Key('settlement-tab-${candidate.id}'),
                  settlement: candidate,
                  selected: candidate.id == settlement.id,
                  onTap: () => onSelectSettlement(candidate.id),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        _SettlementHeader(settlement: settlement, region: region),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerRight,
          child: GameButton(
            key: Key('manage-settlement-${settlement.id}'),
            label: AppStrings.gameManageSettlement,
            icon: Icons.manage_accounts_rounded,
            onPressed: () => onManageSettlement(settlement.id),
          ),
        ),
        const SizedBox(height: 14),
        GameSectionHeading(
          AppStrings.gameStandingBuildings,
          count: settlement.buildingCount,
        ),
        const SizedBox(height: 8),
        if (settlement.buildings.isEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
            decoration: cardDecoration,
            child: Text(
              AppStrings.gameNoBuildingsHere,
              style: AppTextStyles.body(
                size: 14,
                color: AppColors.parchmentMuted,
                height: 1.3,
              ),
            ),
          )
        else
          for (final building in settlement.buildings)
            StandingBuildingCard(
              key: Key('standing-${building.type.name}'),
              definition: BuildingCatalog.byType(building.type),
              building: building,
              assessment: ConstructionRules.assessUpgrade(
                state,
                playerId: playerId,
                settlementId: settlement.id,
                type: building.type,
              ),
              onInspect: () => onInspect(settlement.id, building.type),
              onUpgrade: () => onUpgrade(settlement.id, building.type),
            ),
        const SizedBox(height: 10),
        GameSectionHeading(
          AppStrings.gameAvailableBuildings,
          count: available.length,
        ),
        const SizedBox(height: 8),
        for (final type in available)
          AvailableBuildingCard(
            key: Key('available-${type.name}'),
            definition: BuildingCatalog.byType(type),
            assessment: ConstructionRules.assessConstruction(
              state,
              playerId: playerId,
              settlementId: settlement.id,
              type: type,
            ),
            onInspect: () => onInspect(settlement.id, type),
            onConstruct: () => onConstruct(settlement.id, type),
          ),
      ],
    );
  }
}

class _SettlementTab extends StatelessWidget {
  const _SettlementTab({
    super.key,
    required this.settlement,
    required this.selected,
    required this.onTap,
  });

  final Settlement settlement;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          color: selected
              ? AppColors.gold.withValues(alpha: 0.16)
              : AppColors.ink.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? AppColors.goldBright : AppColors.hairline,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              settlement.name,
              style: AppTextStyles.display(
                size: 12,
                weight: FontWeight.w700,
                letterSpacing: 0.5,
                color: selected ? AppColors.goldPale : AppColors.parchment,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SettlementHeader extends StatelessWidget {
  const _SettlementHeader({required this.settlement, required this.region});

  final Settlement settlement;
  final Region region;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.gold.withValues(alpha: 0.10),
            AppColors.charcoal.withValues(alpha: 0.75),
          ],
        ),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            settlement.name,
            key: const Key('settlement-name'),
            style: AppTextStyles.display(
              size: 18,
              weight: FontWeight.w700,
              letterSpacing: 0.5,
              color: AppColors.goldPale,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '${region.name}  ·  ${region.terrain.displayName} terrain',
            style: AppTextStyles.body(
              size: 14,
              color: AppColors.parchmentMuted,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _MiniStat(
                label: AppStrings.gameDevelopmentLabel,
                value: '${settlement.developmentLevel}',
                valueKey: const Key('settlement-development-value'),
              ),
              _MiniStat(
                label: AppStrings.gameBuildingsLabel,
                value: '${settlement.buildingCount}',
                valueKey: const Key('settlement-buildings-value'),
              ),
              _MiniStat(
                label: AppStrings.gameAssetValueLabel,
                value: '${settlement.assetValue} CR',
                valueKey: const Key('settlement-asset-value'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.valueKey,
  });

  final String label;
  final String value;
  final Key valueKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label.toUpperCase(),
            style: AppTextStyles.display(
              size: 8.5,
              weight: FontWeight.w600,
              letterSpacing: 1.1,
              color: AppColors.ash,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            value,
            key: valueKey,
            style: AppTextStyles.display(
              size: 12,
              weight: FontWeight.w700,
              color: AppColors.goldBright,
            ),
          ),
        ],
      ),
    );
  }
}
