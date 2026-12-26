import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';
import '../../application/new_game_controller.dart';
import '../../../game/presentation/widgets/game_panel.dart';
import 'setup_controls.dart';

/// Step 2 of New Game: review the campaign configuration before starting.
class SetupReviewStep extends StatelessWidget {
  const SetupReviewStep({super.key, required this.controller});

  final NewGameController controller;

  @override
  Widget build(BuildContext context) {
    final configuration = controller.buildConfiguration();
    if (configuration == null) {
      return GamePanel(
        title: AppStrings.setupReviewTitle,
        icon: Icons.fact_check_rounded,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SetupNote(
              text: AppStrings.setupValidationHeading,
              icon: Icons.error_outline_rounded,
              color: AppColors.danger,
            ),
            for (final error in controller.validationErrors) ...[
              const SizedBox(height: 6),
              Text(
                error,
                style: AppTextStyles.body(size: 15, color: AppColors.danger),
              ),
            ],
          ],
        ),
      );
    }

    // Generate the deterministic starting world so rulers can see the seat
    // each of them will begin in. Nothing is saved or mutated here.
    final preview = GameInitializer.initialize(configuration);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GamePanel(
          key: const Key('setup-review-summary'),
          title: AppStrings.setupSummaryTitle,
          icon: Icons.receipt_long_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: 170,
                    child: GameStatTile(
                      key: const Key('review-difficulty'),
                      label: AppStrings.setupSummaryDifficulty,
                      value: configuration.difficulty.displayName,
                      emphasize: true,
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: GameStatTile(
                      key: const Key('review-seed'),
                      label: AppStrings.setupSummarySeed,
                      value: '${configuration.seed}',
                      emphasize: true,
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: GameStatTile(
                      key: const Key('review-player-count'),
                      label: AppStrings.setupSummaryPlayers,
                      value: AppStrings.setupPlayerCountLabel(
                        configuration.playerCount,
                      ),
                      emphasize: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                configuration.difficulty.description,
                style: AppTextStyles.body(
                  size: 15,
                  color: AppColors.parchmentMuted,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 8),
              const SetupNote(text: AppStrings.setupDifficultyHint),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GamePanel(
          key: const Key('setup-review-turn-order'),
          title: AppStrings.setupTurnOrderTitle,
          icon: Icons.flag_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < configuration.players.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _ReviewPlayerRow(
                  key: Key('review-player-$i'),
                  order: i + 1,
                  player: configuration.players[i],
                  seat: preview.regionsOwnedBy(configuration.players[i].id),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        GamePanel(
          title: AppStrings.setupStartingDomainTitle,
          icon: Icons.balance_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppStrings.setupStartingDomainBody,
                style: AppTextStyles.body(
                  size: 15.5,
                  height: 1.4,
                  color: AppColors.parchment,
                ),
              ),
              const SizedBox(height: 10),
              const SetupNote(text: AppStrings.setupDoctrineNote),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReviewPlayerRow extends StatelessWidget {
  const _ReviewPlayerRow({
    super.key,
    required this.order,
    required this.player,
    required this.seat,
  });

  final int order;
  final PlayerProfile player;

  /// Regions owned by the player in the deterministic preview world.
  final List<Region> seat;

  @override
  Widget build(BuildContext context) {
    final faction = FactionCatalog.byId(player.factionId);
    final region = seat.isEmpty ? null : seat.first;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: cardDecoration,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.ink.withValues(alpha: 0.85),
              border: Border.all(color: AppColors.gold.withValues(alpha: 0.6)),
            ),
            child: Text(
              '$order',
              style: AppTextStyles.display(
                size: 14,
                weight: FontWeight.w700,
                color: AppColors.goldBright,
              ),
            ),
          ),
          const SizedBox(width: 12),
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
                      player.displayName,
                      style: AppTextStyles.display(
                        size: 16,
                        weight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: AppColors.goldPale,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.ink.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: AppColors.hairline),
                      ),
                      child: Text(
                        AppStrings.setupLocalHuman.toUpperCase(),
                        style: AppTextStyles.display(
                          size: 8.5,
                          weight: FontWeight.w700,
                          letterSpacing: 1.1,
                          color: AppColors.parchmentMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  faction.name,
                  style: AppTextStyles.body(
                    size: 15.5,
                    weight: FontWeight.w600,
                    color: AppColors.parchment,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${faction.domain.displayName}  ·  '
                  '${AppStrings.setupDoctrineLabel(faction.doctrine.name)}',
                  style: AppTextStyles.body(
                    size: 14,
                    color: AppColors.parchmentMuted,
                    height: 1.3,
                  ),
                ),
                if (region != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 1),
                        child: Icon(
                          Icons.place_rounded,
                          size: 14,
                          color: AppColors.gold,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          AppStrings.setupStartingSeat(
                            region.name,
                            region.terrain.displayName,
                          ),
                          style: AppTextStyles.body(
                            size: 14,
                            color: AppColors.goldBright,
                            height: 1.3,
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
      ),
    );
  }
}
