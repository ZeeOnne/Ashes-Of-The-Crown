import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_info.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../presentation/widgets/ember_backdrop.dart';
import '../../../presentation/widgets/ornamental_divider.dart';
import '../../new_game/presentation/new_game_page.dart';
import '../../multiplayer/presentation/game_mode_page.dart';
import 'widgets/crown_emblem.dart';
import 'widgets/game_title.dart';
import 'widgets/menu_button.dart';

/// The game's landing screen: crest, title lockup, and primary navigation.
///
/// New Game opens the campaign setup wizard. Save loading, multiplayer, and
/// settings are intentionally not implemented yet; their entries explain that
/// status instead.
class MainMenuPage extends StatelessWidget {
  const MainMenuPage({super.key});

  static const double _menuWidth = 356;
  static const double _buttonSpacing = 10;

  Future<void> _exitApplication() async {
    if (Platform.isAndroid || Platform.isIOS) {
      await SystemNavigator.pop();
      return;
    }

    // Desktop engines close cleanly through the platform exit request. On
    // Windows `SystemNavigator.pop` is not implemented, while
    // `System.exitApplication` with type `required` quits without a
    // cancelable prompt. The platform channel is invoked directly (it is the
    // same call `ServicesBinding.exitApplication` makes) so the request stays
    // observable in widget tests.
    await SystemChannels.platform.invokeMethod<Object?>(
      'System.exitApplication',
      const <String, Object?>{'type': 'required', 'exitCode': 0},
    );
  }

  void _openNewGame(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const NewGamePage()));
  }

  void _showUnavailable(BuildContext context, String feature) {
    final messenger = ScaffoldMessenger.of(context);
    // Full-width on phones, capped and centred on wide desktop windows.
    final noticeWidth = math.min(420.0, MediaQuery.sizeOf(context).width - 32);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          width: noticeWidth,
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.hourglass_top_rounded,
                size: 18,
                color: AppColors.gold,
              ),
              const SizedBox(width: 12),
              Flexible(child: Text(AppStrings.featureUnavailable(feature))),
            ],
          ),
          duration: const Duration(seconds: 3),
        ),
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
                                const ExcludeSemantics(
                                  child: CrownEmblem(size: 78),
                                ),
                                const SizedBox(height: 10),
                                const GameTitle(),
                                const SizedBox(height: 14),
                                OrnamentalDivider(width: menuWidth),
                                const SizedBox(height: 24),
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: menuWidth,
                                  ),
                                  child: _buildMenu(context),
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
                    child: IgnorePointer(child: Center(child: _VersionLabel())),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildMenu(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MenuButton(
          label: AppStrings.menuNewGame,
          icon: Icons.castle_rounded,
          isPrimary: true,
          autofocus: true,
          onPressed: () => _openNewGame(context),
        ),
        const SizedBox(height: _buttonSpacing),
        MenuButton(
          label: AppStrings.menuLoadGame,
          icon: Icons.folder_open_rounded,
          onPressed: () => _showUnavailable(context, AppStrings.menuLoadGame),
        ),
        const SizedBox(height: _buttonSpacing),
        MenuButton(
          label: AppStrings.menuMultiplayer,
          icon: Icons.groups_2_rounded,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const GameModeSelectionPage(),
            ),
          ),
        ),
        const SizedBox(height: _buttonSpacing),
        MenuButton(
          label: AppStrings.menuSettings,
          icon: Icons.settings_rounded,
          onPressed: () => _showUnavailable(context, AppStrings.menuSettings),
        ),
        const SizedBox(height: _buttonSpacing),
        MenuButton(
          label: AppStrings.menuExit,
          icon: Icons.logout_rounded,
          onPressed: _exitApplication,
        ),
      ],
    );
  }
}

class _VersionLabel extends StatelessWidget {
  const _VersionLabel();

  @override
  Widget build(BuildContext context) {
    return Text(
      '${AppStrings.versionLabel} ${AppInfo.version}',
      style: AppTextStyles.display(
        size: 11,
        weight: FontWeight.w500,
        letterSpacing: 2.0,
        color: AppColors.ash,
      ),
    );
  }
}
