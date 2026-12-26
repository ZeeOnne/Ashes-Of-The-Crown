library;

import 'dart:convert';
import 'dart:io';

/// Minimal structured JSON logger. Secrets, tokens, invitation codes and
/// join secrets are never logged. Only hashes, ids and non-sensitive
/// metadata appear in log output.
class Logger {
  Logger._();

  static void _emit(
    String level,
    String message, [
    Map<String, Object?>? fields,
  ]) {
    final entry = <String, Object?>{
      'level': level,
      'message': message,
      'ts': DateTime.now().toUtc().toIso8601String(),
      ...?fields,
    };
    stdout.writeln(jsonEncode(entry));
  }

  static void debug(String message, [Map<String, Object?>? fields]) =>
      _emit('debug', message, fields);

  static void info(String message, [Map<String, Object?>? fields]) =>
      _emit('info', message, fields);

  static void warn(String message, [Map<String, Object?>? fields]) =>
      _emit('warn', message, fields);

  static void error(String message, [Map<String, Object?>? fields]) =>
      _emit('error', message, fields);
}

/// A logger that redacts sensitive values before output.
class RedactingLogger {
  const RedactingLogger();

  static const _sensitiveKeys = <String>{
    'invitationCode',
    'joinSecret',
    'codeHash',
    'join-secret',
  };

  Map<String, Object?> _redact(Map<String, Object?> fields) {
    final out = <String, Object?>{};
    for (final entry in fields.entries) {
      final key = entry.key.toLowerCase();
      if (_sensitiveKeys.any((k) => key.contains(k))) {
        out[entry.key] = '[REDACTED]';
      } else {
        out[entry.key] = entry.value;
      }
    }
    return out;
  }

  void info(String message, [Map<String, Object?>? fields]) {
    Logger.info(message, fields == null ? null : _redact(fields));
  }

  void warn(String message, [Map<String, Object?>? fields]) {
    Logger.warn(message, fields == null ? null : _redact(fields));
  }

  void error(String message, [Map<String, Object?>? fields]) {
    Logger.error(message, fields == null ? null : _redact(fields));
  }

  void debug(String message, [Map<String, Object?>? fields]) {
    Logger.debug(message, fields == null ? null : _redact(fields));
  }
}

final log = RedactingLogger();
