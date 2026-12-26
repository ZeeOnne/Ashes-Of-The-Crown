import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../presentation/widgets/ember_backdrop.dart';
import '../../game/presentation/widgets/game_button.dart';
import 'game_mode_page.dart';
import 'join_lobby_page.dart';
import 'lobby_creation_page.dart';
import 'widgets/networking_notice.dart';

/// Host/join entry for direct LAN multiplayer.
///
/// Hosting opens the lobby creation form which starts the authoritative LAN
/// server; joining opens the IP/port connection form.
class MultiplayerEntryPage extends StatelessWidget {
  const MultiplayerEntryPage({super.key});

  static const double _menuWidth = 520;

  void _openLobbyCreation(BuildContext context) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const LobbyCreationPage()));
  }

  void _openJoinLobby(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const JoinLobbyPage()));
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
                                const _EntryHeader(),
                                const SizedBox(height: 16),
                                const NetworkingNotice(),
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
                                      _EntryCard(
                                        key: const Key('multiplayer-host-game'),
                                        label: AppStrings.lobbyCreate,
                                        detail:
                                            'Host a game on this PC. Others '
                                            'join with the LAN address and '
                                            'port shown in your lobby.',
                                        icon: Icons.person_rounded,
                                        onPressed: () =>
                                            _openLobbyCreation(context),
                                      ),
                                      const SizedBox(height: 12),
                                      _EntryCard(
                                        key: const Key('multiplayer-join-game'),
                                        label: 'Join a game',
                                        detail:
                                            'Join a host on your local '
                                            'network by IP address and port.',
                                        icon: Icons.login_rounded,
                                        onPressed: () =>
                                            _openJoinLobby(context),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 24),
                                GameButton(
                                  key: const Key('multiplayer-back-button'),
                                  label: AppStrings.actionBack,
                                  icon: Icons.arrow_back_rounded,
                                  onPressed: () => Navigator.of(context).pop(),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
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

class _EntryHeader extends StatelessWidget {
  const _EntryHeader();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          AppStrings.modeOnlineMultiplayer,
          style: AppTextStyles.display(
            size: 22,
            weight: FontWeight.w700,
            letterSpacing: 1.4,
            color: AppColors.goldPale,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          AppStrings.modeOnlineMultiplayerDetail(
            GameModeSelectionPage.maxPlayers,
          ),
          textAlign: TextAlign.center,
          style: AppTextStyles.body(
            size: 14.5,
            color: AppColors.parchmentMuted,
            height: 1.3,
          ),
        ),
      ],
    );
  }
}

class _EntryCard extends StatelessWidget {
  const _EntryCard({
    super.key,
    required this.label,
    required this.detail,
    required this.icon,
    this.onPressed,
  });

  final String label;
  final String detail;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Semantics(
      button: enabled,
      label: '$label. $detail',
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.charcoal.withValues(alpha: enabled ? 0.60 : 0.30),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: enabled ? AppColors.gold : AppColors.hairline,
          ),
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
                      border: Border.all(color: AppColors.hairline),
                    ),
                    child: Icon(
                      icon,
                      size: 26,
                      color: enabled ? AppColors.goldBright : AppColors.ash,
                    ),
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
                            color: enabled
                                ? AppColors.goldBright
                                : AppColors.parchmentMuted,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body(
                            size: 13.5,
                            color: enabled
                                ? AppColors.parchment
                                : AppColors.ash,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (enabled)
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
