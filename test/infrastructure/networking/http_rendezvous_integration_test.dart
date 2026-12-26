import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/crypto_helpers.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/http_multiplayer_session_factory.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/http_rendezvous_service.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/secure_channel.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal in-memory mock of the signaling backend HTTP API for tests.
///
/// Implements the endpoints the HTTP rendezvous client uses:
/// - POST /v1/sessions
/// - GET /v1/sessions/:codeHash
/// - POST /v1/sessions/:sessionId/join-requests
/// - GET /v1/sessions/:sessionId/join-requests
/// - POST /v1/sessions/:sessionId/join-requests/:requestId/approve
/// - POST /v1/sessions/:sessionId/join-requests/:requestId/reject
/// - GET /v1/join-requests/:requestId/decision
/// - POST /v1/sessions/:sessionId/heartbeat
/// - DELETE /v1/sessions/:sessionId
class MockSignalingBackend {
  MockSignalingBackend();

  final Map<String, Map<String, Object?>> _sessions = {};
  final Map<String, String> _codeToSession = {};
  final Map<String, List<Map<String, Object?>>> _sessionRequests = {};
  final Map<String, Map<String, Object?>> _grants = {};
  final Map<String, Map<String, Object?>> _requestToGrant = {};
  HttpServer? _server;

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handleRequest);
  }

  Future<void> stop() async {
    await _server?.close();
    _server = null;
  }

  int get port => _server!.port;

  String get baseUrl => 'http://127.0.0.1:${_server!.port}';

  Future<List<String>> pendingRequestIds(String sessionId) async {
    final client = HttpClient();
    try {
      final req = await client.getUrl(
        Uri.parse('$baseUrl/v1/sessions/$sessionId/join-requests'),
      );
      final response = await req.close();
      final body = jsonDecode(
        await utf8.decoder.bind(response).join(),
      ) as Map<String, dynamic>;
      final requests = body['requests'] as List<dynamic>? ?? const <dynamic>[];
      return requests
          .where((r) => r['status'] == 'pending')
          .map((r) => r['requestId'] as String)
          .toList();
    } finally {
      client.close();
    }
  }

  Future<void> _handleRequest(HttpRequest httpRequest) async {
    final path = httpRequest.uri.path;
    final method = httpRequest.method;
    try {
      if (method == 'POST' && path == '/v1/sessions') {
        final body = jsonDecode(
          await utf8.decoder.bind(httpRequest).join(),
        ) as Map<String, dynamic>;
        final sessionId = body['sessionId'] as String;
        final codeHash = body['invitationCodeHash'] as String;
        final expiresAt = DateTime.now().add(
          Duration(seconds: body['invitationTtlSec'] as int),
        );
        _sessions[sessionId] = <String, Object?>{
          'sessionId': sessionId,
          'codeHash': codeHash,
          'expiresAt': expiresAt.toIso8601String(),
          'maxPlayers': body['maxPlayers'] as int,
          'currentPlayers': body['currentPlayers'] as int,
          'hostIdentityPublicKey': body['hostIdentityPublicKey'] as String,
          'directEndpoints': body['directEndpoints'] as List,
          'closed': false,
        };
        _codeToSession[codeHash] = sessionId;
        _sessionRequests.putIfAbsent(sessionId, () => <Map<String, Object?>>[]);
        _sendJson(httpRequest, 201, <String, Object?>{
          'sessionId': sessionId,
          'expiresAt': expiresAt.toIso8601String(),
        });
      } else if (method == 'GET' &&
          path.startsWith('/v1/sessions/') &&
          path.length > '/v1/sessions/'.length &&
          !path.contains('/join-requests') &&
          !path.contains('/heartbeat')) {
        final codeHash = path.substring('/v1/sessions/'.length);
        final sessionId = _codeToSession[codeHash];
        if (sessionId == null) {
          _sendJson(httpRequest, 404, <String, Object?>{
            'error': 'sessionNotFound',
            'message': 'The invitation code does not match any active game.',
          });
          return;
        }
        _sendJson(httpRequest, 200, _sessions[sessionId]!);
      } else if (method == 'POST' &&
          path.startsWith('/v1/sessions/') &&
          path.endsWith('/join-requests') &&
          path.length > '/v1/sessions/'.length + '/join-requests'.length) {
        final sessionId = path.split('/')[3];
        final body = jsonDecode(
          await utf8.decoder.bind(httpRequest).join(),
        ) as Map<String, dynamic>;
        final displayName = body['displayName'] as String;
        final requestId = 'req-${DateTime.now().microsecondsSinceEpoch}';
        final pendingRequest = <String, Object?>{
          'requestId': requestId,
          'sessionId': sessionId,
          'displayName': displayName,
          'requestedAt': DateTime.now().toIso8601String(),
          'expiresAt': DateTime.now()
              .add(const Duration(minutes: 2))
              .toIso8601String(),
          'status': 'pending',
        };
        _sessionRequests[sessionId]!.add(pendingRequest);
        _sendJson(httpRequest, 201, pendingRequest);
      } else if (method == 'GET' &&
          path.startsWith('/v1/sessions/') &&
          path.endsWith('/join-requests') &&
          path.length > '/v1/sessions/'.length + '/join-requests'.length) {
        final sessionId = path.split('/')[3];
        final requests =
            _sessionRequests[sessionId] ?? <Map<String, Object?>>[];
        final pending = requests
            .where((r) => r['status'] == 'pending')
            .toList();
        _sendJson(httpRequest, 200, <String, Object?>{'requests': pending});
      } else if (method == 'POST' &&
          path.startsWith('/v1/sessions/') &&
          path.contains('/join-requests/') &&
          path.endsWith('/approve')) {
        final parts = path.split('/');
        final requestId = parts[5];
        final body = jsonDecode(
          await utf8.decoder.bind(httpRequest).join(),
        ) as Map<String, dynamic>;
        final joinSecret = body['joinSecret'] as String;
        final grantId = 'grant-${DateTime.now().microsecondsSinceEpoch}';
        String sessionId = '';
        for (final entry in _sessionRequests.entries) {
          if (entry.value.any((r) => r['requestId'] == requestId)) {
            sessionId = entry.key;
            break;
          }
        }
        final grant = <String, Object?>{
          'grantId': grantId,
          'sessionId': sessionId,
          'joinSecret': joinSecret,
          'expiresAt': DateTime.now()
              .add(const Duration(seconds: 30))
              .toIso8601String(),
        };
        _grants[grantId] = grant;
        _requestToGrant[requestId] = grant;
        final requests = _sessionRequests[sessionId]!;
        final idx = requests.indexWhere((r) => r['requestId'] == requestId);
        if (idx >= 0) {
          requests[idx]['status'] = 'approved';
        }
        _sendJson(httpRequest, 200, grant);
      } else if (method == 'POST' &&
          path.startsWith('/v1/sessions/') &&
          path.contains('/join-requests/') &&
          path.endsWith('/reject')) {
        final parts = path.split('/');
        final requestId = parts[5];
        for (final entry in _sessionRequests.entries) {
          final requests = entry.value;
          final idx = requests.indexWhere((r) => r['requestId'] == requestId);
          if (idx >= 0) {
            requests[idx]['status'] = 'rejected';
            _sendJson(httpRequest, 200, <String, Object?>{'accepted': true});
            return;
          }
        }
        _sendJson(httpRequest, 404, <String, Object?>{
          'error': 'sessionNotFound',
          'message': 'No pending join request.',
        });
      } else if (method == 'GET' && path.startsWith('/v1/join-requests/')) {
        final ridPath = path.substring('/v1/join-requests/'.length);
        final requestId = ridPath.endsWith('/decision')
            ? ridPath.substring(0, ridPath.length - '/decision'.length)
            : ridPath;
        final grant = _requestToGrant[requestId];
        if (grant != null) {
          _sendJson(httpRequest, 200, <String, Object?>{
            'status': 'approved',
            'grantId': grant['grantId'],
            'sessionId': grant['sessionId'],
            'joinSecret': grant['joinSecret'],
            'grantExpiresAt': grant['expiresAt'],
          });
          return;
        }
        for (final entry in _sessionRequests.entries) {
          for (final r in entry.value) {
            if (r['requestId'] == requestId) {
              if (r['status'] == 'rejected') {
                _sendJson(httpRequest, 200, <String, Object?>{
                  'status': 'rejected',
                  'reason': r['reason'] ?? 'Declined by host.',
                });
                return;
              }
              _sendJson(httpRequest, 200, <String, Object?>{
                'status': 'pending',
              });
              return;
            }
          }
        }
        _sendJson(httpRequest, 200, <String, Object?>{'status': 'pending'});
      } else if (method == 'POST' && path.endsWith('/heartbeat')) {
        _sendJson(httpRequest, 200, <String, Object?>{'accepted': true});
      } else if (method == 'DELETE') {
        _sendJson(httpRequest, 200, <String, Object?>{'accepted': true});
      } else {
        _sendJson(httpRequest, 404, <String, Object?>{
          'error': 'sessionNotFound',
          'message': 'Not found',
        });
      }
    } catch (error) {
      _sendJson(httpRequest, 500, <String, Object?>{
        'error': 'internalError',
        'message': error.toString(),
      });
    }
  }

  void _sendJson(HttpRequest httpRequest, int statusCode, Object body) {
    final response = httpRequest.response;
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    response.close();
  }
}

