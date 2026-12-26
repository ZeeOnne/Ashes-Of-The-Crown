import 'invitation_code.dart';
import 'lobby.dart';
import 'networking_contracts.dart';

/// Network address of a supporting service (rendezvous or relay).
class ServiceEndpoint {
  const ServiceEndpoint(this.host, this.port);

  final String host;
  final int port;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ServiceEndpoint && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(host, port);

  @override
  String toString() => '$host:$port';
}

/// A direct TCP endpoint the host is listening on for approved joiners.
class DirectEndpoint {
  const DirectEndpoint(this.host, this.port);

  final String host;
  final int port;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DirectEndpoint && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(host, port);

  @override
  String toString() => '$host:$port';
}

/// One single-use relay pairing opened by the host for an approved joiner.
///
/// The host connects to the relay first with [channelId] and [joinToken] and
/// waits; the joiner receives [channelId] and [joinToken] through the
/// rendezvous service and attaches to the same pairing. The relay only pipes
/// opaque bytes: the end-to-end encrypted session runs through it.
class RelayChannelGrant {
  const RelayChannelGrant({required this.channelId, required this.joinToken});

  final String channelId;
  final String joinToken;
}

/// Relay connection information handed to an approved joiner.
class RelayEndpointInfo {
  const RelayEndpointInfo({
    required this.endpoint,
    required this.channelId,
    required this.joinToken,
  });

  final ServiceEndpoint endpoint;
  final String channelId;
  final String joinToken;
}

/// Host registration sent to the rendezvous service.
///
/// The invitation code is hashed by the service and never stored in
/// plaintext. The service stores no player or game data.
class HostRegistration {
  const HostRegistration({
    required this.sessionId,
    required this.invitationCode,
    required this.invitationTtl,
    required this.maxPlayers,
    required this.currentPlayers,
    required this.hostIdentityPublicKey,
    required this.directEndpoints,
    this.relay,
  });

  final String sessionId;
  final InvitationCode invitationCode;
  final Duration invitationTtl;
  final int maxPlayers;
  final int currentPlayers;

  /// Base64url encoding of the host's ephemeral Ed25519 session identity key.
  final String hostIdentityPublicKey;
  final List<DirectEndpoint> directEndpoints;

  /// Public relay endpoint the host can open pairings on, or `null` when no
  /// relay fallback is configured.
  final ServiceEndpoint? relay;
}

/// Receipt returned by the rendezvous service after registration.
class HostRegistrationReceipt {
  const HostRegistrationReceipt({
    required this.sessionId,
    required this.expiresAt,
  });

  final String sessionId;
  final DateTime expiresAt;
}

/// A pending request from a friend who entered the invitation code.
class PendingJoinRequest {
  const PendingJoinRequest({
    required this.requestId,
    required this.displayName,
    required this.requestedAt,
    required this.expiresAt,
  });

  final String requestId;
  final String displayName;
  final DateTime requestedAt;
  final DateTime expiresAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PendingJoinRequest &&
          other.requestId == requestId &&
          other.displayName == displayName &&
          other.requestedAt == requestedAt &&
          other.expiresAt == expiresAt;

  @override
  int get hashCode =>
      Object.hash(requestId, displayName, requestedAt, expiresAt);
}

/// Host-supplied grant sent to the rendezvous service for one join request.
///
/// The host generates the high-entropy [joinSecret]; the rendezvous service
/// relays it to the approved joiner and forgets the request. The secret is
/// never sent to the relay and never appears on the direct wire in plaintext:
/// it only authenticates the encrypted handshake.
class ApprovalGrant {
  const ApprovalGrant({
    required this.requestId,
    required this.joinSecret,
    this.relayChannel,
  });

  final String requestId;
  final String joinSecret;
  final RelayChannelGrant? relayChannel;
}

/// Result of a join lookup: either an approved ticket or a structured error.
class RendezvousJoinDecision {
  const RendezvousJoinDecision.approved({
    required this.requestId,
    required this.sessionId,
    required this.displayName,
    required this.joinSecret,
    required this.hostIdentityPublicKey,
    required this.hostIdentityFingerprint,
    required this.directEndpoints,
    required this.grantExpiresAt,
    this.relay,
  }) : approved = true,
       error = null;

  const RendezvousJoinDecision.rejected(NetworkError this.error)
    : approved = false,
      requestId = null,
      sessionId = null,
      displayName = null,
      joinSecret = null,
      hostIdentityPublicKey = null,
      hostIdentityFingerprint = null,
      directEndpoints = const <DirectEndpoint>[],
      relay = null,
      grantExpiresAt = null;

