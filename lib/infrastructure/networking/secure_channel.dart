/// Secure, authenticated and encrypted channel built on top of a TCP [Socket].
///
/// This is a *reconstructed* protocol. The original implementation (~842 lines)
/// was lost and this file has been rewritten from the reconstructed public API
/// recovered from the existing test suite. It is **not** guaranteed to be
/// wire-compatible with the lost implementation.
///
/// ## Protocol version: ASC-v1 (Authenticated Secure Channel, version 1)
///
/// All traffic is framed with [MessageFramer]: a 4-byte big-endian unsigned
/// length prefix followed by exactly that many payload bytes. This handles
/// fragmented and coalesced TCP reads.
///
/// ## Handshake sequence (client <-> host)
///
/// All handshake messages are framed with [MessageFramer].
///
/// ### CLIENT_HELLO (0x01) — client -> host
///
/// ```
/// [1 byte: 0x01]
/// [1 byte: grantId length][grantId bytes]
/// [32 bytes: client ephemeral X25519 public key]
/// [32 bytes: client nonce]
/// [32 bytes: join-secret proof = HMAC-SHA256(joinSecret, grantId || clientEphemeralPub || clientNonce)]
/// ```
///
/// ### SERVER_HELLO (0x02) — host -> client
///
/// ```
/// [1 byte: 0x02]
/// [32 bytes: host ephemeral X25519 public key]
/// [32 bytes: host Ed25519 identity public key]
/// [64 bytes: Ed25519 signature over (clientEphemeralPub || hostEphemeralPub ||
///          hostIdentityPub || grantId)]
/// ```
///
/// ### CLIENT_FINISHED (0x03) — client -> host (encrypted)
///
/// ChaCha20-Poly1305 encrypted confirmation under the client->host session key,
/// nonce derived from send sequence 0, AAD = sequence || 0x01.
///
/// ### SERVER_FINISHED (0x04) — host -> client (encrypted)
///
/// ChaCha20-Poly1305 encrypted confirmation under the host->client session key,
/// nonce derived from send sequence 0, AAD = sequence || 0x02.
///
/// ## Key derivation
///
/// ```
/// sharedSecret  = X25519(clientEphemeralPriv, hostEphemeralPub)
/// transcriptHash = SHA-256(clientHelloPayload || serverHelloPayload)
/// IKM            = sharedSecret || joinSecret   (64 bytes)
/// salt           = transcriptHash
///
/// clientToHostKey = HKDF-SHA256(IKM, salt, "ASC-v1 c2h", 32)
/// hostToClientKey = HKDF-SHA256(IKM, salt, "ASC-v1 s2c", 32)
/// ```
///
/// The join secret is bound into the input key material so that knowledge of
/// the join secret is required to derive session keys, in addition to the
/// ephemeral Diffie-Hellman shared secret.
///
/// ## Encrypted transport
///
/// After the handshake, application data is sent as encrypted frames:
///
/// ```
/// [4-byte BE length][nonce(12)][cipherText][mac(16)]
/// ```
///
/// - Nonce = 4 zero bytes || 8-byte big-endian sequence number. Never reused
///   within a direction; sequence counters never reset while a key is in use.
/// - Separate keys per direction (clientToHostKey / hostToClientKey).
/// - AAD = 8-byte big-endian sequence number || 1-byte direction tag
///   (0x01 client->host, 0x02 host->client), binding metadata to the ciphertext.
/// - Receiver enforces strict in-order sequence numbers; replayed, duplicated
///   or out-of-order frames fail closed.
///
/// ## Failure behaviour
///
/// Fail closed. Every authentication, authorisation or integrity failure
/// destroys the transport and closes the incoming stream; no plaintext is ever
/// delivered after a failed authentication. There is no plaintext fallback.

library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/crypto_helpers.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/message_framer.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/peer_link.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/raw_duplex.dart';

/// Thrown when the secure channel cannot be established or maintained.
///
/// All handshake, authorisation and transport failures surface as this
/// exception. Callers must treat it as fatal: the channel is destroyed and no
/// plaintext is delivered.
class SecureChannelException implements Exception {
  /// Human readable description of the failure.
  final String message;

  const SecureChannelException(this.message);

  @override
  String toString() => 'SecureChannelException: $message';
}

/// An Ed25519 host identity used to authenticate the server side of a secure
/// channel.
///
/// The private key never leaves the host. Clients verify the host by comparing
/// the SHA-256-derived fingerprint of the host's public key against an
/// out-of-band expected value.
class HostIdentity {
  static final Ed25519 _ed25519 = Ed25519();

  final KeyPair _keyPair;
  final PublicKey _publicKey;

  HostIdentity._(this._keyPair, this._publicKey);

  /// Generates a new Ed25519 host identity.
  static Future<HostIdentity> generate() async {
    final keyPair = await _ed25519.newKeyPair();
    final publicKey = await keyPair.extractPublicKey();
    return HostIdentity._(keyPair, publicKey);
  }

  /// Raw 32-byte Ed25519 public key.
  Uint8List get publicKeyBytes =>
      Uint8List.fromList((_publicKey as SimplePublicKey).bytes);

  /// Base64-encoded Ed25519 public key (URL-safe).
  String get publicKeyBase64 => base64Url.encode(publicKeyBytes);

  /// Short human-comparable fingerprint ([identityFingerprint]) of the public
  /// key.
  String get fingerprint => identityFingerprint(publicKeyBytes);

  /// Signs [message] with the host's Ed25519 private key.
  Future<Signature> sign(List<int> message) async {
    return _ed25519.sign(message, keyPair: _keyPair);
  }

  /// Overwrites the private key material and prevents further use.
  void destroy() {
    _keyPair.destroy();
  }
}

/// A single-use join grant issued by a host to an authorised client.
///
/// The grant is conveyed out-of-band (via the rendezvous service) and
/// presented by the client during the secure channel handshake to prove
/// authorisation.
class JoinGrant {
  /// Unique grant identifier.
  final String grantId;

