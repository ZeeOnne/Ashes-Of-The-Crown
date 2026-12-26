import '../factions/faction.dart';
import '../internal/equality.dart';
import 'lobby_player.dart';
import 'lobby_settings.dart';
import 'lobby_status.dart';

/// Immutable snapshot of a multiplayer lobby and the players inside it.
///
/// All mutations are performed by [Lobby] operations, which return a new
/// [LobbyState] and never modify the receiver.
class LobbyState {
  LobbyState({
    required this.lobbyId,
    required this.hostId,
    required this.status,
    required this.settings,
    required List<LobbyPlayer> players,
  }) : players = List.unmodifiable(players);

  /// Unique identifier for this lobby.
  final String lobbyId;

  /// Player id of the lobby host; only the host may start or close the lobby.
  final String hostId;

  /// Current lifecycle status.
  final LobbyStatus status;

  /// Shared lobby settings.
  final LobbySettings settings;

  /// Players currently in the lobby, in join order.
  final List<LobbyPlayer> players;

  /// Number of players currently in the lobby.
  int get playerCount => players.length;

  /// Whether [playerId] is the lobby host.
  bool isHost(String playerId) => hostId == playerId;

  /// Returns the player with [playerId], or `null` if no such player exists.
  LobbyPlayer? playerById(String playerId) {
    for (final player in players) {
      if (player.playerId == playerId) return player;
    }
    return null;
  }

  /// Faction ids already taken by players, in player order.
  Set<FactionId> get takenFactions {
    return {
      for (final player in players)
        if (player.factionId != null) player.factionId!,
    };
  }

  /// Whether the lobby is allowed to start right now.
  ///
  /// Requires a waiting or readyToStart status, a player count within bounds,
  /// and every player to have a faction and be ready.
  bool get canStart {
    if (status != LobbyStatus.waiting && status != LobbyStatus.readyToStart) {
      return false;
    }
    if (playerCount < LobbySettings.minPlayers) return false;
    if (playerCount > settings.maxPlayers) return false;
    return players.every((player) => player.factionId != null && player.ready);
  }

  /// Whether every player has a faction and is ready and the player count is
  /// within bounds, regardless of the current [status].
  bool get isReadyToStart {
    return playerCount >= LobbySettings.minPlayers &&
        playerCount <= settings.maxPlayers &&
        players.every((player) => player.factionId != null && player.ready);
  }

  /// Returns a copy with the given fields replaced.
  LobbyState copyWith({
    String? lobbyId,
    String? hostId,
    LobbyStatus? status,
    LobbySettings? settings,
    List<LobbyPlayer>? players,
  }) {
    return LobbyState(
      lobbyId: lobbyId ?? this.lobbyId,
      hostId: hostId ?? this.hostId,
      status: status ?? this.status,
      settings: settings ?? this.settings,
      players: players ?? this.players,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LobbyState &&
        other.lobbyId == lobbyId &&
        other.hostId == hostId &&
        other.status == status &&
        other.settings == settings &&
        listEquals(other.players, players);
  }

  @override
  int get hashCode =>
      Object.hash(lobbyId, hostId, status, settings, Object.hashAll(players));

  @override
  String toString() =>
      'LobbyState($lobbyId, host: $hostId, status: ${status.name}, '
      'players: $playerCount/${settings.maxPlayers})';
}
