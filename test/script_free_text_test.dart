import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/export/exported_text.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';

import 'script_editor_session_fixture.dart';

const nobody = ScriptSource(productionId: 'neu');

/// 'IDA: Text', '(Text)', and '?' before what is worth a look.
String shown(StructuredLine line) =>
    '${line.unclear ? '?' : ''}'
    '${line.kind == BlockKind.direction ? '(${line.text})' : '${line.role}: ${line.text}'}';

List<String> read(String text, [ScriptSource? source]) {
  final plan = planLocally(text, source ?? teaPlay());
  expect(sameWords(text, plan), isTrue, reason: text);
  return [...plan.lines.map(shown)];
}

/// As Codex answers.
StructuredLine says(String? role, String text) => StructuredLine(
  kind: role == null ? BlockKind.direction : BlockKind.dialogue,
  role: role,
  text: text,
);

void main() {
  group('Der freie Text einer Szene', () {
    test('schreibt die Zeilen, wie man sie auf eine Seite schreibt', () {
      final play = teaPlay();
      expect(
        freeTextOf(play, 's1'),
        '(Ida deckt den Tisch.)\n\n'
        'IDA: Der Tee ist kalt.\n\n'
        'OTTO: Dann trink ihn schnell.\n\n'
        'IDA: Kalter Tee wird nicht wärmer.',
      );
      expect(freeTextOf(play, 's3'), '');
      final plan = planLocally(freeTextOf(play, 's1'), play);
      expect(plan.sure, isTrue);
      expect(plan.newRoles, isEmpty);
    });

    test('lässt Einsätze, Mikrofone und leere Zeilen weg', () {
      final play = ScriptSource(
        productionId: 'tee',
        roles: teaPlay().roles,
        scenes: teaPlay().scenes,
        blocks: [
          line('a', 's1', 'Zu zweit.\nUnd weiter.', ['ida', 'otto']),
          const SourceBlock(
            id: 'l',
            sceneId: 's1',
            kind: BlockKind.lighting,
            text: 'Blau',
          ),
          line('n', 's1', ' ', ['ida']),
          const SourceBlock(
            id: 'o',
            sceneId: 's1',
            kind: BlockKind.dialogue,
            text: 'Wer spricht?',
          ),
          line('r', 's1', '(leise) Sie geht. (ab)'),
        ],
      );
      expect(
        freeTextOf(play, 's1'),
        'IDA & OTTO: Zu zweit.\n${ExportWords.goesOn}Und weiter.\n\n'
        '${ExportWords.nobody}: Wer spricht?\n\n'
        '((leise) Sie geht. (ab))',
      );
      final lines = planLocally(freeTextOf(play, 's1'), play).lines;
      expect(lines.map((l) => l.text), [
        'Zu zweit.\nUnd weiter.',
        'Wer spricht?',
        '(leise) Sie geht. (ab)',
      ]);
      expect(lines.map((l) => l.role), ['IDA & OTTO', null, null]);
      expect(lines.map((l) => l.kind), [
        BlockKind.dialogue,
        BlockKind.dialogue,
        BlockKind.direction,
      ]);
    });

    test('nur Leerraum ist kein freier Text', () {
      expect(
        isFree(const SourceScene(id: 's', number: '1', draft: ' \n ')),
        isFalse,
      );
      expect(
        isFree(const SourceScene(id: 's', number: '1', draft: ' a')),
        isTrue,
      );
    });

    test('erste Worte', () {
      expect(
        firstWords('\n\n  Ida kommt.\nSie setzt sich.'),
        'Ida kommt. Sie setzt sich.',
      );
      expect(firstWords(''), '');
      expect(
        firstWords('Nebel. Ein Steg, der ins Nichts führt. Irgendwo ein Mast.'),
        'Nebel. Ein Steg, der ins Nichts führt…',
      );
      expect(
        firstWords('................ ..........', most: 20),
        endsWith('…'),
      );
      expect(
        firstWords('Wort ' * 20000, most: 20).length,
        lessThanOrEqualTo(21),
      );
    });
  });

  group('Auf dem Gerät', () {
    test('Namen mit Doppelpunkt, darüber, und Klammern', () {
      expect(
        read(
          'IDA: Komm rein.\n'
          'Otto: Gleich.\n'
          '\n'
          '(Er zieht die Schuhe aus.)\n'
          '\n'
          'IDA\n'
          'Lass sie an.\n'
          '\n'
          'OTTO (leise): Danke.\n'
          'IDA\n'
          '(lacht)\n'
          'Bitte.',
        ),
        [
          'IDA: Komm rein.',
          'OTTO: Gleich.',
          '(Er zieht die Schuhe aus.)',
          'IDA: Lass sie an.',
          'OTTO: (leise) Danke.',
          'IDA: (lacht)\nBitte.',
        ],
      );
    });

    test('was nicht sicher ist, bleibt mit allen Worten eine Regie', () {
      expect(
        read(
          'Ida kommt herein und setzt sich.\n'
          'Ergebnis: alles bleibt, wie es war.\n'
          'WICHTIG: Hier fehlt noch ein Lied.\n'
          'Otto - müde.',
        ),
        [
          '?(Ida kommt herein und setzt sich.)',
          '?(Ergebnis: alles bleibt, wie es war.)',
          '?(WICHTIG: Hier fehlt noch ein Lied.)',
          '?(Otto - müde.)',
        ],
      );
    });

    test('ein neuer Name in Großbuchstaben mit Doppelpunkt ist einer', () {
      const text = 'KLARA: Hallo.\nIDA: Wer bist du?';
      final plan = planLocally(text, teaPlay());
      expect(plan.lines.map(shown), ['KLARA: Hallo.', 'IDA: Wer bist du?']);
      expect(plan.newRoles, ['KLARA']);
      expect(plan.sure, isTrue);
    });

    test('Überschriften, Seitenzahlen und Listen bleiben Text', () {
      expect(read('2. Szene: Im Garten\n\n- 12 -\n\nPersonen:'), [
        '?(2. Szene: Im Garten)',
        '?(- 12 -)',
        '?(Personen:)',
      ]);
    });

    test('kleine Worte allein sind niemand', () {
      expect(read('und: nein\n\nvon – sagt: Otto.'), [
        '?(und: nein)',
        '?(von – sagt: Otto.)',
      ]);
    });

    test('nichts wird an den Worten geändert', () {
      final plan = planLocally(
        'IDA: Das ist **wichtig**  und *schön*.',
        teaPlay(),
      );
      expect(plan.lines.single.text, 'Das ist **wichtig**  und *schön*.');
    });

    test('Sprecher und Regie tauschen geht ohne Verlust hin und zurück', () {
      final guess = planLocally(
        'Ergebnis: alles bleibt.',
        teaPlay(),
      ).lines.single;
      final speech = guess.copyWith(kind: BlockKind.dialogue);
      expect((speech.role, speech.text), ('ERGEBNIS', 'alles bleibt.'));
      expect(speech.copyWith(kind: BlockKind.direction).text, guess.text);
      final line = planLocally('IDA: Still.', teaPlay()).lines.single;
      final aside = line.copyWith(kind: BlockKind.direction);
      expect((aside.role, aside.text), (null, 'IDA: Still.'));
      expect(aside.copyWith(kind: BlockKind.dialogue).text, 'Still.');
      expect(line.copyWith(unclear: true).unclear, isTrue);
      expect(line.copyWith(role: 'OTTO').unclear, isFalse);
    });
  });

  group('Dieselben Worte', () {
    const text = 'IDA: Komm rein.\n\n(Otto kommt.)\nREGIE: Es ist still.';
    bool same(List<StructuredLine> lines) =>
        sameWords(text, StructurePlan(lines: lines));
    final right = [
      says('IDA', 'Komm rein.'),
      says(null, 'Otto kommt.'),
      says(null, 'Es ist still.'),
    ];

    test('ein Punkt hinter der Klammer schließt sie nur', () {
      for (final text in ['(Er geht ab).', 'IDA: Ja.\n[Sie\nauch].']) {
        final plan = planLocally(text, teaPlay());
        expect(sameWords(text, plan), isTrue, reason: text);
        expect(plan.lines.last.text, isNot(endsWith('.')));
      }
    });

    test('nur Namen und Zeichen drumherum dürfen fehlen', () {
      expect(same(right), isTrue);
      expect(same([says(null, 'IDA: Komm rein.'), ...right.skip(1)]), isTrue);
      expect(same([says('GAST', 'IDA: Komm rein.'), ...right.skip(1)]), isTrue);
    });

    test('der Name eines anderen ist ein Wort', () {
      for (final role in ['GAST', 'OTTO', 'IDA & OTTO', null]) {
        final line = StructuredLine(
          kind: BlockKind.dialogue,
          role: role,
          text: 'Komm rein.',
        );
        expect(same([line, ...right.skip(1)]), isFalse, reason: '$role');
      }
      for (final (before, role) in [
        ('Emmi – ', 'ANNA'),
        ('IAD: ', 'IDA'),
        ('Ida! ', 'IDA'),
        ('Ida, ', 'IDA'),
        ('Ida und Otto: ', 'IDA'),
        ('Ida: ', 'IDA & OTTO'),
        ('Die Ida von nebenan: ', 'IDA'),
        ('REGIE: ', 'IDA'),
      ]) {
        expect(
          sameWords(
            '${before}komm.',
            StructurePlan(lines: [says(role, 'komm.')]),
          ),
          isFalse,
          reason: '$before → $role',
        );
      }
    });

    test('fehlende, neue, geänderte und vertauschte Worte fallen auf', () {
      expect(same(right.sublist(0, 2)), isFalse);
      expect(same(right.sublist(1)), isFalse);
      expect(same([...right, says('IDA', 'Ja.')]), isFalse);
      expect(same([says('IDA', 'Komm herein.'), ...right.skip(1)]), isFalse);
      expect(same([says('IDA', 'Komm rein'), ...right.skip(1)]), isFalse);
      expect(same([right[1], right[0], right[2]]), isFalse);
      expect(
        same([right[0], says('OTTO', 'kommt.'), right[2]]),
        isFalse,
        reason: '„Otto“ gehört zum Satz',
      );
      expect(
        sameWords(
          'IDA (leise): Komm.',
          StructurePlan(lines: [says('IDA', 'Komm.')]),
        ),
        isFalse,
      );
    });

    test('so kann ein Name davor stehen', () {
      for (final before in [
        'IDA: ',
        'Ida – ',
        'IDA\n',
        'Ida\n\n',
        'IDA ',
        'IDA. ',
        'I.: ',
        'Ida\t',
        '**IDA:** ',
        '• IDA: ',
        'Die Ida: ',
      ]) {
        expect(
          sameWords(
            '${before}Komm.',
            StructurePlan(lines: [says('IDA', 'Komm.')]),
          ),
          isTrue,
          reason: before,
        );
      }
      for (final (before, role) in [
        ('IDA und Otto: ', 'IDA & OTTO'),
        ('TL: ', 'TANTE LOTTE'),
        ('Lotte: ', 'TANTE LOTTE'),
        ('Fr. Klein: ', 'FRAU KLEIN'),
        ('Klr: ', 'KLARA'),
        ('E1: ', 'ENSEMBLE 1'),
        ('Jo\u0308rg: ', 'JÖRG'),
        ('Grill & Co: ', 'Grill & Co'),
      ]) {
        expect(
          sameWords('${before}Ja!', StructurePlan(lines: [says(role, 'Ja!')])),
          isTrue,
          reason: '$before → $role',
        );
      }
      expect(
        sameWords(
          'Ida leise: Komm.',
          StructurePlan(lines: [says('IDA', 'leise: Komm.')]),
        ),
        isTrue,
      );
      // The server takes these as well (scene-words.mjs).
      for (final (text, lines, same) in [
        ('Ida, ganz leise: Komm.', [says('IDA', 'ganz leise: Komm.')], true),
        ('Ida, ganz leise: Komm.', [says('IDA', 'Komm.')], false),
        (
          'Otto: Und du?\nIda',
          [says('OTTO', 'Und du?'), says('IDA', '')],
          true,
        ),
        ('Ida', [says('IDA', '')], true),
        // Only at the end, only alone, and only for her.
        (
          'Otto: Und du, Ida',
          [says('OTTO', 'Und du,'), says('IDA', '')],
          false,
        ),
        (
          'Otto: Und?\nIda kommt',
          [says('OTTO', 'Und?'), says('IDA', '')],
          false,
        ),
        (
          'Otto: Und du?\nIda',
          [says('OTTO', 'Und du?'), says('EMMI', '')],
          false,
        ),
      ]) {
        expect(
          sameWords(text, StructurePlan(lines: lines)),
          same,
          reason: text,
        );
      }
    });
  });

  group('Von Codex', () {
    List<String> marked(
      String text,
      List<StructuredLine> lines,
      ScriptSource source,
    ) => [...planFrom(text, lines, source)!.lines.map(shown)];

    test('ein ganz neues Stück ohne Rollen markiert nur, was offen ist', () {
      const text =
          'KLARA: Guten Morgen.\n'
          'KLARA: Ist da wer?\n'
          'Der Alte brummt etwas. Lass mich schlafen.\n'
          'Dann macht er die Augen zu. Ich schlafe schon.\n'
          'KLARA: Schade.\n'
          'WIRT\n'
          'Ruhe da oben!';
      final plan = planFrom(text, [
        says('KLARA', 'Guten Morgen.'),
        says('KLARA', 'Ist da wer?'),
        says(null, 'Der Alte brummt etwas.'),
        says('ALTER', 'Lass mich schlafen.'),
        says(null, 'Dann macht er die Augen zu.'),
        says('ALTER', 'Ich schlafe schon.'),
        says('KLARA', 'Schade.'),
        says('WIRT', 'Ruhe da oben!'),
      ], nobody)!;
      expect(plan.lines.map(shown), [
        'KLARA: Guten Morgen.',
        'KLARA: Ist da wer?',
        '(Der Alte brummt etwas.)',
        '?ALTER: Lass mich schlafen.',
        '(Dann macht er die Augen zu.)',
        'ALTER: Ich schlafe schon.',
        'KLARA: Schade.',
        '?WIRT: Ruhe da oben!',
      ]);
      expect(plan.newRoles, ['KLARA', 'ALTER', 'WIRT']);
      expect(plan.sure, isFalse);
    });

    test('Fließtext mit bekannten Rollen ist nicht markiert', () {
      const text = 'Ida schaut hoch. Kommst du? Otto nickt.';
      final plan = planFrom(text, [
        says(null, 'Ida schaut hoch.'),
        says('IDA', 'Kommst du?'),
        says(null, 'Otto nickt.'),
      ], teaPlay())!;
      expect(plan.lines.any((l) => l.unclear), isFalse);
      expect(plan.sure, isTrue);
      expect(plan.newRoles, isEmpty);
    });

    test('wo das Gerät sicher war und anderes las, ist es markiert', () {
      const text = 'IDA: Komm rein.\n(Er kommt.)\nOTTO: Hier bin ich.';
      expect(
        marked(text, [
          says('OTTO', 'IDA: Komm rein.'),
          says('OTTO', 'Er kommt.'),
          says('OTTO', 'Hier bin ich.'),
        ], teaPlay()),
        ['?OTTO: IDA: Komm rein.', '?OTTO: Er kommt.', 'OTTO: Hier bin ich.'],
      );
    });

    test('zwei zugleich, und ein Name, hinter dem noch nichts steht', () {
      const text = 'IDA und Otto: Ja!\nSie lachen.\nIDA:';
      final plan = planFrom(text, [
        says('IDA & OTTO', 'Ja!'),
        says(null, 'Sie lachen.'),
        says('IDA', ''),
      ], teaPlay())!;
      expect(plan.lines.map((l) => (l.role, l.text)), [
        ('IDA & OTTO', 'Ja!'),
        (null, 'Sie lachen.'),
        ('IDA', ''),
      ]);
      expect(plan.newRoles, isEmpty);
      final neu = planFrom(text, [
        says('IDA & Otto', 'Ja!'),
        says(null, 'Sie lachen.'),
        says('IDA', ''),
      ], nobody)!;
      expect(neu.newRoles, ['IDA', 'OTTO']);
    });

    test('fehlt ein Wort, gibt es keinen Vorschlag', () {
      for (final line in [
        says('IDA', 'Komm.'),
        // Then nobody would know that Ida was there.
        says('OTTO', 'Komm rein.'),
        says(null, 'Komm rein.'),
      ]) {
        expect(planFrom('IDA: Komm rein.', [line], teaPlay()), isNull);
      }
    });

    test('Klammern um eine Regie fallen weg', () {
      const text = 'Regie: Es donnert.\n(Licht aus.)';
      expect(
        marked(text, [
          says(null, 'Es donnert.'),
          says(null, '(Licht aus.)'),
        ], teaPlay()),
        ['(Es donnert.)', '(Licht aus.)'],
      );
    });
  });

  group('Mehrere Szenen', () {
    test('ab zwei sicheren Überschriften', () {
      expect(
        splitScenes(
          'Vorab ein Satz.\n\n'
          '1. Szene: Am Morgen\n\n  IDA: Hallo.\n\n'
          'Szene 2\nOTTO: Hallo.\n\n'
          '3. Szene: Ende\n',
        ),
        [
          (title: '', text: 'Vorab ein Satz.'),
          (title: 'Am Morgen', text: '  IDA: Hallo.'),
          (title: '', text: 'OTTO: Hallo.'),
          (title: 'Ende', text: ''),
        ],
      );
    });

    test('eine allein ist keine, und ein Satz ist keine Überschrift', () {
      expect(splitScenes('1. Szene: Am Morgen\nIDA: Hallo.'), isNull);
      expect(
        splitScenes('1. Szene: Da\nIch war in der\n3. Szene: müde'),
        isNull,
      );
      expect(splitScenes(''), isNull);
    });
  });

  test('beliebiger Text verliert auf dem Gerät kein Wort', () {
    final random = Random(24);
    const pieces = [
      'IDA',
      'Otto',
      'KLARA',
      'Klara',
      ':',
      ' ',
      ' ',
      '\n',
      '\n\n',
      '(',
      ')',
      'kommt',
      'geht.',
      ').',
      '].',
      '.',
      'Was?',
      ',',
      ' – ',
      '...',
      '1. Szene',
      'LICHT: aus',
      'REGIE:',
      '\t',
      '\u00a0',
      '\n\u00a0',
      'und',
      '**',
      '12',
      '\n   ',
      '[',
      ']',
    ];
    for (var run = 0; run < 4000; run++) {
      final text = [
        for (var i = random.nextInt(30); i >= 0; i--)
          pieces[random.nextInt(pieces.length)],
      ].join();
      final plan = planLocally(text, teaPlay());
      expect(
        sameWords(text, plan),
        isTrue,
        reason:
            '$run: ${text.replaceAll('\n', r'\n')} → ${plan.lines.map(shown)}',
      );
    }
  });
}