  /// Session this grant belongs to (optional for legacy callers).
  final String? sessionId;

  /// Human-readable display name of the joining player.
  final String displayName;

  /// 32-byte shared secret known to both host and client.
  final Uint8List joinSecret;

  /// Instant at which the grant expires.
  final DateTime expiresAt;

  JoinGrant({
    required this.grantId,
    this.sessionId,
    required this.displayName,
    required this.joinSecret,
    required this.expiresAt,
  });
}

/// Resolves and consumes join grants during server-side handshake authorisation.
///
/// Implementations are supplied by the embedding application (for example a
/// lobby-backed grant table). The secure channel calls [claimJoinGrant] once per
/// connection, before verifying the join-secret proof, and calls
/// [recordJoinGrantFailure] when the proof is invalid. [claimJoinGrant] is the
/// only authorising operation: it resolves, expiry-checks and consumes the grant
/// in one atomic step and never releases a claim. [resolveJoinGrant] and
/// [consumeJoinGrant] are kept for compatibility but must not be used as a
/// substitute for the atomic claim.
abstract class JoinGrantResolver {
  /// Resolves [grantId] to a [JoinGrant] if it exists and has not expired.
  ///
  /// Returns `null` for unknown or expired grants.
  JoinGrant? resolveJoinGrant(String grantId);

  /// Atomically claims [grantId] for a single handshake: resolves and consumes
  /// the grant in one operation. Returns the grant if valid and unexpired and
  /// not previously claimed; otherwise returns null. A claimed grant is
  /// permanently consumed (no release) to prevent replay, even on failure.
  JoinGrant? claimJoinGrant(String grantId, DateTime now);

  /// Marks [grantId] as consumed so it cannot be reused.
  void consumeJoinGrant(String grantId);

  /// Records a failed authorisation attempt for [grantId].
  void recordJoinGrantFailure(String grantId);
}

/// Handshake message type tags.
class _HandshakeType {
  static const int clientHello = 0x01;
  static const int serverHello = 0x02;
  static const int clientFinished = 0x03;
  static const int serverFinished = 0x04;
}

/// Direction tags used as part of authenticated data for data frames.
class _Direction {
  static const int clientToHost = 0x01;
  static const int hostToClient = 0x02;
}

class _Aead {
  static const int keyBytes = 32;
  static const int nonceBytes = 12;
  static const int macBytes = 16;

  /// Sequence number occupies the low 8 bytes of the 12-byte nonce.
  static const int nonceSequenceOffset = 4;
}

/// Reads a big-endian uint64 from [bytes] starting at [offset].
int _readUint64(List<int> bytes, int offset) {
  var value = 0;
  for (var i = 0; i < 8; i++) {
    value = (value << 8) | bytes[offset + i];
  }
  return value;
}

/// Writes a big-endian uint64 [value] into [bytes] starting at [offset].
void _writeUint64(Uint8List bytes, int offset, int value) {
  for (var i = 7; i >= 0; i--) {
    bytes[offset + i] = value & 0xFF;
    value >>= 8;
  }
}

/// Builds a 12-byte ChaCha20-Poly1305 nonce from an 8-byte sequence number.
/// Bytes 0-3 are zero; bytes 4-11 hold the big-endian sequence.
Uint8List _makeNonce(int sequence) {
  final nonce = Uint8List(_Aead.nonceBytes);
  _writeUint64(nonce, _Aead.nonceSequenceOffset, sequence);
  return nonce;
}

/// Encodes a CLIENT_HELLO handshake payload.
Uint8List _encodeClientHello({
  required String grantId,
  required Uint8List clientEphemeralPub,
  required Uint8List clientNonce,
  required Uint8List joinSecretProof,
}) {
  final grantBytes = utf8.encode(grantId);
  final length = 1 + 1 + grantBytes.length + 32 + 32 + 32;
  final out = Uint8List(length);
  var p = 0;
  out[p++] = _HandshakeType.clientHello;
  out[p++] = grantBytes.length;
  out.setRange(p, p + grantBytes.length, grantBytes);
  p += grantBytes.length;
  out.setRange(p, p + 32, clientEphemeralPub);
  p += 32;
  out.setRange(p, p + 32, clientNonce);
  p += 32;
  out.setRange(p, p + 32, joinSecretProof);
  return out;
}

/// Decodes a CLIENT_HELLO payload. Throws [SecureChannelException] on malformed
/// input.
Map<String, Object> _decodeClientHello(Uint8List payload) {
  if (payload.isEmpty || payload[0] != _HandshakeType.clientHello) {
    throw const SecureChannelException('Malformed client hello');
  }
  var p = 1;
  if (payload.length < p + 1) {
    throw const SecureChannelException(
      'Malformed client hello: grant id length',
    );
  }
  final grantIdLength = payload[p++];
  if (payload.length < p + grantIdLength) {
    throw const SecureChannelException('Malformed client hello: grant id');
  }
  final grantId = utf8.decode(payload.sublist(p, p + grantIdLength));
  p += grantIdLength;
  if (payload.length < p + 32) {
    throw const SecureChannelException('Malformed client hello: ephemeral pub');
  }
  final clientEphemeralPub = Uint8List.fromList(payload.sublist(p, p + 32));
  p += 32;
  if (payload.length < p + 32) {
    throw const SecureChannelException('Malformed client hello: client nonce');
  }
  final clientNonce = Uint8List.fromList(payload.sublist(p, p + 32));
  p += 32;
  if (payload.length < p + 32) {
    throw const SecureChannelException(
      'Malformed client hello: join secret proof',
    );
  }
  final joinSecretProof = Uint8List.fromList(payload.sublist(p, p + 32));
  return <String, Object>{
    'grantId': grantId,
    'clientEphemeralPub': clientEphemeralPub,
    'clientNonce': clientNonce,
    'joinSecretProof': joinSecretProof,
  };
}

