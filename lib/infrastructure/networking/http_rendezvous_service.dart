import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../game_engine/game_engine.dart';
import 'crypto_helpers.dart';

/// JSON field names shared with the signaling backend.
abstract class _HttpField {
  static const String sessionId = 'sessionId';
  static const String invitationCode = 'invitationCode';
  static const String invitationCodeHash = 'invitationCodeHash';
  static const String invitationTtlSec = 'invitationTtlSec';
  static const String maxPlayers = 'maxPlayers';
  static const String currentPlayers = 'currentPlayers';
  static const String hostIdentityPublicKey = 'hostIdentityPublicKey';
  static const String directEndpoints = 'directEndpoints';
  static const String host = 'host';
  static const String port = 'port';
  static const String expiresAt = 'expiresAt';
  static const String requestId = 'requestId';
  static const String displayName = 'displayName';
  static const String requestedAt = 'requestedAt';
  static const String reason = 'reason';
  static const String message = 'message';
  static const String joinSecret = 'joinSecret';
  static const String grantExpiresAt = 'grantExpiresAt';
  static const String relayChannelId = 'relayChannelId';
  static const String relayJoinToken = 'relayJoinToken';
  static const String errorCode = 'errorCode';
  static const String status = 'status';
  static const String relay = 'relay';
  static const String endpoint = 'endpoint';
  static const String ttlSec = 'ttlSec';
}

/// Default polling interval for host-side event discovery and joiner-side
/// decision polling over HTTP.
const Duration _httpPollInterval = Duration(seconds: 2);

/// Default timeout for individual HTTP signaling requests.
const Duration _httpRequestTimeout = Duration(seconds: 10);

/// Maximum time to wait for a join decision (host approval or rejection).
const Duration _httpJoinDecisionTimeout = Duration(seconds: 120);

/// Error produced by an HTTP signaling request.
class _HttpSignalingException implements Exception {
  _HttpSignalingException(this.code, this.message, {this.backendCode});

  final NetworkErrorCode code;
  final String message;
  final String? backendCode;

  @override
  String toString() => 'HttpSignalingError(${code.name}): $message';
}

/// Maps an HTTP status code to a [NetworkErrorCode].
NetworkErrorCode _statusCodeToErrorCode(int statusCode) {
  switch (statusCode) {
    case 400:
      return NetworkErrorCode.invalidMessage;
    case 401:
      return NetworkErrorCode.unauthorized;
    case 404:
      return NetworkErrorCode.connectionFailed;
    case 409:
      return NetworkErrorCode.lobbyFull;
    case 429:
      return NetworkErrorCode.rateLimited;
    case 500:
      return NetworkErrorCode.internalError;
    default:
      return NetworkErrorCode.connectionFailed;
  }
}

/// Throws [_HttpSignalingException] when [statusCode] is not successful.
void _throwOnError(int statusCode, String body) {
  if (statusCode >= 200 && statusCode < 300) return;
  var code = _statusCodeToErrorCode(statusCode);
  String? backendCode;
  var message = body.isEmpty
      ? 'HTTP $statusCode'
      : body.length > 512
      ? '${body.substring(0, 512)}...'
      : body;
  if (body.isNotEmpty) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final rawError = decoded['error'];
        if (rawError is String && rawError.isNotEmpty) {
          backendCode = rawError;
          final exact = NetworkErrorCode.values
              .where((candidate) => candidate.name == rawError)
              .firstOrNull;
          if (exact != null) {
            code = exact;
          } else if (rawError == 'invalidRequest') {
            code = NetworkErrorCode.invalidMessage;
          }
        }
        final rawMessage = decoded['message'];
        if (rawMessage is String && rawMessage.isNotEmpty) {
          message = rawMessage.length > 512
              ? '${rawMessage.substring(0, 512)}...'
              : rawMessage;
        }
      }
    } catch (_) {
      // Non-JSON error body: keep the status fallback and raw message.
    }
  }
  throw _HttpSignalingException(code, message, backendCode: backendCode);
}

/// HTTP client helper for the signaling API.
///
/// Issues JSON requests to a single base URL and decodes JSON responses.
class HttpSignalingClient {
  HttpSignalingClient(this._baseUrl);

  final Uri _baseUrl;
  final HttpClient _client = HttpClient();

