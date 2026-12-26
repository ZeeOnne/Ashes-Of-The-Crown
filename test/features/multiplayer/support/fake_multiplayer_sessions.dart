import 'dart:async';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';

/// In-memory [MultiplayerSessionFactory] for widget tests.
///
/// Widget tests run under fake async, where real sockets would hang. This fake
/// mirrors the authoritative host rules (through [HostedGameSession]) so lobby
/// screens, live broadcasts, start transitions and session-ended handling can
/// be exercised deterministically without touching TCP.
class FakeMultiplayerSessionFactory implements MultiplayerSessionFactory {
  FakeMultiplayerSessionFactory({
    this.hostAddresses = const <String>['192.168.1.50'],
    this.hostStartResult,
    this.connectResult,
    this.connectDelay = Duration.zero,
  });

  final List<String> hostAddresses;
  final MultiplayerOperationResult? hostStartResult;
  final MultiplayerOperationResult? connectResult;
  final Duration connectDelay;

  FakeHostSession? lastHost;
  final List<int> requestedPorts = <int>[];

  @override
  MultiplayerHostSession createHost({
    required LobbyCreationConfig config,
    int port = defaultLanPort,
  }) {
    requestedPorts.add(port);
    final host = FakeHostSession(
      config: config,
      port: port,
      addresses: hostAddresses,
      startResult: hostStartResult,
    );
    lastHost = host;
    return host;
  }

  @override
  MultiplayerClientSession createClient() => FakeClientSession(
    factory: this,
    connectResult: connectResult,
    connectDelay: connectDelay,
  );
}

class FakeHostSession implements MultiplayerHostSession {
  FakeHostSession({
    required this.config,
    required int port,
    required this.addresses,
    this.startResult,
  }) : _requestedPort = port,
       _session = HostedGameSession(Lobby.create(config));

  final LobbyCreationConfig config;
  final HostedGameSession _session;
  final MultiplayerOperationResult? startResult;
  final int _requestedPort;

  @override
  final List<String> addresses;
  final StreamController<MultiplayerEvent> _events =
      StreamController<MultiplayerEvent>.broadcast(sync: true);
  final List<FakeClientSession> _clients = <FakeClientSession>[];

  int? _boundPort;
  bool _running = false;
  bool _disposed = false;
  int _nextGuestNumber = 0;

  @override
  String get localPlayerId => config.hostId;

  @override
  LobbyState get lobbyState => _session.lobbyState;

  @override
  GameState? get gameState => _session.gameState;

  @override
  bool get isRunning => _running;

  @override
  int? get port => _boundPort;

  @override
  Stream<MultiplayerEvent> get events => _events.stream;

