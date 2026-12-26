import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/free/plan_draft.dart';

import 'script_editor_ui_memory.dart';

const cast = [
  SourceRole(id: 'a', name: 'ANNA'),
  SourceRole(id: 'b', name: 'BENNO'),
  SourceRole(id: 'e', name: 'EMMI'),
  SourceRole(id: 't', name: 'TANTE LOTTE'),
];
const play = ScriptSource(
  productionId: 'probe',
  roles: cast,
  scenes: [SourceScene(id: 's', number: '1', title: 'Probe')],
);

/// Whatever is put right in the preview, no word of the author gets lost.
void main() {
  PlanDraft read(String text) {
    final draft = PlanDraft(planLocally(text, play), cast);
    addTearDown(draft.dispose);
    return draft;
  }

  bool same(String text, PlanDraft draft) => sameWords(text, draft.plan);

  group('a name before a passage', () {
    test('is a word when somebody else says it', () {
      for (final (passage, name, said) in [
        ('Emmi – komm her!', 'EMMI', 'komm her!'),
        ('Mut: den braucht man hier.', 'MUT', 'den braucht man hier.'),
      ]) {
        final text = 'ANNA: Nein.\n$passage', draft = read(text);
        expect(draft[1].kind, BlockKind.direction);
        draft.speak(1, 'ANNA');
        expect((draft[1].role, draft[1].text), ('ANNA', passage));
        expect(same(text, draft), isTrue);

        draft.speak(1, name);
        expect((draft[1].role, draft[1].text), (name, said));
        expect(same(text, draft), isTrue);

        // By way of the right one as well, and of two together.
        for (final others in ['ANNA', 'ANNA & $name', 'BENNO']) {
          draft.speak(1, others);
          expect((draft[1].role, draft[1].text), (others, passage));
          expect(same(text, draft), isTrue);
        }
        draft.direct(1);
        expect(draft[1].text, passage);
      }
    });

    test('does not cost the lines below, where the sentence goes on', () {
      const text = 'Emmi – geh hinaus\nund komm wieder.';
      final draft = read(text)..speak(0, 'EMMI');
      expect(draft.length, 1);
      expect(draft[0].text, 'geh hinaus\nund komm wieder.');
      expect(same(text, draft), isTrue);
    });

    test('of a role is a word once its lines go to another', () {
      const text = 'EMMI: Wer da?\nEmmi – komm her!';
      final draft = read(text)
        ..speak(1, 'EMMI')
        ..rename('EMMI', 'ANNA');
      expect(draft[0].text, 'EMMI: Wer da?');
      expect((draft[1].role, draft[1].text), ('ANNA', 'Emmi – komm her!'));
      expect(same(text, draft), isTrue);
    });

    test('nobody has yet stays a name once somebody says whose it is', () {
      const text = 'Benni: Wer da?\nBenni: Hallo?\nBENNI – wer sonst?';
      final draft = read(text);
      for (final i in [0, 1]) {
        draft.speak(i, 'BENNI');
      }
      draft.rename('BENNI', 'BENNO');
      expect(
        [for (var i = 0; i < 3; i++) (draft[i].role, draft[i].text)],
        [
          ('BENNO', 'Wer da?'),
          ('BENNO', 'Hallo?'),
          (null, 'BENNI – wer sonst?'),
        ],
      );
      draft.speak(2, 'BENNO');
      expect(draft[2].text, 'wer sonst?');
      expect(same(text, draft), isTrue);
      // But only for him.
      draft
        ..speak(0, 'ANNA')
        ..speak(1, 'EMMI');
      expect(
        [draft[0].text, draft[1].text],
        ['Benni: Wer da?', 'Benni: Hallo?'],
      );
      expect(same(text, draft), isTrue);
      draft.speak(0, 'BENNO');
      expect(draft[0].text, 'Wer da?');
    });

    test('of a line given away does not go when the other gets a name', () {
      const text = 'ANNA: Nein.\nEmmi – komm her!';
      final draft = read(text)
        ..speak(1, 'NACHBARIN')
        ..rename('NACHBARIN', 'BENNO');
      expect((draft[1].role, draft[1].text), ('BENNO', 'Emmi – komm her!'));
      expect(same(text, draft), isTrue);
    });

    test('said by itself is no second name of the next one', () {
      const text = 'Anna: Anna\nANNA: Komm!';
      final plan = planFrom(text, const [
        StructuredLine(kind: BlockKind.dialogue, role: 'ANNA', text: 'Anna'),
        StructuredLine(kind: BlockKind.dialogue, role: 'ANNA', text: 'Komm!'),
      ], play)!;
      final draft = PlanDraft(plan, cast)..speak(0, 'BENNO');
      addTearDown(draft.dispose);
      expect(draft[0].text, 'Anna: Anna');
      expect(same(text, draft), isTrue);
    });

    test('only sets off a direction, and is a word in a speech', () {
      const text = 'Regie: Es donnert.';
      final draft = read(text);
      expect(draft[0].text, 'Es donnert.');
      draft.speak(0, 'ANNA');
      expect(draft[0].text, text);
      expect(same(text, draft), isTrue);
      draft.direct(0);
      expect(draft[0].text, 'Es donnert.');
      expect(same(text, draft), isTrue);
    });
  });

  group('the word before a cue', () {
    const all = [
      ('LICHT: Es wird langsam hell.', BlockKind.lighting),
      ('Ton: Es klopft.', BlockKind.audio),
      ('Musik: Ein Walzer.', BlockKind.audio),
      ('Technik: Der Vorhang fällt.', BlockKind.technical),
      ('UMBAU: Der Tisch geht weg.', BlockKind.technical),
      ('Requisiten: Zwei Tassen.', BlockKind.props),
      ('Mikro: Nummer 2 aus.', BlockKind.microphone),
    ];
    String saidIn(String cue) => cue.substring(cue.indexOf(':') + 2);

    test('goes, whoever put the scene in order', () {
      for (final (passage, kind) in all) {
        final text = 'ANNA: Nein.\n$passage\nBENNO: Doch.';
        for (final plan in [
          planLocally(text, play),
          planFrom(text, [
            const StructuredLine(
              kind: BlockKind.dialogue,
              role: 'ANNA',
              text: 'Nein.',
            ),
            StructuredLine(kind: BlockKind.direction, text: passage),
            const StructuredLine(
              kind: BlockKind.dialogue,
              role: 'BENNO',
              text: 'Doch.',
            ),
          ], play)!,
        ]) {
          expect(plan.sure, isTrue);
          final cue = plan.lines[1];
          expect((cue.kind, cue.role), (kind, null));
          expect(cue.text, saidIn(passage));
          expect(sameWords(text, plan), isTrue);
        }
      }
    });

    test('is there again for everything else', () {
      for (final (passage, kind) in all) {
        final draft = read(passage)..direct(0);
        expect((draft[0].kind, draft[0].text), (BlockKind.direction, passage));
        expect(same(passage, draft), isTrue);
        draft.speak(0, 'ANNA');
        expect((draft[0].role, draft[0].text), ('ANNA', passage));
        expect(same(passage, draft), isTrue);
        expect(draft.cueOf(0), kind);
        draft.cue(0);
        expect((draft[0].kind, draft[0].role), (kind, null));
        expect(draft[0].text, saidIn(passage));
        expect(same(passage, draft), isTrue);
      }
    });

    test('may only be missing in a cue of just that kind', () {
      for (final (passage, kind) in all) {
        for (final other in BlockKind.values) {
          final plan = StructurePlan(
            lines: [
              StructuredLine(
                kind: other,
                role: other == BlockKind.dialogue ? 'ANNA' : null,
                text: saidIn(passage),
              ),
            ],
          );
          expect(sameWords(passage, plan), other == kind, reason: passage);
        }
      }
      for (final text in ['Mondlicht: aus', 'Das Licht: aus', 'aus: aus']) {
        const plan = StructurePlan(
          lines: [StructuredLine(kind: BlockKind.lighting, text: 'aus')],
        );
        expect(sameWords(text, plan), isFalse, reason: text);
      }
    });

    test('keeps its number, and stays alone while nothing stands behind', () {
      expect(read('LICHT 3: Blau.')[0].text, '3: Blau.');
      expect(read('(Licht: Blau.)')[0].text, 'Blau.');
      expect((read('(Licht: Blau.)')..direct(0))[0].text, 'Licht: Blau.');
      final begun = read('ANNA: Nein.\n\nLICHT:');
      expect((begun[1].kind, begun[1].text), (BlockKind.lighting, 'LICHT:'));
      expect(begun.isOpen(1), isTrue);
    });

    test('is a name where a role is called like it', () {
      const musical = ScriptSource(
        productionId: 'probe',
        roles: [SourceRole(id: 'm', name: 'MUSIK')],
        scenes: [SourceScene(id: 's', number: '1', title: 'Probe')],
      );
      const text = 'Musik: Hört ihr mich?';
      expect(planLocally(text, musical).lines.single.role, 'MUSIK');
      // Not known yet, but somebody says so.
      final draft = read(text)..speak(0, 'MUSIK');
      expect((draft[0].role, draft[0].text), ('MUSIK', 'Hört ihr mich?'));
      expect(same(text, draft), isTrue);
    });

    test('with a dash may also be a sentence', () {
      const text = 'Musik – die braucht man hier.';
      for (final plan in [
        planLocally(text, play),
        planFrom(text, const [
          StructuredLine(kind: BlockKind.direction, text: text),
        ], play)!,
      ]) {
        final draft = PlanDraft(plan, cast);
        addTearDown(draft.dispose);
        expect((draft[0].kind, draft[0].text), (BlockKind.direction, text));
        expect(draft.isOpen(0), isTrue);
        draft.cue(0);
        expect(draft[0].kind, BlockKind.audio);
        expect(draft[0].text, 'die braucht man hier.');
        expect(same(text, draft), isTrue);
      }
    });

    test('is found in whatever Codex took for a direction', () {
      List<String> shown(String text, List<String> directions) {
        final plan = planFrom(text, [
          for (final said in directions)
            StructuredLine(kind: BlockKind.direction, text: said),
        ], play)!;
        expect(sameWords(text, plan), isTrue);
        return [for (final l in plan.lines) '${l.kind.name}: ${l.text}'];
      }

      // Several in one, and one in several.
      const text =
          'Es ist still.\nLICHT: Blau.\nTON: Regen.\nAnna geht ab. Pause.';
      expect(shown(text, [text]), [
        'direction: Es ist still.',
        'lighting: Blau.',
        'audio: Regen.',
        'direction: Anna geht ab. Pause.',
      ]);
      expect(
        shown('LICHT: Blau. Anna geht ab.', ['LICHT: Blau.', 'Anna geht ab.']),
        ['lighting: Blau.', 'direction: Anna geht ab.'],
      );
      // Written as a direction on purpose.
      expect(shown('REGIE: LICHT: aus', ['REGIE: LICHT: aus']), [
        'direction: LICHT: aus',
      ]);
      expect(shown('Das Licht: es geht aus.', ['Das Licht: es geht aus.']), [
        'direction: Das Licht: es geht aus.',
      ]);
    });
  });

  test('a plan that lost a word changes nothing', () {
    final editor = MemoryEditor(play)..updateScene('s', draft: 'Emmi – komm!');
    addTearDown(editor.dispose);
    const lost = StructurePlan(
      lines: [
        StructuredLine(kind: BlockKind.dialogue, role: 'ANNA', text: 'komm!'),
      ],
    );
    expect(applyStructure(editor, 's', lost), isFalse);
    expect(editor.draft('s').value, 'Emmi – komm!');
    expect(editor.source.blocks, isEmpty);
  });

  test('any row of changes to any scene keeps every word', () {
    for (var seed = 0; seed < 600; seed++) {
      final random = Random(seed), scene = _Scene(random);
      final plan = seed.isEven
          ? planLocally(scene.text, play)
          : planFrom(scene.text, scene.answer(), play);
      expect(plan, isNotNull, reason: '$seed: ${scene.text}');
      final draft = PlanDraft(plan!, cast);
      final done = <String>[];
      void check() {
        final problem = scene.problemWith(draft.plan.lines);
        final reason = '$seed: ${scene.text}\n${done.join('\n')}\n$problem';
        expect(problem, isNull, reason: reason);
        expect(same(scene.text, draft), isTrue, reason: reason);
      }

      check();
      if (seed.isEven) {
        for (final kind in BlockKind.values.where((kind) => kind.isCue)) {
          expect(
            plan.lines.where((line) => line.kind == kind).length,
            scene.passages.where((p) => p.isSurely(kind)).length,
            reason: '$seed: ${scene.text}',
          );
        }
      }
      for (var step = random.nextInt(14); step > 0; step--) {
        final i = random.nextInt(draft.length);
        String somebody() => random.nextInt(4) == 0
            ? scene.names[random.nextInt(scene.names.length)]
            : draft.choices[random.nextInt(draft.choices.length)];
        switch (random.nextInt(7)) {
          case 0:
            done.add('$i: Regie');
            draft.direct(i);
          case 6 when draft.cueOf(i) != null:
            done.add('$i: ${draft.cueOf(i)}');
            draft.cue(i);
          case 1:
            final both = '${somebody()} & ${somebody()}';
            done.add('$i: $both');
            draft.speak(i, both);
          case 2 || 3 when draft.speakers.isNotEmpty:
            final all = [...draft.speakers.keys];
            final from = all[random.nextInt(all.length)], into = somebody();
            done.add('$from ist $into');
            if (draft.isNew(from)) scene.isSaidToBe(from, into);
            draft.rename(from, into);
          default:
            final who = somebody();
            done.add('$i: $who');
            draft.speak(i, who);
        }
        check();
      }

      final editor = MemoryEditor(play)..updateScene('s', draft: scene.text);
      final result = draft.plan;
      expect(applyStructure(editor, 's', result), isTrue);
      expect(editor.draft('s').value, '');
      final roles = {for (final r in editor.source.roles) r.id: r.name};
      expect(
        scene.problemWith([
          for (final block in editor.source.blocks)
            StructuredLine(
              kind: block.kind,
              role: block.roles.map((id) => roles[id]).join(' & '),
              text: block.text,
            ),
        ]),
        isNull,
        reason: '$seed: ${scene.text}\n${done.join('\n')}',
      );
      editor.dispose();
      draft.dispose();
    }
  });

  test('whatever stands there, a change never stops it', () {
    const pieces = [
      'ANNA',
      'Emmi',
      'KLARA',
      'Klara',
      'Tante Lotte',
      'OHNE ROLLE',
      'Regie:', //
      'REGIE',
      'Anweisung:',
      'LICHT: aus',
      '(Licht: ',
      'Ton',
      'Mikro 3',
      'MUSIK – ',
      ':',
      ':',
      ' ',
      ' ',
      '\n',
      '\n\n',
      '(',
      ')', ').', '[', ']', 'kommt', 'geht.', 'Was?', ',', ' – ', ' - ', '...',
      '. ', '\t', '\u00a0', '\n\u00a0', 'und', ' & ', '/', '**', '12', '\n   ',
      '„', '“', '!', '• ', '1. Szene', 'zu-', 'leise',
    ];
    for (var seed = 0; seed < 1500; seed++) {
      final random = Random(seed);
      final text = [
        for (var i = random.nextInt(30); i >= 0; i--)
          pieces[random.nextInt(pieces.length)],
      ].join();
      final plan = planLocally(text, play);
      if (plan.lines.isEmpty) continue;
      final draft = PlanDraft(plan, cast);
      final done = <String>[];
      for (var step = 0; step < 8; step++) {
        final reason =
            '$seed: ${text.replaceAll('\n', r'\n')}\n${done.join('\n')}\n'
            '${[for (final l in draft.plan.lines) '${l.role}: ${l.text}']}';
        expect(same(text, draft), isTrue, reason: reason);
        final i = random.nextInt(draft.length);
        final who = draft.choices[random.nextInt(draft.choices.length)];
        final speak = [...draft.speakers.keys];
        switch (random.nextInt(5)) {
          case 0:
            done.add('$i: Regie');
            draft.direct(i);
          case 4 when draft.cueOf(i) != null:
            done.add('$i: ${draft.cueOf(i)}');
            draft.cue(i);
          case 1 when speak.isNotEmpty:
            final from = speak[random.nextInt(speak.length)];
            done.add('$from ist $who');
            draft.rename(from, who);
          default:
            done.add('$i: $who');
            draft.speak(i, who);
        }
      }
      draft.dispose();
    }
  });
}