  Future<Map<String, Object?>> _request(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) async {
    final uri = _baseUrl.replace(path: '${_baseUrl.path}$path');
    final request = await _client
        .openUrl(method, uri)
        .timeout(_httpRequestTimeout);
    request.headers.contentType = ContentType.json;
    if (body != null) {
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close().timeout(_httpRequestTimeout);
    final responseBody = await response.transform(utf8.decoder).join();
    _throwOnError(response.statusCode, responseBody);
    if (responseBody.isEmpty) return <String, Object?>{};
    final decoded = jsonDecode(responseBody);
    if (decoded is! Map<String, dynamic>) {
      throw _HttpSignalingException(
        NetworkErrorCode.invalidMessage,
        'Response body must be a JSON object.',
      );
    }
    return decoded.cast<String, Object?>();
  }

  Future<Map<String, Object?>> post(
    String path, {
    Map<String, Object?>? body,
  }) => _request('POST', path, body: body);

  Future<Map<String, Object?>> get(String path) => _request('GET', path);

  Future<Map<String, Object?>> delete(String path) => _request('DELETE', path);

  void close() {
    _client.close();
  }
}

/// Host-side rendezvous channel over HTTP.
///
/// Registers a session with the signaling backend, polls for incoming join
/// requests, and exposes approve/reject/updatePresence/close operations over
/// HTTP. The events stream emits [RendezvousHostEvent] instances translated
/// from polled backend state.
class HttpRendezvousHostChannel implements RendezvousHostChannel {
  HttpRendezvousHostChannel(this._http, this._sessionId);

  final HttpSignalingClient _http;
  final String _sessionId;
  final StreamController<RendezvousHostEvent> _events =
      StreamController<RendezvousHostEvent>.broadcast();
  Timer? _pollTimer;
  final Set<String> _knownRequestIds = <String>{};
  bool _closed = false;

  @override
  Stream<RendezvousHostEvent> get events => _events.stream;

  @override
  Future<MultiplayerOperationResult> register(
    HostRegistration registration,
  ) async {
    if (_closed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'The rendezvous channel is closed.',
      );
    }

    final codeHash = sha256Hex(
      utf8.encode(registration.invitationCode.normalized),
    );

