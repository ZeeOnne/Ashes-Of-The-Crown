import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../game_engine/game_engine.dart';
import '../../../presentation/widgets/ember_backdrop.dart';
import '../application/game_controller.dart';
import 'game_formatting.dart';
import 'dialogs/action_confirm_dialog.dart';
import 'dialogs/building_detail_dialog.dart';
import 'dialogs/dialog_parts.dart';
import 'dialogs/economic_report_dialog.dart';
import 'widgets/building_visuals.dart';
import 'widgets/game_button.dart';
import 'widgets/game_panel.dart';
import 'widgets/management_top_bar.dart';
import 'widgets/resource_bar.dart';

/// Construction ledger for one settlement: every building type with its
/// live cost, effects, requirements, and affordability, assessed by the
/// engine against the current state.
///
/// The player selects a building to review its details before confirming
/// construction or upgrade. Every action runs through [GameController] and
/// `GameCommands`; rejected actions leave state untouched.
class ConstructionLedgerPage extends StatefulWidget {
  const ConstructionLedgerPage({
    super.key,
    this.controller,
    this.initialState,
    required this.settlementId,
  }) : assert(
         controller == null || initialState == null,
         'Provide either a controller or an initial state, not both.',
       );

  /// Starts a session from [state]; the page owns the controller.
  factory ConstructionLedgerPage.fromState(
    GameState state, {
    Key? key,
    required String settlementId,
  }) => ConstructionLedgerPage(
    key: key,
    initialState: state,
    settlementId: settlementId,
  );

  /// Optional controller for tests; the page creates its own when omitted.
  final GameController? controller;

  /// Initial state used when the page owns its controller.
  final GameState? initialState;

  /// Settlement being built in.
  final String settlementId;

  @override
  State<ConstructionLedgerPage> createState() => _ConstructionLedgerPageState();
}

class _ConstructionLedgerPageState extends State<ConstructionLedgerPage> {
  late final GameController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? GameController(widget.initialState!);
    _controller.addListener(_handleChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_handleChanged);
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  void _handleChanged() {
    if (mounted) setState(() {});
  }

  GameState get _state => _controller.state;
  String get _playerId => _controller.controlledPlayerId;

  /// Whether the active player owns the managed settlement's region.
  bool get _owned {
    final settlement = _state.settlementById(widget.settlementId);
    if (settlement == null) return false;
    return _state.territoryOf(settlement.regionId).ownerId == _playerId;
  }

