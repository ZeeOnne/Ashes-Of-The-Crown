import 'dart:convert';

import 'package:ashes_signaling/ashes_signaling.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

Handler _appWithStore(SessionStore store) => buildApp(store: store);

SessionRegistration _reg({
  String sessionId = 'session-app',
  String invitationCode = 'ABCDEFGHJKMNPQRSTV',
  int maxPlayers = 4,
  int currentPlayers = 1,
}) => SessionRegistration(
  sessionId: sessionId,
  invitationCode: invitationCode,
  invitationTtlSec: 60,
  maxPlayers: maxPlayers,
  currentPlayers: currentPlayers,
  hostIdentityPublicKey: base64UrlEncode(List<int>.filled(32, 0)),
  directEndpoints: const <DirectEndpoint>[
    DirectEndpoint(host: '127.0.0.1', port: 50001),
  ],
);

Future<Map<String, dynamic>> _postJson(
  Handler app,
  String path, [
  Object? body,
]) async {
  final request = Request(
    'POST',
    Uri.parse('http://x$path'),
    body: body == null ? null : jsonEncode(body),
  );
  final response = await app(request);
  final text = await response.readAsString();
  return <String, dynamic>{
    'status': response.statusCode,
    'body': text.isEmpty ? <String, dynamic>{} : jsonDecode(text),
  };
}

Future<Map<String, dynamic>> _get(Handler app, String path) async {
  final request = Request('GET', Uri.parse('http://x$path'));
  final response = await app(request);
  final text = await response.readAsString();
  return <String, dynamic>{
    'status': response.statusCode,
    'body': text.isEmpty ? <String, dynamic>{} : jsonDecode(text),
  };
}

Future<Map<String, dynamic>> _delete(Handler app, String path) async {
  final request = Request('DELETE', Uri.parse('http://x$path'));
  final response = await app(request);
  final text = await response.readAsString();
  return <String, dynamic>{
    'status': response.statusCode,
    'body': text.isEmpty ? <String, dynamic>{} : jsonDecode(text),
  };
}

