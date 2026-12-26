import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';
import '../../application/game_controller.dart';
import '../game_formatting.dart';
import '../widgets/game_button.dart';
import '../widgets/game_dialog_frame.dart';

/// Shown after the final ruler ends their turn: the full economic outcome of
/// the completed round for every player, including any emergency liquidation.
class EconomicReportDialog extends StatelessWidget {
  const EconomicReportDialog({super.key, required this.summary, this.state});

  final RoundSummary summary;

  /// Optional post-resolution state used only to resolve settlement names for
  /// liquidation lines.
  final GameState? state;

  @override
  Widget build(BuildContext context) {
    final nextRound = summary.nextRound;
    return GameDialogFrame(
      title: AppStrings.economicReportTitle(summary.completedRound),
      subtitle: AppStrings.economicReportSubtitle(
        nextRound,
        summary.nextPlayerName,
      ),
      icon: Icons.receipt_long_rounded,
      maxWidth: 700,
      actions: [
        GameButton(
          key: const Key('economic-report-continue'),
          label: AppStrings.gameRoundAdvances(nextRound),
          icon: Icons.arrow_forward_rounded,
          isPrimary: true,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < summary.players.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _PlayerReportCard(
              key: Key('economic-player-$i'),
              summary: summary.players[i],
              state: state,
            ),
          ],
        ],
      ),
    );
  }
}

class _PlayerReportCard extends StatelessWidget {
  const _PlayerReportCard({
    super.key,
    required this.summary,
    required this.state,
  });

  final PlayerEconomySummary summary;
  final GameState? state;

  String _settlementName(String settlementId) {
    final current = state;
    if (current == null) return settlementId;
    return current.settlementById(settlementId)?.name ?? settlementId;
  }

  @override
  Widget build(BuildContext context) {
    final report = summary.report;
    final before = report.resourcesBefore;
    final after = report.resourcesAfter;
    final netParts = <String>[];
    for (final type in ResourceType.values) {
      final delta = after[type] - before[type];
      if (delta == 0) continue;
      netParts.add(formatSignedAmount(type, delta));
    }
    final net = netParts.isEmpty
        ? AppStrings.gameNetNoChange
        : netParts.join(', ');
    final trimmedName = summary.playerName.trim();
    final initial = trimmedName.isEmpty ? '?' : trimmedName[0].toUpperCase();
    final crisis = report.hadMaintenanceCrisis;
    final treasuryDelta =
        after[ResourceType.crown] - before[ResourceType.crown];

    return Container(
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
      decoration: BoxDecoration(
        color: crisis
            ? AppColors.danger.withValues(alpha: 0.07)
            : AppColors.charcoal.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: crisis
              ? AppColors.danger.withValues(alpha: 0.6)
              : AppColors.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.ink.withValues(alpha: 0.8),
                  border: Border.all(
                    color: AppColors.gold.withValues(alpha: 0.55),
                  ),
                ),
                child: Text(
                  initial,
                  style: AppTextStyles.display(
                    size: 13,
                    weight: FontWeight.w700,
                    color: AppColors.goldBright,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      summary.playerName,
                      style: AppTextStyles.display(
                        size: 15.5,
                        weight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: AppColors.goldPale,
                      ),
                    ),
                    Text(
                      summary.factionName,
                      style: AppTextStyles.body(
                        size: 13,
                        color: AppColors.parchmentMuted,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              if (crisis)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.danger,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    AppStrings.economicReportCrisisHeadline.toUpperCase(),
                    style: AppTextStyles.display(
                      size: 8.5,
                      weight: FontWeight.w700,
                      letterSpacing: 1.1,
                      color: AppColors.parchment,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          _ReportRow(
            label: AppStrings.economicReportProduction,
            value: formatResourceList(
              report.production,
              zeroLabel: AppStrings.gameNoProduction,
            ),
            valueColor: AppColors.sage,
          ),
          _ReportRow(
            label: AppStrings.economicReportUpkeep,
            value: formatResourceList(
              report.maintenance,
              zeroLabel: AppStrings.gameNoUpkeep,
            ),
            valueColor: AppColors.emberBright,
          ),
          _ReportRow(
            label: AppStrings.economicReportIncome,
            value: report.marketIncome == 0
                ? AppStrings.gameNoIncome
                : '+${report.marketIncome} Crown',
            valueColor: AppColors.goldBright,
          ),
          _ReportRow(
            label: AppStrings.economicReportNet,
            value: net,
            valueKey: Key('report-net-${summary.playerId}'),
            valueColor: treasuryDelta < 0
                ? AppColors.emberBright
                : AppColors.parchment,
          ),
          Container(
            height: 1,
            margin: const EdgeInsets.symmetric(vertical: 7),
            color: AppColors.hairline.withValues(alpha: 0.7),
          ),
          _ReportRow(
            label: AppStrings.economicReportTreasury,
            value:
                '${before[ResourceType.crown]} → '
                '${after[ResourceType.crown]} CR',
            valueKey: Key('report-treasury-${summary.playerId}'),
            valueColor: AppColors.goldPale,
            emphasize: true,
          ),
          const SizedBox(height: 4),
          Text(
            AppStrings.economicReportResourcesAfter.toUpperCase(),
            style: AppTextStyles.display(
              size: 9,
              weight: FontWeight.w700,
              letterSpacing: 1.3,
              color: AppColors.ash,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            formatResourceList(
              after,
              zeroLabel: AppStrings.dialogRequirementNone,
            ),
            key: Key('report-resources-${summary.playerId}'),
            style: AppTextStyles.body(
              size: 14,
              color: AppColors.parchment,
              height: 1.3,
            ),
          ),
          if (crisis) ...[
            const SizedBox(height: 10),
            Container(
              key: Key('report-crisis-${summary.playerId}'),
              padding: const EdgeInsets.fromLTRB(11, 9, 11, 10),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: AppColors.danger.withValues(alpha: 0.55),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    AppStrings.economicReportCrisisBody(
                      formatResourceList(report.maintenanceShortfall),
                    ),
                    style: AppTextStyles.body(
                      size: 14,
                      color: AppColors.parchment,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final liquidation in report.liquidations) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 3),
                          child: Icon(
                            Icons.gavel_rounded,
                            size: 13,
                            color: AppColors.danger,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            AppStrings.economicReportLiquidation(
                              '${BuildingCatalog.byType(liquidation.buildingType).name} '
                              '(Lv ${liquidation.buildingLevel})',
                              _settlementName(liquidation.settlementId),
                              liquidation.proceeds,
                            ),
                            style: AppTextStyles.body(
                              size: 14,
                              color: AppColors.parchment,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                  ],
                ],
              ),
            ),
          ] else ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.verified_rounded,
                  size: 13,
                  color: AppColors.sage,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    AppStrings.economicReportSolventNote,
                    style: AppTextStyles.body(
                      size: 13,
                      color: AppColors.sage,
                      height: 1.25,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ReportRow extends StatelessWidget {
  const _ReportRow({
    required this.label,
    required this.value,
    required this.valueColor,
    this.valueKey,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final Color valueColor;
  final Key? valueKey;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label.toUpperCase(),
              style: AppTextStyles.display(
                size: 9.5,
                weight: FontWeight.w700,
                letterSpacing: 1.1,
                color: AppColors.parchmentMuted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              key: valueKey,
              style: AppTextStyles.body(
                size: emphasize ? 16 : 14.5,
                weight: emphasize ? FontWeight.w700 : FontWeight.w500,
                color: valueColor,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
