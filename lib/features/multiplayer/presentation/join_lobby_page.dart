import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../game_engine/game_engine.dart';
import '../../../presentation/widgets/ember_backdrop.dart';
import '../../game/presentation/widgets/game_button.dart';
import '../../game/presentation/widgets/game_panel.dart';
import '../../new_game/presentation/widgets/setup_controls.dart';
import '../application/lobby_controller.dart';
import 'lobby_page.dart';
import 'widgets/networking_notice.dart';

/// Join form for a player-hosted direct LAN lobby.
///
/// Connects over TCP to the host's IP address and port, waits for the
/// server-assigned player identity and initial lobby snapshot, then opens the
/// networked lobby screen.
class JoinLobbyPage extends StatefulWidget {
  const JoinLobbyPage({super.key, this.sessionFactory});

  /// Optional transport factory for tests; defaults to the app registry.
  final MultiplayerSessionFactory? sessionFactory;

  @override
  State<JoinLobbyPage> createState() => _JoinLobbyPageState();
}

class _JoinLobbyPageState extends State<JoinLobbyPage> {
  late final TextEditingController _addressController;
  late final TextEditingController _portController;
  late final TextEditingController _nameController;
  bool _connecting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _addressController = TextEditingController(text: '127.0.0.1');
    _portController = TextEditingController(text: '$defaultLanPort');
    _nameController = TextEditingController(text: 'Guest Ruler');
  }

  @override
  void dispose() {
    _addressController.dispose();
    _portController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    if (_connecting) return;
    final address = _addressController.text.trim();
    final name = _nameController.text.trim();
    final port = int.tryParse(_portController.text.trim());
    if (address.isEmpty) {
      setState(() => _error = 'Enter the host\'s IP address.');
      return;
    }
    if (port == null || port < 1 || port > 65535) {
      setState(
        () => _error = 'Port must be a whole number between 1 and 65535.',
      );
      return;
    }
    if (name.isEmpty || name.length > 40) {
      setState(() => _error = 'Enter your ruler name (1 to 40 characters).');
      return;
    }
    setState(() {
      _connecting = true;
      _error = null;
    });
    MultiplayerClientSession? session;
    try {
      final factory = widget.sessionFactory ?? MultiplayerSessions.factory;
      session = factory.createClient();
      final result = await session.connect(
        host: address,
        port: port,
        displayName: name,
      );
      if (!mounted) {
        await session.dispose();
        return;
      }
      if (!result.accepted) {
        await session.dispose();
        if (!mounted) return;
        setState(() {
          _connecting = false;
          _error = result.error?.message ?? 'Could not join the host.';
        });
        return;
      }
      final controller = LobbyController(clientSession: session);
      _connecting = false;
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
          // Ignore cleanup failures after a failed connection.
        }
      }
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _error = 'Could not join the host: $error';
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
              _JoinHeader(
                onBack: () => Navigator.of(context).pop(),
                subtitle: AppStrings.joinHint,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_error != null) ...[
                            _JoinError(message: _error!),
                            const SizedBox(height: 12),
                          ],
                          GamePanel(
                            title: AppStrings.joinLobbyTitle,
                            icon: Icons.lan_rounded,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _JoinField(
                                  key: const Key('join-lobby-address-field'),
                                  label: AppStrings.joinAddressLabel,
                                  controller: _addressController,
                                  hint: AppStrings.joinAddressHint,
                                ),
                                const SizedBox(height: 12),
                                _JoinField(
                                  key: const Key('join-lobby-port-field'),
                                  label: AppStrings.joinPortLabel,
                                  controller: _portController,
                                  hint: '$defaultLanPort',
                                ),
                                const SizedBox(height: 12),
                                _JoinField(
                                  key: const Key('join-lobby-name-field'),
                                  label: AppStrings.joinNameLabel,
                                  controller: _nameController,
                                  hint: 'Your name',
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),
                          GameButton(
                            key: const Key('join-lobby-connect-button'),
                            label: _connecting
                                ? AppStrings.joinConnecting
                                : AppStrings.joinAction,
                            icon: Icons.login_rounded,
                            isPrimary: true,
                            onPressed: _connecting ? null : _join,
                          ),
                          if (_connecting) ...[
                            const SizedBox(height: 10),
                            const LinearProgressIndicator(
                              key: Key('join-lobby-progress'),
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

class _JoinHeader extends StatelessWidget {
  const _JoinHeader({required this.onBack, required this.subtitle});

  final VoidCallback onBack;
  final String subtitle;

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
                key: const Key('join-lobby-back-button'),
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
                      AppStrings.joinLobbyTitle,
                      style: AppTextStyles.display(
                        size: 25,
                        weight: FontWeight.w700,
                        letterSpacing: 1.4,
                        color: AppColors.goldPale,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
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

class _JoinField extends StatelessWidget {
  const _JoinField({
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

class _JoinError extends StatelessWidget {
  const _JoinError({required this.message});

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
            key: const Key('join-lobby-error'),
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
