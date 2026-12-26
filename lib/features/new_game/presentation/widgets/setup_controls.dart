import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../game_engine/game_engine.dart';

/// Input decoration shared by the setup screen's text fields and dropdowns.
InputDecoration setupInputDecoration({String? hintText, String? errorText}) {
  OutlineInputBorder border(Color color, [double width = 1]) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(6),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  return InputDecoration(
    hintText: hintText,
    hintStyle: AppTextStyles.body(size: 15, color: AppColors.ash),
    errorText: errorText,
    errorMaxLines: 2,
    errorStyle: AppTextStyles.body(
      size: 13.5,
      color: AppColors.danger,
      height: 1.25,
    ),
    filled: true,
    fillColor: AppColors.ink.withValues(alpha: 0.72),
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
    enabledBorder: border(AppColors.hairline),
    border: border(AppColors.hairline),
    disabledBorder: border(AppColors.hairline),
    focusedBorder: border(AppColors.gold, 1.4),
    errorBorder: border(AppColors.danger.withValues(alpha: 0.8)),
    focusedErrorBorder: border(AppColors.danger, 1.4),
  );
}

/// Selectable difficulty card used on the configure step.
class DifficultyCard extends StatelessWidget {
  const DifficultyCard({
    super.key,
    required this.difficulty,
    required this.selected,
    required this.onTap,
  });

  final GameDifficulty difficulty;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: difficulty.displayName,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      AppColors.gold.withValues(alpha: 0.20),
                      AppColors.gold.withValues(alpha: 0.04),
                    ],
                  )
                : null,
            color: selected ? null : AppColors.charcoal.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? AppColors.goldBright : AppColors.hairline,
              width: selected ? 1.4 : 1.0,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: AppColors.gold.withValues(alpha: 0.12),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            hoverColor: AppColors.gold.withValues(alpha: 0.06),
            focusColor: AppColors.gold.withValues(alpha: 0.12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(
                        selected
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 17,
                        color: selected ? AppColors.goldBright : AppColors.ash,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          difficulty.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.display(
                            size: 14.5,
                            weight: FontWeight.w700,
                            letterSpacing: 1.2,
                            color: selected
                                ? AppColors.goldPale
                                : AppColors.parchment,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    difficulty.description,
                    style: AppTextStyles.body(
                      size: 14,
                      color: selected
                          ? AppColors.parchment
                          : AppColors.parchmentMuted,
                      height: 1.3,
                    ),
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

/// Minus / count / plus control for the number of rulers (2–8).
class PlayerCountStepper extends StatelessWidget {
  const PlayerCountStepper({
    super.key,
    required this.label,
    required this.canDecrease,
    required this.canIncrease,
    required this.onDecrease,
    required this.onIncrease,
  });

  final String label;
  final bool canDecrease;
  final bool canIncrease;
  final VoidCallback onDecrease;
  final VoidCallback onIncrease;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepperButton(
          buttonKey: const Key('setup-player-count-decrease'),
          icon: Icons.remove_rounded,
          tooltip: 'Remove a ruler',
          onPressed: canDecrease ? onDecrease : null,
        ),
        Container(
          constraints: const BoxConstraints(minWidth: 92),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          alignment: Alignment.center,
          child: Text(
            label,
            key: const Key('setup-player-count-label'),
            textAlign: TextAlign.center,
            style: AppTextStyles.display(
              size: 13,
              weight: FontWeight.w700,
              letterSpacing: 0.8,
              color: AppColors.goldPale,
            ),
          ),
        ),
        _StepperButton(
          buttonKey: const Key('setup-player-count-increase'),
          icon: Icons.add_rounded,
          tooltip: 'Add a ruler',
          onPressed: canIncrease ? onIncrease : null,
        ),
      ],
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({
    required this.buttonKey,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final Key buttonKey;
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return IconButton(
      key: buttonKey,
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, size: 18),
      style: IconButton.styleFrom(
        backgroundColor: AppColors.ink.withValues(alpha: enabled ? 0.72 : 0.32),
        foregroundColor: AppColors.goldPale,
        disabledForegroundColor: AppColors.ash,
        side: BorderSide(
          color: enabled
              ? AppColors.gold.withValues(alpha: 0.5)
              : AppColors.hairline,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        minimumSize: const Size(34, 34),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

/// Small uppercase field label used above inputs on the setup screen.
class SetupFieldLabel extends StatelessWidget {
  const SetupFieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text.toUpperCase(),
        style: AppTextStyles.display(
          size: 10.5,
          weight: FontWeight.w600,
          letterSpacing: 1.4,
          color: AppColors.ash,
        ),
      ),
    );
  }
}

/// Muted informational note with a leading icon.
class SetupNote extends StatelessWidget {
  const SetupNote({
    super.key,
    required this.text,
    this.icon = Icons.info_outline_rounded,
    this.color = AppColors.parchmentMuted,
  });

  final String text;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 15, color: color),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: AppTextStyles.body(size: 14, color: color, height: 1.3),
          ),
        ),
      ],
    );
  }
}
