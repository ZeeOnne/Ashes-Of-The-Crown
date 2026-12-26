import 'dart:convert';
import 'dart:typed_data';

import 'package:ashes_of_the_crown/game_engine/game_engine.dart';
import 'package:ashes_of_the_crown/infrastructure/networking/protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ProtocolMessage', () {
    test('round-trips every envelope field through JSON encoding', () {
      final original = ProtocolMessage.create(
        type: ProtocolMessageType.assignFaction,
        replyTo: 'm-previous',
        sessionId: 'lobby-1',
        senderId: 'player-1',
        payload: const <String, Object?>{'factionId': 'houseElarion'},
      );

      final encoded = ProtocolCodec.encode(original);
      final decoded = ProtocolCodec.decode(encoded);

      expect(decoded.version, multiplayerProtocolVersion);
      expect(decoded.type, ProtocolMessageType.assignFaction);
      expect(decoded.messageId, original.messageId);
      expect(decoded.replyTo, 'm-previous');
      expect(decoded.sessionId, 'lobby-1');
      expect(decoded.senderId, 'player-1');
      expect(decoded.payload, {'factionId': 'houseElarion'});

      final json = jsonDecode(utf8.decode(encoded)) as Map<String, Object?>;
      expect(json['version'], multiplayerProtocolVersion);
      expect(json['type'], 'assignFaction');
      expect(json['messageId'], original.messageId);
    });

    test('omits optional envelope fields that are null', () {
      final message = ProtocolMessage.create(type: ProtocolMessageType.ping);
      final json = message.toJson();
      expect(json.containsKey('replyTo'), isFalse);
      expect(json.containsKey('sessionId'), isFalse);
      expect(json.containsKey('senderId'), isFalse);
      expect(json['payload'], isEmpty);
    });

    test('rejects unsupported protocol versions with a dedicated code', () {
      final raw = <String, Object?>{
        'version': multiplayerProtocolVersion + 1,
        'type': 'hello',
        'messageId': 'm-1',
        'payload': <String, Object?>{'displayName': 'Future'},
      };
      expect(
        () => ProtocolMessage.fromJson(raw),
        throwsA(
          isA<ProtocolException>()
              .having(
                (error) => error.code,
                'code',
                NetworkErrorCode.unsupportedVersion,
              )
              .having((error) => error.message, 'message', contains('version')),
        ),
      );
    });

    test('rejects malformed envelopes', () {
      ProtocolException expectInvalid(Object? raw) {
        try {
          ProtocolMessage.fromJson(raw);
          fail('Expected ProtocolException for $raw');
        } on ProtocolException catch (error) {
          expect(error.code, NetworkErrorCode.invalidMessage);
          return error;
        }
      }

      expectInvalid(null);
      expectInvalid(<Object?>[]);
      expectInvalid(<String, Object?>{'type': 'ping', 'messageId': 'm'});
      expectInvalid(<String, Object?>{
        'version': '1',
        'type': 'ping',
        'messageId': 'm',
        'payload': <String, Object?>{},
      });
      expectInvalid(<String, Object?>{
        'version': 1,
        'type': 7,
        'messageId': 'm',
        'payload': <String, Object?>{},
      });
      expect(
        expectInvalid(<String, Object?>{
          'version': 1,
          'type': 'notARealType',
          'messageId': 'm',
          'payload': <String, Object?>{},
        }).message,
        contains('Unknown message type'),
      );
      expectInvalid(<String, Object?>{
        'version': 1,
        'type': 'ping',
        'messageId': ' ',
        'payload': <String, Object?>{},
      });
      expectInvalid(<String, Object?>{
        'version': 1,
        'type': 'ping',
        'messageId': 'm',
        'payload': <String, Object?>{},
        'replyTo': 3,
      });
      expectInvalid(<String, Object?>{
        'version': 1,
        'type': 'ping',
        'messageId': 'm',
        'payload': 'not-an-object',
      });
      expectInvalid(<String, Object?>{
        'version': 1,
        'type': 'ping',
        'messageId': 'm',
      });
    });

    test('rejects invalid UTF-8/JSON bytes', () {
      expect(
        () => ProtocolCodec.decode([0xff, 0xfe, 0xfd]),
        throwsA(
          isA<ProtocolException>().having(
            (error) => error.code,
            'code',
            NetworkErrorCode.invalidMessage,
          ),
        ),
      );
      expect(
        () => ProtocolCodec.decode(Uint8List.fromList(utf8.encode('{broken'))),
        throwsA(isA<ProtocolException>()),
      );
    });
  });

  group('networkErrorFromPayload', () {
    test('decodes a structured error', () {
      final error = networkErrorFromPayload({
        'code': 'lobbyFull',
        'message': 'The lobby is full (2 players).',
      });
      expect(error.code, NetworkErrorCode.lobbyFull);
      expect(error.message, 'The lobby is full (2 players).');
    });

    test('falls back to a protocol error for malformed payloads', () {
      final fallback = networkErrorFromPayload({
        'code': 'notARealCode',
        'message': 'hmm',
      }, fallback: 'Fallback message.');
      expect(fallback.code, NetworkErrorCode.protocolError);
      expect(fallback.message, 'Fallback message.');

      expect(
        networkErrorFromPayload('garbage').code,
        NetworkErrorCode.protocolError,
      );
      expect(
        networkErrorFromPayload({'code': 'lobbyFull'}).code,
        NetworkErrorCode.protocolError,
      );
    });
  });

  test('MessageIds generates unique non-empty identifiers', () {
    final ids = {for (var i = 0; i < 100; i++) MessageIds.next()};
    expect(ids, hasLength(100));
    expect(ids.every((id) => id.isNotEmpty && id.length <= 128), isTrue);
  });
}
