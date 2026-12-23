import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Older names and the one that is used in the app now.
final _names = <RegExp, String>{
  RegExp(r'\bSkript(?!-Browser)'): 'Drehbuch',
  RegExp(r'\bSlots?\b'): 'Zeitfenster',
  RegExp(r'\bAdministrat'): 'Admin',
  RegExp(r'\bNicht aktiv\b'): 'Inaktiv',
  RegExp(r'im Reiter (?!„)'): 'der Reiter mit seinem Namen',
};

/// A text between quotes.
final _text = RegExp(r"'((?:[^'\\]|\\.)*)'");

void main() {
  test('each thing has one name in the app', () {
    final found = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File ||
          !file.path.endsWith('.dart') ||
          // What was new in older versions keeps its words.
          file.path.contains('changelog')) {
        continue;
      }
      for (final (i, line) in file.readAsLinesSync().indexed) {
        if (line.trimLeft().startsWith(RegExp('//|import |export |part '))) {
          continue;
        }
        for (final match in _text.allMatches(line)) {
          for (final MapEntry(:key, :value) in _names.entries) {
            if (key.hasMatch(match.group(1)!)) {
              found.add('${file.path}:${i + 1} „${match.group(1)}“: $value');
            }
          }
        }
      }
    }
    expect(found, isEmpty);
  });
}
