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

/// The diplomacy interface.
///
/// Renders immutable [GameState] snapshots owned by [GameController] and
/// forwards every negotiation intent to the controller. The page never
/// mutates diplomatic state or decides rules itself.
class DiplomacyPage extends StatefulWidget {
  const DiplomacyPage({super.key, this.controller, this.initialState})
    : assert(controller == null || initialState == null);

  final GameController? controller;
  final GameState? initialState;

  @override
  State<DiplomacyPage> createState() => _DiplomacyPageState();
}

class _DiplomacyPageState extends State<DiplomacyPage> {
  late final GameController _controller;

  // Proposal composer fields.
  String? _targetPlayerId;
  AgreementType? _agreementType;
  String? _resource;
  int? _duration;
  int? _amount;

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
  String get _me => _controller.controlledPlayerId;

  /// Other players, excluding the controlled ruler.
  List<PlayerState> get _others {
    return _state.players.where((p) => p.id != _me).toList();
  }

  DiplomaticRelation? _relationWith(String otherId) {
    return _state.diplomacy.relationBetween(_me, otherId);
  }

  List<Treaty> get _activeTreaties {
    return _state.diplomacy.treaties.where((t) {
      if (!t.active) return false;
      return t.playerA == _me || t.playerB == _me;
    }).toList();
  }

  List<Proposal> get _incomingProposals {
    return _state.diplomacy.proposals.where((p) {
      return p.receiverId == _me && p.isPending;
    }).toList();
  }

  List<Proposal> get _outgoingProposals {
    return _state.diplomacy.proposals.where((p) {
      return p.proposerId == _me && p.isPending;
    }).toList();
  }

  List<DiplomaticEvent> get _history {
    return _state.diplomacy.history.where((e) {
      return e.playerA == _me || e.playerB == _me;
    }).toList();
  }

  int _treatyTurnsRemaining(Treaty treaty) {
    return treaty.expirationTurn - _state.round;
  }

  int? _proposalTurnsRemaining(Proposal proposal) {
    if (proposal.expirationTurn == null) return null;
    return proposal.expirationTurn! - _state.round;
  }

  Color _stateColor(RelationshipState state) {
    switch (state) {
      case RelationshipState.neutral:
        return AppColors.ash;
      case RelationshipState.friendly:
        return AppColors.sage;
      case RelationshipState.allied:
        return AppColors.gold;
      case RelationshipState.hostile:
        return AppColors.danger;
    }
  }

  String _stateLabel(RelationshipState state) {
    switch (state) {
      case RelationshipState.neutral:
        return AppStrings.diplomacyNeutral;
      case RelationshipState.friendly:
        return AppStrings.diplomacyFriendly;
      case RelationshipState.allied:
        return AppStrings.diplomacyAllied;
      case RelationshipState.hostile:
        return AppStrings.diplomacyHostile;
    }
  }

  String _otherName(String otherId) {
    final player = _state.playerById(otherId);
    return player?.displayName ?? otherId;
  }

  Future<void> _openComposer() async {
    if (!_controller.isMyTurn) {
      _showNotice(AppStrings.diplomacyNotYourTurn, success: false);
      return;
    }
    _targetPlayerId = null;
    _agreementType = null;
    _resource = null;
    _duration = null;
    _amount = null;

    final terms = await showDialog<TreatyTerms?>(
      context: context,
      builder: (dialogContext) =>
          _ProposalComposerDialog(controlledPlayerId: _me, others: _others),
    );
    if (!mounted || terms == null) return;
    final result = await _controller.offerProposalAsync(
      playerId: _me,
      targetPlayerId: _termsTarget(terms)!,
      agreementType: _termsType(terms)!,
      terms: terms,
      createdTurn: _state.round,
    );
    if (!mounted) return;
    _showNotice(result.message, success: result.succeeded);
  }

  String? _termsTarget(TreatyTerms terms) {
    if (terms is TradeTerms) return terms.recipientId;
    if (terms is TributeTerms) return terms.recipientId;
    if (terms is VassalageTerms) return terms.overlordId;
    return null;
  }

  AgreementType? _termsType(TreatyTerms terms) {
    if (terms is AllianceTerms) return AgreementType.alliance;
    if (terms is NonAggressionTerms) return AgreementType.nonAggressionPact;
    if (terms is TradeTerms) return AgreementType.tradeAgreement;
    if (terms is TributeTerms) return AgreementType.tribute;
    if (terms is VassalageTerms) return AgreementType.vassalage;
    return null;
  }

