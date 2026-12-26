import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';
import '../game_formatting.dart';
import 'game_panel.dart';

/// Right column: projected production, upkeep, income, and treasury for the
/// next economic cycle, plus the round's turn order.
class EconomyPanel extends StatelessWidget {
  const EconomyPanel({super.key, required this.state, required this.domain});

  final GameState state;
  final PlayerDomain domain;

  @override
  Widget build(BuildContext context) {
    final economy = domain.economy;
    final shortfall = economy.maintenanceShortfall(domain.resources);
    final canSustain = shortfall.totalUnits == 0;
    final projection = projectedTreasury(domain);
    final productionText = economy.production.totalUnits == 0
        ? AppStrings.gameNoProduction
        : _joinSigned(economy.production, positiveOnly: true);
    final upkeepText = economy.maintenance.totalUnits == 0
        ? AppStrings.gameNoUpkeep
        : formatResourceList(economy.maintenance);
    final incomeText = economy.marketIncome == 0
        ? AppStrings.gameNoIncome
        : '+${economy.marketIncome} Crown';
    final netText = _netSummary(economy);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GamePanel(
          title: AppStrings.gameEconomyTitle,
          icon: Icons.balance_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppStrings.gameEconomyNextCycle.toUpperCase(),
                style: AppTextStyles.display(
                  size: 9.5,
                  weight: FontWeight.w700,
                  letterSpacing: 1.4,
                  color: AppColors.ash,
                ),
              ),
              const SizedBox(height: 9),
              _EconomyRow(
                label: AppStrings.gameProductionTitle,
                icon: Icons.add_circle_outline_rounded,
                iconColor: AppColors.sage,
                value: productionText,
                valueKey: const Key('production-summary'),
              ),
              _rowDivider,
              _EconomyRow(
                label: AppStrings.gameUpkeepTitle,
                icon: Icons.remove_circle_outline_rounded,
                iconColor: AppColors.emberBright,
                value: upkeepText,
                valueKey: const Key('upkeep-summary'),
              ),
              _rowDivider,
              _EconomyRow(
                label: AppStrings.gameIncomeTitle,
                icon: Icons.trending_up_rounded,
                iconColor: AppColors.gold,
                value: incomeText,
                valueKey: const Key('income-summary'),
              ),
              _rowDivider,
              _EconomyRow(
                label: AppStrings.gameNetTitle,
                icon: Icons.swap_vert_rounded,
                iconColor: AppColors.parchment,
                value: netText,
                valueKey: const Key('net-summary'),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: AppColors.ink.withValues(alpha: 0.66),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppColors.gold.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppStrings.gameProjectedTreasury.toUpperCase(),
                            style: AppTextStyles.display(
                              size: 9.5,
                              weight: FontWeight.w700,
                              letterSpacing: 1.3,
                              color: AppColors.ash,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${formatSigned(projection)} CR',
                            key: const Key('projected-treasury'),
                            style: AppTextStyles.display(
                              size: 22,
                              weight: FontWeight.w700,
                              height: 1.0,
                              color: canSustain && projection >= 0
                                  ? AppColors.goldBright
                                  : AppColors.danger,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.account_balance_rounded,
                      size: 22,
                      color: AppColors.gold,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 9),
              if (!canSustain)
                Container(
                  key: const Key('upkeep-warning'),
                  padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.danger.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 16,
                            color: AppColors.danger,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              AppStrings.gameMaintenanceWarning.toUpperCase(),
                              style: AppTextStyles.display(
                                size: 10,
                                weight: FontWeight.w700,
                                letterSpacing: 1.1,
                                color: AppColors.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        AppStrings.gameUpkeepShortfallDetail(
                          formatResourceList(shortfall),
                        ),
                        key: const Key('upkeep-warning-detail'),
                        style: AppTextStyles.body(
                          size: 13.5,
                          color: AppColors.parchment,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Row(
                  key: const Key('upkeep-ok'),
                  children: [
                    const Icon(
                      Icons.verified_rounded,
                      size: 14,
                      color: AppColors.sage,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        AppStrings.gameCanAfford,
                        style: AppTextStyles.body(
                          size: 13,
                          color: AppColors.sage,
                          height: 1.25,
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              Text(
                AppStrings.gameProjectionNote,
                style: AppTextStyles.body(
                  size: 12.5,
                  color: AppColors.ash,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GamePanel(
          title: AppStrings.gameTurnOrderTitle,
          icon: Icons.format_list_numbered_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < state.players.length; i++) ...[
                if (i > 0) const SizedBox(height: 6),
                _TurnOrderRow(
                  order: i + 1,
                  player: state.players[i],
                  active: i == state.activePlayerIndex,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static Widget get _rowDivider => Container(
    height: 1,
    margin: const EdgeInsets.symmetric(vertical: 8),
    color: AppColors.hairline.withValues(alpha: 0.7),
  );

  static String _joinSigned(
    ResourceInventory inventory, {
    bool positiveOnly = false,
  }) {
    final parts = <String>[];
    for (final type in ResourceType.values) {
      final amount = inventory[type];
      if (amount == 0) continue;
      parts.add('+$amount ${type.displayName}');
    }
    return parts.isEmpty ? AppStrings.gameNetNoChange : parts.join(', ');
  }

  static String _netSummary(DomainEconomy economy) {
    final parts = <String>[];
    for (final type in ResourceType.values) {
      final net = netPerCycle(economy, type);
      if (net == 0) continue;
      parts.add('${formatSigned(net)} ${type.displayName}');
    }
    return parts.isEmpty ? AppStrings.gameNetNoChange : parts.join(', ');
  }
}

class _EconomyRow extends StatelessWidget {
  const _EconomyRow({
    required this.label,
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.valueKey,
  });

  final String label;
  final IconData icon;
  final Color iconColor;
  final String value;
  final Key valueKey;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 15, color: iconColor),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label.toUpperCase(),
                style: AppTextStyles.display(
                  size: 10,
                  weight: FontWeight.w700,
                  letterSpacing: 1.1,
                  color: AppColors.parchmentMuted,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                key: valueKey,
                style: AppTextStyles.body(
                  size: 14.5,
                  color: AppColors.parchment,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TurnOrderRow extends StatelessWidget {
  const _TurnOrderRow({
    required this.order,
    required this.player,
    required this.active,
  });

  final int order;
  final PlayerState player;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 8, 9, 8),
      decoration: BoxDecoration(
        color: active
            ? AppColors.gold.withValues(alpha: 0.12)
            : AppColors.charcoal.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: active
              ? AppColors.goldBright.withValues(alpha: 0.8)
              : AppColors.hairline,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active
                  ? AppColors.gold
                  : AppColors.ink.withValues(alpha: 0.75),
              border: Border.all(
                color: active ? AppColors.goldPale : AppColors.hairline,
              ),
            ),
            child: Text(
              '$order',
              style: AppTextStyles.display(
                size: 10.5,
                weight: FontWeight.w700,
                color: active ? AppColors.ink : AppColors.parchmentMuted,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  player.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.display(
                    size: 13,
                    weight: FontWeight.w700,
                    letterSpacing: 0.3,
                    color: active ? AppColors.goldPale : AppColors.parchment,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  player.faction.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body(
                    size: 12.5,
                    color: AppColors.parchmentMuted,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
          if (active) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.gold,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                AppStrings.gameActiveLabel,
                style: AppTextStyles.display(
                  size: 8,
                  weight: FontWeight.w700,
                  letterSpacing: 1.0,
                  color: AppColors.ink,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
