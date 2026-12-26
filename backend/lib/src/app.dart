library;

import 'package:shelf/shelf.dart';

import 'store/session_store.dart';
import 'store/in_memory_store.dart';
import 'store/dynamodb_store.dart';
import 'config.dart';
import 'logger.dart';
import 'errors.dart';
import 'handlers/sessions.dart';
import 'handlers/join_requests.dart';
import 'handlers/health.dart';
import 'util.dart';

import 'package:aws_client/dynamo_document.dart';

/// Builds the [shelf.Handler] for the signaling API.
Handler buildApp({SessionStore? store}) {
  SignalingConfig.validate();

  final SessionStore effectiveStore =
      store ??
      (SignalingConfig.useDynamoDb
          ? _buildDynamoDbStore()
          : InMemorySessionStore());

  final sessions = SessionsHandler(effectiveStore);
  final joinRequests = JoinRequestsHandler(effectiveStore);

  final pipeline = Pipeline()
      .addMiddleware(_loggingMiddleware())
      .addMiddleware(_errorMiddleware())
      .addHandler(_cors(_router(sessions, joinRequests, effectiveStore)));

  return pipeline;
}

DocumentClientAdapter _buildDynamoDbClient() {
  return DocumentClientAdapter(
    DocumentClient(
      region: SignalingConfig.awsRegion!,
      endpointUrl: SignalingConfig.dynamodbEndpointUrl,
    ),
    SignalingConfig.dynamodbTableName!,
  );
}

SessionStore _buildDynamoDbStore() {
  return DynamoDbSessionStore(
    client: _buildDynamoDbClient(),
    tableName: SignalingConfig.dynamodbTableName!,
  );
}

/// Simple method+path router.
Handler _router(
  SessionsHandler sessions,
  JoinRequestsHandler joinRequests,
  SessionStore store,
) {
  return (Request request) async {
    final path = request.url.path;
    final segments = path.split('/').where((s) => s.isNotEmpty).toList();
    final m = request.method;

    bool matches(List<String> expected) {
      if (segments.length != expected.length) return false;
      for (var i = 0; i < expected.length; i++) {
        if (segments[i] != expected[i]) return false;
      }
      return true;
    }

    // /v1/health
    if (matches(<String>['v1', 'health']) && m == 'GET') {
      return healthHandler(store);
    }

    // /v1/sessions
    if (matches(<String>['v1', 'sessions']) && m == 'POST') {
      return sessions.registerSession(request);
    }

    // /v1/sessions/<codeHash>
    if (segments.length == 3 &&
        segments[0] == 'v1' &&
        segments[1] == 'sessions' &&
        m == 'GET') {
      return sessions.resolveSession(request, segments[2]);
    }

    // /v1/sessions/<sessionId>/join-requests
    if (segments.length == 4 &&
        segments[0] == 'v1' &&
        segments[1] == 'sessions' &&
        segments[3] == 'join-requests') {
      final sessionId = segments[2];
      if (m == 'POST') {
        return joinRequests.submitJoinRequest(request, sessionId);
      }
      if (m == 'GET') {
        return joinRequests.listJoinRequests(request, sessionId);
      }
    }

    // /v1/sessions/<sessionId>/join-requests/<requestId>/approve|reject
    if (segments.length == 6 &&
        segments[0] == 'v1' &&
        segments[1] == 'sessions' &&
        segments[3] == 'join-requests' &&
        (segments[5] == 'approve' || segments[5] == 'reject') &&
        m == 'POST') {
      final sessionId = segments[2];
      final requestId = segments[4];
      if (segments[5] == 'approve') {
        return joinRequests.approveJoinRequest(request, sessionId, requestId);
      }
      return joinRequests.rejectJoinRequest(request, sessionId, requestId);
    }

    // /v1/join-requests/<requestId>/decision
    if (segments.length == 4 &&
        segments[0] == 'v1' &&
        segments[1] == 'join-requests' &&
        segments[3] == 'decision' &&
        m == 'GET') {
      return joinRequests.getJoinDecision(request, segments[2]);
    }

    // /v1/sessions/<sessionId>/heartbeat
    if (segments.length == 4 &&
        segments[0] == 'v1' &&
        segments[1] == 'sessions' &&
        segments[3] == 'heartbeat' &&
        m == 'POST') {
      return sessions.heartbeat(request, segments[2]);
    }

    // /v1/sessions/<sessionId>
    if (segments.length == 3 &&
        segments[0] == 'v1' &&
        segments[1] == 'sessions' &&
        m == 'DELETE') {
      return sessions.closeSession(request, segments[2]);
    }

    return Response.notFound('Not found');
  };
}

Middleware _loggingMiddleware() {
  return (Handler handler) {
    return (Request request) async {
      final start = DateTime.now();
      final response = await handler(request);
      final duration = DateTime.now().difference(start).inMilliseconds;
      log.info(
        '${request.method} ${request.url.path} ${response.statusCode}',
        <String, Object?>{
          'method': request.method,
          'path': request.url.path,
          'statusCode': response.statusCode,
          'durationMs': duration,
        },
      );
      return response;
    };
  };
}

Middleware _errorMiddleware() {
  return (Handler handler) {
    return (Request request) async {
      try {
        return await handler(request);
      } on SignalingError catch (error) {
        log.warn('Signaling error: ${error.code.name}', <String, Object?>{
          'errorCode': error.code.name,
          'path': request.url.path,
        });
        return errorResponse(error);
      } catch (error) {
        log.error('Unexpected error: $error', <String, Object?>{
          'path': request.url.path,
          'error': error.toString(),
        });
        return errorResponse(
          const SignalingError(
            SignalingErrorCode.internalError,
            'Internal server error.',
          ),
        );
      }
    };
  };
}

Handler _cors(Handler handler) {
  return (Request request) async {
    if (request.method == 'OPTIONS') {
      return Response.ok(
        '',
        headers: {
          'Access-Control-Allow-Origin': '*',
          'Access-Control-Allow-Methods': 'GET,POST,DELETE,OPTIONS',
          'Access-Control-Allow-Headers': 'content-type',
        },
      );
    }
    final response = await handler(request);
    return response.change(
      headers: <String, String>{
        ...response.headers,
        'Access-Control-Allow-Origin': '*',
      },
    );
  };
}