  Future<void> _respondToProposal(Proposal proposal, bool accept) async {
    if (!_controller.isMyTurn) {
      _showNotice(AppStrings.diplomacyNotYourTurn, success: false);
      return;
    }
    final result = accept
        ? await _controller.acceptProposalAsync(
            playerId: _me,
            proposalId: proposal.id,
            currentTurn: _state.round,
          )
        : await _controller.rejectProposalAsync(
            playerId: _me,
            proposalId: proposal.id,
            currentTurn: _state.round,
          );
    if (!mounted) return;
    _showNotice(result.message, success: result.succeeded);
  }

  Future<void> _withdrawProposal(Proposal proposal) async {
    if (!_controller.isMyTurn) {
      _showNotice(AppStrings.diplomacyNotYourTurn, success: false);
      return;
    }
    final result = await _controller.withdrawProposalAsync(
      playerId: _me,
      proposalId: proposal.id,
      currentTurn: _state.round,
    );
    if (!mounted) return;
    _showNotice(result.message, success: result.succeeded);
  }

  Future<void> _terminateTreaty(Treaty treaty) async {
    if (!_controller.isMyTurn) {
      _showNotice(AppStrings.diplomacyNotYourTurn, success: false);
      return;
    }
    final result = await _controller.terminateTreatyAsync(
      playerId: _me,
      treatyId: treaty.id,
      currentTurn: _state.round,
    );
    if (!mounted) return;
    _showNotice(result.message, success: result.succeeded);
  }

  void _showNotice(String message, {required bool success}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: AppTextStyles.body(
            size: 13.5,
            color: AppColors.parchment,
            height: 1.3,
          ),
        ),
        backgroundColor: success ? AppColors.sage : AppColors.danger,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: AppColors.gold.withValues(alpha: 0.35),
            width: 1.0,
          ),
        ),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final canAct = _controller.isMyTurn;

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(),
        title: Text(
          AppStrings.diplomacyTitle,
          style: AppTextStyles.display(
            size: 20,
            weight: FontWeight.w700,
            color: AppColors.goldPale,
          ),
        ),
        centerTitle: false,
      ),
      body: EmberBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _RelationshipsSection(
                        others: _others,
                        relationWith: _relationWith,
                        stateColor: _stateColor,
                        stateLabel: _stateLabel,
                        canAct: canAct,
                        onPropose: _openComposer,
                      ),
                      const SizedBox(height: 16),
                      _TreatiesSection(
                        me: _me,
                        otherName: _otherName,
                        treaties: _activeTreaties,
                        turnsRemaining: _treatyTurnsRemaining,
                        canAct: canAct,
                        onTerminate: _terminateTreaty,
                      ),
                      const SizedBox(height: 16),
                      _ProposalsSection(
                        title: AppStrings.diplomacyIncomingProposals,
                        me: _me,
                        state: state,
                        proposals: _incomingProposals,
                        canAct: canAct,
                        onAccept: (p) => _respondToProposal(p, true),
                        onReject: (p) => _respondToProposal(p, false),
                        turnsRemaining: _proposalTurnsRemaining,
                        empty: AppStrings.diplomacyNoIncoming,
                      ),
                      const SizedBox(height: 16),
                      _ProposalsSection(
                        title: AppStrings.diplomacyOutgoingProposals,
                        me: _me,
                        state: state,
                        proposals: _outgoingProposals,
                        canAct: canAct,
                        onAccept: null,
                        onReject: null,
                        onWithdraw: _withdrawProposal,
                        turnsRemaining: _proposalTurnsRemaining,
                        empty: AppStrings.diplomacyNoOutgoing,
                      ),
                      const SizedBox(height: 16),
                      _HistorySection(events: _history),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: canAct
          ? FloatingActionButton.extended(
              key: const Key('diplomacy-new-proposal'),
              icon: const Icon(Icons.add_comment_rounded),
              label: Text(AppStrings.diplomacyNewProposal),
              onPressed: _openComposer,
            )
          : null,
    );
  }
}

class _RelationshipsSection extends StatelessWidget {
  const _RelationshipsSection({
    required this.others,
    required this.relationWith,
    required this.stateColor,
    required this.stateLabel,
    required this.canAct,
    required this.onPropose,
  });