/// Encodes a SERVER_HELLO handshake payload.
Uint8List _encodeServerHello({
  required Uint8List hostEphemeralPub,
  required Uint8List hostIdentityPub,
  required Uint8List signature,
}) {
  if (signature.length != 64) {
    throw ArgumentError('Ed25519 signature must be 64 bytes');
  }
  final length = 1 + 32 + 32 + 64;
  final out = Uint8List(length);
  var p = 0;
  out[p++] = _HandshakeType.serverHello;
  out.setRange(p, p + 32, hostEphemeralPub);
  p += 32;
  out.setRange(p, p + 32, hostIdentityPub);
  p += 32;
  out.setRange(p, p + 64, signature);
  return out;
}

/// Decodes a SERVER_HELLO payload. Throws [SecureChannelException] on malformed
/// input.
Map<String, Object> _decodeServerHello(Uint8List payload) {
  if (payload.isEmpty || payload[0] != _HandshakeType.serverHello) {
    throw const SecureChannelException('Malformed server hello');
  }
  var p = 1;
  if (payload.length < p + 32 + 32 + 64) {
    throw const SecureChannelException('Malformed server hello: truncated');
  }
  final hostEphemeralPub = Uint8List.fromList(payload.sublist(p, p + 32));
  p += 32;
  final hostIdentityPub = Uint8List.fromList(payload.sublist(p, p + 32));
  p += 32;
  final signature = Uint8List.fromList(payload.sublist(p, p + 64));
  return <String, Object>{
    'hostEphemeralPub': hostEphemeralPub,
    'hostIdentityPub': hostIdentityPub,
    'signature': signature,
  };
}

/// Computes the join-secret proof for a client hello.
///
/// ```
/// proof = HMAC-SHA256(joinSecret, grantId || clientEphemeralPub || clientNonce)
/// ```
Uint8List _computeJoinSecretProof({
  required Uint8List joinSecret,
  required String grantId,
  required Uint8List clientEphemeralPub,
  required Uint8List clientNonce,
}) {
  final message = Uint8List(
    utf8.encode(grantId).length +
        clientEphemeralPub.length +
        clientNonce.length,
  );
  var p = 0;
  final grantBytes = utf8.encode(grantId);
  message.setRange(p, p + grantBytes.length, grantBytes);
  p += grantBytes.length;
  message.setRange(p, p + clientEphemeralPub.length, clientEphemeralPub);
  p += clientEphemeralPub.length;
  message.setRange(p, p + clientNonce.length, clientNonce);
  return hmacSha256(joinSecret, message);
}

/// Verifies a join-secret proof. Returns true when valid.
bool _verifyJoinSecretProof({
  required Uint8List joinSecret,
  required String grantId,
  required Uint8List clientEphemeralPub,
  required Uint8List clientNonce,
  required Uint8List proof,
}) {
  final expected = _computeJoinSecretProof(
    joinSecret: joinSecret,
    grantId: grantId,
    clientEphemeralPub: clientEphemeralPub,
    clientNonce: clientNonce,
  );
  return constantTimeEquals(expected, proof);
}

/// Derives the two directional session keys from the shared secret, transcript
/// hash and join secret.
///
/// Returns `[clientToHostKey, hostToClientKey]`, each 32 bytes.
List<Uint8List> _deriveSessionKeys({
  required Uint8List sharedSecret,
  required Uint8List transcriptHash,
  required Uint8List joinSecret,
}) {
  final ikm = Uint8List(sharedSecret.length + joinSecret.length);
  ikm.setRange(0, sharedSecret.length, sharedSecret);
  ikm.setRange(sharedSecret.length, ikm.length, joinSecret);

  final clientToHostKey = hkdfSha256(
    inputKeyMaterial: ikm,
    salt: transcriptHash,
    info: utf8.encode('ASC-v1 c2h'),
    outputLength: _Aead.keyBytes,
  );
  final hostToClientKey = hkdfSha256(
    inputKeyMaterial: ikm,
    salt: transcriptHash,
    info: utf8.encode('ASC-v1 s2c'),
    outputLength: _Aead.keyBytes,
  );
  return <Uint8List>[clientToHostKey, hostToClientKey];
}

/// Builds the 9-byte AAD for a data frame: 8-byte sequence || 1-byte direction.
Uint8List _makeAad(int sequence, int direction) {
  final aad = Uint8List(9);
  _writeUint64(aad, 0, sequence);
  aad[8] = direction;
  return aad;
}

/// A duplex secure channel wrapping a TCP socket.
///
/// The channel performs an authenticated, encrypted handshake before any
/// application data is delivered. After the handshake, [add] queues plaintext
/// for encrypted delivery and [flush] transmits it. Incoming encrypted frames
/// are decrypted and delivered on [incoming] in strict sequence order.
class SecureByteLink implements ByteLink {
  /// Highest exclusive send/receive sequence value.
  ///
  /// The wire nonce is 8 bytes, but Dart integers are signed 64-bit, so the
  /// production limit is the largest positive Dart int (2^63-1). That is far
  /// below the 2^64-1 nonce space and guarantees the counter never wraps. The
  /// limit is injectable only for deterministic tests; production callers use
  /// the default.
  static const int _defaultSequenceLimit = 0x7FFFFFFFFFFFFFFF;

  final RawDuplex _transport;
  final int _sendSequenceLimit;
  final int _receiveSequenceLimit;
  bool _receiveLimitReached = false;
  final StreamController<Uint8List> _incomingController =
      StreamController<Uint8List>.broadcast();
  final MessageFramer _framer = MessageFramer();

  // --- Lifecycle ---
  bool _destroyed = false;
  bool _closed = false;
  bool _handshaked = false;

