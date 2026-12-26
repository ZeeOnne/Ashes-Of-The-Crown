import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';

/// The visual identity of a house: its emblem icon, seal colour and accent.
///
/// Colours and icons are drawn from the existing dark medieval palette; no new
/// assets are introduced.
class _FactionVisuals {
  const _FactionVisuals({
    required this.emblem,
    required this.seal,
    required this.accent,
  });

  final IconData emblem;
  final Color seal;
  final Color accent;
}

_FactionVisuals _visualsOf(FactionId id) {
  switch (id) {
    case FactionId.houseValtherion:
      return const _FactionVisuals(
        emblem: Icons.account_balance_wallet_rounded,
        seal: AppColors.gold,
        accent: AppColors.goldBright,
      );
    case FactionId.houseDravenhold:
      return const _FactionVisuals(
        emblem: Icons.shield_rounded,
        seal: AppColors.steel,
        accent: AppColors.goldBright,
      );
    case FactionId.houseElarion:
      return const _FactionVisuals(
        emblem: Icons.handshake_rounded,
        seal: AppColors.parchment,
        accent: AppColors.gold,
      );
    case FactionId.houseThornwyck:
      return const _FactionVisuals(
        emblem: Icons.grass_rounded,
        seal: AppColors.sage,
        accent: AppColors.gold,
      );
    case FactionId.houseBlackmere:
      return const _FactionVisuals(
        emblem: Icons.factory_rounded,
        seal: AppColors.ember,
        accent: AppColors.emberBright,
      );
    case FactionId.houseVeyr:
      return const _FactionVisuals(
        emblem: Icons.directions_boat_rounded,
        seal: AppColors.steel,
        accent: AppColors.goldBright,
      );
    case FactionId.houseNocteris:
      return const _FactionVisuals(
        emblem: Icons.remove_red_eye_rounded,
        seal: AppColors.charcoal,
        accent: AppColors.emberDeep,
      );
    case FactionId.houseSolmaren:
      return const _FactionVisuals(
        emblem: Icons.school_rounded,
        seal: AppColors.goldDeep,
        accent: AppColors.goldBright,
      );
  }
}

/// The selectable state of a faction card within a single player's picker.
enum _FactionCardState { available, selected, taken }

/// A rich, selectable card presenting everything a player needs to know about
/// one faction before choosing it.
///
/// Doctrine, strengths, weaknesses and balance ratings are descriptive data
/// from [FactionCatalog]; none of them modify the starting economy.
class _FactionCard extends StatelessWidget {
  const _FactionCard({
    super.key,
    required this.faction,
    required this.state,
    this.holderName,
    this.onTap,
  });

  final FactionDefinition faction;
  final _FactionCardState state;
  final String? holderName;
  final VoidCallback? onTap;

  bool get _enabled => state == _FactionCardState.available;