  Future<void> _inspect(BuildingType type) async {
    final current = _controller.state;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (_) => BuildingDetailDialog(
        state: current,
        playerId: _controller.controlledPlayerId,
        settlementId: widget.settlementId,
        type: type,
      ),
    );
    if (!mounted || proceed != true) return;
    await _confirmAction(type);
  }

  Future<void> _confirmAction(BuildingType type) async {
    final current = _controller.state;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ActionConfirmDialog(
        state: current,
        playerId: _controller.controlledPlayerId,
        settlementId: widget.settlementId,
        type: type,
      ),
    );
    if (!mounted || confirmed != true) return;
    await _executeAction(type);
  }

  Future<void> _executeAction(BuildingType type) async {
    final state = _controller.state;
    final settlement = state.settlementById(widget.settlementId);
    if (settlement == null) return;
    final result = settlement.hasBuilding(type)
        ? await _controller.upgradeBuildingAsync(
            playerId: _playerId,
            settlementId: widget.settlementId,
            type: type,
          )
        : await _controller.constructBuildingAsync(
            playerId: _playerId,
            settlementId: widget.settlementId,
            type: type,
          );
    if (!mounted) return;
    _showNotice(result.message, success: result.succeeded);
  }

  Future<void> _endTurn() async {
    final result = await _controller.endTurnAsync(playerId: _playerId);
    if (!mounted) return;
    final summary = result.roundSummary;
    if (!result.succeeded || summary == null) {
      _showNotice(result.message, success: result.succeeded);
      return;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          EconomicReportDialog(summary: summary, state: _controller.state),
    );
    if (!mounted) return;
    _showNotice(
      AppStrings.gameResolvedRound(summary.completedRound),
      success: true,
    );
  }

  void _showNotice(String message, {required bool success}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final color = success ? AppColors.sage : AppColors.danger;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('ledger-snackbar'),
          behavior: SnackBarBehavior.floating,
          width: MediaQuery.sizeOf(context).width.clamp(280.0, 560.0),
          backgroundColor: AppColors.charcoal,
          duration: Duration(seconds: success ? 3 : 4),
          content: Row(
            children: [
              Icon(
                success
                    ? Icons.check_circle_rounded
                    : Icons.error_outline_rounded,
                size: 18,
                color: color,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  key: const Key('ledger-notice-text'),
                  style: AppTextStyles.body(
                    size: 15,
                    color: AppColors.parchment,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final settlement = state.settlementById(widget.settlementId);
    final domain = _controller.controlledDomain;
    final waiting = _controller.isNetworked && !_controller.isMyTurn;

    return Scaffold(
      body: EmberBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              ManagementTopBar(
                state: state,
                title: AppStrings.gameConstructionLedger,
                onBack: () => Navigator.of(context).maybePop(),
                onEndTurn: _endTurn,
                canEndTurn:
                    !_controller.isNetworked ||
                    (_controller.isMyTurn && !_controller.isSubmitting),
              ),
              if (waiting)
                Container(
                  key: const Key('game-waiting-banner'),
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 9,
                  ),
                  color: AppColors.emberDeep.withValues(alpha: 0.45),
                  child: Text(
                    AppStrings.gameWaitingForTurn(
                      state.activePlayer.displayName,
                    ),
                    style: AppTextStyles.body(
                      size: 13.5,
                      color: AppColors.parchment,
                      height: 1.3,
                    ),
                  ),
                ),
              ResourceBar(domain: domain),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      GamePanel(
                        key: const Key('ledger-panel'),
                        title: AppStrings.gameConstructionLedger,
                        icon: Icons.list_rounded,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (settlement != null) ...[
                              Text(
                                '${settlement.name}  ·  '
                                '${state.world.regionById(settlement.regionId).name}',
                                key: const Key('ledger-settlement'),
                                style: AppTextStyles.display(
                                  size: 15,
                                  weight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                  color: AppColors.goldPale,
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                            if (settlement == null || !_owned) ...[
                              DialogNotice(
                                key: const Key('ledger-not-owned-notice'),
                                message: settlement == null
                                    ? 'Settlement "${widget.settlementId}" was not found.'
                                    : AppStrings.gameSettlementNotOwned,
                              ),
                              const SizedBox(height: 10),
                            ],
                            for (final type in BuildingType.values)
                              _LedgerEntry(
                                key: Key('ledger-${type.name}'),
                                state: state,
                                playerId: _playerId,
                                settlementId: widget.settlementId,
                                settlement: settlement,
                                type: type,
                                owned: _owned,
                                onInspect: _inspect,
                                onAction: _confirmAction,
                              ),
                          ],
                        ),
                      ),
                    ],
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

class _LedgerEntry extends StatelessWidget {
  const _LedgerEntry({
    super.key,
    required this.state,
    required this.playerId,
    required this.settlementId,
    required this.settlement,
    required this.type,
    required this.owned,
    required this.onInspect,
    required this.onAction,
  });

  final GameState state;
  final String playerId;
  final String settlementId;
  final BuildingType type;
  final Settlement? settlement;
  final bool owned;
  final void Function(BuildingType type) onInspect;
  final void Function(BuildingType type) onAction;

  @override
  Widget build(BuildContext context) {
    if (settlement == null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: BoxDecoration(
          color: AppColors.charcoal.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Text(
          'Settlement "$settlementId" could not be loaded.',
          style: AppTextStyles.body(
            size: 14,
            color: AppColors.parchmentMuted,
            height: 1.3,
          ),
        ),
      );
    }

    final definition = BuildingCatalog.byType(type);
    final building = settlement!.buildingOf(type);
    final isConstruct = building == null;
    final assessment = isConstruct
        ? ConstructionRules.assessConstruction(
            state,
            playerId: playerId,
            settlementId: settlement!.id,
            type: type,
          )
        : ConstructionRules.assessUpgrade(
            state,
            playerId: playerId,
            settlementId: settlement!.id,
            type: type,
          );
    final reason = blockedReason(assessment);
    final targetLevel = assessment.targetLevel;

    String statusText;
    Color statusColor;
    bool actionAllowed;
    if (!owned) {
      statusText = 'Not owned by your domain';
      statusColor = AppColors.ash;
      actionAllowed = false;
    } else if (isConstruct) {
      if (assessment.isAllowed) {
        statusText = 'Ready to construct';
        statusColor = AppColors.sage;
        actionAllowed = true;
      } else {
        statusText = reason ?? 'Unavailable';
        statusColor =
            assessment.blockingError == ConstructionError.insufficientResources
            ? AppColors.danger
            : AppColors.emberBright;
        actionAllowed = false;
      }
    } else if (building.level >= definition.maxLevel) {
      statusText = 'Maximum development level reached';
      statusColor = AppColors.ash;
      actionAllowed = false;
    } else if (assessment.isAllowed) {
      statusText =
          'Ready to upgrade to ${AppStrings.dialogLevel(targetLevel!)}';
      statusColor = AppColors.sage;
      actionAllowed = true;
    } else {
      statusText = reason ?? 'Unavailable';
      statusColor =
          assessment.blockingError == ConstructionError.insufficientResources
          ? AppColors.danger
          : AppColors.emberBright;
      actionAllowed = false;
    }

    final target =
        assessment.targetLevelData ??
        (isConstruct
            ? definition.construction
            : definition.levelDefinition(building.level));
    final effectSummary = levelEffectSummary(target);
    final requirementSummary = formatRequirementSummary(
      assessment.requirements,
    );
    final showRequirements =
        requirementSummary != AppStrings.dialogRequirementNone;

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              definition.name,
              style: AppTextStyles.display(
                size: 15.5,
                weight: FontWeight.w700,
                letterSpacing: 0.3,
                color: AppColors.parchment,
              ),
            ),
            if (building != null) ...[
              const SizedBox(width: 8),
              LevelPips(level: building.level, maxLevel: definition.maxLevel),
              const SizedBox(width: 6),
              Text(
                AppStrings.dialogLevelOf(building.level, definition.maxLevel),
                style: AppTextStyles.display(
                  size: 9,
                  weight: FontWeight.w600,
                  letterSpacing: 0.7,
                  color: AppColors.parchmentMuted,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 3),
        Text(
          AppStrings.gameCostLine(formatResourceList(assessment.cost)),
          style: AppTextStyles.body(
            size: 13.5,
            weight: FontWeight.w600,
            color: AppColors.goldPale,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          effectSummary,
          style: AppTextStyles.body(
            size: 13.5,
            color: AppColors.parchmentMuted,
            height: 1.3,
          ),
        ),
        if (showRequirements) ...[
          const SizedBox(height: 3),
          Text(
            'Requires: $requirementSummary',
            style: AppTextStyles.body(
              size: 13,
              color: AppColors.ash,
              height: 1.3,
            ),
          ),
        ],
        const SizedBox(height: 6),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                actionAllowed
                    ? Icons.check_circle_outline_rounded
                    : Icons.warning_amber_rounded,
                size: 13,
                color: statusColor,
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                statusText,
                key: Key('ledger-status-${type.name}'),
                style: AppTextStyles.body(
                  size: 13,
                  weight: FontWeight.w600,
                  color: statusColor,
                  height: 1.25,
                ),
              ),
            ),
          ],
        ),
      ],
    );

    final actionLabel = isConstruct
        ? AppStrings.gameConstruct
        : AppStrings.gameUpgradeTo(targetLevel ?? (building.level + 1));
    final buttons = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GameButton(
          key: Key('ledger-review-${type.name}'),
          label: AppStrings.gameReviewDetails,
          icon: Icons.search_rounded,
          dense: true,
          onPressed: () => onInspect(type),
        ),
        const SizedBox(height: 8),
        GameButton(
          key: Key('ledger-action-${type.name}'),
          label: actionLabel,
          icon: isConstruct ? Icons.add_rounded : Icons.arrow_upward_rounded,
          isPrimary: true,
          dense: true,
          onPressed: actionAllowed ? () => onAction(type) : null,
        ),
      ],
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: AppColors.charcoal.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.hairline),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 620;
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                info,
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerRight, child: buttons),
              ],
            );
          }
          return Row(
            children: [
              SizedBox(
                width: 40,
                child: BuildingIconBadge(type: type, size: 40),
              ),
              const SizedBox(width: 10),
              Expanded(child: info),
              const SizedBox(width: 10),
              buttons,
            ],
          );
        },
      ),
    );
  }
}
