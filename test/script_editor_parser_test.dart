import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_parser.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';

/// 'art ROLLE+ROLLE: text' for each line, '#nummer titel' before each scene.
List<String> outline(ParsedScript parsed) {
  final result = <String>[];
  void lines(String scene) {
    for (final b in parsed.blocks.where((b) => b.sceneId == scene)) {
      final who = b.roles.isEmpty ? '' : ' ${b.roles.join('+')}';
      result.add('${b.kind.name}$who: ${b.text}');
    }
  }

  lines('');
  for (final scene in parsed.scenes) {
    result.add('#${scene.number} ${scene.title}'.trim());
    lines(scene.id);
  }
  return result;
}

const _expected = [
  '#1 Im Leuchtturm',
  'direction: Nebel. Eine Glocke schlägt.',
  'dialogue PETER: Hörst du das? Da draußen ist jemand.',
  'dialogue LISA: Das ist nur der Wind, der wie jeden Abend um den Turm '
      'geht und an den Läden rüttelt.',
  'dialogue PETER: (leise) Der Wind klopft nicht.',
  '#2 Am Steg',
  'dialogue FRAU KRABBE: Guten Abend!',
  'dialogue PETER+LISA: Guten Abend.',
];

void main() {
  test('Name mit Doppelpunkt, Klammern für die Regie', () {
    final parsed = parseScript('''
1. Szene: Im Leuchtturm

(Nebel. Eine Glocke schlägt.)
PETER: Hörst du das? Da draußen ist jemand.
LISA: Das ist nur der Wind, der wie jeden Abend um den Turm geht und an den Läden rüttelt.
PETER (leise): Der Wind klopft nicht.

2. Szene: Am Steg

FRAU KRABBE: Guten Abend!
PETER und LISA: Guten Abend.
''');
    expect(outline(parsed), _expected);
    expect(parsed.roles, ['PETER', 'LISA', 'FRAU KRABBE']);
    expect(parsed.unclear, isEmpty);
  });

  test('Name in eigener Zeile, umbrochen wie aus einem PDF', () {
    final parsed = parseScript('''
Szene 1 – Im Leuchtturm

(Nebel. Eine Glocke schlägt.)

PETER
Hörst du das? Da draußen ist
jemand.

LISA
Das ist nur der Wind, der wie jeden
Abend um den Turm geht und an den Lä-
den rüttelt.

- 7 -

PETER
(leise) Der Wind klopft nicht.

Szene 2 – Am Steg

FRAU KRABBE
Guten Abend!

PETER UND LISA
Guten Abend.
''');
    // What may be a page number is kept, but pointed out; so is a name that
    // stands above a speech only once.
    expect(outline(parsed), [
      ..._expected.take(4),
      'direction: - 7 -',
      ..._expected.skip(4),
    ]);
    expect(
      [for (final i in parsed.unclear) parsed.blocks[i].text],
      ['- 7 -', 'Guten Abend!'],
    );
  });

  test('Aus einer Mail: Namen klein, kein Szenentitel', () {
    final parsed = parseScript('''
Peter: Hast du die Karte?
Lisa: Welche Karte?
Peter: Na, die vom Schatz.
Lisa: Die liegt im Boot.
''');
    expect(outline(parsed), [
      'dialogue PETER: Hast du die Karte?',
      'dialogue LISA: Welche Karte?',
      'dialogue PETER: Na, die vom Schatz.',
      'dialogue LISA: Die liegt im Boot.',
    ]);
    expect(parsed.scenes, isEmpty);
  });

  test('Licht, Ton und Technik werden Cues', () {
    final parsed = parseScript('''
LICHT: Blau, langsam heller
TON: Möwen
PETER: Endlich Morgen.
TECHNIK: Vorhang auf
''');
    expect(outline(parsed), [
      'lighting: Blau, langsam heller',
      'audio: Möwen',
      'dialogue PETER: Endlich Morgen.',
      'technical: Vorhang auf',
    ]);
    expect(parsed.roles, ['PETER']);
  });

  test('Bekannte Rollen gelten nicht als neu, wie auch immer geschrieben', () {
    final parsed = parseScript(
      'Lisa: Ahoi!\nJonas: Ahoi!',
      roles: const [SourceRole(id: 'l', name: 'LISA')],
    );
    expect(parsed.roles, ['JONAS']);
    expect(parsed.blocks.first.roles, ['LISA']);
  });

  test('Die Personenliste gibt Rollen, aber keinen Text', () {
    final parsed = parseScript('''
Personen:
PETER – Max Muster
LISA – Eva Beispiel

Szene 1

PETER: Los geht es.
LISA: Na endlich.
''');
    expect(outline(parsed), [
      '#1',
      'dialogue PETER: Los geht es.',
      'dialogue LISA: Na endlich.',
    ]);
    expect(
      {for (final r in parsed.cast) r.name: r.actor},
      {'PETER': 'Max Muster', 'LISA': 'Eva Beispiel'},
    );
  });

  for (final (name, separator) in [
    ('Tabelle aus der Zwischenablage', '\t'),
    ('CSV', ','),
    ('CSV mit Semikolon', ';'),
  ]) {
    test(name, () {
      String row(List<String> cells) => [
        for (final cell in cells)
          cell.contains(RegExp('[,;"\n]'))
              ? '"${cell.replaceAll('"', '""')}"'
              : cell,
      ].join(separator);
      final parsed = parseScript(
        [
          row(['Szene', 'Kategorie', 'Rolle', 'Mikrofon', 'Text/Anweisung']),
          row(['1', 'Szenenbeginn', '', '', 'Im Leuchtturm']),
          row(['1', 'Anweisung', '', '', 'Nebel, dicht']),
          row([
            '1',
            'Schauspieler',
            'PETER',
            '3',
            'Er rief: "Land!"\nNiemand.',
          ]),
          row(['1', 'Licht', '', '', 'Dunkel']),
          row(['2', 'Schauspieler', 'LISA', '', 'Ich; wer sonst?']),
        ].join('\n'),
      );
      expect(outline(parsed), [
        '#1 Im Leuchtturm',
        'direction: Nebel, dicht',
        'dialogue PETER: Er rief: "Land!"\nNiemand.',
        'lighting: Dunkel',
        '#2',
        'dialogue LISA: Ich; wer sonst?',
      ]);
      expect(parsed.unclear, isEmpty);
    });
  }

  test('Was geraten ist, wird genannt', () {
    final parsed = parseScript('''
PETER: Da kommt jemand.
Die Tür geht auf und niemand steht davor.
LISA: Wer war das?
''');
    // Every guess points at a line there is.
    expect(parsed.blocks, isNotEmpty);
    expect(parsed.unclear, isNotEmpty);
    for (final index in parsed.unclear) {
      expect(index, inInclusiveRange(0, parsed.blocks.length - 1));
    }
  });

  test('Ein Satz mit Doppelpunkt ist keine Rolle', () {
    final parsed = parseScript('''
PETER: Ich sage dir eines: Das Meer vergisst nichts.
LISA: Und ich sage: Doch.
''');
    expect(outline(parsed), [
      'dialogue PETER: Ich sage dir eines: Das Meer vergisst nichts.',
      'dialogue LISA: Und ich sage: Doch.',
    ]);
  });

  test('Nichts, Leeres und Unfug werfen nicht', () {
    for (final text in [
      '',
      '\n\n  \n',
      ':',
      '()',
      '((',
      '\t\t\n\t',
      '"',
      '1',
    ]) {
      expect(() => parseScript(text), returnsNormally, reason: '"$text"');
    }
    expect(parseScript('   \n ').blocks, isEmpty);
    final long = 'PETER: ${'Welle ' * 20000}\n' * 3;
    expect(parseScript(long).blocks, hasLength(3));
  });

  test('Kein Wort geht verloren', () {
    const text = '''
Szene 3: Der Sturm
PETER: Festhalten!
Der Mast knickt um
LISA
Ich halte ja schon,
aber womit denn?
(Donner)
Alle ab.
''';
    final parsed = parseScript(text);
    final got = [
      for (final s in parsed.scenes) s.title,
      for (final b in parsed.blocks) ...[...b.roles, b.text],
    ].join(' ').toLowerCase();
    for (final word in RegExp(r'\p{L}+', unicode: true).allMatches(text)) {
      if (word[0] == 'Szene') continue;
      expect(got, contains(word[0]!.toLowerCase()));
    }
  });
}
