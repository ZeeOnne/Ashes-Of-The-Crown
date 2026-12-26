library;

import 'dart:convert';

import 'package:shelf/shelf.dart';

import 'errors.dart';

Response jsonResponse(Object body, {int statusCode = 200}) {
  return Response(
    statusCode,
    body: jsonEncode(body),
    headers: {'content-type': 'application/json'},
  );
}

Response errorResponse(SignalingError error) {
  return jsonResponse(error.toJson(), statusCode: statusCodeFor(error.code));
}

/// Parses the JSON body of a [request], throwing [SignalingError] on failure.
Future<Map<String, Object?>> decodeJsonBody(Request request) async {
  try {
    final text = await request.readAsString();
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw const SignalingError(
        SignalingErrorCode.invalidRequest,
        'Request body must be a JSON object.',
      );
    }
    return decoded.cast<String, Object?>();
  } on SignalingError {
    rethrow;
  } catch (_) {
    throw const SignalingError(
      SignalingErrorCode.invalidRequest,
      'Invalid JSON body.',
    );
  }
}