/// What a word before a passage says, if it is no name.
const _kinds = {
  'REGIE': BlockKind.direction,
  'LICHT': BlockKind.lighting,
  'MUSIK': BlockKind.audio,
  'UMBAU': BlockKind.technical,
  'REQUISITEN': BlockKind.props,
  'MIKRO': BlockKind.microphone,
};

typedef _Passage = ({String label, String passage, List<String> people});

extension on _Passage {
  /// With a dash it may be a sentence.
  bool isSurely(BlockKind kind) =>
      label.contains(':') && _kinds[people.firstOrNull] == kind;
}

/// A scene that knows which of its words are names or cues before a passage.
class _Scene {
  _Scene(Random random) {
    T any<T>(List<T> all) => all[random.nextInt(all.length)];
    final all = StringBuffer();
    for (var i = 1 + random.nextInt(9); i > 0; i--) {
      final (label, people) = any(_labels);
      final said = [
        for (var n = 1 + random.nextInt(5); n > 0; n--) any(_words),
      ].join(' ');
      final passage =
          '$label$said${any(['.', '!', '?', ' …', ''])}'
          '${label.startsWith('(') ? ')' : ''}';
      if (people.isNotEmpty) {
        labels[_wordsOf('$all').length] = (
          words: _wordsOf(label),
          people: people,
        );
      }
      passages.add((label: label, passage: passage, people: people));
      all.write('$passage${any(['\n', '\n\n'])}');
    }
    text = '$all';
    _random = random;
  }

