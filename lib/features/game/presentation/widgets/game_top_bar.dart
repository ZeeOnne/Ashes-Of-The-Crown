import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';
import 'game_button.dart';

/// Dashboard header: active ruler identity, round badge, turn-order pips,
/// and the leave / end-turn actions.
class GameTopBar extends StatelessWidget {
  const GameTopBar({
    super.key,
    required this.state,
    required this.onLeave,
    required this.onEndTurn,
    this.onDiplomacy,
    this.onPolitics,
    this.canEndTurn = true,
  });

  final GameState state;
  final VoidCallback onLeave;
  final VoidCallback onEndTurn;
  final VoidCallback? onDiplomacy;
  final VoidCallback? onPolitics;

  /// Whether the local player may end the turn right now (networked play
  /// disables it while another ruler or a request is active).
  final bool canEndTurn;

  @override
  Widget build(BuildContext context) {
    final active = state.activePlayer;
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
          final identity = _ActiveIdentity(player: active);
          final roundBadge = _RoundBadge(round: state.round);
          final pips = _TurnOrderPips(state: state);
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
                key: const Key('leave-game-button'),
                label: AppStrings.gameLeave,
                icon: Icons.logout_rounded,
                dense: compact,
                onPressed: onLeave,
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
              if (onDiplomacy != null) ...[
                gap,
                Tooltip(
                  message: AppStrings.diplomacyTitle,
                  child: GameButton(
                    key: const Key('diplomacy-button'),
                    label: AppStrings.diplomacyTitle,
                    icon: Icons.handshake_rounded,
                    dense: compact,
                    onPressed: onDiplomacy,
                  ),
                ),
              ],
              if (onPolitics != null) ...[
                gap,
                Tooltip(
                  message: AppStrings.politicsTitle,
                  child: GameButton(
                    key: const Key('politics-button'),
                    label: AppStrings.politicsTitle,
                    icon: Icons.account_balance_rounded,
                    dense: compact,
                    onPressed: onPolitics,
                  ),
                ),
              ],
            ],
          );

          if (!compact) {
            return Row(
              children: [
                Expanded(child: identity),
                const SizedBox(width: 16),
                roundBadge,
                const SizedBox(width: 20),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [pips, const SizedBox(height: 6), turnLabel],
                ),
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
                  Expanded(child: identity),
                  const SizedBox(width: 10),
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
                        children: [pips, const SizedBox(width: 10), turnLabel],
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

class _ActiveIdentity extends StatelessWidget {
  const _ActiveIdentity({required this.player});

  final PlayerState player;

  @override
  Widget build(BuildContext context) {
    final initial = player.displayName.trim().isEmpty
        ? '?'
        : player.displayName.trim()[0].toUpperCase();
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const RadialGradient(
              colors: [Color(0xFF3A2C1C), Color(0xFF120E0A)],
            ),
            border: Border.all(
              color: AppColors.gold.withValues(alpha: 0.7),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.gold.withValues(alpha: 0.14),
                blurRadius: 10,
              ),
            ],
          ),
          child: Text(
            initial,
            style: AppTextStyles.display(
              size: 18,
              weight: FontWeight.w700,
              color: AppColors.goldBright,
            ),
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                AppStrings.gameKicker,
                style: AppTextStyles.display(
                  size: 9,
                  weight: FontWeight.w700,
                  letterSpacing: 2.2,
                  color: AppColors.gold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                player.displayName,
                key: const Key('active-player-name'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.display(
                  size: 19,
                  weight: FontWeight.w700,
                  letterSpacing: 0.6,
                  height: 1.1,
                  color: AppColors.goldPale,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${player.faction.name}  ·  ${player.faction.domain.displayName}',
                key: const Key('active-player-faction'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.body(
                  size: 13.5,
                  color: AppColors.parchmentMuted,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ],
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

class _TurnOrderPips extends StatelessWidget {
  const _TurnOrderPips({required this.state});

  final GameState state;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < state.players.length; i++)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Tooltip(
              message:
                  '${state.players[i].displayName} · '
                  '${state.players[i].faction.name}',
              child: _TurnPip(
                number: i + 1,
                active: i == state.activePlayerIndex,
                completed: i < state.activePlayerIndex && state.round >= 1,
              ),
            ),
          ),
      ],
    );
  }
}

class _TurnPip extends StatelessWidget {
  const _TurnPip({
    required this.number,
    required this.active,
    required this.completed,
  });

  final int number;
  final bool active;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Turn order position $number${active ? ', active' : ''}',
      child: Container(
        width: 25,
        height: 25,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active ? AppColors.gold : AppColors.ink.withValues(alpha: 0.7),
          border: Border.all(
            color: active
                ? AppColors.goldPale
                : completed
                ? AppColors.gold.withValues(alpha: 0.55)
                : AppColors.hairline,
            width: active ? 1.4 : 1.0,
          ),
          boxShadow: active
              ? [
                  BoxShadow(
                    color: AppColors.gold.withValues(alpha: 0.35),
                    blurRadius: 8,
                  ),
                ]
              : null,
        ),
        child: Text(
          '$number',
          style: AppTextStyles.display(
            size: 10.5,
            weight: FontWeight.w700,
            color: active ? AppColors.ink : AppColors.parchmentMuted,
          ),
        ),
      ),
    );
  }
}
