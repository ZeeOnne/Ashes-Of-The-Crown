import 'package:flutter/material.dart';

import '../../../core/localization/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../game_engine/game_engine.dart';
import '../application/game_controller.dart';
import 'widgets/game_button.dart';
import 'widgets/game_dialog_frame.dart';
import 'widgets/game_panel.dart';
import '../../../presentation/widgets/ember_backdrop.dart';

/// The political interface: legitimacy, influence, council estates, crown
/// claims, political proposals, and the restoration of the Crown.
///
/// Renders immutable [GameState] snapshots owned by [GameController] and
/// forwards every political intent to the controller. The page never mutates
/// political state or decides rules itself.
class PoliticalPage extends StatefulWidget {
  const PoliticalPage({super.key, this.controller, this.initialState})
    : assert(controller == null || initialState == null);

  final GameController? controller;
  final GameState? initialState;

  @override
  State<PoliticalPage> createState() => _PoliticalPageState();
}

class _PoliticalPageState extends State<PoliticalPage> {
  late final GameController _controller;
  PoliticalProposalType? _newProposalType;
  String? _proposalTarget;
  int? _influenceOffered;
  EstateId? _proposalEstate;
  String? _concession;
  int? _influenceGranted;
  String? _commitment;
  String? _supportingClaimant;
  String? _yieldingClaimant;
  String? _successionTerms;
  String? _constitutionalSettlement;
  int? _expirationTurn;
  String? _negotiationConcession;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? GameController(widget.initialState!);
    _controller.addListener(_handleChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_handleChanged);
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  void _handleChanged() {
    if (mounted) setState(() {});
  }

  GameState get _state => _controller.state;
  PoliticalState get _political => _state.politicalState;
  String get _me => _controller.controlledPlayerId;
  PoliticalProfile? get _profile => _political.profileOf(_me);
  int get _legitimacy => _profile?.legitimacy.value ?? 0;
  int get _influence =>
      _state.playerById(_me)?.resources[ResourceType.influence] ?? 0;
  List<CrownClaim> get _activeClaims => _political.activeClaims;
  List<CrownClaim> get _historicalClaims =>
      _political.claims.where((c) => !c.isActive).toList();
  List<PoliticalProposal> get _pendingProposals => _political.pendingProposals;
  List<PoliticalProposal> get _resolvedProposals =>
      _political.proposals.where((p) => !p.isPending).toList();
  Restoration? get _restoration => _political.restoration;
  CouncilOfAetherion get _council => _political.council;
  List<PoliticalEvent> get _events => _political.events;
  List<PlayerState> get _others =>
      _state.players.where((p) => p.id != _me).toList();
  CrownClaim? get _myActiveClaim => _political.activeClaimFor(_me);
  bool get _canAct => _controller.isMyTurn && !_controller.isSubmitting;

  PoliticalSupport? _supportFor(String claimantId) =>
      _council.supportFor(claimantId, _state.round);

  String _claimantName(String id) {
    final player = _state.playerById(id);
    return player?.displayName ?? id;
  }

  Future<void> _submit(Future<GameCommandResult> Function() action) async {
    if (!_canAct) {
      _showNotice(AppStrings.politicsNotYourTurn, success: false);
      return;
    }
    final result = await action();
    if (!mounted) return;
    _showNotice(result.message, success: result.succeeded);
  }

  Future<void> _establishClaim(ClaimType type) async {
    await _submit(
      () => _controller.establishClaimAsync(playerId: _me, claimType: type),
    );
  }

  Future<void> _strengthenClaim() async {
    await _submit(() => _controller.strengthenClaimAsync(playerId: _me));
  }

  Future<void> _challengeClaim(String claimId) async {
    await _submit(
      () => _controller.challengeClaimAsync(playerId: _me, claimId: claimId),
    );
  }

  Future<void> _withdrawClaim() async {
    await _submit(() => _controller.withdrawClaimAsync(playerId: _me));
  }

  Future<void> _endorseClaimant(String claimId) async {
    await _submit(
      () => _controller.endorseClaimantAsync(playerId: _me, claimId: claimId),
    );
  }

  Future<void> _negotiateEstate(EstateId estateId) async {
    final concession = _negotiationConcession;
    if (concession == null || concession.trim().isEmpty) {
      _showNotice(AppStrings.politicsConcessionHint, success: false);
      return;
    }
    await _submit(
      () => _controller.negotiateCouncilEstateAsync(
        playerId: _me,
        estateId: estateId,
        concession: concession,
      ),
    );
    if (!mounted) return;
    setState(() => _negotiationConcession = null);
  }

  Future<void> _createPoliticalProposal() async {
    if (_newProposalType == null || _proposalTarget == null) {
      _showNotice(AppStrings.politicsProposalTo, success: false);
      return;
    }
    await _submit(
      () => _controller.createPoliticalProposalAsync(
        playerId: _me,
        targetPlayerId: _proposalTarget!,
        proposalType: _newProposalType!,
        influenceOffered: _influenceOffered,
        estateId: _proposalEstate,
        concession: _concession,
        influenceGranted: _influenceGranted,
        commitment: _commitment,
        supportingClaimantId: _supportingClaimant,
        yieldingClaimantId: _yieldingClaimant,
        terms: _successionTerms,
        settlement: _constitutionalSettlement,
        expirationTurn: _expirationTurn,
      ),
    );
    if (!mounted) return;
    _resetProposalComposer();
  }

  Future<void> _acceptProposal(String proposalId) async {
    await _submit(
      () => _controller.acceptPoliticalProposalAsync(
        playerId: _me,
        proposalId: proposalId,
        currentTurn: _state.round,
      ),
    );
  }

  Future<void> _rejectProposal(String proposalId) async {
    await _submit(
      () => _controller.rejectPoliticalProposalAsync(
        playerId: _me,
        proposalId: proposalId,
        currentTurn: _state.round,
      ),
    );
  }

  Future<void> _withdrawProposal(String proposalId) async {
    await _submit(
      () => _controller.withdrawPoliticalProposalAsync(
        playerId: _me,
        proposalId: proposalId,
        currentTurn: _state.round,
      ),
    );
  }

  Future<void> _attemptRestoration() async {
    await _submit(() => _controller.attemptRestorationAsync(playerId: _me));
  }

  void _resetProposalComposer() {
    setState(() {
      _newProposalType = null;
      _proposalTarget = null;
      _influenceOffered = null;
      _proposalEstate = null;
      _concession = null;
      _influenceGranted = null;
      _commitment = null;
      _supportingClaimant = null;
      _yieldingClaimant = null;
      _successionTerms = null;
      _constitutionalSettlement = null;
      _expirationTurn = null;
    });
  }

