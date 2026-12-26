import '../factions/faction.dart';
import '../factions/faction_catalog.dart';
import '../game/game_configuration.dart';
import '../game/game_difficulty.dart';
import '../game/player_profile.dart';
import '../game/seed_generator.dart';
import 'lobby_error.dart';
import 'lobby_player.dart';
import 'lobby_settings.dart';
import 'lobby_state.dart';
import 'lobby_status.dart';
import 'lobby_validation_result.dart';

/// The result of starting a lobby.
///
/// [configuration] is the [GameConfiguration] to pass to
/// `GameInitializer.initialize`. [lobbyState] is the lobby with its status set
/// to [LobbyStatus.started].
class LobbyStartResult {
  const LobbyStartResult({
    required this.configuration,
    required this.lobbyState,
  });

  /// Game configuration built from the lobby, ready for `GameInitializer`.
  final GameConfiguration configuration;

  /// The lobby with status [LobbyStatus.started].
  final LobbyState lobbyState;
}

/// Configuration for creating a new lobby.
class LobbyCreationConfig {
  const LobbyCreationConfig({
    required this.lobbyId,
    required this.hostId,
    required this.hostDisplayName,
    this.hostFactionId,
    required this.maxPlayers,
    required this.difficulty,
    required this.seed,
  });

  /// Unique identifier for the new lobby.
  final String lobbyId;

  /// Player id of the creator, who becomes the host.
  final String hostId;

  /// Display name of the host.
  final String hostDisplayName;

  /// Optional faction selected by the host at creation time.
  final FactionId? hostFactionId;

  /// Maximum number of players (2-8).
  final int maxPlayers;

  /// Game difficulty used when the lobby starts.
  final GameDifficulty difficulty;

  /// Seed for deterministic world generation and ownership assignment.
  final int seed;
}

/// Validated lobby operations.
///
/// All operations are pure: they receive an immutable [LobbyState] and return
/// a new one. Invalid operations throw [LobbyException] before any state is
/// built, so the original state is never partially mutated.
class Lobby {
  const Lobby._();

  /// Creates a new lobby from [config].
  ///
  /// The host occupies a normal player slot and starts un-ready with no faction
  /// assigned (unless [LobbyCreationConfig.hostFactionId] is provided).
  static LobbyState create(LobbyCreationConfig config) {
    if (config.lobbyId.trim().isEmpty) {
      throw LobbyException(
        LobbyError.invalidPlayerProfile,
        'Lobby id must not be empty.',
      );
    }
    if (config.hostId.trim().isEmpty) {
      throw LobbyException(
        LobbyError.invalidPlayerProfile,
        'Host id must not be empty.',
      );
    }
    if (config.hostDisplayName.trim().isEmpty) {
      throw LobbyException(
        LobbyError.invalidPlayerProfile,
        'Host display name must not be empty.',
      );
    }
    if (config.maxPlayers < LobbySettings.minPlayers ||
        config.maxPlayers > LobbySettings.maxPlayersLimit) {
      throw LobbyException(
        LobbyError.invalidPlayerCount,
        'maxPlayers must be between ${LobbySettings.minPlayers} and '
        '${LobbySettings.maxPlayersLimit}; received ${config.maxPlayers}.',
      );
    }
    if (!SeedGenerator.isAccepted(config.seed)) {
      throw LobbyException(
        LobbyError.invalidSettings,
        'Seed must be between ${SeedGenerator.minAcceptedSeed} and '
        '${SeedGenerator.maxAcceptedSeed}; received ${config.seed}.',
      );
    }

    final host = LobbyPlayer(
      playerId: config.hostId,
      displayName: config.hostDisplayName,
      factionId: config.hostFactionId,
      ready: false,
    );

    return LobbyState(
      lobbyId: config.lobbyId,
      hostId: config.hostId,
      status: LobbyStatus.waiting,
      settings: LobbySettings(
        maxPlayers: config.maxPlayers,
        difficulty: config.difficulty,
        seed: config.seed,
      ),
      players: [host],
    );
  }