    try {
      final response = await _http.post(
        '/v1/sessions',
        body: <String, Object?>{
          _HttpField.sessionId: registration.sessionId,
          _HttpField.invitationCode: registration.invitationCode.normalized,
          _HttpField.invitationCodeHash: codeHash,
          _HttpField.invitationTtlSec: registration.invitationTtl.inSeconds,
          _HttpField.maxPlayers: registration.maxPlayers,
          _HttpField.currentPlayers: registration.currentPlayers,
          _HttpField.hostIdentityPublicKey: registration.hostIdentityPublicKey,
          _HttpField.directEndpoints: <Object?>[
            for (final ep in registration.directEndpoints)
              <String, Object?>{
                _HttpField.host: ep.host,
                _HttpField.port: ep.port,
              },
          ],
          if (registration.relay != null)
            _HttpField.relay: <String, Object?>{
              _HttpField.host: registration.relay!.host,
              _HttpField.port: registration.relay!.port,
            },
        },
      );

      final expiresAtStr = response[_HttpField.expiresAt];
      if (expiresAtStr is! String) {
        return MultiplayerOperationResult.rejectedMessage(
          NetworkErrorCode.invalidMessage,
          'Registration response missing expiresAt.',
        );
      }

      _startPolling();

      return const MultiplayerOperationResult.accepted(
        'Registered with the rendezvous service.',
      );
    } on _HttpSignalingException catch (error) {
      return MultiplayerOperationResult.rejected(
        NetworkError(error.code, error.message),
      );
    } on SocketException catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Registration failed: $error',
      );
    } catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Registration failed: $error',
      );
    }
  }

  void _startPolling() {
    if (_pollTimer != null || _closed) return;
    _pollTimer = Timer.periodic(_httpPollInterval, (_) {
      if (_closed) {
        _pollTimer?.cancel();
        _pollTimer = null;
        return;
      }
      unawaited(_pollJoinRequests());
    });
  }

  Future<void> _pollJoinRequests() async {
    try {
      final response = await _http.get(
        '/v1/sessions/$_sessionId/join-requests',
      );
      final requestsJson = response['requests'];
      if (requestsJson is! List) return;

      final currentIds = <String>{};
      final newRequests = <Map<String, Object?>>[];

      for (final entry in requestsJson) {
        if (entry is! Map) continue;
        final id = entry[_HttpField.requestId];
        if (id is! String) continue;
        currentIds.add(id);
        if (!_knownRequestIds.contains(id)) {
          newRequests.add(entry.cast<String, Object?>());
        }
      }

      final withdrawn = _knownRequestIds.where(
        (id) => !currentIds.contains(id),
      );

      for (final request in newRequests) {
        final displayName = request[_HttpField.displayName] is String
            ? request[_HttpField.displayName] as String
            : '';
        final requestedAt =
            _parseIsoDateTime(request[_HttpField.requestedAt]) ??
            DateTime.now();
        final expiresAt =
            _parseIsoDateTime(request[_HttpField.expiresAt]) ??
            requestedAt.add(const Duration(minutes: 2));
        _events.add(
          RendezvousJoinRequestedEvent(
            PendingJoinRequest(
              requestId: request[_HttpField.requestId] as String,
              displayName: displayName,
              requestedAt: requestedAt,
              expiresAt: expiresAt,
            ),
          ),
        );
      }

      for (final id in withdrawn) {
        _events.add(RendezvousJoinWithdrawnEvent(id));
      }

      _knownRequestIds
        ..clear()
        ..addAll(currentIds);
    } catch (_) {
      // Polling failures are non-fatal; the next poll will retry.
    }
  }

  @override
  Future<MultiplayerOperationResult> approve(
    String requestId,
    ApprovalGrant grant,
  ) async {
    if (_closed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'The rendezvous channel is closed.',
      );
    }

    try {
      await _http.post(
        '/v1/sessions/$_sessionId/join-requests/$requestId/approve',
        body: <String, Object?>{
          _HttpField.joinSecret: grant.joinSecret,
          if (grant.relayChannel != null) ...<String, Object?>{
            _HttpField.relayChannelId: grant.relayChannel!.channelId,
            _HttpField.relayJoinToken: grant.relayChannel!.joinToken,
          },
        },
      );
      return const MultiplayerOperationResult.accepted(
        'Join request approved.',
      );
    } on _HttpSignalingException catch (error) {
      return MultiplayerOperationResult.rejected(
        NetworkError(error.code, error.message),
      );
    } on SocketException catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Approval failed: $error',
      );
    } catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Approval failed: $error',
      );
    }
  }

  @override
  Future<MultiplayerOperationResult> reject(
    String requestId, {
    String reason = 'The host declined your request to join.',
  }) async {
    if (_closed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'The rendezvous channel is closed.',
      );
    }

    try {
      await _http.post(
        '/v1/sessions/$_sessionId/join-requests/$requestId/reject',
        body: <String, Object?>{_HttpField.reason: reason},
      );
      return const MultiplayerOperationResult.accepted(
        'Join request rejected.',
      );
    } on _HttpSignalingException catch (error) {
      return MultiplayerOperationResult.rejected(
        NetworkError(error.code, error.message),
      );
    } on SocketException catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Reject failed: $error',
      );
    } catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Reject failed: $error',
      );
    }
  }

  @override
  Future<MultiplayerOperationResult> updatePresence({
    required int currentPlayers,
    required int approvedOutstanding,
    required bool closed,
  }) async {
    if (_closed) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'The rendezvous channel is closed.',
      );
    }

    try {
      if (closed) {
        await _http.delete('/v1/sessions/$_sessionId');
        return const MultiplayerOperationResult.accepted('Session closed.');
      }
      await _http.post(
        '/v1/sessions/$_sessionId/heartbeat',
        body: <String, Object?>{_HttpField.ttlSec: 900},
      );
      return const MultiplayerOperationResult.accepted('Presence updated.');
    } on _HttpSignalingException catch (error) {
      return MultiplayerOperationResult.rejected(
        NetworkError(error.code, error.message),
      );
    } on SocketException catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Presence update failed: $error',
      );
    } catch (error) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionFailed,
        'Presence update failed: $error',
      );
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    try {
      await _http.delete('/v1/sessions/$_sessionId');
    } catch (_) {
      // Best effort; the session may already be closed or expired.
    }
    await _events.close();
    _http.close();
  }

  static DateTime? _parseIsoDateTime(Object? value) {
    if (value is! String) return null;
    try {
      return DateTime.parse(value);
    } catch (_) {
      return null;
    }
  }
}

/// Joiner-side rendezvous channel over HTTP.
///
/// Resolves an invitation code, submits a join request, and polls for the
/// host's approval or rejection decision. The events stream emits stage
/// progress events while the request is in flight.
class HttpRendezvousJoinChannel implements RendezvousJoinChannel {
  HttpRendezvousJoinChannel(this._http);

