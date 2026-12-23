import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the shader list belongs to the Flutter version in use', () {
    final seed =
        jsonDecode(File('web/shader-seed.json').readAsStringSync())
            as Map<String, dynamic>;
    // An empty list switches the warm-up off and fits every version.
    if ((seed['programs'] as List).isEmpty) return;
    final root = Platform.environment['FLUTTER_ROOT'];
    expect(root, isNotNull, reason: 'flutter test sets FLUTTER_ROOT');
    final engine = File('$root/bin/cache/engine.stamp').readAsStringSync();
    expect(
      seed['engine'],
      engine.trim(),
      reason:
          'CanvasKit writes other shaders after a Flutter update: record the '
          'list again (docs/shader-warmup.md).',
    );
  });
}
