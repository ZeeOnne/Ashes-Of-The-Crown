import '../buildings/building.dart';
import '../game/game_state.dart';
import '../rules/construction_rules.dart';
import '../turns/turn_manager.dart';

/// Reasons a turn-scoped game command can be rejected before rules run.
enum GameCommandError { notActivePlayer }

/// Thrown when the acting player is not allowed to issue a command.
class GameCommandException implements Exception {
  const GameCommandException(this.error, this.message);

  final GameCommandError error;
  final String message;

  @override
  String toString() => 'GameCommandException(${error.name}): $message';
}

/// Turn-aware command layer over the immutable game rules.
///
/// Every state-changing gameplay action goes through one of these commands
/// with an explicit acting player id. Only the active player may act. The
/// Flutter UI, a future AI driver, and a future player-hosted multiplayer
/// host can therefore share the same entry points: callers pass the actor id
/// and receive a new [GameState] or a typed exception, and invalid commands
/// leave the original state unchanged.
class GameCommands {
  const GameCommands._();

  /// Constructs a level-1 [type] building for [playerId] in [settlementId].
  ///
  /// Throws [GameCommandException] when [playerId] is not the active player,
  /// then delegates to [ConstructionRules.constructBuilding].
  static GameState constructBuilding(
    GameState state, {
    required String playerId,
    required String settlementId,
    required BuildingType type,
  }) {
    _requireActivePlayer(state, playerId);
    return ConstructionRules.constructBuilding(
      state,
      playerId: playerId,
      settlementId: settlementId,
      type: type,
    );
  }

  /// Upgrades the existing [type] building for [playerId] in [settlementId].
  ///
  /// Throws [GameCommandException] when [playerId] is not the active player,
  /// then delegates to [ConstructionRules.upgradeBuilding].
  static GameState upgradeBuilding(
    GameState state, {
    required String playerId,
    required String settlementId,
    required BuildingType type,
  }) {
    _requireActivePlayer(state, playerId);
    return ConstructionRules.upgradeBuilding(
      state,
      playerId: playerId,
      settlementId: settlementId,
      type: type,
    );
  }

  /// Ends [playerId]'s turn through [TurnManager.endTurn].
  ///
  /// Throws [GameCommandException] when [playerId] is not the active player.
  static TurnEndResult endTurn(GameState state, {required String playerId}) {
    _requireActivePlayer(state, playerId);
    return TurnManager.endTurn(state);
  }

  static void _requireActivePlayer(GameState state, String playerId) {
    if (state.playerCount == 0) {
      throw StateError('Cannot act in a game without players.');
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
