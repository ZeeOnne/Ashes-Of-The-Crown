import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the dependency rules documented in README.md and the per-layer
/// README files. These tests read the sources directly, so they also cover
/// layers that do not contain any code yet.
void main() {
  const packagePrefix = 'package:ashes_of_the_crown/';
  const layers = [
    'core',
    'game_engine',
    'features',
    'presentation',
    'infrastructure',
    'shared',
  ];

  final dartFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'))
      .toList();

  String relativePath(File file) =>
      file.path.replaceAll(r'\', '/').replaceFirst(RegExp('^lib/'), '');

  String layerOf(File file) => relativePath(file).split('/').first;

  /// Resolves an import/export URI to a path relative to `lib/`, or returns
  /// the raw URI when it points outside the package.
  String resolveTarget(File file, String uri) {
    if (uri.startsWith(packagePrefix)) {
      return uri.substring(packagePrefix.length);
    }
    if (uri.contains(':')) return uri;

    final segments = [
      ...relativePath(file).split('/')..removeLast(),
      ...uri.split('/'),
    ];
    final resolved = <String>[];
    for (final segment in segments) {
      if (segment.isEmpty || segment == '.') continue;
      if (segment == '..') {
        if (resolved.isNotEmpty) resolved.removeLast();
      } else {
        resolved.add(segment);
      }
    }
    return resolved.join('/');
  }

  List<String> directivesOf(File file) {
    final source = file.readAsStringSync();
    final pattern = RegExp(
      r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
      multiLine: true,
    );
    return pattern.allMatches(source).map((match) => match.group(1)!).toList();
  }

  List<File> filesIn(String layer) =>
      dartFiles.where((file) => layerOf(file) == layer).toList();

  void expectNoForbiddenTargets(
    String layer,
    List<String> forbiddenPrefixes, {
    bool requireSources = false,
  }) {
    final files = filesIn(layer);
    if (requireSources) {
      expect(
        files,
        isNotEmpty,
        reason: 'lib/$layer/ is expected to contain Dart sources.',
      );
    }

    for (final file in files) {
      for (final uri in directivesOf(file)) {
        final target = resolveTarget(file, uri);
        final isForbidden = forbiddenPrefixes.any(target.startsWith);
        expect(
          isForbidden,
          isFalse,
          reason:
              '${relativePath(file)} must not depend on "$target" '
              '(forbidden layer for $layer).',
        );
      }
    }
  }

  test('all six architectural layers exist under lib/', () {
    for (final layer in layers) {
      expect(
        Directory('lib/$layer').existsSync(),
        isTrue,
        reason: 'lib/$layer/ must exist.',
      );
    }
    for (final layer in ['core', 'game_engine', 'features', 'presentation']) {
      expect(filesIn(layer), isNotEmpty, reason: 'lib/$layer/ needs code.');
    }
  });

  test('game_engine is pure Dart and independent of every other layer', () {
    final files = filesIn('game_engine');
    expect(files, isNotEmpty);

    const forbiddenSdkPrefixes = [
      'dart:ui',
      'dart:io',
      'dart:html',
      'dart:js',
      'dart:ffi',
    ];

    for (final file in files) {
      for (final uri in directivesOf(file)) {
        if (uri.startsWith('dart:')) {
          for (final forbidden in forbiddenSdkPrefixes) {
            expect(
              uri,
              isNot(startsWith(forbidden)),
              reason:
                  '${relativePath(file)} must not depend on "$uri"; '
                  'the engine may only use platform-independent Dart SDK '
                  'libraries.',
            );
          }
          continue;
        }

        // Relative imports and package imports are allowed only when they
        // resolve to another file inside game_engine itself.
        final target = resolveTarget(file, uri);
        expect(
          target.startsWith('game_engine/'),
          isTrue,
          reason:
              '${relativePath(file)} must not depend on "$uri" (resolved to '
              '"$target"); the engine may only import Dart SDK libraries or '
              'its own files.',
        );
      }
    }
  });

  test('shared is pure Dart and depends on no other layer', () {
    for (final file in filesIn('shared')) {
      for (final uri in directivesOf(file)) {
        expect(
          uri.startsWith('dart:'),
          isTrue,
          reason: 'shared must be pure Dart (${relativePath(file)} -> $uri).',
        );
        expect(
          uri,
          isNot(startsWith('dart:ui')),
          reason: '${relativePath(file)} must not use dart:ui.',
        );
      }
    }
  });

  test('core does not depend on higher layers', () {
    expectNoForbiddenTargets('core', [
      'features/',
      'presentation/',
      'infrastructure/',
      'game_engine/',
      'app/',
    ], requireSources: true);
  });

  test('presentation stays independent of features and infrastructure', () {
    expectNoForbiddenTargets('presentation', [
      'features/',
      'infrastructure/',
      'app/',
    ], requireSources: true);
  });

  test('features never reach into infrastructure directly', () {
    expectNoForbiddenTargets('features', [
      'infrastructure/',
      'app/',
    ], requireSources: true);
  });

  test('infrastructure contains no UI or feature code', () {
    expectNoForbiddenTargets('infrastructure', [
      'features/',
      'presentation/',
      'app/',
    ]);
  });
}
