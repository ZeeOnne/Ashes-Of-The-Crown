import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../game_engine/game_engine.dart';
import 'control_protocol.dart';
import 'peer_link.dart';
import 'raw_duplex.dart';
import 'relay_service.dart';

/// Connects to the relay service and opens a paired byte stream.
///
/// The relay pipes opaque bytes; the end-to-end encryption runs inside the
/// `SecureByteLink` built on top of this stream. The relay never sees
/// plaintext.
class RelayConnection {
  RelayConnection._();

  /// Opens a relay pairing as the host and returns a [ByteLink] to the
  /// host side of the pairing. The host must call [pair] with the same
  /// [channelId] and [joinToken] that it hands to the approved joiner.
  static Future<ByteLink> openHost({
    required ServiceEndpoint endpoint,
    required String channelId,
    required String joinToken,
    required Duration timeout,
  }) async {
    final socket = await Socket.connect(
      endpoint.host,
      endpoint.port,
      timeout: timeout,
    );
    final duplex = ControlToRawDuplex.waitForPairing(socket);
    try {
      final response = await _waitForPairingAcknowledge(
        duplex,
        channelId,
        joinToken,
        'open',
        timeout,
      );
      if (response[RelayField.status] != 'waiting') {
        throw const SocketException(
          'The relay service rejected the host pairing.',
        );
      }
      return _RelayByteLink(duplex);
    } catch (_) {
      duplex.destroy();
      rethrow;
    }
  }

  /// Attaches to an existing relay pairing as the joiner and returns a
  /// [ByteLink] to the joiner side.
  static Future<ByteLink> attachJoiner({
    required ServiceEndpoint endpoint,
    required String channelId,
    required String joinToken,
    required Duration timeout,
  }) async {
    final socket = await Socket.connect(
      endpoint.host,
      endpoint.port,
      timeout: timeout,
    );
    final duplex = ControlToRawDuplex.waitForPairing(socket);
    try {
      final response = await _waitForPairingAcknowledge(
        duplex,
        channelId,
        joinToken,
        'attach',
        timeout,
      );
      if (response[RelayField.status] != 'paired') {
        throw const SocketException(
          'The relay service rejected the joiner pairing.',
        );
      }
      return _RelayByteLink(duplex);
    } catch (_) {
      duplex.destroy();
      rethrow;
    }
  }

  /// Sends the pairing request and waits for the acknowledgement.
  static Future<Map<String, Object?>> _waitForPairingAcknowledge(
    ControlToRawDuplex duplex,
    String channelId,
    String joinToken,
    String messageType,
    Duration timeout,
  ) async {
    final request = <String, Object?>{
      RelayField.type: messageType,
      RelayField.channelId: channelId,
      RelayField.joinToken: joinToken,
    };
    final done = duplex.paired.then((Map<String, Object?> response) {
      if (response[RelayField.type] == RelayMessageType.error) {
        final message = response[RelayField.message];
        throw SocketException(
          message is String
              ? message
              : 'The relay service rejected the request.',
        );
      }
      return response;
    });
    // Send the request after the duplex is listening.
    duplex.add(encodeControlLine(request));
    return done.timeout(
      timeout,
      onTimeout: () => throw const SocketException(
        'The relay service did not confirm the pairing.',
      ),
    );
  }
}

/// [ByteLink] backed by a relay pairing after the control handshake.
class _RelayByteLink implements ByteLink {
  _RelayByteLink(this._raw);

  final RawDuplex _raw;

  @override
  Stream<Uint8List> get incoming => _raw.incoming;

  @override
  void add(List<int> data) => _raw.add(data);

  @override
  Future<void> flush() => _raw.flush();

  @override
  Future<void> close() => _raw.close();

  @override
  void destroy() => _raw.destroy();
}
