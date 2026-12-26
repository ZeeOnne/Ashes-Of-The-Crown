import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';
import '../../application/new_game_controller.dart';
import '../../../game/presentation/widgets/game_button.dart';
import '../../../game/presentation/widgets/game_panel.dart';
import 'faction_picker.dart';
import 'setup_controls.dart';

/// Step 1 of New Game: difficulty, world seed, and the rulers with their
/// factions.
class SetupConfigureStep extends StatelessWidget {
  const SetupConfigureStep({
    super.key,
    required this.controller,
    required this.seedController,
    required this.nameControllers,
    required this.onGenerateSeed,
  });

  final NewGameController controller;
  final TextEditingController seedController;
  final List<TextEditingController> nameControllers;
  final VoidCallback onGenerateSeed;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildDifficultyPanel(),
        const SizedBox(height: 14),
        _buildSeedPanel(),
        const SizedBox(height: 14),
        _buildPlayersPanel(),
      ],
    );
  }

  Widget _buildDifficultyPanel() {
    return GamePanel(
      title: AppStrings.setupDifficultyTitle,
      icon: Icons.tune_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final cards = [
                for (final difficulty in GameDifficulty.values)
                  DifficultyCard(
                    key: Key('setup-difficulty-${difficulty.name}'),
                    difficulty: difficulty,
                    selected: controller.difficulty == difficulty,
                    onTap: () => controller.setDifficulty(difficulty),
                  ),
              ];
              if (constraints.maxWidth >= 640) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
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
          const SizedBox(height: 12),
          const SetupNote(text: AppStrings.setupDifficultyHint),
        ],
      ),
    );
  }

  Widget _buildSeedPanel() {
    return GamePanel(
      title: AppStrings.setupSeedTitle,
      icon: Icons.public_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  key: const Key('setup-seed-field'),
                  controller: seedController,
                  onChanged: controller.setSeedText,
                  style: AppTextStyles.body(size: 16),
                  cursorColor: AppColors.goldBright,
                  decoration: setupInputDecoration(
                    hintText:
                        '${NewGameController.minSeed} to '
                        '${NewGameController.maxSeed}',
                    errorText: controller.seedError,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              GameButton(
                key: const Key('setup-generate-seed-button'),
                label: AppStrings.setupGenerateSeed,
                icon: Icons.casino_rounded,
                onPressed: onGenerateSeed,
              ),
            ],
          ),
          const SizedBox(height: 10),
          const SetupNote(text: AppStrings.setupSeedHint),
        ],
      ),
    );
  }

  Widget _buildPlayersPanel() {
    final players = controller.players;
    return GamePanel(
      title: AppStrings.setupPlayersTitle,
      icon: Icons.groups_2_rounded,
      trailing: PlayerCountStepper(
        label: AppStrings.setupPlayerCountLabel(players.length),
        canDecrease: controller.canDecreasePlayers,
        canIncrease: controller.canIncreasePlayers,
        onDecrease: () => controller.setPlayerCount(players.length - 1),
        onIncrease: () => controller.setPlayerCount(players.length + 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SetupNote(text: AppStrings.setupPlayersHint),
          const SizedBox(height: 12),
          for (var i = 0; i < players.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _PlayerRow(
              index: i,
              draft: players[i],
              controller: controller,
              nameController: nameControllers[i],
            ),
          ],
        ],
      ),
    );
  }
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({
    required this.index,
    required this.draft,
    required this.controller,
    required this.nameController,
  });

  final int index;
  final PlayerSetupDraft draft;
  final NewGameController controller;
  final TextEditingController nameController;

  @override
  Widget build(BuildContext context) {
    final faction = FactionCatalog.byId(draft.factionId);
    final nameField = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SetupFieldLabel(AppStrings.setupDisplayNameLabel),
        TextField(
          key: Key('setup-player-name-$index'),
          controller: nameController,
          onChanged: (value) => controller.setDisplayName(index, value),
          style: AppTextStyles.body(size: 16),
          cursorColor: AppColors.goldBright,
          decoration: setupInputDecoration(
            hintText: AppStrings.setupPlayerLabel(index + 1),
            errorText: controller.nameErrorFor(index),
          ),
        ),
      ],
    );
    final factionField = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SetupFieldLabel(AppStrings.setupFactionLabel),
        FactionPicker(
          key: Key('setup-player-faction-$index'),
          value: draft.factionId,
          isTakenByOther: (candidate) =>
              controller.isFactionTakenByOther(index, candidate),
          holderDisplayName: (candidate) {
            final holder = controller.holderOfFaction(
              candidate,
              exceptIndex: index,
            );
            return holder != null
                ? controller.players[holder].displayName
                : null;
          },
          onChanged: (selected) => controller.setFaction(index, selected),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 11),
      decoration: cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final turnBadge = Tooltip(
                message: AppStrings.setupTurnPosition(index + 1),
                child: _TurnBadge(number: index + 1),
              );
              if (constraints.maxWidth >= 600) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 24),
                      child: turnBadge,
                    ),
                    const SizedBox(width: 12),
                    Expanded(flex: 2, child: nameField),
                    const SizedBox(width: 12),
                    Expanded(flex: 3, child: factionField),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: turnBadge,
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: nameField),
                    ],
                  ),
                  const SizedBox(height: 10),
                  factionField,
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _FactionTag(
                icon: Icons.explore_rounded,
                label: faction.domain.displayName,
              ),
              Text(
                AppStrings.setupDoctrineLabel(faction.doctrine.name),
                style: AppTextStyles.body(
                  size: 14.5,
                  weight: FontWeight.w600,
                  color: AppColors.goldBright,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            faction.doctrine.description,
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
    );
  }
}

class _TurnBadge extends StatelessWidget {
  const _TurnBadge({required this.number});

  final int number;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.ink.withValues(alpha: 0.85),
        border: Border.all(color: AppColors.gold.withValues(alpha: 0.55)),
      ),
      child: Text(
        '$number',
        style: AppTextStyles.display(
          size: 13,
          weight: FontWeight.w700,
          color: AppColors.goldBright,
        ),
      ),
    );
  }
}

class _FactionTag extends StatelessWidget {
  const _FactionTag({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: AppColors.parchmentMuted),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body(
              size: 14,
              color: AppColors.parchmentMuted,
            ),
          ),
        ),
      ],
    );
  }
}
