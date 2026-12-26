import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';
import '../game_formatting.dart';
import 'game_panel.dart';
import 'resource_visuals.dart';

/// Left column: owned regions with seats and regional yields, plus aggregate
/// domain statistics.
class DomainOverviewPanel extends StatelessWidget {
  const DomainOverviewPanel({
    super.key,
    required this.state,
    required this.domain,
  });

  final GameState state;
  final PlayerDomain domain;

  @override
  Widget build(BuildContext context) {
    final statistics = domain.statistics;
    return GamePanel(
      title: AppStrings.gameDomainLedgerTitle,
      icon: Icons.landscape_rounded,
      trailing: GameCountBadge(count: domain.regions.length),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (domain.regions.isEmpty)
            Text(
              'Your domain holds no regions.',
              style: AppTextStyles.body(
                size: 15,
                color: AppColors.parchmentMuted,
              ),
            )
          else
            for (var i = 0; i < domain.regions.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _RegionCard(
                region: domain.regions[i],
                seat: _seatIn(domain.regions[i].id),
              ),
            ],
          const SizedBox(height: 12),
          const GameSectionHeading(AppStrings.gameStatisticsTitle),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = ((constraints.maxWidth - 8) / 2).clamp(
                100.0,
                220.0,
              );
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _stat(
                    width,
                    'stat-regions',
                    AppStrings.gameRegionsLabel,
                    '${statistics.regionCount}',
                  ),
                  _stat(
                    width,
                    'stat-settlements',
                    AppStrings.gameSettlementsLabel,
                    '${statistics.settlementCount}',
                  ),
                  _stat(
                    width,
                    'stat-buildings',
                    AppStrings.gameBuildingsLabel,
                    '${statistics.buildingCount}',
                  ),
                  _stat(
                    width,
                    'stat-development',
                    AppStrings.gameDevelopmentLabel,
                    '${statistics.developmentLevel}',
                  ),
                  _stat(
                    width,
                    'stat-defence',
                    AppStrings.gameDefenceLabel,
                    '${statistics.defence}',
                  ),
                  _stat(
                    width,
                    'stat-research',
                    AppStrings.gameResearchLabel,
                    '${statistics.researchCapacity}',
                  ),
                  _stat(
                    width,
                    'stat-asset',
                    AppStrings.gameAssetValueLabel,
                    '${statistics.assetValue} CR',
                  ),
                  _stat(
                    width,
                    'stat-total-value',
                    AppStrings.gameTotalValueLabel,
                    '${statistics.totalEconomicValue} CR',
                    emphasize: true,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 14,
                  color: AppColors.ash,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  AppStrings.gameRegionYieldNote,
                  style: AppTextStyles.body(
                    size: 12.5,
                    height: 1.3,
                    color: AppColors.ash,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Settlement? _seatIn(RegionId regionId) {
    for (final settlement in domain.settlements) {
      if (settlement.regionId == regionId) return settlement;
    }
    return null;
  }

  Widget _stat(
    double width,
    String keyName,
    String label,
    String value, {
    bool emphasize = false,
  }) {
    return SizedBox(
      width: width,
      child: GameStatTile(
        key: Key(keyName),
        label: label,
        value: value,
        emphasize: emphasize,
      ),
    );
  }
}

class _RegionCard extends StatelessWidget {
  const _RegionCard({required this.region, required this.seat});

  final Region region;
  final Settlement? seat;

  @override
  Widget build(BuildContext context) {
    final yields = resourceEntries(region.resourceYield);
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
      decoration: cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppColors.ink.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: AppColors.gold.withValues(alpha: 0.3),
                  ),
                ),
                child: Icon(
                  terrainIcon(region.terrain),
                  size: 17,
                  color: AppColors.gold,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      region.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.display(
                        size: 14.5,
                        weight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: AppColors.goldPale,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${region.terrain.displayName} terrain',
                      style: AppTextStyles.body(
                        size: 13.5,
                        color: AppColors.parchmentMuted,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            AppStrings.gameSeatLine(seat?.name ?? '—'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body(
              size: 13.5,
              color: AppColors.parchment,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 7),
          Wrap(
            spacing: 6,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${AppStrings.gameRegionYieldLabel}:',
                style: AppTextStyles.body(
                  size: 12.5,
                  color: AppColors.ash,
                  height: 1.2,
                ),
              ),
              if (yields.isEmpty)
                Text(
                  'None',
                  style: AppTextStyles.body(
                    size: 12.5,
                    color: AppColors.parchmentMuted,
                    height: 1.2,
                  ),
                )
              else
                for (final entry in yields)
                  ResourceChip(type: entry.type, amount: entry.amount),
            ],
          ),
        ],
      ),
    );
  }
}
