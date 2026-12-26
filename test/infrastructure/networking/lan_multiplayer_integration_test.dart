import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/lan_client_connection.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/lan_host_server.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/message_framer.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/protocol.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/serialization.dart';
import 'package:flutter_test/flutter_test.dart';

LobbyCreationConfig _hostConfig({int maxPlayers = 4}) => LobbyCreationConfig(
  lobbyId: 'lan-lobby',
  hostId: 'host',
  hostDisplayName: 'Host',
  hostFactionId: FactionId.houseValtherion,
  maxPlayers: maxPlayers,
  difficulty: GameDifficulty.medium,
  seed: 2026,
);

Future<LanHostServer> _startHost({int maxPlayers = 4}) async {
  final host = LanHostServer(
    config: _hostConfig(maxPlayers: maxPlayers),
    requestedPort: 0,
  );
  addTearDown(host.dispose);
  final result = await host.start();
  expect(result.accepted, isTrue, reason: result.message);
  return host;
}

Future<LanClientConnection> _connectClient(
  LanHostServer host, {
  String name = 'Guest',
}) async {
  final client = LanClientConnection(
    connectTimeout: const Duration(seconds: 4),
    requestTimeout: const Duration(seconds: 4),
  );
  addTearDown(client.dispose);
  final result = await client.connect(
    host: '127.0.0.1',
    port: host.port!,
    displayName: name,
  );
  expect(
    result.accepted,
    isTrue,
    reason: result.error?.message ?? result.message,
  );
  return client;
}

Future<void> _waitFor(
  bool Function() condition, {
  String? reason,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail(reason ?? 'Condition was not met within $timeout.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

class _EventRecorder {
  _EventRecorder(Stream<MultiplayerEvent> stream) {
    _subscription = stream.listen(_events.add);
  }

  final List<MultiplayerEvent> _events = <MultiplayerEvent>[];
  late final StreamSubscription<MultiplayerEvent> _subscription;

  T? last<T extends MultiplayerEvent>() {
    for (final event in _events.reversed) {
      if (event is T) return event;
    }
    return null;
  }

  Future<void> cancel() => _subscription.cancel();
}

/// A raw socket peer used to exercise protocol-level validation that the typed
/// client would never send.
class _RawPeer {
  _RawPeer._(this._socket) {
    _subscription = _socket.listen(
      _onData,
      onError: (Object error, StackTrace _) {
        _error = error;
        _finish();
      },
      onDone: _finish,
      cancelOnError: true,
    );
  }

  static Future<_RawPeer> connect(int port) async {
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
      timeout: const Duration(seconds: 4),
    );
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {
      // Optional socket option.
    }
    return _RawPeer._(socket);
  }

  final Socket _socket;
  StreamSubscription<Uint8List>? _subscription;
  final MessageFramer _framer = MessageFramer();
  final List<ProtocolMessage> _received = <ProtocolMessage>[];
  final List<void Function()> _waiters = <void Function()>[];
  final Completer<void> _closed = Completer<void>();
  Object? _error;

  void _onData(Uint8List data) {
    try {
      for (final frame in _framer.addChunk(data)) {
        _received.add(ProtocolCodec.decode(frame));
      }
    } catch (error) {
      _error = error;
    }
    _notify();
  }

  void _finish() {
    if (!_closed.isCompleted) _closed.complete();
    _notify();
  }

  void _notify() {
    for (final waiter in _waiters.toList()) {
      waiter();
    }
  }

  Future<void> send(ProtocolMessage message) async {
    _socket.add(MessageFramer.encodeFrame(ProtocolCodec.encode(message)));
    await _socket.flush();
  }

  Future<void> sendBytes(List<int> bytes) async {
    _socket.add(bytes);
    await _socket.flush();
  }

  Future<ProtocolMessage> next({
    bool Function(ProtocolMessage message)? where,
    Duration timeout = const Duration(seconds: 4),
  }) {
    final matches = where ?? (_) => true;
    for (var i = 0; i < _received.length; i++) {
      if (matches(_received[i])) {
        return Future<ProtocolMessage>.value(_received.removeAt(i));
      }
    }
    if (_error != null) return Future<ProtocolMessage>.error(_error!);
    if (_closed.isCompleted) {
      return Future<ProtocolMessage>.error(
        StateError('Socket closed before the expected message arrived.'),
      );
    }
    final completer = Completer<ProtocolMessage>();
    late void Function() waiter;
    waiter = () {
      for (var i = 0; i < _received.length; i++) {
        if (matches(_received[i])) {
          _waiters.remove(waiter);
          if (!completer.isCompleted) {
            completer.complete(_received.removeAt(i));
          }
          return;
        }
      }
      if (_error != null && !completer.isCompleted) {
        _waiters.remove(waiter);
        completer.completeError(_error!);
      } else if (_closed.isCompleted && !completer.isCompleted) {
        _waiters.remove(waiter);
        completer.completeError(
          StateError('Socket closed before the expected message arrived.'),
        );
      }
    };
    _waiters.add(waiter);
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _waiters.remove(waiter);
        throw TimeoutException('Timed out waiting for a host message.');
      },
    );
  }

  Future<ProtocolMessage> nextOfType(ProtocolMessageType type) =>
      next(where: (message) => message.type == type);

  Future<ProtocolMessage> nextReply(String replyTo) =>
      next(where: (message) => message.replyTo == replyTo);

  Future<ProtocolMessage> nextReplyOfType(
    String replyTo,
    ProtocolMessageType type,
  ) => next(
    where: (message) => message.replyTo == replyTo && message.type == type,
  );

  Future<void> get closed => _closed.future.timeout(
    const Duration(seconds: 4),
    onTimeout: () =>
        throw TimeoutException('Timed out waiting for the peer to close.'),
  );

  Future<void> close() async {
    final subscription = _subscription;
    _subscription = null;
    try {
      await subscription?.cancel();
    } catch (_) {
      // Ignore cancellation failures while closing a test peer.
    }
    try {
      _socket.destroy();
    } catch (_) {
      // Ignore destruction failures while closing a test peer.
    }
    _finish();
  }
}

Future<_RawPeer> _connectRaw(LanHostServer host) async {
  final peer = await _RawPeer.connect(host.port!);
  addTearDown(peer.close);
  return peer;
}

