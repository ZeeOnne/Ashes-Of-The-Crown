import '../diplomacy/diplomacy_state.dart';
import '../game/game_state.dart';
import '../game/player_state.dart';
import '../resources/resource_inventory.dart';
import '../resources/resource_type.dart';
import '../world/region.dart';
import 'council_of_aetherion.dart';
import 'crown_claim.dart';
import 'legitimacy.dart';
import 'political_event.dart';
import 'political_profile.dart';
import 'political_proposal.dart';
import 'political_state.dart';

/// Reasons a political action can be rejected before rules run.
enum PoliticalError {
  unknownPlayer,
  notActivePlayer,
  unknownClaim,
  claimAlreadyActive,
  claimNotActive,
  claimNotYours,
  claimNotEstablished,
  insufficientLegitimacy,
  insufficientInfluence,
  claimStrengthCapped,
  strengthenCooldown,
  challengeCooldown,
  cannotChallengeSelf,
  unknownProposal,
  proposalNotPending,
  proposalExpired,
  notProposer,
  notReceiver,
  cannotRecognizeSelf,
  alreadyRecognized,
  estateNotFound,
  estateNotSatisfied,
  unknownRestoration,
  restorationNotBegun,
  restorationAlreadyCompleted,
  restorationConditionsNotMet,
  coronationNotClaimant,
  invalidTerms,
  unaffordable,
}

/// Thrown when a political command is invalid.
class PoliticalException implements Exception {
  const PoliticalException(this.error, this.message);

  final PoliticalError error;
  final String message;

  @override
  String toString() => 'PoliticalException(${error.name}): $message';
}

/// Result of a political rules operation: the updated state and events.
class PoliticalResolution {
  const PoliticalResolution({required this.state, required this.events});

  /// Game state after the political operation.
  final GameState state;

  /// Events recorded during the operation, in deterministic order.
  final List<PoliticalEvent> events;
}

/// Deterministic political rules.
///
/// All methods are pure: they receive an immutable [GameState] and return a
/// new one, leaving the original unchanged. Turn ownership and authorization
/// are enforced by [PoliticalCommands]; these rule methods validate domain
/// eligibility and never trust the caller.
class PoliticalRules {
  const PoliticalRules._();

  // =========================================================================
  // Legitimacy
  // =========================================================================