  static const _labels = <(String, List<String>)>[
    ('', []),
    ('', []),
    ('ANNA: ', ['ANNA']),
    ('Anna: ', ['ANNA']),
    ('Emmi – ', ['EMMI']),
    ('EMMI. ', ['EMMI']),
    ('BENNO\n', ['BENNO']),
    ('Tante Lotte: ', ['TANTE LOTTE']),
    ('Mut: ', ['MUT']),
    ('KLARA: ', ['KLARA']),
    ('Klara – ', ['KLARA']),
    ('WIRT\n', ['WIRT']),
    ('Anna und Klara: ', ['ANNA', 'KLARA']),
    ('BENNO & EMMI: ', ['BENNO', 'EMMI']),
    ('Wirt, Klara: ', ['WIRT', 'KLARA']),
    ('**EMMI:** ', ['EMMI']),
    ('ANNA (leise): ', ['ANNA']),
    ('Regie: ', ['REGIE']),
    ('LICHT: ', ['LICHT']),
    ('Licht 3: ', ['LICHT']),
    ('Licht – ', ['LICHT']),
    ('Musik: ', ['MUSIK']),
    ('MUSIK – ', ['MUSIK']),
    ('(Umbau: ', ['UMBAU']),
    ('Requisiten: ', ['REQUISITEN']),
    ('Mikro: ', ['MIKRO']),
  ];

