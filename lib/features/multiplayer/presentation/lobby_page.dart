import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../game_engine/game_engine.dart';
import '../../game/application/game_controller.dart';
import '../../game/presentation/game_page.dart';
import '../../game/presentation/widgets/game_button.dart';
import '../../game/presentation/widgets/game_dialog_frame.dart';
import '../../game/presentation/widgets/game_panel.dart';
import '../../new_game/presentation/widgets/setup_controls.dart';
import '../../../presentation/widgets/ember_backdrop.dart';

import 'dart:async';

import 'widgets/networking_notice.dart';
import '../application/lobby_controller.dart';
import 'widgets/lobby_player_row.dart';

/// The lobby screen: lobby identity, host, LAN connection details, player
/// list, slots, readiness, and host-controlled start/close actions.
///
/// Every action delegates to [LobbyController], which enforces rules through
/// the existing [Lobby] domain operations on the host. Clients see live
/// server broadcasts and can only control their own faction/readiness.
class LobbyPage extends StatefulWidget {
  const LobbyPage({
    super.key,
    this.controller,
    this.config,
    this.initialState,
    this.disposeProvidedController = false,
  }) : assert(
         controller == null || (config == null && initialState == null),
         'Provide either a controller or lobby creation inputs, not both.',
       ),
       assert(
         !disposeProvidedController || controller != null,
         'disposeProvidedController requires a provided controller.',
       );

  /// Optional controller; the page creates and owns one when omitted.
  final LobbyController? controller;

  /// Configuration used when the page owns its controller.
  final LobbyCreationConfig? config;

  /// Initial lobby snapshot used when the page owns its controller.
  final LobbyState? initialState;

  /// Whether a provided controller (and its network session) is owned by the
  /// page's route and should be disposed with it.
  final bool disposeProvidedController;

  @override
  State<LobbyPage> createState() => _LobbyPageState();
}

