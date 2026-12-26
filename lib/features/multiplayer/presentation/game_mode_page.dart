import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../presentation/widgets/ember_backdrop.dart';
import '../../../presentation/widgets/ornamental_divider.dart';
import '../../new_game/presentation/new_game_page.dart';
import 'multiplayer_entry_page.dart';

/// Game mode selection: local hot-seat play or the online multiplayer entry.
///
/// Local Hot-seat reuses the existing New Game wizard. Online Multiplayer opens
/// a host/join entry screen that marks networking as unavailable.
class GameModeSelectionPage extends StatelessWidget {
  const GameModeSelectionPage({super.key});

  static const double _menuWidth = 460;
  static const int maxPlayers = 8;

  void _openNewGame(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const NewGamePage()));
  }

  void _openMultiplayerEntry(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const MultiplayerEntryPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: EmberBackdrop(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final available = math.max(0.0, constraints.maxWidth - 48);
              final menuWidth = math.min(_menuWidth, available);

              return Stack(
                children: [
                  Positioned.fill(
                    child: SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 20, 24, 56),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(height: 8),
                                Text(
                                  AppStrings.gameModeTitle,
                                  style: AppTextStyles.display(
                                    size: 20,
                                    weight: FontWeight.w700,
                                    letterSpacing: 1.6,
                                    color: AppColors.goldPale,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                OrnamentalDivider(width: menuWidth),
                                const SizedBox(height: 24),
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: menuWidth,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _ModeCard(
                                        key: const Key(
                                          'game-mode-local-hotseat',
                                        ),
                                        label: AppStrings.modeLocalHotSeat,
                                        detail:
                                            AppStrings.modeLocalHotSeatDetail(
                                              2,
                                              maxPlayers,
                                            ),
                                        icon: Icons.castle_rounded,
                                        isPrimary: true,
                                        onPressed: () => _openNewGame(context),
                                      ),
                                      const SizedBox(height: 12),
                                      _ModeCard(
                                        key: const Key(
                                          'game-mode-online-multiplayer',
                                        ),
                                        label: AppStrings.modeOnlineMultiplayer,
                                        detail:
                                            AppStrings.modeOnlineMultiplayerDetail(
                                              maxPlayers,
                                            ),
                                        icon: Icons.groups_2_rounded,
                                        onPressed: () =>
                                            _openMultiplayerEntry(context),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 14,
                    child: _ModeFooter(),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Single game mode option card.
class _ModeCard extends StatelessWidget {
  const _ModeCard({
    super.key,
    required this.label,
    required this.detail,
    required this.icon,
    this.isPrimary = false,
    required this.onPressed,
  });

  final String label;
  final String detail;
  final IconData icon;
  final bool isPrimary;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final surface = isPrimary
        ? AppColors.gold.withValues(alpha: 0.10)
        : AppColors.charcoal.withValues(alpha: 0.60);
    final border = isPrimary ? AppColors.goldBright : AppColors.hairline;
    return Semantics(
      button: true,
      label: '$label. $detail',
      child: Container(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(10),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.ink.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: border),
                    ),
                    child: Icon(icon, size: 26, color: AppColors.goldBright),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.display(
                            size: 16,
                            weight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: isPrimary
                                ? AppColors.goldBright
                                : AppColors.parchment,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body(
                            size: 13.5,
                            color: AppColors.parchmentMuted,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppColors.ash,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeFooter extends StatelessWidget {
  const _ModeFooter();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: Text(
          '${AppStrings.versionLabel} 1.0.0',
          style: AppTextStyles.display(
            size: 11,
            weight: FontWeight.w500,
            letterSpacing: 2.0,
            color: AppColors.ash,
          ),
        ),
      ),
    );
  }
}
