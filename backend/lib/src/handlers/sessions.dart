library;

import 'package:shelf/shelf.dart';

import '../models/session.dart';
import '../store/session_store.dart';
import '../errors.dart';
import '../util.dart';

/// Handlers for session lifecycle: register, resolve, heartbeat, close.
class SessionsHandler {
  SessionsHandler(this._store);

  final SessionStore _store;

  /// POST /v1/sessions — host session registration.
  Future<Response> registerSession(Request request) async {
    final body = await decodeJsonBody(request);
    final registration = SessionRegistration.fromJson(body);
    final result = await _store.registerSession(registration);
    if (result.error != null) {
      return errorResponse(result.error!);
    }
    return jsonResponse(result.value!.toJson());
  }

  /// GET /v1/sessions/:codeHash — session discovery / resolve.
  Future<Response> resolveSession(Request request, String codeHash) async {
    final isLimited = await _store.isRateLimited('signaling-api');
    if (isLimited) {
      return errorResponse(
        const SignalingError(
          SignalingErrorCode.rateLimited,
          'Too many failed lookup attempts. Try again later.',
        ),
      );
    }
    final session = await _store.resolveSession(codeHash);
    if (session == null) {
      await _store.recordFailedLookup('signaling-api');
      return errorResponse(
        const SignalingError(
          SignalingErrorCode.sessionNotFound,
          'The invitation code does not match any active game.',
        ),
      );
    }
    return jsonResponse(session.toJson());
  }

  /// POST /v1/sessions/:sessionId/heartbeat — host heartbeat.
  Future<Response> heartbeat(Request request, String sessionId) async {
    final body = await decodeJsonBody(request);
    final ttlSec = body['ttlSec'];
    if (ttlSec is! int || ttlSec <= 0) {
      return errorResponse(
        const SignalingError(
          SignalingErrorCode.invalidRequest,
          'ttlSec must be a positive integer.',
        ),
      );
    }
    final ok = await _store.heartbeat(
      sessionId,
      ttl: Duration(seconds: ttlSec),
    );
    if (!ok) {
      return errorResponse(
        const SignalingError(
          SignalingErrorCode.sessionNotFound,
          'Session not found, closed, or expired.',
        ),
      );
    }
    return jsonResponse({'accepted': true});
  }

  /// DELETE /v1/sessions/:sessionId — host-controlled session closure.
  Future<Response> closeSession(Request request, String sessionId) async {
    final ok = await _store.closeSession(sessionId);
    if (!ok) {
      return errorResponse(
        const SignalingError(
          SignalingErrorCode.sessionNotFound,
          'Session not found.',
        ),
      );
    }
    return jsonResponse({'accepted': true});
  }
}
