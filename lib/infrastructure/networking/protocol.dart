import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../../game_engine/game_engine.dart';

/// Thrown when a protocol envelope or payload is malformed or unsupported.
class ProtocolException implements Exception {
  const ProtocolException(this.code, this.message);

  final NetworkErrorCode code;
  final String message;

  @override
  String toString() => 'ProtocolException(${code.name}): $message';
}

/// Structured message types exchanged between host and clients.
enum ProtocolMessageType {
  hello,
  welcome,
  assignFaction,
  setReady,
  updateSettings,
  removePlayer,
  startGame,
  closeLobby,
  leaveLobby,
  lobbyState,
  gameStarted,
  gameState,
  gameCommand,
  commandResult,
  error,
  sessionEnded,
  ping,
  pong,
}

/// Versioned envelope for every LAN protocol message.
///
/// The envelope always carries the protocol version, message type, a unique
/// message identifier, optional reply/session/sender identity fields, and a
/// JSON payload. The host never trusts [senderId] for authorization: it binds
/// identity to the authenticated connection instead.
class ProtocolMessage {
  const ProtocolMessage({
    required this.type,
    required this.messageId,
    this.replyTo,
    this.sessionId,
    this.senderId,
    this.payload = const <String, Object?>{},
    this.version = multiplayerProtocolVersion,
  });

  /// Builds a new message with a fresh [MessageIds.next] identifier.
  factory ProtocolMessage.create({
    required ProtocolMessageType type,
    Map<String, Object?> payload = const <String, Object?>{},
    String? replyTo,
    String? sessionId,
    String? senderId,
  }) => ProtocolMessage(
    type: type,
    messageId: MessageIds.next(),
    replyTo: replyTo,
    sessionId: sessionId,
    senderId: senderId,
    payload: payload,
  );

  /// Creates an [ProtocolMessageType.error] response in the standard error
  /// format: `payload = { code, message }`.
  factory ProtocolMessage.error({
    required NetworkErrorCode code,
    required String message,
    String? replyTo,
    String? sessionId,
  }) => ProtocolMessage.create(
    type: ProtocolMessageType.error,
    replyTo: replyTo,
    sessionId: sessionId,
    payload: <String, Object?>{'code': code.name, 'message': message},
  );

  final int version;
  final ProtocolMessageType type;
  final String messageId;
  final String? replyTo;
  final String? sessionId;
  final String? senderId;
  final Map<String, Object?> payload;

  Map<String, Object?> toJson() => <String, Object?>{
    'version': version,
    'type': type.name,
    'messageId': messageId,
    if (replyTo != null) 'replyTo': replyTo,
    if (sessionId != null) 'sessionId': sessionId,
    if (senderId != null) 'senderId': senderId,
    'payload': payload,
  };

  /// Parses and validates an envelope from decoded JSON.
  ///
  /// Throws [ProtocolException] with [NetworkErrorCode.unsupportedVersion]
  /// when the envelope declares another protocol version, and
  /// [NetworkErrorCode.invalidMessage] for malformed envelopes.
  factory ProtocolMessage.fromJson(Object? raw) {
    final json = _asMap(raw, 'message');
    final version = json['version'];
    if (version is! int) {
      throw const ProtocolException(
        NetworkErrorCode.invalidMessage,
        'Message "version" must be an integer.',
      );
    }
    if (version != multiplayerProtocolVersion) {
      throw ProtocolException(
        NetworkErrorCode.unsupportedVersion,
        'Unsupported protocol version $version; this host speaks version '
        '$multiplayerProtocolVersion.',
      );
    }
    final typeName = json['type'];
    if (typeName is! String) {
      throw const ProtocolException(
        NetworkErrorCode.invalidMessage,
        'Message "type" must be a string.',
      );
    }
    final type = ProtocolMessageType.values
        .where((candidate) => candidate.name == typeName)
        .firstOrNull;
    if (type == null) {
      throw ProtocolException(
        NetworkErrorCode.invalidMessage,
        'Unknown message type "$typeName".',
      );
    }
    final messageId = json['messageId'];
    if (messageId is! String ||
        messageId.trim().isEmpty ||
        messageId.length > 128) {
      throw const ProtocolException(
        NetworkErrorCode.invalidMessage,
        'Message "messageId" must be a non-empty string of at most 128 '
        'characters.',
      );
    }
    String? optionalString(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! String || value.length > 256) {
        throw ProtocolException(
          NetworkErrorCode.invalidMessage,
          'Message "$key" must be a string.',
        );
      }
      return value;
    }

    final payloadValue = json['payload'];
    if (payloadValue is! Map) {
      throw const ProtocolException(
        NetworkErrorCode.invalidMessage,
        'Message "payload" must be a JSON object.',
      );
    }
    final payload = <String, Object?>{};
    for (final entry in payloadValue.entries) {
      final key = entry.key;
      if (key is! String) {
        throw const ProtocolException(
          NetworkErrorCode.invalidMessage,
          'Message payload keys must be strings.',
        );
      }
      payload[key] = entry.value;
    }
    return ProtocolMessage(
      version: version,
      type: type,
      messageId: messageId,
      replyTo: optionalString('replyTo'),
      sessionId: optionalString('sessionId'),
      senderId: optionalString('senderId'),
      payload: payload,
    );
  }

  @override
  String toString() =>
      'ProtocolMessage(${type.name}, id: $messageId, replyTo: $replyTo)';
}

/// Decodes a structured [NetworkError] from an error/response payload.
NetworkError networkErrorFromPayload(Object? raw, {String? fallback}) {
  if (raw is Map) {
    final codeName = raw['code'];
    final message = raw['message'];
    if (codeName is String && message is String) {
      final code = NetworkErrorCode.values
          .where((candidate) => candidate.name == codeName)
          .firstOrNull;
      if (code != null) return NetworkError(code, message);
    }
  }
  return NetworkError(
    NetworkErrorCode.protocolError,
    fallback ?? 'The host reported an invalid error response.',
  );
}

/// JSON encoding/decoding of [ProtocolMessage] envelopes.
class ProtocolCodec {
  const ProtocolCodec._();

  static Uint8List encode(ProtocolMessage message) {
    return Uint8List.fromList(utf8.encode(jsonEncode(message.toJson())));
  }

  static ProtocolMessage decode(List<int> bytes) {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on FormatException catch (error) {
      throw ProtocolException(
        NetworkErrorCode.invalidMessage,
        'Message is not valid UTF-8 JSON: ${error.message}',
      );
    }
    return ProtocolMessage.fromJson(decoded);
  }
}

/// Generates unique string identifiers for protocol messages.
class MessageIds {
  MessageIds._();

  static final Random _random = Random();
  static int _counter = 0;

  static String next() {
    _counter = (_counter + 1) & 0x7fffffff;
    final randomPart = _random.nextInt(1 << 32).toRadixString(16);
    return 'm-${DateTime.now().microsecondsSinceEpoch}-$_counter-$randomPart';
  }
}

Map<String, Object?> _asMap(Object? raw, String what) {
  if (raw is! Map) {
    throw ProtocolException(
      NetworkErrorCode.invalidMessage,
      'Expected a JSON object for $what.',
    );
  }
  final result = <String, Object?>{};
  for (final entry in raw.entries) {
    if (entry.key is! String) {
      throw ProtocolException(
        NetworkErrorCode.invalidMessage,
        'Expected string keys in $what.',
      );
    }
    result[entry.key as String] = entry.value;
  }
  return result;
}
