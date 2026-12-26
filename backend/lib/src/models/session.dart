library;

import 'dart:convert';

import '../errors.dart';

/// A direct TCP endpoint advertised by the host for approved joiners.
class DirectEndpoint {
  const DirectEndpoint({required this.host, required this.port});

  final String host;
  final int port;

  Map<String, Object?> toJson() => <String, Object?>{
    'host': host,
    'port': port,
  };

  factory DirectEndpoint.fromJson(Map<String, Object?> json) {
    final host = json['host'];
    final port = json['port'];
    if (host is! String || host.isEmpty) {
      throw const SignalingError(
        SignalingErrorCode.invalidRequest,
        'directEndpoints host is required.',
      );
    }
    if (port is! int || port < 1 || port > 65535) {
      throw const SignalingError(
        SignalingErrorCode.invalidRequest,
        'directEndpoints port must be 1-65535.',
      );
    }
    return DirectEndpoint(host: host, port: port);
  }
}

/// A public relay endpoint used as a fallback.
class ServiceEndpoint {
  const ServiceEndpoint({required this.host, required this.port});

  final String host;
  final int port;

  Map<String, Object?> toJson() => <String, Object?>{
    'host': host,
    'port': port,
  };
}

/// Input for host session registration.
class SessionRegistration {
  SessionRegistration({
    required this.sessionId,
    required this.invitationCode,
    required this.invitationTtlSec,
    required this.maxPlayers,
    required this.currentPlayers,
    required this.hostIdentityPublicKey,
    required this.directEndpoints,
    this.relay,
  });

  final String sessionId;

  /// Plaintext invitation code (hashed before storage; never persisted).
  final String invitationCode;
  final int invitationTtlSec;
  final int maxPlayers;
  final int currentPlayers;

  /// Base64url of the host's 32-byte Ed25519 identity public key.
  final String hostIdentityPublicKey;
  final List<DirectEndpoint> directEndpoints;
  final ServiceEndpoint? relay;

  Map<String, Object?> toJson() => <String, Object?>{
    'sessionId': sessionId,
    'invitationCode': invitationCode,
    'invitationTtlSec': invitationTtlSec,
    'maxPlayers': maxPlayers,
    'currentPlayers': currentPlayers,
    'hostIdentityPublicKey': hostIdentityPublicKey,
    'directEndpoints': directEndpoints.map((e) => e.toJson()).toList(),
    if (relay != null) 'relay': relay!.toJson(),
  };

  factory SessionRegistration.fromJson(Map<String, Object?> json) {
    final sessionId = json['sessionId'];
    final invitationCode = json['invitationCode'];
    final ttl = json['invitationTtlSec'];
    final maxPlayers = json['maxPlayers'];
    final currentPlayers = json['currentPlayers'];
    final publicKeyRaw = json['hostIdentityPublicKey'];
    if (publicKeyRaw is! String || publicKeyRaw.isEmpty) {
      throw const SignalingError(
        SignalingErrorCode.invalidRequest,
        'hostIdentityPublicKey is required.',
      );
    }
    final publicKeyBytes = base64Url.decode(publicKeyRaw);
    if (publicKeyBytes.length != 32) {
      throw const SignalingError(
        SignalingErrorCode.invalidRequest,
        'hostIdentityPublicKey must be 32 bytes.',
      );
    }
    final endpointsJson = json['directEndpoints'];

    final directEndpoints = <DirectEndpoint>[];
    if (endpointsJson is! List || endpointsJson.isEmpty) {
      throw const SignalingError(
        SignalingErrorCode.invalidRequest,
        'directEndpoints required.',
      );
    }
    for (final entry in endpointsJson) {
      directEndpoints.add(
        DirectEndpoint.fromJson(entry as Map<String, Object?>),
      );
    }

    ServiceEndpoint? relay;
    final relayJson = json['relay'];
    if (relayJson is Map<String, Object?>) {
      relay = ServiceEndpoint(
        host: relayJson['host'] as String,
        port: relayJson['port'] as int,
      );
    }

    return SessionRegistration(
      sessionId: sessionId as String,
      invitationCode: invitationCode as String,
      invitationTtlSec: ttl as int,
      maxPlayers: maxPlayers as int,
      currentPlayers: currentPlayers as int,
      hostIdentityPublicKey: publicKeyRaw,
      directEndpoints: directEndpoints,
      relay: relay,
    );
  }
}

