import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/free/plan_draft.dart';

import 'script_editor_session_fixture.dart' show fingerprint;
import 'script_editor_ui_memory.dart' show MemoryEditor;

/// Scenes put together by chance, with names and lines that look like
/// something else, written freely and put in order again. Whatever comes of
/// it: no cue, note or microphone gets lost, and one step of undo brings
/// everything back. All texts are invented.
void main() {
  // More of them for a thorough look: --dart-define=courses=5000
  const courses = int.fromEnvironment('courses', defaultValue: 400);

  test('free and back without a change is no change', () {
    for (var seed = 0; seed < courses; seed++) {
      final play = _Play(Random(seed)), editor = play.editor;
      final before = fingerprint(editor.source);
      final text = freeTextOf(editor.source, 's1');
      final plan = planLocally(text, editor.source);
      if (text.trim().isEmpty) continue;
      expect(sameWords(text, plan), isTrue, reason: 'seed $seed\n$text');
      applyStructure(editor, 's1', plan);
      expect(
        fingerprint(editor.source),
        before,
        reason: 'seed $seed\n$text\n${_show(plan)}',
      );
    }
  });

  test('a scene written anew loses nothing that hangs on it', () {
    for (var seed = 0; seed < courses; seed++) {
      final random = Random(seed), play = _Play(random), editor = play.editor;
      final before = editor.source, first = fingerprint(before);
      final plan = play.rewritten(random);
      if (plan.lines.isEmpty) continue;
      final page = [
        for (final l in plan.lines)
          l.role == null ? l.text : '${l.role}: ${l.text}',
      ].join('\n\n');
      editor.updateScene('s1', draft: page);
      final free = fingerprint(editor.source);
      expect(
        applyStructure(editor, 's1', plan),
        isTrue,
        reason: 'seed $seed\n$page\n\n${_show(plan)}',
      );
      final after = editor.source;
      String why() =>
          'seed $seed\n${_list(before)}\n\n${_show(plan)}\n\n${_list(after)}';

      List<SourceBlock> scene(ScriptSource source, {bool? cues}) => [
        for (final b in source.blocks)
          if (b.sceneId == 's1' && (cues == null || cues != isLine(b))) b,
      ];
      final names = {for (final r in after.roles) r.id: r.name};
      expect(
        [
          for (final b in scene(after, cues: false))
            // One left empty stays if something hangs on it.
            if (b.text.trim().isNotEmpty)
              '${b.kind.name}|${b.roles.map((r) => names[r]).join(' & ')}|${b.text.trim()}',
        ],
        [
          for (final l in plan.lines)
            '${l.kind.name}|${l.role ?? ''}|${l.text.trim()}',
        ],
        reason: why(),
      );
      String cue(SourceBlock b) =>
          '${b.id} ${b.kind.name} ${b.text} ${b.microphone}';
      expect(
        scene(after, cues: true).map(cue),
        scene(before, cues: true).map(cue),
        reason: why(),
      );
      final there = {for (final b in after.blocks) b.id: b};
      for (final b in before.blocks) {
        final now = there[b.id];
        if (now == null) continue;
        expect(
          now.microphone,
          b.microphone,
          reason: 'Mikrofon ${b.id} ${why()}',
        );
      }
      expect(after.notes.length, before.notes.length, reason: why());
      expect(
        fingerprint(
          ScriptSource(
            productionId: 'x',
            blocks: [
              for (final b in after.blocks)
                if (b.sceneId != 's1') b,
            ],
          ),
        ),
        fingerprint(
          ScriptSource(
            productionId: 'x',
            blocks: [
              for (final b in before.blocks)
                if (b.sceneId != 's1') b,
            ],
          ),
        ),
        reason: why(),
      );
      expect(after.scenes.first.draft, isEmpty, reason: why());
      // A line that says the same in the same place is the same line, and so is
      // one with another speaker or a few more words.
      final order = [for (final b in scene(after)) b.id];
      for (final id in {...play.untouched, ...play.changed}) {
        expect(there, contains(id), reason: 'Zeile $id ${why()}');
      }
      // Cues stay between the lines they were between.
      final was = [for (final b in scene(before)) b.id];
      for (final cue in scene(before, cues: true)) {
        for (final id in play.untouched) {
          expect(
            order.indexOf(cue.id) < order.indexOf(id),
            was.indexOf(cue.id) < was.indexOf(id),
            reason: 'Cue ${cue.id} und Zeile $id ${why()}',
          );
        }
      }
      editor.undo();
      expect(fingerprint(editor.source), free, reason: 'undo ${why()}');
      editor.undo();
      expect(fingerprint(editor.source), first, reason: 'undo ${why()}');
    }
  });

  test('put right in the preview, no word is lost', () {
    const cast = [
      SourceRole(id: 'rolle0', name: 'ANNA'),
      SourceRole(id: 'rolle1', name: 'EMMI'),
      SourceRole(id: 'rolle2', name: 'MUTTER'),
    ];
    const source = ScriptSource(productionId: 'p', roles: cast);
    for (final said in [
      'Emmi – komm her!',
      'Emmi. Komm her!',
      'Emmi, komm her!',
      'Emmi: komm her!',
      'Mut: den braucht man hier.',
      'Ja: das stimmt.',
      'Geld – davon haben wir keins.',
      'Mutter (leise) komm her!',
      'Pause.',
    ]) {
      final text = 'ANNA: Nein.\n$said', plan = planLocally(text, source);
      // A name that surely is one may go, one that perhaps is said may not.
      for (final (line, now) in plan.lines.indexed) {
        if (!now.unclear) continue;
        for (final person in ['ANNA', 'EMMI', 'MUTTER', 'ANNA & EMMI', null]) {
          final draft = PlanDraft(plan, cast);
          person == null ? draft.direct(line) : draft.speak(line, person);
          expect(
            _lost(text, draft.plan),
            isEmpty,
            reason: '"$said", line $line for $person:\n${_show(draft.plan)}',
          );
        }
      }
    }
  });
}