void main() {
  group('LAN host lifecycle', () {
    test(
      'start binds an ephemeral port, exposes LAN info and stops cleanly',
      () async {
        final host = await _startHost();

        expect(host.isRunning, isTrue);
        expect(host.port, isNotNull);
        expect(host.port!, greaterThan(0));
        expect(host.addresses, isNotEmpty);
        expect(host.localPlayerId, 'host');
        expect(host.lobbyState.lobbyId, 'lan-lobby');
        final boundPort = host.port!;

        final again = await host.start();
        expect(again.accepted, isTrue);
        expect(again.message, contains('already running'));
        expect(host.port, boundPort);

        await host.dispose();
        expect(host.isRunning, isFalse);
        await host.dispose();

        final afterStop = await host.start();
        expect(afterStop.accepted, isFalse);
        expect(afterStop.error!.code, NetworkErrorCode.internalError);

        final lateClient = LanClientConnection(
          connectTimeout: const Duration(seconds: 2),
        );
        addTearDown(lateClient.dispose);
        final connect = await lateClient.connect(
          host: '127.0.0.1',
          port: boundPort,
          displayName: 'Late Guest',
        );
        expect(connect.accepted, isFalse);
        expect(connect.error!.code, NetworkErrorCode.connectionFailed);
      },
    );

    test('rejects a port that is already in use with a clear error', () async {
      final host = await _startHost();
      final second = LanHostServer(
        config: _hostConfig(),
        requestedPort: host.port!,
      );
      addTearDown(second.dispose);

      final result = await second.start();

      expect(result.accepted, isFalse);
      expect(result.error!.code, NetworkErrorCode.connectionFailed);
      expect(result.message, contains('Could not open TCP port ${host.port}'));
      expect(second.isRunning, isFalse);
      expect(host.isRunning, isTrue);
    });
  });

  group('LAN client connection', () {
    test(
      'receives a server-assigned id and lobby snapshot; disconnect cleans up',
      () async {
        final host = await _startHost(maxPlayers: 4);
        final hostEvents = _EventRecorder(host.events);
        addTearDown(hostEvents.cancel);

        final client = LanClientConnection(
          connectTimeout: const Duration(seconds: 4),
          requestTimeout: const Duration(seconds: 4),
        );
        addTearDown(client.dispose);
        final clientEvents = _EventRecorder(client.events);
        addTearDown(clientEvents.cancel);

        final result = await client.connect(
          host: '127.0.0.1',
          port: host.port!,
          displayName: '  Guest One  ',
        );

        expect(result.accepted, isTrue);
        expect(client.isConnected, isTrue);
        expect(client.localPlayerId, 'player-1');
        expect(client.remoteHost, '127.0.0.1');
        expect(client.remotePort, host.port);
        expect(client.lobbyState, host.lobbyState);
        expect(host.lobbyState.playerCount, 2);
        expect(
          host.lobbyState.playerById('player-1')!.displayName,
          'Guest One',
        );

        final welcome = clientEvents.last<ClientWelcomeEvent>();
        expect(welcome, isNotNull);
        expect(welcome!.playerId, 'player-1');
        expect(welcome.lobbyState.playerById('player-1'), isNotNull);
        expect(hostEvents.last<LobbyUpdatedEvent>()!.lobbyState.playerCount, 2);

        await client.disconnect();
        expect(client.isConnected, isFalse);
        await _waitFor(
          () => host.lobbyState.playerById('player-1') == null,
          reason: 'The disconnected client was not removed from the lobby.',
        );
        expect(host.lobbyState.playerCount, 1);
        await _waitFor(
          () =>
              hostEvents.last<LobbyUpdatedEvent>()?.lobbyState.playerCount == 1,
        );
      },
    );

    test('validates inputs and reports unreachable hosts usefully', () async {
      final client = LanClientConnection(
        connectTimeout: const Duration(seconds: 2),
      );
      addTearDown(client.dispose);

      final emptyAddress = await client.connect(
        host: '   ',
        port: 40404,
        displayName: 'Guest',
      );
      expect(emptyAddress.accepted, isFalse);
      expect(emptyAddress.error!.code, NetworkErrorCode.connectionFailed);
      expect(emptyAddress.message, contains('IP address'));

      final badPort = await client.connect(
        host: '127.0.0.1',
        port: 0,
        displayName: 'Guest',
      );
      expect(badPort.accepted, isFalse);
      expect(badPort.error!.code, NetworkErrorCode.connectionFailed);
      expect(badPort.message, contains('Port must be'));

      final badName = await client.connect(
        host: '127.0.0.1',
        port: 40404,
        displayName: '   ',
      );
      expect(badName.accepted, isFalse);
      expect(badName.error!.code, NetworkErrorCode.invalidPlayerProfile);
      expect(badName.message, contains('ruler name'));

      // Reserve then release an ephemeral loopback port so nothing listens.
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final unusedPort = probe.port;
      await probe.close();

      final unreachable = await client.connect(
        host: '127.0.0.1',
        port: unusedPort,
        displayName: 'Guest',
      );
      expect(unreachable.accepted, isFalse);
      expect(unreachable.error!.code, NetworkErrorCode.connectionFailed);
      expect(unreachable.message, isNotEmpty);
      expect(client.isConnected, isFalse);

      // A failed attempt does not poison the client for a later host.
      final host = await _startHost();
      final joined = await client.connect(
        host: '127.0.0.1',
        port: host.port!,
        displayName: 'Guest',
      );
      expect(joined.accepted, isTrue);
      expect(client.localPlayerId, 'player-1');
    });

    test('can retry after a join timeout against a silent listener', () async {
      final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final accepted = <Socket>[];
      final silentSubscription = silent.listen(accepted.add);
      addTearDown(() async {
        await silentSubscription.cancel();
        for (final socket in accepted) {
          socket.destroy();
        }
        await silent.close();
      });

      final client = LanClientConnection(
        connectTimeout: const Duration(milliseconds: 250),
        requestTimeout: const Duration(seconds: 2),
      );
      addTearDown(client.dispose);

      final timedOut = await client.connect(
        host: '127.0.0.1',
        port: silent.port,
        displayName: 'Guest',
      );
      expect(timedOut.accepted, isFalse);
      expect(timedOut.error!.code, NetworkErrorCode.timeout);
      expect(timedOut.message, contains('did not answer'));
      expect(client.isConnected, isFalse);

      // The same connection object can join a real host afterwards.
      final host = await _startHost();
      final joined = await client.connect(
        host: '127.0.0.1',
        port: host.port!,
        displayName: 'Guest',
      );
      expect(joined.accepted, isTrue);
      expect(client.isConnected, isTrue);
      expect(client.localPlayerId, 'player-1');
      expect(host.lobbyState.playerById('player-1')!.displayName, 'Guest');
    });

    test('enforces lobby capacity and turns away extra clients', () async {
      final host = await _startHost(maxPlayers: 2);
      final first = await _connectClient(host, name: 'First');
      expect(host.lobbyState.playerCount, 2);

      final second = LanClientConnection(
        connectTimeout: const Duration(seconds: 3),
      );
      addTearDown(second.dispose);
      final rejected = await second.connect(
        host: '127.0.0.1',
        port: host.port!,
        displayName: 'Second',
      );

      expect(rejected.accepted, isFalse);
      expect(rejected.error!.code, NetworkErrorCode.lobbyFull);
      expect(rejected.message, contains('full'));
      expect(second.isConnected, isFalse);
      expect(first.isConnected, isTrue);
      expect(host.lobbyState.playerCount, 2);

      final firstId = first.localPlayerId!;
      await first.disconnect();
      await _waitFor(
        () => host.lobbyState.playerById(firstId) == null,
        reason: 'The first guest was not removed after leaving.',
      );

      final third = await _connectClient(host, name: 'Third');
      expect(host.lobbyState.playerCount, 2);
      expect(third.localPlayerId, isNot(firstId));
      expect(third.localPlayerId, isNot(host.localPlayerId));
    });

    test(
      'disconnect cleanup also works when the lobby is readyToStart',
      () async {
        final host = await _startHost(maxPlayers: 3);
        final client = await _connectClient(host, name: 'Guest');
        final clientId = client.localPlayerId!;
        expect(
          (await client.assignFaction(FactionId.houseDravenhold)).accepted,
          isTrue,
        );
        expect((await client.setReady(true)).accepted, isTrue);
        expect(
          (await host.setReady(host.localPlayerId, true)).accepted,
          isTrue,
        );
        expect(host.lobbyState.status, LobbyStatus.readyToStart);

        await client.disconnect();

        await _waitFor(
          () => host.lobbyState.playerById(clientId) == null,
          reason: 'A client disconnecting from a readyToStart lobby stayed.',
        );
        expect(host.lobbyState.playerCount, 1);
        expect(host.lobbyState.status, LobbyStatus.waiting);
      },
    );
  });

  group('LAN lobby authority and security', () {
    test(
      'broadcasts faction uniqueness, readiness and settings to all clients',
      () async {
        final host = await _startHost(maxPlayers: 4);
        final first = await _connectClient(host, name: 'First');
        final second = await _connectClient(host, name: 'Second');
        final firstId = first.localPlayerId!;
        final secondId = second.localPlayerId!;
        expect(firstId, 'player-1');
        expect(secondId, 'player-2');
        await _waitFor(
          () => first.lobbyState!.playerCount == 3,
          reason: 'The first guest did not receive the second join broadcast.',
        );
        expect(
          first.lobbyState!.players.map((player) => player.playerId),
          containsAll([host.localPlayerId, firstId, secondId]),
        );
        expect(second.lobbyState!.playerCount, 3);

        final assigned = await first.assignFaction(FactionId.houseDravenhold);
        expect(assigned.accepted, isTrue);
        await _waitFor(
          () =>
              second.lobbyState!.playerById(firstId)!.factionId ==
              FactionId.houseDravenhold,
        );
        expect(
          host.lobbyState.playerById(firstId)!.factionId,
          FactionId.houseDravenhold,
        );

        final duplicate = await second.assignFaction(FactionId.houseDravenhold);
        expect(duplicate.accepted, isFalse);
        expect(duplicate.error!.code, NetworkErrorCode.duplicateFaction);
        expect(duplicate.message, contains('already selected'));
        expect(host.lobbyState.playerById(secondId)!.factionId, isNull);
        expect(second.lobbyState!.playerById(secondId)!.factionId, isNull);

        final assignedSecond = await second.assignFaction(
          FactionId.houseElarion,
        );
        expect(assignedSecond.accepted, isTrue);
        await _waitFor(
          () =>
              first.lobbyState!.playerById(secondId)!.factionId ==
              FactionId.houseElarion,
        );

        final ready = await first.setReady(true);
        expect(ready.accepted, isTrue);
        await _waitFor(
          () =>
              second.lobbyState!.playerById(firstId)!.ready &&
              host.lobbyState.playerById(firstId)!.ready,
        );
        expect((await second.setReady(true)).accepted, isTrue);
        expect(
          (await host.setReady(host.localPlayerId, true)).accepted,
          isTrue,
        );
        await _waitFor(
          () =>
              host.lobbyState.status == LobbyStatus.readyToStart &&
              first.lobbyState!.status == LobbyStatus.readyToStart &&
              second.lobbyState!.status == LobbyStatus.readyToStart,
        );

        final settings = host.lobbyState.settings.copyWith(
          maxPlayers: 4,
          difficulty: GameDifficulty.hard,
          seed: 99,
        );
        final updated = await host.updateSettings(host.localPlayerId, settings);
        expect(updated.accepted, isTrue);
        await _waitFor(
          () =>
              first.lobbyState!.settings == settings &&
              second.lobbyState!.settings == settings,
        );
        expect(host.lobbyState.settings, settings);

        // Host API rejects remote actor ids for host-only operations.
        expect(
          (await host.updateSettings(firstId, settings)).error!.code,
          NetworkErrorCode.unauthorized,
        );
        expect(
          (await host.removePlayer(firstId, secondId)).error!.code,
          NetworkErrorCode.unauthorized,
        );
        expect(
          (await host.closeLobby(firstId)).error!.code,
          NetworkErrorCode.unauthorized,
        );
        final deniedStart = await host.startGame(firstId);
        expect(deniedStart.accepted, isFalse);
        expect(deniedStart.error!.code, NetworkErrorCode.unauthorized);
        expect(host.isRunning, isTrue);

        // A new guest may still join a readyToStart lobby with spare capacity.
        final third = await _connectClient(host, name: 'Third');
        final thirdId = third.localPlayerId!;
        await _waitFor(
          () =>
              host.lobbyState.playerCount == 4 &&
              host.lobbyState.status == LobbyStatus.waiting,
        );
        expect(host.lobbyState.playerById(thirdId)!.ready, isFalse);
        expect(host.lobbyState.canStart, isFalse);

        // Fill and ready up again, then verify the host can kick from
        // readyToStart and the removed client is told and disconnected.
        expect(
          (await third.assignFaction(FactionId.houseThornwyck)).accepted,
          isTrue,
        );
        expect((await third.setReady(true)).accepted, isTrue);
        expect(host.lobbyState.status, LobbyStatus.readyToStart);
        final thirdEvents = _EventRecorder(third.events);
        addTearDown(thirdEvents.cancel);

        final kicked = await host.removePlayer(host.localPlayerId, thirdId);
        expect(kicked.accepted, isTrue);
        expect(host.lobbyState.playerById(thirdId), isNull);
        expect(host.lobbyState.status, LobbyStatus.readyToStart);
        await _waitFor(() => thirdEvents.last<SessionEndedEvent>() != null);
        expect(
          thirdEvents.last<SessionEndedEvent>()!.message,
          'The host removed you from the lobby.',
        );
        await _waitFor(() => !third.isConnected);
      },
    );

    test('raw clients cannot spoof identity, replace state or invoke host-only actions', () async {
      final host = await _startHost(maxPlayers: 4);
      final peer = await _connectRaw(host);

      final spoofHello = ProtocolMessage.create(
        type: ProtocolMessageType.hello,
        senderId: 'player-1',
        payload: const <String, Object?>{'displayName': 'Mallory'},
      );
      await peer.send(spoofHello);
      final spoofError = await peer.nextReplyOfType(
        spoofHello.messageId,
        ProtocolMessageType.error,
      );
      expect(
        networkErrorFromPayload(spoofError.payload).code,
        NetworkErrorCode.invalidIdentity,
      );
      expect(host.lobbyState.playerCount, 1);

      final payloadHello = ProtocolMessage.create(
        type: ProtocolMessageType.hello,
        payload: const <String, Object?>{
          'displayName': 'Mallory',
          'playerId': 'host',
        },
      );
      await peer.send(payloadHello);
      final payloadError = await peer.nextReplyOfType(
        payloadHello.messageId,
        ProtocolMessageType.error,
      );
      expect(
        networkErrorFromPayload(payloadError.payload).code,
        NetworkErrorCode.invalidIdentity,
      );
      expect(host.lobbyState.playerCount, 1);

      // Any request before hello is rejected as unauthenticated.
      final unauthenticated = ProtocolMessage.create(
        type: ProtocolMessageType.setReady,
        payload: const <String, Object?>{'ready': true},
      );
      await peer.send(unauthenticated);
      final authError = await peer.nextReplyOfType(
        unauthenticated.messageId,
        ProtocolMessageType.error,
      );
      expect(
        networkErrorFromPayload(authError.payload).code,
        NetworkErrorCode.notAuthenticated,
      );

      final hello = ProtocolMessage.create(
        type: ProtocolMessageType.hello,
        payload: const <String, Object?>{'displayName': 'Raw Guest'},
      );
      await peer.send(hello);
      final welcome = await peer.nextReplyOfType(
        hello.messageId,
        ProtocolMessageType.welcome,
      );
      final id = welcome.payload['playerId'] as String;
      expect(id, 'player-1');
      expect(host.lobbyState.playerById(id)!.displayName, 'Raw Guest');
      final joinBroadcast = await peer.nextOfType(
        ProtocolMessageType.lobbyState,
      );
      expect(
        (joinBroadcast.payload['lobbyState']
            as Map<Object?, Object?>)['players'],
        hasLength(2),
      );

      Future<NetworkError> expectError(ProtocolMessage message) async {
        await peer.send(message);
        final error = await peer.nextReplyOfType(
          message.messageId,
          ProtocolMessageType.error,
        );
        return networkErrorFromPayload(error.payload);
      }

      final wrongSender = ProtocolMessage.create(
        type: ProtocolMessageType.setReady,
        senderId: 'host',
        payload: const <String, Object?>{'ready': true},
      );
      expect(
        (await expectError(wrongSender)).code,
        NetworkErrorCode.invalidIdentity,
      );

      final wrongSession = ProtocolMessage.create(
        type: ProtocolMessageType.assignFaction,
        sessionId: 'other-lobby',
        payload: const <String, Object?>{'factionId': 'houseElarion'},
      );
      expect(
        (await expectError(wrongSession)).code,
        NetworkErrorCode.invalidIdentity,
      );

      final wrongActor = ProtocolMessage.create(
        type: ProtocolMessageType.assignFaction,
        payload: const <String, Object?>{
          'factionId': 'houseElarion',
          'playerId': 'host',
        },
      );
      expect(
        (await expectError(wrongActor)).code,
        NetworkErrorCode.invalidIdentity,
      );
      expect(host.lobbyState.playerById(id)!.ready, isFalse);
      expect(host.lobbyState.playerById(id)!.factionId, isNull);

      // Host-only intents sent by a client are denied.
      final hostOnly = <ProtocolMessage>[
        ProtocolMessage.create(
          type: ProtocolMessageType.updateSettings,
          payload: const <String, Object?>{
            'maxPlayers': 2,
            'difficulty': 'hard',
            'seed': 1,
          },
        ),
        ProtocolMessage.create(type: ProtocolMessageType.removePlayer),
        ProtocolMessage.create(type: ProtocolMessageType.startGame),
        ProtocolMessage.create(type: ProtocolMessageType.closeLobby),
      ];
      for (final message in hostOnly) {
        final error = await expectError(message);
        expect(
          error.code,
          NetworkErrorCode.unauthorized,
          reason: message.type.name,
        );
      }
      expect(host.lobbyState.playerCount, 2);
      expect(host.lobbyState.status, LobbyStatus.waiting);
      expect(host.isRunning, isTrue);
      expect(host.gameState, isNull);

      // Clients cannot send state snapshots or host-to-client message types.
      final forbiddenTypes = <ProtocolMessage>[
        ProtocolMessage.create(
          type: ProtocolMessageType.lobbyState,
          payload: <String, Object?>{
            'lobbyState': LobbyCodec.toJson(Lobby.create(_hostConfig())),
          },
        ),
        ProtocolMessage.create(
          type: ProtocolMessageType.gameStarted,
          payload: const <String, Object?>{},
        ),
        ProtocolMessage.create(
          type: ProtocolMessageType.gameState,
          payload: const <String, Object?>{},
        ),
        ProtocolMessage.create(type: ProtocolMessageType.welcome),
        ProtocolMessage.create(type: ProtocolMessageType.commandResult),
        ProtocolMessage.create(type: ProtocolMessageType.error),
        ProtocolMessage.create(type: ProtocolMessageType.sessionEnded),
      ];
      for (final message in forbiddenTypes) {
        final error = await expectError(message);
        expect(
          error.code,
          NetworkErrorCode.unauthorized,
          reason: message.type.name,
        );
      }
      expect(host.lobbyState.playerCount, 2);
      expect(host.lobbyState.playerById(id)!.ready, isFalse);
      expect(host.gameState, isNull);

      // Malformed payload shapes are rejected as invalid messages.
      final badReady = ProtocolMessage.create(
        type: ProtocolMessageType.setReady,
        payload: const <String, Object?>{'ready': 'yes'},
      );
      expect(
        (await expectError(badReady)).code,
        NetworkErrorCode.invalidMessage,
      );
      final badFaction = ProtocolMessage.create(
        type: ProtocolMessageType.assignFaction,
        payload: const <String, Object?>{'factionId': 'houseUnknown'},
      );
      expect(
        (await expectError(badFaction)).code,
        NetworkErrorCode.invalidMessage,
      );
      final missingKind = ProtocolMessage.create(
        type: ProtocolMessageType.gameCommand,
        payload: const <String, Object?>{},
      );
      expect(
        (await expectError(missingKind)).code,
        NetworkErrorCode.invalidMessage,
      );
      final unknownKind = ProtocolMessage.create(
        type: ProtocolMessageType.gameCommand,
        payload: const <String, Object?>{'kind': 'dance'},
      );
      expect(
        (await expectError(unknownKind)).code,
        NetworkErrorCode.invalidMessage,
      );

      // The connection still works for a legitimate request afterwards.
      final readyMessage = ProtocolMessage.create(
        type: ProtocolMessageType.setReady,
        payload: const <String, Object?>{'ready': true},
      );
      await peer.send(readyMessage);
      final result = await peer.nextReplyOfType(
        readyMessage.messageId,
        ProtocolMessageType.commandResult,
      );
      expect(result.payload['accepted'], isTrue);
      expect(host.lobbyState.playerById(id)!.ready, isTrue);
    });

    test(
      'rejects unsupported protocol versions and malformed frames',
      () async {
        final host = await _startHost();

        final futurePeer = await _connectRaw(host);
        final futureHello = ProtocolMessage(
          type: ProtocolMessageType.hello,
          messageId: 'future-1',
          payload: const <String, Object?>{'displayName': 'Future'},
          version: multiplayerProtocolVersion + 1,
        );
        await futurePeer.send(futureHello);
        final versionError = await futurePeer.nextOfType(
          ProtocolMessageType.error,
        );
        expect(
          networkErrorFromPayload(versionError.payload).code,
          NetworkErrorCode.unsupportedVersion,
        );
        await futurePeer.closed;

        final garbagePeer = await _connectRaw(host);
        await garbagePeer.sendBytes(
          MessageFramer.encodeFrame(utf8.encode('{not valid json')),
        );
        final garbageError = await garbagePeer.nextOfType(
          ProtocolMessageType.error,
        );
        expect(
          networkErrorFromPayload(garbageError.payload).code,
          NetworkErrorCode.invalidMessage,
        );
        await garbagePeer.closed;

        final zeroPeer = await _connectRaw(host);
        await zeroPeer.sendBytes(const <int>[0, 0, 0, 0]);
        final zeroError = await zeroPeer.nextOfType(ProtocolMessageType.error);
        expect(
          networkErrorFromPayload(zeroError.payload).code,
          NetworkErrorCode.invalidMessage,
        );
        await zeroPeer.closed;

        final oversizedPeer = await _connectRaw(host);
        final header = ByteData(4)
          ..setUint32(0, MessageFramer.maxFrameBytes + 1, Endian.big);
        await oversizedPeer.sendBytes(header.buffer.asUint8List());
        final oversizedError = await oversizedPeer.nextOfType(
          ProtocolMessageType.error,
        );
        expect(
          networkErrorFromPayload(oversizedError.payload).code,
          NetworkErrorCode.invalidMessage,
        );
        await oversizedPeer.closed;

        expect(host.isRunning, isTrue);
        expect(host.lobbyState.playerCount, 1);
      },
    );
  });

  group('LAN gameplay authority', () {
    test(
      'host starts the game, validates commands and broadcasts accepted state',
      () async {
        final host = await _startHost(maxPlayers: 2);
        final client = await _connectClient(host, name: 'Guest');
        final clientId = client.localPlayerId!;
        final clientEvents = _EventRecorder(client.events);
        addTearDown(clientEvents.cancel);
        final hostEvents = _EventRecorder(host.events);
        addTearDown(hostEvents.cancel);

        expect(
          (await client.assignFaction(FactionId.houseDravenhold)).accepted,
          isTrue,
        );
        expect((await client.setReady(true)).accepted, isTrue);
        expect(
          (await host.setReady(host.localPlayerId, true)).accepted,
          isTrue,
        );
        expect(host.lobbyState.canStart, isTrue);

        final started = await host.startGame(host.localPlayerId);
        expect(started.accepted, isTrue);
        final initial = started.gameState!;
        expect(host.gameState, initial);
        await _waitFor(() => client.gameState == initial);
        expect(client.lobbyState!.status, LobbyStatus.started);
        final gameStarted = clientEvents.last<GameStartedEvent>();
        expect(gameStarted, isNotNull);
        expect(gameStarted!.gameState, initial);
        expect(gameStarted.lobbyState.status, LobbyStatus.started);
        expect(hostEvents.last<GameStartedEvent>()?.gameState, initial);

        final secondStart = await host.startGame(host.localPlayerId);
        expect(secondStart.accepted, isFalse);
        expect(secondStart.error!.code, NetworkErrorCode.lobbyStartedOrClosed);
        expect(secondStart.error!.message, contains('already started'));

        // Out-of-turn commands from the waiting client are rejected.
        final clientSettlement = initial.domainOf(clientId).settlements.single;
        final outOfTurn = await client.submitGameCommand(
          GameCommandRequest.constructBuilding(
            settlementId: clientSettlement.id,
            buildingType: BuildingType.lumberCamp,
          ),
        );
        expect(outOfTurn.accepted, isFalse);
        expect(outOfTurn.error!.code, NetworkErrorCode.outOfTurn);
        final outOfTurnEnd = await client.submitGameCommand(
          const GameCommandRequest.endTurn(),
        );
        expect(outOfTurnEnd.accepted, isFalse);
        expect(outOfTurnEnd.error!.code, NetworkErrorCode.outOfTurn);
        expect(host.gameState, initial);
        expect(client.gameState, initial);

        // The host acts on its own turn; every client sees the new snapshot.
        final hostSettlement = initial
            .domainOf(host.localPlayerId)
            .settlements
            .single;
        final hostBuild = await host.submitGameCommand(
          host.localPlayerId,
          GameCommandRequest.constructBuilding(
            settlementId: hostSettlement.id,
            buildingType: BuildingType.lumberCamp,
          ),
        );
        expect(hostBuild.accepted, isTrue);
        expect(hostBuild.message, contains('Lumber Camp constructed'));
        final afterHostBuild = host.gameState!;
        expect(
          afterHostBuild
              .settlementById(hostSettlement.id)!
              .hasBuilding(BuildingType.lumberCamp),
          isTrue,
        );
        await _waitFor(() => client.gameState == afterHostBuild);
        expect(
          clientEvents.last<GameUpdatedEvent>()!.gameState,
          afterHostBuild,
        );

        // Passing the turn makes the client active and the host out of turn.
        expect(
          (await host.submitGameCommand(
            host.localPlayerId,
            const GameCommandRequest.endTurn(),
          )).accepted,
          isTrue,
        );
        await _waitFor(() => client.gameState!.activePlayerId == clientId);
        final clientTurnState = host.gameState!;
        expect(clientTurnState.round, 1);

        final hostOutOfTurn = await host.submitGameCommand(
          host.localPlayerId,
          const GameCommandRequest.endTurn(),
        );
        expect(hostOutOfTurn.accepted, isFalse);
        expect(hostOutOfTurn.error!.code, NetworkErrorCode.outOfTurn);

        // An invalid action by the active client changes nothing.
        final duplicate = await client.submitGameCommand(
          GameCommandRequest.constructBuilding(
            settlementId: clientSettlement.id,
            buildingType: BuildingType.farm,
          ),
        );
        expect(duplicate.accepted, isFalse);
        expect(duplicate.error!.code, NetworkErrorCode.invalidAction);
        expect(duplicate.message, contains('already'));
        expect(host.gameState, clientTurnState);

        // A valid action by the active client is applied and broadcast.
        final clientBuild = await client.submitGameCommand(
          GameCommandRequest.constructBuilding(
            settlementId: clientSettlement.id,
            buildingType: BuildingType.lumberCamp,
          ),
        );
        expect(clientBuild.accepted, isTrue);
        final afterClientBuild = host.gameState!;
        expect(
          afterClientBuild
              .settlementById(clientSettlement.id)!
              .hasBuilding(BuildingType.lumberCamp),
          isTrue,
        );
        await _waitFor(() => client.gameState == afterClientBuild);
        expect(
          hostEvents.last<GameUpdatedEvent>()!.gameState,
          afterClientBuild,
        );

        // Ending the last turn resolves round 1 and starts round 2.
        final clientEnd = await client.submitGameCommand(
          const GameCommandRequest.endTurn(),
        );
        expect(clientEnd.accepted, isTrue);
        expect(clientEnd.message, contains('Round 1 is complete'));
        final roundTwo = host.gameState!;
        expect(roundTwo.round, 2);
        expect(roundTwo.activePlayerId, host.localPlayerId);
        await _waitFor(() => client.gameState == roundTwo);

        // A disconnect during a running game leaves the player in the
        // authoritative state (there is no reconnect or surrender rule).
        await client.disconnect();
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(host.lobbyState.status, LobbyStatus.started);
        expect(host.lobbyState.playerById(clientId), isNotNull);
        expect(host.gameState!.playerById(clientId), isNotNull);
        expect(host.isRunning, isTrue);

        expect(
          (await host.submitGameCommand(
            host.localPlayerId,
            const GameCommandRequest.endTurn(),
          )).accepted,
          isTrue,
        );
        expect(host.gameState!.activePlayerId, clientId);
        final blocked = await host.submitGameCommand(
          host.localPlayerId,
          const GameCommandRequest.endTurn(),
        );
        expect(blocked.accepted, isFalse);
        expect(blocked.error!.code, NetworkErrorCode.outOfTurn);
      },
    );

    test(
      'political commands are validated authoritatively and broadcast state',
      () async {
        final host = await _startHost(maxPlayers: 2);
        final client = await _connectClient(host, name: 'Guest');
        final clientId = client.localPlayerId!;
        final clientEvents = _EventRecorder(client.events);
        addTearDown(clientEvents.cancel);

        expect(
          (await client.assignFaction(FactionId.houseDravenhold)).accepted,
          isTrue,
        );
        expect((await client.setReady(true)).accepted, isTrue);
        expect(
          (await host.setReady(host.localPlayerId, true)).accepted,
          isTrue,
        );
        final started = await host.startGame(host.localPlayerId);
        expect(started.accepted, isTrue);
        final initial = host.gameState!;
        await _waitFor(() => client.gameState == initial);

        // Out-of-turn political command from the remote client is rejected.
        final outOfTurn = await client.submitGameCommand(
          GameCommandRequest.establishClaim(claimType: ClaimType.dynastic),
        );
        expect(outOfTurn.accepted, isFalse);
        expect(outOfTurn.error!.code, NetworkErrorCode.outOfTurn);
        expect(host.gameState, initial);
        expect(client.gameState, initial);

        // Host grants recognition; the authoritative political state is
        // broadcast to every client.
        final recognized = await host.submitGameCommand(
          host.localPlayerId,
          GameCommandRequest.requestRecognition(targetPlayerId: clientId),
        );
        expect(recognized.accepted, isTrue);
        final afterRecognition = host.gameState!;
        expect(
          afterRecognition.politicalState.profileOf(clientId)!.legitimacy.value,
          25,
        );
        await _waitFor(() => client.gameState == afterRecognition);
        expect(
          clientEvents.last<GameUpdatedEvent>()!.gameState,
          afterRecognition,
        );

        // Duplicate recognition is rejected by PoliticalException mapping and
        // leaves authoritative state untouched.
        final duplicate = await host.submitGameCommand(
          host.localPlayerId,
          GameCommandRequest.requestRecognition(targetPlayerId: clientId),
        );
        expect(duplicate.accepted, isFalse);
        expect(duplicate.error!.code, NetworkErrorCode.invalidAction);
        expect(host.gameState, afterRecognition);

        // A created proposal is broadcast with its authoritative political
        // state; only the receiver may accept it.
        final created = await host.submitGameCommand(
          host.localPlayerId,
          GameCommandRequest.createPoliticalProposal(
            targetPlayerId: clientId,
            proposalType: PoliticalProposalType.concession,
            influenceGranted: 1,
            commitment: 'Support the border charter.',
          ),
        );
        expect(created.accepted, isTrue);
        final afterProposal = host.gameState!;
        expect(
          afterProposal.politicalState.proposals.single.type,
          PoliticalProposalType.concession,
        );
        await _waitFor(() => client.gameState == afterProposal);
        expect(client.gameState, afterProposal);

        final unauthorized = await host.submitGameCommand(
          host.localPlayerId,
          GameCommandRequest.acceptPoliticalProposal(
            proposalId: afterProposal.politicalState.proposals.single.id,
          ),
        );
        expect(unauthorized.accepted, isFalse);
        expect(unauthorized.error!.code, NetworkErrorCode.unauthorized);
        expect(host.gameState, afterProposal);
      },
    );

    test(
      'complete two-player political interaction broadcasts identical state',
      () async {
        final host = await _startHost(maxPlayers: 2);
        final client = await _connectClient(host, name: 'Guest');
        final clientId = client.localPlayerId!;
        final clientEvents = _EventRecorder(client.events);
        addTearDown(clientEvents.cancel);

        expect(
          (await client.assignFaction(FactionId.houseDravenhold)).accepted,
          isTrue,
        );
        expect((await client.setReady(true)).accepted, isTrue);
        expect(
          (await host.setReady(host.localPlayerId, true)).accepted,
          isTrue,
        );
        final started = await host.startGame(host.localPlayerId);
        expect(started.accepted, isTrue);
        final initial = started.gameState!;
        await _waitFor(
          () => client.gameState == initial,
          reason: 'client synced after game start',
        );

        // Host recognizes the guest, then the guest recognizes the host so
        // both rulers reach the 25 legitimacy needed to found claims.
        expect(
          (await host.submitGameCommand(
            host.localPlayerId,
            GameCommandRequest.requestRecognition(targetPlayerId: clientId),
          )).accepted,
          isTrue,
        );
        await _waitFor(
          () =>
              client.gameState!.politicalState ==
                  host.gameState!.politicalState &&
              client.gameState!.activePlayerIndex ==
                  host.gameState!.activePlayerIndex,
          reason: 'guest synced after host recognition',
        );

        expect(
          (await host.submitGameCommand(
            host.localPlayerId,
            const GameCommandRequest.endTurn(),
          )).accepted,
          isTrue,
        );
        await _waitFor(
          () => client.gameState!.activePlayerId == clientId,
          reason: 'guest became active after host turn',
        );

        expect(
          (await client.submitGameCommand(
            GameCommandRequest.requestRecognition(
              targetPlayerId: host.localPlayerId,
            ),
          )).accepted,
          isTrue,
        );
        await _waitFor(
          () =>
              host.gameState!.politicalState ==
                  client.gameState!.politicalState &&
              host.gameState!.activePlayerIndex ==
                  client.gameState!.activePlayerIndex,
          reason: 'host and guest converged after guest recognition',
        );
        expect(
          host.gameState!.politicalState
              .profileOf(host.localPlayerId)!
              .legitimacy
              .value,
          25,
        );

        expect(
          (await client.submitGameCommand(const GameCommandRequest.endTurn()))
              .accepted,
          isTrue,
        );
        await _waitFor(
          () => host.gameState!.activePlayerId == host.localPlayerId,
          reason: 'host became active after guest end turn',
        );

        // Host establishes a claim and offers a concession to the guest.
        final established = await host.submitGameCommand(
          host.localPlayerId,
          GameCommandRequest.establishClaim(claimType: ClaimType.dynastic),
        );
        expect(established.accepted, isTrue);
        final claimId = host.gameState!.politicalState
            .activeClaimFor(host.localPlayerId)!
            .id;
        await _waitFor(
          () =>
              client.gameState!.politicalState ==
                  host.gameState!.politicalState &&
              client.gameState!.activePlayerIndex ==
                  host.gameState!.activePlayerIndex,
          reason: 'client synced after claim establishment',
        );

        final created = await host.submitGameCommand(
          host.localPlayerId,
          GameCommandRequest.createPoliticalProposal(
            targetPlayerId: clientId,
            proposalType: PoliticalProposalType.concession,
            influenceGranted: 2,
            commitment: 'Support the border charter.',
          ),
        );
        expect(created.accepted, isTrue);
        final proposalId =
            host.gameState!.politicalState.pendingProposals.single.id;
        await _waitFor(
          () =>
              client.gameState!.politicalState ==
                  host.gameState!.politicalState &&
              client.gameState!.activePlayerIndex ==
                  host.gameState!.activePlayerIndex,
          reason: 'client synced after concession proposal',
        );

        // Turn passes; the guest accepts the concession from the guest side.
        expect(
          (await host.submitGameCommand(
            host.localPlayerId,
            const GameCommandRequest.endTurn(),
          )).accepted,
          isTrue,
        );
        await _waitFor(
          () => client.gameState!.activePlayerId == clientId,
          reason: 'guest active before accepting concession',
        );

        final accepted = await client.submitGameCommand(
          GameCommandRequest.acceptPoliticalProposal(proposalId: proposalId),
        );
        expect(accepted.accepted, isTrue);
        await _waitFor(
          () =>
              host.gameState!.politicalState ==
                  client.gameState!.politicalState &&
              host.gameState!.activePlayerIndex ==
                  client.gameState!.activePlayerIndex,
          reason: 'host synced after concession acceptance',
        );
        expect(
          host.gameState!.politicalState,
          client.gameState!.politicalState,
        );
        expect(
          host.gameState!.politicalState.proposals.single.status,
          PoliticalProposalStatus.accepted,
        );
        expect(
          host.gameState!.politicalState.activeClaimFor(host.localPlayerId)!.id,
          claimId,
        );
        expect(
          host.gameState!.politicalState.profileOf(clientId)!.legitimacy.value,
          25,
        );

        // Guest proposes recognition to the host while still active; the host
        // then rejects it after the turn passes and the rejection converges
        // on both clients without partial application.
        final guestProposal = await client.submitGameCommand(
          GameCommandRequest.createPoliticalProposal(
            targetPlayerId: host.localPlayerId,
            proposalType: PoliticalProposalType.recognition,
            influenceOffered: 1,
          ),
        );
        expect(guestProposal.accepted, isTrue);
        await _waitFor(
          () =>
              client.gameState!.politicalState ==
                  host.gameState!.politicalState &&
              client.gameState!.activePlayerIndex ==
                  host.gameState!.activePlayerIndex,
          reason: 'guest synced after recognition proposal',
        );
        final guestProposalId =
            host.gameState!.politicalState.pendingProposals.single.id;
        expect(
          (await client.submitGameCommand(const GameCommandRequest.endTurn()))
              .accepted,
          isTrue,
        );
        await _waitFor(
          () => host.gameState!.activePlayerId == host.localPlayerId,
          reason: 'host active after guest turn',
        );

        final rejected = await host.submitGameCommand(
          host.localPlayerId,
          GameCommandRequest.rejectPoliticalProposal(
            proposalId: guestProposalId,
          ),
        );
        expect(rejected.accepted, isTrue);
        await _waitFor(
          () =>
              client.gameState!.politicalState ==
                  host.gameState!.politicalState &&
              client.gameState!.activePlayerIndex ==
                  host.gameState!.activePlayerIndex,
          reason: 'guest synced after proposal rejection',
        );
        expect(
          host.gameState!.politicalState,
          client.gameState!.politicalState,
        );
        expect(
          host.gameState!.politicalState.proposals
              .firstWhere((proposal) => proposal.id == guestProposalId)
              .status,
          PoliticalProposalStatus.rejected,
        );

        // The active host cannot restore the Crown yet; the rejection is
        // authoritative and leaves the state unchanged.
        final beforeRestore = host.gameState;
        final failedRestoration = await host.submitGameCommand(
          host.localPlayerId,
          GameCommandRequest.attemptRestoration(),
        );
        expect(failedRestoration.accepted, isFalse);
        expect(host.gameState, beforeRestore);
        await _waitFor(
          () =>
              client.gameState!.politicalState ==
                  host.gameState!.politicalState &&
              client.gameState!.activePlayerIndex ==
                  host.gameState!.activePlayerIndex,
          reason: 'client synced after failed restoration',
        );
      },
    );

    test(
      'raw game command payloads are validated against shape and identity',
      () async {
        final host = await _startHost(maxPlayers: 3);
        final peer = await _connectRaw(host);
        final lobbyId = host.lobbyState.lobbyId;

        final hello = ProtocolMessage.create(
          type: ProtocolMessageType.hello,
          payload: const <String, Object?>{'displayName': 'Raw'},
        );
        await peer.send(hello);
        final welcome = await peer.nextReplyOfType(
          hello.messageId,
          ProtocolMessageType.welcome,
        );
        final rawId = welcome.payload['playerId'] as String;
        await peer.nextOfType(ProtocolMessageType.lobbyState);

        Future<ProtocolMessage> request(
          ProtocolMessageType type,
          Map<String, Object?> payload,
        ) async {
          final message = ProtocolMessage.create(
            type: type,
            sessionId: lobbyId,
            payload: payload,
          );
          await peer.send(message);
          return peer.nextReply(message.messageId);
        }

        expect(
          (await request(ProtocolMessageType.assignFaction, const {
            'factionId': 'houseElarion',
          })).payload['accepted'],
          isTrue,
        );
        expect(
          (await request(ProtocolMessageType.setReady, const {
            'ready': true,
          })).payload['accepted'],
          isTrue,
        );
        expect(
          (await host.setReady(host.localPlayerId, true)).accepted,
          isTrue,
        );
        final started = await host.startGame(host.localPlayerId);
        expect(started.accepted, isTrue);
        await peer.nextOfType(ProtocolMessageType.gameStarted);
        final initial = started.gameState!;
        final rawSettlement = initial.domainOf(rawId).settlements.single;

        Future<NetworkError> expectCommandError(
          String kind,
          Map<String, Object?> payload,
        ) async {
          final message = ProtocolMessage.create(
            type: ProtocolMessageType.gameCommand,
            sessionId: lobbyId,
            payload: <String, Object?>{'kind': kind, ...payload},
          );
          await peer.send(message);
          final error = await peer.nextReplyOfType(
            message.messageId,
            ProtocolMessageType.error,
          );
          return networkErrorFromPayload(error.payload);
        }

        expect(
          (await expectCommandError('constructBuilding', const {
            'settlementId': '',
            'buildingType': 'farm',
          })).code,
          NetworkErrorCode.invalidMessage,
        );
        expect(
          (await expectCommandError('constructBuilding', {
            'settlementId': rawSettlement.id,
            'buildingType': 'castle',
          })).code,
          NetworkErrorCode.invalidMessage,
        );
        expect(
          (await expectCommandError('teleport', const {})).code,
          NetworkErrorCode.invalidMessage,
        );
        expect(
          (await expectCommandError('establishClaim', const {
            'claimType': 'divineRight',
          })).code,
          NetworkErrorCode.invalidMessage,
        );
        expect(
          (await expectCommandError('requestRecognition', const {
            'targetPlayerId': 'someone',
            'legitimacy': 100,
          })).code,
          NetworkErrorCode.invalidMessage,
        );

        final wrongActor = ProtocolMessage.create(
          type: ProtocolMessageType.gameCommand,
          sessionId: lobbyId,
          payload: <String, Object?>{
            'kind': 'constructBuilding',
            'settlementId': rawSettlement.id,
            'buildingType': 'lumberCamp',
            'playerId': host.localPlayerId,
          },
        );
        await peer.send(wrongActor);
        final identityError = networkErrorFromPayload(
          (await peer.nextReplyOfType(
            wrongActor.messageId,
            ProtocolMessageType.error,
          )).payload,
        );
        expect(identityError.code, NetworkErrorCode.invalidIdentity);

        // Out-of-turn valid command returns a rejected commandResult.
        final outOfTurn = ProtocolMessage.create(
          type: ProtocolMessageType.gameCommand,
          sessionId: lobbyId,
          payload: const <String, Object?>{'kind': 'endTurn'},
        );
        await peer.send(outOfTurn);
        final rejectedResult = await peer.nextReplyOfType(
          outOfTurn.messageId,
          ProtocolMessageType.commandResult,
        );
        expect(rejectedResult.payload['accepted'], isFalse);
        expect(
          networkErrorFromPayload(rejectedResult.payload['error']).code,
          NetworkErrorCode.outOfTurn,
        );

        // The host ends its turn so the raw client becomes active.
        expect(
          (await host.submitGameCommand(
            host.localPlayerId,
            const GameCommandRequest.endTurn(),
          )).accepted,
          isTrue,
        );
        await _waitFor(() => host.gameState!.activePlayerId == rawId);
        await peer.nextOfType(ProtocolMessageType.gameState);
        final clientTurn = host.gameState!;

        final invalidAction = ProtocolMessage.create(
          type: ProtocolMessageType.gameCommand,
          sessionId: lobbyId,
          payload: <String, Object?>{
            'kind': 'constructBuilding',
            'settlementId': rawSettlement.id,
            'buildingType': 'farm',
          },
        );
        await peer.send(invalidAction);
        final invalidResult = await peer.nextReplyOfType(
          invalidAction.messageId,
          ProtocolMessageType.commandResult,
        );
        expect(invalidResult.payload['accepted'], isFalse);
        expect(
          networkErrorFromPayload(invalidResult.payload['error']).code,
          NetworkErrorCode.invalidAction,
        );
        expect(host.gameState, clientTurn);

        final valid = ProtocolMessage.create(
          type: ProtocolMessageType.gameCommand,
          sessionId: lobbyId,
          payload: <String, Object?>{
            'kind': 'constructBuilding',
            'settlementId': rawSettlement.id,
            'buildingType': 'lumberCamp',
          },
        );
        await peer.send(valid);
        final stateBroadcast = await peer.nextOfType(
          ProtocolMessageType.gameState,
        );
        expect(stateBroadcast.type, ProtocolMessageType.gameState);
        final acceptedResult = await peer.nextReplyOfType(
          valid.messageId,
          ProtocolMessageType.commandResult,
        );
        expect(acceptedResult.payload['accepted'], isTrue);
        expect(
          acceptedResult.payload['message'],
          contains('Lumber Camp constructed'),
        );
        expect(
          host.gameState!
              .settlementById(rawSettlement.id)!
              .hasBuilding(BuildingType.lumberCamp),
          isTrue,
        );
      },
    );

    test(
      'host closing or stopping notifies every client and ends sessions',
      () async {
        final host = await _startHost(maxPlayers: 3);
        final first = await _connectClient(host, name: 'First');
        final second = await _connectClient(host, name: 'Second');
        final firstEvents = _EventRecorder(first.events);
        addTearDown(firstEvents.cancel);
        final secondEvents = _EventRecorder(second.events);
        addTearDown(secondEvents.cancel);

        final closed = await host.closeLobby(host.localPlayerId);
        expect(closed.accepted, isTrue);
        expect(host.isRunning, isFalse);
        expect(host.lobbyState.status, LobbyStatus.closed);
        await _waitFor(
          () =>
              firstEvents.last<SessionEndedEvent>() != null &&
              secondEvents.last<SessionEndedEvent>() != null,
        );
        expect(firstEvents.last<SessionEndedEvent>()!.byHost, isTrue);
        expect(
          firstEvents.last<SessionEndedEvent>()!.message,
          'The host closed the lobby.',
        );
        expect(secondEvents.last<SessionEndedEvent>()!.byHost, isTrue);
        expect(
          secondEvents.last<SessionEndedEvent>()!.message,
          'The host closed the lobby.',
        );
        await _waitFor(() => !first.isConnected && !second.isConnected);

        final secondHost = await _startHost(maxPlayers: 2);
        final client = await _connectClient(secondHost, name: 'Guest');
        final events = _EventRecorder(client.events);
        addTearDown(events.cancel);

        await secondHost.dispose();

        await _waitFor(() => events.last<SessionEndedEvent>() != null);
        final ended = events.last<SessionEndedEvent>()!;
        expect(ended.message, 'The host closed the session.');
        expect(ended.byHost, isTrue);
        await _waitFor(() => !client.isConnected);
        expect(client.gameState, isNull);
      },
    );
  });
}