  @override
  Widget build(BuildContext context) {
    final visuals = _visualsOf(faction.id);
    final enabled = _enabled;
    final borderColor = state == _FactionCardState.selected
        ? AppColors.goldBright
        : (enabled
              ? AppColors.hairline
              : AppColors.hairline.withValues(alpha: 0.4));
    final surface = state == _FactionCardState.selected
        ? AppColors.gold.withValues(alpha: 0.10)
        : AppColors.charcoal.withValues(alpha: enabled ? 0.60 : 0.30);

    return Semantics(
      button: enabled,
      selected: state == _FactionCardState.selected,
      label:
          '${faction.name}, ${faction.domain.displayName}. ${state == _FactionCardState.selected ? AppStrings.setupFactionSelected : (state == _FactionCardState.taken ? AppStrings.setupFactionTakenBy(holderName ?? 'a rival') : AppStrings.setupFactionAvailable)}',
      child: SizedBox(
        width: 252,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(10),
          hoverColor: AppColors.gold.withValues(alpha: enabled ? 0.06 : 0),
          focusColor: AppColors.gold.withValues(alpha: enabled ? 0.10 : 0),
          child: Container(
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: borderColor,
                width: state == _FactionCardState.selected ? 1.6 : 1.0,
              ),
              boxShadow: state == _FactionCardState.selected
                  ? [
                      BoxShadow(
                        color: AppColors.gold.withValues(alpha: 0.14),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _Emblem(
                  visuals: visuals,
                  selected: state == _FactionCardState.selected,
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Text(
                              faction.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.display(
                                size: 16,
                                weight: FontWeight.w700,
                                letterSpacing: 0.6,
                                color: enabled
                                    ? AppColors.goldPale
                                    : AppColors.parchmentMuted,
                              ),
                            ),
                          ),
                          if (state == _FactionCardState.selected)
                            _Badge(
                              AppStrings.setupFactionSelected,
                              AppColors.goldBright,
                            ),
                          if (state == _FactionCardState.taken)
                            _Badge(
                              AppStrings.setupFactionTakenBy(
                                holderName ?? 'a rival',
                              ),
                              AppColors.ash,
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        faction.doctrine.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body(
                          size: 12,
                          weight: FontWeight.w600,
                          letterSpacing: 0.8,
                          color: enabled ? AppColors.gold : AppColors.ash,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _Chip(
                        label: faction.domain.displayName,
                        color: visuals.seal,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        faction.description,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body(
                          size: 12.5,
                          color: enabled
                              ? AppColors.parchment
                              : AppColors.parchmentMuted,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _Section(AppStrings.setupFactionDoctrine),
                      Text(
                        faction.doctrine.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body(
                          size: 12,
                          color: AppColors.parchmentMuted,
                          height: 1.28,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _Section(AppStrings.setupFactionStrengths),
                      _Bullets(faction.strengths, enabled),
                      const SizedBox(height: 6),
                      _Section(AppStrings.setupFactionWeaknesses),
                      _Bullets(faction.weaknesses, enabled),
                      const SizedBox(height: 8),
                      _Section(AppStrings.setupFactionBalance),
                      _BalancePips(faction.balance, enabled),
                      const SizedBox(height: 6),
                      Text(
                        AppStrings.setupFactionBalanceNote,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body(
                          size: 10.5,
                          fontStyle: FontStyle.italic,
                          color: AppColors.ash,
                          height: 1.2,
                        ),
                      ),
                    ],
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

/// A small coloured role chip.
class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.5), width: 0.8),
      ),
      child: Text(
        label,
        style: AppTextStyles.display(
          size: 9.5,
          weight: FontWeight.w700,
          letterSpacing: 0.8,
          color: color,
        ),
      ),
    );
  }
}

/// A section heading inside a faction card.
class _Section extends StatelessWidget {
  const _Section(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: AppTextStyles.display(
        size: 9.5,
        weight: FontWeight.w700,
        letterSpacing: 1.2,
        color: AppColors.gold,
      ),
    );
  }
}

/// A two-item bulleted list.
class _Bullets extends StatelessWidget {
  const _Bullets(this.items, this.enabled);

  final List<String> items;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < items.length && i < 2; i++) ...[
          if (i > 0) const SizedBox(height: 3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.only(top: 6),
                decoration: BoxDecoration(
                  color: enabled ? AppColors.gold : AppColors.ash,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  items[i],
                  style: AppTextStyles.body(
                    size: 12,
                    color: enabled
                        ? AppColors.parchment
                        : AppColors.parchmentMuted,
                    height: 1.25,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Five 1-5 rating pips for each balance attribute.
class _BalancePips extends StatelessWidget {
  const _BalancePips(this.balance, this.enabled);

  final FactionBalance balance;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _RatingRow('ECO', balance.economy, enabled),
        const SizedBox(height: 3),
        _RatingRow('MIL', balance.military, enabled),
        const SizedBox(height: 3),
        _RatingRow('DIP', balance.diplomacy, enabled),
        const SizedBox(height: 3),
        _RatingRow('INT', balance.intrigue, enabled),
        const SizedBox(height: 3),
        _RatingRow('RES', balance.research, enabled),
      ],
    );
  }
}

class _RatingRow extends StatelessWidget {
  const _RatingRow(this.label, this.rating, this.enabled);

  final String label;
  final int rating;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 30,
          child: Text(
            label,
            style: AppTextStyles.display(
              size: 9,
              weight: FontWeight.w600,
              letterSpacing: 0.6,
              color: AppColors.ash,
            ),
          ),
        ),
        const SizedBox(width: 6),
        ...List.generate(5, (i) {
          final filled = i < rating;
          return Container(
            margin: const EdgeInsets.only(right: 2.5),
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: filled
                  ? (enabled ? AppColors.gold : AppColors.parchmentMuted)
                  : AppColors.ash.withValues(alpha: 0.35),
              shape: BoxShape.circle,
            ),
          );
        }),
      ],
    );
  }
}