  /// Adds [playerId] with [displayName] to the lobby.
  ///
  /// Rejected when the lobby is not waiting, is full, the id or name is empty,
  /// or the id is already present.
  static LobbyState addPlayer(
    LobbyState state,
    String playerId,
    String displayName,
  ) {
    if (state.status != LobbyStatus.waiting) {
      throw LobbyException(
        LobbyError.lobbyStartedOrClosed,
        'Players can only join a waiting lobby.',
      );
    }
    if (playerId.trim().isEmpty) {
      throw LobbyException(
        LobbyError.invalidPlayerProfile,
        'Player id must not be empty.',
      );
    }
    if (displayName.trim().isEmpty) {
      throw LobbyException(
        LobbyError.invalidPlayerProfile,
        'Display name must not be empty.',
      );
    }
    if (state.playerById(playerId) != null) {
      throw LobbyException(
        LobbyError.duplicatePlayerId,
        'Player id "$playerId" is already in the lobby.',
      );
    }
    if (state.playerCount >= state.settings.maxPlayers) {
      throw LobbyException(
        LobbyError.lobbyFull,
        'The lobby is full (${state.settings.maxPlayers} players).',
      );
    }

    final player = LobbyPlayer(
      playerId: playerId,
      displayName: displayName,
      ready: false,
    );
    return _recomputeStatus(
      state.copyWith(players: [...state.players, player]),
    );
  }

  /// Removes [playerId] from the lobby. Only the host may call this.
  ///
  /// When the host is removed and players remain, host transfers to the first
  /// remaining player in join order. When no players remain, the lobby closes.
  static LobbyState removePlayer(
    LobbyState state,
    String hostId,
    String playerId,
  ) {
    if (!state.isHost(hostId)) {
      throw LobbyException(
        LobbyError.notHost,
        'Only the host can remove players.',
      );
    }
    if (state.status != LobbyStatus.waiting) {
      throw LobbyException(
        LobbyError.lobbyStartedOrClosed,
        'Players can only be removed from a waiting lobby.',
      );
    }
    final target = state.playerById(playerId);
    if (target == null) {
      throw LobbyException(
        LobbyError.playerNotFound,
        'Player "$playerId" is not in the lobby.',
      );
    }

    final remaining = state.players
        .where((p) => p.playerId != playerId)
        .toList();
    if (remaining.isEmpty) {
      return state.copyWith(players: [], status: LobbyStatus.closed);
    }

    final newHost = state.hostId == playerId
        ? remaining.first.playerId
        : state.hostId;
    return _recomputeStatus(
      state.copyWith(hostId: newHost, players: remaining),
    );
  }

  /// Assigns [factionId] to [playerId]'s own faction.
  ///
  /// Rejected when the lobby is not waiting/readyToStart, the player is not
  /// present, or the faction is already taken by another player.
  static LobbyState assignFaction(
    LobbyState state,
    String playerId,
    FactionId factionId,
  ) {
    if (state.status != LobbyStatus.waiting &&
        state.status != LobbyStatus.readyToStart) {
      throw LobbyException(
        LobbyError.lobbyStartedOrClosed,
        'Factions can only be assigned in a waiting lobby.',
      );
    }
    final player = state.playerById(playerId);
    if (player == null) {
      throw LobbyException(
        LobbyError.playerNotFound,
        'Player "$playerId" is not in the lobby.',
      );
    }
    final takenByOther = state.players.any(
      (p) => p.playerId != playerId && p.factionId == factionId,
    );
    if (takenByOther) {
      throw LobbyException(
        LobbyError.duplicateFaction,
        '${FactionCatalog.byId(factionId).name} is already selected.',
      );
    }

    final updated = state.players.map((p) {
      if (p.playerId == playerId) return p.copyWith(factionId: factionId);
      return p;
    }).toList();
    return _recomputeStatus(state.copyWith(players: updated));
  }

  /// Sets [playerId]'s own readiness to [ready].
  ///
  /// A player may only change their own readiness; the operation targets
  /// [playerId]'s flag, so another player's readiness cannot be modified.
  static LobbyState setReady(LobbyState state, String playerId, bool ready) {
    if (state.status != LobbyStatus.waiting &&
        state.status != LobbyStatus.readyToStart) {
      throw LobbyException(
        LobbyError.lobbyStartedOrClosed,
        'Readiness can only be changed in a waiting lobby.',
      );
    }
    final player = state.playerById(playerId);
    if (player == null) {
      throw LobbyException(
        LobbyError.playerNotFound,
        'Player "$playerId" is not in the lobby.',
      );
    }
    if (player.ready == ready) {
      return state;
    }

    final updated = state.players.map((p) {
      if (p.playerId == playerId) return p.copyWith(ready: ready);
      return p;
    }).toList();
    return _recomputeStatus(state.copyWith(players: updated));
  }

