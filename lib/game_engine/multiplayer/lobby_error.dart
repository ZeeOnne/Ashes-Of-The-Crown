/// Reasons a lobby operation can be rejected.
enum LobbyError {
  invalidPlayerCount,
  invalidPlayerProfile,
  duplicatePlayerId,
  duplicateFaction,
  playerNotFound,
  notHost,
  lobbyStartedOrClosed,
  lobbyFull,
  missingFaction,
  playerNotReady,
  invalidSettings,
  cannotStart,
}

/// Thrown when a lobby operation fails validation.
///
/// The receiving lobby state is never partially modified: the exception is
/// thrown before any state is built.
class LobbyException implements Exception {
  const LobbyException(this.error, this.message);

  final LobbyError error;
  final String message;

  @override
  String toString() => 'LobbyException(${error.name}): $message';
}
