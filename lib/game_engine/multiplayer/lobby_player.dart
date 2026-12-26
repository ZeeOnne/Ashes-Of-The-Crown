import '../factions/faction.dart';

/// A player currently sitting in a lobby.
///
/// A lobby player is not yet a [PlayerProfile]: the faction and readiness are
/// chosen while waiting, and the profile is only built when the game starts.
class LobbyPlayer {
  const LobbyPlayer({
    required this.playerId,
    required this.displayName,
    this.factionId,
    this.ready = false,
  });

  /// Stable, unique identifier for the player.
  final String playerId;

  /// Name shown in the lobby UI.
  final String displayName;

  /// Selected faction, or `null` until the player picks one.
  final FactionId? factionId;

  /// Whether the player is ready to start.
  final bool ready;

  /// Returns a copy with the given fields replaced.
  LobbyPlayer copyWith({
    String? playerId,
    String? displayName,
    FactionId? factionId,
    bool? ready,
  }) {
    return LobbyPlayer(
      playerId: playerId ?? this.playerId,
      displayName: displayName ?? this.displayName,
      factionId: factionId ?? this.factionId,
      ready: ready ?? this.ready,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LobbyPlayer &&
        other.playerId == playerId &&
        other.displayName == displayName &&
        other.factionId == factionId &&
        other.ready == ready;
  }

  @override
  int get hashCode => Object.hash(playerId, displayName, factionId, ready);

  @override
  String toString() =>
      'LobbyPlayer($playerId, $displayName, faction: $factionId, ready: $ready)';
}