  /// Updates the lobby settings. Only the host may call this, and only while
  /// the lobby is waiting.
  ///
  /// [settings.maxPlayers] must not drop below the current player count.
  static LobbyState updateSettings(
    LobbyState state,
    String hostId,
    LobbySettings settings,
  ) {
    if (!state.isHost(hostId)) {
      throw LobbyException(
        LobbyError.notHost,
        'Only the host can update lobby settings.',
      );
    }
    if (state.status != LobbyStatus.waiting) {
      throw LobbyException(
        LobbyError.lobbyStartedOrClosed,
        'Settings can only be updated in a waiting lobby.',
      );
    }
    if (settings.maxPlayers < state.playerCount) {
      throw LobbyException(
        LobbyError.invalidPlayerCount,
        'maxPlayers must be at least the current player count '
        '(${state.playerCount}).',
      );
    }
    if (settings.maxPlayers < LobbySettings.minPlayers ||
        settings.maxPlayers > LobbySettings.maxPlayersLimit) {
      throw LobbyException(
        LobbyError.invalidPlayerCount,
        'maxPlayers must be between ${LobbySettings.minPlayers} and '
        '${LobbySettings.maxPlayersLimit}; received ${settings.maxPlayers}.',
      );
    }
    if (!SeedGenerator.isAccepted(settings.seed)) {
      throw LobbyException(
        LobbyError.invalidSettings,
        'Seed must be between ${SeedGenerator.minAcceptedSeed} and '
        '${SeedGenerator.maxAcceptedSeed}; received ${settings.seed}.',
      );
    }

    return state.copyWith(settings: settings);
  }

  /// Starts the game. Only the host may call this, and only when every player
  /// has a faction and is ready.
  ///
  /// Returns a [LobbyStartResult] whose [configuration] is built from the
  /// lobby and can be passed to `GameInitializer.initialize`. No faction-
  /// specific starting bonuses are added; every player receives the identical
  /// starting economy.
  static LobbyStartResult start(LobbyState state, String hostId) {
    if (!state.isHost(hostId)) {
      throw LobbyException(
        LobbyError.notHost,
        'Only the host can start the lobby.',
      );
    }
    if (state.status == LobbyStatus.started) {
      throw LobbyException(
        LobbyError.lobbyStartedOrClosed,
        'The lobby has already started.',
      );
    }
    if (state.status == LobbyStatus.closed) {
      throw LobbyException(
        LobbyError.lobbyStartedOrClosed,
        'The lobby is closed.',
      );
    }
    if (state.playerCount < LobbySettings.minPlayers) {
      throw LobbyException(
        LobbyError.invalidPlayerCount,
        'A game needs between ${LobbySettings.minPlayers} and '
        '${state.settings.maxPlayers} players; received ${state.playerCount}.',
      );
    }
    if (state.playerCount > state.settings.maxPlayers) {
      throw LobbyException(
        LobbyError.invalidPlayerCount,
        'Too many players for the lobby (${state.settings.maxPlayers} max).',
      );
    }
    for (final player in state.players) {
      if (player.factionId == null) {
        throw LobbyException(
          LobbyError.missingFaction,
          'Player "${player.displayName}" has not selected a faction.',
        );
      }
      if (!player.ready) {
        throw LobbyException(
          LobbyError.playerNotReady,
          'Player "${player.displayName}" is not ready.',
        );
      }
    }

    final players = state.players.map((player) {
      return PlayerProfile(
        id: player.playerId,
        displayName: player.displayName,
        factionId: player.factionId!,
        controller: PlayerController.human,
      );
    }).toList();

    final configuration = GameConfiguration(
      seed: state.settings.seed,
      difficulty: state.settings.difficulty,
      players: players,
    );

    final started = state.copyWith(status: LobbyStatus.started);
    return LobbyStartResult(configuration: configuration, lobbyState: started);
  }

  /// Closes the lobby. Only the host may call this.
  static LobbyState close(LobbyState state, String hostId) {
    if (!state.isHost(hostId)) {
      throw LobbyException(
        LobbyError.notHost,
        'Only the host can close the lobby.',
      );
    }
    if (state.status == LobbyStatus.started) {
      throw LobbyException(
        LobbyError.lobbyStartedOrClosed,
        'The lobby has already started.',
      );
    }
    if (state.status == LobbyStatus.closed) {
      throw LobbyException(
        LobbyError.lobbyStartedOrClosed,
        'The lobby is closed.',
      );
    }
    return state.copyWith(status: LobbyStatus.closed);
  }

  /// Recomputes [LobbyStatus.waiting] vs [LobbyStatus.readyToStart] based on
  /// the current players, leaving started/closed lobbies untouched.
  static LobbyState _recomputeStatus(LobbyState state) {
    if (state.status == LobbyStatus.started ||
        state.status == LobbyStatus.closed) {
      return state;
    }
    final next = state.isReadyToStart
        ? LobbyStatus.readyToStart
        : LobbyStatus.waiting;
    if (state.status == next) return state;
    return state.copyWith(status: next);
  }

  /// Validates [state] without throwing.
  static LobbyValidationResult validate(LobbyState state) =>
      LobbyValidator.validate(state);
}
