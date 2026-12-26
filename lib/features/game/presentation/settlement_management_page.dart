import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../game_engine/game_engine.dart';
import '../../../presentation/widgets/ember_backdrop.dart';
import '../application/game_controller.dart';
import 'widgets/building_cards.dart';
import 'dialogs/action_confirm_dialog.dart';
import 'dialogs/building_detail_dialog.dart';
import 'dialogs/dialog_parts.dart';
import 'dialogs/economic_report_dialog.dart';
import 'construction_ledger_page.dart';
import 'widgets/game_button.dart';
import 'widgets/game_panel.dart';
import 'widgets/management_top_bar.dart';
import 'widgets/resource_bar.dart';

/// Full-screen inspection and management of one owned settlement.
///
/// Displays the settlement's name, region, development level, standing
/// buildings with their production and upkeep, and its economic value, plus
/// the actions available to construct or upgrade buildings. Every gameplay
/// intent is forwarded to [GameController], which re-validates through
/// `GameCommands`; rejected actions leave state untouched.
class SettlementManagementPage extends StatefulWidget {
  const SettlementManagementPage({
    super.key,
    this.controller,
    this.initialState,
    required this.settlementId,
  }) : assert(
         controller == null || initialState == null,
         'Provide either a controller or an initial state, not both.',
       );

  /// Starts a session from [state]; the page owns the controller.
  factory SettlementManagementPage.fromState(
    GameState state, {
    Key? key,
    required String settlementId,
  }) => SettlementManagementPage(
    key: key,
    initialState: state,
    settlementId: settlementId,
  );

  /// Optional controller for tests; the page creates its own when omitted.
  final GameController? controller;

  /// Initial state used when the page owns its controller.
  final GameState? initialState;

  /// Settlement being managed.
  final String settlementId;

  @override
  State<SettlementManagementPage> createState() =>
      _SettlementManagementPageState();
}

