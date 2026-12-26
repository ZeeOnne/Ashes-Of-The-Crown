import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Pure helper functions shared by the rendezvous service, relay service and
/// the end-to-end secure channel. All primitives come from the vetted
/// `crypto` package; nothing here invents a construction beyond standard
/// SHA-256, HMAC-SHA256 and RFC 5869 HKDF.
const int randomSecretBytes = 32;

/// Cryptographically secure random bytes.
Uint8List secureRandomBytes(int length, {Random? random}) {
  final source = random ?? Random.secure();
  final bytes = Uint8List(length);
  for (var i = 0; i < length; i++) {
    bytes[i] = source.nextInt(256);
  }
  return bytes;
}

/// Cryptographically secure random hex string with [byteLength] bytes of
/// entropy (twice as many hex characters).
String secureRandomHex(int byteLength, {Random? random}) {
  final bytes = secureRandomBytes(byteLength, random: random);
  final buffer = StringBuffer();
  for (final byte in bytes) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// URL-safe base64 encoding of a bearer secret.
String encodeSecret(List<int> bytes) => base64Url.encode(bytes);

/// Decodes a URL-safe base64 secret, returning `null` when malformed.
Uint8List? decodeSecret(Object? raw, {int? expectedLength}) {
  if (raw is! String || raw.isEmpty || raw.length > 512) return null;
  try {
    final bytes = base64Url.decode(raw);
    if (expectedLength != null && bytes.length != expectedLength) return null;
    return bytes;
  } on FormatException {
    return null;
  }
}

String sha256Hex(List<int> data) => sha256.convert(data).toString();

Uint8List sha256Bytes(List<int> data) =>
    Uint8List.fromList(sha256.convert(data).bytes);

/// HMAC-SHA256 using the synchronous `crypto` implementation.
Uint8List hmacSha256(List<int> key, List<int> data) =>
    Uint8List.fromList(Hmac(sha256, key).convert(data).bytes);

/// RFC 5869 HKDF with HMAC-SHA256.
///
/// Used only to derive two direction-specific session keys from the X25519
/// shared secret and the handshake transcript.
Uint8List hkdfSha256({
  required List<int> inputKeyMaterial,
  required List<int> salt,
  required List<int> info,
  required int outputLength,
}) {
  if (outputLength <= 0 || outputLength > 255 * 32) {
    throw ArgumentError.value(outputLength, 'outputLength');
  }
  final prk = hmacSha256(
    salt.isEmpty ? List<int>.filled(32, 0) : salt,
    inputKeyMaterial,
  );
  final output = BytesBuilder(copy: false);
  var previous = const <int>[];
  var counter = 1;
  while (output.length < outputLength) {
    final input = <int>[...previous, ...info, counter];
    previous = hmacSha256(prk, input);
    output.add(previous);
    counter++;
  }
  return Uint8List.fromList(output.toBytes().sublist(0, outputLength));
}

/// Compares two byte lists without early exit so timing does not reveal how
/// many leading bytes matched.
bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a[i] ^ b[i];
  }
  return difference == 0;
}

/// Short human-comparable fingerprint for an Ed25519 identity public key.
///
/// Derived from SHA-256 over the raw 32-byte key: the first eight bytes are
/// displayed as four upper-case hex groups, e.g. `A1B2-C3D4-E5F6-7890`.
String identityFingerprint(List<int> publicKeyBytes) {
  final digest = sha256Bytes(publicKeyBytes);
  final hex = digest
      .take(8)
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join()
      .toUpperCase();
  return '${hex.substring(0, 4)}-${hex.substring(4, 8)}-'
      '${hex.substring(8, 12)}-${hex.substring(12, 16)}';
}
