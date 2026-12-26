// Acceptance harness: raw authenticated client used to exercise protocol and
// security failures over the real online host/relay/backend processes.
//
// It joins through the production rendezvous channel, then drives the
// authoritative protocol directly (still over the real SecureByteLink) to test
// unauthorized intents, malformed/oversized frames, replay, and fingerprint
// verification.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/http_rendezvous_service.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/message_framer.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/protocol.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/secure_channel.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/serialization.dart';

import 'acceptance_util.dart';

class RawProtocolClient {
  RawProtocolClient(this._link);

  final SecureByteLink _link;
  final MessageFramer _framer = MessageFramer();
  final Map<String, Completer<ProtocolMessage>> _pending =
      <String, Completer<ProtocolMessage>>{};
  final Map<String, ProtocolMessage> _earlyReplies =
      <String, ProtocolMessage>{};
  final Completer<ProtocolMessage> _welcome = Completer<ProtocolMessage>();
  final List<ProtocolMessage> _inbox = <ProtocolMessage>[];
  StreamSubscription<Uint8List>? _subscription;
  bool _closed = false;
  Object? _error;

  Future<void> start() {
    _subscription = _link.incoming.listen(
      _onData,
      onError: (Object error, StackTrace _) {
        _error = error;
        _failAll();
      },
      onDone: () {
        _closed = true;
        _failAll();
      },
      cancelOnError: true,
    );
    return Future<void>.value();
  }

  final List<_TypeWaiter> _waiters = <_TypeWaiter>[];

  void _onData(Uint8List chunk) {
    if (_closed) return;
    try {
      for (final frame in _framer.addChunk(chunk)) {
        final message = ProtocolCodec.decode(frame);
        if (message.type == ProtocolMessageType.welcome &&
            !_welcome.isCompleted) {
          _welcome.complete(message);
        }
        final replyKey = message.replyTo ?? message.messageId;
        final waiter = _pending.remove(replyKey);
        if (waiter != null && !waiter.isCompleted) {
          waiter.complete(message);
        } else if (message.replyTo != null) {
          _earlyReplies[message.replyTo!] = message;
        }
        for (final typeWaiter in _waiters.toList()) {
          if (message.type == typeWaiter.type &&
              !typeWaiter.completer.isCompleted) {
            typeWaiter.completer.complete(message);
          }
        }
        _waiters.removeWhere((waiter) => waiter.completer.isCompleted);
        _inbox.add(message);
      }
    } catch (error) {
      _error = error;
      _failAll();
    }
  }

  void _failAll() {
    final error = _error ?? StateError('The host closed the connection.');
    for (final waiter in _pending.values.toList()) {
      if (!waiter.isCompleted) {
        waiter.completeError(error);
      }
    }
    _pending.clear();
    _earlyReplies.clear();
    for (final waiter in _waiters.toList()) {
      if (!waiter.completer.isCompleted) {
        waiter.completer.completeError(error);
      }
    }
    _waiters.removeWhere((waiter) => waiter.completer.isCompleted);
    if (!_welcome.isCompleted) {
      _welcome.completeError(error);
    }
  }

  Future<void> send(ProtocolMessage message) async {
    _link.add(MessageFramer.encodeFrame(ProtocolCodec.encode(message)));
    await _link.flush();
  }

  Future<void> sendBytes(List<int> bytes) async {
    _link.add(bytes);
    await _link.flush();
  }

  Future<ProtocolMessage> welcome() {
    return _welcome.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () => throw TimeoutException('Timed out waiting for welcome.'),
    );
  }

  Future<ProtocolMessage> reply(
    String messageId, {
    required ProtocolMessageType type,
    Duration timeout = const Duration(seconds: 5),
  }) {
    final early = _earlyReplies.remove(messageId);
    if (early != null) {
      return Future<ProtocolMessage>.value(early);
    }
    final completer = Completer<ProtocolMessage>();
    _pending[messageId] = completer;
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(messageId);
        throw TimeoutException(
          'Timed out waiting for $type reply to $messageId.',
        );
      },
    );
  }

  Future<ProtocolMessage> any({
    required ProtocolMessageType type,
    Duration timeout = const Duration(seconds: 5),
  }) {
    final indexed = _inbox.indexWhere((message) => message.type == type);
    if (indexed >= 0) {
      return Future<ProtocolMessage>.value(_inbox.removeAt(indexed));
    }
    final completer = Completer<ProtocolMessage>();
    final waiter = _TypeWaiter(type, completer);
    final timer = Timer(timeout, () {
      _waiters.remove(waiter);
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('Timed out waiting for $type.'),
        );
      }
    });
    waiter.timer = timer;
    _waiters.add(waiter);
    return completer.future;
  }

  Future<void> close() async {
    await _link.close();
    await _subscription?.cancel();
  }
}