class _LobbyPageState extends State<LobbyPage> {
  late final LobbyController _controller;
  late final bool _ownsController;
  late final VoidCallback _listener;
  bool _gameOpened = false;
  bool _endedDialogShown = false;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    final provided = widget.controller;
    if (provided != null) {
      _controller = provided;
    } else {
      _controller = LobbyController(
        config:
            widget.config ??
            const LobbyCreationConfig(
              lobbyId: 'local-lobby',
              hostId: 'local-player',
              hostDisplayName: 'Host',
              maxPlayers: LobbySettings.maxPlayersLimit,
              difficulty: GameDifficulty.medium,
              seed: 2026,
            ),
        state: widget.initialState,
      );
    }
    _listener = _handleChanged;
    _controller.addListener(_listener);
  }

  @override
  void dispose() {
    _controller.removeListener(_listener);
    if (_ownsController || widget.disposeProvidedController) {
      _controller.dispose();
    }
    super.dispose();
  }

  void _handleChanged() {
    if (!mounted) return;
    setState(() {});
    final ended = _controller.sessionEndedMessage;
    if (ended != null &&
        !_endedDialogShown &&
        _controller.startedGameState == null) {
      _endedDialogShown = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showSessionEnded(ended),
      );
      return;
    }
    if (!_gameOpened) {
      final game = _controller.startedGameState;
      if (game != null) {
        _gameOpened = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _openGame(game));
      }
    }
  }

  Future<void> _showSessionEnded(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => GameDialogFrame(
        key: const Key('lobby-session-ended-dialog'),
        title: AppStrings.lobbySessionEndedTitle,
        icon: Icons.link_off_rounded,
        actions: [
          GameButton(
            key: const Key('lobby-session-ended-return'),
            label: AppStrings.lobbyReturnToMenu,
            isPrimary: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
        ],
        child: Text(message, style: AppTextStyles.body(size: 15, height: 1.35)),
      ),
    );
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _openGame(GameState game) {
    if (!mounted) return;
    final host = _controller.hostSession;
    final client = _controller.clientSession;
    final Widget page;
    if (host != null) {
      final gameController = GameController.networked(
        initialState: game,
        localPlayerId: _controller.localPlayerId,
        events: host.events,
        submitCommand: (request) =>
            host.submitGameCommand(host.localPlayerId, request),
        shutdown: host.dispose,
      );
      page = GamePage(controller: gameController, disposeController: true);
    } else if (client != null) {
      final gameController = GameController.networked(
        initialState: game,
        localPlayerId: _controller.localPlayerId,
        events: client.events,
        submitCommand: client.submitGameCommand,
        shutdown: client.dispose,
      );
      page = GamePage(controller: gameController, disposeController: true);
    } else {
      page = GamePage.fromState(game);
    }
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => page),
      (route) => route.isFirst,
    );
  }

  void _toggleReady() {
    final local =
        _controller.localPlayer ??
        _controller.state.playerById(_controller.localPlayerId);
    if (local == null) return;
    _controller.setReady(local.playerId, !local.ready);
  }

  void _updateSettings({GameDifficulty? difficulty, int? maxPlayers}) {
    _controller.updateSettings(difficulty: difficulty, maxPlayers: maxPlayers);
  }

  Future<void> _startGame() async {
    if (_controller.isClient) return;
    if (_controller.isNetworked) {
      await _controller.startGameAsync();
      return;
    }
    _controller.startGame();
  }

  Future<void> _confirmClose() async {
    final isClient = _controller.isClient;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => _CloseConfirmDialog(isClient: isClient),
    );
    if (!mounted || confirmed != true) return;
    if (_controller.isNetworked) {
      final closed = _controller.isHosting
          ? await _controller.closeLobbyAsync()
          : await _controller.leaveLobbyAsync();
      if (!mounted || !closed) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      return;
    }
    _controller.closeLobby();
    if (!mounted || _controller.error != null || !_controller.isClosed) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  String _connectionValue() {
    if (_controller.isHosting) {
      final port = _controller.hostPort;
      final addresses = _controller.hostAddresses;
      if (port == null) return '—';
      if (addresses.isEmpty) return '127.0.0.1:$port';
      return addresses.map((address) => '$address:$port').join('   •   ');
    }
    if (_controller.isClient) {
      final host = _controller.remoteHost;
      final port = _controller.remotePort;
      if (host == null || port == null) return '—';
      return '$host:$port';
    }
    return '—';
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final state = controller.state;
    final host = controller.playerCount == 0 ? null : controller.hostPlayer;
    final localIsHost =
        controller.isLocal &&
        host != null &&
        host.playerId == controller.localPlayerId;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _confirmClose();
      },
      child: Scaffold(
        body: EmberBackdrop(
          child: SafeArea(
            child: Column(
              children: [
                _LobbyHeader(onBack: _confirmClose, lobbyId: state.lobbyId),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 760),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (controller.error != null) ...[
                              _ErrorLine(message: controller.error!),
                              const SizedBox(height: 12),
                            ],
                            if (controller.isPending) ...[
                              const LinearProgressIndicator(
                                key: Key('lobby-pending-progress'),
                              ),
                              const SizedBox(height: 12),
                            ],
                            GamePanel(
                              title: AppStrings.lobbyTitle,
                              icon: Icons.groups_2_rounded,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _InfoRow(
                                    key: const Key('lobby-id-row'),
                                    label: 'Lobby',
                                    value: state.lobbyId,
                                  ),
                                  const SizedBox(height: 10),
                                  _InfoRow(
                                    key: const Key('lobby-host-row'),
                                    label: AppStrings.lobbyHost,
                                    value: host == null
                                        ? '—'
                                        : localIsHost
                                        ? '${host.displayName} (${AppStrings.lobbyYou})'
                                        : host.displayName,
                                  ),
                                  if (controller.isNetworked) ...[
                                    const SizedBox(height: 10),
                                    _InfoRow(
                                      key: const Key('lobby-connection-row'),
                                      label: AppStrings.lobbyConnectionLabel,
                                      value: _connectionValue(),
                                    ),
                                    const SizedBox(height: 10),
                                    _NetworkStatusRow(
                                      hosting: controller.isHosting,
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      controller.isHosting
                                          ? AppStrings.lobbyHostingHint
                                          : AppStrings.lobbyClientHint,
                                      key: const Key('lobby-network-hint'),
                                      style: AppTextStyles.body(
                                        size: 12.5,
                                        color: AppColors.parchmentMuted,
                                        height: 1.3,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  _StatusChip(status: state.status),
                                  const SizedBox(height: 14),
                                  _PlayerSlots(
                                    key: const Key('lobby-player-slots'),
                                    players: controller.players,
                                    maxPlayers: state.settings.maxPlayers,
                                  ),
                                  const SizedBox(height: 14),
                                  for (
                                    var i = 0;
                                    i < controller.players.length;
                                    i++
                                  ) ...[
                                    if (i > 0) const SizedBox(height: 10),
                                    LobbyPlayerRow(
                                      key: Key(
                                        'lobby-player-row-${controller.players[i].playerId}',
                                      ),
                                      controller: controller,
                                      player: controller.players[i],
                                      slotNumber: i + 1,
                                    ),
                                  ],
                                  if (controller.players.isEmpty)
                                    const _NoPlayers(),
                                  const SizedBox(height: 14),
                                  const NetworkingNotice(),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            if (controller.isLocal) ...[
                              _SettingsPanel(
                                key: const Key('lobby-settings-panel'),
                                controller: controller,
                                onChanged: _updateSettings,
                              ),
                              const SizedBox(height: 12),
                            ],
                            _LobbyActions(
                              key: const Key('lobby-actions'),
                              controller: controller,
                              onToggleReady: _toggleReady,
                              onStart: _startGame,
                              onClose: _confirmClose,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LobbyHeader extends StatelessWidget {
  const _LobbyHeader({required this.onBack, required this.lobbyId});

  final VoidCallback onBack;
  final String lobbyId;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.ink.withValues(alpha: 0.92),
            AppColors.ink.withValues(alpha: 0.58),
          ],
        ),
        border: Border(
          bottom: BorderSide(color: AppColors.gold.withValues(alpha: 0.24)),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Row(
            children: [
              GameButton(
                key: const Key('lobby-back-button'),
                label: AppStrings.actionBack,
                icon: Icons.arrow_back_rounded,
                dense: true,
                onPressed: onBack,
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      AppStrings.lobbyTitle,
                      style: AppTextStyles.display(
                        size: 25,
                        weight: FontWeight.w700,
                        letterSpacing: 1.4,
                        color: AppColors.goldPale,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      lobbyId,
                      style: AppTextStyles.body(
                        size: 13.5,
                        color: AppColors.parchmentMuted,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label.toUpperCase(),
            style: AppTextStyles.display(
              size: 9.5,
              weight: FontWeight.w700,
              letterSpacing: 1.2,
              color: AppColors.ash,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body(
              size: 15,
              color: AppColors.parchment,
              height: 1.3,
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final LobbyStatus status;

  Color _color(LobbyStatus status) {
    switch (status) {
      case LobbyStatus.waiting:
        return AppColors.ash;
      case LobbyStatus.readyToStart:
        return AppColors.sage;
      case LobbyStatus.started:
        return AppColors.goldBright;
      case LobbyStatus.closed:
        return AppColors.ember;
    }
  }

  String _label(LobbyStatus status) {
    switch (status) {
      case LobbyStatus.waiting:
        return AppStrings.lobbyStatusWaiting;
      case LobbyStatus.readyToStart:
        return AppStrings.lobbyStatusReadyToStart;
      case LobbyStatus.started:
        return AppStrings.lobbyStatusStarted;
      case LobbyStatus.closed:
        return AppStrings.lobbyStatusClosed;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _color(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.7), width: 1.0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(
            _label(status),
            style: AppTextStyles.display(
              size: 10.5,
              weight: FontWeight.w700,
              letterSpacing: 1.4,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _NetworkStatusRow extends StatelessWidget {
  const _NetworkStatusRow({required this.hosting});

  final bool hosting;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.sage;
    return Row(
      key: const Key('lobby-server-status'),
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Text(
          hosting
              ? AppStrings.lobbyHostingStatus
              : AppStrings.lobbyClientStatus,
          style: AppTextStyles.display(
            size: 10.5,
            weight: FontWeight.w700,
            letterSpacing: 1.1,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _PlayerSlots extends StatelessWidget {
  const _PlayerSlots({
    super.key,
    required this.players,
    required this.maxPlayers,
  });

  final List<LobbyPlayer> players;
  final int maxPlayers;

  @override
  Widget build(BuildContext context) {
    final occupied = players.length;
    final available = maxPlayers - occupied;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text(
              AppStrings.lobbyPlayers.toUpperCase(),
              style: AppTextStyles.display(
                size: 9.5,
                weight: FontWeight.w700,
                letterSpacing: 1.2,
                color: AppColors.ash,
              ),
            ),
            const Spacer(),
            Text(
              AppStrings.lobbyPlayerCount(occupied, maxPlayers),
              style: AppTextStyles.display(
                size: 13,
                weight: FontWeight.w700,
                color: AppColors.goldPale,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < occupied; i++)
              _SlotChip(
                key: Key('lobby-slot-${players[i].playerId}'),
                filled: true,
                label: players[i].displayName,
              ),
            for (var i = 0; i < available; i++)
              _SlotChip(
                key: Key('lobby-slot-empty-$i'),
                filled: false,
                label: AppStrings.lobbyEmptySlot,
              ),
          ],
        ),
      ],
    );
  }
}

class _SlotChip extends StatelessWidget {
  const _SlotChip({super.key, required this.filled, required this.label});

  final bool filled;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 110),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: filled
            ? AppColors.gold.withValues(alpha: 0.12)
            : AppColors.ink.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: filled ? AppColors.goldBright : AppColors.hairline,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            filled ? Icons.person_rounded : Icons.person_outline_rounded,
            size: 16,
            color: filled ? AppColors.goldBright : AppColors.ash,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.body(
                size: 13,
                color: filled ? AppColors.parchment : AppColors.ash,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoPlayers extends StatelessWidget {
  const _NoPlayers();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(
          AppStrings.lobbyNoOtherPlayers,
          style: AppTextStyles.body(
            size: 14,
            color: AppColors.parchmentMuted,
            fontStyle: FontStyle.italic,
            height: 1.3,
          ),
        ),
      ),
    );
  }
}

class _SettingsPanel extends StatelessWidget {
  const _SettingsPanel({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final LobbyController controller;
  final void Function({GameDifficulty? difficulty, int? maxPlayers}) onChanged;

  @override
  Widget build(BuildContext context) {
    return GamePanel(
      title: 'Lobby settings',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                AppStrings.lobbyDifficultyLabel.toUpperCase(),
                style: AppTextStyles.display(
                  size: 9.5,
                  weight: FontWeight.w700,
                  letterSpacing: 1.2,
                  color: AppColors.ash,
                ),
              ),
              const SizedBox(width: 12),
              ...GameDifficulty.values.map((difficulty) {
                final selected = controller.difficulty == difficulty;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _DifficultyChip(
                    key: Key('lobby-setting-difficulty-${difficulty.name}'),
                    difficulty: difficulty,
                    selected: selected,
                    onTap: selected
                        ? null
                        : () => onChanged(difficulty: difficulty),
                  ),
                );
              }),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox(
                width: 92,
                child: SetupFieldLabel(AppStrings.lobbySeedLabel),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${controller.seed}',
                  style: AppTextStyles.body(
                    size: 15,
                    color: AppColors.parchment,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Set at lobby creation',
                style: AppTextStyles.body(
                  size: 11,
                  color: AppColors.ash,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox(
                width: 92,
                child: SetupFieldLabel(AppStrings.lobbyMaxPlayersLabel),
              ),
              const SizedBox(width: 10),
              PlayerCountStepper(
                label: AppStrings.setupPlayerCountLabel(controller.maxPlayers),
                canDecrease:
                    controller.maxPlayers > LobbySettings.minPlayers &&
                    controller.maxPlayers > controller.playerCount,
                canIncrease:
                    controller.maxPlayers < LobbySettings.maxPlayersLimit,
                onDecrease: () =>
                    onChanged(maxPlayers: controller.maxPlayers - 1),
                onIncrease: () =>
                    onChanged(maxPlayers: controller.maxPlayers + 1),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DifficultyChip extends StatelessWidget {
  const _DifficultyChip({
    super.key,
    required this.difficulty,
    required this.selected,
    this.onTap,
  });

  final GameDifficulty difficulty;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      key: key,
      label: Text(difficulty.displayName),
      selected: selected,
      onSelected: selected ? null : (selected) => onTap?.call(),
    );
  }
}

class _LobbyActions extends StatelessWidget {
  const _LobbyActions({
    super.key,
    required this.controller,
    required this.onToggleReady,
    required this.onStart,
    required this.onClose,
  });

  final LobbyController controller;
  final VoidCallback onToggleReady;
  final VoidCallback onStart;
  final Future<void> Function() onClose;

  @override
  Widget build(BuildContext context) {
    final local =
        controller.localPlayer ??
        (controller.playerCount == 0 ? null : controller.hostPlayer);
    final ready = local?.ready ?? false;
    final canStart = controller.canStart;
    final isClient = controller.isClient;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.88),
        border: Border(
          top: BorderSide(color: AppColors.gold.withValues(alpha: 0.24)),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (controller.startBlocker != null) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: AppColors.ash,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        controller.startBlocker!,
                        style: AppTextStyles.body(
                          size: 14,
                          color: AppColors.parchmentMuted,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    child: GameButton(
                      key: const Key('lobby-toggle-ready-button'),
                      label: ready
                          ? AppStrings.lobbyNotReady
                          : AppStrings.lobbyReady,
                      icon: ready
                          ? Icons.hourglass_top_rounded
                          : Icons.check_circle_rounded,
                      onPressed: local == null ? null : onToggleReady,
                    ),
                  ),
                  if (!isClient) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: GameButton(
                        key: const Key('lobby-start-button'),
                        label: AppStrings.lobbyStartGame,
                        icon: Icons.play_circle_rounded,
                        isPrimary: true,
                        onPressed: canStart ? onStart : null,
                      ),
                    ),
                  ],
                  const SizedBox(width: 10),
                  Expanded(
                    child: GameButton(
                      key: Key(
                        isClient ? 'lobby-leave-button' : 'lobby-close-button',
                      ),
                      label: isClient
                          ? AppStrings.lobbyLeave
                          : AppStrings.lobbyCloseLobby,
                      icon: Icons.close_rounded,
                      onPressed: onClose,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ErrorLine extends StatelessWidget {
  const _ErrorLine({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(
            Icons.error_outline_rounded,
            size: 16,
            color: AppColors.danger,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: AppTextStyles.body(
              size: 14.5,
              color: AppColors.danger,
              height: 1.3,
            ),
          ),
        ),
      ],
    );
  }
}

class _CloseConfirmDialog extends StatelessWidget {
  const _CloseConfirmDialog({this.isClient = false});

  final bool isClient;

  @override
  Widget build(BuildContext context) {
    return GameDialogFrame(
      key: const Key('lobby-close-confirm-dialog'),
      title: AppStrings.gameLeaveTitle,
      subtitle: AppStrings.gameLeaveBody,
      actions: [
        GameButton(
          key: const Key('lobby-close-cancel'),
          label: AppStrings.gameStay,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        GameButton(
          key: const Key('lobby-close-confirm'),
          label: AppStrings.gameLeaveConfirm,
          icon: Icons.close_rounded,
          isPrimary: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
      child: Text(
        isClient
            ? AppStrings.lobbyLeaveConfirmBody
            : 'Closing the lobby returns you to the main menu.',
        style: AppTextStyles.body(size: 14, height: 1.3),
      ),
    );
  }
}
