import '../game/game_state.dart';
import '../game/player_state.dart';
import '../internal/equality.dart';
import '../resources/resource_inventory.dart';
import '../resources/resource_type.dart';
import 'diplomatic_event.dart';
import 'diplomatic_relation.dart';
import 'diplomacy_state.dart';
import 'proposal.dart';
import 'treaty.dart';

/// Reasons a diplomatic action can be rejected before rules run.
enum DiplomacyError {
  notActivePlayer,
  unknownPlayer,
  selfProposal,
  duplicateProposal,
  proposalNotFound,
  proposalNotPending,
  proposalExpired,
  notReceiver,
  notProposer,
  notSignatory,
  treatyNotFound,
  treatyNotActive,
  contradictoryVassalage,
  unaffordable,
  invalidTerms,
}

/// Thrown when a diplomatic command is invalid.
class DiplomacyException implements Exception {
  const DiplomacyException(this.error, this.message);

  final DiplomacyError error;
  final String message;

  @override
  String toString() => 'DiplomacyException(${error.name}): $message';
}

/// Result of [DiplomacyRules.resolveRound]: the resolved state and the events
/// recorded during resolution.
class DiplomacyResolution {
  const DiplomacyResolution({required this.state, required this.events});

  /// Game state after diplomacy resolution.
  final GameState state;

  /// Events recorded during resolution, in deterministic order.
  final List<DiplomaticEvent> events;
}

/// Deterministic diplomatic rules.
///
/// All methods are pure: they receive an immutable [GameState] and return a
/// new one, leaving the original unchanged. Turn ownership and authorization
/// are enforced by [DiplomaticCommands]; these rule methods validate domain
/// eligibility and never trust the caller.
class DiplomacyRules {
  const DiplomacyRules._();

  // ---------------------------------------------------------------------
  // Proposals

  /// Creates a pending proposal from [proposerId] to [receiverId].
  ///
  /// Throws [DiplomacyException] when the players are unknown, the proposal is
  /// to oneself, a duplicate pending proposal already exists for the pair and
  /// agreement type, or the terms are invalid. The original state is unchanged
  /// on failure.
  static GameState propose({
    required GameState state,
    required String proposerId,
    required String receiverId,
    required AgreementType agreementType,
    required TreatyTerms terms,
    required int createdTurn,
    int? expirationTurn,
  }) {
    _requirePlayer(state, proposerId);
    _requirePlayer(state, receiverId);
    if (proposerId == receiverId) {
      throw const DiplomacyException(
        DiplomacyError.selfProposal,
        'A player cannot propose an agreement to themself.',
      );
    }
    _validateTerms(agreementType, terms, proposerId, receiverId);

    final existing = state.diplomacy.pendingProposalsBetween(
      proposerId,
      receiverId,
    );
    if (existing.any((p) => p.agreementType == agreementType)) {
      throw DiplomacyException(
        DiplomacyError.duplicateProposal,
        'A pending ${_agreementName(agreementType)} proposal already exists '
        'between these rulers.',
      );
    }

    final proposal = Proposal(
      id: 'proposal_${state.diplomacy.proposals.length}',
      proposerId: proposerId,
      receiverId: receiverId,
      agreementType: agreementType,
      terms: terms,
      createdTurn: createdTurn,
      expirationTurn: expirationTurn,
    );

    final event = DiplomaticEvent(
      turn: createdTurn,
      type: DiplomaticEventType.proposalSent,
      playerA: proposerId,
      playerB: receiverId,
      proposalId: proposal.id,
      description:
          '${_displayName(state, proposerId)} proposed a '
          '${_agreementName(agreementType)} to '
          '${_displayName(state, receiverId)}.',
    );

    return _with(
      state,
      diplomacy: state.diplomacy.copyWith(
        proposals: [...state.diplomacy.proposals, proposal],
        history: [...state.diplomacy.history, event],
      ),
    );
  }

