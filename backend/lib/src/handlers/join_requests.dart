library;

import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../store/session_store.dart';
import '../errors.dart';
import '../util.dart';

/// Handlers for join requests: submit, list, approve, reject, decision.
class JoinRequestsHandler {
  JoinRequestsHandler(this._store);

  final SessionStore _store;

  /// POST /v1/sessions/:sessionId/join-requests — submit a join request.
  Future<Response> submitJoinRequest(Request request, String sessionId) async {
    final body = await decodeJsonBody(request);
    final displayName = body['displayName'];
    if (displayName is! String ||
        displayName.trim().isEmpty ||
        displayName.trim().length > 40) {
      return errorResponse(
        const SignalingError(
          SignalingErrorCode.invalidRequest,
          'Display name must be between 1 and 40 characters.',
        ),
      );
    }
    final requestEntry = await _store.createJoinRequest(
      sessionId,
      displayName.trim(),
    );
    if (requestEntry == null) {
      return errorResponse(
        const SignalingError(
          SignalingErrorCode.lobbyFull,
          'The lobby is not accepting joins (unknown, expired, closed or full).',
        ),
      );
    }
    return jsonResponse(requestEntry.toJson(), statusCode: 201);
  }

  /// GET /v1/sessions/:sessionId/join-requests — list pending requests (host).
  Future<Response> listJoinRequests(Request request, String sessionId) async {
    final requests = await _store.listJoinRequests(sessionId);
    return jsonResponse(<String, Object?>{
      'requests': requests.map((r) => r.toJson()).toList(),
    });
  }

  /// POST /v1/sessions/:sessionId/join-requests/:requestId/approve — approve.
  Future<Response> approveJoinRequest(
    Request request,
    String sessionId,
    String requestId,
  ) async {
    final body = await decodeJsonBody(request);
    final joinSecret = body['joinSecret'];
    if (joinSecret is! String || joinSecret.isEmpty) {
      return errorResponse(
        const SignalingError(
          SignalingErrorCode.invalidRequest,
          'joinSecret is required.',
        ),
      );
    }
    final relayChannelId = body['relayChannelId'] as String?;
    final relayJoinToken = body['relayJoinToken'] as String?;
    final result = await _store.approveJoinRequest(
      requestId,
      joinSecret: joinSecret,
      relayChannelId: relayChannelId,
      relayJoinToken: relayJoinToken,
    );
    if (result.error != null) {
      return errorResponse(result.error!);
    }
    return jsonResponse(result.value!.toJson());
  }

  /// POST /v1/sessions/:sessionId/join-requests/:requestId/reject — reject.
  Future<Response> rejectJoinRequest(
    Request request,
    String sessionId,
    String requestId,
  ) async {
    final rawBody = await request.readAsString();
    String? reason;
    if (rawBody.trim().isNotEmpty) {
      final Object? decoded;
      try {
        decoded = jsonDecode(rawBody);
      } catch (_) {
        return errorResponse(
          const SignalingError(
            SignalingErrorCode.invalidRequest,
            'Invalid JSON body.',
          ),
        );
      }
      if (decoded is! Map) {
        return errorResponse(
          const SignalingError(
            SignalingErrorCode.invalidRequest,
            'Request body must be a JSON object.',
          ),
        );
      }
      final rawReason = decoded['reason'];
      if (rawReason is String && rawReason.trim().isNotEmpty) {
        final trimmed = rawReason.trim();
        reason = trimmed.length > 200 ? trimmed.substring(0, 200) : trimmed;
      }
    }
    final ok = await _store.rejectJoinRequest(requestId, reason: reason);
    if (!ok) {
      return errorResponse(
        SignalingError(
          SignalingErrorCode.sessionNotFound,
          'No pending join request with id "$requestId".',
        ),
      );
    }
    return jsonResponse({'accepted': true});
  }

  /// GET /v1/join-requests/:requestId/decision — joiner polls for approve/reject.
  Future<Response> getJoinDecision(Request request, String requestId) async {
    final grant = await _store.getApprovedGrant(requestId);
    if (grant != null) {
      return jsonResponse(<String, Object?>{
        'status': 'approved',
        'grantId': grant.grantId,
        'sessionId': grant.sessionId,
        'joinSecret': grant.joinSecret,
        'expiresAt': grant.expiresAt.toUtc().toIso8601String(),
        if (grant.relayChannelId != null)
          'relayChannelId': grant.relayChannelId,
        if (grant.relayJoinToken != null)
          'relayJoinToken': grant.relayJoinToken,
      });
    }
    final joinRequest = await _store.getJoinRequest(requestId);
    if (joinRequest != null && joinRequest.status == 'rejected') {
      return jsonResponse(<String, Object?>{
        'status': 'rejected',
        'errorCode': 'joinRejected',
        'message':
            joinRequest.rejectionReason ??
            'The host declined your request to join.',
      });
    }
    return jsonResponse(<String, Object?>{'status': 'pending'});
  }
}
