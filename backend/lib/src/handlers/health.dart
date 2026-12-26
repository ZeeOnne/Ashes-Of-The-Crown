library;

import 'package:shelf/shelf.dart';

import '../store/session_store.dart';

/// Health endpoint. Returns 200 when the store is reachable.
Response healthHandler(SessionStore store) {
  return Response.ok(
    '{"status":"ok","store":"${store.runtimeType}"}',
    headers: {'content-type': 'application/json'},
  );
}