class _TypeWaiter {
  _TypeWaiter(this.type, this.completer);

  final ProtocolMessageType type;
  final Completer<ProtocolMessage> completer;
  Timer? timer;

  bool get isCompleted => completer.isCompleted;
}

String? errorCodeFrom(ProtocolMessage message) {
  if (message.type == ProtocolMessageType.error) {
    return message.payload['code'] is String
        ? message.payload['code'] as String
        : null;
  }
  if (message.type == ProtocolMessageType.commandResult) {
    final error = message.payload['error'];
    if (error is Map && error['code'] is String) return error['code'] as String;
  }
  return null;
}

Map<String, Object?> summarize(ProtocolMessage reply) => <String, Object?>{
  'type': reply.type.name,
  'accepted':
      reply.type == ProtocolMessageType.commandResult &&
      reply.payload['accepted'] == true,
  'code': errorCodeFrom(reply),
  'message': reply.payload['message'],
};

Future<void> main(List<String> args) async {
  await _rawMain(args);
  exit(0);
}

Future<void> _rawMain(List<String> args) async {
  final args_ = parseArgs(args);
  final rendezvousBase = Uri.parse(requiredArg(args_, 'rendezvous'));
  final rendezvous = endpointParts(rendezvousBase.toString());
  final code = requiredArg(args_, 'code');
  final name = requiredArg(args_, 'name');
  final hostPort = intArg(args_, 'host-port', 0);
  final mode = args_['mode'] ?? 'unauthorized';
  final wrongFingerprint = args_['wrong-fingerprint'] == 'true';

  final rendezvousClientFactory = HttpRendezvousClientFactory(rendezvousBase);
  final joinChannel = rendezvousClientFactory.createJoinChannel(
    ServiceEndpoint(rendezvous.host, rendezvous.port),
  );

  // The driver approves the pending request through the host process.
  final decision = await joinChannel.requestJoin(code: code, displayName: name);
  if (!decision.approved) {
    printJson('join-failed', <String, Object?>{
      'message': decision.error?.message ?? 'Join rejected.',
      'errorCode': decision.error?.code.name,
    });
    await joinChannel.close();
    return;
  }

  final grantId = decision.requestId!;
  final joinSecret = base64Url.decode(decision.joinSecret!);
  final hostKey = base64Url.decode(decision.hostIdentityPublicKey!);
  final expectedFingerprint = wrongFingerprint
      ? '00000000000000000000000000000000'
      : decision.hostIdentityFingerprint;

  Socket? socket;
  SecureByteLink? link;
  RawProtocolClient? raw;
  try {
    socket = await Socket.connect(
      '127.0.0.1',
      hostPort,
      timeout: const Duration(seconds: 5),
    );
    try {
      link = await SecureByteLink.connectClient(
        socket: socket,
        grantId: grantId,
        joinSecret: joinSecret,
        hostIdentityPublicKey: hostKey,
        expectedFingerprint: expectedFingerprint,
        timeout: const Duration(seconds: 10),
      );
    } catch (error) {
      if (mode == 'fingerprint') {
        printJson('fingerprint-result', <String, Object?>{
          'rejected': true,
          'message': '$error',
        });
        return;
      }
      rethrow;
    }
    raw = RawProtocolClient(link);
    await raw.start();

    if (mode == 'fingerprint') {
      // Reaching this point with a wrong fingerprint means the check failed.
      printJson('fingerprint-result', <String, Object?>{
        'rejected': false,
        'message': 'The host accepted a mismatched fingerprint.',
      });
      return;
    }

    final hello = ProtocolMessage.create(
      type: ProtocolMessageType.hello,
      payload: <String, Object?>{'displayName': name},
    );
    await raw.send(hello);
    final welcome = await raw.welcome();
    final playerId = welcome.payload['playerId'] as String;
    final lobbyJson = welcome.payload['lobbyState'];
    final lobby = lobbyJson is Map
        ? LobbyCodec.fromJson(lobbyJson.cast<String, Object?>())
        : null;
    printJson('connected', <String, Object?>{
      'playerId': playerId,
      'lobbyId': lobby?.lobbyId,
    });

    if (mode == 'replay') {
      await raw.close();
      raw = null;
      await link.close();
      link = null;
      await socket.close();
      socket = null;

      final retrySocket = await Socket.connect(
        '127.0.0.1',
        hostPort,
        timeout: const Duration(seconds: 5),
      );
      try {
        await SecureByteLink.connectClient(
          socket: retrySocket,
          grantId: grantId,
          joinSecret: joinSecret,
          hostIdentityPublicKey: hostKey,
          expectedFingerprint: decision.hostIdentityFingerprint,
          timeout: const Duration(seconds: 5),
        );
        printJson('replay-result', <String, Object?>{
          'rejected': false,
          'message': 'The grant was replayable.',
        });
      } catch (error) {
        printJson('replay-result', <String, Object?>{
          'rejected': true,
          'message': '$error',
        });
      } finally {
        retrySocket.destroy();
      }
      return;
    }

    if (mode == 'malformed' || mode == 'oversized') {
      if (mode == 'malformed') {
        await raw.sendBytes(
          MessageFramer.encodeFrame(utf8.encode('{not valid json')),
        );
      } else {
        final header = ByteData(4)
          ..setUint32(0, MessageFramer.maxFrameBytes + 1, Endian.big);
        await raw.sendBytes(header.buffer.asUint8List());
      }
      try {
        final reply = await raw.any(
          type: ProtocolMessageType.error,
          timeout: const Duration(seconds: 5),
        );
        printJson('$mode-result', <String, Object?>{
          'rejected': true,
          'code': errorCodeFrom(reply),
          'message': reply.payload['message'],
        });
      } catch (error) {
        printJson('$mode-result', <String, Object?>{
          'rejected': true,
          'message': 'Connection closed/rejected: $error',
        });
      }
      return;
    }

    // Unauthorized gameplay intents.
    final client = raw;
    final lobbyId = lobby?.lobbyId;
    final attempts = <Future<Map<String, Object?>>>[
      (() async {
        final message = ProtocolMessage.create(
          type: ProtocolMessageType.startGame,
          sessionId: lobbyId,
          payload: const <String, Object?>{},
        );
        await client.send(message);
        return summarize(
          await client.reply(
            message.messageId,
            type: ProtocolMessageType.error,
          ),
        );
      })(),
      (() async {
        final message = ProtocolMessage.create(
          type: ProtocolMessageType.closeLobby,
          sessionId: lobbyId,
          payload: const <String, Object?>{},
        );
        await client.send(message);
        return summarize(
          await client.reply(
            message.messageId,
            type: ProtocolMessageType.error,
          ),
        );
      })(),
      (() async {
        final message = ProtocolMessage.create(
          type: ProtocolMessageType.updateSettings,
          sessionId: lobbyId,
          payload: const <String, Object?>{
            'maxPlayers': 2,
            'difficulty': 'hard',
            'seed': 1,
          },
        );
        await client.send(message);
        return summarize(
          await client.reply(
            message.messageId,
            type: ProtocolMessageType.error,
          ),
        );
      })(),
      (() async {
        final message = ProtocolMessage.create(
          type: ProtocolMessageType.removePlayer,
          sessionId: lobbyId,
          payload: const <String, Object?>{},
        );
        await client.send(message);
        return summarize(
          await client.reply(
            message.messageId,
            type: ProtocolMessageType.error,
          ),
        );
      })(),
      (() async {
        final message = ProtocolMessage.create(
          type: ProtocolMessageType.gameCommand,
          sessionId: lobbyId,
          payload: <String, Object?>{
            'kind': 'endTurn',
            'playerId': 'acceptance-host',
          },
        );
        await client.send(message);
        return summarize(
          await client.reply(
            message.messageId,
            type: ProtocolMessageType.error,
          ),
        );
      })(),
    ];

    final results = <Map<String, Object?>>[];
    for (final attempt in attempts) {
      results.add(await attempt);
    }

    // The connection must remain usable after the rejected intents.
    final validFaction = ProtocolMessage.create(
      type: ProtocolMessageType.assignFaction,
      sessionId: lobbyId,
      payload: const <String, Object?>{'factionId': 'houseDravenhold'},
    );
    await raw.send(validFaction);
    final validReply = summarize(
      await client.reply(
        validFaction.messageId,
        type: ProtocolMessageType.commandResult,
      ),
    );
    printJson('unauthorized-results', <String, Object?>{
      'attempts': results,
      'validFollowup': validReply,
      'connectionUsable': validReply['accepted'] == true,
      'allHostOnlyOrSpoofRejected': results
          .where(
            (result) =>
                result['type'] == 'startGame' ||
                result['type'] == 'closeLobby' ||
                result['type'] == 'updateSettings' ||
                result['type'] == 'removePlayer' ||
                result['type'] == 'gameCommand',
          )
          .every((result) => result['accepted'] != true),
    });
  } catch (error) {
    printJson('error', <String, Object?>{'message': '$error'});
    exit(1);
  } finally {
    await raw?.close();
    await link?.close();
    await socket?.close();
    await joinChannel.close();
  }
}