  final List<PlayerState> others;
  final DiplomaticRelation? Function(String) relationWith;
  final Color Function(RelationshipState) stateColor;
  final String Function(RelationshipState) stateLabel;
  final bool canAct;
  final VoidCallback onPropose;

  @override
  Widget build(BuildContext context) {
    return GamePanel(
      title: AppStrings.diplomacyRelationships,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (others.isEmpty)
            Text(
              AppStrings.diplomacyNoRelations,
              style: AppTextStyles.body(
                size: 14,
                color: AppColors.ash,
                height: 1.4,
              ),
            )
          else
            ...others.map((other) {
              final relation = relationWith(other.id);
              final state = relation?.state ?? RelationshipState.neutral;
              return _RelationRow(
                other: other,
                state: state,
                reputation: relation?.reputation ?? 0,
                color: stateColor(state),
                label: stateLabel(state),
              );
            }),
        ],
      ),
    );
  }
}

class _RelationRow extends StatelessWidget {
  const _RelationRow({
    required this.other,
    required this.state,
    required this.reputation,
    required this.color,
    required this.label,
  });

  final PlayerState other;
  final RelationshipState state;
  final int reputation;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.5),
        border: Border.all(color: AppColors.hairline),
        borderRadius: BorderRadius.circular(10),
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
                    Expanded(
                      child: Text(
                        other.displayName,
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
                        color: color.withValues(alpha: 0.18),
                        border: Border.all(color: color, width: 1.0),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        label.toUpperCase(),
                        style: AppTextStyles.display(
                          size: 9,
                          weight: FontWeight.w700,
                          letterSpacing: 1.0,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${AppStrings.diplomacyReputation(reputation)}',
                  style: AppTextStyles.body(
                    size: 13,
                    color: AppColors.parchmentMuted,
                    height: 1.3,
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

class _TreatiesSection extends StatelessWidget {
  const _TreatiesSection({
    required this.me,
    required this.otherName,
    required this.treaties,
    required this.turnsRemaining,
    required this.canAct,
    required this.onTerminate,
  });

  final String me;
  final String Function(String) otherName;
  final List<Treaty> treaties;
  final int Function(Treaty) turnsRemaining;
  final bool canAct;
  final Future<void> Function(Treaty) onTerminate;

  @override
  Widget build(BuildContext context) {
    return GamePanel(
      title: AppStrings.diplomacyActiveTreaties,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (treaties.isEmpty)
            Text(
              AppStrings.diplomacyNoTreaties,
              style: AppTextStyles.body(
                size: 14,
                color: AppColors.ash,
                height: 1.4,
              ),
            )
          else
            ...treaties.map((treaty) {
              final otherId = treaty.playerA == me
                  ? treaty.playerB
                  : treaty.playerA;
              return _TreatyRow(
                treaty: treaty,
                otherName: otherName(otherId),
                turnsRemaining: turnsRemaining(treaty),
                canAct: canAct,
                onTerminate: onTerminate,
              );
            }),
        ],
      ),
    );
  }
}

class _TreatyRow extends StatelessWidget {
  const _TreatyRow({
    required this.treaty,
    required this.otherName,
    required this.turnsRemaining,
    required this.canAct,
    required this.onTerminate,
  });

  final Treaty treaty;
  final String otherName;
  final int turnsRemaining;
  final bool canAct;
  final Future<void> Function(Treaty) onTerminate;

  @override
  Widget build(BuildContext context) {
    final terms = treaty.terms;
    String detail;
    switch (terms) {
      case AllianceTerms():
        detail =
            '${AppStrings.diplomacyAlliance} \u00b7 '
            '${AppStrings.diplomacyDuration(turnsRemaining)}';
      case NonAggressionTerms():
        detail =
            '${AppStrings.diplomacyNonAggressionPact} \u00b7 '
            '${AppStrings.diplomacyDuration(turnsRemaining)}';
      case TradeTerms():
        detail =
            '${AppStrings.diplomacyTradeAgreement} \u00b7 '
            '${terms.quantity} ${terms.resource.code}/turn \u00b7 '
            '${AppStrings.diplomacyDuration(turnsRemaining)}';
      case TributeTerms():
        detail =
            '${AppStrings.diplomacyTribute} \u00b7 '
            '${terms.amount} ${terms.resource.code}/turn \u00b7 '
            '${AppStrings.diplomacyDuration(turnsRemaining)}';
      case VassalageTerms():
        detail =
            '${AppStrings.diplomacyVassalage} \u00b7 '
            '${terms.tributeAmount} ${terms.tributeResource.code}/turn \u00b7 '
            '${AppStrings.diplomacyDuration(turnsRemaining)}';
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.5),
        border: Border.all(color: AppColors.hairline),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  otherName,
                  style: AppTextStyles.display(
                    size: 14,
                    weight: FontWeight.w700,
                    color: AppColors.goldPale,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  detail,
                  style: AppTextStyles.body(
                    size: 13,
                    color: AppColors.parchment,
                    height: 1.3,
                  ),
                ),
                if (turnsRemaining <= 0)
                  Text(
                    AppStrings.diplomacyProposalExpired,
                    style: AppTextStyles.body(
                      size: 12,
                      color: AppColors.danger,
                      height: 1.2,
                    ),
                  ),
              ],
            ),
          ),
          if (canAct)
            GameButton(
              key: Key('terminate-${treaty.id}'),
              label: AppStrings.diplomacyTerminate,
              dense: true,
              onPressed: () => onTerminate(treaty),
            ),
        ],
      ),
    );
  }
}