/// Receipt returned after a successful registration.
class SessionReceipt {
  const SessionReceipt({required this.sessionId, required this.expiresAt});

  final String sessionId;
  final DateTime expiresAt;

  Map<String, Object?> toJson() => <String, Object?>{
    'sessionId': sessionId,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
  };
}

/// One registered session visible to discovery lookups.
class SessionRecord {
  const SessionRecord({
    required this.sessionId,
    required this.codeHash,
    required this.expiresAt,
    required this.maxPlayers,
    required this.currentPlayers,
    required this.hostIdentityPublicKey,
    required this.directEndpoints,
    this.relay,
    this.closed = false,
  });

  final String sessionId;
  final String codeHash;
  final DateTime expiresAt;
  final int maxPlayers;
  final int currentPlayers;
  final String hostIdentityPublicKey;
  final List<DirectEndpoint> directEndpoints;
  final ServiceEndpoint? relay;
  final bool closed;

  /// Whether the invitation has expired at [now] (exclusive boundary).
  bool isExpiredAt(DateTime now) => !now.isBefore(expiresAt);

  /// Whether the session can accept new joins at [now].
  bool isJoinableAt(DateTime now) =>
      !closed && !isExpiredAt(now) && currentPlayers < maxPlayers;

  Map<String, Object?> toJson() => <String, Object?>{
    'sessionId': sessionId,
    'codeHash': codeHash,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
    'maxPlayers': maxPlayers,
    'currentPlayers': currentPlayers,
    'hostIdentityPublicKey': hostIdentityPublicKey,
    'directEndpoints': directEndpoints.map((e) => e.toJson()).toList(),
    if (relay != null) 'relay': relay!.toJson(),
    'closed': closed,
  };
}

/// A single-use join grant staged by the host for an approved joiner.
class JoinGrant {
  const JoinGrant({
    required this.grantId,
    required this.sessionId,
    required this.joinSecret,
    required this.expiresAt,
    this.relayChannelId,
    this.relayJoinToken,
  });

  final String grantId;
  final String sessionId;

  /// 32 random bytes encoded as base64url.
  final String joinSecret;
  final DateTime expiresAt;

  /// Optional relay pairing credentials issued by the host for this grant.
  final String? relayChannelId;
  final String? relayJoinToken;

  Map<String, Object?> toJson() => <String, Object?>{
    'grantId': grantId,
    'sessionId': sessionId,
    'joinSecret': joinSecret,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
    if (relayChannelId != null) 'relayChannelId': relayChannelId,
    if (relayJoinToken != null) 'relayJoinToken': relayJoinToken,
  };

  /// Whether the grant has expired at [now] (exclusive boundary).
  bool isExpiredAt(DateTime now) => !now.isBefore(expiresAt);

  factory JoinGrant.fromJson(Map<String, Object?> json) {
    return JoinGrant(
      grantId: json['grantId'] as String,
      sessionId: json['sessionId'] as String,
      joinSecret: json['joinSecret'] as String,
      expiresAt: DateTime.parse(json['expiresAt'] as String),
      relayChannelId: json['relayChannelId'] as String?,
      relayJoinToken: json['relayJoinToken'] as String?,
    );
  }
}

/// A pending join request from a joiner.
class JoinRequest {
  JoinRequest({
    required this.requestId,
    required this.sessionId,
    required this.displayName,
    required this.requestedAt,
    required this.expiresAt,
    this.status = 'pending',
    this.rejectionReason,
  });

  final String requestId;
  final String sessionId;
  final String displayName;
  final DateTime requestedAt;
  final DateTime expiresAt;
  String status; // pending, approved, rejected, withdrawn
  String? rejectionReason;

  Map<String, Object?> toJson() => <String, Object?>{
    'requestId': requestId,
    'sessionId': sessionId,
    'displayName': displayName,
    'requestedAt': requestedAt.toUtc().toIso8601String(),
    'expiresAt': expiresAt.toUtc().toIso8601String(),
    'status': status,
    if (rejectionReason != null) 'rejectionReason': rejectionReason,
  };
}
