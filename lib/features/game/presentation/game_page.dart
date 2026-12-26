import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../game_engine/game_engine.dart';
import '../../../presentation/widgets/ember_backdrop.dart';
import '../application/game_controller.dart';
import 'dialogs/action_confirm_dialog.dart';
import 'dialogs/building_detail_dialog.dart';
import 'dialogs/economic_report_dialog.dart';
import 'settlement_management_page.dart';
import 'political_page.dart';
import 'widgets/domain_overview_panel.dart';
import 'widgets/economy_panel.dart';
import 'widgets/game_button.dart';
import 'widgets/game_dialog_frame.dart';
import 'widgets/game_top_bar.dart';
import 'widgets/resource_bar.dart';
import 'widgets/settlement_panel.dart';
import 'diplomacy_page.dart';

/// The per-player management dashboard for the active ruler.
///
/// The page renders immutable [GameState] snapshots owned by [GameController]
/// and forwards every gameplay intent to the controller. It never mutates
/// state or decides rules itself: available actions come from the engine's
/// `ConstructionRules.assess*` results, and the controller re-validates each
/// command through `GameCommands`.
class GamePage extends StatefulWidget {
  const GamePage({
    super.key,
    this.controller,
    this.initialState,
    this.disposeController = false,
  }) : assert(
         controller == null || initialState == null,
         'Provide either a controller or an initial state, not both.',
       ),
       assert(
         !disposeController || controller != null,
         'disposeController requires a provided controller.',
       );

  /// Starts a new session from [state]; the page owns the controller.
  const GamePage.fromState(GameState state, {Key? key})
    : this(key: key, initialState: state);

  /// Optional controller for tests or a network session; the page creates its
  /// own when omitted.
  final GameController? controller;

  /// Initial state used when the page owns its controller.
  final GameState? initialState;

  /// Whether a provided (network) controller is owned by this page's route.
  final bool disposeController;

  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> {
  late final GameController _controller;
  late final bool _ownsController;
  String? _selectedSettlementId;
  late String _lastPlayerId;
  bool _endedShown = false;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? GameController(widget.initialState!);
    _lastPlayerId = _controller.state.activePlayerId;
    _controller.addListener(_handleChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_handleChanged);
    if (_ownsController || widget.disposeController) _controller.dispose();
    super.dispose();
  }

