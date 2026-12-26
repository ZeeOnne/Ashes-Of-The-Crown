import 'dart:io';

import 'peer_link.dart';

/// Result of authenticating an inbound connection before it reaches the
/// existing authoritative host protocol.
class InboundAuthorization {
  const InboundAuthorization({required this.displayName, required this.link});

  /// Display name approved for this connection through the rendezvous flow.
  /// The host protocol requires the `hello` message to use the same name.
  final String displayName;

  /// Authenticated, typically encrypted, byte link.
  final ByteLink link;
}

/// Optional gate applied to sockets accepted by the host's direct listener.
///
/// LAN hosting uses no gate and keeps its original plain TCP behavior.
/// Private online hosting installs a gate that performs the authenticated
/// end-to-end handshake and rejects every connection that does not present a
/// single-use host-issued grant.
abstract class InboundConnectionGate {
  /// Takes ownership of [socket] and returns an authorized link, or `null`
  /// when the peer must be rejected. Implementations close the socket on
  /// failure.
  Future<InboundAuthorization?> authorize(Socket socket);

  /// Authorizes an already-paired byte stream (for example a relay pairing)
  /// and returns the authorized link, or `null` on rejection. Implementations
  /// close the stream on failure.
  Future<InboundAuthorization?> authorizeLink(ByteLink link);
}