void main() {
  group('HTTP signaling API', () {
    test('health endpoint returns ok', () async {
      final app = _appWithStore(InMemorySessionStore());
      final res = await _get(app, '/v1/health');
      expect(res['status'], 200);
      expect(res['body']['status'], 'ok');
    });

    test('register then resolve a session', () async {
      final store = InMemorySessionStore();
      final app = _appWithStore(store);
      final codeHash = hashInvitationCode('ABCDEFGHJKMNPQRSTV');

      final reg = await _postJson(app, '/v1/sessions', _reg());
      expect(reg['status'], 200);
      expect(reg['body']['sessionId'], 'session-app');

      final resolved = await _get(app, '/v1/sessions/$codeHash');
      expect(resolved['status'], 200);
      expect(resolved['body']['sessionId'], 'session-app');
      expect(resolved['body']['codeHash'], codeHash);
    });

    test('unknown code returns 404', () async {
      final app = _appWithStore(InMemorySessionStore());
      final res = await _get(
        app,
        '/v1/sessions/${hashInvitationCode('unknown')}',
      );
      expect(res['status'], 404);
      expect(res['body']['error'], 'sessionNotFound');
    });

    test('duplicate registration returns 409', () async {
      final store = InMemorySessionStore();
      final app = _appWithStore(store);
      await _postJson(app, '/v1/sessions', _reg(sessionId: 's-dup'));
      final second = await _postJson(
        app,
        '/v1/sessions',
        _reg(sessionId: 's-dup'),
      );
      expect(second['status'], 409);
      expect(second['body']['error'], 'sessionAlreadyExists');
    });

    test('invalid registration returns 400', () async {
      final app = _appWithStore(InMemorySessionStore());
      final body = <String, dynamic>{
        'sessionId': '',
        'invitationCode': 'ABCDEFGHJKMNPQRSTV',
        'invitationTtlSec': 60,
        'maxPlayers': 4,
        'currentPlayers': 1,
        'hostIdentityPublicKey': base64UrlEncode(List<int>.filled(32, 0)),
        'directEndpoints': <Map<String, dynamic>>[
          {'host': '127.0.0.1', 'port': 50001},
        ],
      };
      final res = await _postJson(app, '/v1/sessions', body);
      expect(res['status'], 400);
    });

    test('full session is not joinable', () async {
      final store = InMemorySessionStore();
      final app = _appWithStore(store);
      await _postJson(
        app,
        '/v1/sessions',
        _reg(sessionId: 's-full', maxPlayers: 2, currentPlayers: 2),
      );
      final res = await _get(
        app,
        '/v1/sessions/${hashInvitationCode('ABCDEFGHJKMNPQRSTV')}',
      );
      expect(res['status'], 404);
    });

    test('closed session returns 404 on resolve', () async {
      final store = InMemorySessionStore();
      final app = _appWithStore(store);
      await _postJson(app, '/v1/sessions', _reg(sessionId: 's-close'));
      await _delete(app, '/v1/sessions/s-close');
      final res = await _get(
        app,
        '/v1/sessions/${hashInvitationCode('ABCDEFGHJKMNPQRSTV')}',
      );
      expect(res['status'], 404);
    });

    test('heartbeat extends and unknown session returns 404', () async {
      final store = InMemorySessionStore();
      final app = _appWithStore(store);
      await _postJson(app, '/v1/sessions', _reg(sessionId: 's-hb'));

      final hb = await _postJson(app, '/v1/sessions/s-hb/heartbeat', {
        'ttlSec': 120,
      });
      expect(hb['status'], 200);
      expect(hb['body']['accepted'], true);

      final unknown = await _postJson(app, '/v1/sessions/nope/heartbeat', {
        'ttlSec': 120,
      });
      expect(unknown['status'], 404);
    });

    test('join request flow: submit, list, approve, decision', () async {
      final store = InMemorySessionStore();
      final app = _appWithStore(store);
      final codeHash = hashInvitationCode('ABCDEFGHJKMNPQRSTV');

      // host registers first
      await _postJson(app, '/v1/sessions', _reg());

      // resolve first (joiner)
      final resolved = await _get(app, '/v1/sessions/$codeHash');
      expect(resolved['status'], 200);
      final sessionId = resolved['body']['sessionId'];

      // joiner submits join request
      final submitted = await _postJson(
        app,
        '/v1/sessions/$sessionId/join-requests',
        {'displayName': 'Guest'},
      );
      expect(submitted['status'], 201);
      final requestId = submitted['body']['requestId'];

      // host lists pending requests
      final listed = await _get(app, '/v1/sessions/$sessionId/join-requests');
      expect(listed['status'], 200);
      expect((listed['body']['requests'] as List).length, 1);

      // joiner polls decision while pending
      final pending = await _get(app, '/v1/join-requests/$requestId/decision');
      expect(pending['status'], 200);
      expect(pending['body']['status'], 'pending');

      // host approves
      final grant = base64UrlEncode(List<int>.generate(32, (i) => i));
      final approved = await _postJson(
        app,
        '/v1/sessions/$sessionId/join-requests/$requestId/approve',
        {'joinSecret': grant},
      );
      expect(approved['status'], 200);
      expect(approved['body']['joinSecret'], grant);

      // joiner sees approval
      final decision = await _get(app, '/v1/join-requests/$requestId/decision');
      expect(decision['status'], 200);
      expect(decision['body']['status'], 'approved');
      expect(decision['body']['joinSecret'], grant);
    });

    test('host can reject a join request', () async {
      final store = InMemorySessionStore();
      final app = _appWithStore(store);
      await _postJson(app, '/v1/sessions', _reg(sessionId: 's-reject'));
      final sessionId = 's-reject';
      final submitted = await _postJson(
        app,
        '/v1/sessions/$sessionId/join-requests',
        {'displayName': 'Guest'},
      );
      final requestId = submitted['body']['requestId'];

      final rejected = await _postJson(
        app,
        '/v1/sessions/$sessionId/join-requests/$requestId/reject',
        {'reason': 'Friends only tonight.'},
      );
      expect(rejected['status'], 200);

      final decision = await _get(app, '/v1/join-requests/$requestId/decision');
      expect(decision['status'], 200);
      expect(decision['body']['status'], 'rejected');
      expect(decision['body']['errorCode'], 'joinRejected');
      expect(decision['body']['message'], 'Friends only tonight.');
    });

    test('join request to full session is rejected', () async {
      final store = InMemorySessionStore();
      final app = _appWithStore(store);
      await _postJson(
        app,
        '/v1/sessions',
        _reg(sessionId: 's-full2', maxPlayers: 1, currentPlayers: 1),
      );
      final res = await _postJson(app, '/v1/sessions/s-full2/join-requests', {
        'displayName': 'Guest',
      });
      expect(res['status'], 409);
      expect(res['body']['error'], 'lobbyFull');
    });

    test('rate limiting on repeated failed lookups', () async {
      final store = InMemorySessionStore();
      final app = _appWithStore(store);
      final codeHash = hashInvitationCode('ABCDEFGHJKMNPQRSTV');
      // First failed lookup records but doesn't limit yet.
      await _get(app, '/v1/sessions/$codeHash');
      for (var i = 0; i < maxFailedLookupsPerIdentifier; i++) {
        await _get(app, '/v1/sessions/$codeHash');
      }
      final limited = await _get(app, '/v1/sessions/$codeHash');
      expect(limited['status'], 429);
      expect(limited['body']['error'], 'rateLimited');
    });
  });
}