  void _showNotice(String message, {required bool success}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('politics-snackbar'),
          behavior: SnackBarBehavior.floating,
          width: MediaQuery.sizeOf(context).width.clamp(280.0, 560.0),
          backgroundColor: success ? AppColors.sage : AppColors.danger,
          duration: const Duration(seconds: 4),
          content: Row(
            children: [
              Icon(
                success
                    ? Icons.check_circle_rounded
                    : Icons.error_outline_rounded,
                size: 18,
                color: AppColors.parchment,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  key: const Key('politics-notice-text'),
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
      );
  }

  bool _canEstablishClaim() {
    if (_myActiveClaim != null) return false;
    if (_legitimacy < 25) return false;
    if (_influence < 10) return false;
    return _canAct;
  }

  bool _canBeginRestoration() {
    if (_political.restorationCompleted) return false;
    if (_myActiveClaim == null) return false;
    if (_legitimacy < 75) return false;
    return _canAct;
  }

  Widget _overviewPanel() {
    final support = _myActiveClaim != null ? _supportFor(_me) : null;
    final restorationEligible =
        _canBeginRestoration() || (_myActiveClaim != null && _legitimacy >= 75);

    return GamePanel(
      title: AppStrings.politicsOverview,
      icon: Icons.account_balance_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _StatCard(
                  key: const Key('politics-legitimacy-card'),
                  label: AppStrings.politicsLegitimacy,
                  value: '$_legitimacy / 100',
                  subtitle: AppStrings.politicsLegitimacySubtitle,
                  accent: AppColors.gold,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _StatCard(
                  key: const Key('politics-influence-card'),
                  label: AppStrings.politicsInfluence,
                  value: '$_influence',
                  subtitle: AppStrings.politicsInfluenceSubtitle,
                  accent: AppColors.emberBright,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _InfoTile(
                  key: const Key('politics-claimant-tile'),
                  label: AppStrings.politicsClaimant,
                  value: _myActiveClaim != null
                      ? '${_claimantName(_myActiveClaim!.claimantId)} (${_politicalClaimStageLabel(_myActiveClaim!.stage)})'
                      : AppStrings.politicsNoClaimant,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _InfoTile(
                  key: const Key('politics-recognition-tile'),
                  label: AppStrings.politicsRecognition,
                  value: '${_profile?.recognizedBy.length ?? 0} rulers',
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (support != null) ...[
            _InfoTile(
              key: const Key('politics-council-support-tile'),
              label: AppStrings.politicsCouncilSupport,
              value:
                  '${support.weightedSupport}/100 ${support.endorsed ? '— endorsed' : ''}',
            ),
            const SizedBox(height: 14),
          ],
          _InfoTile(
            key: const Key('politics-restoration-eligibility-tile'),
            label: AppStrings.politicsRestorationEligible,
            value: restorationEligible
                ? AppStrings.politicsRestorationEligible
                : AppStrings.politicsRestorationNotEligible,
            color: restorationEligible ? AppColors.sage : AppColors.ash,
          ),
          const SizedBox(height: 14),
          _ActionRow(
            key: const Key('politics-establish-claim-button'),
            label: AppStrings.politicsEstablishClaim,
            enabled: _canEstablishClaim(),
            onPressed: _openClaimComposer,
            subtitle: AppStrings.politicsInfluenceCost.replaceAll(
              '{cost}',
              '10',
            ),
          ),
          const SizedBox(height: 8),
          if (_myActiveClaim != null) ...[
            _ActionRow(
              key: const Key('politics-strengthen-claim-button'),
              label: AppStrings.politicsStrengthenClaim,
              enabled: _canAct && _influence >= 5,
              onPressed: _strengthenClaim,
              subtitle: AppStrings.politicsInfluenceCost.replaceAll(
                '{cost}',
                '5',
              ),
            ),
            const SizedBox(height: 8),
            _ActionRow(
              key: const Key('politics-withdraw-claim-button'),
              label: AppStrings.politicsWithdrawClaim,
              enabled: _canAct,
              onPressed: _withdrawClaim,
            ),
          ],
          const SizedBox(height: 14),
          _ActionRow(
            key: const Key('politics-begin-restoration-button'),
            label: AppStrings.politicsRestoreTheCrown,
            enabled: restorationEligible,
            onPressed: _attemptRestoration,
            isPrimary: true,
            subtitle: _restorationEligibilityNote(),
          ),
        ],
      ),
    );
  }

  String _restorationEligibilityNote() {
    if (_political.restorationCompleted) {
      return AppStrings.politicsRestorationAlreadyCompleted;
    }
    if (_myActiveClaim == null) {
      return 'An active claim is required.';
    }
    if (_legitimacy < 75) {
      return 'Legitimacy of 75 required (currently $_legitimacy).';
    }
    return 'All preconditions met.';
  }

  Widget _councilPanel() {
    return GamePanel(
      title: AppStrings.politicsCouncil,
      icon: Icons.groups_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_council.estates.isEmpty)
            Text(
              AppStrings.politicsNoEstates,
              style: AppTextStyles.body(
                size: 14,
                color: AppColors.ash,
                height: 1.4,
              ),
            )
          else
            ..._council.estates.map((estate) {
              final support = estate.supportFor(_me);
              return _EstateRow(
                key: Key('politics-estate-${estate.id.name}'),
                estate: estate,
                supportToMe: support,
                canAct: _canAct,
                onNegotiate: () => _openNegotiationDialog(estate.id),
              );
            }),
        ],
      ),
    );
  }

  Widget _claimsPanel() {
    return GamePanel(
      title: AppStrings.politicsClaims,
      icon: Icons.format_size,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_activeClaims.isEmpty)
            Text(
              AppStrings.politicsNoClaims,
              style: AppTextStyles.body(
                size: 14,
                color: AppColors.ash,
                height: 1.4,
              ),
            )
          else
            ..._activeClaims.map((claim) {
              final claimant = _claimantName(claim.claimantId);
              final support = _supportFor(claim.claimantId);
              final recognizers = claim.supporters.length;
              return _ClaimCard(
                key: Key('politics-claim-${claim.id}'),
                claim: claim,
                claimantName: claimant,
                weightedSupport: support?.weightedSupport ?? 0,
                endorsed: support?.endorsed ?? false,
                recognizers: recognizers,
                canAct: _canAct,
                isMine: claim.claimantId == _me,
                onChallenge: claim.claimantId != _me
                    ? () => _challengeClaim(claim.id)
                    : null,
                onEndorse: claim.claimantId != _me
                    ? () => _endorseClaimant(claim.id)
                    : null,
              );
            }),
          const SizedBox(height: 14),
          Text(
            'Resolved Claims'.toUpperCase(),
            style: AppTextStyles.display(
              size: 10.5,
              weight: FontWeight.w700,
              letterSpacing: 1.6,
              color: AppColors.gold,
            ),
          ),
          if (_historicalClaims.isEmpty)
            Text(
              AppStrings.politicsNoClaims,
              style: AppTextStyles.body(
                size: 12,
                color: AppColors.ash,
                height: 1.4,
              ),
            )
          else
            ..._historicalClaims.take(6).map((claim) {
              return _HistoricalClaimRow(
                key: Key('politics-historical-claim-${claim.id}'),
                claim: claim,
                claimantName: _claimantName(claim.claimantId),
              );
            }),
        ],
      ),
    );
  }

  Widget _proposalsPanel() {
    return GamePanel(
      title: AppStrings.politicsProposals,
      icon: Icons.description_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_pendingProposals.isEmpty)
            Text(
              AppStrings.politicsNoProposals,
              style: AppTextStyles.body(
                size: 14,
                color: AppColors.ash,
                height: 1.4,
              ),
            )
          else
            ..._pendingProposals.map((proposal) {
              final otherId = proposal.proposerId == _me
                  ? proposal.receiverId
                  : proposal.proposerId;
              return _ProposalRow(
                key: Key('politics-proposal-${proposal.id}'),
                proposal: proposal,
                otherName: _claimantName(otherId),
                isProposer: proposal.proposerId == _me,
                isReceiver: proposal.receiverId == _me,
                canAct: _canAct,
                onAccept: proposal.receiverId == _me
                    ? () => _acceptProposal(proposal.id)
                    : null,
                onReject: proposal.receiverId == _me
                    ? () => _rejectProposal(proposal.id)
                    : null,
                onWithdraw: proposal.proposerId == _me
                    ? () => _withdrawProposal(proposal.id)
                    : null,
                turnsRemaining: proposal.expirationTurn == null
                    ? null
                    : proposal.expirationTurn! - _state.round,
              );
            }),
          const SizedBox(height: 14),
          _ActionRow(
            key: const Key('politics-new-proposal-button'),
            label: AppStrings.politicsNewProposal,
            enabled: _canAct,
            onPressed: _openProposalComposer,
          ),
          const SizedBox(height: 14),
          if (_resolvedProposals.isNotEmpty) ...[
            Text(
              AppStrings.politicsProposalHistory,
              style: AppTextStyles.display(
                size: 10.5,
                weight: FontWeight.w700,
                letterSpacing: 1.6,
                color: AppColors.gold,
              ),
            ),
            const SizedBox(height: 8),
            ..._resolvedProposals.reversed.take(6).map((proposal) {
              return _ResolvedProposalRow(
                key: Key('politics-resolved-proposal-${proposal.id}'),
                proposal: proposal,
                proposerName: _claimantName(proposal.proposerId),
                receiverName: _claimantName(proposal.receiverId),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _restorationPanel() {
    final restoration = _restoration;
    final completed = restoration?.completed ?? false;

    return GamePanel(
      title: completed
          ? AppStrings.politicsRestorationComplete
          : AppStrings.politicsRestoration,
      icon: Icons.account_tree_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (completed) ...[
            Text(
              AppStrings.politicsCrownRestored,
              style: AppTextStyles.body(
                size: 15,
                color: AppColors.sage,
                weight: FontWeight.w700,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 10),
            if (restoration != null) ...[
              Text(
                'Restored ruler: ${_claimantName(restoration.restoredRulerId ?? restoration.claimantId)}',
                style: AppTextStyles.body(
                  size: 13,
                  color: AppColors.parchment,
                  height: 1.3,
                ),
              ),
              Text(
                'Completed turn ${restoration.completedTurn}',
                style: AppTextStyles.body(
                  size: 12,
                  color: AppColors.parchmentMuted,
                  height: 1.3,
                ),
              ),
            ],
          ] else if (restoration == null) ...[
            Text(
              AppStrings.politicsRestorationNotBegun,
              style: AppTextStyles.body(
                size: 14,
                color: AppColors.ash,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            _ActionRow(
              key: const Key('politics-begin-restoration-button'),
              label: AppStrings.politicsBeginRestoration,
              enabled: _canBeginRestoration(),
              onPressed: _attemptRestoration,
              subtitle: _restorationEligibilityNote(),
            ),
          ] else ...[
            _RestorationStageRow(
              key: const Key('politics-restoration-stage'),
              label: AppStrings.politicsRestorationStage,
              value: _politicalRestorationStageLabel(restoration.stage),
            ),
            const SizedBox(height: 10),
            _RestorationRequirement(
              key: const Key('politics-restoration-legitimacy'),
              label: AppStrings.politicsLegitimacyRequirement,
              met: _legitimacy >= 75,
              value: '$_legitimacy / 75',
            ),
            const SizedBox(height: 8),
            _RestorationRequirement(
              key: const Key('politics-restoration-council'),
              label: AppStrings.politicsCouncilEndorsementRequirement,
              met: _council.supportFor(_me, _state.round).endorsed,
              value:
                  '${_council.supportFor(_me, _state.round).weightedSupport}/60',
            ),
            const SizedBox(height: 8),
            _RestorationRequirement(
              key: const Key('politics-restoration-recognitions'),
              label: AppStrings.politicsRecognitionsRequirement,
              met:
                  restoration.recognizers.length >=
                  restoration.conditions.recognitionsRequired,
              value:
                  '${restoration.recognizers.length}/${restoration.conditions.recognitionsRequired}',
            ),
            const SizedBox(height: 8),
            _RestorationRequirement(
              key: const Key('politics-restoration-regions'),
              label: AppStrings.politicsKeyRegionsRequirement,
              met:
                  restoration.keyRegionsSecured.length >=
                  restoration.conditions.keyRegionsRequired,
              value:
                  '${restoration.keyRegionsSecured.length}/${restoration.conditions.keyRegionsRequired}',
            ),
            const SizedBox(height: 8),
            _RestorationRequirement(
              key: const Key('politics-restoration-objectives'),
              label: AppStrings.politicsPoliticalObjectivesRequirement,
              met:
                  restoration.objectivesCompleted.length >=
                  restoration.conditions.politicalObjectivesRequired,
              value:
                  '${restoration.objectivesCompleted.length}/${restoration.conditions.politicalObjectivesRequired}',
            ),
            const SizedBox(height: 14),
            _InfoTile(
              label: AppStrings.politicsRestorationEligibility,
              value: _restorationConditionsMet(restoration)
                  ? 'All conditions satisfied'
                  : 'Awaiting conditions',
              color: _restorationConditionsMet(restoration)
                  ? AppColors.sage
                  : AppColors.ash,
            ),
            const SizedBox(height: 14),
            if (_controller.lastResult != null) ...[
              _ActionResultRow(
                key: const Key('politics-restoration-result'),
                succeeded: _controller.lastResult!.succeeded,
                message: _controller.lastResult!.message,
                politicalError: _controller.lastResult!.politicalError,
              ),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ),
    );
  }

  bool _restorationConditionsMet(Restoration r) {
    final profile = _political.profileOf(r.claimantId);
    return r.conditionsMet &&
        (profile?.legitimacy.qualifiesForRestoration ?? false) &&
        _council.supportFor(r.claimantId, _state.round).endorsed;
  }

  Widget _historyPanel() {
    return GamePanel(
      title: AppStrings.politicsPoliticalHistory,
      icon: Icons.history_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_events.isEmpty)
            Text(
              AppStrings.politicsNoHistory,
              style: AppTextStyles.body(
                size: 14,
                color: AppColors.ash,
                height: 1.4,
              ),
            )
          else
            ..._events.reversed.take(12).map((event) {
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: AppColors.ink.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 22,
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '${event.turn}',
                        style: AppTextStyles.display(
                          size: 11,
                          weight: FontWeight.w700,
                          color: AppColors.ash,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        event.description,
                        style: AppTextStyles.body(
                          size: 13,
                          color: AppColors.parchmentMuted,
                          height: 1.3,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Future<void> _openClaimComposer() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _ClaimComposerDialog(
        key: const Key('politics-claim-composer-dialog'),
        canEstablish: _canEstablishClaim(),
        onEstablish: (type) => _establishClaim(type),
      ),
    );
  }

  Future<void> _openProposalComposer() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _ProposalComposerDialog(
        key: const Key('politics-proposal-composer-dialog'),
        others: _others,
        canAct: _canAct,
        onSend: _createPoliticalProposal,
        onCancel: _resetProposalComposer,
        onExpirationChanged: (turn) => setState(() => _expirationTurn = turn),
      ),
    );
  }

  Future<void> _openNegotiationDialog(EstateId estateId) async {
    _negotiationConcession = null;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _NegotiationDialog(
        key: const Key('politics-negotiation-dialog'),
        estateName: estateDisplayName(estateId),
        estateId: estateId,
        onNegotiate: (concession) => _negotiateEstate(estateId),
      ),
    );
    if (!mounted) return;
    setState(() => _negotiationConcession = null);
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _controller.isNetworked && !_controller.isMyTurn;
    final error = _controller.lastResult;

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(),
        title: Text(
          AppStrings.politicsTitle,
          style: AppTextStyles.display(
            size: 20,
            weight: FontWeight.w700,
            color: AppColors.goldPale,
          ),
        ),
        centerTitle: false,
        actions: [
          if (error != null && !error.succeeded)
            IconButton(
              key: const Key('politics-dismiss-error'),
              icon: const Icon(Icons.close_rounded, size: 20),
              color: AppColors.ash,
              onPressed: () {
                ScaffoldMessenger.of(context).hideCurrentSnackBar();
              },
            ),
        ],
      ),
      body: EmberBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              if (waiting)
                Container(
                  key: const Key('politics-waiting-banner'),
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
                            _state.activePlayer.displayName,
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
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _overviewPanel(),
                      const SizedBox(height: 14),
                      _councilPanel(),
                      const SizedBox(height: 14),
                      _claimsPanel(),
                      const SizedBox(height: 14),
                      _proposalsPanel(),
                      const SizedBox(height: 14),
                      _restorationPanel(),
                      const SizedBox(height: 14),
                      _historyPanel(),
                      const SizedBox(height: 24),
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

/// A labelled stat card with a large value and small subtitle.
class _StatCard extends StatelessWidget {
  const _StatCard({
    super.key,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.accent,
  });

  final String label;
  final String value;
  final String subtitle;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label.toUpperCase(),
            style: AppTextStyles.display(
              size: 9.5,
              weight: FontWeight.w600,
              letterSpacing: 1.4,
              color: accent,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: AppTextStyles.display(
              size: 22,
              weight: FontWeight.w700,
              letterSpacing: 0.4,
              color: AppColors.parchment,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: AppTextStyles.body(
              size: 12,
              color: AppColors.parchmentMuted,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

/// A simple labelled info tile.
class _InfoTile extends StatelessWidget {
  const _InfoTile({
    super.key,
    required this.label,
    required this.value,
    this.color,
  });

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label.toUpperCase(),
            style: AppTextStyles.display(
              size: 9.5,
              weight: FontWeight.w600,
              letterSpacing: 1.4,
              color: AppColors.ash,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body(
              size: 14,
              color: color ?? AppColors.parchment,
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

/// An action row with label, optional subtitle, and a themed button.
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    super.key,
    required this.label,
    required this.enabled,
    required this.onPressed,
    this.subtitle,
    this.isPrimary = false,
  });

  final String label;
  final bool enabled;
  final VoidCallback onPressed;
  final String? subtitle;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label.toUpperCase(),
                style: AppTextStyles.display(
                  size: 10.5,
                  weight: FontWeight.w600,
                  letterSpacing: 1.4,
                  color: enabled ? AppColors.gold : AppColors.ash,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle!,
                  style: AppTextStyles.body(
                    size: 12,
                    color: AppColors.parchmentMuted,
                    height: 1.2,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        GameButton(
          label: label,
          isPrimary: isPrimary,
          dense: true,
          onPressed: enabled ? onPressed : null,
        ),
      ],
    );
  }
}

/// A single estate row with satisfaction, influence, support, and negotiate action.
class _EstateRow extends StatelessWidget {
  const _EstateRow({
    super.key,
    required this.estate,
    required this.supportToMe,
    required this.canAct,
    required this.onNegotiate,
  });

  final CouncilEstate estate;
  final int supportToMe;
  final bool canAct;
  final VoidCallback onNegotiate;

  @override
  Widget build(BuildContext context) {
    final position = _estatePosition(estate.satisfaction);
    final positionColor = _estatePositionColor(estate.satisfaction);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            estate.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.display(
                              size: 15,
                              weight: FontWeight.w700,
                              color: AppColors.goldPale,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: positionColor.withValues(alpha: 0.18),
                            border: Border.all(
                              color: positionColor,
                              width: 1.0,
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            position.toUpperCase(),
                            style: AppTextStyles.display(
                              size: 9,
                              weight: FontWeight.w700,
                              letterSpacing: 1.0,
                              color: positionColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: _EstateStat(
                            label: AppStrings.politicsEstateSatisfaction,
                            value: '${estate.satisfaction}',
                            accent: AppColors.gold,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _EstateStat(
                            label: AppStrings.politicsEstateInfluence,
                            value: '${estate.influence}',
                            accent: AppColors.gold,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _EstateStat(
                            label: AppStrings.politicsEstateSupport,
                            value: '$supportToMe',
                            accent: supportToMe >= 50
                                ? AppColors.sage
                                : AppColors.emberBright,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (canAct)
                GameButton(
                  label: AppStrings.politicsNegotiateEstate,
                  dense: true,
                  onPressed: onNegotiate,
                ),
            ],
          ),
          if (estate.grievances.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '${AppStrings.politicsEstateGrievances}: ${estate.grievances.join(', ')}',
              style: AppTextStyles.body(
                size: 12,
                color: AppColors.parchmentMuted,
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _estatePosition(int satisfaction) {
  if (satisfaction >= 70) return AppStrings.politicsEstateSupportive;
  if (satisfaction >= 40) return AppStrings.politicsEstateNeutral;
  return AppStrings.politicsEstateHostile;
}

Color _estatePositionColor(int satisfaction) {
  if (satisfaction >= 70) return AppColors.sage;
  if (satisfaction >= 40) return AppColors.gold;
  return AppColors.ember;
}

/// A compact estate stat inside an estate row.
class _EstateStat extends StatelessWidget {
  const _EstateStat({
    super.key,
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: AppTextStyles.display(
            size: 8.5,
            weight: FontWeight.w600,
            letterSpacing: 1.2,
            color: AppColors.ash,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: AppTextStyles.display(
            size: 15,
            weight: FontWeight.w700,
            color: accent,
          ),
        ),
      ],
    );
  }
}

/// A claim card showing stage, strength, supporters, and actions.
class _ClaimCard extends StatelessWidget {
  const _ClaimCard({
    super.key,
    required this.claim,
    required this.claimantName,
    required this.weightedSupport,
    required this.endorsed,
    required this.recognizers,
    required this.canAct,
    required this.isMine,
    this.onChallenge,
    this.onEndorse,
  });

  final CrownClaim claim;
  final String claimantName;
  final int weightedSupport;
  final bool endorsed;
  final int recognizers;
  final bool canAct;
  final bool isMine;
  final VoidCallback? onChallenge;
  final VoidCallback? onEndorse;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Text(
                          claimantName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.display(
                            size: 15,
                            weight: FontWeight.w700,
                            color: AppColors.goldPale,
                          ),
                        ),
                        if (isMine) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.sage.withValues(alpha: 0.18),
                              border: Border.all(
                                color: AppColors.sage,
                                width: 1.0,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'YOUR CLAIM',
                              style: AppTextStyles.display(
                                size: 8.5,
                                weight: FontWeight.w700,
                                letterSpacing: 1.0,
                                color: AppColors.sage,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: _ClaimStat(
                            label: 'Stage',
                            value: _politicalClaimStageLabel(claim.stage),
                            accent: AppColors.gold,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ClaimStat(
                            label: 'Strength',
                            value: '${claim.effectiveStrength}',
                            accent: claim.effectiveStrength >= 50
                                ? AppColors.sage
                                : AppColors.emberBright,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ClaimStat(
                            label: 'Council',
                            value: '$weightedSupport/100',
                            accent: endorsed ? AppColors.sage : AppColors.ash,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          'Supporters: $recognizers  ·  '
                          'Challengers: ${claim.challengers.length}',
                          style: AppTextStyles.body(
                            size: 12,
                            color: AppColors.parchmentMuted,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (canAct && !isMine) ...[
                if (onEndorse != null) ...[
                  GameButton(
                    label: AppStrings.politicsSupportClaimant,
                    dense: true,
                    onPressed: onEndorse,
                  ),
                  const SizedBox(width: 8),
                ],
                GameButton(
                  label: AppStrings.politicsChallengeClaim,
                  dense: true,
                  onPressed: onChallenge,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// A compact claim stat inside a claim card.
class _ClaimStat extends StatelessWidget {
  const _ClaimStat({
    super.key,
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: AppTextStyles.display(
            size: 8.5,
            weight: FontWeight.w600,
            letterSpacing: 1.2,
            color: AppColors.ash,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: AppTextStyles.display(
            size: 15,
            weight: FontWeight.w700,
            color: accent,
          ),
        ),
      ],
    );
  }
}

/// A historical (resolved) claim row.
class _HistoricalClaimRow extends StatelessWidget {
  const _HistoricalClaimRow({
    super.key,
    required this.claim,
    required this.claimantName,
  });

  final CrownClaim claim;
  final String claimantName;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  claimantName,
                  style: AppTextStyles.body(
                    size: 13,
                    color: AppColors.parchment,
                    height: 1.3,
                  ),
                ),
                Text(
                  '${_politicalClaimStageLabel(claim.stage)} · strength ${claim.effectiveStrength} · turn ${claim.establishedTurn}',
                  style: AppTextStyles.body(
                    size: 11.5,
                    color: AppColors.parchmentMuted,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A pending political proposal row with accept/reject/withdraw actions.
class _ProposalRow extends StatelessWidget {
  const _ProposalRow({
    super.key,
    required this.proposal,
    required this.otherName,
    required this.isProposer,
    required this.isReceiver,
    required this.canAct,
    this.onAccept,
    this.onReject,
    this.onWithdraw,
    this.turnsRemaining,
  });

  final PoliticalProposal proposal;
  final String otherName;
  final bool isProposer;
  final bool isReceiver;
  final bool canAct;
  final VoidCallback? onAccept;
  final VoidCallback? onReject;
  final VoidCallback? onWithdraw;
  final int? turnsRemaining;

  @override
  Widget build(BuildContext context) {
    final status = proposal.status;
    final typeLabel = _politicalProposalTypeLabel(proposal.type);
    final statusColor = _politicalStatusColor(status);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Text(
                          typeLabel.toUpperCase(),
                          style: AppTextStyles.display(
                            size: 10.5,
                            weight: FontWeight.w700,
                            letterSpacing: 1.2,
                            color: statusColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.18),
                            border: Border.all(color: statusColor, width: 1.0),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _politicalProposalStatusLabel(status).toUpperCase(),
                            style: AppTextStyles.display(
                              size: 8.5,
                              weight: FontWeight.w700,
                              letterSpacing: 1.0,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      AppStrings.diplomacyProposedTo(otherName),
                      style: AppTextStyles.body(
                        size: 13,
                        color: AppColors.goldPale,
                        height: 1.3,
                      ),
                    ),
                    if (proposal.expirationTurn != null)
                      Text(
                        '${AppStrings.politicsProposalExpires(proposal.expirationTurn!)} '
                        '(${turnsRemaining == null ? "?" : "$turnsRemaining turns remaining"})',
                        style: AppTextStyles.body(
                          size: 11.5,
                          color: (turnsRemaining ?? 0) <= 0
                              ? AppColors.ember
                              : AppColors.ash,
                          height: 1.2,
                        ),
                      ),
                  ],
                ),
              ),
              if (canAct) ...[
                if (isReceiver && onAccept != null) ...[
                  GameButton(
                    label: AppStrings.politicsAccept,
                    isPrimary: true,
                    dense: true,
                    onPressed: onAccept,
                  ),
                  const SizedBox(width: 8),
                ],
                if (isReceiver && onReject != null) ...[
                  GameButton(
                    label: AppStrings.politicsReject,
                    dense: true,
                    onPressed: onReject,
                  ),
                  const SizedBox(width: 8),
                ],
                if (isProposer && onWithdraw != null) ...[
                  GameButton(
                    label: AppStrings.politicsWithdraw,
                    dense: true,
                    onPressed: onWithdraw,
                  ),
                ],
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// A resolved proposal history row.
class _ResolvedProposalRow extends StatelessWidget {
  const _ResolvedProposalRow({
    super.key,
    required this.proposal,
    required this.proposerName,
    required this.receiverName,
  });

  final PoliticalProposal proposal;
  final String proposerName;
  final String receiverName;

  @override
  Widget build(BuildContext context) {
    final status = _politicalProposalStatusLabel(proposal.status);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      _politicalProposalTypeLabel(proposal.type),
                      style: AppTextStyles.body(
                        size: 12,
                        weight: FontWeight.w600,
                        color: AppColors.gold,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      status.toUpperCase(),
                      style: AppTextStyles.body(
                        size: 10,
                        weight: FontWeight.w700,
                        color: _politicalStatusColor(proposal.status),
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
                Text(
                  '$proposerName → $receiverName · turn ${proposal.createdTurn}',
                  style: AppTextStyles.body(
                    size: 11.5,
                    color: AppColors.parchmentMuted,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A restoration stage indicator.
class _RestorationStageRow extends StatelessWidget {
  const _RestorationStageRow({
    super.key,
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return _InfoTile(
      label: label,
      value: value,
      color: AppColors.gold,
    );
  }
}

/// A restoration requirement line showing met/not-met status.
class _RestorationRequirement extends StatelessWidget {
  const _RestorationRequirement({
    super.key,
    required this.label,
    required this.met,
    required this.value,
  });

  final String label;
  final bool met;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: met ? AppColors.sage : AppColors.ash,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label.toUpperCase(),
                  style: AppTextStyles.display(
                    size: 10,
                    weight: FontWeight.w600,
                    letterSpacing: 1.2,
                    color: AppColors.ash,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: AppTextStyles.body(
                    size: 13,
                    color: AppColors.parchment,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
          Text(
            met
                ? AppStrings.politicsConditionMet
                : AppStrings.politicsConditionNotMet,
            style: AppTextStyles.body(
              size: 11,
              weight: FontWeight.w700,
              color: met ? AppColors.sage : AppColors.ember,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

/// The last command result shown as a success/error notice.
class _ActionResultRow extends StatelessWidget {
  const _ActionResultRow({
    super.key,
    required this.succeeded,
    required this.message,
    this.politicalError,
  });

  final bool succeeded;
  final String message;
  final PoliticalError? politicalError;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: succeeded
            ? AppColors.sage.withValues(alpha: 0.18)
            : AppColors.ember.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: succeeded
              ? AppColors.sage.withValues(alpha: 0.5)
              : AppColors.ember.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            succeeded
                ? Icons.check_circle_rounded
                : Icons.error_outline_rounded,
            color: succeeded ? AppColors.sage : AppColors.ember,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  succeeded
                      ? AppStrings.politicsActionInProgress
                      : AppStrings.politicsDuplicateSubmission,
                  style: AppTextStyles.display(
                    size: 9.5,
                    weight: FontWeight.w600,
                    letterSpacing: 1.2,
                    color: succeeded ? AppColors.sage : AppColors.ember,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  message,
                  style: AppTextStyles.body(
                    size: 13,
                    color: AppColors.parchment,
                    height: 1.3,
                  ),
                ),
                if (politicalError != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    politicalError!.name.toUpperCase(),
                    style: AppTextStyles.body(
                      size: 11,
                      color: AppColors.emberBright,
                      height: 1.2,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dialog for establishing a new Crown claim.
class _ClaimComposerDialog extends StatefulWidget {
  const _ClaimComposerDialog({
    super.key,
    required this.canEstablish,
    required this.onEstablish,
  });

  final bool canEstablish;
  final void Function(ClaimType) onEstablish;

  @override
  State<_ClaimComposerDialog> createState() => _ClaimComposerDialogState();
}

class _ClaimComposerDialogState extends State<_ClaimComposerDialog> {
  ClaimType? _type;

  @override
  Widget build(BuildContext context) {
    return GameDialogFrame(
      title: AppStrings.politicsEstablishClaim,
      subtitle:
          '${AppStrings.politicsInfluenceCost.replaceAll('{cost}', '10')} · ${AppStrings.politicsClaimType}',
      icon: Icons.format_size,
      maxWidth: 560,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<ClaimType>(
            key: const Key('politics-claim-type-dropdown'),
            decoration: InputDecoration(
              labelText: AppStrings.politicsClaimType,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            items: ClaimType.values
                .map(
                  (t) => DropdownMenuItem<ClaimType>(
                    value: t,
                    child: Text(_politicalClaimTypeLabel(t)),
                  ),
                )
                .toList(),
            value: _type,
            onChanged: (v) => setState(() => _type = v),
          ),
          const SizedBox(height: 14),
          if (_type != null) ...[
            Text(
              '${AppStrings.politicsClaimRequirements}: ${_requirementSummary(_type!)}',
              style: AppTextStyles.body(
                size: 12.5,
                color: AppColors.parchmentMuted,
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
      actions: [
        GameButton(
          label: AppStrings.actionCancel,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: 8),
        GameButton(
          label: AppStrings.politicsEstablishClaim,
          isPrimary: true,
          onPressed: widget.canEstablish && _type != null
              ? () {
                  Navigator.of(context).pop();
                  widget.onEstablish(_type!);
                }
              : null,
        ),
      ],
    );
  }

  String _requirementSummary(ClaimType type) {
    switch (type) {
      case ClaimType.dynastic:
        return 'Legitimacy 25 · 2 estates · 1 recognition · 1 key region · strength 20';
      case ClaimType.politicalRecognition:
        return 'Legitimacy 30 · 1 estate · 2 recognitions · 1 key region · strength 20';
      case ClaimType.regionalSupport:
        return 'Legitimacy 25 · 2 estates · 1 recognition · 2 key regions · strength 20';
      case ClaimType.councilEndorsement:
        return 'Legitimacy 35 · 3 estates · 1 recognition · 1 key region · strength 25';
      case ClaimType.majorAchievement:
        return 'Legitimacy 30 · 2 estates · 2 recognitions · 2 key regions · strength 25';
    }
  }
}

/// Dialog for negotiating with a council estate.
class _NegotiationDialog extends StatefulWidget {
  const _NegotiationDialog({
    super.key,
    required this.estateName,
    required this.estateId,
    required this.onNegotiate,
  });

  final String estateName;
  final EstateId estateId;
  final void Function(String) onNegotiate;

  @override
  State<_NegotiationDialog> createState() => _NegotiationDialogState();
}

class _NegotiationDialogState extends State<_NegotiationDialog> {
  String? _concession;

  @override
  Widget build(BuildContext context) {
    return GameDialogFrame(
      title: AppStrings.politicsNegotiateEstate,
      subtitle: widget.estateName,
      icon: Icons.handshake_rounded,
      maxWidth: 560,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            key: const Key('politics-negotiation-concession'),
            decoration: InputDecoration(
              labelText: AppStrings.politicsNegotiationConcession,
              hintText: AppStrings.politicsConcessionHint,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            maxLines: 3,
            onChanged: (v) => _concession = v,
          ),
        ],
      ),
      actions: [
        GameButton(
          label: AppStrings.actionCancel,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: 8),
        GameButton(
          label: AppStrings.politicsNegotiateEstate,
          isPrimary: true,
          onPressed: _concession != null && _concession!.trim().isNotEmpty
              ? () {
                  Navigator.of(context).pop();
                  widget.onNegotiate(_concession!);
                }
              : null,
        ),
      ],
    );
  }
}

/// Dialog for composing a new political proposal.
class _ProposalComposerDialog extends StatefulWidget {
  const _ProposalComposerDialog({
    super.key,
    required this.others,
    required this.canAct,
    required this.onSend,
    required this.onCancel,
    this.onExpirationChanged,
  });

  final List<PlayerState> others;
  final bool canAct;
  final VoidCallback onSend;
  final VoidCallback onCancel;
  final void Function(int?)? onExpirationChanged;

  @override
  State<_ProposalComposerDialog> createState() =>
      _ProposalComposerDialogState();
}

class _ProposalComposerDialogState extends State<_ProposalComposerDialog> {
  PoliticalProposalType? _type;
  String? _target;
  int? _influenceOffered;
  EstateId? _estate;
  String? _concession;
  int? _influenceGranted;
  String? _commitment;
  String? _supportingClaimant;
  String? _yieldingClaimant;
  String? _successionTerms;
  String? _constitutionalSettlement;
  int? _expirationTurn;

  PoliticalProposalTerms? _buildTerms() {
    if (_type == null || _target == null) return null;
    final type = _type!;
    final target = _target!;
    switch (type) {
      case PoliticalProposalType.recognition:
        if (_influenceOffered == null || _influenceOffered! < 1) return null;
        return RecognitionTerms(
          targetPlayerId: target,
          influenceOffered: _influenceOffered!,
        );
      case PoliticalProposalType.councilSupport:
        if (_estate == null || _concession?.trim().isEmpty != false)
          return null;
        return CouncilSupportTerms(
          estateId: _estate!,
          claimantId: '',
          concession: _concession!,
        );
      case PoliticalProposalType.concession:
        if (_influenceGranted == null ||
            _influenceGranted! < 1 ||
            _commitment?.trim().isEmpty != false)
          return null;
        return ConcessionTerms(
          targetPlayerId: target,
          influenceGranted: _influenceGranted!,
          commitment: _commitment!,
        );
      case PoliticalProposalType.successionAgreement:
        if (_supportingClaimant == null ||
            _yieldingClaimant == null ||
            _successionTerms?.trim().isEmpty != false)
          return null;
        return SuccessionAgreementTerms(
          otherClaimantId: target,
          supportingClaimantId: _supportingClaimant!,
          yieldingClaimantId: _yieldingClaimant!,
          terms: _successionTerms!,
        );
      case PoliticalProposalType.constitutionalSettlement:
        if (_estate == null ||
            _constitutionalSettlement?.trim().isEmpty != false)
          return null;
        return ConstitutionalSettlementTerms(
          estateId: _estate!,
          settlement: _constitutionalSettlement!,
        );
      case PoliticalProposalType.coronation:
        return const CoronationTerms();
    }
  }

  bool get _ready => _type != null && _target != null && _buildTerms() != null;

  @override
  Widget build(BuildContext context) {
    return GameDialogFrame(
      title: AppStrings.politicsNewProposal,
      icon: Icons.description_rounded,
      maxWidth: 620,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<PoliticalProposalType>(
              key: const Key('politics-proposal-type-dropdown'),
              decoration: InputDecoration(
                labelText: AppStrings.politicsProposalType,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              items: PoliticalProposalType.values
                  .map(
                    (t) => DropdownMenuItem<PoliticalProposalType>(
                      value: t,
                      child: Text(_politicalProposalTypeLabel(t)),
                    ),
                  )
                  .toList(),
              value: _type,
              onChanged: (v) {
                setState(() {
                  _type = v;
                  _target = null;
                  _influenceOffered = null;
                  _estate = null;
                  _concession = null;
                  _influenceGranted = null;
                  _commitment = null;
                  _supportingClaimant = null;
                  _yieldingClaimant = null;
                  _successionTerms = null;
                  _constitutionalSettlement = null;
                  _expirationTurn = null;
                });
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const Key('politics-proposal-target-dropdown'),
              decoration: InputDecoration(
                labelText: AppStrings.politicsProposalTo,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              items: widget.others
                  .map(
                    (p) => DropdownMenuItem<String>(
                      value: p.id,
                      child: Text(p.displayName),
                    ),
                  )
                  .toList(),
              value: _target,
              onChanged: (v) => setState(() => _target = v),
            ),
            const SizedBox(height: 12),
            if (_type == PoliticalProposalType.recognition)
              _numberField(
                label: AppStrings.politicsInfluenceOffered,
                key: const Key('politics-influence-offered'),
                onChanged: (v) => _influenceOffered = int.tryParse(v ?? ''),
              ),
            if (_type == PoliticalProposalType.councilSupport) ...[
              DropdownButtonFormField<EstateId>(
                key: const Key('politics-proposal-estate-dropdown'),
                decoration: InputDecoration(
                  labelText: AppStrings.politicsEstateTarget,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                items: EstateId.valuesInOrder
                    .map(
                      (e) => DropdownMenuItem<EstateId>(
                        value: e,
                        child: Text(estateDisplayName(e)),
                      ),
                    )
                    .toList(),
                value: _estate,
                onChanged: (v) => setState(() => _estate = v),
              ),
              const SizedBox(height: 12),
              _textField(
                label: AppStrings.politicsNegotiationConcession,
                hint: AppStrings.politicsConcessionHint,
                key: const Key('politics-proposal-concession'),
                onChanged: (v) => _concession = v,
              ),
            ],
            if (_type == PoliticalProposalType.concession) ...[
              DropdownButtonFormField<String>(
                key: const Key('politics-concession-target-dropdown'),
                decoration: InputDecoration(
                  labelText: AppStrings.politicsConcessionTarget,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                items: widget.others
                    .map(
                      (p) => DropdownMenuItem<String>(
                        value: p.id,
                        child: Text(p.displayName),
                      ),
                    )
                    .toList(),
                value: _target,
                onChanged: (v) => setState(() => _target = v),
              ),
              const SizedBox(height: 12),
              _numberField(
                label: AppStrings.politicsInfluenceGranted,
                key: const Key('politics-influence-granted'),
                onChanged: (v) => _influenceGranted = int.tryParse(v ?? ''),
              ),
              const SizedBox(height: 12),
              _textField(
                label: AppStrings.politicsCommitment,
                hint: 'Your commitment...',
                key: const Key('politics-proposal-commitment'),
                onChanged: (v) => _commitment = v,
              ),
            ],
            if (_type == PoliticalProposalType.successionAgreement) ...[
              _claimantField(
                label: AppStrings.politicsSupportingClaimant,
                key: const Key('politics-supporting-claimant'),
                onChanged: (v) => _supportingClaimant = v,
              ),
              const SizedBox(height: 12),
              _claimantField(
                label: AppStrings.politicsYieldingClaimant,
                key: const Key('politics-yielding-claimant'),
                onChanged: (v) => _yieldingClaimant = v,
              ),
              const SizedBox(height: 12),
              _textField(
                label: AppStrings.politicsSuccessionTerms,
                hint: 'Settlement terms...',
                key: const Key('politics-succession-terms'),
                onChanged: (v) => _successionTerms = v,
              ),
            ],
            if (_type == PoliticalProposalType.constitutionalSettlement) ...[
              DropdownButtonFormField<EstateId>(
                key: const Key('politics-constitutional-estate-dropdown'),
                decoration: InputDecoration(
                  labelText: AppStrings.politicsEstateTarget,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                items: EstateId.valuesInOrder
                    .map(
                      (e) => DropdownMenuItem<EstateId>(
                        value: e,
                        child: Text(estateDisplayName(e)),
                      ),
                    )
                    .toList(),
                value: _estate,
                onChanged: (v) => setState(() => _estate = v),
              ),
              const SizedBox(height: 12),
              _textField(
                label: AppStrings.politicsSettlement,
                hint: 'Constitutional settlement...',
                key: const Key('politics-constitutional-settlement'),
                onChanged: (v) => _constitutionalSettlement = v,
              ),
            ],
            const SizedBox(height: 12),
            _numberField(
              label: 'Expires after (turns, optional)',
              key: const Key('politics-proposal-expiration'),
              hint: 'e.g. 10',
              onChanged: (v) => _expirationTurn = int.tryParse(v ?? ''),
            ),
          ],
        ),
      ),
      actions: [
        GameButton(
          label: AppStrings.actionCancel,
          autofocus: true,
          onPressed: widget.onCancel,
        ),
        const SizedBox(width: 8),
        GameButton(
          label: AppStrings.politicsSendProposal,
          isPrimary: true,
          onPressed: widget.canAct && _ready
              ? () {
                  widget.onExpirationChanged?.call(_expirationTurn);
                  Navigator.of(context).pop();
                  widget.onSend();
                }
              : null,
        ),
      ],
    );
  }

  Widget _textField({
    required String label,
    String? hint,
    Key? key,
    required void Function(String?) onChanged,
  }) {
    return TextFormField(
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onChanged: onChanged,
    );
  }

  Widget _numberField({
    required String label,
    Key? key,
    String? hint,
    required void Function(String?) onChanged,
  }) {
    return TextFormField(
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
      keyboardType: TextInputType.number,
      onChanged: onChanged,
    );
  }

  Widget _claimantField({
    required String label,
    Key? key,
    required void Function(String?) onChanged,
  }) {
    return DropdownButtonFormField<String>(
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
      items: widget.others
          .map(
            (p) => DropdownMenuItem<String>(
              value: p.id,
              child: Text(p.displayName),
            ),
          )
          .toList(),
      onChanged: onChanged,
    );
  }
}

/// Top-level helpers used by political widgets.

String _politicalClaimTypeLabel(ClaimType type) => switch (type) {
  ClaimType.dynastic => AppStrings.politicsClaimTypeDynastic,
  ClaimType.politicalRecognition =>
    AppStrings.politicsClaimTypePoliticalRecognition,
  ClaimType.regionalSupport => AppStrings.politicsClaimTypeRegionalSupport,
  ClaimType.councilEndorsement =>
    AppStrings.politicsClaimTypeCouncilEndorsement,
  ClaimType.majorAchievement => AppStrings.politicsClaimTypeMajorAchievement,
};

String _politicalClaimStageLabel(ClaimStage stage) => switch (stage) {
  ClaimStage.established => 'Established',
  ClaimStage.strengthened => 'Strengthened',
  ClaimStage.endorsed => 'Endorsed',
  ClaimStage.contested => 'Contested',
  ClaimStage.withdrawn => 'Withdrawn',
  ClaimStage.settled => 'Settled',
};

String _politicalProposalTypeLabel(
  PoliticalProposalType type,
) => switch (type) {
  PoliticalProposalType.recognition =>
    AppStrings.politicsProposalTypeRecognition,
  PoliticalProposalType.councilSupport =>
    AppStrings.politicsProposalTypeCouncilSupport,
  PoliticalProposalType.concession => AppStrings.politicsProposalTypeConcession,
  PoliticalProposalType.successionAgreement =>
    AppStrings.politicsProposalTypeSuccessionAgreement,
  PoliticalProposalType.constitutionalSettlement =>
    AppStrings.politicsProposalTypeConstitutionalSettlement,
  PoliticalProposalType.coronation => AppStrings.politicsProposalTypeCoronation,
};

String _politicalProposalStatusLabel(PoliticalProposalStatus status) =>
    switch (status) {
      PoliticalProposalStatus.pending => AppStrings.politicsPending,
      PoliticalProposalStatus.accepted => AppStrings.politicsAccepted,
      PoliticalProposalStatus.rejected => AppStrings.politicsRejected,
      PoliticalProposalStatus.withdrawn => AppStrings.politicsWithdrawn,
      PoliticalProposalStatus.expired => AppStrings.politicsExpired,
    };

Color _politicalStatusColor(PoliticalProposalStatus status) => switch (status) {
  PoliticalProposalStatus.pending => AppColors.gold,
  PoliticalProposalStatus.accepted => AppColors.sage,
  PoliticalProposalStatus.rejected => AppColors.ember,
  PoliticalProposalStatus.withdrawn => AppColors.ash,
  PoliticalProposalStatus.expired => AppColors.ash,
};

String _politicalRestorationStageLabel(RestorationStage stage) =>
    switch (stage) {
      RestorationStage.none => 'None',
      RestorationStage.claimEstablished => 'Claim Established',
      RestorationStage.councilEndorsed => 'Council Endorsed',
      RestorationStage.recognized => 'Recognized',
      RestorationStage.keyRegionsSecured => 'Key Regions Secured',
      RestorationStage.coronationValidated => 'Coronation Validated',
      RestorationStage.completed => 'Completed',
    };