final _words = RegExp(r'[\p{L}\p{N}]+', unicode: true);
List<String> _wordsOf(String text) => [
  for (final word in _words.allMatches(text)) word[0]!.toUpperCase(),
];

/// The words of [text] that neither stand in [plan] nor name who speaks the
/// line behind them. Does not ask what the app takes for the same words.
List<String> _lost(String text, StructurePlan plan) {
  final all = _wordsOf(text), lost = <String>[];
  var at = 0;
  for (final line in plan.lines) {
    final said = _wordsOf(line.text), names = _wordsOf(line.role ?? '');
    while (at < all.length &&
        !Iterable<int>.generate(
          said.length,
        ).every((i) => at + i < all.length && all[at + i] == said[i])) {
      if (!names.any((name) => name.startsWith(all[at]))) lost.add(all[at]);
      at++;
    }
    at += said.length;
  }
  return lost..addAll(all.skip(at));
}

bool isLine(SourceBlock b) =>
    b.kind == BlockKind.dialogue || b.kind == BlockKind.direction;

String _show(StructurePlan plan) => [
  for (final l in plan.lines) '  ${l.kind.name} ${l.role ?? '-'}: ${l.text}',
].join('\n');
String _list(ScriptSource source) => [
  for (final b in source.blocks)
    if (b.sceneId == 's1')
      '  ${b.id} ${b.kind.name} ${b.roles} "${b.text}" ${b.microphone}',
].join('\n');

class _Play {
  _Play(this.random) {
    final count = 1 + random.nextInt(9);
    final kinds = [
      for (var i = 0; i < count; i++)
        switch (random.nextInt(10)) {
          < 5 => BlockKind.dialogue,
          < 7 => BlockKind.direction,
          _ => const [
            BlockKind.lighting,
            BlockKind.audio,
            BlockKind.technical,
            BlockKind.props,
            BlockKind.microphone,
          ][random.nextInt(5)],
        },
    ];
    T one<T>(List<T> list) => list[random.nextInt(list.length)];
    blocks = [
      for (final (i, kind) in kinds.indexed)
        SourceBlock(
          id: 'b$i',
          sceneId: 's1',
          kind: kind,
          roles: kind == BlockKind.dialogue
              ? {
                  one(_roles).id,
                  if (random.nextInt(6) == 0) one(_roles).id,
                }.toList()
              : const [],
          text: random.nextInt(14) == 0 ? '' : one(_texts),
          microphone: kind == BlockKind.dialogue && random.nextInt(4) == 0
              ? '${1 + random.nextInt(8)}'
              : '',
        ),
    ];
    source = ScriptSource(
      productionId: 'probe',
      roles: _roles,
      scenes: const [
        SourceScene(id: 's1', number: '1', title: 'Am Brunnen'),
        SourceScene(id: 's2', number: '2', title: 'Danach'),
      ],
      blocks: [
        ...blocks,
        const SourceBlock(
          id: 'z1',
          sceneId: 's2',
          kind: BlockKind.dialogue,
          roles: ['rolle0'],
          text: 'Nein.',
        ),
      ],
      notes: [
        for (final b in blocks)
          if (random.nextInt(3) == 0)
            SourceNote(
              id: 'n-${b.id}',
              on: NoteTarget.block,
              target: b.id,
              text: 'Notiz zu ${b.id}',
            ),
      ],
    );
    editor = MemoryEditor(source);
  }

  final Random random;
  late final List<SourceBlock> blocks;
  late final ScriptSource source;
  late final MemoryEditor editor;

  /// The lines that [rewritten] left as and where they were, and those it
  /// changed a little.
  final untouched = <String>{}, changed = <String>{};

  static bool _isLong(String text) =>
      RegExp(r'\p{L}+', unicode: true).allMatches(text).length >= 4;

