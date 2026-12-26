/// Reasons a game configuration can be rejected during setup.
enum GameSetupError {
  invalidPlayerCount,
  invalidPlayerProfile,
  duplicatePlayerId,
  duplicateFaction,
  unsupportedPlayerController,
}

/// Thrown when a game configuration fails validation.
class GameSetupException implements Exception {
  const GameSetupException(this.error, this.message);

  final GameSetupError error;
  final String message;

  @override
  String toString() => 'GameSetupException(${error.name}): $message';
}