  final HttpSignalingClient _http;
  final StreamController<RendezvousJoinEvent> _events =
      StreamController<RendezvousJoinEvent>.broadcast();
  Completer<RendezvousJoinDecision>? _decision;
  bool _closed = false;

  @override
  Stream<RendezvousJoinEvent> get events => _events.stream;

  @override
  Future<RendezvousJoinDecision> requestJoin({
    required String code,
    required String displayName,
  }) async {
    if (_closed) {
      return RendezvousJoinDecision.rejected(
        NetworkError(
          NetworkErrorCode.connectionLost,
          'The rendezvous channel is closed.',
        ),
      );
    }

    _decision = Completer<RendezvousJoinDecision>();

    try {
      // Stage 1: resolving / contacting.
      _events.add(
        const RendezvousJoinStageEvent(
          stage: RendezvousJoinStage.contacting,
          message: 'Resolving the invitation code.',
        ),
      );

      // Parse and hash the invitation code.
      final parsed = InvitationCode.tryParse(code);
      if (parsed == null) {
        return _rejectDecision(
          NetworkErrorCode.invalidInvitationCode,
          'The invitation code is not valid.',
        );
      }
      final codeHash = sha256Hex(utf8.encode(parsed.normalized));

      // Resolve the session by code hash.
      final sessionRecord = await _http.get('/v1/sessions/$codeHash');

      final sessionId = sessionRecord[_HttpField.sessionId];
      if (sessionId is! String || sessionId.isEmpty) {
        return _rejectDecision(
          NetworkErrorCode.connectionFailed,
          'The invitation code does not match any active game.',
        );
      }

      final hostIdentityPublicKey =
          sessionRecord[_HttpField.hostIdentityPublicKey] as String?;
      final endpointsJson = sessionRecord[_HttpField.directEndpoints];
      final directEndpoints = <DirectEndpoint>[];
      if (endpointsJson is List) {
        for (final entry in endpointsJson) {
          if (entry is! Map) continue;
          final epHost = entry[_HttpField.host];
          final epPort = entry[_HttpField.port];
          if (epHost is String &&
              epHost.isNotEmpty &&
              epPort is int &&
              epPort >= 1 &&
              epPort <= 65535) {
            directEndpoints.add(DirectEndpoint(epHost, epPort));
          }
        }
      }

      ServiceEndpoint? relayEndpoint;
      final relayJson = sessionRecord[_HttpField.relay];
      if (relayJson is Map<String, Object?>) {
        // The signaling API returns the relay endpoint either as a flat
        // `{host, port}` record (current backend) or nested under `endpoint`
        // with channel credentials (legacy shape).
        final endpointJson =
            relayJson[_HttpField.endpoint] is Map<String, Object?>
            ? relayJson[_HttpField.endpoint] as Map<String, Object?>
            : relayJson;
        final epHost = endpointJson[_HttpField.host];
        final epPort = endpointJson[_HttpField.port];
        if (epHost is String &&
            epHost.isNotEmpty &&
            epPort is int &&
            epPort >= 1 &&
            epPort <= 65535) {
          relayEndpoint = ServiceEndpoint(epHost, epPort);
        }
      }

      // Stage 2: submit the join request.
      _events.add(
        const RendezvousJoinStageEvent(
          stage: RendezvousJoinStage.contacting,
          message: 'Submitting join request to the host.',
        ),
      );

      final submitResponse = await _http.post(
        '/v1/sessions/$sessionId/join-requests',
        body: <String, Object?>{_HttpField.displayName: displayName},
      );

      final requestId = submitResponse[_HttpField.requestId];
      if (requestId is! String || requestId.isEmpty) {
        return _rejectDecision(
          NetworkErrorCode.invalidMessage,
          'The rendezvous service did not return a request id.',
        );
      }

      // Stage 3: awaiting approval.
      _events.add(
        const RendezvousJoinStageEvent(
          stage: RendezvousJoinStage.awaitingApproval,
          message: 'Waiting for the host to approve your request.',
        ),
      );

      // Poll for the decision.
      return await _pollDecision(
        requestId,
        hostIdentityPublicKey,
        directEndpoints,
        relayEndpoint,
      );
    } on _HttpSignalingException catch (error) {
      final code = switch (error.backendCode) {
        'sessionNotFound' ||
        'sessionExpired' ||
        'grantNotFound' => NetworkErrorCode.invalidInvitationCode,
        'sessionClosed' ||
        'invitationClosed' => NetworkErrorCode.invitationClosed,
        'invitationExpired' ||
        'grantExpired' => NetworkErrorCode.invitationExpired,
        'grantAlreadyClaimed' => NetworkErrorCode.replayDetected,
        _ => error.code,
      };
      return RendezvousJoinDecision.rejected(NetworkError(code, error.message));
    } on SocketException catch (error) {
      return RendezvousJoinDecision.rejected(
        NetworkError(
          NetworkErrorCode.connectionFailed,
          'Failed to contact the rendezvous service: $error',
        ),
      );
    } catch (error) {
      return RendezvousJoinDecision.rejected(
        NetworkError(
          NetworkErrorCode.connectionFailed,
          'Join request failed: $error',
        ),
      );
    }
  }

