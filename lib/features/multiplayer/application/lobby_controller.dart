import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/localization/app_strings.dart';
import '../../../game_engine/game_engine.dart';

/// Application coordinator for a multiplayer lobby.
///
/// The controller owns an immutable [LobbyState] and translates user intent
/// into [Lobby] operations. It supports three modes behind one API:
///
/// * local preview/hot-seat mode (no session),
/// * player-hosted LAN mode backed by a [MultiplayerHostSession], and
/// * joined-client mode backed by a [MultiplayerClientSession].
///
/// In networked modes the host is authoritative: the controller never
/// computes lobby state for a remote mutation. It sends a request and adopts
/// the authoritative [LobbyUpdatedEvent] snapshots broadcast by the host.
/// Local preview mode remains fully synchronous for existing callers/tests.
class LobbyController extends ChangeNotifier {
  LobbyController({
    LobbyCreationConfig? config,
    LobbyState? state,
    MultiplayerHostSession? hostSession,
    MultiplayerClientSession? clientSession,
  }) : assert(config != null || clientSession != null),
       assert(hostSession == null || clientSession == null),
       assert(hostSession == null || config != null),
       _config = config,
       _hostSession = hostSession,
       _clientSession = clientSession,
       _localPlayerId =
           hostSession?.localPlayerId ??
           _sessionPlayerId(hostSession, clientSession) ??
           config!.hostId {
    _state =
        hostSession?.lobbyState ??
        clientSession?.lobbyState ??
        state ??
        Lobby.create(config!);
    final stream = hostSession?.events ?? clientSession?.events;
    if (stream != null) {
      _eventSubscription = stream.listen(_handleNetworkEvent);
    }
  }

  static String? _sessionPlayerId(
    MultiplayerHostSession? host,
    MultiplayerClientSession? client,
  ) => host?.localPlayerId ?? client?.localPlayerId;

  /// Configuration the lobby was created with, when this device created it.
  final LobbyCreationConfig? _config;

  LobbyCreationConfig? get config => _config;

  final MultiplayerHostSession? _hostSession;
  final MultiplayerClientSession? _clientSession;
  final String _localPlayerId;
  StreamSubscription<MultiplayerEvent>? _eventSubscription;

  late LobbyState _state;
  GameState? _startedGameState;
  String? _error;
  bool _pending = false;
  bool _closingIntentionally = false;
  bool _disposed = false;
  SessionEndedEvent? _sessionEnded;

  /// The current immutable lobby snapshot.
  LobbyState get state => _state;

  /// The local player's id (host id in local preview mode).
  String get localPlayerId => _localPlayerId;

  /// Whether this device is running the authoritative LAN host session.
  bool get isHosting => _hostSession != null;

  /// Whether this client joined a remote host over the LAN.
  bool get isClient => _clientSession != null;

  /// Whether this lobby is backed by a real network session.
  bool get isNetworked => isHosting || isClient;

  /// The host session when this device is hosting.
  MultiplayerHostSession? get hostSession => _hostSession;

  /// The client session when this device joined a host.
  MultiplayerClientSession? get clientSession => _clientSession;

  /// Whether a network request is currently awaiting a host response.
  bool get isPending => _pending;

  /// LAN addresses exposed by the host server (empty for clients/local).
  List<String> get hostAddresses => _hostSession?.addresses ?? const <String>[];

  /// Bound host server port, if hosting.
  int? get hostPort => _hostSession?.port;

  /// Remote host address for a joined client.
  String? get remoteHost => _clientSession?.remoteHost;

  /// Remote host port for a joined client.
  int? get remotePort => _clientSession?.remotePort;

  /// The game state produced once the host starts the game, if any.
  GameState? get startedGameState => _startedGameState;

  /// Description of why the session ended unexpectedly, if it did.
  String? get sessionEndedMessage => _sessionEnded?.message;

  /// Whether the host closed the session (as opposed to a lost connection).
  bool get sessionEndedByHost => _sessionEnded?.byHost ?? false;

  /// The player id currently holding host authority in the lobby state.
  String get _actingHostId => _state.hostId;

  /// Whether [playerId] is the lobby host.
  bool isHost(String playerId) => _state.isHost(playerId);

  /// The local player's row, if still present.
  LobbyPlayer? get localPlayer => _state.playerById(_localPlayerId);

  /// The host player row.
  ///
  /// Only valid while the lobby still has players. A closed, empty lobby has
  /// no host row; callers rendering the lobby should check [playerCount].
  LobbyPlayer get hostPlayer => _state.playerById(_actingHostId)!;

  /// Players currently in the lobby, in join order.
  List<LobbyPlayer> get players => List.unmodifiable(_state.players);

