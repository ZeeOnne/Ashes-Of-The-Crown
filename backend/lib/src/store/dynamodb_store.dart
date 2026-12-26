library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:aws_client/dynamo_document.dart';

import '../models/session.dart';
import '../errors.dart';
import 'session_store.dart';

/// Minimal client abstraction over the AWS DynamoDB document client so the
/// store can be tested without AWS credentials or network access.
abstract class DynamoDbClient {
  Future<void> putItem({
    required String tableName,
    required Map<String, dynamic> item,
    String? conditionExpression,
    Map<String, String>? expressionAttributeNames,
    Map<String, dynamic>? expressionAttributeValues,
  });

  Future<Map<String, dynamic>?> getItem({
    required String tableName,
    required Map<String, dynamic> key,
  });

  Future<Map<String, dynamic>?> updateItem({
    required String tableName,
    required Map<String, dynamic> key,
    required String updateExpression,
    String? conditionExpression,
    Map<String, String>? expressionAttributeNames,
    Map<String, dynamic>? expressionAttributeValues,
    bool returnAllNew,
  });

  Future<void> deleteItem({
    required String tableName,
    required Map<String, dynamic> key,
    String? conditionExpression,
    Map<String, String>? expressionAttributeNames,
    Map<String, dynamic>? expressionAttributeValues,
  });

  Future<List<Map<String, dynamic>>> query({
    required String tableName,
    String? indexName,
    required String keyConditionExpression,
    Map<String, String>? expressionAttributeNames,
    Map<String, dynamic>? expressionAttributeValues,
  });

  Future<List<Map<String, dynamic>>> scan({
    required String tableName,
    String? filterExpression,
    Map<String, String>? expressionAttributeNames,
    Map<String, dynamic>? expressionAttributeValues,
  });

  Future<void> transactWrite({
    required List<Map<String, Object?>> transactItems,
  });
}

/// Real AWS-backed client using [DocumentClient]. Credentials are resolved by
/// `aws_client` from the environment / instance profile / task role and are
/// never embedded in source.
class DocumentClientAdapter implements DynamoDbClient {
  DocumentClientAdapter(this._client, this.tableName);

  final DocumentClient _client;
  final String tableName;

  @override
  Future<void> putItem({
    required String tableName,
    required Map<String, dynamic> item,
    String? conditionExpression,
    Map<String, String>? expressionAttributeNames,
    Map<String, dynamic>? expressionAttributeValues,
  }) async {
    await _client.put(
      tableName: tableName,
      item: item,
      conditionExpression: conditionExpression,
      expressionAttributeNames: expressionAttributeNames,
      expressionAttributeValues: expressionAttributeValues,
    );
  }

  @override
  Future<Map<String, dynamic>?> getItem({
    required String tableName,
    required Map<String, dynamic> key,
  }) async {
    final output = await _client.get(tableName: tableName, key: key);
    return output.item.isEmpty ? null : output.item;
  }

  @override
  Future<Map<String, dynamic>?> updateItem({
    required String tableName,
    required Map<String, dynamic> key,
    required String updateExpression,
    String? conditionExpression,
    Map<String, String>? expressionAttributeNames,
    Map<String, dynamic>? expressionAttributeValues,
    bool returnAllNew = false,
  }) async {
    final output = await _client.update(
      tableName: tableName,
      key: key,
      updateExpression: updateExpression,
      conditionExpression: conditionExpression,
      expressionAttributeNames: expressionAttributeNames,
      expressionAttributeValues: expressionAttributeValues,
      returnValues: returnAllNew ? ReturnValue.allNew : ReturnValue.none,
    );
    return output.attributes.isEmpty ? null : output.attributes;
  }