  /// No dash right behind a name: that would be one more label.
  static const _words = [
    'komm', 'Emmi', 'Anna', 'Klara,', 'her', 'Nein', '(leise)', 'Mut', 'und', //
    'Es',
    'wird',
    'kalt',
    'Wirt',
    'sagt:',
    'geht',
    'doch –',
    '„Ja“',
    'zu-',
    'Lotte',
  ];

  /// Everybody a line can be given to by hand.
  final names = const [
    'ANNA', 'KLARA', 'WIRT', 'MUT', 'NACHBARIN', 'Emmi', 'MUSIK', //
  ];

  late final String text;
  late final Random _random;
  final passages = <_Passage>[];

  /// By the place of their first word.
  final labels = <int, ({List<String> words, List<String> people})>{};

  /// Whose name it is, for those somebody has said something about.
  final _isAlso = <String, Set<String>>{};
  Set<String> _who(String name) => {name, ...?_isAlso[name]};

  /// Somebody says that [from] is another name for [into].
  void isSaidToBe(String from, String into) {
    for (final name in {for (final l in labels.values) ...l.people}) {
      if (!_who(name).contains(from)) continue;
      (_isAlso[name] ??= {}).addAll(into.split(' & ').map(roleName));
    }
  }

  /// What Codex could make of it: the right lines, or the names left in the
  /// text and given to somebody; and of directions one more or one less.
  List<StructuredLine> answer() {
    final lines = <StructuredLine>[];
    for (final line in _answers()) {
      final directions =
          line.kind == BlockKind.direction &&
          lines.lastOrNull?.kind == BlockKind.direction;
      final words = line.text.split(' ');
      StructuredLine part(Iterable<String> words) =>
          StructuredLine(kind: line.kind, text: words.join(' '));
      if (directions && _random.nextInt(4) == 0) {
        final before = lines.removeLast();
        lines.add(part([before.text, line.text]));
      } else if (line.kind == BlockKind.direction &&
          words.length > 3 &&
          _random.nextInt(4) == 0) {
        final at = 2 + _random.nextInt(words.length - 2);
        lines.addAll([part(words.take(at)), part(words.skip(at))]);
      } else {
        lines.add(line);
      }
    }
    return lines;
  }

