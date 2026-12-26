import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../presentation/widgets/ember_backdrop.dart';
import '../../game/presentation/game_page.dart';
import '../../game/presentation/widgets/game_button.dart';
import '../application/new_game_controller.dart';
import 'widgets/setup_configure_step.dart';
import 'widgets/setup_review_step.dart';

/// New Game setup: a two-step wizard (configure, then review and start).
///
/// All configuration lives in [NewGameController]; this page only renders the
/// draft and forwards user intent. Starting a valid campaign replaces this
/// route with the game dashboard.
class NewGamePage extends StatefulWidget {
  const NewGamePage({super.key, this.controller});

  /// Optional controller for tests; the page creates its own when omitted.
  final NewGameController? controller;

  @override
  State<NewGamePage> createState() => _NewGamePageState();
}

class _NewGamePageState extends State<NewGamePage> {
  late final NewGameController _controller;
  late final bool _ownsController;
  final TextEditingController _seedController = TextEditingController();
  final List<TextEditingController> _nameControllers = [];

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? NewGameController();
    _syncTextControllers();
    _controller.addListener(_handleChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_handleChanged);
    if (_ownsController) _controller.dispose();
    _seedController.dispose();
    for (final controller in _nameControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _handleChanged() {
    _syncTextControllers();
    if (mounted) setState(() {});
  }

  /// Mirrors controller state into the text fields without clobbering what
  /// the user is typing.
  void _syncTextControllers() {
    if (_seedController.text != _controller.seedText) {
      _setText(_seedController, _controller.seedText);
    }
    final players = _controller.players;
    for (var i = 0; i < players.length; i++) {
      if (i >= _nameControllers.length) {
        _nameControllers.add(
          TextEditingController(text: players[i].displayName),
        );
      } else if (_nameControllers[i].text != players[i].displayName) {
        _setText(_nameControllers[i], players[i].displayName);
      }
    }
  }

  void _setText(TextEditingController controller, String text) {
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _goToMainMenu() {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _generateSeed() {
    _controller.generateSeed();
  }

  void _startCampaign() {
    final state = _controller.startGame();
    if (!mounted || state == null) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => GamePage.fromState(state)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reviewing = _controller.isReviewing;
    return Scaffold(
      body: EmberBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              _SetupHeader(
                reviewing: reviewing,
                stepLabel: AppStrings.setupStepOf(reviewing ? 2 : 1, 2),
                onMainMenu: _goToMainMenu,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1040),
                      child: reviewing
                          ? SetupReviewStep(controller: _controller)
                          : SetupConfigureStep(
                              controller: _controller,
                              seedController: _seedController,
                              nameControllers: _nameControllers,
                              onGenerateSeed: _generateSeed,
                            ),
                    ),
                  ),
                ),
              ),
              _SetupFooter(
                reviewing: reviewing,
                isValid: _controller.isValid,
                message:
                    _controller.startError ??
                    (_controller.validationErrors.isEmpty
                        ? null
                        : _controller.validationErrors.first),
                onReview: _controller.goToReview,
                onBack: _controller.backToEdit,
                onStart: _startCampaign,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SetupHeader extends StatelessWidget {
  const _SetupHeader({
    required this.reviewing,
    required this.stepLabel,
    required this.onMainMenu,
  });

  final bool reviewing;
  final String stepLabel;
  final VoidCallback onMainMenu;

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
          constraints: const BoxConstraints(maxWidth: 1040),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 780;
              final stepPills = _StepPills(reviewing: reviewing);
              final mainMenu = GameButton(
                key: const Key('setup-main-menu-button'),
                label: AppStrings.setupMainMenu,
                icon: Icons.arrow_back_rounded,
                dense: true,
                onPressed: onMainMenu,
              );
              final titleBlock = Column(
                crossAxisAlignment: narrow
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  Text(
                    AppStrings.setupKicker,
                    style: AppTextStyles.display(
                      size: 10.5,
                      weight: FontWeight.w700,
                      letterSpacing: 2.4,
                      color: AppColors.gold,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    reviewing
                        ? AppStrings.setupReviewTitle
                        : AppStrings.setupConfigureTitle,
                    textAlign: narrow ? TextAlign.center : TextAlign.start,
                    style: AppTextStyles.display(
                      size: narrow ? 21 : 25,
                      weight: FontWeight.w700,
                      letterSpacing: 1.4,
                      height: 1.15,
                      color: AppColors.goldPale,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    reviewing
                        ? AppStrings.setupReviewSubtitle
                        : AppStrings.setupConfigureSubtitle,
                    textAlign: narrow ? TextAlign.center : TextAlign.start,
                    style: AppTextStyles.body(
                      size: 14.5,
                      color: AppColors.parchmentMuted,
                      height: 1.3,
                    ),
                  ),
                ],
              );

              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        mainMenu,
                        const Spacer(),
                        Text(
                          stepLabel.toUpperCase(),
                          style: AppTextStyles.display(
                            size: 10.5,
                            weight: FontWeight.w700,
                            letterSpacing: 1.6,
                            color: AppColors.parchmentMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    titleBlock,
                    const SizedBox(height: 10),
                    Center(child: stepPills),
                  ],
                );
              }

              return Row(
                children: [
                  mainMenu,
                  const SizedBox(width: 18),
                  Expanded(child: titleBlock),
                  const SizedBox(width: 16),
                  stepPills,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _StepPills extends StatelessWidget {
  const _StepPills({required this.reviewing});

  final bool reviewing;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepPill(
          number: 1,
          label: AppStrings.setupConfigureStep,
          active: !reviewing,
          done: reviewing,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Icon(
            Icons.chevron_right_rounded,
            size: 16,
            color: AppColors.ash,
          ),
        ),
        _StepPill(
          number: 2,
          label: AppStrings.setupReviewStep,
          active: reviewing,
          done: false,
        ),
      ],
    );
  }
}

class _StepPill extends StatelessWidget {
  const _StepPill({
    required this.number,
    required this.label,
    required this.active,
    required this.done,
  });

  final int number;
  final String label;
  final bool active;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final borderColor = active
        ? AppColors.goldBright
        : done
        ? AppColors.gold.withValues(alpha: 0.5)
        : AppColors.hairline;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: active
            ? AppColors.gold.withValues(alpha: 0.16)
            : AppColors.ink.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            done ? Icons.check_rounded : Icons.circle,
            size: done ? 13 : 8,
            color: active || done ? AppColors.goldBright : AppColors.ash,
          ),
          const SizedBox(width: 6),
          Text(
            '$number. $label',
            style: AppTextStyles.display(
              size: 10.5,
              weight: FontWeight.w700,
              letterSpacing: 1.0,
              color: active ? AppColors.goldPale : AppColors.parchmentMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _SetupFooter extends StatelessWidget {
  const _SetupFooter({
    required this.reviewing,
    required this.isValid,
    required this.message,
    required this.onReview,
    required this.onBack,
    required this.onStart,
  });

  final bool reviewing;
  final bool isValid;
  final String? message;
  final VoidCallback onReview;
  final VoidCallback onBack;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final errorLine = message == null
        ? null
        : Row(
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
                  message!,
                  key: const Key('setup-validation-message'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.body(
                    size: 14.5,
                    color: AppColors.danger,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          );
    final primary = reviewing
        ? GameButton(
            key: const Key('setup-start-button'),
            label: AppStrings.setupStartCampaign,
            icon: Icons.flag_rounded,
            isPrimary: true,
            onPressed: onStart,
          )
        : GameButton(
            key: const Key('setup-review-button'),
            label: AppStrings.setupReviewCampaign,
            icon: Icons.fact_check_rounded,
            isPrimary: true,
            onPressed: isValid ? onReview : null,
          );
    final back = GameButton(
      key: const Key('setup-back-button'),
      label: AppStrings.setupBackToEdit,
      icon: Icons.edit_rounded,
      onPressed: onBack,
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.88),
        border: Border(
          top: BorderSide(color: AppColors.gold.withValues(alpha: 0.24)),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 620;
              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (errorLine != null) ...[
                      errorLine,
                      const SizedBox(height: 8),
                    ],
                    Row(
                      children: [
                        if (reviewing) ...[
                          Expanded(child: back),
                          const SizedBox(width: 10),
                        ],
                        Expanded(child: primary),
                      ],
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: errorLine ?? const SizedBox.shrink()),
                  if (errorLine != null) const SizedBox(width: 16),
                  if (reviewing) ...[back, const SizedBox(width: 10)],
                  primary,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
