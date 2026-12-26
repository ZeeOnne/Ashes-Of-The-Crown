library;

import 'dart:io';

/// Environment-based configuration for the signaling backend.
///
/// All configuration is read from environment variables. No secrets are
/// embedded in source and no defaults grant privileged AWS access.
class SignalingConfig {
  SignalingConfig._();

  /// HTTP listen address (default `localhost` so the dev server is not
  /// reachable from the network unless explicitly opted in).
  static String get listenHost =>
      Platform.environment['SIGNALING_LISTEN_HOST'] ?? 'localhost';

  /// HTTP listen port (default 8080).
  static int get listenPort {
    final raw = Platform.environment['SIGNALING_LISTEN_PORT'];
    if (raw == null || raw.isEmpty) return 8080;
    final value = int.tryParse(raw);
    if (value == null || value < 1 || value > 65535) {
      throw ArgumentError('SIGNALING_LISTEN_PORT must be 1-65535, got "$raw".');
    }
    return value;
  }

  /// Base URL clients use to reach the API (default http://localhost:8080).
  static String get publicBaseUrl =>
      Platform.environment['SIGNALING_PUBLIC_BASE_URL'] ??
      'http://localhost:$listenPort';

  /// Store implementation: `memory` (default, local dev) or `dynamodb`.
  static String get store =>
      Platform.environment['SIGNALING_STORE'] ?? 'memory';

  /// DynamoDB table name (required when [store] is `dynamodb`).
  static String? get dynamodbTableName =>
      Platform.environment['DYNAMODB_TABLE_NAME'];

  /// DynamoDB endpoint override (e.g. DynamoDB Local). Empty means real AWS.
  static String? get dynamodbEndpointUrl =>
      Platform.environment['DYNAMODB_ENDPOINT_URL'];

  /// AWS region (required when [store] is `dynamodb`).
  static String? get awsRegion =>
      Platform.environment['AWS_REGION'] ??
      Platform.environment['AWS_DEFAULT_REGION'];

  /// Default invitation TTL (seconds).
  static Duration get defaultInvitationTtl {
    final raw = Platform.environment['DEFAULT_INVITATION_TTL_SEC'];
    if (raw == null || raw.isEmpty) return const Duration(minutes: 15);
    final value = int.tryParse(raw);
    if (value == null || value <= 0) {
      return const Duration(minutes: 15);
    }
    return Duration(seconds: value);
  }

  /// Maximum invitation TTL (seconds).
  static Duration get maxInvitationTtl {
    final raw = Platform.environment['MAX_INVITATION_TTL_SEC'];
    if (raw == null || raw.isEmpty) return const Duration(hours: 1);
    final value = int.tryParse(raw);
    if (value == null || value <= 0) {
      return const Duration(hours: 1);
    }
    return Duration(seconds: value);
  }

  /// Whether the DynamoDB-backed store is selected.
  static bool get useDynamoDb => store == 'dynamodb';

  /// Validates configuration and throws when required settings are missing.
  static void validate() {
    if (!useDynamoDb) return;
    if (dynamodbTableName == null || dynamodbTableName!.isEmpty) {
      throw StateError(
        'DYNAMODB_TABLE_NAME is required when SIGNALING_STORE=dynamodb.',
      );
    }
    if (awsRegion == null ||
        awsRegion!.isEmpty &&
            (dynamodbEndpointUrl == null || dynamodbEndpointUrl!.isEmpty)) {
      throw StateError(
        'AWS_REGION (or AWS_DEFAULT_REGION) is required when SIGNALING_STORE=dynamodb '
        'and no DYNAMODB_ENDPOINT_URL is set.',
      );
    }
  }
}
