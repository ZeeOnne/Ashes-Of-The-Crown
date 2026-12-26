import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';
import 'game_button.dart';

/// Top bar shared by the settlement management and construction ledger pages.
///
/// Mirrors the dashboard header's round badge and end-turn action, replacing
/// the leave action with a navigation back to the player's dashboard.
class ManagementTopBar extends StatelessWidget {
  const ManagementTopBar({
    super.key,
    required this.state,
    required this.title,
    required this.onBack,
    required this.onEndTurn,
    this.canEndTurn = true,
  });

  final GameState state;
  final String title;
  final VoidCallback onBack;
  final VoidCallback onEndTurn;
  final bool canEndTurn;

  @override
  Widget build(BuildContext context) {
    final activeIndex = state.activePlayerIndex;
    final isLast = state.isLastPlayerOfRound;
    final nextPlayer = state.players[(activeIndex + 1) % state.players.length];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.ink.withValues(alpha: 0.94),
            AppColors.ink.withValues(alpha: 0.70),
          ],
        ),
        border: Border(
          bottom: BorderSide(color: AppColors.gold.withValues(alpha: 0.28)),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 1020;
          final titleWidget = Text(
            title.toUpperCase(),
            key: const Key('management-title'),
            style: AppTextStyles.display(
              size: 18,
              weight: FontWeight.w700,
              letterSpacing: 0.5,
              color: AppColors.goldPale,
            ),
          );
          final roundBadge = _RoundBadge(round: state.round);
          final turnLabel = Text(
            AppStrings.gameTurnOf(activeIndex + 1, state.playerCount),
            key: const Key('turn-position'),
            style: AppTextStyles.body(
              size: 13,
              color: AppColors.parchmentMuted,
              height: 1.2,
            ),
          );
          const gap = SizedBox(width: 8);
          final actions = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GameButton(
                key: const Key('management-back'),
                label: AppStrings.actionBack,
                icon: Icons.arrow_back_rounded,
                autofocus: true,
                dense: compact,
                onPressed: onBack,
              ),
              gap,
              Tooltip(
                message: isLast
                    ? AppStrings.gameClosesRound(state.round)
                    : AppStrings.gameNextPlayer(nextPlayer.displayName),
                child: GameButton(
                  key: const Key('end-turn-button'),
                  label: isLast
                      ? AppStrings.gameEndTurnResolve
                      : AppStrings.gameEndTurn,
                  icon: isLast
                      ? Icons.autorenew_rounded
                      : Icons.skip_next_rounded,
                  isPrimary: true,
                  dense: compact,
                  onPressed: canEndTurn ? onEndTurn : null,
                ),
              ),
            ],
          );

          if (!compact) {
            return Row(
              children: [
                const SizedBox(width: 16),
                Expanded(child: titleWidget),
                const SizedBox(width: 20),
                roundBadge,
                const SizedBox(width: 20),
                actions,
              ],
            );
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: titleWidget),
                  roundBadge,
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      reverse: true,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [turnLabel],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  actions,
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RoundBadge extends StatelessWidget {
  const _RoundBadge({required this.round});

  final int round;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.5)),
        boxShadow: [
          BoxShadow(
            color: AppColors.gold.withValues(alpha: 0.08),
            blurRadius: 10,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.hourglass_bottom_rounded,
            size: 15,
            color: AppColors.gold,
          ),
          const SizedBox(width: 7),
          Text(
            AppStrings.gameRoundLabel(round),
            key: const Key('round-label'),
            style: AppTextStyles.display(
              size: 14.5,
              weight: FontWeight.w700,
              letterSpacing: 0.8,
              color: AppColors.goldBright,
            ),
          ),
        ],
      ),
    );
  }
}
