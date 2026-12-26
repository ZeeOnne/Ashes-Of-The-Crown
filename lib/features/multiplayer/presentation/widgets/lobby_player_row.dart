import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';
import '../../../game/presentation/widgets/game_button.dart';
import '../../../new_game/presentation/widgets/faction_picker.dart';
import '../../application/lobby_controller.dart';

/// One player's row inside the lobby: identity, faction, readiness.
class LobbyPlayerRow extends StatelessWidget {
  const LobbyPlayerRow({
    super.key,
    required this.controller,
    required this.player,
    required this.slotNumber,
  });

  final LobbyController controller;
  final LobbyPlayer player;
  final int slotNumber;

  bool get isHost => controller.isHost(player.playerId);
  bool get isLocal => player.playerId == controller.localPlayerId;

  @override
  Widget build(BuildContext context) {
    final faction = player.factionId == null
        ? null
        : FactionCatalog.byId(player.factionId!);
    // Each PC controls only its own resident's faction and readiness. Other
    // rows are read-only snapshots received from the authoritative host; the
    // host may additionally remove a remote guest from the lobby.
    final editable = isLocal;
    final canKick = controller.isHosting && !isLocal && !isHost;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 11),
      decoration: BoxDecoration(
        color: AppColors.charcoal.withValues(alpha: 0.60),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.ink.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.gold.withValues(alpha: 0.5)),
            ),
            child: Text(
              '$slotNumber',
              style: AppTextStyles.display(
                size: 13,
                weight: FontWeight.w700,
                color: AppColors.goldBright,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        player.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.display(
                          size: 15,
                          weight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: AppColors.goldPale,
                        ),
                      ),
                    ),
                    if (isHost) ...[const SizedBox(width: 8), _HostBadge()],
                    if (isLocal) ...[const SizedBox(width: 8), _LocalBadge()],
                    if (canKick) ...[
                      const SizedBox(width: 6),
                      Tooltip(
                        message: AppStrings.lobbyRemovePlayer,
                        child: InkWell(
                          key: Key('lobby-kick-${player.playerId}'),
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => controller.removePlayer(player.playerId),
                          child: const Padding(
                            padding: EdgeInsets.all(3),
                            child: Icon(
                              Icons.person_remove_rounded,
                              size: 18,
                              color: AppColors.danger,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: faction == null
                          ? _NoFaction(
                              player: player,
                              controller: controller,
                              enabled: editable,
                            )
                          : FactionPicker(
                              key: editable
                                  ? const Key('lobby-player-faction-picker')
                                  : null,
                              value: faction.id,
                              isTakenByOther: (candidate) =>
                                  controller.state.takenFactions.contains(
                                    candidate,
                                  ) &&
                                  candidate != player.factionId,
                              holderDisplayName: (_) => null,
                              enabled: editable,
                              onChanged: (selected) => controller.assignFaction(
                                player.playerId,
                                selected,
                              ),
                            ),
                    ),
                    const SizedBox(width: 10),
                    _ReadinessChip(
                      key: editable
                          ? const Key('lobby-player-readiness-toggle')
                          : null,
                      ready: player.ready,
                      onToggle: editable
                          ? () => controller.setReady(
                              player.playerId,
                              !player.ready,
                            )
                          : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HostBadge extends StatelessWidget {
  const _HostBadge();

  @override
  Widget build(BuildContext context) {
    return Icon(Icons.shield_rounded, size: 12, color: AppColors.goldBright);
  }
}

class _LocalBadge extends StatelessWidget {
  const _LocalBadge();

  @override
  Widget build(BuildContext context) {
    return _Badge('(${AppStrings.lobbyYou})', AppColors.sage);
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.6), width: 0.8),
      ),
      child: Text(
        label,
        style: AppTextStyles.display(
          size: 8.5,
          weight: FontWeight.w700,
          letterSpacing: 0.8,
          color: color,
        ),
      ),
    );
  }
}

class _ReadinessChip extends StatelessWidget {
  const _ReadinessChip({super.key, required this.ready, this.onToggle});

  final bool ready;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    return GameButton(
      label: ready ? AppStrings.lobbyReady : AppStrings.lobbyNotReady,
      icon: ready ? Icons.check_circle_rounded : Icons.hourglass_top_rounded,
      onPressed: onToggle,
      dense: true,
    );
  }
}

/// Placeholder for a player who has not chosen a faction yet.
class _NoFaction extends StatelessWidget {
  const _NoFaction({
    required this.player,
    required this.controller,
    this.enabled = true,
  });

  final LobbyPlayer player;
  final LobbyController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return GameButton(
      key: enabled ? const Key('lobby-player-choose-faction') : null,
      label: 'Choose faction',
      icon: Icons.shield_rounded,
      onPressed: enabled
          ? () {
              // The host always has a faction in this preview; this path guards
              // any future player that joins without one.
              showDialog<void>(
                context: context,
                builder: (_) => _FactionListDialog(
                  value: player.factionId ?? FactionId.values.first,
                  onSelected: (selected) =>
                      controller.assignFaction(player.playerId, selected),
                ),
              );
            }
          : null,
    );
  }
}

/// Compact faction list used when a player has no faction yet.
class _FactionListDialog extends StatelessWidget {
  const _FactionListDialog({required this.value, required this.onSelected});

  final FactionId value;
  final ValueChanged<FactionId> onSelected;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.shield_rounded, color: AppColors.gold),
              title: Text(
                AppStrings.setupFactionChoose,
                style: AppTextStyles.display(
                  size: 15,
                  weight: FontWeight.w700,
                  color: AppColors.goldPale,
                ),
              ),
            ),
            ...FactionCatalog.all.map((faction) {
              final selected = faction.id == value;
              return ListTile(
                key: Key('lobby-faction-list-${faction.id.name}'),
                leading: Icon(
                  _emblemOf(faction.id),
                  color: selected ? AppColors.goldBright : AppColors.ash,
                ),
                title: Text(
                  faction.name,
                  style: AppTextStyles.body(
                    size: 14,
                    color: selected
                        ? AppColors.goldBright
                        : AppColors.parchment,
                  ),
                ),
                trailing: selected
                    ? const Icon(
                        Icons.check_rounded,
                        color: AppColors.goldBright,
                      )
                    : null,
                onTap: () {
                  onSelected(faction.id);
                  Navigator.of(context).pop();
                },
              );
            }),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  IconData _emblemOf(FactionId id) {
    switch (id) {
      case FactionId.houseValtherion:
        return Icons.account_balance_wallet_rounded;
      case FactionId.houseDravenhold:
        return Icons.shield_rounded;
      case FactionId.houseElarion:
        return Icons.handshake_rounded;
      case FactionId.houseThornwyck:
        return Icons.grass_rounded;
      case FactionId.houseBlackmere:
        return Icons.factory_rounded;
      case FactionId.houseVeyr:
        return Icons.directions_boat_rounded;
      case FactionId.houseNocteris:
        return Icons.remove_red_eye_rounded;
      case FactionId.houseSolmaren:
        return Icons.school_rounded;
    }
  }
}
