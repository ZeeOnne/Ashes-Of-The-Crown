import '../game/game_difficulty.dart';

/// Configuration shared by every player in a lobby.
///
/// [maxPlayers] is inclusive and must be between [minPlayers] and
/// [maxPlayers] (2-8).
class LobbySettings {
  const LobbySettings({
    required this.maxPlayers,
    required this.difficulty,
    required this.seed,
  });

  /// Minimum number of players required to start a game.
  static const int minPlayers = 2;

  /// Maximum number of players a lobby may hold.
  static const int maxPlayersLimit = 8;

  /// Maximum number of players allowed in the lobby (2-8).
  final int maxPlayers;

  /// Game difficulty used when the lobby starts.
  final GameDifficulty difficulty;

  /// Seed for deterministic world generation and ownership assignment.
  final int seed;

  /// Returns a copy with the given fields replaced.
  LobbySettings copyWith({
    int? maxPlayers,
    GameDifficulty? difficulty,
    int? seed,
  }) {
    return LobbySettings(
      maxPlayers: maxPlayers ?? this.maxPlayers,
      difficulty: difficulty ?? this.difficulty,
      seed: seed ?? this.seed,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LobbySettings &&
        other.maxPlayers == maxPlayers &&
        other.difficulty == difficulty &&
        other.seed == seed;
  }

  @override
  int get hashCode => Object.hash(maxPlayers, difficulty, seed);

  @override
  String toString() =>
      'LobbySettings(maxPlayers: $maxPlayers, difficulty: ${difficulty.name}, '
      'seed: $seed)';
}