  /// Increases [playerId]'s legitimacy by [amount] from [source].
  ///
  /// Bounded to [Legitimacy.max]. Records a [PoliticalEventType.legitimacyGained]
  /// event. Throws [PoliticalException] when the player is unknown.
  static GameState gainLegitimacy({
    required GameState state,
    required String playerId,
    required int amount,
    required LegitimacyGainSource source,
    required int turn,
    String? description,
  }) {
    _requireProfile(state, playerId);
    if (amount < 1) {
      throw PoliticalException(
        PoliticalError.invalidTerms,
        'Legitimacy gain must be at least one.',
      );
    }
    final political = state.politicalState;
    final profile = political.profileOf(playerId)!;
    final updated = profile.copyWith(
      legitimacy: profile.legitimacy.gain(amount),
    );
    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.legitimacyGained,
      playerA: playerId,
      description:
          description ??
          'Legitimacy increased by $amount (${_gainSourceName(source)}).',
    );
    return _apply(
      state,
      political.copyWith(
        profiles: Map.unmodifiable({...political.profiles, playerId: updated}),
        events: [...political.events, event],
      ),
    );
  }

  /// Decreases [playerId]'s legitimacy by [amount] from [source].
  ///
  /// Bounded to [Legitimacy.min]. Records a
  /// [PoliticalEventType.legitimacyLost] event. Throws [PoliticalException]
  /// when the player is unknown.
  static GameState loseLegitimacy({
    required GameState state,
    required String playerId,
    required int amount,
    required LegitimacyLossSource source,
    required int turn,
    String? description,
  }) {
    _requireProfile(state, playerId);
    if (amount < 1) {
      throw PoliticalException(
        PoliticalError.invalidTerms,
        'Legitimacy loss must be at least one.',
      );
    }
    final political = state.politicalState;
    final profile = political.profileOf(playerId)!;
    final updated = profile.copyWith(
      legitimacy: profile.legitimacy.lose(amount),
    );
    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.legitimacyLost,
      playerA: playerId,
      description:
          description ??
          'Legitimacy decreased by $amount (${_lossSourceName(source)}).',
    );
    return _apply(
      state,
      political.copyWith(
        profiles: Map.unmodifiable({...political.profiles, playerId: updated}),
        events: [...political.events, event],
      ),
    );
  }

  // =========================================================================
  // Claims
  // =========================================================================

  /// Establishes a claim to the Crown for [playerId] on [claimType] grounds.
  ///
  /// Requirements:
  /// - [playerId] has legitimacy >= 25 (is recognized).
  /// - [playerId] has no active claim already (prevents unlimited claims).
  /// - Costs 10 Influence (IN currency).
  static GameState establishClaim({
    required GameState state,
    required String playerId,
    required ClaimType claimType,
    required int turn,
  }) {
    _requireProfile(state, playerId);
    final political = state.politicalState;
    final profile = political.profileOf(playerId)!;
    if (profile.legitimacy.value < 25) {
      throw PoliticalException(
        PoliticalError.insufficientLegitimacy,
        'A claim requires recognized legitimacy (at least 25).',
      );
    }
    if (political.activeClaimFor(playerId) != null) {
      throw PoliticalException(
        PoliticalError.claimAlreadyActive,
        '$playerId already has an active claim. Withdraw it before '
        'establishing another.',
      );
    }
    state = _spendInfluence(state, playerId, 10, 'establishing a claim');

    final claim = CrownClaim(
      id: 'claim_${political.claims.length}',
      claimantId: playerId,
      claimType: claimType,
      stage: ClaimStage.established,
      requirements: _defaultRequirements(claimType),
      strength: 20,
      establishedTurn: turn,
    );
    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.claimEstablished,
      playerA: playerId,
      claimId: claim.id,
      description:
          '${_displayName(state, playerId)} established a '
          '${_claimTypeName(claimType)} claim to the Crown.',
    );
    return _apply(
      state,
      political.copyWith(
        claims: [...political.claims, claim],
        events: [...political.events, event],
      ),
    );
  }

  /// Strengthens [playerId]'s active claim, raising its strength by 5.
  ///
  /// Requirements:
  /// - [playerId] has an active claim.
  /// - Strength below 100.
  /// - Not strengthened this same turn (prevents repeated free exploitation).
  /// - Costs 5 Influence.
  static GameState strengthenClaim({
    required GameState state,
    required String playerId,
    required int turn,
  }) {
    _requireProfile(state, playerId);
    final political = state.politicalState;
    final claim = political.activeClaimFor(playerId);
    if (claim == null) {
      throw PoliticalException(
        PoliticalError.claimNotActive,
        '$playerId has no active claim to strengthen.',
      );
    }
    if (claim.effectiveStrength >= 100) {
      throw PoliticalException(
        PoliticalError.claimStrengthCapped,
        'This claim is already at maximum strength.',
      );
    }
    if (claim.lastStrengthenedTurn == turn) {
      throw PoliticalException(
        PoliticalError.strengthenCooldown,
        'This claim was already strengthened this turn.',
      );
    }
    state = _spendInfluence(state, playerId, 5, 'strengthening a claim');

    final strengthened = claim.copyWith(
      stage: ClaimStage.strengthened,
      strength: (claim.effectiveStrength + 5).clamp(0, 100),
      lastStrengthenedTurn: turn,
    );
    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.claimStrengthened,
      playerA: playerId,
      claimId: claim.id,
      description:
          '${_displayName(state, playerId)} strengthened their claim '
          '(strength ${strengthened.effectiveStrength}).',
    );
    return _apply(
      state,
      political.copyWith(
        claims: political.claims
            .map((c) => c.id == claim.id ? strengthened : c)
            .toList(),
        events: [...political.events, event],
      ),
    );
  }

  /// Challenges [claimId] on behalf of [challengerId].
  ///
  /// Resolution is deterministic: the claimant's and challenger's effective
  /// claim strength plus legitimacy are compared; the higher total prevails.
  /// The loser loses legitimacy; the winner gains a small amount. The
  /// challenged claim becomes [ClaimStage.contested].
  static GameState challengeClaim({
    required GameState state,
    required String challengerId,
    required String claimId,
    required int turn,
  }) {
    _requireProfile(state, challengerId);
    final political = state.politicalState;
    final claim = political.claims.firstWhere(
      (c) => c.id == claimId,
      orElse: () => throw PoliticalException(
        PoliticalError.unknownClaim,
        'Claim "$claimId" does not exist.',
      ),
    );
    if (!claim.isActive) {
      throw PoliticalException(
        PoliticalError.claimNotActive,
        'Claim "$claimId" is not active.',
      );
    }
    if (claim.claimantId == challengerId) {
      throw PoliticalException(
        PoliticalError.cannotChallengeSelf,
        'A claimant cannot challenge their own claim.',
      );
    }
    final challenger = political.profileOf(challengerId)!;
    if (challenger.legitimacy.value < 25) {
      throw PoliticalException(
        PoliticalError.insufficientLegitimacy,
        'Challenging a claim requires recognized legitimacy (at least 25).',
      );
    }
    if (claim.lastContestedTurn == turn) {
      throw PoliticalException(
        PoliticalError.challengeCooldown,
        'This claim was already challenged this turn.',
      );
    }
    state = _spendInfluence(state, challengerId, 10, 'challenging a claim');

    final claimantProfile = political.profileOf(claim.claimantId)!;
    final claimantScore =
        claim.effectiveStrength + claimantProfile.legitimacy.value;
    final challengerScore = challenger.legitimacy.value;

    final events = <PoliticalEvent>[];
    if (challengerScore > claimantScore) {
      state = loseLegitimacy(
        state: state,
        playerId: claim.claimantId,
        amount: 5,
        source: LegitimacyLossSource.scandal,
        turn: turn,
        description:
            '${_displayName(state, claim.claimantId)} lost a claim '
            'challenge to ${_displayName(state, challengerId)}.',
      );
      events.add(
        PoliticalEvent(
          turn: turn,
          type: PoliticalEventType.claimChallenged,
          playerA: challengerId,
          playerB: claim.claimantId,
          claimId: claim.id,
          description:
              '${_displayName(state, challengerId)} challenged '
              '${_displayName(state, claim.claimantId)}'
              '\'s claim and prevailed.',
        ),
      );
      state = _apply(
        state,
        state.politicalState.copyWith(
          claims: state.politicalState.claims
              .map(
                (c) => c.id == claim.id
                    ? c.copyWith(stage: ClaimStage.contested)
                    : c,
              )
              .toList(),
          events: [...state.politicalState.events, events.last],
        ),
      );
    } else {
      state = loseLegitimacy(
        state: state,
        playerId: challengerId,
        amount: 5,
        source: LegitimacyLossSource.failedCommitment,
        turn: turn,
        description:
            '${_displayName(state, challengerId)} failed to '
            'challenge ${_displayName(state, claim.claimantId)}'
            '\'s claim.',
      );
      events.add(
        PoliticalEvent(
          turn: turn,
          type: PoliticalEventType.claimChallenged,
          playerA: challengerId,
          playerB: claim.claimantId,
          claimId: claim.id,
          description:
              '${_displayName(state, claim.claimantId)} repelled the challenge '
              'from ${_displayName(state, challengerId)}.',
        ),
      );
      state = _apply(
        state,
        state.politicalState.copyWith(
          claims: state.politicalState.claims
              .map(
                (c) => c.id == claim.id
                    ? c.copyWith(
                        stage: ClaimStage.contested,
                        lastContestedTurn: turn,
                      )
                    : c,
              )
              .toList(),
          events: [...state.politicalState.events, events.last],
        ),
      );
    }
    return state;
  }

  /// Pledges [supporterId]'s support to [claimId].
  ///
  /// Requirements:
  /// - [supporterId] has legitimacy >= 25.
  /// - The claim exists and is active.
  /// - [supporterId] is not the claimant.
  /// - Costs 5 Influence.
  static GameState supportClaimant({
    required GameState state,
    required String supporterId,
    required String claimId,
    required int turn,
  }) {
    _requireProfile(state, supporterId);
    final political = state.politicalState;
    final claim = political.claims.firstWhere(
      (c) => c.id == claimId,
      orElse: () => throw PoliticalException(
        PoliticalError.unknownClaim,
        'Claim "$claimId" does not exist.',
      ),
    );
    if (!claim.isActive) {
      throw PoliticalException(
        PoliticalError.claimNotActive,
        'Claim "$claimId" is not active.',
      );
    }
    if (claim.claimantId == supporterId) {
      throw PoliticalException(
        PoliticalError.cannotChallengeSelf,
        'A claimant cannot support their own claim this way.',
      );
    }
    final supporter = political.profileOf(supporterId)!;
    if (supporter.legitimacy.value < 25) {
      throw PoliticalException(
        PoliticalError.insufficientLegitimacy,
        'Supporting a claim requires recognized legitimacy (at least 25).',
      );
    }
    state = _spendInfluence(state, supporterId, 5, 'supporting a claimant');

    final supported = claim.copyWith(
      supporters: {...claim.supporters, supporterId},
    );
    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.claimSupported,
      playerA: supporterId,
      claimId: claim.id,
      description:
          '${_displayName(state, supporterId)} pledged support to '
          '${_displayName(state, claim.claimantId)}'
          '\'s claim.',
    );
    return _apply(
      state,
      political.copyWith(
        claims: political.claims
            .map((c) => c.id == claim.id ? supported : c)
            .toList(),
        events: [...political.events, event],
      ),
    );
  }

  /// Withdraws [playerId]'s active claim.
  ///
  /// No cost. The claim becomes [ClaimStage.withdrawn] and a small legitimacy
  /// penalty applies for abandoning a pursued claim.
  static GameState withdrawClaim({
    required GameState state,
    required String playerId,
    required int turn,
  }) {
    _requireProfile(state, playerId);
    final political = state.politicalState;
    final claim = political.activeClaimFor(playerId);
    if (claim == null) {
      throw PoliticalException(
        PoliticalError.claimNotActive,
        '$playerId has no active claim to withdraw.',
      );
    }
    final withdrawn = claim.copyWith(
      stage: ClaimStage.withdrawn,
      withdrawnTurn: turn,
    );
    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.claimWithdrawn,
      playerA: playerId,
      claimId: claim.id,
      description:
          '${_displayName(state, playerId)} withdrew their claim to the Crown.',
    );
    final afterWithdrawal = _apply(
      state,
      political.copyWith(
        claims: political.claims
            .map((c) => c.id == claim.id ? withdrawn : c)
            .toList(),
        events: [...political.events, event],
      ),
    );
    return loseLegitimacy(
      state: afterWithdrawal,
      playerId: playerId,
      amount: 2,
      source: LegitimacyLossSource.failedCommitment,
      turn: turn,
      description:
          '${_displayName(state, playerId)} lost recognition for '
          'withdrawing their claim.',
    );
  }

  /// Negotiates a negotiated settlement resolving [claimId], yielding to
  /// [otherClaimantId].
  ///
  /// Both claims become settled; the yielding claimant loses legitimacy, the
  /// receiving claimant gains legitimacy.
  static GameState negotiateSettlement({
    required GameState state,
    required String playerId,
    required String claimId,
    required String otherClaimantId,
    required int turn,
  }) {
    _requireProfile(state, playerId);
    final political = state.politicalState;
    final claim = political.claims.firstWhere(
      (c) => c.id == claimId,
      orElse: () => throw PoliticalException(
        PoliticalError.unknownClaim,
        'Claim "$claimId" does not exist.',
      ),
    );
    if (!claim.isActive) {
      throw PoliticalException(
        PoliticalError.claimNotActive,
        'Claim "$claimId" is not active.',
      );
    }
    if (claim.claimantId != playerId) {
      throw PoliticalException(
        PoliticalError.claimNotYours,
        'Only the claimant may settle their own claim.',
      );
    }
    final otherClaim = political.activeClaimFor(otherClaimantId);
    if (otherClaim == null) {
      throw PoliticalException(
        PoliticalError.unknownClaim,
        '$otherClaimantId has no active claim to settle against.',
      );
    }

    GameState next = state;
    PoliticalState politicalNext = political;
    final events = <PoliticalEvent>[];

    next = loseLegitimacy(
      state: next,
      playerId: playerId,
      amount: 5,
      source: LegitimacyLossSource.failedCommitment,
      turn: turn,
      description:
          '${_displayName(state, playerId)} yielded their claim to '
          '${_displayName(state, otherClaimantId)}.',
    );
    politicalNext = next.politicalState;

    next = gainLegitimacy(
      state: next,
      playerId: otherClaimantId,
      amount: 5,
      source: LegitimacyGainSource.politicalNegotiation,
      turn: turn,
      description:
          '${_displayName(state, otherClaimantId)} received a '
          'yielded claim through a negotiated settlement.',
    );
    politicalNext = next.politicalState;

    final settledYielding = claim.copyWith(
      stage: ClaimStage.settled,
      settledBy: otherClaimantId,
    );
    final settledOther = otherClaim.copyWith(stage: ClaimStage.settled);
    events.add(
      PoliticalEvent(
        turn: turn,
        type: PoliticalEventType.claimSettled,
        playerA: playerId,
        playerB: otherClaimantId,
        claimId: claim.id,
        description:
            '${_displayName(state, playerId)} settled with '
            '${_displayName(state, otherClaimantId)}; both claims resolved.',
      ),
    );
    politicalNext = politicalNext.copyWith(
      claims: politicalNext.claims.map((c) {
        if (c.id == claim.id) return settledYielding;
        if (c.id == otherClaim.id) return settledOther;
        return c;
      }).toList(),
      events: [...politicalNext.events, ...events],
    );
    return _apply(next, politicalNext);
  }

  // =========================================================================
  // Council / estates
  // =========================================================================

  /// Negotiates with [estateId] on behalf of [playerId], offering [concession].
  ///
  /// Effects are deterministic: the estate's satisfaction moves toward the
  /// concession's favor, and if satisfaction rises above the support minimum,
  /// the estate records support for [playerId]'s active claim. Costs 5
  /// Influence.
  static GameState negotiateWithEstate({
    required GameState state,
    required String playerId,
    required EstateId estateId,
    required String concession,
    required int turn,
  }) {
    _requireProfile(state, playerId);
    final political = state.politicalState;
    final profile = political.profileOf(playerId)!;
    if (profile.legitimacy.value < 25) {
      throw PoliticalException(
        PoliticalError.insufficientLegitimacy,
        'Negotiating with an estate requires recognized legitimacy (at least 25).',
      );
    }
    state = _spendInfluence(state, playerId, 5, 'negotiating with an estate');

    final council = state.politicalState.council;
    final estate = council.estate(estateId);
    if (estate.satisfaction < estateMinSatisfactionForSupport - 10) {
      throw PoliticalException(
        PoliticalError.estateNotSatisfied,
        '${estateDisplayName(estateId)} is too aggrieved to negotiate.',
      );
    }

    final improvedSatisfaction = (estate.satisfaction + 10).clamp(0, 100);
    final supportMap = Map<String, int>.of(estate.support);
    final activeClaim = state.politicalState.activeClaimFor(playerId);
    if (activeClaim != null &&
        improvedSatisfaction >= estateMinSatisfactionForSupport) {
      supportMap[playerId] = (estate.supportFor(playerId) + 15).clamp(0, 100);
    }

    final updatedEstate = estate.copyWith(
      satisfaction: improvedSatisfaction,
      support: Map.unmodifiable(supportMap),
    );
    final updatedCouncil = council.copyWith(
      estates: council.estates.map((e) {
        if (e.id == estateId) return updatedEstate;
        return e;
      }).toList(),
    );

    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.estateNegotiated,
      playerA: playerId,
      estateId: estateId,
      description:
          '${_displayName(state, playerId)} negotiated with '
          '${estateDisplayName(estateId)} ($concession).',
    );

    return _apply(
      state,
      state.politicalState.copyWith(
        council: updatedCouncil,
        events: [...state.politicalState.events, event],
      ),
    );
  }

  /// Grants diplomatic recognition of [targetPlayerId] by [playerId].
  ///
  /// Recognition is a one-time, per-pair acknowledgement that raises the
  /// recognized ruler's legitimacy. Costs 5 Influence. Cannot recognize
  /// oneself or recognize the same ruler twice.
  static GameState grantRecognition({
    required GameState state,
    required String playerId,
    required String targetPlayerId,
    required int turn,
  }) {
    _requireProfile(state, playerId);
    _requireProfile(state, targetPlayerId);
    if (playerId == targetPlayerId) {
      throw PoliticalException(
        PoliticalError.cannotRecognizeSelf,
        'A ruler cannot grant recognition to themself.',
      );
    }
    final political = state.politicalState;
    final target = political.profileOf(targetPlayerId)!;
    if (target.recognizedBy.contains(playerId)) {
      throw PoliticalException(
        PoliticalError.alreadyRecognized,
        '$playerId has already recognized $targetPlayerId.',
      );
    }
    state = _spendInfluence(state, playerId, 5, 'granting recognition');

    final updatedTarget = target.copyWith(
      recognizedBy: {...target.recognizedBy, playerId},
    );
    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.recognitionGranted,
      playerA: playerId,
      playerB: targetPlayerId,
      description:
          '${_displayName(state, playerId)} recognized '
          '${_displayName(state, targetPlayerId)} as a claimant.',
    );

    GameState next = _apply(
      state,
      political.copyWith(
        profiles: Map.unmodifiable({
          ...political.profiles,
          targetPlayerId: updatedTarget,
        }),
        events: [...political.events, event],
      ),
    );
    return gainLegitimacy(
      state: next,
      playerId: targetPlayerId,
      amount: 5,
      source: LegitimacyGainSource.diplomaticRecognition,
      turn: turn,
      description: '${_displayName(state, playerId)} granted recognition.',
    );
  }

  // =========================================================================
  // Political proposals
  // =========================================================================

  /// Creates a political proposal from [proposerId] to [receiverId].
  ///
  /// Proposals cost 5 Influence and expire at [expirationTurn] when set.
  /// A duplicate pending proposal of the same type between the same pair is
  /// rejected.
  static GameState createProposal({
    required GameState state,
    required String proposerId,
    required String receiverId,
    required PoliticalProposalType type,
    required PoliticalProposalTerms terms,
    required int createdTurn,
    int? expirationTurn,
  }) {
    _requireProfile(state, proposerId);
    _requireProfile(state, receiverId);
    if (proposerId == receiverId) {
      throw PoliticalException(
        PoliticalError.invalidTerms,
        'A political proposal cannot be made to oneself.',
      );
    }
    _validateProposalTerms(type, terms, proposerId, receiverId);
    state = _spendInfluence(state, proposerId, 5, 'creating a proposal');

    final political = state.politicalState;
    final existing = political.pendingProposals.where((p) {
      return p.proposerId == proposerId &&
          p.receiverId == receiverId &&
          p.type == type &&
          p.isPending;
    });
    if (existing.isNotEmpty) {
      throw PoliticalException(
        PoliticalError.invalidTerms,
        'A pending ${_proposalTypeName(type)} proposal already exists '
        'between these parties.',
      );
    }

    final proposal = PoliticalProposal(
      id: 'proposal_${political.proposals.length}',
      proposerId: proposerId,
      receiverId: receiverId,
      type: type,
      terms: terms,
      status: PoliticalProposalStatus.pending,
      createdTurn: createdTurn,
      expirationTurn: expirationTurn,
    );
    final event = PoliticalEvent(
      turn: createdTurn,
      type: PoliticalEventType.proposalCreated,
      playerA: proposerId,
      playerB: receiverId,
      proposalId: proposal.id,
      description:
          '${_displayName(state, proposerId)} proposed a '
          '${_proposalTypeName(type)} to ${_displayName(state, receiverId)}.',
    );
    return _apply(
      state,
      political.copyWith(
        proposals: [...political.proposals, proposal],
        events: [...political.events, event],
      ),
    );
  }

  /// Accepts [proposalId] on behalf of [playerId], who must be the receiver.
  static GameState acceptProposal({
    required GameState state,
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    _requireProfile(state, playerId);
    final political = state.politicalState;
    final proposal = political.proposals.firstWhere(
      (p) => p.id == proposalId,
      orElse: () => throw PoliticalException(
        PoliticalError.unknownProposal,
        'Proposal "$proposalId" does not exist.',
      ),
    );
    if (proposal.receiverId != playerId) {
      throw PoliticalException(
        PoliticalError.notReceiver,
        'Only ${_displayName(state, proposal.receiverId)} may accept this '
        'proposal.',
      );
    }
    if (proposal.status != PoliticalProposalStatus.pending) {
      throw PoliticalException(
        PoliticalError.proposalNotPending,
        'This proposal is already ${proposal.status.name}.',
      );
    }
    if (proposal.isExpiredAt(currentTurn)) {
      throw PoliticalException(
        PoliticalError.proposalExpired,
        'This proposal expired on turn ${proposal.expirationTurn}.',
      );
    }

    GameState next = _applyProposalTerms(
      state,
      proposal,
      playerId,
      currentTurn,
    );
    PoliticalState politicalNext = next.politicalState;

    final accepted = proposal.copyWith(
      status: PoliticalProposalStatus.accepted,
      acceptedTurn: currentTurn,
    );
    final event = PoliticalEvent(
      turn: currentTurn,
      type: PoliticalEventType.proposalAccepted,
      playerA: proposal.proposerId,
      playerB: playerId,
      proposalId: proposal.id,
      description:
          '${_displayName(state, playerId)} accepted the '
          '${_proposalTypeName(proposal.type)} from '
          '${_displayName(state, proposal.proposerId)}.',
    );
    politicalNext = politicalNext.copyWith(
      proposals: politicalNext.proposals
          .map((p) => p.id == proposal.id ? accepted : p)
          .toList(),
      events: [...politicalNext.events, event],
    );
    return _apply(next, politicalNext);
  }

  /// Rejects [proposalId] on behalf of [playerId], who must be the receiver.
  static GameState rejectProposal({
    required GameState state,
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    _requireProfile(state, playerId);
    final political = state.politicalState;
    final proposal = political.proposals.firstWhere(
      (p) => p.id == proposalId,
      orElse: () => throw PoliticalException(
        PoliticalError.unknownProposal,
        'Proposal "$proposalId" does not exist.',
      ),
    );
    if (proposal.receiverId != playerId) {
      throw PoliticalException(
        PoliticalError.notReceiver,
        'Only ${_displayName(state, proposal.receiverId)} may reject this '
        'proposal.',
      );
    }
    if (proposal.status != PoliticalProposalStatus.pending) {
      throw PoliticalException(
        PoliticalError.proposalNotPending,
        'This proposal is already ${proposal.status.name}.',
      );
    }

    final rejected = proposal.copyWith(
      status: PoliticalProposalStatus.rejected,
    );
    final event = PoliticalEvent(
      turn: currentTurn,
      type: PoliticalEventType.proposalRejected,
      playerA: proposal.proposerId,
      playerB: playerId,
      proposalId: proposal.id,
      description:
          '${_displayName(state, playerId)} rejected the '
          '${_proposalTypeName(proposal.type)} from '
          '${_displayName(state, proposal.proposerId)}.',
    );
    return _apply(
      state,
      political.copyWith(
        proposals: political.proposals
            .map((p) => p.id == proposal.id ? rejected : p)
            .toList(),
        events: [...political.events, event],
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
    _requireProfile(state, playerId);
    final political = state.politicalState;
    final proposal = political.proposals.firstWhere(
      (p) => p.id == proposalId,
      orElse: () => throw PoliticalException(
        PoliticalError.unknownProposal,
        'Proposal "$proposalId" does not exist.',
      ),
    );
    if (proposal.proposerId != playerId) {
      throw PoliticalException(
        PoliticalError.notProposer,
        'Only ${_displayName(state, proposal.proposerId)} may withdraw this '
        'proposal.',
      );
    }
    if (proposal.status != PoliticalProposalStatus.pending) {
      throw PoliticalException(
        PoliticalError.proposalNotPending,
        'This proposal is already ${proposal.status.name}.',
      );
    }

    GameState next = loseLegitimacy(
      state: state,
      playerId: playerId,
      amount: 2,
      source: LegitimacyLossSource.failedCommitment,
      turn: currentTurn,
      description:
          '${_displayName(state, playerId)} withdrew a proposal, '
          'losing a little recognition.',
    );
    final politicalNext = next.politicalState;

    final withdrawn = proposal.copyWith(
      status: PoliticalProposalStatus.withdrawn,
    );
    final event = PoliticalEvent(
      turn: currentTurn,
      type: PoliticalEventType.proposalWithdrawn,
      playerA: proposal.proposerId,
      playerB: proposal.receiverId,
      proposalId: proposal.id,
      description:
          '${_displayName(state, playerId)} withdrew the '
          '${_proposalTypeName(proposal.type)} proposal sent to '
          '${_displayName(state, proposal.receiverId)}.',
    );
    return _apply(
      next,
      politicalNext.copyWith(
        proposals: politicalNext.proposals
            .map((p) => p.id == proposal.id ? withdrawn : p)
            .toList(),
        events: [...politicalNext.events, event],
      ),
    );
  }

  /// Expires every pending proposal whose [expirationTurn] has passed.
  static PoliticalResolution resolveRound({
    required GameState state,
    required int currentTurn,
  }) {
    var political = state.politicalState;
    final events = <PoliticalEvent>[];

    for (final proposal in [...political.pendingProposals]) {
      if (proposal.isExpiredAt(currentTurn)) {
        final expired = proposal.copyWith(
          status: PoliticalProposalStatus.expired,
        );
        political = political.copyWith(
          proposals: political.proposals
              .map((p) => p.id == proposal.id ? expired : p)
              .toList(),
          events: [
            ...political.events,
            PoliticalEvent(
              turn: currentTurn,
              type: PoliticalEventType.proposalExpired,
              playerA: proposal.proposerId,
              playerB: proposal.receiverId,
              proposalId: proposal.id,
              description:
                  'The ${_proposalTypeName(proposal.type)} proposal from '
                  '${_displayName(state, proposal.proposerId)} to '
                  '${_displayName(state, proposal.receiverId)} expired.',
            ),
          ],
        );
        events.add(
          PoliticalEvent(
            turn: currentTurn,
            type: PoliticalEventType.proposalExpired,
            playerA: proposal.proposerId,
            playerB: proposal.receiverId,
            proposalId: proposal.id,
            description:
                'The ${_proposalTypeName(proposal.type)} proposal from '
                '${_displayName(state, proposal.proposerId)} to '
                '${_displayName(state, proposal.receiverId)} expired.',
          ),
        );
      }
    }

    final updatedState = _apply(state, political);
    return PoliticalResolution(state: updatedState, events: events);
  }

  // =========================================================================
  // Restoration of the Crown
  // =========================================================================

  /// Begins the Restoration of the Crown for [playerId].
  ///
  /// Requirements:
  /// - [playerId] has an active claim.
  /// - [playerId] legitimacy qualifies for restoration (>= 75).
  /// - No restoration is already completed.
  static GameState beginRestoration({
    required GameState state,
    required String playerId,
    required int turn,
  }) {
    _requireProfile(state, playerId);
    final political = state.politicalState;
    if (political.restorationCompleted) {
      throw PoliticalException(
        PoliticalError.restorationAlreadyCompleted,
        'The Crown has already been restored in this game.',
      );
    }
    final claim = political.activeClaimFor(playerId);
    if (claim == null) {
      throw PoliticalException(
        PoliticalError.claimNotActive,
        '$playerId has no active claim to restore from.',
      );
    }
    final profile = political.profileOf(playerId)!;
    if (!profile.legitimacy.qualifiesForRestoration) {
      throw PoliticalException(
        PoliticalError.insufficientLegitimacy,
        'Restoration requires legitimacy of at least '
        '${Legitimacy.max * 3 ~/ 4}.',
      );
    }

    final restoration = Restoration(
      claimantId: playerId,
      stage: RestorationStage.claimEstablished,
      conditions: defaultRestorationConditions,
      estatesEndorsing: {},
      recognizers: {},
      keyRegionsSecured: {},
      objectivesCompleted: {'claim_established'},
      beganTurn: turn,
    );
    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.restorationBegan,
      playerA: playerId,
      claimId: claim.id,
      description:
          '${_displayName(state, playerId)} began the Restoration of the Crown.',
    );
    return _apply(
      state,
      political.copyWith(
        restoration: restoration,
        events: [...political.events, event],
      ),
    );
  }

  /// Records that [estateId] endorses [playerId]'s restoration.
  static GameState endorseRestoration({
    required GameState state,
    required String playerId,
    required EstateId estateId,
    required int turn,
  }) {
    _requireProfile(state, playerId);
    final political = state.politicalState;
    final restoration = political.restoration;
    if (restoration == null || restoration.completed) {
      throw PoliticalException(
        PoliticalError.restorationNotBegun,
        'No restoration is underway for this game.',
      );
    }
    if (restoration.claimantId != playerId) {
      throw PoliticalException(
        PoliticalError.coronationNotClaimant,
        'Only the restoration claimant may advance it.',
      );
    }

    final council = political.council;
    final support = council.supportFor(playerId, state.round);
    final estate = council.estate(estateId);
    if (support.supportFrom(estateId) < estateMinSatisfactionForSupport) {
      throw PoliticalException(
        PoliticalError.estateNotSatisfied,
        '${estateDisplayName(estateId)} does not yet support this restoration.',
      );
    }

    final updated = restoration.copyWith(
      estatesEndorsing: {...restoration.estatesEndorsing, estateId.name},
      stage: RestorationStage.councilEndorsed,
    );
    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.restorationAdvanced,
      playerA: playerId,
      estateId: estateId,
      description:
          '${estateDisplayName(estateId)} endorsed the restoration of '
          '${_displayName(state, playerId)}.',
    );
    return _apply(
      state,
      political.copyWith(
        restoration: updated,
        events: [...political.events, event],
      ),
    );
  }

  /// Records that [recognizerId] recognizes [playerId]'s restoration.
  static GameState recognizeRestoration({
    required GameState state,
    required String playerId,
    required String recognizerId,
    required int turn,
  }) {
    _requireProfile(state, playerId);
    _requireProfile(state, recognizerId);
    final political = state.politicalState;
    final restoration = political.restoration;
    if (restoration == null || restoration.completed) {
      throw PoliticalException(
        PoliticalError.restorationNotBegun,
        'No restoration is underway for this game.',
      );
    }
    if (restoration.claimantId != playerId) {
      throw PoliticalException(
        PoliticalError.coronationNotClaimant,
        'Only the restoration claimant may advance it.',
      );
    }
    if (recognizerId == playerId) {
      throw PoliticalException(
        PoliticalError.cannotRecognizeSelf,
        'A ruler cannot recognize their own restoration.',
      );
    }
    if (restoration.recognizers.contains(recognizerId)) {
      throw PoliticalException(
        PoliticalError.alreadyRecognized,
        '$recognizerId has already recognized this restoration.',
      );
    }

    final updated = restoration.copyWith(
      recognizers: {...restoration.recognizers, recognizerId},
      stage: RestorationStage.recognized,
    );
    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.recognitionGranted,
      playerA: recognizerId,
      playerB: playerId,
      description:
          '${_displayName(state, recognizerId)} recognized the restoration of '
          '${_displayName(state, playerId)}.',
    );
    return _apply(
      state,
      political.copyWith(
        restoration: updated,
        events: [...political.events, event],
      ),
    );
  }

  /// Records that [playerId] secures [regionId] for the restoration.
  static GameState secureKeyRegion({
    required GameState state,
    required String playerId,
    required RegionId regionId,
    required int turn,
  }) {
    _requireProfile(state, playerId);
    final political = state.politicalState;
    final restoration = political.restoration;
    if (restoration == null || restoration.completed) {
      throw PoliticalException(
        PoliticalError.restorationNotBegun,
        'No restoration is underway for this game.',
      );
    }
    if (restoration.claimantId != playerId) {
      throw PoliticalException(
        PoliticalError.coronationNotClaimant,
        'Only the restoration claimant may advance it.',
      );
    }
    final territory = state.territoryOf(regionId);
    if (territory.ownerId != playerId) {
      throw PoliticalException(
        PoliticalError.restorationConditionsNotMet,
        '${_displayName(state, playerId)} does not control ${_regionName(regionId)}.',
      );
    }

    final updated = restoration.copyWith(
      keyRegionsSecured: {
        ...restoration.keyRegionsSecured,
        _keyRegionName(regionId),
      },
      stage: RestorationStage.keyRegionsSecured,
    );
    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.restorationAdvanced,
      playerA: playerId,
      description:
          '${_displayName(state, playerId)} secured ${_regionName(regionId)} '
          'for the restoration.',
    );
    return _apply(
      state,
      political.copyWith(
        restoration: updated,
        events: [...political.events, event],
      ),
    );
  }

  /// Records completion of a political [objectiveId] for [playerId].
  static GameState completeObjective({
    required GameState state,
    required String playerId,
    required String objectiveId,
    required int turn,
  }) {
    _requireProfile(state, playerId);
    final political = state.politicalState;
    final restoration = political.restoration;
    if (restoration == null || restoration.completed) {
      throw PoliticalException(
        PoliticalError.restorationNotBegun,
        'No restoration is underway for this game.',
      );
    }
    if (restoration.claimantId != playerId) {
      throw PoliticalException(
        PoliticalError.coronationNotClaimant,
        'Only the restoration claimant may advance it.',
      );
    }
    if (restoration.objectivesCompleted.contains(objectiveId)) {
      throw PoliticalException(
        PoliticalError.invalidTerms,
        'Objective "$objectiveId" is already completed.',
      );
    }

    final updated = restoration.copyWith(
      objectivesCompleted: {...restoration.objectivesCompleted, objectiveId},
    );
    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.restorationAdvanced,
      playerA: playerId,
      description:
          '${_displayName(state, playerId)} completed the political objective '
          '$objectiveId.',
    );
    return _apply(
      state,
      political.copyWith(
        restoration: updated,
        events: [...political.events, event],
      ),
    );
  }

  /// Validates and completes the coronation of [playerId].
  ///
  /// Requirements (all explicit and deterministic):
  /// - A restoration is underway and not yet completed.
  /// - [playerId] is the restoration claimant.
  /// - Legitimacy >= 75.
  /// - Council endorsement (weighted support >= threshold).
  /// - Recognition from enough other rulers.
  /// - Key regions secured.
  /// - Political objectives completed.
  static GameState crownRestored({
    required GameState state,
    required String playerId,
    required int turn,
  }) {
    _requireProfile(state, playerId);
    final political = state.politicalState;
    final restoration = political.restoration;
    if (restoration == null || restoration.completed) {
      throw PoliticalException(
        PoliticalError.restorationNotBegun,
        'No restoration is underway for this game.',
      );
    }
    if (restoration.claimantId != playerId) {
      throw PoliticalException(
        PoliticalError.coronationNotClaimant,
        'Only the restoration claimant may be crowned.',
      );
    }

    final profile = political.profileOf(playerId)!;
    if (!profile.legitimacy.qualifiesForRestoration) {
      throw PoliticalException(
        PoliticalError.insufficientLegitimacy,
        'Coronation requires legitimacy of at least '
        '${Legitimacy.max * 3 ~/ 4}.',
      );
    }

    final support = political.council.supportFor(playerId, state.round);
    if (!support.endorsed) {
      throw PoliticalException(
        PoliticalError.restorationConditionsNotMet,
        'The Council of Aetherion does not endorse this restoration '
        '(weighted support ${support.weightedSupport}/100, '
        'threshold $councilEndorsementThreshold).',
      );
    }

    if (!restoration.conditionsMet) {
      throw PoliticalException(
        PoliticalError.restorationConditionsNotMet,
        'Not all restoration conditions are met: recognizers '
        '${restoration.recognizers.length}/${restoration.conditions.recognitionsRequired}, '
        'key regions ${restoration.keyRegionsSecured.length}/${restoration.conditions.keyRegionsRequired}, '
        'objectives ${restoration.objectivesCompleted.length}/${restoration.conditions.politicalObjectivesRequired}.',
      );
    }

    final completed = restoration.copyWith(
      stage: RestorationStage.completed,
      completedTurn: turn,
      restoredRulerId: playerId,
    );
    final event = PoliticalEvent(
      turn: turn,
      type: PoliticalEventType.restorationCompleted,
      playerA: playerId,
      description:
          'The Crown is restored: ${_displayName(state, playerId)} is crowned '
          'ruler of Aetherion.',
    );
    return _apply(
      state,
      political.copyWith(
        restoration: completed,
        events: [...political.events, event],
      ),
    );
  }

  // =========================================================================
  // Assessments (non-throwing previews)
  // =========================================================================

  /// Whether [establishClaim] would succeed, without applying it.
  static bool assessEstablishClaim({
    required GameState state,
    required String playerId,
    required ClaimType claimType,
  }) {
    try {
      _requireProfile(state, playerId);
      final political = state.politicalState;
      final profile = political.profileOf(playerId)!;
      if (profile.legitimacy.value < 25) return false;
      if (political.activeClaimFor(playerId) != null) return false;
      final cost = ResourceInventory.fromMap(
        {for (final type in ResourceType.values) type: 0}
          ..[ResourceType.influence] = 10,
      );
      return state.playerById(playerId)!.resources.canAfford(cost);
    } on PoliticalException {
      return false;
    }
  }

  /// Whether [crownRestored] would succeed, without applying it.
  static bool assessCoronation({
    required GameState state,
    required String playerId,
  }) {
    try {
      _requireProfile(state, playerId);
      final political = state.politicalState;
      final restoration = political.restoration;
      if (restoration == null || restoration.completed) return false;
      if (restoration.claimantId != playerId) return false;
      final profile = political.profileOf(playerId)!;
      if (!profile.legitimacy.qualifiesForRestoration) return false;
      final support = political.council.supportFor(playerId, state.round);
      if (!support.endorsed) return false;
      return restoration.conditionsMet;
    } on PoliticalException {
      return false;
    }
  }

  // =========================================================================
  // Internals
  // =========================================================================

  static GameState _apply(GameState state, PoliticalState political) =>
      state.copyWith(politicalState: political);

  static PoliticalProfile _requireProfile(GameState state, String playerId) {
    final profile = state.politicalState.profileOf(playerId);
    if (profile == null) {
      throw PoliticalException(
        PoliticalError.unknownPlayer,
        'Unknown player "$playerId".',
      );
    }
    return profile;
  }

  /// Deducts [amount] Influence from [playerId] and returns the updated state.
  /// Throws [PoliticalException] when unaffordable.
  static GameState _spendInfluence(
    GameState state,
    String playerId,
    int amount,
    String purpose,
  ) {
    final player = state.playerById(playerId);
    if (player == null) {
      throw PoliticalException(
        PoliticalError.unknownPlayer,
        'Unknown player "$playerId".',
      );
    }
    final cost = ResourceInventory.fromMap(
      {for (final type in ResourceType.values) type: 0}
        ..[ResourceType.influence] = amount,
    );
    if (!player.resources.canAfford(cost)) {
      throw PoliticalException(
        PoliticalError.insufficientInfluence,
        '${_displayName(state, playerId)} cannot afford the $amount Influence '
        'required to $purpose.',
      );
    }
    final updatedPlayer = player.copyWith(
      resources: player.resources.subtract(cost),
    );
    final updatedPlayers = state.players.map((p) {
      if (p.id == playerId) return updatedPlayer;
      return p;
    }).toList();
    return state.copyWith(players: List.unmodifiable(updatedPlayers));
  }

  static ClaimRequirements _defaultRequirements(ClaimType type) {
    switch (type) {
      case ClaimType.dynastic:
        return const ClaimRequirements(
          minimumLegitimacy: 25,
          requiredEstates: 2,
          requiredRecognitions: 1,
          requiredKeyRegions: 1,
          minimumStrength: 20,
        );
      case ClaimType.politicalRecognition:
        return const ClaimRequirements(
          minimumLegitimacy: 30,
          requiredEstates: 1,
          requiredRecognitions: 2,
          requiredKeyRegions: 1,
          minimumStrength: 20,
        );
      case ClaimType.regionalSupport:
        return const ClaimRequirements(
          minimumLegitimacy: 25,
          requiredEstates: 2,
          requiredRecognitions: 1,
          requiredKeyRegions: 2,
          minimumStrength: 20,
        );
      case ClaimType.councilEndorsement:
        return const ClaimRequirements(
          minimumLegitimacy: 35,
          requiredEstates: 3,
          requiredRecognitions: 1,
          requiredKeyRegions: 1,
          minimumStrength: 25,
        );
      case ClaimType.majorAchievement:
        return const ClaimRequirements(
          minimumLegitimacy: 30,
          requiredEstates: 2,
          requiredRecognitions: 2,
          requiredKeyRegions: 2,
          minimumStrength: 25,
        );
    }
  }

  static void _validateProposalTerms(
    PoliticalProposalType type,
    PoliticalProposalTerms terms,
    String proposerId,
    String receiverId,
  ) {
    if (terms.type != type) {
      throw PoliticalException(
        PoliticalError.invalidTerms,
        'Terms do not match the proposal type.',
      );
    }
    switch (type) {
      case PoliticalProposalType.recognition:
        final t = terms as RecognitionTerms;
        if (t.targetPlayerId != receiverId) {
          throw PoliticalException(
            PoliticalError.invalidTerms,
            'Recognition target must be the receiver.',
          );
        }
        if (t.influenceOffered < 1) {
          throw PoliticalException(
            PoliticalError.invalidTerms,
            'Recognition must offer at least one Influence.',
          );
        }
      case PoliticalProposalType.councilSupport:
        final t = terms as CouncilSupportTerms;
        if (t.claimantId != proposerId) {
          throw PoliticalException(
            PoliticalError.invalidTerms,
            'Council support must be for the proposer\'s claim.',
          );
        }
        if (t.concession.trim().isEmpty) {
          throw PoliticalException(
            PoliticalError.invalidTerms,
            'A concession must be specified.',
          );
        }
      case PoliticalProposalType.concession:
        final t = terms as ConcessionTerms;
        if (t.targetPlayerId != receiverId) {
          throw PoliticalException(
            PoliticalError.invalidTerms,
            'Concession target must be the receiver.',
          );
        }
        if (t.influenceGranted < 1) {
          throw PoliticalException(
            PoliticalError.invalidTerms,
            'A concession must grant at least one Influence.',
          );
        }
        if (t.commitment.trim().isEmpty) {
          throw PoliticalException(
            PoliticalError.invalidTerms,
            'A commitment must be specified.',
          );
        }
      case PoliticalProposalType.successionAgreement:
        final t = terms as SuccessionAgreementTerms;
        if (t.otherClaimantId != receiverId) {
          throw PoliticalException(
            PoliticalError.invalidTerms,
            'Succession agreement partner must be the receiver.',
          );
        }
        if (t.supportingClaimantId == t.yieldingClaimantId) {
          throw PoliticalException(
            PoliticalError.invalidTerms,
            'Supporting and yielding claimants must differ.',
          );
        }
        if (t.terms.trim().isEmpty) {
          throw PoliticalException(
            PoliticalError.invalidTerms,
            'Succession terms must be specified.',
          );
        }
      case PoliticalProposalType.constitutionalSettlement:
        final t = terms as ConstitutionalSettlementTerms;
        if (t.settlement.trim().isEmpty) {
          throw PoliticalException(
            PoliticalError.invalidTerms,
            'A constitutional settlement must be specified.',
          );
        }
      case PoliticalProposalType.coronation:
        if (terms is! CoronationTerms) {
          throw PoliticalException(
            PoliticalError.invalidTerms,
            'Coronation requires coronation terms.',
          );
        }
    }
  }

  static GameState _applyProposalTerms(
    GameState state,
    PoliticalProposal proposal,
    String receiverId,
    int currentTurn,
  ) {
    switch (proposal.type) {
      case PoliticalProposalType.recognition:
        final t = proposal.terms as RecognitionTerms;
        return grantRecognition(
          state: state,
          playerId: receiverId,
          targetPlayerId: t.targetPlayerId,
          turn: currentTurn,
        );
      case PoliticalProposalType.concession:
        final t = proposal.terms as ConcessionTerms;
        return _grantInfluence(
          state: state,
          playerId: proposal.proposerId,
          targetPlayerId: t.targetPlayerId,
          amount: t.influenceGranted,
          turn: currentTurn,
        );
      case PoliticalProposalType.councilSupport:
        return state;
      case PoliticalProposalType.successionAgreement:
        return state;
      case PoliticalProposalType.constitutionalSettlement:
        return state;
      case PoliticalProposalType.coronation:
        return state;
    }
  }

  static GameState _grantInfluence({
    required GameState state,
    required String playerId,
    required String targetPlayerId,
    required int amount,
    required int turn,
  }) {
    final payer = state.playerById(playerId);
    final recipient = state.playerById(targetPlayerId);
    if (payer == null || recipient == null) return state;
    final cost = ResourceInventory.fromMap(
      {for (final type in ResourceType.values) type: 0}
        ..[ResourceType.influence] = amount,
    );
    if (!payer.resources.canAfford(cost)) return state;
    final updatedPayer = payer.copyWith(
      resources: payer.resources.subtract(cost),
    );
    final updatedRecipient = recipient.copyWith(
      resources: recipient.resources.add(cost),
    );
    final updatedPlayers = state.players.map((p) {
      if (p.id == playerId) return updatedPayer;
      if (p.id == targetPlayerId) return updatedRecipient;
      return p;
    }).toList();
    return state.copyWith(players: List.unmodifiable(updatedPlayers));
  }

  static String _displayName(GameState state, String playerId) {
    final player = state.playerById(playerId);
    return player?.displayName ?? playerId;
  }

  static String _claimTypeName(ClaimType type) {
    switch (type) {
      case ClaimType.dynastic:
        return 'dynastic';
      case ClaimType.politicalRecognition:
        return 'political recognition';
      case ClaimType.regionalSupport:
        return 'regional support';
      case ClaimType.councilEndorsement:
        return 'council endorsement';
      case ClaimType.majorAchievement:
        return 'major achievement';
    }
  }

  static String _proposalTypeName(PoliticalProposalType type) {
    switch (type) {
      case PoliticalProposalType.recognition:
        return 'recognition';
      case PoliticalProposalType.councilSupport:
        return 'council support';
      case PoliticalProposalType.concession:
        return 'concession';
      case PoliticalProposalType.successionAgreement:
        return 'succession agreement';
      case PoliticalProposalType.constitutionalSettlement:
        return 'constitutional settlement';
      case PoliticalProposalType.coronation:
        return 'coronation';
    }
  }

  static String _gainSourceName(LegitimacyGainSource source) {
    switch (source) {
      case LegitimacyGainSource.diplomaticRecognition:
        return 'diplomatic recognition';
      case LegitimacyGainSource.alliance:
        return 'alliance';
      case LegitimacyGainSource.regionalSupport:
        return 'regional support';
      case LegitimacyGainSource.politicalNegotiation:
        return 'political negotiation';
      case LegitimacyGainSource.treatyHonored:
        return 'treaty honored';
      case LegitimacyGainSource.territoryControl:
        return 'territory control';
      case LegitimacyGainSource.politicalObjective:
        return 'political objective';
    }
  }

  static String _lossSourceName(LegitimacyLossSource source) {
    switch (source) {
      case LegitimacyLossSource.treatyBroken:
        return 'treaty broken';
      case LegitimacyLossSource.agreementViolated:
        return 'agreement violated';
      case LegitimacyLossSource.territoryLost:
        return 'territory lost';
      case LegitimacyLossSource.scandal:
        return 'scandal';
      case LegitimacyLossSource.failedCommitment:
        return 'failed commitment';
      case LegitimacyLossSource.aggressiveAction:
        return 'aggressive action';
    }
  }

  static String _regionName(RegionId regionId) => regionId.displayName;

  static String _keyRegionName(RegionId regionId) {
    switch (regionId) {
      case RegionId.imperialHeartlands:
        return 'Imperial Heartlands';
      case RegionId.northernBastion:
        return 'Northern Bastion';
      case RegionId.scholarsValley:
        return "Scholar's Valley";
      default:
        return regionId.displayName;
    }
  }
}