  void _handleChanged() {
    final activeId = _controller.state.activePlayerId;
    if (activeId != _lastPlayerId) {
      _lastPlayerId = activeId;
      _selectedSettlementId = null;
    }
    if (mounted) setState(() {});
    final ended = _controller.sessionEndedMessage;
    if (ended != null && !_endedShown) {
      _endedShown = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showSessionEnded(ended),
      );
    }
  }

  Future<void> _showSessionEnded(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => GameDialogFrame(
        key: const Key('game-session-ended-dialog'),
        title: AppStrings.gameSessionEndedTitle,
        icon: Icons.link_off_rounded,
        actions: [
          GameButton(
            key: const Key('game-session-ended-return'),
            label: AppStrings.lobbyReturnToMenu,
            isPrimary: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
        ],
        child: Text(message, style: AppTextStyles.body(size: 16, height: 1.4)),
      ),
    );
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  String? _resolveSettlementId(PlayerDomain domain) {
    if (domain.settlements.isEmpty) return null;
    for (final settlement in domain.settlements) {
      if (settlement.id == _selectedSettlementId) return settlement.id;
    }
    return domain.settlements.first.id;
  }

  void _showNotice(String message, {required bool success}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final color = success ? AppColors.sage : AppColors.danger;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('game-snackbar'),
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
                  key: const Key('game-notice-text'),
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

  Future<void> _inspect(String settlementId, BuildingType type) async {
    final current = _controller.state;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (_) => BuildingDetailDialog(
        state: current,
        playerId: _controller.controlledPlayerId,
        settlementId: settlementId,
        type: type,
      ),
    );
    if (!mounted || proceed != true) return;
    await _confirmAction(settlementId, type);
  }

  Future<void> _confirmAction(String settlementId, BuildingType type) async {
    final current = _controller.state;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ActionConfirmDialog(
        state: current,
        playerId: _controller.controlledPlayerId,
        settlementId: settlementId,
        type: type,
      ),
    );
    if (!mounted || confirmed != true) return;
    await _executeAction(settlementId, type);
  }

  Future<void> _executeAction(String settlementId, BuildingType type) async {
    final state = _controller.state;
    final playerId = _controller.controlledPlayerId;
    final settlement = state.settlementById(settlementId);
    if (settlement == null) return;
    final result = settlement.hasBuilding(type)
        ? await _controller.upgradeBuildingAsync(
            playerId: playerId,
            settlementId: settlementId,
            type: type,
          )
        : await _controller.constructBuildingAsync(
            playerId: playerId,
            settlementId: settlementId,
            type: type,
          );
    if (!mounted) return;
    _showNotice(result.message, success: result.succeeded);
  }

  Future<void> _endTurn() async {
    final result = await _controller.endTurnAsync(
      playerId: _controller.controlledPlayerId,
    );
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

  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => GameDialogFrame(
        title: AppStrings.gameLeaveTitle,
        icon: Icons.logout_rounded,
        maxWidth: 480,
        actions: [
          GameButton(
            key: const Key('leave-stay-button'),
            label: AppStrings.gameStay,
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          GameButton(
            key: const Key('leave-confirm-button'),
            label: AppStrings.gameLeaveConfirm,
            icon: Icons.logout_rounded,
            isPrimary: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
        child: Text(
          AppStrings.gameLeaveBody,
          style: AppTextStyles.body(
            size: 16,
            color: AppColors.parchment,
            height: 1.4,
          ),
        ),
      ),
    );
    if (!mounted || leave != true) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _openDiplomacy() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => DiplomacyPage(controller: _controller),
      ),
    );
  }

  Future<void> _openPolitics() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PoliticalPage(controller: _controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _controller.state;
    final domain = _controller.controlledDomain;
    final selectedSettlementId = _resolveSettlementId(domain);
    final waiting = _controller.isNetworked && !_controller.isMyTurn;

    return Scaffold(
      body: EmberBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              GameTopBar(
                state: state,
                onLeave: _confirmLeave,
                onEndTurn: _endTurn,
                onDiplomacy: _openDiplomacy,
                onPolitics: _openPolitics,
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
                  child: Row(
                    children: [
                      const Icon(
                        Icons.hourglass_top_rounded,
                        size: 16,
                        color: AppColors.emberBright,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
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
                    ],
                  ),
                ),
              ResourceBar(domain: domain),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 1120;
                    final overview = DomainOverviewPanel(
                      state: state,
                      domain: domain,
                    );
                    final settlement = SettlementPanel(
                      state: state,
                      domain: domain,
                      selectedSettlementId: selectedSettlementId,
                      onSelectSettlement: (id) =>
                          setState(() => _selectedSettlementId = id),
                      onManageSettlement: (id) => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => SettlementManagementPage(
                            controller: _controller,
                            settlementId: id,
                          ),
                        ),
                      ),
                      onInspect: _inspect,
                      onConstruct: (settlementId, type) =>
                          _confirmAction(settlementId, type),
                      onUpgrade: (settlementId, type) =>
                          _confirmAction(settlementId, type),
                    );
                    final economy = EconomyPanel(state: state, domain: domain);
                    if (wide) {
                      return SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 3, child: overview),
                            const SizedBox(width: 14),
                            Expanded(flex: 5, child: settlement),
                            const SizedBox(width: 14),
                            Expanded(flex: 3, child: economy),
                          ],
                        ),
                      );
                    }
                    return SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          settlement,
                          const SizedBox(height: 14),
                          economy,
                          const SizedBox(height: 14),
                          overview,
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