class _SettlementManagementPageState extends State<SettlementManagementPage> {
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
    final settlement = state.settlementById(settlementId);
    if (settlement == null) return;
    final result = settlement.hasBuilding(type)
        ? await _controller.upgradeBuildingAsync(
            playerId: _playerId,
            settlementId: settlementId,
            type: type,
          )
        : await _controller.constructBuildingAsync(
            playerId: _playerId,
            settlementId: settlementId,
            type: type,
          );
    if (!mounted) return;
    _showNotice(result.message, success: result.succeeded);
  }

  Future<void> _endTurn() async {
    final previousPlayerId = _playerId;
    final result = await _controller.endTurnAsync(playerId: previousPlayerId);
    if (!mounted) return;
    final summary = result.roundSummary;
    if (!result.succeeded || summary == null) {
      _showNotice(result.message, success: result.succeeded);
    } else {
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

    if (mounted && _state.activePlayerId != previousPlayerId) {
      Navigator.of(context).maybePop();
    }
  }

  void _showNotice(String message, {required bool success}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final color = success ? AppColors.sage : AppColors.danger;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('management-snackbar'),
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
                  key: const Key('management-notice-text'),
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
                title: settlement?.name ?? widget.settlementId,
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
                      if (settlement == null) ...[
                        GamePanel(
                          title: AppStrings.gameSettlementTitle,
                          child: Text(
                            'Settlement "${widget.settlementId}" was not '
                            'found.',
                            style: AppTextStyles.body(
                              size: 15,
                              color: AppColors.parchmentMuted,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ] else ...[
                        _SettlementHeader(
                          settlement: settlement,
                          region: state.world.regionById(settlement.regionId),
                          owned: _owned,
                        ),
                        const SizedBox(height: 14),
                        _StandingSection(
                          state: state,
                          playerId: _playerId,
                          settlement: settlement,
                          onInspect: _inspect,
                          onUpgrade: (type) =>
                              _confirmAction(widget.settlementId, type),
                        ),
                        const SizedBox(height: 14),
                        _AvailableSection(
                          state: state,
                          playerId: _playerId,
                          settlement: settlement,
                          onInspect: _inspect,
                          onConstruct: (type) =>
                              _confirmAction(widget.settlementId, type),
                        ),
                        const SizedBox(height: 18),
                        Align(
                          alignment: Alignment.centerRight,
                          child: GameButton(
                            key: const Key('manage-open-ledger'),
                            label: AppStrings.gameConstructionLedger,
                            icon: Icons.list_rounded,
                            isPrimary: true,
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ConstructionLedgerPage(
                                  controller: _controller,
                                  settlementId: widget.settlementId,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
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

class _SettlementHeader extends StatelessWidget {
  const _SettlementHeader({
    required this.settlement,
    required this.region,
    required this.owned,
  });

  final Settlement settlement;
  final Region region;
  final bool owned;

  @override
  Widget build(BuildContext context) {
    return GamePanel(
      key: const Key('manage-header'),
      title: AppStrings.gameSettlementTitle,
      icon: Icons.castle_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            settlement.name,
            key: const Key('manage-settlement-name'),
            style: AppTextStyles.display(
              size: 18,
              weight: FontWeight.w700,
              letterSpacing: 0.5,
              color: AppColors.goldPale,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '${region.name}  ·  ${region.terrain.displayName} terrain',
            key: const Key('manage-settlement-region'),
            style: AppTextStyles.body(
              size: 14,
              color: AppColors.parchmentMuted,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              GameStatTile(
                key: const Key('manage-settlement-development-level'),
                label: AppStrings.gameDevelopmentLabel,
                value: '${settlement.developmentLevel}',
              ),
              GameStatTile(
                key: const Key('manage-settlement-buildings-value'),
                label: AppStrings.gameBuildingsLabel,
                value: '${settlement.buildingCount}',
              ),
              GameStatTile(
                key: const Key('manage-settlement-asset-value'),
                label: AppStrings.gameAssetValueLabel,
                value: '${settlement.assetValue} CR',
              ),
            ],
          ),
          if (!owned) ...[
            const SizedBox(height: 10),
            DialogNotice(
              key: const Key('manage-not-owned-notice'),
              message: AppStrings.gameSettlementNotOwned,
            ),
          ],
        ],
      ),
    );
  }
}

class _StandingSection extends StatelessWidget {
  const _StandingSection({
    required this.state,
    required this.playerId,
    required this.settlement,
    required this.onInspect,
    required this.onUpgrade,
  });

  final GameState state;
  final String playerId;
  final Settlement settlement;
  final void Function(String settlementId, BuildingType type) onInspect;
  final void Function(BuildingType type) onUpgrade;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GameSectionHeading(
          AppStrings.gameStandingBuildings,
          count: settlement.buildingCount,
        ),
        const SizedBox(height: 8),
        if (settlement.buildings.isEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
            decoration: BoxDecoration(
              color: AppColors.charcoal.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Text(
              AppStrings.gameNoBuildingsHere,
              style: AppTextStyles.body(
                size: 14,
                color: AppColors.parchmentMuted,
                height: 1.3,
              ),
            ),
          )
        else
          for (final building in settlement.buildings)
            StandingBuildingCard(
              key: Key('manage-standing-${building.type.name}'),
              definition: BuildingCatalog.byType(building.type),
              building: building,
              assessment: ConstructionRules.assessUpgrade(
                state,
                playerId: playerId,
                settlementId: settlement.id,
                type: building.type,
              ),
              onInspect: () => onInspect(settlement.id, building.type),
              onUpgrade: () => onUpgrade(building.type),
            ),
      ],
    );
  }
}

class _AvailableSection extends StatelessWidget {
  const _AvailableSection({
    required this.state,
    required this.playerId,
    required this.settlement,
    required this.onInspect,
    required this.onConstruct,
  });

  final GameState state;
  final String playerId;
  final Settlement settlement;
  final void Function(String settlementId, BuildingType type) onInspect;
  final void Function(BuildingType type) onConstruct;

  @override
  Widget build(BuildContext context) {
    final available = [
      for (final type in BuildingType.values)
        if (!settlement.hasBuilding(type)) type,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GameSectionHeading(
          AppStrings.gameAvailableBuildings,
          count: available.length,
        ),
        const SizedBox(height: 8),
        for (final type in available)
          AvailableBuildingCard(
            key: Key('manage-available-${type.name}'),
            definition: BuildingCatalog.byType(type),
            assessment: ConstructionRules.assessConstruction(
              state,
              playerId: playerId,
              settlementId: settlement.id,
              type: type,
            ),
            onInspect: () => onInspect(settlement.id, type),
            onConstruct: () => onConstruct(type),
          ),
      ],
    );
  }
}
