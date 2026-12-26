// Shared helpers for the Milestone 9 separate-process acceptance harness.
// These scripts exercise production networking code over real TCP sockets; they
// are test-only orchestration and do not replace or mock any component.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Writes one JSON line to stdout and flushes it so the orchestrator can read
/// events without waiting for process exit.
void printJson(String type, Map<String, Object?> data) {
  final payload = <String, Object?>{'type': type, ...data};
  stdout.writeln(jsonEncode(payload));
}

/// Binds an ephemeral loopback port and releases it. Used to pick free ports
/// for the separate signaling, relay, and host processes.
Future<int> freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

/// Parses a `--key=value` argument map.
Map<String, String> parseArgs(List<String> args) {
  final result = <String, String>{};
  for (final arg in args) {
    if (!arg.startsWith('--')) continue;
    final eq = arg.indexOf('=');
    if (eq == -1) {
      result[arg.substring(2)] = '';
    } else {
      result[arg.substring(2, eq)] = arg.substring(eq + 1);
    }
  }
  return result;
}

String requiredArg(Map<String, String> args, String key) {
  final value = args[key];
  if (value == null || value.isEmpty) {
    stderr.writeln('Missing required argument --$key');
    exit(64);
  }
  return value;
}

int intArg(Map<String, String> args, String key, int fallback) {
  final raw = args[key];
  if (raw == null || raw.isEmpty) return fallback;
  return int.parse(raw);
}

Duration durationArg(Map<String, String> args, String key, Duration fallback) {
  final raw = args[key];
  if (raw == null || raw.isEmpty) return fallback;
  return Duration(milliseconds: int.parse(raw));
}

/// Splits a `host:port` or `http://host:port` argument into its parts.
({String host, int port}) endpointParts(String raw) {
  String host;
  int port;
  if (raw.contains('://')) {
    final uri = Uri.parse(raw);
    host = uri.host;
    port = uri.port;
  } else {
    final sep = raw.lastIndexOf(':');
    if (sep <= 0) {
      stderr.writeln('Invalid endpoint: $raw (expected host:port or URL)');
      exit(64);
    }
    host = raw.substring(0, sep);
    port = int.parse(raw.substring(sep + 1));
  }
  if (host.isEmpty || port == 0) {
    stderr.writeln('Invalid endpoint: $raw (expected host:port or URL)');
    exit(64);
  }
  return (host: host, port: port);
}

/// Performs a JSON HTTP request and decodes the response object.
Future<Map<String, Object?>> httpJson(
  String method,
  Uri uri, {
  Map<String, Object?>? body,
  Duration timeout = const Duration(seconds: 10),
}) async {
  final client = HttpClient()
    ..connectionTimeout = timeout
    ..idleTimeout = timeout;
  try {
    final request = await client.openUrl(method, uri).timeout(timeout);
    request.headers.contentType = ContentType.json;
    if (body != null) {
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close().timeout(timeout);
    final text = await response.transform(utf8.decoder).join();
    if (text.isEmpty) return <String, Object?>{};
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Expected a JSON object from $uri');
    }
    return decoded.cast<String, Object?>();
  } finally {
    client.close();
  }
}

/// Lists the pending join requests currently held by the signaling backend.
Future<List<Map<String, Object?>>> pendingRequests(
  Uri baseUrl,
  String sessionId,
) async {
  final uri = baseUrl.replace(path: '/v1/sessions/$sessionId/join-requests');
  final response = await httpJson('GET', uri);
  final raw = response['requests'];
  if (raw is! List) return <Map<String, Object?>>[];
  return raw
      .whereType<Map<String, Object?>>()
      .where((request) => request['status'] == 'pending')
      .toList();
}

/// Waits until [condition] is true or the timeout expires.
Future<void> waitUntil(
  bool Function() condition, {
  required Duration timeout,
  String? reason,
  Duration interval = const Duration(milliseconds: 50),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException(reason ?? 'Condition not met within $timeout.');
    }
    await Future<void>.delayed(interval);
  }
}
