import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../game_engine/game_engine.dart';
import '../application/lobby_controller.dart';
import '../../game/presentation/widgets/game_button.dart';
import '../../game/presentation/widgets/game_panel.dart';
import '../../../presentation/widgets/ember_backdrop.dart';
import '../../new_game/presentation/widgets/faction_picker.dart';
import '../../new_game/presentation/widgets/setup_controls.dart';
import 'lobby_page.dart';
import 'widgets/networking_notice.dart';

/// Lobby creation form: name, host, port, difficulty, seed, capacity and
/// faction.
///
/// Submitting validates the lobby through [Lobby.create], starts the
/// player-hosted TCP server from the app's [MultiplayerSessionFactory], then
/// opens the live LAN lobby screen with the bound port and LAN addresses.
class LobbyCreationPage extends StatefulWidget {
  const LobbyCreationPage({super.key, this.sessionFactory});

  /// Optional transport factory for tests; defaults to the app registry.
  final MultiplayerSessionFactory? sessionFactory;

  @override
  State<LobbyCreationPage> createState() => _LobbyCreationPageState();
}

class _LobbyCreationPageState extends State<LobbyCreationPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _hostController;
  late final TextEditingController _portController;
  late final TextEditingController _seedController;
  GameDifficulty _difficulty = GameDifficulty.medium;
  int _maxPlayers = LobbySettings.maxPlayersLimit;
  FactionId _faction = FactionId.values.first;
  String? _error;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: 'Aetherion Lobby');
    _hostController = TextEditingController(text: 'Host');
    _portController = TextEditingController(text: '$defaultLanPort');
    _seedController = TextEditingController(text: '2026');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _hostController.dispose();
    _portController.dispose();
    _seedController.dispose();
    super.dispose();
  }

  Future<void> _createLobby() async {
    if (_starting) return;
    setState(() => _error = null);
    final LobbyCreationConfig config;
    final int port;
    try {
      config = LobbyCreationConfig(
        lobbyId: _nameController.text.trim(),
        hostId: 'local-player',
        hostDisplayName: _hostController.text.trim(),
        hostFactionId: _faction,
        maxPlayers: _maxPlayers,
        difficulty: _difficulty,
        seed: int.parse(_seedController.text.trim()),
      );
      // Validate every lobby field through the domain before binding a port.
      Lobby.create(config);
      final rawPort = _portController.text.trim();
      final parsedPort = int.tryParse(rawPort);
      if (parsedPort == null || parsedPort < 1 || parsedPort > 65535) {
        setState(
          () => _error = 'Port must be a whole number between 1 and 65535.',
        );
        return;
      }
      port = parsedPort;
    } on LobbyException catch (error) {
      setState(() => _error = error.message);
      return;
    } on FormatException catch (_) {
      setState(
        () => _error = AppStrings.seedInvalidError(
          SeedGenerator.minAcceptedSeed,
          SeedGenerator.maxAcceptedSeed,
        ),
      );
      return;
    }

    setState(() => _starting = true);
    MultiplayerHostSession? session;
    try {
      final factory = widget.sessionFactory ?? MultiplayerSessions.factory;
      session = factory.createHost(config: config, port: port);
      final result = await session.start();
      if (!mounted) {
        await session.dispose();
        return;
      }
      if (!result.accepted) {
        await session.dispose();
        if (!mounted) return;
        setState(() {
          _starting = false;
          _error =
              result.error?.message ?? 'The LAN server could not be started.';
        });
        return;
      }
      final controller = LobbyController(config: config, hostSession: session);
      _starting = false;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => LobbyPage(
            controller: controller,
            disposeProvidedController: true,
          ),
        ),
      );
    } catch (error) {
      if (session != null) {
        try {
          await session.dispose();
        } catch (_) {
          // Ignore cleanup errors after a failed start.
        }
      }
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = 'The LAN server could not be started: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: EmberBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              _LobbyCreationHeader(onBack: () => Navigator.of(context).pop()),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_error != null) ...[
                            _ErrorLine(message: _error!),
                            const SizedBox(height: 12),
                          ],
                          GamePanel(
                            title: AppStrings.lobbyTitle,
                            icon: Icons.groups_2_rounded,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _TextFieldRow(
                                  key: const Key('lobby-creation-name-field'),
                                  label: AppStrings.lobbyNameLabel,
                                  controller: _nameController,
                                  hint: 'my-lobby',
                                ),
                                const SizedBox(height: 12),
                                _TextFieldRow(
                                  key: const Key('lobby-creation-host-field'),
                                  label: AppStrings.lobbyHostNameLabel,
                                  controller: _hostController,
                                  hint: 'Your name',
                                ),
                                const SizedBox(height: 12),
                                _DifficultyRow(
                                  key: const Key('lobby-creation-difficulty'),
                                  difficulty: _difficulty,
                                  onTap: (difficulty) =>
                                      setState(() => _difficulty = difficulty),
                                ),
                                const SizedBox(height: 12),
                                _TextFieldRow(
                                  key: const Key('lobby-creation-port-field'),
                                  label: AppStrings.lobbyPortLabel,
                                  controller: _portController,
                                  hint: '$defaultLanPort',
                                ),
                                const SizedBox(height: 12),
                                _SeedRow(
                                  key: const Key('lobby-creation-seed'),
                                  controller: _seedController,
                                  onGenerate: () => setState(
                                    () => _seedController.text =
                                        SeedGenerator.generate().toString(),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                _MaxPlayersRow(
                                  key: const Key('lobby-creation-capacity'),
                                  maxPlayers: _maxPlayers,
                                  onChanged: (maxPlayers) =>
                                      setState(() => _maxPlayers = maxPlayers),
                                ),
                                const SizedBox(height: 12),
                                _FactionRow(
                                  key: const Key('lobby-creation-faction'),
                                  faction: _faction,
                                  onChanged: (faction) =>
                                      setState(() => _faction = faction),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          GameButton(
                            key: const Key('lobby-creation-create-button'),
                            label: _starting
                                ? 'Starting LAN server...'
                                : AppStrings.lobbyCreate,
                            icon: Icons.flag_rounded,
                            isPrimary: true,
                            onPressed: _starting ? null : _createLobby,
                          ),
                          if (_starting) ...[
                            const SizedBox(height: 10),
                            const LinearProgressIndicator(
                              key: Key('lobby-creation-starting-progress'),
                            ),
                          ],
                          const SizedBox(height: 10),
                          const NetworkingNotice(),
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
    );
  }
}

class _LobbyCreationHeader extends StatelessWidget {
  const _LobbyCreationHeader({required this.onBack});

  final VoidCallback onBack;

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
          constraints: const BoxConstraints(maxWidth: 720),
          child: Row(
            children: [
              GameButton(
                key: const Key('lobby-creation-back-button'),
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
                      AppStrings.networkingNoticeDetail,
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

class _TextFieldRow extends StatelessWidget {
  const _TextFieldRow({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SetupFieldLabel(label),
        TextField(
          controller: controller,
          style: AppTextStyles.body(size: 16),
          cursorColor: AppColors.goldBright,
          decoration: setupInputDecoration(hintText: hint),
        ),
      ],
    );
  }
}

class _DifficultyRow extends StatelessWidget {
  const _DifficultyRow({
    super.key,
    required this.difficulty,
    required this.onTap,
  });

  final GameDifficulty difficulty;
  final ValueChanged<GameDifficulty> onTap;

  @override
  Widget build(BuildContext context) {
    return GamePanel(
      title: AppStrings.lobbyDifficultyLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final cards = [
                for (final d in GameDifficulty.values)
                  DifficultyCard(
                    key: Key('lobby-creation-difficulty-${d.name}'),
                    difficulty: d,
                    selected: difficulty == d,
                    onTap: () => onTap(d),
                  ),
              ];
              if (constraints.maxWidth >= 640) {
                return Row(
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(child: cards[i]),
                    ],
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    cards[i],
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SeedRow extends StatelessWidget {
  const _SeedRow({
    super.key,
    required this.controller,
    required this.onGenerate,
  });

  final TextEditingController controller;
  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context) {
    return GamePanel(
      title: AppStrings.lobbySeedLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const Key('lobby-creation-seed-field'),
                  controller: controller,
                  onChanged: (_) {},
                  style: AppTextStyles.body(size: 16),
                  cursorColor: AppColors.goldBright,
                  decoration: setupInputDecoration(
                    hintText:
                        '${SeedGenerator.minAcceptedSeed} to '
                        '${SeedGenerator.maxAcceptedSeed}',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              GameButton(
                key: const Key('lobby-creation-generate-seed'),
                label: AppStrings.setupGenerateSeed,
                icon: Icons.casino_rounded,
                onPressed: onGenerate,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MaxPlayersRow extends StatelessWidget {
  const _MaxPlayersRow({
    super.key,
    required this.maxPlayers,
    required this.onChanged,
  });

  final int maxPlayers;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return GamePanel(
      title: AppStrings.lobbyMaxPlayersLabel,
      child: PlayerCountStepper(
        label: AppStrings.setupPlayerCountLabel(maxPlayers),
        canDecrease: maxPlayers > LobbySettings.minPlayers,
        canIncrease: maxPlayers < LobbySettings.maxPlayersLimit,
        onDecrease: () => onChanged(maxPlayers - 1),
        onIncrease: () => onChanged(maxPlayers + 1),
      ),
    );
  }
}

class _FactionRow extends StatelessWidget {
  const _FactionRow({
    super.key,
    required this.faction,
    required this.onChanged,
  });

  final FactionId faction;
  final ValueChanged<FactionId> onChanged;

  @override
  Widget build(BuildContext context) {
    return GamePanel(
      title: AppStrings.lobbyFactionLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FactionPicker(
            key: const Key('lobby-creation-faction-picker'),
            value: faction,
            isTakenByOther: (_) => false,
            holderDisplayName: (_) => null,
            onChanged: onChanged,
          ),
        ],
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