  final bool approved;
  final NetworkError? error;

  /// Opaque random identifier tying the approved connection to the host's
  /// single-use grant. It is not a secret; the join secret authenticates.
  final String? requestId;
  final String? sessionId;
  final String? displayName;
  final String? joinSecret;
  final String? hostIdentityPublicKey;

  /// Short human-comparable fingerprint of the host identity key.
  final String? hostIdentityFingerprint;
  final List<DirectEndpoint> directEndpoints;
  final RelayEndpointInfo? relay;
  final DateTime? grantExpiresAt;
}

/// Result of resolving an invitation code before host approval.
sealed class RendezvousJoinEvent {
  const RendezvousJoinEvent();
}

/// Progress of an in-flight join request while the joiner waits for the host.
final class RendezvousJoinStageEvent extends RendezvousJoinEvent {
  const RendezvousJoinStageEvent({required this.stage, required this.message});

  final RendezvousJoinStage stage;
  final String message;
}

enum RendezvousJoinStage { contacting, awaitingApproval }

/// Events emitted on a host's rendezvous control connection.
sealed class RendezvousHostEvent {
  const RendezvousHostEvent();
}

/// A friend entered the invitation code and is waiting for host approval.
final class RendezvousJoinRequestedEvent extends RendezvousHostEvent {
  const RendezvousJoinRequestedEvent(this.request);
  final PendingJoinRequest request;
}

/// A pending join request disappeared (cancelled, timed out or rejected).
final class RendezvousJoinWithdrawnEvent extends RendezvousHostEvent {
  const RendezvousJoinWithdrawnEvent(this.requestId, {this.reason});
  final String requestId;
  final String? reason;
}

/// The invitation expired at the rendezvous service.
final class RendezvousInvitationExpiredEvent extends RendezvousHostEvent {
  const RendezvousInvitationExpiredEvent(this.message);
  final String message;
}

/// The rendezvous control connection was lost after registration.
final class RendezvousDisconnectedEvent extends RendezvousHostEvent {
  const RendezvousDisconnectedEvent(this.message);
  final String message;
}

/// A connection-level or protocol error on the rendezvous channel.
final class RendezvousErrorEvent extends RendezvousHostEvent {
  const RendezvousErrorEvent(this.error);
  final NetworkError error;
}

/// Stage of an online client's connection attempt. Every stage shown in the
/// UI is driven by a real transport event, never by a timer or placeholder.
enum OnlineConnectionStage {
  idle,
  validatingCode,
  contactingRendezvous,
  waitingForApproval,
  connectingDirect,
  connectingRelay,
  authenticating,
  joiningLobby,
  connected,
  failed,
  cancelled,
}

/// How an online client reached the authoritative host.
enum OnlineConnectionRoute { directTcp, relay }

/// Immutable status snapshot emitted by an online client session.
class OnlineClientStatus {
  const OnlineClientStatus({
    required this.stage,
    required this.message,
    this.route,
    this.hostIdentityFingerprint,
  });

  final OnlineConnectionStage stage;
  final String message;
  final OnlineConnectionRoute? route;
  final String? hostIdentityFingerprint;

  bool get isFailure => stage == OnlineConnectionStage.failed;
  bool get isConnected => stage == OnlineConnectionStage.connected;
}

/// Immutable snapshot of the host's private-online state for the lobby UI.
class OnlineHostSnapshot {
  const OnlineHostSnapshot({
    required this.invitationCode,
    required this.expiresAt,
    required this.rendezvousConnected,
    required this.expired,
    required this.pendingRequests,
    required this.approvedOutstanding,
    required this.hostIdentityFingerprint,
    required this.updatedAt,
    this.relayEndpoint,
    this.statusMessage,
    this.errorMessage,
  });

  final InvitationCode invitationCode;
  final DateTime expiresAt;

  /// Whether the host still has a live control connection to the rendezvous
  /// service. When false, existing game connections are unaffected but new
  /// players cannot resolve the code.
  final bool rendezvousConnected;
  final bool expired;
  final List<PendingJoinRequest> pendingRequests;

  /// Approved joiners that have not finished connecting to the lobby yet.
  final int approvedOutstanding;

  /// Short fingerprint of the host's ephemeral identity key. Players can
  /// compare it out of band to rule out rendezvous key substitution.
  final String hostIdentityFingerprint;
  final ServiceEndpoint? relayEndpoint;