  RendezvousJoinDecision _rejectDecision(
    NetworkErrorCode code,
    String message,
  ) {
    _decision?.complete(
      RendezvousJoinDecision.rejected(NetworkError(code, message)),
    );
    _decision = null;
    return RendezvousJoinDecision.rejected(NetworkError(code, message));
  }

  Future<RendezvousJoinDecision> _pollDecision(
    String requestId,
    String? hostIdentityPublicKey,
    List<DirectEndpoint> directEndpoints,
    ServiceEndpoint? relayEndpoint,
  ) async {
    final deadline = DateTime.now().add(_httpJoinDecisionTimeout);

    while (!_closed && DateTime.now().isBefore(deadline)) {
      try {
        final response = await _http.get(
          '/v1/join-requests/$requestId/decision',
        );
        final status = response[_HttpField.status];

        if (status == 'approved') {
          final sessionId = response[_HttpField.sessionId] as String?;
          final joinSecret = response[_HttpField.joinSecret] as String?;
          final expiresAtStr =
              (response[_HttpField.grantExpiresAt] ?? response['expiresAt'])
                  as String?;
          final grantExpiresAt = expiresAtStr != null
              ? DateTime.tryParse(expiresAtStr)
              : null;
          final relayChannelId = response[_HttpField.relayChannelId] as String?;
          final relayJoinToken = response[_HttpField.relayJoinToken] as String?;

          if (joinSecret == null || joinSecret.isEmpty) {
            return RendezvousJoinDecision.rejected(
              NetworkError(
                NetworkErrorCode.invalidMessage,
                'The join secret was missing from the approval decision.',
              ),
            );
          }

          RelayEndpointInfo? resolvedRelay;
          if (relayEndpoint != null &&
              relayChannelId != null &&
              relayChannelId.isNotEmpty &&
              relayJoinToken != null &&
              relayJoinToken.isNotEmpty) {
            resolvedRelay = RelayEndpointInfo(
              endpoint: relayEndpoint,
              channelId: relayChannelId,
              joinToken: relayJoinToken,
            );
          }

          final decision = RendezvousJoinDecision.approved(
            requestId: requestId,
            sessionId: sessionId ?? '',
            displayName: '',
            joinSecret: joinSecret,
            hostIdentityPublicKey: hostIdentityPublicKey,
            hostIdentityFingerprint: hostIdentityPublicKey != null
                ? identityFingerprint(base64Url.decode(hostIdentityPublicKey))
                : null,
            directEndpoints: directEndpoints,
            relay: resolvedRelay,
            grantExpiresAt: grantExpiresAt,
          );
          _decision?.complete(decision);
          _decision = null;
          return decision;
        }

        if (status == 'rejected') {
          final codeName = response[_HttpField.errorCode] is String
              ? response[_HttpField.errorCode] as String
              : NetworkErrorCode.joinRejected.name;
          final code =
              NetworkErrorCode.values
                  .where((c) => c.name == codeName)
                  .firstOrNull ??
              NetworkErrorCode.joinRejected;
          final message = response[_HttpField.message] is String
              ? response[_HttpField.message] as String
              : 'The join request was rejected.';
          return RendezvousJoinDecision.rejected(NetworkError(code, message));
        }

        // Still pending; continue polling.
      } on _HttpSignalingException catch (error) {
        return RendezvousJoinDecision.rejected(
          NetworkError(error.code, error.message),
        );
      } on SocketException catch (error) {
        return RendezvousJoinDecision.rejected(
          NetworkError(
            NetworkErrorCode.connectionFailed,
            'Decision polling failed: $error',
          ),
        );
      } catch (error) {
        return RendezvousJoinDecision.rejected(
          NetworkError(
            NetworkErrorCode.connectionFailed,
            'Decision polling failed: $error',
          ),
        );
      }

      await Future<void>.delayed(_httpPollInterval);
    }

    return RendezvousJoinDecision.rejected(
      NetworkError(
        NetworkErrorCode.joinTimedOut,
        'The join request timed out waiting for host approval.',
      ),
    );
  }

