import 'dart:async';

import 'lobby.dart';
import 'lobby_error.dart';
import 'networking_contracts.dart';
import 'online_models.dart';

/// Host-side control connection to a rendezvous service.
///
/// The rendezvous service only coordinates discovery and approval. It never
/// receives lobby or game state, player commands, resources or settlements.
/// The host is the only party that can approve or reject requests for its
/// session.
abstract class RendezvousHostChannel {
  /// Connection-level events: incoming join requests, withdrawals, expiry and
  /// disconnects.
  Stream<RendezvousHostEvent> get events;

  /// Connects and registers the session with its invitation code.
  Future<MultiplayerOperationResult> register(HostRegistration registration);

  /// Approves one pending request and hands the host-generated [grant] to the
  /// rendezvous service for delivery to the waiting joiner.
  Future<MultiplayerOperationResult> approve(
    String requestId,
    ApprovalGrant grant,
  );

  /// Rejects one pending request.
  Future<MultiplayerOperationResult> reject(
    String requestId, {
    String reason = 'The host declined your request to join.',
  });

  /// Updates the authoritative occupancy reported to the rendezvous service so
  /// full or closed sessions reject lookups before creating requests.
  Future<MultiplayerOperationResult> updatePresence({
    required int currentPlayers,
    required int approvedOutstanding,
    required bool closed,
  });

  /// Unregisters the session and closes the control connection.
  Future<void> close();
}

/// Joiner-side connection to a rendezvous service for one join request.
abstract class RendezvousJoinChannel {
  /// Stage events while the request is in flight.
  Stream<RendezvousJoinEvent> get events;

  /// Resolves [code] and submits a join request. The returned future completes
  /// when the host approves or rejects, the request times out, or the service
  /// returns an error. It never connects to the game host itself.
  Future<RendezvousJoinDecision> requestJoin({
    required String code,
    required String displayName,
  });

  /// Cancels an in-flight request (best effort) and closes the channel.
  Future<void> cancel();

  /// Closes the channel and releases its socket.
  Future<void> close();
}

/// Factory for rendezvous channels, injected so online sessions can be tested
/// against local development services or deterministic fakes.
abstract class RendezvousClientFactory {
  RendezvousHostChannel createHostChannel(ServiceEndpoint endpoint);
  RendezvousJoinChannel createJoinChannel(ServiceEndpoint endpoint);
}

/// A player-hosted session that can be discovered through a rendezvous service
/// using a private invitation code.
///
/// It is a [MultiplayerHostSession]: all lobby and gameplay behaviour remains
/// identical to LAN play, including the host's authority and the eight-player
/// capacity limit.
abstract class OnlineMultiplayerHostSession implements MultiplayerHostSession {
  /// Current invitation, pending requests and real connection status.
  OnlineHostSnapshot get onlineSnapshot;

  /// Emits a new [onlineSnapshot] whenever invitation, request or rendezvous
  /// state changes.
  Stream<OnlineHostSnapshot> get onlineUpdates;

  /// Approves [requestId], opens a relay fallback when configured and sends
  /// the single-use grant to the waiting joiner through the rendezvous service.
  Future<MultiplayerOperationResult> approveJoinRequest(String requestId);

  /// Rejects [requestId] so the waiting joiner sees a clear refusal.
  Future<MultiplayerOperationResult> rejectJoinRequest(String requestId);
}

/// A client session that joins a private game using an invitation code.
abstract class OnlineMultiplayerClientSession
    implements MultiplayerClientSession {
  /// Resolves [invitationCode] through the rendezvous service, waits for the
  /// host to approve, then connects directly when possible and through the
  /// relay otherwise. The transport is authenticated and encrypted end to end.
  Future<MultiplayerOperationResult> joinWithInvitation({
    required String invitationCode,
    required String displayName,
  });

  /// Latest real connection stage and message.
  OnlineClientStatus get onlineStatus;

  /// Emits status changes while connecting and once connected.
  Stream<OnlineClientStatus> get onlineUpdates;

  /// Path used to reach the host after connecting, or `null` before then.
  OnlineConnectionRoute? get route;

  /// Cancels a pending join request or in-flight connection attempt.
  Future<void> cancelPendingJoin();
}

/// Transport factory for private Internet sessions.
///
/// Registered at the app composition root next to the LAN factory so feature
/// code never imports an infrastructure implementation.
abstract class OnlineMultiplayerSessionFactory {
  OnlineMultiplayerHostSession createHost(OnlineHostConfig config);
  OnlineMultiplayerClientSession createClient(OnlineClientConfig config);
}

/// Composition-root registry for the online session factory.
abstract final class OnlineMultiplayerSessions {
  static OnlineMultiplayerSessionFactory? _factory;

  static void register(OnlineMultiplayerSessionFactory factory) {
    _factory = factory;
  }

  static void registerIfAbsent(
    OnlineMultiplayerSessionFactory Function() factory,
  ) {
    _factory ??= factory();
  }

  static OnlineMultiplayerSessionFactory get factory {
    final factory = _factory;
    if (factory == null) {
      throw StateError(
        'No online multiplayer session factory has been registered. Register '
        'the TCP online factory at the app composition root.',
      );
    }
    return factory;
  }

  static void reset() {
    _factory = null;
  }
}

/// Validates host configuration before network resources are allocated.
String? validateOnlineHostConfig(OnlineHostConfig config) {
  try {
    Lobby.create(config.lobby);
  } on LobbyException catch (error) {
    return error.message;
  }
  if (config.directPort < 0 || config.directPort > 65535) {
    return 'Direct port must be between 0 and 65535.';
  }
  if (config.invitationTtl <= Duration.zero) {
    return 'Invitation lifetime must be positive.';
  }
  if (config.invitationTtl > const Duration(hours: 1)) {
    return 'Invitation lifetime must not exceed one hour.';
  }
  for (final endpoint in config.advertisedDirectEndpoints) {
    if (endpoint.host.trim().isEmpty ||
        endpoint.port < 1 ||
        endpoint.port > 65535) {
      return 'Advertised direct endpoints must have a host and a port between '
          '1 and 65535.';
    }
  }
  if (config.grantTtl <= Duration.zero) {
    return 'Join approval lifetime must be positive.';
  }
  return null;
}