class _ProposalsSection extends StatelessWidget {
  const _ProposalsSection({
    required this.title,
    required this.me,
    required this.state,
    required this.proposals,
    required this.canAct,
    this.onAccept,
    this.onReject,
    this.onWithdraw,
    required this.turnsRemaining,
    required this.empty,
  });

  final String title;
  final String me;
  final GameState state;
  final List<Proposal> proposals;
  final bool canAct;
  final Future<void> Function(Proposal)? onAccept;
  final Future<void> Function(Proposal)? onReject;
  final Future<void> Function(Proposal)? onWithdraw;
  final int? Function(Proposal) turnsRemaining;
  final String empty;

  @override
  Widget build(BuildContext context) {
    return GamePanel(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (proposals.isEmpty)
            Text(
              empty,
              style: AppTextStyles.body(
                size: 14,
                color: AppColors.ash,
                height: 1.4,
              ),
            )
          else
            ...proposals.map((proposal) {
              final otherId = proposal.proposerId == me
                  ? proposal.receiverId
                  : proposal.proposerId;
              return _ProposalRow(
                proposal: proposal,
                otherName: state.playerById(otherId)?.displayName ?? otherId,
                canAct: canAct,
                onAccept: onAccept,
                onReject: onReject,
                onWithdraw: onWithdraw,
                turnsRemaining: turnsRemaining(proposal),
              );
            }),
        ],
      ),
    );
  }
}

class _ProposalRow extends StatelessWidget {
  const _ProposalRow({
    required this.proposal,
    required this.otherName,
    required this.canAct,
    this.onAccept,
    this.onReject,
    this.onWithdraw,
    required this.turnsRemaining,
  });

  final Proposal proposal;
  final String otherName;
  final bool canAct;
  final Future<void> Function(Proposal)? onAccept;
  final Future<void> Function(Proposal)? onReject;
  final Future<void> Function(Proposal)? onWithdraw;
  final int? turnsRemaining;

