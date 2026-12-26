/// The lifecycle status of a multiplayer lobby.
enum LobbyStatus {
  /// Players may join, leave, pick factions, and toggle readiness.
  waiting,

  /// All players have a faction and are ready; the host may start.
  readyToStart,

  /// The game has started; no further lobby changes are allowed.
  started,

  /// The lobby was closed by the host; no further changes are allowed.
  closed,
}
