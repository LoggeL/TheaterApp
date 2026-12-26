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
      for (var step = random.nextInt(14); step > 0; step--) {
        final i = random.nextInt(draft.length);
        String somebody() => random.nextInt(4) == 0
            ? scene.names[random.nextInt(scene.names.length)]
            : draft.choices[random.nextInt(draft.choices.length)];
        switch (random.nextInt(6)) {
          case 0:
            done.add('$i: Regie');
            draft.direct(i);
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
        switch (random.nextInt(4)) {
          case 0:
            done.add('$i: Regie');
            draft.direct(i);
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

/// A scene that knows which of its words are names before a passage.
class _Scene {
  _Scene(Random random) {
    T any<T>(List<T> all) => all[random.nextInt(all.length)];
    final all = StringBuffer();
    for (var i = 1 + random.nextInt(9); i > 0; i--) {
      final (label, people) = any(_labels);
      final said = [
        for (var n = 1 + random.nextInt(5); n > 0; n--) any(_words),
      ].join(' ');
      final passage = '$label$said${any(['.', '!', '?', ' …', ''])}';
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
  final names = const ['ANNA', 'KLARA', 'WIRT', 'MUT', 'NACHBARIN', 'Emmi'];

  late final String text;
  late final Random _random;
  final passages = <({String label, String passage, List<String> people})>[];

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
  /// text and given to somebody.
  List<StructuredLine> answer() => [
    for (final (:label, :passage, :people) in passages)
      switch (_random.nextInt(4)) {
        0 => StructuredLine(kind: BlockKind.direction, text: passage),
        1 => StructuredLine(
          kind: BlockKind.dialogue,
          role: names[_random.nextInt(names.length)],
          text: passage,
        ),
        _ when people.isEmpty || people.first == 'REGIE' => StructuredLine(
          kind: BlockKind.direction,
          text: passage,
        ),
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
          // Only the name itself: what stands in brackets behind it is said.
          end(at + label.words.where((word) => word != 'leise').length);
        }
      }
      if (next.isEmpty) return 'Zeile $i: ${line.role}: ${line.text}';
      ends = next;
    }
    return ends.contains(all.length) ? null : 'am Ende fehlt etwas';
  }

  bool _isLabel(List<String> people, StructuredLine line) {
    if (line.kind == BlockKind.direction) return people.first == 'REGIE';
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
