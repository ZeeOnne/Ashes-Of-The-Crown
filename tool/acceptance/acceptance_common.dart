import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Parses `--key=value` / `--flag` arguments.
Map<String, String> parseArgs(List<String> args) {
  final out = <String, String>{};
  for (final arg in args) {
    if (!arg.startsWith('--')) continue;
    final body = arg.substring(2);
    final eq = body.indexOf('=');
    if (eq == -1) {
      out[body] = 'true';
    } else {
      out[body.substring(0, eq)] = body.substring(eq + 1);
    }
  }
  return out;
}

void emit(Map<String, Object?> event) {
  stdout.writeln(jsonEncode(event));
}

String stamp() => DateTime.now().toUtc().toIso8601String();

Future<String> nextLine(
  LineSplitter splitter,
  StreamIterator<String> it,
) async {
  if (await it.moveNext()) return it.current;
  return '';
}

/// Runs [handler] for each line on stdin.
Future<void> readCommands(Future<void> Function(String line) handler) async {
  final it = StreamIterator<String>(
    stdin.transform(utf8.decoder).transform(const LineSplitter()),
  );
  while (await it.moveNext()) {
    final line = it.current.trim();
    if (line.isEmpty) continue;
    try {
      await handler(line);
    } catch (error, stack) {
      emit(<String, Object?>{
        'event': 'command_error',
        'command': line,
        'error': error.toString(),
        'stack': stack.toString().split('\n').take(6).toList(),
      });
    }
  }
}

bool envFlag(String name) =>
    (Platform.environment[name] ?? '').toLowerCase() == 'true';
