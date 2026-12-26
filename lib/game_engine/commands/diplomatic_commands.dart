import '../diplomacy/diplomacy_rules.dart';
import '../diplomacy/proposal.dart';
import '../diplomacy/treaty.dart';
import '../game/game_state.dart';
import 'game_commands.dart';

/// Turn-aware command layer over the diplomatic rules.
///
/// Every state-changing diplomatic action goes through one of these commands
/// with an explicit acting player id. Only the active player may act, and in
/// addition only a proposal's receiver may accept or reject it. Invalid
/// commands leave the original state unchanged and throw a typed
/// [DiplomacyException].
class DiplomaticCommands {
  const DiplomaticCommands._();

  /// Proposes an agreement from the active player to [targetPlayerId].
  static GameState propose({
    required GameState state,
    required String playerId,
    required String targetPlayerId,
    required AgreementType agreementType,
    required TreatyTerms terms,
    required int createdTurn,
    int? expirationTurn,
  }) {
    _requireActivePlayer(state, playerId);
    return DiplomacyRules.propose(
      state: state,
      proposerId: playerId,
      receiverId: targetPlayerId,
      agreementType: agreementType,
      terms: terms,
      createdTurn: createdTurn,
      expirationTurn: expirationTurn,
    );
  }

  /// Accepts [proposalId] on behalf of the active player, who must be the
  /// receiver.
  static GameState acceptProposal({
    required GameState state,
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    _requireActivePlayer(state, playerId);
    return DiplomacyRules.acceptProposal(
      state: state,
      playerId: playerId,
      proposalId: proposalId,
      currentTurn: currentTurn,
    );
  }

  /// Rejects [proposalId] on behalf of the active player, who must be the
  /// receiver.
  static GameState rejectProposal({
    required GameState state,
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    _requireActivePlayer(state, playerId);
    return DiplomacyRules.rejectProposal(
      state: state,
      playerId: playerId,
      proposalId: proposalId,
      currentTurn: currentTurn,
    );
  }

  /// Withdraws [proposalId] on behalf of the active player, who must be the
  /// proposer.
  static GameState withdrawProposal({
    required GameState state,
    required String playerId,
    required String proposalId,
    required int currentTurn,
  }) {
    _requireActivePlayer(state, playerId);
    return DiplomacyRules.withdrawProposal(
      state: state,
      playerId: playerId,
      proposalId: proposalId,
      currentTurn: currentTurn,
    );
  }

  /// Terminates [treatyId] on behalf of the active player, who must be a
  /// signatory.
  static GameState terminateTreaty({
    required GameState state,
    required String playerId,
    required String treatyId,
    required int currentTurn,
  }) {
    _requireActivePlayer(state, playerId);
    return DiplomacyRules.terminateTreaty(
      state: state,
      playerId: playerId,
      treatyId: treatyId,
      currentTurn: currentTurn,
    );
  }

  /// Resolves diplomacy at the end of [currentTurn] (the round that just
  /// closed). Returns the resolved state and the recorded events.
  static DiplomacyResolution resolveRound({
    required GameState state,
    required int currentTurn,
  }) {
    return DiplomacyRules.resolveRound(state: state, currentTurn: currentTurn);
  }

  static void _requireActivePlayer(GameState state, String playerId) {
    if (state.playerCount == 0) {
      throw const GameCommandException(
        GameCommandError.notActivePlayer,
        'Cannot act in a game without players.',
      );
    }
    if (state.activePlayerId != playerId) {
      throw GameCommandException(
        GameCommandError.notActivePlayer,
        'Player "$playerId" cannot act: it is "${state.activePlayerId}"\'s '
        'turn.',
      );
    }
  }
}