HostRegistration _registration(
  String sessionId,
  InvitationCode code,
  String hostIdentityPublicKey,
) {
  return HostRegistration(
    sessionId: sessionId,
    invitationCode: code,
    invitationTtl: const Duration(minutes: 5),
    maxPlayers: 4,
    currentPlayers: 1,
    hostIdentityPublicKey: hostIdentityPublicKey,
    directEndpoints: const <DirectEndpoint>[DirectEndpoint('127.0.0.1', 50001)],
    relay: null,
  );
}

void main() {
  late MockSignalingBackend backend;

  setUp(() async {
    backend = MockSignalingBackend();
    await backend.start();
  });

  tearDown(() async {
    await backend.stop();
  });

  test('HTTP host channel registers and receives join requests', () async {
    final identity = await HostIdentity.generate();
    final factory = HttpRendezvousClientFactory(Uri.parse(backend.baseUrl));
    final endpoint = ServiceEndpoint('127.0.0.1', backend.port);
    final hostChannel = factory.createHostChannel(endpoint);
    addTearDown(hostChannel.close);

    final code = InvitationCode.generate();
    final registered = await hostChannel.register(
      _registration('host-1', code, identity.publicKeyBase64),
    );
    expect(
      registered.accepted,
      isTrue,
      reason: registered.error?.message ?? registered.message,
    );

    final joinRequest = Completer<RendezvousJoinRequestedEvent>();
    final sub = hostChannel.events.listen((event) {
      if (event is RendezvousJoinRequestedEvent && !joinRequest.isCompleted) {
        joinRequest.complete(event);
      }
    });
    addTearDown(sub.cancel);

    final joinerChannel = factory.createJoinChannel(endpoint);
    addTearDown(joinerChannel.close);
    final pending = joinerChannel.requestJoin(
      code: code.toString(),
      displayName: 'Guest',
    );

    final pendingRequest = await joinRequest.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () =>
          fail('Timed out waiting for the host to see the request.'),
    );
    expect(pendingRequest.request.displayName, 'Guest');
    expect(pendingRequest.request.requestId, isNotEmpty);

    final joinSecret = base64UrlEncode(secureRandomBytes(32));
    final approval = await hostChannel.approve(
      pendingRequest.request.requestId,
      ApprovalGrant(
        requestId: pendingRequest.request.requestId,
        joinSecret: joinSecret,
      ),
    );
    expect(
      approval.accepted,
      isTrue,
      reason: approval.error?.message ?? approval.message,
    );

    final decision = await pending.timeout(
      const Duration(seconds: 10),
      onTimeout: () => fail('Timed out waiting for the joiner to be approved.'),
    );
    expect(decision.approved, isTrue);
    expect(decision.joinSecret, joinSecret);
    expect(decision.sessionId, 'host-1');
    expect(decision.hostIdentityPublicKey, identity.publicKeyBase64);
  });

  test(
    'HTTP host channel rejects a pending request and joiner sees refusal',
    () async {
      final identity = await HostIdentity.generate();
      final factory = HttpRendezvousClientFactory(Uri.parse(backend.baseUrl));
      final endpoint = ServiceEndpoint('127.0.0.1', backend.port);
      final hostChannel = factory.createHostChannel(endpoint);
      addTearDown(hostChannel.close);

      final code = InvitationCode.generate();
      final registered = await hostChannel.register(
        _registration('host-2', code, identity.publicKeyBase64),
      );
      expect(registered.accepted, isTrue);

      final joinRequest = Completer<RendezvousJoinRequestedEvent>();
      final sub = hostChannel.events.listen((event) {
        if (event is RendezvousJoinRequestedEvent && !joinRequest.isCompleted) {
          joinRequest.complete(event);
        }
      });
      addTearDown(sub.cancel);

      final joinerChannel = factory.createJoinChannel(endpoint);
      addTearDown(joinerChannel.close);
      final pending = joinerChannel.requestJoin(
        code: code.toString(),
        displayName: 'Guest',
      );

      final pendingRequest = await joinRequest.future.timeout(
        const Duration(seconds: 10),
        onTimeout: () =>
            fail('Timed out waiting for the host to see the request.'),
      );

      final rejection = await hostChannel.reject(
        pendingRequest.request.requestId,
      );
      expect(
        rejection.accepted,
        isTrue,
        reason: rejection.error?.message ?? rejection.message,
      );

      final decision = await pending.timeout(
        const Duration(seconds: 10),
        onTimeout: () => fail('Timed out waiting for the joiner rejection.'),
      );
      expect(decision.approved, isFalse);
      expect(decision.error, isNotNull);
    },
  );

  test('HTTP join channel returns invalid code for malformed input', () async {
    final factory = HttpRendezvousClientFactory(Uri.parse(backend.baseUrl));
    final endpoint = ServiceEndpoint('127.0.0.1', backend.port);
    final joinerChannel = factory.createJoinChannel(endpoint);
    addTearDown(joinerChannel.close);

    final decision = await joinerChannel.requestJoin(
      code: 'INVALID',
      displayName: 'Test',
    );

    expect(decision.approved, isFalse);
    expect(decision.error, isNotNull);
    expect(decision.error!.code, NetworkErrorCode.invalidInvitationCode);
  });

  test(
    'HTTP join channel maps an unknown invitation code to a clean rejection',
    () async {
      final factory = HttpRendezvousClientFactory(Uri.parse(backend.baseUrl));
      final endpoint = ServiceEndpoint('127.0.0.1', backend.port);
      final joinerChannel = factory.createJoinChannel(endpoint);
      addTearDown(joinerChannel.close);

      final decision = await joinerChannel.requestJoin(
        code: InvitationCode.generate().formatted,
        displayName: 'Test',
      );

      expect(decision.approved, isFalse);
      expect(decision.error, isNotNull);
      expect(decision.error!.code, NetworkErrorCode.invalidInvitationCode);
      expect(
        decision.error!.message,
        'The invitation code does not match any active game.',
      );
    },
  );

  test(
    'HTTP online session factory creates host and client sessions',
    () async {
      final factory = HttpOnlineMultiplayerSessionFactory(
        rendezvousBaseUrl: backend.baseUrl,
      );

      final invitationCode = InvitationCode.generate();
      final lobbyConfig = LobbyCreationConfig(
        lobbyId: 'lobby-1',
        hostId: 'host-1',
        hostDisplayName: 'Host',
        maxPlayers: 4,
        difficulty: GameDifficulty.easy,
        seed: 12345,
      );

      final hostConfig = OnlineHostConfig(
        lobby: lobbyConfig,
        invitationCode: invitationCode,
        rendezvous: ServiceEndpoint('127.0.0.1', backend.port),
        directPort: 0,
      );

      final hostSession = factory.createHost(hostConfig);
      addTearDown(hostSession.dispose);

      final startResult = await hostSession.start();
      expect(
        startResult.accepted,
        isTrue,
        reason: startResult.error?.message ?? startResult.message,
      );
      expect(hostSession.isRunning, isTrue);
      expect(hostSession.port, isNotNull);
      expect(hostSession.addresses, isNotEmpty);
      expect(hostSession.onlineSnapshot.invitationCode, invitationCode);
      expect(hostSession.onlineSnapshot.rendezvousConnected, isTrue);
      expect(hostSession.onlineSnapshot.hostIdentityFingerprint, isNotEmpty);

      final clientConfig = OnlineClientConfig(
        rendezvous: ServiceEndpoint('127.0.0.1', backend.port),
      );
      final clientSession = factory.createClient(clientConfig);
      addTearDown(clientSession.dispose);

      final joinFuture = clientSession.joinWithInvitation(
        invitationCode: invitationCode.toString(),
        displayName: 'Guest',
      );

      final requestId = await _waitForPendingRequestId(
        () => backend.pendingRequestIds('host-1'),
        const Duration(seconds: 15),
      );
      final approval = await hostSession.approveJoinRequest(requestId);
      expect(
        approval.accepted,
        isTrue,
        reason: approval.error?.message ?? approval.message,
      );

      final joinResult = await joinFuture;
      expect(
        joinResult.accepted,
        isTrue,
        reason: joinResult.error?.message ?? joinResult.message,
      );
      expect(clientSession.isConnected, isTrue);
      expect(clientSession.onlineStatus.stage, OnlineConnectionStage.connected);
      expect(clientSession.route, OnlineConnectionRoute.directTcp);
      expect(clientSession.localPlayerId, isNotNull);
    },
  );
}

Future<String> _waitForPendingRequestId(
  Future<List<String>> Function() fetch,
  Duration timeout,
) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    final ids = await fetch();
    if (ids.isNotEmpty) {
      return ids.first;
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  fail('Timed out waiting for a pending join request.');
}
