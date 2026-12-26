import '../diplomacy/diplomacy_rules.dart';
import '../game/game_state.dart';
import '../game/player_state.dart';
import '../world/region.dart';
import 'council_of_aetherion.dart';
import 'crown_claim.dart';
import 'legitimacy.dart';
import 'political_proposal.dart';
import 'political_rules.dart';
import 'political_state.dart';
import '../game/game_state.dart';

/// Turn-aware command layer over the political rules.
///
/// Every state-changing political action goes through one of these commands
/// with an explicit acting player id. Only the active player may act. Invalid
/// commands leave the original state unchanged and throw a typed
/// [PoliticalException].
class PoliticalCommands {
  const PoliticalCommands._();

  // -----------------------------------------------------------------------
  // Legitimacy

  static GameState gainLegitimacy({
    required GameState state,
    required String playerId,
    required int amount,
    required LegitimacyGainSource source,
    required int turn,
    String? description,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.gainLegitimacy(
      state: state,
      playerId: playerId,
      amount: amount,
      source: source,
      turn: turn,
      description: description,
    );
  }

  static GameState loseLegitimacy({
    required GameState state,
    required String playerId,
    required int amount,
    required LegitimacyLossSource source,
    required int turn,
    String? description,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.loseLegitimacy(
      state: state,
      playerId: playerId,
      amount: amount,
      source: source,
      turn: turn,
      description: description,
    );
  }

  // -----------------------------------------------------------------------
  // Claims

  static GameState establishClaim({
    required GameState state,
    required String playerId,
    required ClaimType claimType,
    required int turn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.establishClaim(
      state: state,
      playerId: playerId,
      claimType: claimType,
      turn: turn,
    );
  }

  static GameState strengthenClaim({
    required GameState state,
    required String playerId,
    required int turn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.strengthenClaim(
      state: state,
      playerId: playerId,
      turn: turn,
    );
  }

  static GameState challengeClaim({
    required GameState state,
    required String challengerId,
    required String claimId,
    required int turn,
  }) {
    _requireActivePlayer(state, challengerId);
    return PoliticalRules.challengeClaim(
      state: state,
      challengerId: challengerId,
      claimId: claimId,
      turn: turn,
    );
  }

  static GameState supportClaimant({
    required GameState state,
    required String supporterId,
    required String claimId,
    required int turn,
  }) {
    _requireActivePlayer(state, supporterId);
    return PoliticalRules.supportClaimant(
      state: state,
      supporterId: supporterId,
      claimId: claimId,
      turn: turn,
    );
  }

  static GameState withdrawClaim({
    required GameState state,
    required String playerId,
    required int turn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.withdrawClaim(
      state: state,
      playerId: playerId,
      turn: turn,
    );
  }

  static GameState negotiateSettlement({
    required GameState state,
    required String playerId,
    required String claimId,
    required String otherClaimantId,
    required int turn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.negotiateSettlement(
      state: state,
      playerId: playerId,
      claimId: claimId,
      otherClaimantId: otherClaimantId,
      turn: turn,
    );
  }

  // -----------------------------------------------------------------------
  // Council / estates / recognition

  static GameState negotiateWithEstate({
    required GameState state,
    required String playerId,
    required EstateId estateId,
    required String concession,
    required int turn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.negotiateWithEstate(
      state: state,
      playerId: playerId,
      estateId: estateId,
      concession: concession,
      turn: turn,
    );
  }

  static GameState grantRecognition({
    required GameState state,
    required String playerId,
    required String targetPlayerId,
    required int turn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.grantRecognition(
      state: state,
      playerId: playerId,
      targetPlayerId: targetPlayerId,
      turn: turn,
    );
  }

  // -----------------------------------------------------------------------
  // Proposals

  static GameState createProposal({
    required GameState state,
    required String playerId,
    required String targetPlayerId,
    required PoliticalProposalType type,
    required PoliticalProposalTerms terms,
    required int createdTurn,
    int? expirationTurn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.createProposal(
      state: state,
      proposerId: playerId,
      receiverId: targetPlayerId,
      type: type,
      terms: terms,
      createdTurn: createdTurn,
      expirationTurn: expirationTurn,
    );
  }

  static GameState acceptProposal({
    required GameState state,
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.acceptProposal(
      state: state,
      playerId: playerId,
      proposalId: proposalId,
      currentTurn: currentTurn,
    );
  }

  static GameState rejectProposal({
    required GameState state,
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.rejectProposal(
      state: state,
      playerId: playerId,
      proposalId: proposalId,
      currentTurn: currentTurn,
    );
  }

  static GameState withdrawProposal({
    required GameState state,
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.withdrawProposal(
      state: state,
      playerId: playerId,
      proposalId: proposalId,
      currentTurn: currentTurn,
    );
  }

  // -----------------------------------------------------------------------
  // Restoration

  static GameState beginRestoration({
    required GameState state,
    required String playerId,
    required int turn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.beginRestoration(
      state: state,
      playerId: playerId,
      turn: turn,
    );
  }

  static GameState endorseRestoration({
    required GameState state,
    required String playerId,
    required EstateId estateId,
    required int turn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.endorseRestoration(
      state: state,
      playerId: playerId,
      estateId: estateId,
      turn: turn,
    );
  }

  static GameState recognizeRestoration({
    required GameState state,
    required String playerId,
    required String recognizerId,
    required int turn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.recognizeRestoration(
      state: state,
      playerId: playerId,
      recognizerId: recognizerId,
      turn: turn,
    );
  }

  static GameState secureKeyRegion({
    required GameState state,
    required String playerId,
    required RegionId regionId,
    required int turn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.secureKeyRegion(
      state: state,
      playerId: playerId,
      regionId: regionId,
      turn: turn,
    );
  }

  static GameState completeObjective({
    required GameState state,
    required String playerId,
    required String objectiveId,
    required int turn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.completeObjective(
      state: state,
      playerId: playerId,
      objectiveId: objectiveId,
      turn: turn,
    );
  }

  static GameState crownRestored({
    required GameState state,
    required String playerId,
    required int turn,
  }) {
    _requireActivePlayer(state, playerId);
    return PoliticalRules.crownRestored(
      state: state,
      playerId: playerId,
      turn: turn,
    );
  }

  static PoliticalResolution resolveRound({
    required GameState state,
    required int currentTurn,
  }) {
    return PoliticalRules.resolveRound(state: state, currentTurn: currentTurn);
  }

  // -----------------------------------------------------------------------
  // Assessments

  static bool assessEstablishClaim({
    required GameState state,
    required String playerId,
    required ClaimType claimType,
  }) {
    return PoliticalRules.assessEstablishClaim(
      state: state,
      playerId: playerId,
      claimType: claimType,
    );
  }

  static bool assessCoronation({
    required GameState state,
    required String playerId,
  }) {
    return PoliticalRules.assessCoronation(state: state, playerId: playerId);
  }

  /// Builds the typed [PoliticalProposalTerms] for a political proposal.
  ///
  /// This is the single mapping used by the controller and the authoritative
  /// host session. It validates that the supplied intentions belong to
  /// [type] and that succession participants are the proposer and receiver.
  /// It never mutates state and performs no turn or authority checks.
  static PoliticalProposalTerms buildProposalTerms({
    required PoliticalProposalType type,
    required String proposerId,
    required String receiverId,
    int? influenceOffered,
    EstateId? estateId,
    String? concession,
    int? influenceGranted,
    String? commitment,
    String? supportingClaimantId,
    String? yieldingClaimantId,
    String? terms,
    String? settlement,
  }) {
    String required(String? value, String field) {
      final trimmed = value?.trim() ?? '';
      if (trimmed.isEmpty) {
        throw PoliticalException(
          PoliticalError.invalidTerms,
          '$field is required for $type proposals.',
        );
      }
      return trimmed;
    }

    switch (type) {
      case PoliticalProposalType.recognition:
        final offered = influenceOffered;
        if (offered == null || offered < 1) {
          throw const PoliticalException(
            PoliticalError.invalidTerms,
            'influenceOffered must be a positive integer.',
          );
        }
        return RecognitionTerms(
          targetPlayerId: receiverId,
          influenceOffered: offered,
        );
      case PoliticalProposalType.councilSupport:
        final estate = estateId;
        if (estate == null) {
          throw const PoliticalException(
            PoliticalError.invalidTerms,
            'estateId is required for councilSupport proposals.',
          );
        }
        return CouncilSupportTerms(
          estateId: estate,
          claimantId: proposerId,
          concession: required(concession, 'concession'),
        );
      case PoliticalProposalType.concession:
        final granted = influenceGranted;
        if (granted == null || granted < 1) {
          throw const PoliticalException(
            PoliticalError.invalidTerms,
            'influenceGranted must be a positive integer.',
          );
        }
        return ConcessionTerms(
          targetPlayerId: receiverId,
          influenceGranted: granted,
          commitment: required(commitment, 'commitment'),
        );
      case PoliticalProposalType.successionAgreement:
        final supporting = supportingClaimantId;
        final yielding = yieldingClaimantId;
        if (supporting == null || yielding == null) {
          throw const PoliticalException(
            PoliticalError.invalidTerms,
            'supportingClaimantId and yieldingClaimantId are required for '
            'successionAgreement proposals.',
          );
        }
        if (supporting == yielding) {
          throw const PoliticalException(
            PoliticalError.invalidTerms,
            'supportingClaimantId and yieldingClaimantId must differ.',
          );
        }
        final participants = {proposerId, receiverId};
        if (!participants.contains(supporting) ||
            !participants.contains(yielding)) {
          throw const PoliticalException(
            PoliticalError.invalidTerms,
            'Succession agreement claimants must be the proposer and receiver.',
          );
        }
        return SuccessionAgreementTerms(
          otherClaimantId: receiverId,
          supportingClaimantId: supporting,
          yieldingClaimantId: yielding,
          terms: required(terms, 'terms'),
        );
      case PoliticalProposalType.constitutionalSettlement:
        final estate = estateId;
        if (estate == null) {
          throw const PoliticalException(
            PoliticalError.invalidTerms,
            'estateId is required for constitutionalSettlement proposals.',
          );
        }
        return ConstitutionalSettlementTerms(
          estateId: estate,
          settlement: required(settlement, 'settlement'),
        );
      case PoliticalProposalType.coronation:
        return const CoronationTerms();
    }
  }

  static void _requireActivePlayer(GameState state, String playerId) {
    if (state.playerCount == 0) {
      throw const PoliticalException(
        PoliticalError.notActivePlayer,
        'Cannot act in a game without players.',
      );
    }
    if (state.activePlayerId != playerId) {
      throw PoliticalException(
        PoliticalError.notActivePlayer,
        'Player "$playerId" cannot act: it is "${state.activePlayerId}"\'s '
        'turn.',
      );
    }
  }
}