  @override
  Future<void> deleteItem({
    required String tableName,
    required Map<String, dynamic> key,
    String? conditionExpression,
    Map<String, String>? expressionAttributeNames,
    Map<String, dynamic>? expressionAttributeValues,
  }) async {
    await _client.delete(
      tableName: tableName,
      key: key,
      conditionExpression: conditionExpression,
      expressionAttributeNames: expressionAttributeNames,
      expressionAttributeValues: expressionAttributeValues,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> query({
    required String tableName,
    String? indexName,
    required String keyConditionExpression,
    Map<String, String>? expressionAttributeNames,
    Map<String, dynamic>? expressionAttributeValues,
  }) async {
    final output = await _client.query(
      tableName: tableName,
      indexName: indexName,
      keyConditionExpression: keyConditionExpression,
      expressionAttributeNames: expressionAttributeNames,
      expressionAttributeValues: expressionAttributeValues,
    );
    return output.items;
  }

  @override
  Future<List<Map<String, dynamic>>> scan({
    required String tableName,
    String? filterExpression,
    Map<String, String>? expressionAttributeNames,
    Map<String, dynamic>? expressionAttributeValues,
  }) async {
    final output = await _client.scan(
      tableName: tableName,
      filterExpression: filterExpression,
      expressionAttributeNames: expressionAttributeNames,
      expressionAttributeValues: expressionAttributeValues,
    );
    return output.items;
  }

  @override
  Future<void> transactWrite({
    required List<Map<String, Object?>> transactItems,
  }) async {
    final items = transactItems.map((entry) {
      final op = <String, Object?>{};
      if (entry.containsKey('put')) {
        final put = entry['put']! as Map<String, Object?>;
        op['put'] = <String, Object?>{
          'tableName': tableName,
          'item': put['item'],
          if (put.containsKey('conditionExpression'))
            'conditionExpression': put['conditionExpression'],
          if (put.containsKey('expressionAttributeNames'))
            'expressionAttributeNames': put['expressionAttributeNames'],
          if (put.containsKey('expressionAttributeValues'))
            'expressionAttributeValues': put['expressionAttributeValues'],
        };
      } else if (entry.containsKey('delete')) {
        final de = entry['delete']! as Map<String, Object?>;
        op['delete'] = <String, Object?>{
          'tableName': tableName,
          'key': de['key'],
          if (de.containsKey('conditionExpression'))
            'conditionExpression': de['conditionExpression'],
          if (de.containsKey('expressionAttributeNames'))
            'expressionAttributeNames': de['expressionAttributeNames'],
          if (de.containsKey('expressionAttributeValues'))
            'expressionAttributeValues': de['expressionAttributeValues'],
        };
      } else if (entry.containsKey('update')) {
        final up = entry['update']! as Map<String, Object?>;
        op['update'] = <String, Object?>{
          'tableName': tableName,
          'key': up['key'],
          'updateExpression': up['updateExpression'],
          if (up.containsKey('conditionExpression'))
            'conditionExpression': up['conditionExpression'],
          if (up.containsKey('expressionAttributeNames'))
            'expressionAttributeNames': up['expressionAttributeNames'],
          if (up.containsKey('expressionAttributeValues'))
            'expressionAttributeValues': up['expressionAttributeValues'],
        };
      } else if (entry.containsKey('conditionCheck')) {
        final cc = entry['conditionCheck']! as Map<String, Object?>;
        op['conditionCheck'] = <String, Object?>{
          'tableName': tableName,
          'key': cc['key'],
          'expression': cc['expression'],
          if (cc.containsKey('expressionAttributeNames'))
            'expressionAttributeNames': cc['expressionAttributeNames'],
          if (cc.containsKey('expressionAttributeValues'))
            'expressionAttributeValues': cc['expressionAttributeValues'],
        };
      }
      return op;
    }).toList();
    await _client.transactWrite(transactItems: items.cast());
  }
}

const _sessionType = 'session';
const _grantType = 'grant';
const _codeMarkerType = 'codemarker';

/// DynamoDB-backed session store.
///
/// Schema (single table, configurable name):
/// - Session:      `pk=SESSION#<sessionId>`, `sk=METADATA`,
///                 `gsi1pk=CODE#<codeHash>`, `gsi1sk=SESSION#<sessionId>`
/// - Code marker:  `pk=CODE#<codeHash>`, `sk=METADATA` (enforces code uniqueness)
/// - Grant:        `pk=GRANT#<grantId>`, `sk=METADATA`
/// - Rate limit:   `pk=RATE#<identifier>`, `sk=WINDOW#<epochSeconds>`
///
/// TTL attribute `ttl` (epoch seconds) assists expiry cleanup; the application
/// also checks expiry explicitly on every read.
class DynamoDbSessionStore implements SessionStore {
  DynamoDbSessionStore({
    required DynamoDbClient client,
    required String tableName,
    DateTime Function()? now,
  }) : _client = client, // ignore: prefer_initializing_formals
       _tableName = tableName, // ignore: prefer_initializing_formals
       _now = now ?? DateTime.now;

  final DynamoDbClient _client;
  final String _tableName;
  final DateTime Function() _now;
  final Random _random = Random.secure();

  final StreamController<SessionStoreEvent> _events =
      StreamController<SessionStoreEvent>.broadcast();

  @override
  DateTime Function() get now => _now;

  int _sessionCount = 0;

  @override
  int get sessionCount => _sessionCount;

  @override
  Stream<SessionStoreEvent> get events => _events.stream;

  Map<String, dynamic> _sessionItem(SessionRecord record) {
    return <String, dynamic>{
      'pk': 'SESSION#${record.sessionId}',
      'sk': 'METADATA',
      'type': _sessionType,
      'sessionId': record.sessionId,
      'codeHash': record.codeHash,
      'gsi1pk': 'CODE#${record.codeHash}',
      'gsi1sk': 'SESSION#${record.sessionId}',
      'expiresAt': record.expiresAt.toUtc().toIso8601String(),
      'maxPlayers': record.maxPlayers,
      'currentPlayers': record.currentPlayers,
      'hostIdentityPublicKey': record.hostIdentityPublicKey,
      'directEndpoints': record.directEndpoints
          .map((e) => <String, dynamic>{'host': e.host, 'port': e.port})
          .toList(),
      if (record.relay != null)
        'relay': <String, dynamic>{
          'host': record.relay!.host,
          'port': record.relay!.port,
        },
      'closed': record.closed,
      'ttl': record.expiresAt.toUtc().millisecondsSinceEpoch ~/ 1000,
    };
  }

  SessionRecord _sessionFromItem(Map<String, dynamic> item) {
    final endpoints = <DirectEndpoint>[];
    for (final ep in (item['directEndpoints'] as List? ?? const <dynamic>[])) {
      endpoints.add(
        DirectEndpoint(host: ep['host'] as String, port: ep['port'] as int),
      );
    }
    ServiceEndpoint? relay;
    if (item['relay'] is Map) {
      relay = ServiceEndpoint(
        host: item['relay']['host'] as String,
        port: item['relay']['port'] as int,
      );
    }
    return SessionRecord(
      sessionId: item['sessionId'] as String,
      codeHash: item['codeHash'] as String,
      expiresAt: DateTime.parse(item['expiresAt'] as String).toLocal(),
      maxPlayers: item['maxPlayers'] as int,
      currentPlayers: item['currentPlayers'] as int,
      hostIdentityPublicKey: item['hostIdentityPublicKey'] as String,
      directEndpoints: endpoints,
      relay: relay,
      closed: item['closed'] == true,
    );
  }

  Future<SessionRecord?> _getSessionById(String sessionId) async {
    final item = await _client.getItem(
      tableName: _tableName,
      key: <String, dynamic>{'pk': 'SESSION#$sessionId', 'sk': 'METADATA'},
    );
    if (item == null) return null;
    return _sessionFromItem(item);
  }

  SignalingOperationResult<T> _reject<T>(
    SignalingErrorCode code,
    String message,
  ) => SignalingOperationResult.rejected(SignalingError(code, message));

  @override
  Future<SignalingOperationResult<SessionReceipt>> registerSession(
    SessionRegistration registration,
  ) async {
    if (registration.sessionId.isEmpty) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'sessionId is required.',
      );
    }
    if (registration.invitationTtlSec <= 0) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'invitationTtlSec must be positive.',
      );
    }
    final ttl = Duration(seconds: registration.invitationTtlSec);
    if (ttl < const Duration(seconds: 1) || ttl > maxInvitationTtl) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'invitationTtlSec out of range.',
      );
    }
    if (registration.maxPlayers < 2 || registration.maxPlayers > 8) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'maxPlayers must be between 2 and 8.',
      );
    }
    if (registration.currentPlayers < 1 ||
        registration.currentPlayers > registration.maxPlayers) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'currentPlayers out of range.',
      );
    }
    final keyBytes = base64Url.decode(registration.hostIdentityPublicKey);
    if (keyBytes.length != 32) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'hostIdentityPublicKey must be 32 bytes.',
      );
    }
    if (registration.directEndpoints.isEmpty) {
      return _reject(
        SignalingErrorCode.invalidRequest,
        'directEndpoints required.',
      );
    }

    final codeHash = hashInvitationCode(registration.invitationCode);
    final expiresAt = _now().add(ttl);
    final session = SessionRecord(
      sessionId: registration.sessionId,
      codeHash: codeHash,
      expiresAt: expiresAt,
      maxPlayers: registration.maxPlayers,
      currentPlayers: registration.currentPlayers,
      hostIdentityPublicKey: registration.hostIdentityPublicKey,
      directEndpoints: List<DirectEndpoint>.from(registration.directEndpoints),
      relay: registration.relay,
      closed: false,
    );

    try {
      await _client.transactWrite(
        transactItems: [
          {
            'put': {
              'item': _sessionItem(session),
              'conditionExpression': 'attribute_not_exists(pk)',
            },
          },
          {
            'put': {
              'item': <String, dynamic>{
                'pk': 'CODE#$codeHash',
                'sk': 'METADATA',
                'type': _codeMarkerType,
                'sessionId': registration.sessionId,
                'ttl': expiresAt.toUtc().millisecondsSinceEpoch ~/ 1000,
              },
              'conditionExpression': 'attribute_not_exists(pk)',
            },
          },
        ],
      );
    } on Exception {
      return _reject(
        SignalingErrorCode.sessionAlreadyExists,
        'Session with this id or invitation code already exists.',
      );
    }

    _sessionCount++;
    _events.add(SessionStoreRegisteredEvent(registration.sessionId, codeHash));
    return SignalingOperationResult.accepted(
      SessionReceipt(sessionId: registration.sessionId, expiresAt: expiresAt),
    );
  }

  @override
  Future<SessionRecord?> resolveSession(String codeHash) async {
    final items = await _client.query(
      tableName: _tableName,
      indexName: 'gsi1',
      keyConditionExpression: 'gsi1pk = :hash',
      expressionAttributeNames: <String, String>{},
      expressionAttributeValues: <String, dynamic>{':hash': 'CODE#$codeHash'},
    );
    for (final item in items) {
      if (item['type'] != _sessionType) continue;
      final session = _sessionFromItem(item);
      final now = _now();
      if (session.closed) return null;
      if (session.isExpiredAt(now)) {
        await _expireSession(session.sessionId);
        return null;
      }
      if (session.currentPlayers >= session.maxPlayers) return null;
      return session;
    }
    return null;
  }

  Future<void> _expireSession(String sessionId) async {
    await _client.deleteItem(
      tableName: _tableName,
      key: <String, dynamic>{'pk': 'SESSION#$sessionId', 'sk': 'METADATA'},
    );
    _events.add(SessionStoreSessionClosedEvent(sessionId, 'expired'));
  }

  @override
  Future<SignalingOperationResult<void>> stageGrant(JoinGrant grant) async {
    final existing = await _client.getItem(
      tableName: _tableName,
      key: <String, dynamic>{'pk': 'GRANT#${grant.grantId}', 'sk': 'METADATA'},
    );
    if (existing != null && existing['claimed'] == true) {
      return _reject(
        SignalingErrorCode.grantAlreadyClaimed,
        'Grant already claimed.',
      );
    }
    await _client.putItem(
      tableName: _tableName,
      item: <String, dynamic>{
        'pk': 'GRANT#${grant.grantId}',
        'sk': 'METADATA',
        'type': _grantType,
        'sessionId': grant.sessionId,
        'joinSecret': grant.joinSecret,
        'expiresAt': grant.expiresAt.toUtc().toIso8601String(),
        'claimed': false,
        'ttl': grant.expiresAt.toUtc().millisecondsSinceEpoch ~/ 1000,
      },
      conditionExpression: 'attribute_not_exists(pk) OR claimed = :notClaimed',
      expressionAttributeValues: <String, dynamic>{':notClaimed': false},
    );
    return const SignalingOperationResult.accepted(null);
  }

  @override
  Future<JoinGrant?> claimGrant(String grantId, DateTime now) async {
    try {
      final attrs = await _client.updateItem(
        tableName: _tableName,
        key: <String, dynamic>{'pk': 'GRANT#$grantId', 'sk': 'METADATA'},
        updateExpression: 'SET #c = :claimed',
        conditionExpression: '#c = :notClaimed AND #e > :now',
        expressionAttributeNames: <String, String>{
          '#c': 'claimed',
          '#e': 'expiresAt',
        },
        expressionAttributeValues: <String, dynamic>{
          ':claimed': true,
          ':notClaimed': false,
          ':now': now.toUtc().toIso8601String(),
        },
        returnAllNew: true,
      );
      if (attrs == null) return null;
      return JoinGrant(
        grantId: grantId,
        sessionId: attrs['sessionId'] as String,
        joinSecret: attrs['joinSecret'] as String,
        expiresAt: DateTime.parse(attrs['expiresAt'] as String).toLocal(),
        relayChannelId: attrs['relayChannelId'] as String?,
        relayJoinToken: attrs['relayJoinToken'] as String?,
      );
    } on Exception {
      return null;
    }
  }

  @override
  Future<void> recordGrantFailure(String grantId) async {
    // Grant-level failures are surfaced via claimGrant returning null.
  }

  @override
  Future<JoinRequest?> createJoinRequest(
    String sessionId,
    String displayName,
  ) async {
    final session = await _getSessionById(sessionId);
    if (session == null) return null;
    final now = _now();
    if (session.closed) return null;
    if (session.isExpiredAt(now)) {
      await _expireSessionDdb(sessionId);
      return null;
    }
    if (session.currentPlayers >= session.maxPlayers) return null;
    final requestId = 'req-${_random.nextInt(0x7fffffff)}';
    final request = JoinRequest(
      requestId: requestId,
      sessionId: sessionId,
      displayName: displayName,
      requestedAt: now,
      expiresAt: now.add(const Duration(minutes: 2)),
    );
    await _client.putItem(
      tableName: _tableName,
      item: <String, dynamic>{
        'pk': 'REQ#$requestId',
        'sk': 'METADATA',
        'type': 'joinrequest',
        'requestId': requestId,
        'sessionId': sessionId,
        'displayName': displayName,
        'status': 'pending',
        'requestedAt': now.toUtc().toIso8601String(),
        'expiresAt': request.expiresAt.toUtc().toIso8601String(),
        'gsi2pk': 'SESSION#$sessionId',
        'gsi2sk': 'REQ#$requestId',
        'ttl': request.expiresAt.toUtc().millisecondsSinceEpoch ~/ 1000,
      },
    );
    return request;
  }

  @override
  Future<List<JoinRequest>> listJoinRequests(String sessionId) async {
    final items = await _client.query(
      tableName: _tableName,
      indexName: 'gsi2',
      keyConditionExpression: 'gsi2pk = :sid',
      expressionAttributeNames: <String, String>{},
      expressionAttributeValues: <String, dynamic>{
        ':sid': 'SESSION#$sessionId',
      },
    );
    final now = _now();
    final result = <JoinRequest>[];
    for (final item in items) {
      if (item['type'] != 'joinrequest') continue;
      if (item['status'] != 'pending') continue;
      DateTime? expiresAt;
      try {
        expiresAt = DateTime.parse(item['expiresAt'] as String);
      } catch (_) {
        continue;
      }
      if (!now.isBefore(expiresAt)) continue;
      result.add(
        JoinRequest(
          requestId: item['requestId'] as String,
          sessionId: item['sessionId'] as String,
          displayName: item['displayName'] as String,
          requestedAt: DateTime.parse(item['requestedAt'] as String).toLocal(),
          expiresAt: expiresAt,
          status: item['status'] as String,
        ),
      );
    }
    return result;
  }

  @override
  Future<JoinRequest?> getJoinRequest(String requestId) async {
    final item = await _client.getItem(
      tableName: _tableName,
      key: <String, dynamic>{'pk': 'REQ#$requestId', 'sk': 'METADATA'},
    );
    if (item == null || item['type'] != 'joinrequest') return null;
    final status = item['status'] as String? ?? 'pending';
    DateTime? expiresAt;
    try {
      expiresAt = DateTime.parse(item['expiresAt'] as String);
    } catch (_) {
      return null;
    }
    if (status == 'pending' && !_now().isBefore(expiresAt)) return null;
    return JoinRequest(
      requestId: item['requestId'] as String,
      sessionId: item['sessionId'] as String,
      displayName: item['displayName'] as String,
      requestedAt: DateTime.parse(item['requestedAt'] as String).toLocal(),
      expiresAt: expiresAt,
      status: status,
      rejectionReason: item['rejectionReason'] as String?,
    );
  }

  @override
  Future<SignalingOperationResult<JoinGrant>> approveJoinRequest(
    String requestId, {
    required String joinSecret,
    String? relayChannelId,
    String? relayJoinToken,
  }) async {
    final item = await _client.getItem(
      tableName: _tableName,
      key: <String, dynamic>{'pk': 'REQ#$requestId', 'sk': 'METADATA'},
    );
    if (item == null || item['type'] != 'joinrequest') {
      return SignalingOperationResult.rejected(
        const SignalingError(
          SignalingErrorCode.sessionNotFound,
          'No pending join request.',
        ),
      );
    }
    if (item['status'] != 'pending') {
      return SignalingOperationResult.rejected(
        const SignalingError(
          SignalingErrorCode.invitationExpired,
          'The join request is no longer pending.',
        ),
      );
    }
    try {
      final expiresAt = DateTime.parse(item['expiresAt'] as String);
      if (!_now().isBefore(expiresAt)) {
        return SignalingOperationResult.rejected(
          const SignalingError(
            SignalingErrorCode.invitationExpired,
            'The join request has expired.',
          ),
        );
      }
    } catch (_) {
      return SignalingOperationResult.rejected(
        const SignalingError(
          SignalingErrorCode.invitationExpired,
          'The join request has expired.',
        ),
      );
    }
    final sessionId = item['sessionId'] as String;
    final grantId = 'grant-${_random.nextInt(0x7fffffff)}';
    final now = _now();
    final grant = JoinGrant(
      grantId: grantId,
      sessionId: sessionId,
      joinSecret: joinSecret,
      expiresAt: now.add(defaultGrantTtl),
      relayChannelId: relayChannelId,
      relayJoinToken: relayJoinToken,
    );
    await _client.transactWrite(
      transactItems: [
        {
          'put': {
            'item': <String, dynamic>{
              'pk': 'GRANT#$grantId',
              'sk': 'METADATA',
              'type': _grantType,
              'sessionId': sessionId,
              'joinSecret': joinSecret,
              'expiresAt': grant.expiresAt.toUtc().toIso8601String(),
              'claimed': false,
              'ttl': grant.expiresAt.toUtc().millisecondsSinceEpoch ~/ 1000,
              if (relayChannelId != null) // ignore: use_null_aware_elements
                'relayChannelId': relayChannelId,
              if (relayJoinToken != null) // ignore: use_null_aware_elements
                'relayJoinToken': relayJoinToken,
            },
            'conditionExpression': 'attribute_not_exists(pk)',
          },
        },
        {
          'update': {
            'key': <String, dynamic>{'pk': 'REQ#$requestId', 'sk': 'METADATA'},
            'updateExpression': 'SET #s = :approved, #g = :grantId',
            'conditionExpression': '#s = :pending',
            'expressionAttributeNames': <String, String>{
              '#s': 'status',
              '#g': 'grantId',
            },
            'expressionAttributeValues': <String, dynamic>{
              ':approved': 'approved',
              ':pending': 'pending',
              ':grantId': grantId,
            },
          },
        },
      ],
    );
    _events.add(SessionStoreGrantClaimedEvent(sessionId, grantId));
    return SignalingOperationResult.accepted(grant);
  }

  @override
  Future<bool> rejectJoinRequest(String requestId, {String? reason}) async {
    final item = await _client.getItem(
      tableName: _tableName,
      key: <String, dynamic>{'pk': 'REQ#$requestId', 'sk': 'METADATA'},
    );
    if (item == null || item['type'] != 'joinrequest') return false;
    if (item['status'] != 'pending') return false;
    try {
      final names = <String, String>{'#s': 'status'};
      final values = <String, dynamic>{
        ':rejected': 'rejected',
        ':pending': 'pending',
      };
      var updateExpression = 'SET #s = :rejected';
      if (reason != null) {
        names['#r'] = 'rejectionReason';
        values[':reason'] = reason;
        updateExpression = '$updateExpression, #r = :reason';
      }
      await _client.updateItem(
        tableName: _tableName,
        key: <String, dynamic>{'pk': 'REQ#$requestId', 'sk': 'METADATA'},
        updateExpression: updateExpression,
        conditionExpression: '#s = :pending',
        expressionAttributeNames: names,
        expressionAttributeValues: values,
      );
      return true;
    } on Exception {
      return false;
    }
  }

  @override
  Future<JoinGrant?> getApprovedGrant(String requestId) async {
    final item = await _client.getItem(
      tableName: _tableName,
      key: <String, dynamic>{'pk': 'REQ#$requestId', 'sk': 'METADATA'},
    );
    if (item == null || item['type'] != 'joinrequest') return null;
    if (item['status'] != 'approved') return null;
    final grantId = item['grantId'] as String?;
    if (grantId == null) return null;
    return claimGrant(grantId, _now());
  }

  Future<void> _expireSessionDdb(String sessionId) async {
    await _client.deleteItem(
      tableName: _tableName,
      key: <String, dynamic>{'pk': 'SESSION#$sessionId', 'sk': 'METADATA'},
    );
    _events.add(SessionStoreSessionClosedEvent(sessionId, 'expired'));
  }

  @override
  Future<bool> heartbeat(String sessionId, {required Duration ttl}) async {
    final now = _now();
    final newExpiresAt = now.add(ttl);
    try {
      await _client.updateItem(
        tableName: _tableName,
        key: <String, dynamic>{'pk': 'SESSION#$sessionId', 'sk': 'METADATA'},
        updateExpression: 'SET expiresAt = :expiresAt, ttl = :ttl',
        conditionExpression:
            'attribute_exists(pk) AND closed = :closed AND #e > :now',
        expressionAttributeNames: <String, String>{'#e': 'expiresAt'},
        expressionAttributeValues: <String, dynamic>{
          ':expiresAt': newExpiresAt.toUtc().toIso8601String(),
          ':ttl': newExpiresAt.toUtc().millisecondsSinceEpoch ~/ 1000,
          ':closed': false,
          ':now': now.toUtc().toIso8601String(),
        },
      );
      return true;
    } on Exception {
      return false;
    }
  }

  @override
  Future<bool> closeSession(String sessionId, {String? reason}) async {
    try {
      final session = await _client.getItem(
        tableName: _tableName,
        key: <String, dynamic>{'pk': 'SESSION#$sessionId', 'sk': 'METADATA'},
      );
      if (session == null) return false;
      if (session['closed'] == true) return false;

      await _client.transactWrite(
        transactItems: [
          {
            'delete': {
              'key': <String, dynamic>{
                'pk': 'SESSION#$sessionId',
                'sk': 'METADATA',
              },
              'conditionExpression':
                  'attribute_exists(pk) AND closed = :closed',
              'expressionAttributeValues': <String, dynamic>{':closed': false},
            },
          },
          {
            'delete': {
              'key': <String, dynamic>{
                'pk': 'CODE#${session['codeHash']}',
                'sk': 'METADATA',
              },
              'conditionExpression': 'attribute_exists(pk)',
            },
          },
        ],
      );
      _events.add(
        SessionStoreSessionClosedEvent(sessionId, reason ?? 'closed'),
      );
      return true;
    } on Exception {
      return false;
    }
  }

  @override
  Future<List<String>> expireSessions() async {
    final expired = <String>[];
    final now = _now();
    final epochNow = now.toUtc().millisecondsSinceEpoch ~/ 1000;
    final items = await _client.scan(
      tableName: _tableName,
      filterExpression: '#t < :now AND #ty = :session',
      expressionAttributeNames: <String, String>{'#t': 'ttl', '#ty': 'type'},
      expressionAttributeValues: <String, dynamic>{
        ':now': epochNow,
        ':session': _sessionType,
      },
    );
    for (final item in items) {
      final id = item['sessionId'] as String?;
      if (id == null) continue;
      expired.add(id);
      await _client.deleteItem(
        tableName: _tableName,
        key: <String, dynamic>{'pk': 'SESSION#$id', 'sk': 'METADATA'},
      );
      _events.add(SessionStoreSessionClosedEvent(id, 'expired'));
    }
    return expired;
  }

  @override
  Future<bool> recordFailedLookup(String identifier) async {
    final now = _now();
    final windowStart = (now.toUtc().millisecondsSinceEpoch ~/ 1000) ~/ 60;
    await _client.updateItem(
      tableName: _tableName,
      key: <String, dynamic>{
        'pk': 'RATE#$identifier',
        'sk': 'WINDOW#$windowStart',
      },
      updateExpression:
          'SET count = if_not_exists(count, :zero) + :one, ttl = :ttl',
      expressionAttributeValues: <String, dynamic>{
        ':zero': 0,
        ':one': 1,
        ':ttl':
            (now.toUtc().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
            1000),
      },
    );
    return await isRateLimited(identifier);
  }

  @override
  Future<bool> isRateLimited(String identifier) async {
    final now = _now();
    final windowStart = (now.toUtc().millisecondsSinceEpoch ~/ 1000) ~/ 60;
    final item = await _client.getItem(
      tableName: _tableName,
      key: <String, dynamic>{
        'pk': 'RATE#$identifier',
        'sk': 'WINDOW#$windowStart',
      },
    );
    if (item == null) return false;
    final count = item['count'] as int? ?? 0;
    return count >= maxFailedLookupsPerIdentifier;
  }

  @override
  Future<void> dispose() async {
    await _events.close();
  }
}