  List<StructuredLine> _answers() => [
    for (final (:label, :passage, :people) in passages)
      switch (_random.nextInt(4)) {
        0 => StructuredLine(kind: BlockKind.direction, text: passage),
        1 => StructuredLine(
          kind: BlockKind.dialogue,
          role: names[_random.nextInt(names.length)],
          text: passage,
        ),
        _ when people.isEmpty || _kinds.containsKey(people.first) =>
          StructuredLine(kind: BlockKind.direction, text: passage),
        _ => StructuredLine(
          kind: BlockKind.dialogue,
          role: people.join(' & '),
          text: label.contains('(')
              ? passage.substring(passage.indexOf('('))
              : passage.substring(label.length),
        ),
      },
  ];

  /// What is wrong with [lines], without asking the code under test: each word
  /// of the text is in them, one after the other, or stands before a speech
  /// and names just those who speak it.
  String? problemWith(List<StructuredLine> lines) {
    final all = _wordsOf(text);
    // Where the lines so far may end: before a name, one without a word may
    // have it or not.
    var ends = {0};
    for (final (i, line) in lines.indexed) {
      final words = _wordsOf(line.text), next = <int>{};
      void end(int from) {
        final to = from + words.length;
        if (to > all.length) return;
        for (var k = 0; k < words.length; k++) {
          if (all[from + k] != words[k]) return;
        }
        next.add(to);
      }

      for (final at in ends) {
        end(at);
        final label = labels[at];
        if (label != null && _isLabel(label.people, line)) {
          // Only the name itself: what stands in brackets behind it is said,
          // and the number of a cue is part of it.
          const more = ['leise', '3'];
          end(at + label.words.where((word) => !more.contains(word)).length);
        }
      }
      if (next.isEmpty) return 'Zeile $i: ${line.role}: ${line.text}';
      ends = next;
    }
    return ends.contains(all.length) ? null : 'am Ende fehlt etwas';
  }

  bool _isLabel(List<String> people, StructuredLine line) {
    if (line.kind != BlockKind.dialogue) {
      return _kinds[people.first] == line.kind;
    }
    final speak = {
      for (final name in (line.role ?? '').split(' & ')) roleName(name),
    };
    return people.every((p) => _who(p).any(speak.contains)) &&
        speak.every((s) => people.any((p) => _who(p).contains(s)));
  }

  static List<String> _wordsOf(String text) => [
    for (final m in RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(text))
      m[0]!,
  ];
}