  int get playerCount => _state.playerCount;
  int get maxPlayers => _state.settings.maxPlayers;
  LobbyStatus get status => _state.status;
  GameDifficulty get difficulty => _state.settings.difficulty;
  int get seed => _state.settings.seed;

  /// Whether the lobby meets every start precondition.
  bool get canStart => _state.canStart;

  /// Non-throwing validation of the current lobby state.
  LobbyValidationResult get validationResult => Lobby.validate(_state);

  /// The most recent domain or networking error message, or `null`.
  String? get error => _error;

  /// Whether the lobby was closed.
  bool get isClosed => _state.status == LobbyStatus.closed;

  /// Whether the local player currently holds host authority.
  bool get isLocal => _state.isHost(_localPlayerId);

  /// Clears the visible error message.
  void clearError() {
    if (_error == null) return;
    _error = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------------
  // Lobby mutations

  /// Updates shared lobby settings. Host-only; rejected while not waiting or
  /// when [settings] would drop below the current player count.
  void updateSettings({
    GameDifficulty? difficulty,
    int? seed,
    int? maxPlayers,
  }) {
    if (_hostSession != null) {
      final updated = _state.settings.copyWith(
        difficulty: difficulty,
        seed: seed,
        maxPlayers: maxPlayers,
      );
      _dispatch(() => _hostSession.updateSettings(_localPlayerId, updated));
      return;
    }
    if (_clientSession != null) {
      _setError('Only the host can change lobby settings.');
      return;
    }
    _apply(() {
      final updated = _state.settings.copyWith(
        difficulty: difficulty,
        seed: seed,
        maxPlayers: maxPlayers,
      );
      _state = Lobby.updateSettings(_state, _actingHostId, updated);
    });
  }

  /// Assigns [factionId] to [playerId]'s own faction.
  void assignFaction(String playerId, FactionId factionId) {
    if (isNetworked) {
      if (playerId != _localPlayerId) {
        _setError('You can only choose your own faction.');
        return;
      }
      if (_hostSession != null) {
        _dispatch(() => _hostSession.assignFaction(_localPlayerId, factionId));
      } else {
        _dispatch(() => _clientSession!.assignFaction(factionId));
      }
      return;
    }
    _apply(() => _state = Lobby.assignFaction(_state, playerId, factionId));
  }

  /// Sets [playerId]'s own readiness to [ready].
  void setReady(String playerId, bool ready) {
    if (isNetworked) {
      if (playerId != _localPlayerId) {
        _setError('You can only change your own readiness.');
        return;
      }
      if (_hostSession != null) {
        _dispatch(() => _hostSession.setReady(_localPlayerId, ready));
      } else {
        _dispatch(() => _clientSession!.setReady(ready));
      }
      return;
    }
    _apply(() => _state = Lobby.setReady(_state, playerId, ready));
  }

  /// Removes [playerId] from the lobby. Host-only; closing the lobby when the
  /// last player leaves.
  void removePlayer(String playerId) {
    if (_hostSession != null) {
      _dispatch(() => _hostSession.removePlayer(_localPlayerId, playerId));
      return;
    }
    if (_clientSession != null) {
      _setError('Only the host can remove players from the lobby.');
      return;
    }
    _apply(() => _state = Lobby.removePlayer(_state, _actingHostId, playerId));
  }

  /// Closes the lobby synchronously in local preview mode.
  ///
  /// Networked callers should await [closeLobbyAsync] or [leaveLobbyAsync].
  void closeLobby() {
    if (isNetworked) {
      unawaited(closeLobbyAsync());
      return;
    }
    _apply(() => _state = Lobby.close(_state, _actingHostId));
  }

  /// Closes a hosted lobby or leaves a joined lobby, awaiting shutdown.
  Future<bool> closeLobbyAsync() async {
    if (_hostSession != null) {
      _closingIntentionally = true;
      _error = null;
      _pending = true;
      notifyListeners();
      final result = await _hostSession.closeLobby(_localPlayerId);
      _pending = false;
      if (!result.accepted) {
        _closingIntentionally = false;
        _error = result.error?.message ?? 'The lobby could not be closed.';
        notifyListeners();
        return false;
      }
      notifyListeners();
      return true;
    }
    if (_clientSession != null) return leaveLobbyAsync();
    closeLobby();
    return _error == null && isClosed;
  }

  /// Leaves the remote host's lobby cleanly from a client.
  Future<bool> leaveLobbyAsync() async {
    if (_clientSession == null) {
      closeLobby();
      return _error == null && isClosed;
    }
    _closingIntentionally = true;
    _pending = true;
    notifyListeners();
    await _clientSession.disconnect();
    _pending = false;
    _state = _state.copyWith(status: LobbyStatus.closed);
    notifyListeners();
    return true;
  }

  /// Starts the game. Local preview mode runs synchronously and returns the
  /// initialized [GameState] or `null` on failure.
  GameState? startGame() {
    if (isNetworked) {
      _setError('Use startGameAsync for a networked lobby.');
      return null;
    }
    _error = null;
    try {
      final result = Lobby.start(_state, _actingHostId);
      final gameState = GameInitializer.initialize(result.configuration);
      _state = result.lobbyState;
      _startedGameState = gameState;
      notifyListeners();
      return gameState;
    } on LobbyException catch (error) {
      _error = error.message;
    } on GameSetupException catch (error) {
      _error = error.message;
    }
    notifyListeners();
    return null;
  }

  /// Requests the host start the game and waits for the authoritative state.
  Future<GameState?> startGameAsync() async {
    if (_hostSession == null) {
      if (_clientSession != null) {
        _setError('Only the host can start the game.');
        return null;
      }
      return startGame();
    }
    _error = null;
    _pending = true;
    notifyListeners();
    final result = await _hostSession.startGame(_localPlayerId);
    _pending = false;
    if (!result.accepted) {
      _error = result.error?.message ?? 'The game could not be started.';
      notifyListeners();
      return null;
    }
    _startedGameState = result.gameState;
    notifyListeners();
    return result.gameState;
  }

  /// Disposes networked resources that were never handed off to gameplay.
  @override
  void dispose() {
    _disposed = true;
    unawaited(_eventSubscription?.cancel());
    if (_startedGameState == null) {
      final host = _hostSession;
      final client = _clientSession;
      if (host != null) {
        unawaited(host.dispose());
      } else if (client != null) {
        unawaited(client.dispose());
      }
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // Network event handling

  void _handleNetworkEvent(MultiplayerEvent event) {
    if (_disposed) return;
    switch (event) {
      case ClientWelcomeEvent(:final lobbyState):
        _state = lobbyState;
      case LobbyUpdatedEvent(:final lobbyState):
        _state = lobbyState;
      case GameStartedEvent(:final lobbyState, :final gameState):
        _state = lobbyState;
        _startedGameState = gameState;
      case GameUpdatedEvent():
        // Lobby screen ignores in-game snapshots.
        return;
      case MultiplayerErrorEvent(:final error):
        _error = error.message;
      case SessionEndedEvent():
        if (_closingIntentionally) return;
        _sessionEnded = event;
        _error = event.message;
    }
    notifyListeners();
  }

  void _dispatch(Future<MultiplayerOperationResult> Function() request) {
    _error = null;
    _pending = true;
    notifyListeners();
    unawaited(
      request()
          .then((result) {
            if (_disposed) return;
            _pending = false;
            if (!result.accepted) {
              _error = result.error?.message ?? result.message;
            }
            notifyListeners();
          })
          .catchError((Object error) {
            if (_disposed) return;
            _pending = false;
            _error = 'The request failed: $error';
            notifyListeners();
          }),
    );
  }

  void _setError(String message) {
    _error = message;
    notifyListeners();
  }

  /// Applies [mutation], clearing any prior error and notifying listeners.
  void _apply(void Function() mutation) {
    _error = null;
    try {
      mutation();
    } on LobbyException catch (error) {
      _error = error.message;
    }
    notifyListeners();
  }

  /// Human readable summary of why the lobby cannot start right now, or `null`
  /// when it can.
  String? get startBlocker {
    if (_error != null) return _error;
    if (_state.status == LobbyStatus.started) {
      return 'The lobby has already started.';
    }
    if (_state.status == LobbyStatus.closed) {
      return 'The lobby is closed.';
    }
    if (isClient) {
      if (!canStart) {
        final missing = _state.players
            .where((player) => !player.ready || player.factionId == null)
            .map((player) => player.displayName)
            .toList();
        if (playerCount < LobbySettings.minPlayers) {
          return 'Waiting for at least ${LobbySettings.minPlayers} players.';
        }
        if (missing.isNotEmpty) {
          return 'Waiting for ${missing.join(', ')} to choose a faction and '
              'ready up.';
        }
      }
      return 'Waiting for the host to start the game.';
    }
    if (!canStart) {
      if (playerCount < LobbySettings.minPlayers) {
        return 'At least ${LobbySettings.minPlayers} players are required to start.';
      }
      final notReady = _state.players
          .where((player) => !player.ready || player.factionId == null)
          .map((player) => player.displayName)
          .toList();
      if (notReady.isNotEmpty) {
        return '${notReady.join(', ')} ${notReady.length == 1 ? 'is' : 'are'} not ready or missing a faction.';
      }
      return AppStrings.lobbyStartDisabled;
    }
    return null;
  }
}