  // --- Handshake frame queue ---
  final List<Uint8List> _frameQueue = <Uint8List>[];
  Completer<Uint8List>? _frameWaiter;

  // --- Session keys (set during handshake) ---
  SecretKey? _sendKey;
  SecretKey? _receiveKey;
  int _sendSeq = 0;
  int _receiveSeq = 0;
  int _sendDirection = _Direction.clientToHost;
  int _receiveDirection = _Direction.hostToClient;

  // --- Outgoing plaintext buffer (encrypted on flush) ---
  final List<Uint8List> _pendingPlaintext = <Uint8List>[];

  // --- Decryption serialisation ---
  Future<void> _decryptChain = Future<void>.value();

  // --- Encryption/flush serialisation ---
  Future<void> _flushChain = Future<void>.value();

  SecureByteLink._(
    this._transport, {
    int sendSequenceLimit = _defaultSequenceLimit,
    int receiveSequenceLimit = _defaultSequenceLimit,
  }) : _sendSequenceLimit = sendSequenceLimit,
       _receiveSequenceLimit = receiveSequenceLimit {
    if (sendSequenceLimit <= 0 || receiveSequenceLimit <= 0) {
      throw ArgumentError.value(
        sendSequenceLimit <= 0 ? sendSequenceLimit : receiveSequenceLimit,
        'sequenceLimit',
        'Must be positive',
      );
    }
    _transport.incoming.listen(
      _onSocketData,
      onDone: _onSocketDone,
      onError: _onSocketError,
      cancelOnError: true,
    );
  }

  // ---- Socket event wiring ----

  void _onSocketData(Uint8List chunk) {
    if (_destroyed) return;
    try {
      final frames = _framer.addChunk(chunk);
      for (final frame in frames) {
        _deliverFrame(frame);
      }
    } catch (error) {
      _fail(error);
    }
  }

  void _onSocketDone() {
    if (_destroyed) return;
    _fail(const SecureChannelException('Socket closed unexpectedly'));
  }

  void _onSocketError(Object error) {
    if (_destroyed) return;
    _fail(error);
  }

  /// Routes a complete framed payload either to the handshake queue (pre
  /// handshake) or to the data pipeline (post handshake).
  void _deliverFrame(Uint8List frame) {
    if (_handshaked) {
      _enqueueDataFrame(frame);
    } else {
      if (_frameWaiter != null) {
        _frameWaiter!.complete(frame);
        _frameWaiter = null;
      } else {
        _frameQueue.add(frame);
      }
    }
  }

  /// Reads the next complete handshake frame, waiting for socket data if
  /// necessary.
  Future<Uint8List> _readNextFrame() {
    if (_destroyed) {
      return Future.error(const SecureChannelException('Channel destroyed'));
    }
    if (_frameQueue.isNotEmpty) {
      return Future.value(_frameQueue.removeAt(0));
    }
    _frameWaiter = Completer<Uint8List>();
    return _frameWaiter!.future;
  }

  /// Sends a framed payload over the socket and flushes.
  Future<void> _sendFrame(Uint8List payload) async {
    if (_destroyed) {
      throw const SecureChannelException('Channel destroyed');
    }
    final frame = MessageFramer.encodeFrame(payload);
    _transport.add(frame);
    await _transport.flush();
  }

  // ---- Fail / close ----

  void _fail(Object error) {
    if (_destroyed || _closed) return;
    _destroyed = true;
    _closed = true;
    try {
      _transport.destroy();
    } catch (_) {}
    try {
      _incomingController.addError(error);
      unawaited(_incomingController.close());
    } catch (_) {}
    _frameWaiter?.completeError(error);
    _frameWaiter = null;
  }