  /// Accepts [proposalId] on behalf of [playerId], who must be the receiver.
  ///
  /// Activates a treaty, updates the relationship, records the acceptance and
  /// validates affordability without executing recurring payments (those are
  /// executed by [resolveRound]). Throws [DiplomacyException] when the
  /// proposal is not pending, is expired, [playerId] is not the receiver, or
  /// the payer cannot afford the agreed terms.
  static GameState acceptProposal({
    required GameState state,
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    _requirePlayer(state, playerId);
    final proposal = _findProposal(state, proposalId);
    if (proposal.receiverId != playerId) {
      throw DiplomacyException(
        DiplomacyError.notReceiver,
        'Only ${_displayName(state, proposal.receiverId)} may accept this '
        'proposal.',
      );
    }
    if (proposal.status != ProposalStatus.pending) {
      throw DiplomacyException(
        DiplomacyError.proposalNotPending,
        'This proposal is already ${proposal.status.name}.',
      );
    }
    if (proposal.isExpiredAt(currentTurn)) {
      throw DiplomacyException(
        DiplomacyError.proposalExpired,
        'This proposal expired on turn ${proposal.expirationTurn}.',
      );
    }

    _validateAffordability(state, proposal);

    final treaty = Treaty(
      id: 'treaty_${state.diplomacy.treaties.length}',
      playerA: _orderFirst(proposal.proposerId, proposal.receiverId),
      playerB: _orderSecond(proposal.proposerId, proposal.receiverId),
      type: _treatyType(proposal.agreementType),
      activatedTurn: currentTurn,
      expirationTurn: currentTurn + _duration(proposal.terms),
      terms: proposal.terms,
    );

    final relation = state.diplomacy.relationBetween(
      proposal.proposerId,
      proposal.receiverId,
    );
    final updatedRelation =
        (relation ??
                DiplomaticRelation(
                  playerA: _orderFirst(
                    proposal.proposerId,
                    proposal.receiverId,
                  ),
                  playerB: _orderSecond(
                    proposal.proposerId,
                    proposal.receiverId,
                  ),
                ))
            .copyWith(
              state: _relationStateOnAccept(proposal.agreementType),
              reputation:
                  (relation?.reputation ?? 0) +
                  _reputationDeltaOnAccept(proposal.agreementType),
            );

    final accepted = proposal.copyWith(status: ProposalStatus.accepted);
    final event = DiplomaticEvent(
      turn: currentTurn,
      type: DiplomaticEventType.proposalAccepted,
      playerA: proposal.proposerId,
      playerB: proposal.receiverId,
      proposalId: proposal.id,
      treatyId: treaty.id,
      description:
          '${_displayName(state, playerId)} accepted the '
          '${_agreementName(proposal.agreementType)} proposed by '
          '${_displayName(state, proposal.proposerId)}.',
    );

    return _with(
      state,
      diplomacy: state.diplomacy.copyWith(
        relations: _replaceOrAddRelation(
          state.diplomacy.relations,
          updatedRelation,
        ),
        proposals: state.diplomacy.proposals
            .map((p) => p.id == proposal.id ? accepted : p)
            .toList(),
        treaties: [...state.diplomacy.treaties, treaty],
        history: [...state.diplomacy.history, event],
      ),
    );
  }

  /// Rejects [proposalId] on behalf of [playerId], who must be the receiver.
  static GameState rejectProposal({
    required GameState state,
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    _requirePlayer(state, playerId);
    final proposal = _findProposal(state, proposalId);
    if (proposal.receiverId != playerId) {
      throw DiplomacyException(
        DiplomacyError.notReceiver,
        'Only ${_displayName(state, proposal.receiverId)} may reject this '
        'proposal.',
      );
    }
    if (proposal.status != ProposalStatus.pending) {
      throw DiplomacyException(
        DiplomacyError.proposalNotPending,
        'This proposal is already ${proposal.status.name}.',
      );
    }

    final rejected = proposal.copyWith(status: ProposalStatus.rejected);
    final event = DiplomaticEvent(
      turn: currentTurn,
      type: DiplomaticEventType.proposalRejected,
      playerA: proposal.proposerId,
      playerB: proposal.receiverId,
      proposalId: proposal.id,
      description:
          '${_displayName(state, playerId)} rejected the '
          '${_agreementName(proposal.agreementType)} proposed by '
          '${_displayName(state, proposal.proposerId)}.',
    );

    return _with(
      state,
      diplomacy: state.diplomacy.copyWith(
        proposals: state.diplomacy.proposals
            .map((p) => p.id == proposal.id ? rejected : p)
            .toList(),
        history: [...state.diplomacy.history, event],
      ),
    );
  }

  /// Withdraws [proposalId] on behalf of [playerId], who must be the proposer.
  static GameState withdrawProposal({
    required GameState state,
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    _requirePlayer(state, playerId);
    final proposal = _findProposal(state, proposalId);
    if (proposal.proposerId != playerId) {
      throw DiplomacyException(
        DiplomacyError.notProposer,
        'Only ${_displayName(state, proposal.proposerId)} may withdraw this '
        'proposal.',
      );
    }
    if (proposal.status != ProposalStatus.pending) {
      throw DiplomacyException(
        DiplomacyError.proposalNotPending,
        'This proposal is already ${proposal.status.name}.',
      );
    }

    final withdrawn = proposal.copyWith(status: ProposalStatus.withdrawn);
    final event = DiplomaticEvent(
      turn: currentTurn,
      type: DiplomaticEventType.proposalWithdrawn,
      playerA: proposal.proposerId,
      playerB: proposal.receiverId,
      proposalId: proposal.id,
      description:
          '${_displayName(state, playerId)} withdrew the '
          '${_agreementName(proposal.agreementType)} proposal sent to '
          '${_displayName(state, proposal.receiverId)}.',
    );

    return _with(
      state,
      diplomacy: state.diplomacy.copyWith(
        proposals: state.diplomacy.proposals
            .map((p) => p.id == proposal.id ? withdrawn : p)
            .toList(),
        history: [...state.diplomacy.history, event],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Treaties

  /// Voluntarily terminates [treatyId] on behalf of [playerId], who must be a
  /// signatory.
  ///
  /// Applies a reputation penalty appropriate to the treaty type and returns
  /// the relationship to neutral. Throws [DiplomacyException] when the treaty
  /// is unknown, inactive, or [playerId] is not a signatory.
  static GameState terminateTreaty({
    required GameState state,
    required String playerId,
    required String treatyId,
    required int currentTurn,
  }) {
    _requirePlayer(state, playerId);
    final treaty = _findTreaty(state, treatyId);
    if (!treaty.active) {
      throw DiplomacyException(
        DiplomacyError.treatyNotActive,
        'The ${_agreementNameByType(treaty.type)} between '
        '${_displayName(state, treaty.playerA)} and '
        '${_displayName(state, treaty.playerB)} is not active.',
      );
    }
    if (playerId != treaty.playerA && playerId != treaty.playerB) {
      throw DiplomacyException(
        DiplomacyError.notSignatory,
        'Only a signatory may terminate this treaty.',
      );
    }

    final penalty = _reputationDeltaOnTermination(treaty.type);
    final relation = state.diplomacy.relationBetween(
      treaty.playerA,
      treaty.playerB,
    );
    final updatedRelation =
        (relation ??
                DiplomaticRelation(
                  playerA: treaty.playerA,
                  playerB: treaty.playerB,
                ))
            .copyWith(
              state: RelationshipState.neutral,
              reputation: (relation?.reputation ?? 0) + penalty,
            );

    final terminated = treaty.copyWith(active: false);
    final event = DiplomaticEvent(
      turn: currentTurn,
      type: DiplomaticEventType.treatyTerminated,
      playerA: treaty.playerA,
      playerB: treaty.playerB,
      treatyId: treaty.id,
      description:
          '${_displayName(state, playerId)} terminated the '
          '${_agreementNameByType(treaty.type)} with '
          '${_displayName(state, _otherSignatory(treaty, playerId))}.',
    );

    return _with(
      state,
      diplomacy: state.diplomacy.copyWith(
        relations: _replaceOrAddRelation(
          state.diplomacy.relations,
          updatedRelation,
        ),
        treaties: state.diplomacy.treaties
            .map((t) => t.id == treaty.id ? terminated : t)
            .toList(),
        history: [...state.diplomacy.history, event],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Round resolution

  /// Resolves diplomacy at the end of [currentTurn].
  ///
  /// Expires proposals whose expiration turn has passed, lapses treaties whose
  /// duration has ended, executes recurring trade/tribute/vassalage
  /// obligations, and records every outcome. Failed obligations are reported
  /// as events and never result in negative balances or duplicate payments.
  static DiplomacyResolution resolveRound({
    required GameState state,
    required int currentTurn,
  }) {
    var diplomacy = state.diplomacy;
    final events = <DiplomaticEvent>[];

    // Expire pending proposals.
    for (final proposal in [...diplomacy.proposals].where((p) => p.isPending)) {
      if (proposal.isExpiredAt(currentTurn)) {
        final expired = proposal.copyWith(status: ProposalStatus.expired);
        diplomacy = diplomacy.copyWith(
          proposals: diplomacy.proposals
              .map((p) => p.id == proposal.id ? expired : p)
              .toList(),
        );
        events.add(
          DiplomaticEvent(
            turn: currentTurn,
            type: DiplomaticEventType.proposalExpired,
            playerA: proposal.proposerId,
            playerB: proposal.receiverId,
            proposalId: proposal.id,
            description:
                'The ${_agreementName(proposal.agreementType)} proposal '
                'from ${_displayName(state, proposal.proposerId)} to '
                '${_displayName(state, proposal.receiverId)} expired.',
          ),
        );
      }
    }

    // Lapse expired treaties.
    for (final treaty in [...diplomacy.treaties].where((t) => t.active)) {
      if (!treaty.isActiveAt(currentTurn)) {
        final lapsed = treaty.copyWith(active: false);
        diplomacy = diplomacy.copyWith(
          treaties: diplomacy.treaties
              .map((t) => t.id == treaty.id ? lapsed : t)
              .toList(),
        );
        final relation = diplomacy.relationBetween(
          treaty.playerA,
          treaty.playerB,
        );
        diplomacy = diplomacy.copyWith(
          relations: _replaceOrAddRelation(
            diplomacy.relations,
            (relation ??
                    DiplomaticRelation(
                      playerA: treaty.playerA,
                      playerB: treaty.playerB,
                    ))
                .copyWith(state: RelationshipState.neutral),
          ),
        );
        events.add(
          DiplomaticEvent(
            turn: currentTurn,
            type: DiplomaticEventType.treatyExpired,
            playerA: treaty.playerA,
            playerB: treaty.playerB,
            treatyId: treaty.id,
            description:
                'The ${_agreementNameByType(treaty.type)} between '
                '${_displayName(state, treaty.playerA)} and '
                '${_displayName(state, treaty.playerB)} expired.',
          ),
        );
      }
    }

    // Fold expiries into the state so obligation execution sees them.
    var resolved = _with(state, diplomacy: diplomacy);

    // Execute recurring obligations. Re-fetch each treaty from the current
    // state on every iteration so a rebellion (which terminates a treaty) is
    // observed by later iterations.
    final recurring = resolved.diplomacy.treaties.where((t) {
      if (!t.active) return false;
      final terms = t.terms;
      return terms is TradeTerms ||
          terms is TributeTerms ||
          terms is VassalageTerms;
    }).toList();

    for (final treaty in recurring) {
      Treaty? currentTreaty;
      for (final t in resolved.diplomacy.treaties) {
        if (t.id == treaty.id) {
          currentTreaty = t;
          break;
        }
      }
      if (currentTreaty == null || !currentTreaty.active) continue;
      final terms = currentTreaty.terms;
      final payerId = _obligationPayer(terms);
      if (payerId == null) continue;
      final payer = resolved.playerById(payerId);
      if (payer == null) continue;
      final result = _executeObligation(
        resolved,
        payer,
        currentTreaty,
        currentTurn,
      );
      resolved = result.state;
      events.addAll(result.events);
    }

    return DiplomacyResolution(state: resolved, events: events);
  }

  // ---------------------------------------------------------------------
  // Assessment (non-throwing previews)

  /// Whether [propose] would succeed, without applying it.
  static bool assessPropose({
    required GameState state,
    required String proposerId,
    required String receiverId,
    required AgreementType agreementType,
    required TreatyTerms terms,
  }) {
    try {
      _requirePlayer(state, proposerId);
      _requirePlayer(state, receiverId);
      if (proposerId == receiverId) return false;
      _validateTerms(agreementType, terms, proposerId, receiverId);
      final existing = state.diplomacy.pendingProposalsBetween(
        proposerId,
        receiverId,
      );
      if (existing.any((p) => p.agreementType == agreementType)) return false;
      return true;
    } on DiplomacyException {
      return false;
    }
  }

  /// Whether [acceptProposal] would succeed, without applying it.
  static bool assessAccept({
    required GameState state,
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    try {
      _requirePlayer(state, playerId);
      final proposal = _findProposal(state, proposalId);
      if (proposal.receiverId != playerId) return false;
      if (proposal.status != ProposalStatus.pending) return false;
      if (proposal.isExpiredAt(currentTurn)) return false;
      _validateAffordability(state, proposal);
      return true;
    } on DiplomacyException {
      return false;
    }
  }

  // ---------------------------------------------------------------------
  // Internals

  static GameState _with(GameState state, {required DiplomacyState diplomacy}) {
    return state.copyWith(diplomacy: diplomacy);
  }

  static PlayerState _requirePlayer(GameState state, String playerId) {
    final player = state.playerById(playerId);
    if (player == null) {
      throw DiplomacyException(
        DiplomacyError.unknownPlayer,
        'Unknown player "$playerId".',
      );
    }
    return player;
  }

  static Proposal _findProposal(GameState state, String proposalId) {
    Proposal? found;
    for (final p in state.diplomacy.proposals) {
      if (p.id == proposalId) {
        found = p;
        break;
      }
    }
    final proposal = found;
    if (proposal == null) {
      throw DiplomacyException(
        DiplomacyError.proposalNotFound,
        'Proposal "$proposalId" does not exist.',
      );
    }
    return proposal;
  }

  static Treaty _findTreaty(GameState state, String treatyId) {
    Treaty? found;
    for (final t in state.diplomacy.treaties) {
      if (t.id == treatyId) {
        found = t;
        break;
      }
    }
    final treaty = found;
    if (treaty == null) {
      throw DiplomacyException(
        DiplomacyError.treatyNotFound,
        'Treaty "$treatyId" does not exist.',
      );
    }
    return treaty;
  }

  static void _validateTerms(
    AgreementType type,
    TreatyTerms terms,
    String proposerId,
    String receiverId,
  ) {
    if (terms.type != _treatyType(type)) {
      throw DiplomacyException(
        DiplomacyError.invalidTerms,
        'Terms do not match the ${_agreementName(type)} agreement type.',
      );
    }
    switch (type) {
      case AgreementType.alliance:
        final a = terms as AllianceTerms;
        if (a.durationTurns < 1) {
          throw const DiplomacyException(
            DiplomacyError.invalidTerms,
            'An alliance must last at least one turn.',
          );
        }
      case AgreementType.nonAggressionPact:
        final n = terms as NonAggressionTerms;
        if (n.durationTurns < 1) {
          throw const DiplomacyException(
            DiplomacyError.invalidTerms,
            'A non-aggression pact must last at least one turn.',
          );
        }
      case AgreementType.tradeAgreement:
        final t = terms as TradeTerms;
        if (t.payerId != proposerId && t.payerId != receiverId) {
          throw const DiplomacyException(
            DiplomacyError.invalidTerms,
            'The trade payer must be the proposer or the receiver.',
          );
        }
        if (t.recipientId == t.payerId) {
          throw const DiplomacyException(
            DiplomacyError.invalidTerms,
            'The trade recipient must differ from the payer.',
          );
        }
        if (t.quantity < 1) {
          throw const DiplomacyException(
            DiplomacyError.invalidTerms,
            'A trade must deliver at least one unit per turn.',
          );
        }
      case AgreementType.tribute:
        final t = terms as TributeTerms;
        if (t.payerId != proposerId && t.payerId != receiverId) {
          throw const DiplomacyException(
            DiplomacyError.invalidTerms,
            'The tribute payer must be the proposer or the receiver.',
          );
        }
        if (t.recipientId == t.payerId) {
          throw const DiplomacyException(
            DiplomacyError.invalidTerms,
            'The tribute recipient must differ from the payer.',
          );
        }
        if (t.amount < 1) {
          throw const DiplomacyException(
            DiplomacyError.invalidTerms,
            'A tribute must be at least one unit per turn.',
          );
        }
      case AgreementType.vassalage:
        final v = terms as VassalageTerms;
        if (v.vassalId != proposerId && v.vassalId != receiverId) {
          throw const DiplomacyException(
            DiplomacyError.invalidTerms,
            'The vassal must be the proposer or the receiver.',
          );
        }
        if (v.overlordId == v.vassalId) {
          throw const DiplomacyException(
            DiplomacyError.invalidTerms,
            'A ruler cannot be their own overlord.',
          );
        }
        if (v.tributeAmount < 1) {
          throw const DiplomacyException(
            DiplomacyError.invalidTerms,
            'Vassal tribute must be at least one unit per turn.',
          );
        }
    }
  }

  static void _validateAffordability(GameState state, Proposal proposal) {
    final terms = proposal.terms;
    ResourceInventory? cost;
    String? payer;
    ResourceType? resource;
    if (terms is TradeTerms) {
      cost = ResourceInventory.fromMap(
        {for (final type in ResourceType.values) type: 0}
          ..[terms.resource] = terms.quantity,
      );
      payer = terms.payerId;
      resource = terms.resource;
    } else if (terms is TributeTerms) {
      cost = ResourceInventory.fromMap(
        {for (final type in ResourceType.values) type: 0}
          ..[terms.resource] = terms.amount,
      );
      payer = terms.payerId;
      resource = terms.resource;
    } else if (terms is VassalageTerms) {
      cost = ResourceInventory.fromMap(
        {for (final type in ResourceType.values) type: 0}
          ..[terms.tributeResource] = terms.tributeAmount,
      );
      payer = terms.vassalId;
      resource = terms.tributeResource;
    }
    if (cost != null && payer != null && resource != null) {
      final player = _requirePlayer(state, payer);
      if (!player.resources.canAfford(cost)) {
        throw DiplomacyException(
          DiplomacyError.unaffordable,
          '${_displayName(state, payer)} cannot afford the ${cost[resource]!} '
          '${resource.code} payment required by this agreement.',
        );
      }
    }
  }

  static int _duration(TreatyTerms terms) {
    if (terms is AllianceTerms) return terms.durationTurns;
    if (terms is NonAggressionTerms) return terms.durationTurns;
    if (terms is TradeTerms) return 10;
    if (terms is TributeTerms) return 10;
    if (terms is VassalageTerms) return 10;
    return 10;
  }

  static RelationshipState _relationStateOnAccept(AgreementType type) {
    switch (type) {
      case AgreementType.alliance:
        return RelationshipState.allied;
      case AgreementType.nonAggressionPact:
      case AgreementType.tradeAgreement:
      case AgreementType.tribute:
      case AgreementType.vassalage:
        return RelationshipState.friendly;
    }
  }

  static int _reputationDeltaOnAccept(AgreementType type) {
    switch (type) {
      case AgreementType.alliance:
        return 5;
      case AgreementType.nonAggressionPact:
        return 5;
      case AgreementType.tradeAgreement:
      case AgreementType.tribute:
      case AgreementType.vassalage:
        return 3;
    }
  }

  static int _reputationDeltaOnTermination(TreatyType type) {
    switch (type) {
      case TreatyType.alliance:
        return -15;
      case TreatyType.nonAggressionPact:
        return -10;
      case TreatyType.tradeAgreement:
      case TreatyType.tribute:
      case TreatyType.vassalage:
        return -5;
    }
  }

  static TreatyType _treatyType(AgreementType type) {
    switch (type) {
      case AgreementType.alliance:
        return TreatyType.alliance;
      case AgreementType.nonAggressionPact:
        return TreatyType.nonAggressionPact;
      case AgreementType.tradeAgreement:
        return TreatyType.tradeAgreement;
      case AgreementType.tribute:
        return TreatyType.tribute;
      case AgreementType.vassalage:
        return TreatyType.vassalage;
    }
  }

  static String _agreementName(AgreementType type) {
    switch (type) {
      case AgreementType.alliance:
        return 'alliance';
      case AgreementType.nonAggressionPact:
        return 'non-aggression pact';
      case AgreementType.tradeAgreement:
        return 'trade agreement';
      case AgreementType.tribute:
        return 'tribute';
      case AgreementType.vassalage:
        return 'vassalage';
    }
  }

  static String _agreementNameByType(TreatyType type) {
    switch (type) {
      case TreatyType.alliance:
        return 'alliance';
      case TreatyType.nonAggressionPact:
        return 'non-aggression pact';
      case TreatyType.tradeAgreement:
        return 'trade agreement';
      case TreatyType.tribute:
        return 'tribute';
      case TreatyType.vassalage:
        return 'vassalage';
    }
  }

  static String _displayName(GameState state, String playerId) {
    final player = state.playerById(playerId);
    return player?.displayName ?? playerId;
  }

  static String _orderFirst(String a, String b) => a.compareTo(b) <= 0 ? a : b;
  static String _orderSecond(String a, String b) => a.compareTo(b) <= 0 ? b : a;

  static List<DiplomaticRelation> _replaceOrAddRelation(
    List<DiplomaticRelation> relations,
    DiplomaticRelation updated,
  ) {
    final index = relations.indexWhere((r) => r.pairKey == updated.pairKey);
    if (index == -1) return [...relations, updated];
    return [...relations]..[index] = updated;
  }

  /// Executes one recurring obligation and returns the (possibly updated)
  /// state and any events. State is threaded because payments mutate resources.
  static _ObligationResult _executeObligation(
    GameState state,
    PlayerState payer,
    Treaty treaty,
    int currentTurn,
  ) {
    final terms = treaty.terms;
    final spec = _obligationSpec(terms);
    if (spec == null) {
      return _ObligationResult(state, const <DiplomaticEvent>[]);
    }
    // Only execute while the treaty is active this round.
    if (!treaty.isActiveAt(currentTurn)) {
      return _ObligationResult(state, const <DiplomaticEvent>[]);
    }

    final payerState = state.playerById(payer.id)!;
    if (!payerState.resources.canAfford(spec.cost)) {
      final events = <DiplomaticEvent>[
        DiplomaticEvent(
          turn: currentTurn,
          type: spec.failType,
          playerA: payer.id,
          playerB: spec.recipientId,
          treatyId: treaty.id,
          description: spec.failDescription(
            _displayName(state, payer.id),
            _displayName(state, spec.recipientId),
          ),
        ),
      ];
      // Rebellion terminates the vassalage and sours the relationship.
      if (spec.isVassalage) {
        final rebelled = _terminateAndHostilize(state, treaty, currentTurn);
        return _ObligationResult(rebelled.state, [
          ...events,
          ...rebelled.events,
        ]);
      }
      return _ObligationResult(state, events);
    }

    // Atomic transfer: subtract from payer, add to recipient. Either both
    // happen or neither; no resource is created or destroyed.
    final updatedPayer = payerState.copyWith(
      resources: payerState.resources.subtract(spec.cost),
    );
    final recipient = state.playerById(spec.recipientId);
    if (recipient == null) {
      return _ObligationResult(state, const <DiplomaticEvent>[]);
    }
    final updatedRecipient = recipient.copyWith(
      resources: recipient.resources.add(spec.cost),
    );

    final updatedPlayers = state.players.map((p) {
      if (p.id == payer.id) return updatedPayer;
      if (p.id == spec.recipientId) return updatedRecipient;
      return p;
    }).toList();

    final after = state.copyWith(players: List.unmodifiable(updatedPlayers));
    final events = <DiplomaticEvent>[
      DiplomaticEvent(
        turn: currentTurn,
        type: spec.successType,
        playerA: payer.id,
        playerB: spec.recipientId,
        treatyId: treaty.id,
        description: spec.successDescription(
          _displayName(state, payer.id),
          _displayName(state, spec.recipientId),
        ),
      ),
    ];
    return _ObligationResult(after, events);
  }

  /// Describes one recurring obligation kind, or `null` for non-recurring
  /// treaties.
  static _ObligationSpec? _obligationSpec(TreatyTerms terms) {
    if (terms is TradeTerms) {
      final cost = ResourceInventory.fromMap(
        {for (final type in ResourceType.values) type: 0}
          ..[terms.resource] = terms.quantity,
      );
      final amount = terms.quantity;
      final resource = terms.resource;
      final recipientId = terms.recipientId;
      return _ObligationSpec(
        cost: cost,
        recipientId: recipientId,
        resource: resource,
        amount: amount,
        isVassalage: false,
        successType: DiplomaticEventType.tradeExecuted,
        failType: DiplomaticEventType.obligationFailed,
        successDescription: (payerName, recipientName) =>
            'Trade executed: $payerName paid $amount ${resource.code} to '
            '$recipientName.',
        failDescription: (payerName, recipientName) =>
            'Trade failed: $payerName could not afford the $amount '
            '${resource.code} payment to $recipientName.',
      );
    }
    if (terms is TributeTerms) {
      final cost = ResourceInventory.fromMap(
        {for (final type in ResourceType.values) type: 0}
          ..[terms.resource] = terms.amount,
      );
      final amount = terms.amount;
      final resource = terms.resource;
      final recipientId = terms.recipientId;
      return _ObligationSpec(
        cost: cost,
        recipientId: recipientId,
        resource: resource,
        amount: amount,
        isVassalage: false,
        successType: DiplomaticEventType.tributePaid,
        failType: DiplomaticEventType.obligationFailed,
        successDescription: (payerName, recipientName) =>
            'Tribute paid: $payerName paid $amount ${resource.code} to '
            '$recipientName.',
        failDescription: (payerName, recipientName) =>
            'Tribute failed: $payerName could not afford the $amount '
            '${resource.code} payment to $recipientName.',
      );
    }
    if (terms is VassalageTerms) {
      final cost = ResourceInventory.fromMap(
        {for (final type in ResourceType.values) type: 0}
          ..[terms.tributeResource] = terms.tributeAmount,
      );
      final amount = terms.tributeAmount;
      final resource = terms.tributeResource;
      final recipientId = terms.overlordId;
      return _ObligationSpec(
        cost: cost,
        recipientId: recipientId,
        resource: resource,
        amount: amount,
        isVassalage: true,
        successType: DiplomaticEventType.tributePaid,
        failType: DiplomaticEventType.vassalRebelled,
        successDescription: (payerName, recipientName) =>
            'Vassal tribute paid: $payerName paid $amount ${resource.code} '
            'to overlord $recipientName.',
        failDescription: (payerName, recipientName) =>
            'Vassal rebellion: $payerName could not pay tribute and rebelled '
            'against overlord $recipientName.',
      );
    }
    return null;
  }

  static _TerminateResult _terminateAndHostilize(
    GameState state,
    Treaty treaty,
    int currentTurn,
  ) {
    final vassal = (treaty.terms as VassalageTerms).vassalId;
    final overlord = _otherSignatory(treaty, vassal);
    final terminated = treaty.copyWith(active: false);
    final relation = state.diplomacy.relationBetween(
      treaty.playerA,
      treaty.playerB,
    );
    final updatedRelation =
        (relation ??
                DiplomaticRelation(
                  playerA: treaty.playerA,
                  playerB: treaty.playerB,
                ))
            .copyWith(
              state: RelationshipState.hostile,
              reputation: (relation?.reputation ?? 0) - 25,
            );

    final events = <DiplomaticEvent>[
      DiplomaticEvent(
        turn: currentTurn,
        type: DiplomaticEventType.treatyTerminated,
        playerA: treaty.playerA,
        playerB: treaty.playerB,
        treatyId: treaty.id,
        description:
            'Vassalage terminated: ${_displayName(state, vassal)} '
            'rebelled against overlord ${_displayName(state, overlord)}.',
      ),
    ];

    final after = _with(
      state,
      diplomacy: state.diplomacy.copyWith(
        treaties: state.diplomacy.treaties
            .map((t) => t.id == treaty.id ? terminated : t)
            .toList(),
        relations: _replaceOrAddRelation(
          state.diplomacy.relations,
          updatedRelation,
        ),
        history: [...state.diplomacy.history, ...events],
      ),
    );
    return _TerminateResult(after, events);
  }

  static String _otherSignatory(Treaty treaty, String playerId) =>
      playerId == treaty.playerA ? treaty.playerB : treaty.playerA;

  /// The payer for a recurring obligation, or `null` for non-recurring types.
  static String? _obligationPayer(TreatyTerms terms) {
    if (terms is TradeTerms) return terms.payerId;
    if (terms is TributeTerms) return terms.payerId;
    if (terms is VassalageTerms) return terms.vassalId;
    return null;
  }
}

/// Bundles the per-kind details of one recurring obligation.
class _ObligationSpec {
  const _ObligationSpec({
    required this.cost,
    required this.recipientId,
    required this.resource,
    required this.amount,
    required this.isVassalage,
    required this.successType,
    required this.failType,
    required this.successDescription,
    required this.failDescription,
  });

  final ResourceInventory cost;
  final String recipientId;
  final ResourceType resource;
  final int amount;
  final bool isVassalage;
  final DiplomaticEventType successType;
  final DiplomaticEventType failType;
  final String Function(String, String) successDescription;
  final String Function(String, String) failDescription;
}

/// Holds the result of executing one obligation.
class _ObligationResult {
  const _ObligationResult(this.state, this.events);
  final GameState state;
  final List<DiplomaticEvent> events;
}

/// Holds the result of terminating a treaty on rebellion.
class _TerminateResult {
  const _TerminateResult(this.state, this.events);
  final GameState state;
  final List<DiplomaticEvent> events;
}