/// A state badge chip.
class _Badge extends StatelessWidget {
  const _Badge(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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

/// The heraldic seal / emblem shown at the top of a faction card.
class _Emblem extends StatelessWidget {
  const _Emblem({required this.visuals, required this.selected});

  final _FactionVisuals visuals;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final fill = visuals.seal.withValues(alpha: selected ? 0.20 : 0.10);
    return Container(
      width: 60,
      height: 60,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: Border.all(
          color: selected ? AppColors.goldBright : visuals.accent,
          width: selected ? 2.0 : 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: visuals.accent.withValues(alpha: selected ? 0.22 : 0.10),
            blurRadius: selected ? 14 : 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Icon(
        visuals.emblem,
        size: 26,
        color: selected ? AppColors.goldBright : visuals.accent,
      ),
    );
  }
}

/// The currently chosen faction shown on a player row, opening the full
/// faction selection dialog when tapped.
/// The currently chosen faction shown on a player row as a seal card.
/// Tapping the card opens the full faction selection dialog.
class _ChosenFaction extends StatelessWidget {
  const _ChosenFaction({required this.faction});

  final FactionDefinition faction;

  @override
  Widget build(BuildContext context) {
    final visuals = _visualsOf(faction.id);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 11),
      decoration: BoxDecoration(
        color: AppColors.charcoal.withValues(alpha: 0.66),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.hairline),
        boxShadow: [
          BoxShadow(
            color: AppColors.gold.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Emblem(visuals: visuals, selected: true),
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
                        faction.name,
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
                    const SizedBox(width: 6),
                    _Badge(
                      AppStrings.setupFactionSelected,
                      AppColors.goldBright,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  faction.doctrine.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body(
                    size: 12,
                    weight: FontWeight.w600,
                    letterSpacing: 0.8,
                    color: AppColors.gold,
                  ),
                ),
                const SizedBox(height: 4),
                _Chip(label: faction.domain.displayName, color: visuals.seal),
                const SizedBox(height: 6),
                Text(
                  AppStrings.setupFactionDoctrineNote,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body(
                    size: 11,
                    fontStyle: FontStyle.italic,
                    color: AppColors.ash,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.gold),
        ],
      ),
    );
  }
}

/// Header of the faction selection dialog.
class _FactionDialogHeader extends StatelessWidget {
  const _FactionDialogHeader({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.6),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
        border: Border(
          bottom: BorderSide(color: AppColors.gold.withValues(alpha: 0.22)),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.shield_rounded, size: 20, color: AppColors.gold),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              AppStrings.setupFactionChoose,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.display(
                size: 15,
                weight: FontWeight.w700,
                letterSpacing: 1.2,
                color: AppColors.goldPale,
              ),
            ),
          ),
          InkWell(
            onTap: onClose,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(Icons.close_rounded, size: 18, color: AppColors.ash),
            ),
          ),
        ],
      ),
    );
  }
}

/// Note shown at the bottom of the faction selection dialog.
class _FactionDialogNote extends StatelessWidget {
  const _FactionDialogNote();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            AppStrings.setupFactionDoctrineNote,
            style: AppTextStyles.body(
              size: 12.5,
              fontStyle: FontStyle.italic,
              color: AppColors.parchmentMuted,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            AppStrings.setupFactionBalanceNote,
            style: AppTextStyles.body(
              size: 12.5,
              fontStyle: FontStyle.italic,
              color: AppColors.parchmentMuted,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

/// The full faction selection dialog: one rich card per house, grid-laid out.
///
/// Factions claimed by another player are dimmed and cannot be chosen; the
/// controller rejects duplicates as well.
class _FactionSelectionDialog extends StatelessWidget {
  const _FactionSelectionDialog({
    required this.value,
    required this.isTakenByOther,
    required this.holderDisplayName,
    required this.onSelected,
  });

  final FactionId value;
  final bool Function(FactionId) isTakenByOther;
  final String? Function(FactionId) holderDisplayName;
  final ValueChanged<FactionId> onSelected;

  _FactionCardState _state(FactionId id) {
    if (id == value) return _FactionCardState.selected;
    if (isTakenByOther(id)) return _FactionCardState.taken;
    return _FactionCardState.available;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 860),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _FactionDialogHeader(onClose: () => Navigator.of(context).pop()),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      alignment: WrapAlignment.center,
                      children: [
                        for (final faction in FactionCatalog.all)
                          _FactionCard(
                            key: Key('faction-card-${faction.id.name}'),
                            faction: faction,
                            state: _state(faction.id),
                            holderName:
                                _state(faction.id) == _FactionCardState.taken
                                ? holderDisplayName(faction.id)
                                : null,
                            onTap:
                                _state(faction.id) ==
                                    _FactionCardState.available
                                ? () {
                                    onSelected(faction.id);
                                    Navigator.of(context).pop();
                                  }
                                : null,
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const _FactionDialogNote(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Faction picker for one player row.
///
/// Shows the player's currently chosen faction as a seal card. Tapping it
/// opens the full selection dialog where all eight factions are presented as
/// rich cards. Factions claimed by another player are shown as taken and
/// cannot be chosen from the UI; the controller rejects duplicates as well.
class FactionPicker extends StatelessWidget {
  const FactionPicker({
    super.key,
    required this.value,
    required this.isTakenByOther,
    required this.holderDisplayName,
    required this.onChanged,
    this.enabled = true,
  });

  final FactionId value;
  final bool Function(FactionId) isTakenByOther;
  final String? Function(FactionId) holderDisplayName;
  final ValueChanged<FactionId> onChanged;

  /// Whether the selection dialog can be opened.
  final bool enabled;

  void _openDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => _FactionSelectionDialog(
        value: value,
        isTakenByOther: isTakenByOther,
        holderDisplayName: holderDisplayName,
        onSelected: onChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final faction = FactionCatalog.byId(value);
    return InkWell(
      onTap: enabled ? () => _openDialog(context) : null,
      borderRadius: BorderRadius.circular(10),
      hoverColor: AppColors.gold.withValues(alpha: 0.06),
      focusColor: AppColors.gold.withValues(alpha: 0.10),
      child: _ChosenFaction(faction: faction),
    );
  }
}
