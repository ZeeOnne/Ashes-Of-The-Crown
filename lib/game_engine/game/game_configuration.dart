import '../internal/equality.dart';
import 'game_difficulty.dart';
import 'player_profile.dart';

/// Everything needed to initialize a new game.
///
/// A configuration is a plain immutable value; it may be constructed with
/// invalid player counts or duplicate factions. Call [GameSetupValidator.validate]
/// or, preferably, `GameInitializer.initialize`, which validates before
/// creating any state.
class GameConfiguration {
  GameConfiguration({
    required this.seed,
    required this.difficulty,
    required List<PlayerProfile> players,
  }) : players = List.unmodifiable(players);

  /// Inclusive bounds on the number of players.
  static const int minPlayers = 2;
  static const int maxPlayers = 8;

  /// Seed for deterministic world generation and ownership assignment.
  final int seed;

  final GameDifficulty difficulty;

  /// Players in turn order.
  final List<PlayerProfile> players;

  int get playerCount => players.length;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GameConfiguration &&
        other.seed == seed &&
        other.difficulty == difficulty &&
        listEquals(other.players, players);
  }

  @override
  int get hashCode => Object.hash(seed, difficulty, Object.hashAll(players));

  @override
  String toString() =>
      'GameConfiguration(seed: $seed, difficulty: ${difficulty.name}, '
      'players: $playerCount)';
}