  Future<void> _closeTransport() async {
    if (_closed) return;
    _closed = true;
    try {
      await _transport.flush().timeout(const Duration(seconds: 2));
    } catch (_) {}
    try {
      await _transport.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  // ---- Handshake ----

  /// Client-side handshake.
  Future<void> _performClientHandshake({
    required String grantId,
    required Uint8List joinSecret,
    required Uint8List hostIdentityPublicKey,
    required String? expectedFingerprint,
  }) async {
    final x25519 = X25519();
    final ed25519 = Ed25519();

    // Ephemeral X25519 key agreement.
    final clientKeyPair = await x25519.newKeyPair();
    final clientPublicKey = await clientKeyPair.extractPublicKey();
    final clientEphemeralPub = Uint8List.fromList(clientPublicKey.bytes);

    final clientNonce = secureRandomBytes(32);
    final joinSecretProof = _computeJoinSecretProof(
      joinSecret: joinSecret,
      grantId: grantId,
      clientEphemeralPub: clientEphemeralPub,
      clientNonce: clientNonce,
    );

    final clientHelloPayload = _encodeClientHello(
      grantId: grantId,
      clientEphemeralPub: clientEphemeralPub,
      clientNonce: clientNonce,
      joinSecretProof: joinSecretProof,
    );

    // 1. Send CLIENT_HELLO.
    await _sendFrame(clientHelloPayload);

    // 2. Receive SERVER_HELLO.
    final serverHelloPayload = await _readNextFrame();
    final serverHello = _decodeServerHello(serverHelloPayload);
    final hostEphemeralPub = serverHello['hostEphemeralPub'] as Uint8List;
    final hostIdentityPub = serverHello['hostIdentityPub'] as Uint8List;
    final signature = serverHello['signature'] as Uint8List;

    // 3. Verify host signature over the handshake transcript.
    final signedMessage = Uint8List(
      clientEphemeralPub.length +
          hostEphemeralPub.length +
          hostIdentityPub.length +
          utf8.encode(grantId).length,
    );
    var p = 0;
    signedMessage.setRange(
      p,
      p + clientEphemeralPub.length,
      clientEphemeralPub,
    );
    p += clientEphemeralPub.length;
    signedMessage.setRange(p, p + hostEphemeralPub.length, hostEphemeralPub);
    p += hostEphemeralPub.length;
    signedMessage.setRange(p, p + hostIdentityPub.length, hostIdentityPub);
    p += hostIdentityPub.length;
    final grantBytes = utf8.encode(grantId);
    signedMessage.setRange(p, p + grantBytes.length, grantBytes);

    final remotePublicKey = SimplePublicKey(
      hostIdentityPub,
      type: KeyPairType.ed25519,
    );
    // Verify using the public key embedded in the signature, then bind to the
    // explicitly transmitted identity bytes and the expected fingerprint.
    final serverSignature = Signature(
      Uint8List.fromList(signature),
      publicKey: remotePublicKey,
    );
    final signatureValid = await ed25519.verify(
      signedMessage,
      signature: serverSignature,
    );
    if (!signatureValid) {
      throw const SecureChannelException('Invalid host signature');
    }

    if (!constantTimeEquals(
      Uint8List.fromList((serverSignature.publicKey as SimplePublicKey).bytes),
      hostIdentityPub,
    )) {
      throw const SecureChannelException('Host identity binding mismatch');
    }

    // Cross-check the explicitly supplied host identity public key against the
    // authenticated identity from the signature.
    if (!constantTimeEquals(hostIdentityPublicKey, hostIdentityPub)) {
      throw const SecureChannelException('Host identity public key mismatch');
    }

    // 4. Verify expected fingerprint (when provided).
    if (expectedFingerprint != null) {
      final actual = identityFingerprint(hostIdentityPub);
      if (!constantTimeEquals(
        utf8.encode(actual),
        utf8.encode(expectedFingerprint),
      )) {
        throw const SecureChannelException('Host fingerprint mismatch');
      }
    }

    // 5. Compute shared secret.
    final remoteX25519 = SimplePublicKey(
      hostEphemeralPub,
      type: KeyPairType.x25519,
    );
    final sharedSecretKey = await x25519.sharedSecretKey(
      keyPair: clientKeyPair,
      remotePublicKey: remoteX25519,
    );
    final sharedSecret = Uint8List.fromList(
      await sharedSecretKey.extractBytes(),
    );

    // 6. Derive session keys.
    final transcriptHash = sha256Bytes(
      Uint8List.fromList([...clientHelloPayload, ...serverHelloPayload]),
    );
    final keys = _deriveSessionKeys(
      sharedSecret: sharedSecret,
      transcriptHash: transcriptHash,
      joinSecret: joinSecret,
    );
    _sendKey = SecretKey(keys[0]);
    _receiveKey = SecretKey(keys[1]);
    _sendDirection = _Direction.clientToHost;
    _receiveDirection = _Direction.hostToClient;

    // 7. Send CLIENT_FINISHED (encrypted confirmation).
    await _sendEncryptedFinished(
      _HandshakeType.clientFinished,
      _Direction.clientToHost,
    );

    // 8. Receive SERVER_FINISHED (encrypted confirmation).
    final serverFinishedPayload = await _readNextFrame();
    await _receiveDecryptedFinished(
      serverFinishedPayload,
      isHostToClient: true,
    );

    _handshaked = true;
    _drainQueuedFrames();

    // Wipe the ephemeral client key pair.
    clientKeyPair.destroy();
  }

  /// Server-side handshake.
  Future<void> _performServerHandshake({
    required HostIdentity identity,
    required JoinGrantResolver grants,
    required DateTime Function() now,
  }) async {
    final x25519 = X25519();
    final ed25519 = Ed25519();

    // 1. Receive CLIENT_HELLO.
    final clientHelloPayload = await _readNextFrame();
    final clientHello = _decodeClientHello(clientHelloPayload);
    final grantId = clientHello['grantId'] as String;
    final clientEphemeralPub = clientHello['clientEphemeralPub'] as Uint8List;
    final clientNonce = clientHello['clientNonce'] as Uint8List;
    final joinSecretProof = clientHello['joinSecretProof'] as Uint8List;

    // 2. Atomically claim the grant (existence + expiry + single use).
    //    The claim is permanent and happens before the proof is verified, so
    //    two concurrent connections cannot both win the same grant and a
    //    failed proof cannot leave it replayable.
    final grant = grants.claimJoinGrant(grantId, now());
    if (grant == null) {
      throw const SecureChannelException(
        'Unknown, expired, or already consumed grant',
      );
    }

    // 3. Verify the join-secret proof. The grant has already been consumed by
    //    the claim; there is deliberately no release path on failure.
    if (!_verifyJoinSecretProof(
      joinSecret: grant.joinSecret,
      grantId: grantId,
      clientEphemeralPub: clientEphemeralPub,
      clientNonce: clientNonce,
      proof: joinSecretProof,
    )) {
      grants.recordJoinGrantFailure(grantId);
      throw SecureChannelException('Invalid join secret');
    }

    // 4. Ephemeral X25519 key agreement.
    final hostKeyPair = await x25519.newKeyPair();
    final hostPublicKey = await hostKeyPair.extractPublicKey();
    final hostEphemeralPub = Uint8List.fromList(hostPublicKey.bytes);

    // 5. Sign the handshake transcript with the host identity.
    final hostIdentityPub = identity.publicKeyBytes;
    final signedMessage = Uint8List(
      clientEphemeralPub.length +
          hostEphemeralPub.length +
          hostIdentityPub.length +
          utf8.encode(grantId).length,
    );
    var p = 0;
    signedMessage.setRange(
      p,
      p + clientEphemeralPub.length,
      clientEphemeralPub,
    );
    p += clientEphemeralPub.length;
    signedMessage.setRange(p, p + hostEphemeralPub.length, hostEphemeralPub);
    p += hostEphemeralPub.length;
    signedMessage.setRange(p, p + hostIdentityPub.length, hostIdentityPub);
    p += hostIdentityPub.length;
    final grantBytes = utf8.encode(grantId);
    signedMessage.setRange(p, p + grantBytes.length, grantBytes);

    final signature = await ed25519.sign(
      signedMessage,
      keyPair: identity._keyPair,
    );
    final signatureBytes = Uint8List.fromList(signature.bytes);

    final serverHelloPayload = _encodeServerHello(
      hostEphemeralPub: hostEphemeralPub,
      hostIdentityPub: hostIdentityPub,
      signature: signatureBytes,
    );

    // 6. Send SERVER_HELLO.
    await _sendFrame(serverHelloPayload);

    // 7. Derive session keys (host can do this once it has its ephemeral key).
    final remoteX25519 = SimplePublicKey(
      clientEphemeralPub,
      type: KeyPairType.x25519,
    );
    final sharedSecretKey = await x25519.sharedSecretKey(
      keyPair: hostKeyPair,
      remotePublicKey: remoteX25519,
    );
    final sharedSecret = Uint8List.fromList(
      await sharedSecretKey.extractBytes(),
    );
    final transcriptHash = sha256Bytes(
      Uint8List.fromList([...clientHelloPayload, ...serverHelloPayload]),
    );
    final keys = _deriveSessionKeys(
      sharedSecret: sharedSecret,
      transcriptHash: transcriptHash,
      joinSecret: grant.joinSecret,
    );
    // Host receives client->host traffic and sends host->client traffic.
    _receiveKey = SecretKey(keys[0]);
    _sendKey = SecretKey(keys[1]);
    _receiveDirection = _Direction.clientToHost;
    _sendDirection = _Direction.hostToClient;

    // 8. Receive CLIENT_FINISHED (encrypted confirmation).
    final clientFinishedPayload = await _readNextFrame();
    await _receiveDecryptedFinished(
      clientFinishedPayload,
      isHostToClient: false,
    );

    // 9. Send SERVER_FINISHED (encrypted confirmation).
    //    The grant was already claimed and consumed in step 2.
    await _sendEncryptedFinished(
      _HandshakeType.serverFinished,
      _Direction.hostToClient,
    );

    _handshaked = true;
    _drainQueuedFrames();

    // Wipe the ephemeral host key pair.
    hostKeyPair.destroy();
  }

  // ---- Data plane ----

  /// Encrypts a FINISHED confirmation and sends it as a framed message.
  Future<void> _sendEncryptedFinished(int type, int direction) async {
    _sendDirection = direction;
    final frame = await _encryptDataFrame(Uint8List.fromList(<int>[type]));
    try {
      await _sendFrame(frame);
    } catch (error) {
      _fail(error);
      rethrow;
    }
    _sendSeq++;
    if (_sendSeq >= _sendSequenceLimit) {
      _fail(const SecureChannelException('Send sequence limit reached'));
    }
  }

  /// Decrypts and verifies a FINISHED confirmation frame.
  Future<void> _receiveDecryptedFinished(
    Uint8List frame, {
    required bool isHostToClient,
  }) async {
    if (_destroyed) {
      throw const SecureChannelException('Channel destroyed');
    }
    if (_receiveLimitReached || _receiveSeq >= _receiveSequenceLimit) {
      _fail(const SecureChannelException('Receive sequence limit reached'));
      throw const SecureChannelException('Receive sequence limit reached');
    }

    final cipher = Chacha20.poly1305Aead();
    final direction = isHostToClient
        ? _Direction.hostToClient
        : _Direction.clientToHost;
    final sequence = _receiveSeq;

    final aad = _makeAad(sequence, direction);

    if (frame.length < _Aead.nonceBytes + _Aead.macBytes) {
      throw SecureChannelException('Malformed finished frame');
    }
    final nonceBytes = Uint8List.fromList(frame.sublist(0, _Aead.nonceBytes));
    final macBytes = Uint8List.fromList(
      frame.sublist(frame.length - _Aead.macBytes),
    );
    final cipherText = Uint8List.fromList(
      frame.sublist(_Aead.nonceBytes, frame.length - _Aead.macBytes),
    );

    final secretBox = SecretBox(
      cipherText,
      nonce: nonceBytes,
      mac: Mac(macBytes),
    );

    final plaintext = await cipher.decrypt(
      secretBox,
      secretKey: _receiveKey!,
      aad: aad,
    );

    final expectedType = isHostToClient
        ? _HandshakeType.serverFinished
        : _HandshakeType.clientFinished;
    if (plaintext.length != 1 || plaintext[0] != expectedType) {
      throw const SecureChannelException('Invalid finished confirmation');
    }

    _receiveSeq++;
    if (_receiveSeq >= _receiveSequenceLimit) {
      _receiveLimitReached = true;
    }
  }

  /// Encrypts a single application message into a wire frame.
  ///
  /// The sequence number is checked before encryption and the counter is
  /// advanced only after the frame is successfully written by the caller. When
  /// the counter reaches [SecureByteLink._sendSequenceLimit] the channel is destroyed
  /// before the next frame can be produced, so a nonce is never reused and the
  /// counter never wraps.
  Future<Uint8List> _encryptDataFrame(Uint8List plaintext) async {
    if (_destroyed) {
      throw const SecureChannelException('Channel destroyed');
    }
    if (_sendSeq >= _sendSequenceLimit) {
      _fail(const SecureChannelException('Send sequence limit reached'));
      throw const SecureChannelException('Send sequence limit reached');
    }

    final sequence = _sendSeq;
    final cipher = Chacha20.poly1305Aead();
    final nonce = _makeNonce(sequence);
    final aad = _makeAad(sequence, _sendDirection);

    final secretBox = await cipher.encrypt(
      plaintext,
      secretKey: _sendKey!,
      nonce: nonce,
      aad: aad,
    );
    return _assembleDataFrame(
      nonce,
      Uint8List.fromList(secretBox.cipherText),
      Uint8List.fromList(secretBox.mac.bytes),
    );
  }

  /// Assembles nonce || cipherText || mac into a single frame payload.
  Uint8List _assembleDataFrame(
    Uint8List nonce,
    Uint8List cipherText,
    Uint8List mac,
  ) {
    final out = Uint8List(
      _Aead.nonceBytes + cipherText.length + _Aead.macBytes,
    );
    var p = 0;
    out.setRange(p, p + nonce.length, nonce);
    p += nonce.length;
    out.setRange(p, p + cipherText.length, cipherText);
    p += cipherText.length;
    out.setRange(p, p + mac.length, mac);
    return out;
  }

  /// Queues a received data frame for serialised decryption and delivery.
  void _enqueueDataFrame(Uint8List frame) {
    if (_destroyed || _closed) return;
    _decryptChain = _decryptChain.then((void _) => _decryptDataFrame(frame));
  }

  /// Decrypts one data frame, enforcing sequence order and delivering the
  /// plaintext on [incoming].
  Future<void> _decryptDataFrame(Uint8List frame) async {
    if (_destroyed || _closed) return;
    if (_receiveLimitReached || _receiveSeq >= _receiveSequenceLimit) {
      // The receive counter has reached the exclusive boundary. Do not decrypt
      // or deliver this frame: accepting it would consume a nonce at/after the
      // limit and risk reuse after wrap. Fail the whole channel closed.
      _fail(const SecureChannelException('Receive sequence limit reached'));
      return;
    }
    if (frame.length < _Aead.nonceBytes + _Aead.macBytes) {
      _fail(SecureChannelException('Malformed data frame'));
      return;
    }

    // Extract the sequence number from the nonce (bytes 4-11).
    final sequence = _readUint64(
      Uint8List.fromList(frame.sublist(0, _Aead.nonceBytes)),
      _Aead.nonceSequenceOffset,
    );

    if (sequence != _receiveSeq) {
      _fail(
        SecureChannelException(
          'Sequence violation: expected $_receiveSeq, got $sequence',
        ),
      );
      return;
    }

    final direction = _receiveDirection;
    final aad = _makeAad(sequence, direction);

    final macBytes = Uint8List.fromList(
      frame.sublist(frame.length - _Aead.macBytes),
    );
    final cipherText = Uint8List.fromList(
      frame.sublist(_Aead.nonceBytes, frame.length - _Aead.macBytes),
    );

    final cipher = Chacha20.poly1305Aead();
    final secretBox = SecretBox(
      cipherText,
      nonce: Uint8List.fromList(frame.sublist(0, _Aead.nonceBytes)),
      mac: Mac(macBytes),
    );

    List<int> plaintext;
    try {
      plaintext = await cipher.decrypt(
        secretBox,
        secretKey: _receiveKey!,
        aad: aad,
      );
    } on SecretBoxAuthenticationError {
      _fail(const SecureChannelException('Invalid authentication tag'));
      return;
    }

    _receiveSeq++;
    if (_receiveSeq >= _receiveSequenceLimit) {
      _receiveLimitReached = true;
    }

    if (_destroyed || _closed || _incomingController.isClosed) return;
    _incomingController.add(Uint8List.fromList(plaintext));
  }

  /// Drains any frames queued during the handshake as data frames.
  void _drainQueuedFrames() {
    final queued = List<Uint8List>.from(_frameQueue);
    _frameQueue.clear();
    for (final frame in queued) {
      _enqueueDataFrame(frame);
    }
  }

  // ---- ByteLink API ----

  @override
  Stream<Uint8List> get incoming => _incomingController.stream;

  @override
  void add(List<int> data) {
    if (_destroyed) {
      throw const SecureChannelException('Channel destroyed');
    }
    if (_sendSeq >= _sendSequenceLimit) {
      _fail(const SecureChannelException('Send sequence limit reached'));
      throw const SecureChannelException('Send sequence limit reached');
    }
    _pendingPlaintext.add(Uint8List.fromList(data));
  }

  @override
  Future<void> flush() {
    if (_destroyed) {
      return Future<void>.error(
        const SecureChannelException('Channel destroyed'),
      );
    }
    if (!_handshaked) {
      // Handshake not yet complete: buffer plaintext until it is.
      return Future<void>.value();
    }
    // Serialise flushes: concurrent callers (for example the host sending a
    // welcome followed immediately by a lobby broadcast) must never observe
    // the same send sequence number or reorder frames on the wire.
    final next = _flushChain.then((_) => _flushPending());
    _flushChain = next.catchError((Object _) {});
    return next;
  }

  Future<void> _flushPending() async {
    if (_destroyed) {
      throw const SecureChannelException('Channel destroyed');
    }
    if (_sendSeq >= _sendSequenceLimit) {
      _fail(const SecureChannelException('Send sequence limit reached'));
      throw const SecureChannelException('Send sequence limit reached');
    }
    while (_pendingPlaintext.isNotEmpty) {
      final plaintext = _pendingPlaintext.removeAt(0);
      final frame = await _encryptDataFrame(plaintext);
      try {
        await _sendFrame(frame);
      } catch (error) {
        _fail(error);
        rethrow;
      }
      _sendSeq++;
      if (_sendSeq >= _sendSequenceLimit) {
        _fail(const SecureChannelException('Send sequence limit reached'));
        if (_pendingPlaintext.isNotEmpty) {
          throw const SecureChannelException('Send sequence limit reached');
        }
      }
    }
  }

  @override
  Future<void> close() async {
    if (_destroyed) return;
    try {
      await flush();
    } catch (_) {
      // The channel is failing closed; still close the transport below.
    }
    await _closeTransport();
    if (!_incomingController.isClosed) {
      await _incomingController.close();
    }
  }

  @override
  void destroy() {
    _destroyed = true;
    _closed = true;
    try {
      _transport.destroy();
    } catch (_) {}
    if (!_incomingController.isClosed) {
      unawaited(_incomingController.close());
    }
    _frameWaiter?.completeError(
      const SecureChannelException('Channel destroyed'),
    );
    _frameWaiter = null;
  }

  /// Factory: host side of a secure channel.
  ///
  /// Performs the server-side handshake over [socket] using [identity] to
  /// authenticate the host and [grants] to authorise the client. [now]
  /// supplies the current time for grant expiration checks. [timeout] bounds
  /// the handshake duration. [sequenceLimit] is a test-only injection of the
  /// exclusive send/receive sequence boundary; production uses the default
  /// maximum (2^63-1) and never a smaller limit.
  static Future<SecureByteLink> acceptServer({
    required Socket socket,
    required HostIdentity identity,
    required JoinGrantResolver grants,
    required DateTime Function() now,
    required Duration timeout,
    int? sendSequenceLimit,
    int? receiveSequenceLimit,
  }) async {
    final link = SecureByteLink._(
      SocketFlushDuplex(socket),
      sendSequenceLimit: sendSequenceLimit ?? _defaultSequenceLimit,
      receiveSequenceLimit: receiveSequenceLimit ?? _defaultSequenceLimit,
    );
    try {
      await link
          ._performServerHandshake(identity: identity, grants: grants, now: now)
          .timeout(timeout);
      return link;
    } catch (error) {
      await link._closeTransport();
      link.destroy();
      if (error is SecureChannelException) {
        rethrow;
      }
      throw SecureChannelException('$error');
    }
  }

  /// Factory: host side of a secure channel over an existing [ByteLink]
  /// (for example a relay-paired stream).
  static Future<SecureByteLink> acceptServerLink({
    required ByteLink link,
    required HostIdentity identity,
    required JoinGrantResolver grants,
    required DateTime Function() now,
    required Duration timeout,
    int? sendSequenceLimit,
    int? receiveSequenceLimit,
  }) async {
    final transport = asRawDuplex(link);
    final secure = SecureByteLink._(
      transport,
      sendSequenceLimit: sendSequenceLimit ?? _defaultSequenceLimit,
      receiveSequenceLimit: receiveSequenceLimit ?? _defaultSequenceLimit,
    );
    try {
      await secure
          ._performServerHandshake(identity: identity, grants: grants, now: now)
          .timeout(timeout);
      return secure;
    } catch (error) {
      await secure._closeTransport();
      secure.destroy();
      if (error is SecureChannelException) {
        rethrow;
      }
      throw SecureChannelException('$error');
    }
  }

  /// Factory: client side of a secure channel.
  ///
  /// Performs the client-side handshake over [socket] using [grantId] and
  /// [joinSecret] to prove authorisation, [hostIdentityPublicKey] to identify
  /// the expected host and [expectedFingerprint] (when provided) to verify the
  /// host's identity. [timeout] bounds the handshake duration.
  /// [sequenceLimit] is a test-only injection of the exclusive send/receive
  /// sequence boundary; production uses the default maximum (2^63-1).
  static Future<SecureByteLink> connectClient({
    required Socket socket,
    required String grantId,
    required Uint8List joinSecret,
    required Uint8List hostIdentityPublicKey,
    String? expectedFingerprint,
    required Duration timeout,
    int? sendSequenceLimit,
    int? receiveSequenceLimit,
  }) async {
    final link = SecureByteLink._(
      SocketFlushDuplex(socket),
      sendSequenceLimit: sendSequenceLimit ?? _defaultSequenceLimit,
      receiveSequenceLimit: receiveSequenceLimit ?? _defaultSequenceLimit,
    );
    try {
      await link
          ._performClientHandshake(
            grantId: grantId,
            joinSecret: joinSecret,
            hostIdentityPublicKey: hostIdentityPublicKey,
            expectedFingerprint: expectedFingerprint,
          )
          .timeout(timeout);
      return link;
    } catch (error) {
      await link._closeTransport();
      link.destroy();
      if (error is SecureChannelException) {
        rethrow;
      }
      throw SecureChannelException('$error');
    }
  }

  /// Factory: client side of a secure channel over an existing [ByteLink]
  /// (for example a relay-paired stream).
  static Future<SecureByteLink> connectClientLink({
    required ByteLink link,
    required String grantId,
    required Uint8List joinSecret,
    required Uint8List hostIdentityPublicKey,
    String? expectedFingerprint,
    required Duration timeout,
    int? sendSequenceLimit,
    int? receiveSequenceLimit,
  }) async {
    final transport = asRawDuplex(link);
    final secure = SecureByteLink._(
      transport,
      sendSequenceLimit: sendSequenceLimit ?? _defaultSequenceLimit,
      receiveSequenceLimit: receiveSequenceLimit ?? _defaultSequenceLimit,
    );
    try {
      await secure
          ._performClientHandshake(
            grantId: grantId,
            joinSecret: joinSecret,
            hostIdentityPublicKey: hostIdentityPublicKey,
            expectedFingerprint: expectedFingerprint,
          )
          .timeout(timeout);
      return secure;
    } catch (error) {
      await secure._closeTransport();
      secure.destroy();
      if (error is SecureChannelException) {
        rethrow;
      }
      throw SecureChannelException('$error');
    }
  }
}

/// Adapts a [ByteLink] into a [RawDuplex] so it can be used as the raw
/// transport for [SecureByteLink] (for example a relay-paired link).
RawDuplex asRawDuplex(ByteLink link) => _ByteLinkRawDuplex(link);

class _ByteLinkRawDuplex implements RawDuplex {
  _ByteLinkRawDuplex(this._link);

  final ByteLink _link;

  @override
  Stream<Uint8List> get incoming => _link.incoming;

  @override
  void add(List<int> data) => _link.add(data);

  @override
  Future<void> flush() => _link.flush();

  @override
  Future<void> close() => _link.close();

  @override
  void destroy() => _link.destroy();
}