  @override
  Future<MultiplayerOperationResult> start() async {
    if (_disposed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.internalError,
        'The LAN server has already been stopped.',
      );
    }
    if (_running) {
      return const MultiplayerOperationResult.accepted(
        'The LAN server is already running.',
      );
    }
    final configured = startResult;
    if (configured != null && !configured.accepted) return configured;
    _running = true;
    _boundPort = _requestedPort == 0 ? defaultLanPort : _requestedPort;
    return MultiplayerOperationResult.accepted(
      'LAN server listening on port $_boundPort.',
    );
  }

  @override
  Future<MultiplayerOperationResult> assignFaction(
    String actorId,
    FactionId factionId,
  ) async {
    final guard = _hostGuard(actorId);
    if (guard != null) return guard;
    try {
      _session.assignFaction(actorId, factionId);
    } on LobbyException catch (error) {
      return _fromLobbyException(error);
    }
    _emitLobbyUpdated();
    return const MultiplayerOperationResult.accepted('Faction selected.');
  }

  @override
  Future<MultiplayerOperationResult> setReady(
    String actorId,
    bool ready,
  ) async {
    final guard = _hostGuard(actorId);
    if (guard != null) return guard;
    try {
      _session.setReady(actorId, ready);
    } on LobbyException catch (error) {
      return _fromLobbyException(error);
    }
    _emitLobbyUpdated();
    return const MultiplayerOperationResult.accepted();
  }

  @override
  Future<MultiplayerOperationResult> updateSettings(
    String actorId,
    LobbySettings settings,
  ) async {
    final guard = _hostGuard(actorId);
    if (guard != null) return guard;
    try {
      _session.updateSettings(actorId, settings);
    } on LobbyException catch (error) {
      return _fromLobbyException(error);
    }
    _emitLobbyUpdated();
    return const MultiplayerOperationResult.accepted('Lobby settings updated.');
  }

  @override
  Future<MultiplayerOperationResult> removePlayer(
    String actorId,
    String playerId,
  ) async {
    final guard = _hostGuard(actorId);
    if (guard != null) return guard;
    try {
      _session.removePlayer(actorId, playerId);
    } on LobbyException catch (error) {
      return _fromLobbyException(error);
    }
    FakeClientSession? removed;
    for (final client in _clients) {
      if (client.localPlayerId == playerId) removed = client;
    }
    if (removed != null) {
      _clients.remove(removed);
      removed._onHostEvent(
        const SessionEndedEvent(
          message: 'The host removed you from the lobby.',
          byHost: true,
          connectionLost: false,
        ),
      );
    }
    _emitLobbyUpdated();
    return const MultiplayerOperationResult.accepted('Player removed.');
  }

  @override
  Future<MultiplayerGameStartResult> startGame(String actorId) async {
    if (actorId != localPlayerId) {
      return const MultiplayerGameStartResult.rejected(
        NetworkError(
          NetworkErrorCode.unauthorized,
          'Only the host can start the game.',
        ),
      );
    }
    final GameState game;
    try {
      game = _session.startGame(actorId);
    } on LobbyException catch (error) {
      return MultiplayerGameStartResult.rejected(
        NetworkError(_lobbyCode(error.error), error.message),
      );
    } on GameSetupException catch (error) {
      return MultiplayerGameStartResult.rejected(
        NetworkError(NetworkErrorCode.invalidSettings, error.message),
      );
    } on HostedSessionException catch (error) {
      return MultiplayerGameStartResult.rejected(
        NetworkError(error.code, error.message),
      );
    }
    final event = GameStartedEvent(
      lobbyState: _session.lobbyState,
      gameState: game,
    );
    _events.add(event);
    _notifyClients(event);
    return MultiplayerGameStartResult.accepted(game);
  }

  @override
  Future<MultiplayerOperationResult> closeLobby(String actorId) async {
    final guard = _hostGuard(actorId);
    if (guard != null) return guard;
    if (_disposed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.internalError,
        'The LAN server has already been stopped.',
      );
    }
    try {
      _session.closeLobby(actorId);
    } on LobbyException catch (error) {
      return _fromLobbyException(error);
    }
    _running = false;
    _emitLobbyUpdated();
    const ended = SessionEndedEvent(
      message: 'The host closed the lobby.',
      byHost: true,
      connectionLost: false,
    );
    _notifyClients(ended);
    _events.add(ended);
    return const MultiplayerOperationResult.accepted('Lobby closed.');
  }

  @override
  Future<MultiplayerOperationResult> submitGameCommand(
    String actorId,
    GameCommandRequest request,
  ) async {
    final guard = _hostGuard(actorId);
    if (guard != null) return guard;
    return _applyCommand(actorId, request);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _running = false;
    const ended = SessionEndedEvent(
      message: 'The host closed the session.',
      byHost: true,
      connectionLost: false,
    );
    _notifyClients(ended);
    _clients.clear();
    await _events.close();
  }

  // ---------------------------------------------------------------------
  // In-memory client plumbing

  String _registerGuest(FakeClientSession client, String displayName) {
    _nextGuestNumber++;
    final id = 'player-$_nextGuestNumber';
    _clients.add(client);
    try {
      _session.addPlayer(id, displayName);
    } on LobbyException {
      _clients.remove(client);
      rethrow;
    }
    return id;
  }

  void _broadcastInitialLobby() {
    final state = _session.lobbyState;
    final event = LobbyUpdatedEvent(state);
    _events.add(event);
    _notifyClients(event);
  }

  void _removeGuest(FakeClientSession client) {
    _clients.remove(client);
    final id = client.localPlayerId;
    if (id == null || _disposed || !_running) return;
    try {
      if (_session.removeDisconnectedPlayer(id)) {
        _emitLobbyUpdated();
      }
    } catch (_) {
      // The lobby may already be closed or past the waiting phase.
    }
  }

  MultiplayerOperationResult _guestMutation(
    void Function() mutation,
    String message,
  ) {
    try {
      mutation();
    } on LobbyException catch (error) {
      return _fromLobbyException(error);
    }
    _emitLobbyUpdated();
    return MultiplayerOperationResult.accepted(message);
  }

  MultiplayerOperationResult _applyCommand(
    String actorId,
    GameCommandRequest request,
  ) {
    try {
      final outcome = _session.submitGameCommand(actorId, request);
      final event = GameUpdatedEvent(outcome.state);
      _events.add(event);
      _notifyClients(event);
      return MultiplayerOperationResult.accepted(outcome.message);
    } on GameCommandException catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.outOfTurn,
        error.message,
      );
    } on ConstructionException catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.invalidAction,
        error.message,
      );
    } on PoliticalException catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        error.error == PoliticalError.notActivePlayer
            ? NetworkErrorCode.outOfTurn
            : NetworkErrorCode.invalidAction,
        error.message,
      );
    } on HostedSessionException catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        error.code,
        error.message,
      );
    } on LobbyException catch (error) {
      return _fromLobbyException(error);
    }
  }

  void _emitLobbyUpdated() {
    final state = _session.lobbyState;
    final event = LobbyUpdatedEvent(state);
    _events.add(event);
    _notifyClients(event);
  }

  void _notifyClients(MultiplayerEvent event) {
    for (final client in _clients.toList()) {
      client._onHostEvent(event);
    }
  }

  MultiplayerOperationResult? _hostGuard(String actorId) {
    if (actorId == localPlayerId) return null;
    return MultiplayerOperationResult.rejectedMessage(
      NetworkErrorCode.unauthorized,
      'Only the host can perform that action.',
    );
  }

  MultiplayerOperationResult _fromLobbyException(LobbyException error) =>
      MultiplayerOperationResult.rejectedMessage(
        _lobbyCode(error.error),
        error.message,
      );
}