  /// The scene with some lines changed, left out, added and in another place.
  StructurePlan rewritten(Random random) {
    final names = {for (final r in _roles) r.id: r.name};
    final lines = <(String?, StructuredLine)>[
      for (final b in blocks)
        if ((b.kind == BlockKind.dialogue || b.kind == BlockKind.direction) &&
            b.text.trim().isNotEmpty)
          (
            b.id,
            StructuredLine(
              kind: b.kind,
              role: b.kind == BlockKind.dialogue
                  ? b.roles.map((r) => names[r]).join(' & ')
                  : null,
              text: b.text,
            ),
          ),
    ];
    var moved = false;
    final edited = <String, int>{};
    for (var n = random.nextInt(4); n > 0 && lines.isNotEmpty; n--) {
      final i = random.nextInt(lines.length);
      final line = lines[i].$2;
      // One changed twice may well be another.
      if (lines[i].$1 == null) edited.addAll({'': 1, ' ': 1});
      switch (random.nextInt(6)) {
        case 0:
          lines.removeAt(i);
        case 1:
          if (lines[i].$1 case final id? when _isLong(line.text)) {
            edited[id] = 1;
          }
          lines[i] = (null, line.copyWith(text: '${line.text} Und dann?'));
        case 2:
          lines.insert(i, (
            null,
            const StructuredLine(
              kind: BlockKind.dialogue,
              role: 'NEUER GAST',
              text: 'Ist hier noch frei, bitte?',
            ),
          ));
        case 3:
          moved = true;
          lines.insert(random.nextInt(lines.length), lines.removeAt(i));
        case 4:
          if (lines[i].$1 case final id?) edited[id] = 1;
          lines[i] = (
            null,
            StructuredLine(
              kind: line.kind == BlockKind.dialogue
                  ? BlockKind.direction
                  : BlockKind.dialogue,
              role: line.kind == BlockKind.dialogue ? null : 'EMMI',
              text: line.text,
            ),
          );
        case 5:
          if (lines[i].$1 case final id?) edited[id] = 1;
          lines[i] = (
            null,
            StructuredLine(
              kind: BlockKind.dialogue,
              role: 'EMMI',
              text: line.text,
            ),
          );
      }
    }
    // Of lines that say the same one can stand for the other.
    bool twins(Iterable<String> texts) => texts.toSet().length < texts.length;
    final before = [
      for (final b in blocks)
        if (isLine(b)) b.text,
    ];
    if (moved || twins(before) || twins([for (final l in lines) l.$2.text])) {
      edited.clear();
    } else {
      untouched.addAll([for (final (id, _) in lines) ?id]);
    }
    // Only one of them, so that it is clear which it was.
    if (lines.length == 1 + untouched.length && edited.length == 1) {
      changed.addAll(edited.keys);
    }
    return StructurePlan(lines: [for (final (_, line) in lines) line]);
  }
}

const _roles = [
  SourceRole(id: 'rolle0', name: 'EMMI'),
  SourceRole(id: 'rolle1', name: 'SCHORSCH'),
  SourceRole(id: 'rolle2', name: 'DER ALTE MANN'),
  SourceRole(id: 'rolle3', name: 'WACHE 1'),
  SourceRole(id: 'rolle4', name: 'TON'),
  SourceRole(id: 'rolle5', name: 'Fr. Klein'),
  SourceRole(id: 'rolle6', name: 'MANN & MAUS'),
  SourceRole(id: 'rolle7', name: 'REGIE'),
  SourceRole(id: 'rolle8', name: 'Das Mädchen, das wartet'),
  SourceRole(id: 'rolle9', name: 'SZENE'),
];

const _texts = [
  'Komm, Emmi: jetzt!',
  'Nein. Schorsch',
  'Nein.',
  'Emmi',
  'EMMI',
  'Emmi: komm!',
  'EMMI: Ist da wer?',
  'Schorsch – hör zu.',
  '(leise) Wer ist da?',
  '(lacht)',
  'Sie geht (langsam) ab',
  '(kommt) herein (und geht)',
  'Eins fehlt noch:\nder Schirm.',
  'Erste Zeile\n\nnach einer leeren Zeile',
  'Zeile eins\nEmmi: Zeile zwei',
  'Szene 3',
  'SZENE 4: Im Keller',
  '3. Szene',
  'Licht: dunkel',
  'Ton: Donner, dann Regen',
  '– Ach so.',
  '- Punkt eins\n- Punkt zwei',
  '...',
  '„Komm“, sagte er.',
  '* * *',
  '1. Akt',
  '42',
  'Vorhang',
  'Emmi geht ab.',
  'EMMI GEHT AB.',
  'Ja/Nein',
  'Hedwig & Otto',
  '[Musik]',
  '**laut** gesagt',
  '\tEingerückt',
  'Ende  mit  zwei  Leerzeichen',
  'Personen:\nEmmi, ein Mädchen',
  'Was?! Wie – was …?',
];
