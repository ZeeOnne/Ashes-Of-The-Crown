library;

/// Machine-readable reasons a signaling operation can fail.
enum SignalingErrorCode {
  invalidRequest,
  sessionNotFound,
  sessionExpired,
  sessionClosed,
  sessionAlreadyExists,
  lobbyFull,
  invalidInvitationCode,
  invitationExpired,
  invitationClosed,
  grantNotFound,
  grantExpired,
  grantAlreadyClaimed,
  rateLimited,
  unauthorized,
  internalError,
}

/// Structured error for signaling operations. Never includes secrets.
class SignalingError implements Exception {
  const SignalingError(this.code, this.message);

  final SignalingErrorCode code;
  final String message;

  @override
  String toString() => 'SignalingError(${code.name}): $message';

  Map<String, Object?> toJson() => <String, Object?>{
    'error': code.name,
    'message': message,
  };
}

/// Outcome of a signaling operation carrying a typed value.
class SignalingOperationResult<T> {
  const SignalingOperationResult.accepted(this.value, [String message = ''])
    : accepted = true,
      _message = message,
      error = null;

  const SignalingOperationResult.rejected(SignalingError this.error)
    : accepted = false,
      value = null,
      _message = '';

  final bool accepted;
  final T? value;
  final String _message;
  final SignalingError? error;

  String get message => _message.isNotEmpty ? _message : (error?.message ?? '');

  Map<String, Object?> toJson() => <String, Object?>{
    'accepted': accepted,
    if (value != null) 'value': value,
    if (error != null) 'error': error!.toJson(),
  };
}

/// HTTP status code for a given [SignalingErrorCode].
int statusCodeFor(SignalingErrorCode code) {
  switch (code) {
    case SignalingErrorCode.invalidRequest:
    case SignalingErrorCode.invalidInvitationCode:
      return 400;
    case SignalingErrorCode.rateLimited:
      return 429;
    case SignalingErrorCode.unauthorized:
      return 401;
    case SignalingErrorCode.sessionNotFound:
    case SignalingErrorCode.sessionExpired:
    case SignalingErrorCode.invitationExpired:
    case SignalingErrorCode.grantNotFound:
    case SignalingErrorCode.grantExpired:
      return 404;
    case SignalingErrorCode.sessionClosed:
    case SignalingErrorCode.invitationClosed:
      return 409;
    case SignalingErrorCode.sessionAlreadyExists:
      return 409;
    case SignalingErrorCode.lobbyFull:
      return 409;
    case SignalingErrorCode.grantAlreadyClaimed:
      return 409;
    case SignalingErrorCode.internalError:
      return 500;
  }
}