class FakeClientSession implements MultiplayerClientSession {
  FakeClientSession({
    required this.factory,
    this.connectResult,
    this.connectDelay = Duration.zero,
  });

  final FakeMultiplayerSessionFactory factory;
  final MultiplayerOperationResult? connectResult;
  final Duration connectDelay;

  final StreamController<MultiplayerEvent> _events =
      StreamController<MultiplayerEvent>.broadcast(sync: true);
  FakeHostSession? _host;
  String? _localPlayerId;
  LobbyState? _lobbyState;
  GameState? _gameState;
  String? _remoteHost;
  int? _remotePort;
  bool _connected = false;
  bool _disposed = false;

  @override
  String? get localPlayerId => _localPlayerId;

  @override
  LobbyState? get lobbyState => _lobbyState;

  @override
  GameState? get gameState => _gameState;

  @override
  bool get isConnected => _connected;

  @override
  String? get remoteHost => _remoteHost;

  @override
  int? get remotePort => _remotePort;

  @override
  Stream<MultiplayerEvent> get events => _events.stream;

  @override
  Future<MultiplayerOperationResult> connect({
    required String host,
    required int port,
    required String displayName,
  }) async {
    if (connectDelay > Duration.zero) {
      await Future<void>.delayed(connectDelay);
    }
    final configured = connectResult;
    if (configured != null && !configured.accepted) return configured;
    final target = factory.lastHost;
    if (target == null || !target.isRunning) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Could not connect to $host:$port. Make sure the host has started a '
        'lobby and both PCs share a reachable local network.',
      );
    }
    final name = displayName.trim();
    final String id;
    try {
      id = target._registerGuest(this, name);
    } on LobbyException catch (error) {
      return target._fromLobbyException(error);
    }
    _host = target;
    _localPlayerId = id;
    _remoteHost = host;
    _remotePort = port;
    _lobbyState = target.lobbyState;
    _connected = true;
    if (!_events.isClosed) {
      _events.add(
        ClientWelcomeEvent(playerId: id, lobbyState: target.lobbyState),
      );
    }
    target._broadcastInitialLobby();
    return const MultiplayerOperationResult.accepted('Joined the lobby.');
  }

  @override
  Future<MultiplayerOperationResult> assignFaction(FactionId factionId) {
    final host = _host;
    final id = _localPlayerId;
    if (!_connected || host == null || id == null) {
      return Future.value(_notConnected());
    }
    return Future.value(
      host._guestMutation(
        () => host._session.assignFaction(id, factionId),
        'Faction selected.',
      ),
    );
  }

  @override
  Future<MultiplayerOperationResult> setReady(bool ready) {
    final host = _host;
    final id = _localPlayerId;
    if (!_connected || host == null || id == null) {
      return Future.value(_notConnected());
    }
    return Future.value(
      host._guestMutation(() => host._session.setReady(id, ready), ''),
    );
  }

  @override
  Future<MultiplayerOperationResult> submitGameCommand(
    GameCommandRequest request,
  ) {
    final host = _host;
    final id = _localPlayerId;
    if (!_connected || host == null || id == null) {
      return Future.value(_notConnected());
    }
    return Future.value(host._applyCommand(id, request));
  }

  @override
  Future<void> disconnect() async {
    if (!_connected && _host == null) return;
    final host = _host;
    _connected = false;
    _host = null;
    host?._removeGuest(this);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    await disconnect();
    _disposed = true;
    await _events.close();
  }

  void _onHostEvent(MultiplayerEvent event) {
    if (_disposed || _events.isClosed) return;
    switch (event) {
      case LobbyUpdatedEvent(:final lobbyState):
        _lobbyState = lobbyState;
      case GameStartedEvent(:final lobbyState, :final gameState):
        _lobbyState = lobbyState;
        _gameState = gameState;
      case GameUpdatedEvent(:final gameState):
        _gameState = gameState;
      case SessionEndedEvent():
        _connected = false;
        _host = null;
      case ClientWelcomeEvent():
      case MultiplayerErrorEvent():
        break;
    }
    _events.add(event);
  }

  MultiplayerOperationResult _notConnected() =>
      MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'Not connected to a host.',
      );
}

NetworkErrorCode _lobbyCode(LobbyError error) {
  switch (error) {
    case LobbyError.invalidPlayerCount:
    case LobbyError.invalidSettings:
      return NetworkErrorCode.invalidSettings;
    case LobbyError.invalidPlayerProfile:
      return NetworkErrorCode.invalidPlayerProfile;
    case LobbyError.duplicatePlayerId:
      return NetworkErrorCode.invalidIdentity;
    case LobbyError.duplicateFaction:
      return NetworkErrorCode.duplicateFaction;
    case LobbyError.playerNotFound:
      return NetworkErrorCode.playerNotFound;
    case LobbyError.notHost:
      return NetworkErrorCode.unauthorized;
    case LobbyError.lobbyStartedOrClosed:
      return NetworkErrorCode.lobbyStartedOrClosed;
    case LobbyError.lobbyFull:
      return NetworkErrorCode.lobbyFull;
    case LobbyError.missingFaction:
    case LobbyError.playerNotReady:
    case LobbyError.cannotStart:
      return NetworkErrorCode.lobbyNotReady;
  }
}