  @override
  Future<void> cancel() async {
    _decision?.complete(
      RendezvousJoinDecision.rejected(
        NetworkError(
          NetworkErrorCode.joinTimedOut,
          'The join request was cancelled.',
        ),
      ),
    );
    _decision = null;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (_decision != null && !_decision!.isCompleted) {
      _decision!.complete(
        RendezvousJoinDecision.rejected(
          NetworkError(
            NetworkErrorCode.connectionLost,
            'The rendezvous channel is closed.',
          ),
        ),
      );
      _decision = null;
    }
    await _events.close();
    _http.close();
  }
}

/// Factory that creates HTTP-backed rendezvous channels connected to a
/// signaling backend.
class HttpRendezvousClientFactory implements RendezvousClientFactory {
  HttpRendezvousClientFactory(this.baseUrl);

  /// Base URL of the signaling backend (e.g. `http://127.0.0.1:8080`).
  final Uri baseUrl;

  @override
  RendezvousHostChannel createHostChannel(ServiceEndpoint endpoint) {
    return _HttpHostChannel(baseUrl);
  }

  @override
  RendezvousJoinChannel createJoinChannel(ServiceEndpoint endpoint) {
    return _HttpJoinChannel(baseUrl);
  }
}

/// HTTP host channel that connects on demand per operation.
class _HttpHostChannel implements RendezvousHostChannel {
  _HttpHostChannel(this._baseUrl);

  final Uri _baseUrl;
  HttpRendezvousHostChannel? _channel;

  @override
  Stream<RendezvousHostEvent> get events =>
      _channel?.events ?? const Stream<RendezvousHostEvent>.empty();

  @override
  Future<MultiplayerOperationResult> register(
    HostRegistration registration,
  ) async {
    final http = HttpSignalingClient(_baseUrl);
    _channel = HttpRendezvousHostChannel(http, registration.sessionId);
    return _channel!.register(registration);
  }

  @override
  Future<MultiplayerOperationResult> approve(
    String requestId,
    ApprovalGrant grant,
  ) async {
    final channel = _channel;
    if (channel == null) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'Not connected to the rendezvous service.',
      );
    }
    return channel.approve(requestId, grant);
  }

  @override
  Future<MultiplayerOperationResult> reject(
    String requestId, {
    String reason = 'The host declined your request to join.',
  }) async {
    final channel = _channel;
    if (channel == null) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'Not connected to the rendezvous service.',
      );
    }
    return channel.reject(requestId, reason: reason);
  }

  @override
  Future<MultiplayerOperationResult> updatePresence({
    required int currentPlayers,
    required int approvedOutstanding,
    required bool closed,
  }) async {
    final channel = _channel;
    if (channel == null) {
      return MultiplayerOperationResult.rejectedMessage(
        NetworkErrorCode.connectionLost,
        'Not connected to the rendezvous service.',
      );
    }
    return channel.updatePresence(
      currentPlayers: currentPlayers,
      approvedOutstanding: approvedOutstanding,
      closed: closed,
    );
  }

  @override
  Future<void> close() async {
    await _channel?.close();
    _channel = null;
  }
}

/// HTTP join channel that connects on demand per operation.
class _HttpJoinChannel implements RendezvousJoinChannel {
  _HttpJoinChannel(this._baseUrl);

  final Uri _baseUrl;
  HttpRendezvousJoinChannel? _channel;

  @override
  Stream<RendezvousJoinEvent> get events =>
      _channel?.events ?? const Stream<RendezvousJoinEvent>.empty();

  @override
  Future<RendezvousJoinDecision> requestJoin({
    required String code,
    required String displayName,
  }) async {
    final http = HttpSignalingClient(_baseUrl);
    _channel = HttpRendezvousJoinChannel(http);
    return _channel!.requestJoin(code: code, displayName: displayName);
  }

  @override
  Future<void> cancel() async {
    final channel = _channel;
    if (channel == null) return;
    await channel.cancel();
  }

  @override
  Future<void> close() async {
    await _channel?.close();
    _channel = null;
  }
}
