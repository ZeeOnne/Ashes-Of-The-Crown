import '../diplomacy/diplomacy_rules.dart';
import '../economy/economic_cycle.dart';
import '../economy/economic_rules.dart';
import '../game/game_state.dart';
import '../military/military_rules.dart';

/// Outcome of ending the active player's turn.
///
/// When [roundAdvanced] is `false`, only [activePlayerIndex] moved on to the
/// next player and [cycleResult] is `null`. When the last player of a round
/// ends their turn, [cycleResult] holds the economic cycle for every player
/// (with any maintenance crises), [state] has `round + 1`, and the first
/// player in turn order becomes active again.
class TurnEndResult {
  TurnEndResult({
    required this.state,
    required this.endedPlayerId,
    required this.nextPlayerId,
    required this.completedRound,
    required this.roundAdvanced,
    this.cycleResult,
  });

  /// The immutable game state after the turn ended.
  final GameState state;

  /// The player whose turn was ended.
  final String endedPlayerId;

  /// The player who is active in [state].
  final String nextPlayerId;

  /// The round in which the turn was ended.
  final int completedRound;

  /// Whether the turn closed the round and ran the economic cycle.
  final bool roundAdvanced;

  /// The economic cycle that resolved the round, or `null` when the round is
  /// still in progress.
  final EconomicCycleResult? cycleResult;

  @override
  String toString() =>
      'TurnEndResult(ended: $endedPlayerId, next: $nextPlayerId, '
      'completedRound: $completedRound, roundAdvanced: $roundAdvanced)';
}

/// Deterministic turn and round manager for local play.
///
/// Turn order is the player order stored in [GameState.players]. Ending a turn
/// either advances [GameState.activePlayerIndex] to the next player or, when
/// the last player in turn order ends their turn, resolves
/// [EconomicCycle.resolve] for every player, advances [GameState.round] by
/// one, and returns to the first player. The manager is pure: it holds no
/// state of its own and always returns a new immutable [GameState].
class TurnManager {
  const TurnManager._();

  /// Ends the active player's turn and returns the resulting state.
  ///
  /// Throws [StateError] when [state] has no players.
  static TurnEndResult endTurn(GameState state) {
    if (state.playerCount == 0) {
      throw StateError('Cannot end a turn in a game without players.');
    }
    final endedPlayer = state.activePlayer;
    final completedRound = state.round;

    if (!state.isLastPlayerOfRound) {
      final next = state.copyWith(
        activePlayerIndex: state.activePlayerIndex + 1,
      );
      return TurnEndResult(
        state: next,
        endedPlayerId: endedPlayer.id,
        nextPlayerId: next.activePlayerId,
        completedRound: completedRound,
        roundAdvanced: false,
      );
    }

    final cycleResult = EconomicCycle.resolve(state);
    GameState nextState = cycleResult.state;
    // Resolve advanced economy (markets, contracts, banking, events).
    final economicResolution = EconomicRules.resolveRound(
      state: nextState,
      currentTurn: completedRound,
    );
    nextState = economicResolution.state;
    // Resolve diplomacy at the deterministic end-of-round point: proposals
    // expire, treaties lapse, and recurring obligations execute.
    final diplomacyResolution = DiplomacyRules.resolveRound(
      state: nextState,
      currentTurn: completedRound,
    );
    nextState = diplomacyResolution.state;
    nextState = MilitaryRules.applySupplyAttrition(nextState);
    nextState = MilitaryRules.deductUpkeep(nextState);
    final next = nextState.copyWith(
      activePlayerIndex: 0,
      round: completedRound + 1,
    );
    return TurnEndResult(
      state: next,
      endedPlayerId: endedPlayer.id,
      nextPlayerId: next.activePlayerId,
      completedRound: completedRound,
      roundAdvanced: true,
      cycleResult: cycleResult,
    );
  }
}
