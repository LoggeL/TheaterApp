import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// The faces of the app's text, in which every character has to exist: on
/// the web one that is missing loads a further font, and the page stutters.
const _roboto = [
  'assets/fonts/roboto/Roboto-Regular.ttf',
  'assets/fonts/roboto/Roboto-Medium.ttf',
  'assets/fonts/roboto/Roboto-Bold.ttf',
  'assets/fonts/roboto/Roboto-Black.ttf',
  'assets/fonts/roboto/Roboto-Italic.ttf',
];

/// Files whose texts are set in fonts of their own.
const _otherFonts = {
  // The PDF embeds DejaVu.
  'lib/features/forms/data/form_pdf_exporter.dart': [
    'assets/fonts/DejaVuSans.ttf',
    'assets/fonts/DejaVuSans-Bold.ttf',
  ],
};

/// Characters that may still be missing, by file, each with its reason.
const _known = {
  // An arrow in the result lines, which crate_opening.dart splits there.
  'lib/features/games/data/wardrobe_api.dart': {0x2192},
  'lib/features/games/ui/crate_opening.dart': {0x2192},
  // Never shown: the search takes them for the same as a plainer sign.
  'lib/features/script_editor/domain/story/story_search.dart': {
    0x0308, 0x1e9e, 0x200c, 0x200d, 0x2012, 0x201f, 0x202f, 0x2060, //
  },
  // Never shown: line breaks and signs a file must not have, looked for to
  // take them out.
  'lib/features/script_editor/domain/export/script_export.dart': {
    0x200f, 0x2028, 0x2029, 0xfffe, 0xffff, //
  },
  'lib/features/script_editor/domain/export/exported_text.dart': {
    0x2028, 0x2029, //
  },
  'lib/features/script_editor/domain/export/export_docx.dart': {
    0xfffe, 0xffff, //
  },
  // Never shown: a cell that begins with one of these could be a formula.
  'lib/features/scripts/data/cue_table.dart': {
    0xff0b, 0xff0d, 0xff1d, 0xff20, //
  },
};

void main() {
  test('every text in lib/ uses characters of the fonts the app brings', () {
    final fonts = <String, Set<int>>{};
    Set<int> font(String path) => fonts[path] ??= _characters(path);

    final missing = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      final source = file.readAsStringSync();
      final faces = [for (final f in _otherFonts[path] ?? _roboto) font(f)];
      for (final (offset, character) in _textCharacters(source)) {
        // Control characters are never drawn.
        if (character < 0x20 || character >= 0x7f && character < 0xa0) continue;
        if (_known[path]?.contains(character) ?? false) continue;
        if (faces.every((face) => face.contains(character))) continue;
        final line = '\n'.allMatches(source.substring(0, offset)).length + 1;
        missing.add(
          '$path:$line: ${String.fromCharCode(character)} '
          '(U+${character.toRadixString(16).toUpperCase().padLeft(4, '0')})',
        );
      }
    }
    expect(
      missing,
      isEmpty,
      reason: 'Use an icon with a semantic label or a word instead.',
    );
  });

  test('the check sees strings and escapes, not comments', () {
    const source = r'''
// Comment ✓
/* Block ○ */
final a = 'https://x.example/ → ${b ? 'inner ●' : "\u2713"} end'; // ✉
final c = r'raw ⋯ \u2714';
''';
    expect(
      [
        for (final (_, character) in _textCharacters(source))
          if (character > 0x7f) String.fromCharCode(character),
      ],
      ['→', '●', '✓', '⋯'],
    );
    final regular = _characters(_roboto.first);
    expect(regular, containsAll('aÄß€–„“…·›'.runes));
    expect(regular, isNot(contains(0x2713)));
  });
}

/// The characters of all string literals in [source] with their offsets.
Iterable<(int, int)> _textCharacters(String source) sync* {
  final quote = RegExp('(\'\'\'|"""|\'|")');
  final escape = RegExp(r'\\u(?:([0-9a-fA-F]{4})|\{([0-9a-fA-F]+)\})');
  final word = RegExp(r'\w');
  // Interpolations nest: code within a string within code. Code counts its
  // open braces, a string knows its quote and whether it is raw.
  final modes = <({String? quote, bool raw, int braces})>[
    (quote: null, raw: false, braces: 0),
  ];
  var i = 0;
  while (i < source.length) {
    final mode = modes.last;
    if (mode.quote == null) {
      if (source.startsWith('//', i)) {
        final end = source.indexOf('\n', i);
        i = end < 0 ? source.length : end;
        continue;
      }
      if (source.startsWith('/*', i)) {
        final end = source.indexOf('*/', i);
        i = end < 0 ? source.length : end + 2;
        continue;
      }
      final open = quote.matchAsPrefix(source, i);
      if (open != null) {
        final raw =
            i > 0 &&
            source[i - 1] == 'r' &&
            (i < 2 || !word.hasMatch(source[i - 2]));
        modes.add((quote: open[1], raw: raw, braces: 0));
        i = open.end;
        continue;
      }
      if (source[i] == '}' && mode.braces == 0 && modes.length > 1) {
        modes.removeLast();
      } else if (source[i] == '{' || source[i] == '}') {
        modes.last = (
          quote: null,
          raw: false,
          braces: mode.braces + (source[i] == '{' ? 1 : -1),
        );
      }
      i++;
      continue;
    }
    if (source.startsWith(mode.quote!, i)) {
      modes.removeLast();
      i += mode.quote!.length;
    } else if (!mode.raw && source.startsWith(r'${', i)) {
      modes.add((quote: null, raw: false, braces: 0));
      i += 2;
    } else if (!mode.raw && source[i] == r'\') {
      final code = escape.matchAsPrefix(source, i);
      if (code != null) yield (i, int.parse(code[1] ?? code[2]!, radix: 16));
      i = code?.end ?? i + 2;
    } else {
      final character = String.fromCharCodes(
        source.codeUnits.sublist(i, (i + 2).clamp(0, source.length)),
      ).runes.first;
      yield (i, character);
      i += character > 0xffff ? 2 : 1;
    }
  }
}

/// The characters a TrueType font has a glyph for, from its `cmap` table.
Set<int> _characters(String path) {
  final data = ByteData.sublistView(File(path).readAsBytesSync());
  int u16(int at) => data.getUint16(at);
  int u32(int at) => data.getUint32(at);

  late int cmap;
  for (var i = 0; i < u16(4); i++) {
    final entry = 12 + i * 16;
    if (u32(entry) == 0x636d6170) cmap = u32(entry + 8);
  }
  final characters = <int>{};
  for (var i = 0; i < u16(cmap + 2); i++) {
    final table = cmap + u32(cmap + 8 + i * 8);
    switch (u16(table)) {
      case 4:
        final segments = u16(table + 6) ~/ 2;
        final ends = table + 14;
        final starts = ends + segments * 2 + 2;
        final deltas = starts + segments * 2;
        final offsets = deltas + segments * 2;
        for (var s = 0; s < segments; s++) {
          final start = u16(starts + s * 2);
          final offset = u16(offsets + s * 2);
          for (var c = start; c <= u16(ends + s * 2) && c < 0xffff; c++) {
            final glyph = offset == 0
                ? (c + u16(deltas + s * 2)) & 0xffff
                : u16(offsets + s * 2 + offset + (c - start) * 2);
            if (glyph != 0) characters.add(c);
          }
        }
      case 12:
        for (var g = 0; g < u32(table + 12); g++) {
          final group = table + 16 + g * 12;
          for (var c = u32(group); c <= u32(group + 4); c++) {
            characters.add(c);
          }
        }
    }
  }
  return characters;
}