  /// Real status line derived from transport state (e.g. "Registered with the
  /// rendezvous service.").
  final String? statusMessage;

  /// Real error line when rendezvous or relay operations fail.
  final String? errorMessage;
  final DateTime updatedAt;

  bool get isJoinable =>
      rendezvousConnected && !expired && errorMessage == null;

  OnlineHostSnapshot copyWith({
    DateTime? expiresAt,
    bool? rendezvousConnected,
    bool? expired,
    List<PendingJoinRequest>? pendingRequests,
    int? approvedOutstanding,
    String? hostIdentityFingerprint,
    DateTime? updatedAt,
    ServiceEndpoint? relayEndpoint,
    bool clearRelayEndpoint = false,
    String? statusMessage,
    bool clearStatusMessage = false,
    String? errorMessage,
    bool clearErrorMessage = false,
  }) => OnlineHostSnapshot(
    invitationCode: invitationCode,
    expiresAt: expiresAt ?? this.expiresAt,
    rendezvousConnected: rendezvousConnected ?? this.rendezvousConnected,
    expired: expired ?? this.expired,
    pendingRequests: pendingRequests ?? this.pendingRequests,
    approvedOutstanding: approvedOutstanding ?? this.approvedOutstanding,
    hostIdentityFingerprint:
        hostIdentityFingerprint ?? this.hostIdentityFingerprint,
    updatedAt: updatedAt ?? this.updatedAt,
    relayEndpoint: clearRelayEndpoint
        ? null
        : (relayEndpoint ?? this.relayEndpoint),
    statusMessage: clearStatusMessage
        ? null
        : (statusMessage ?? this.statusMessage),
    errorMessage: clearErrorMessage
        ? null
        : (errorMessage ?? this.errorMessage),
  );
}

/// Configuration for creating a player-hosted private online session.
class OnlineHostConfig {
  const OnlineHostConfig({
    required this.lobby,
    required this.invitationCode,
    required this.rendezvous,
    this.relay,
    this.directPort = defaultLanPort,
    this.invitationTtl = InvitationCode.defaultTtl,
    this.advertisedDirectEndpoints = const <DirectEndpoint>[],
    this.handshakeTimeout = const Duration(seconds: 6),
    this.grantTtl = const Duration(seconds: 30),
    this.relayConnectTimeout = const Duration(seconds: 5),
  });

  /// Lobby rules (name, host id/name/faction, capacity, difficulty, seed).
  final LobbyCreationConfig lobby;

  /// Invitation code used to locate this session at the rendezvous service.
  final InvitationCode invitationCode;

  final ServiceEndpoint rendezvous;

  /// Optional relay service used as a fallback for joiners who cannot reach
  /// the host directly. The same relay endpoint is handed to approved joiners.
  final ServiceEndpoint? relay;

  /// Local TCP port for the authenticated direct listener (0 = ephemeral).
  final int directPort;

  /// Lifetime of the invitation code.
  final Duration invitationTtl;

  /// Direct endpoints advertised to approved joiners. When empty the host's
  /// discovered non-loopback addresses and bound port are advertised.
  final List<DirectEndpoint> advertisedDirectEndpoints;

  /// Limit for the authenticated end-to-end handshake on inbound connections.
  final Duration handshakeTimeout;

  /// How long an approved grant waits for the joiner to connect.
  final Duration grantTtl;
  final Duration relayConnectTimeout;
}

/// Configuration for joining a private online game by invitation code.
class OnlineClientConfig {
  const OnlineClientConfig({
    required this.rendezvous,
    this.approvalTimeout = const Duration(seconds: 120),
    this.directConnectTimeout = const Duration(milliseconds: 2500),
    this.handshakeTimeout = const Duration(seconds: 6),
    this.relayConnectTimeout = const Duration(seconds: 5),
    this.overallTimeout = const Duration(seconds: 30),
  });

  final ServiceEndpoint rendezvous;

  /// How long to wait for the host to approve or reject the request.
  final Duration approvalTimeout;

  /// Per-candidate timeout when trying direct TCP endpoints.
  final Duration directConnectTimeout;

  /// Limit for the authenticated end-to-end handshake.
  final Duration handshakeTimeout;

  /// Timeout for contacting the relay and attaching a pairing.
  final Duration relayConnectTimeout;

  /// Upper bound for the whole lookup + approve + connect attempt.
  final Duration overallTimeout;
}