  @override
  Widget build(BuildContext context) {
    final terms = proposal.terms;
    String detail;
    switch (terms) {
      case AllianceTerms():
        detail =
            '${AppStrings.diplomacyAlliance} \u00b7 '
            '${AppStrings.diplomacyDuration(_durationOrDefault(terms))}';
      case NonAggressionTerms():
        detail =
            '${AppStrings.diplomacyNonAggressionPact} \u00b7 '
            '${AppStrings.diplomacyDuration(_durationOrDefault(terms))}';
      case TradeTerms():
        detail =
            '${AppStrings.diplomacyTradeAgreement} \u00b7 '
            '${terms.quantity} ${terms.resource.code}/turn';
      case TributeTerms():
        detail =
            '${AppStrings.diplomacyTribute} \u00b7 '
            '${terms.amount} ${terms.resource.code}/turn';
      case VassalageTerms():
        detail =
            '${AppStrings.diplomacyVassalage} \u00b7 '
            '${terms.tributeAmount} ${terms.tributeResource.code}/turn';
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.ink.withValues(alpha: 0.5),
        border: Border.all(color: AppColors.hairline),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    AppStrings.diplomacyProposedTo(otherName),
                    style: AppTextStyles.display(
                      size: 14,
                      weight: FontWeight.w700,
                      color: AppColors.goldPale,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                detail,
                style: AppTextStyles.body(
                  size: 13,
                  color: AppColors.parchment,
                  height: 1.3,
                ),
              ),
              if (proposal.expirationTurn != null)
                Text(
                  '${AppStrings.diplomacyExpires(proposal.expirationTurn!)} '
                  '(${AppStrings.diplomacyDuration(turnsRemaining ?? 0)})',
                  style: AppTextStyles.body(
                    size: 12,
                    color: (turnsRemaining ?? 0) <= 0
                        ? AppColors.danger
                        : AppColors.ash,
                    height: 1.2,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (canAct && onAccept != null)
                Expanded(
                  child: GameButton(
                    key: Key('accept-proposal-${proposal.id}'),
                    label: AppStrings.diplomacyAccept,
                    isPrimary: true,
                    dense: true,
                    onPressed: () => onAccept!(proposal),
                  ),
                ),
              if (canAct && onAccept != null) const SizedBox(width: 8),
              if (canAct && onReject != null)
                Expanded(
                  child: GameButton(
                    key: Key('reject-proposal-${proposal.id}'),
                    label: AppStrings.diplomacyReject,
                    dense: true,
                    onPressed: () => onReject!(proposal),
                  ),
                ),
              if (canAct && onReject != null && onWithdraw == null)
                const SizedBox(width: 8),
              if (canAct && onWithdraw != null)
                Expanded(
                  child: GameButton(
                    key: Key('withdraw-proposal-${proposal.id}'),
                    label: AppStrings.diplomacyWithdraw,
                    dense: true,
                    onPressed: () => onWithdraw!(proposal),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  int _durationOrDefault(TreatyTerms terms) {
    if (terms is AllianceTerms) return terms.durationTurns;
    if (terms is NonAggressionTerms) return terms.durationTurns;
    return 10;
  }
}

class _HistorySection extends StatelessWidget {
  const _HistorySection({required this.events});

  final List<DiplomaticEvent> events;

  @override
  Widget build(BuildContext context) {
    return GamePanel(
      title: AppStrings.diplomacyTreatyHistory,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (events.isEmpty)
            Text(
              AppStrings.diplomacyNoHistory,
              style: AppTextStyles.body(
                size: 14,
                color: AppColors.ash,
                height: 1.4,
              ),
            )
          else
            ...events.reversed.map((event) {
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
}

/// Proposal composer used to draft a new diplomatic agreement.
class _ProposalComposerDialog extends StatefulWidget {
  const _ProposalComposerDialog({
    required this.controlledPlayerId,
    required this.others,
  });

  final String controlledPlayerId;
  final List<PlayerState> others;

  @override
  State<_ProposalComposerDialog> createState() =>
      _ProposalComposerDialogState();
}

class _ProposalComposerDialogState extends State<_ProposalComposerDialog> {
  String? _target;
  AgreementType? _type;
  String? _resource;
  int? _duration;
  int? _amount;

  TreatyTerms? _buildTerms() {
    if (_target == null || _type == null) return null;
    final target = _target!;
    final type = _type!;
    switch (type) {
      case AgreementType.alliance:
        return AllianceTerms(_duration ?? 10);
      case AgreementType.nonAggressionPact:
        return NonAggressionTerms(_duration ?? 10);
      case AgreementType.tradeAgreement:
        if (_resource == null || _amount == null || _amount! < 1) return null;
        return TradeTerms(
          payerId: widget.controlledPlayerId,
          recipientId: target,
          resource: ResourceType.values.firstWhere((r) => r.code == _resource),
          quantity: _amount!,
        );
      case AgreementType.tribute:
        if (_resource == null || _amount == null || _amount! < 1) return null;
        return TributeTerms(
          payerId: widget.controlledPlayerId,
          recipientId: target,
          resource: ResourceType.values.firstWhere((r) => r.code == _resource),
          amount: _amount!,
        );
      case AgreementType.vassalage:
        if (_resource == null || _amount == null || _amount! < 1) return null;
        return VassalageTerms(
          vassalId: widget.controlledPlayerId,
          overlordId: target,
          tributeResource: ResourceType.values.firstWhere(
            (r) => r.code == _resource,
          ),
          tributeAmount: _amount!,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return GameDialogFrame(
      title: AppStrings.diplomacyNewProposal,
      icon: Icons.handshake_rounded,
      maxWidth: 560,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _TargetField(others: widget.others, onChanged: (v) => _target = v),
          const SizedBox(height: 12),
          _TypeField(
            onChanged: (v) {
              _type = v;
              setState(() {});
            },
          ),
          const SizedBox(height: 12),
          if (_type == AgreementType.tradeAgreement ||
              _type == AgreementType.tribute ||
              _type == AgreementType.vassalage)
            _ResourceField(onChanged: (v) => _resource = v),
          if (_type == AgreementType.tradeAgreement ||
              _type == AgreementType.tribute ||
              _type == AgreementType.vassalage)
            const SizedBox(height: 12),
          if (_type == AgreementType.alliance ||
              _type == AgreementType.nonAggressionPact ||
              _type == AgreementType.tribute ||
              _type == AgreementType.vassalage)
            _DurationField(onChanged: (v) => _duration = int.tryParse(v ?? '')),
          if (_type == AgreementType.alliance ||
              _type == AgreementType.nonAggressionPact ||
              _type == AgreementType.tribute ||
              _type == AgreementType.vassalage)
            const SizedBox(height: 12),
          if (_type == AgreementType.tradeAgreement ||
              _type == AgreementType.tribute ||
              _type == AgreementType.vassalage)
            _AmountField(onChanged: (v) => _amount = int.tryParse(v ?? '')),
          if (_type == AgreementType.tradeAgreement ||
              _type == AgreementType.tribute ||
              _type == AgreementType.vassalage)
            const SizedBox(height: 12),
        ],
      ),
      actions: [
        GameButton(
          label: AppStrings.gameStay,
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(null),
        ),
        const SizedBox(width: 8),
        GameButton(
          label: AppStrings.diplomacySendProposal,
          isPrimary: true,
          onPressed: () {
            final terms = _buildTerms();
            if (terms == null) return;
            Navigator.of(context).pop(terms);
          },
        ),
      ],
    );
  }
}

class _TargetField extends StatelessWidget {
  const _TargetField({required this.others, required this.onChanged});

  final List<PlayerState> others;
  final void Function(String?) onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      decoration: InputDecoration(
        labelText: AppStrings.diplomacyProposalTo,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
      items: others
          .map(
            (p) => DropdownMenuItem<String>(
              value: p.id,
              child: Text(p.displayName, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: onChanged,
    );
  }
}

class _TypeField extends StatelessWidget {
  const _TypeField({required this.onChanged});

  final void Function(AgreementType?) onChanged;

  @override
  Widget build(BuildContext context) {
    final items = <DropdownMenuItem<AgreementType>>[
      DropdownMenuItem(
        value: AgreementType.alliance,
        child: Text(AppStrings.diplomacyAlliance),
      ),
      DropdownMenuItem(
        value: AgreementType.nonAggressionPact,
        child: Text(AppStrings.diplomacyNonAggressionPact),
      ),
      DropdownMenuItem(
        value: AgreementType.tradeAgreement,
        child: Text(AppStrings.diplomacyTradeAgreement),
      ),
      DropdownMenuItem(
        value: AgreementType.tribute,
        child: Text(AppStrings.diplomacyTribute),
      ),
      DropdownMenuItem(
        value: AgreementType.vassalage,
        child: Text(AppStrings.diplomacyVassalage),
      ),
    ];
    return DropdownButtonFormField<AgreementType>(
      decoration: InputDecoration(
        labelText: AppStrings.diplomacyAgreementType,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
      items: items,
      onChanged: onChanged,
    );
  }
}

class _ResourceField extends StatelessWidget {
  const _ResourceField({required this.onChanged});

  final void Function(String?) onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      decoration: InputDecoration(
        labelText: AppStrings.diplomacyResourceLabel,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
      items: ResourceType.values
          .map(
            (r) => DropdownMenuItem<String>(
              value: r.code,
              child: Text(r.name.toUpperCase()),
            ),
          )
          .toList(),
      onChanged: onChanged,
    );
  }
}

class _DurationField extends StatelessWidget {
  const _DurationField({required this.onChanged});

  final void Function(String?) onChanged;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      decoration: InputDecoration(
        labelText: AppStrings.diplomacyDurationLabel,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
      keyboardType: TextInputType.number,
      onChanged: onChanged,
    );
  }
}

class _AmountField extends StatelessWidget {
  const _AmountField({required this.onChanged});

  final void Function(String?) onChanged;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      decoration: InputDecoration(
        labelText: AppStrings.diplomacyAmountLabel,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      ),
      keyboardType: TextInputType.number,
      onChanged: onChanged,
    );
  }
}
