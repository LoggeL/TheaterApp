import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_parser.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';

import 'script_editor_session_fixture.dart';

SourceBlock cue(
  String id,
  String text, [
  BlockKind kind = BlockKind.lighting,
]) => SourceBlock(id: id, sceneId: 's1', kind: kind, text: text);

/// A scene with cues between its lines, a line with a microphone, a note on
/// 'c' and one on the cue 'l2'.
ScriptSource litPlay() => ScriptSource(
  productionId: 'tee',
  roles: teaPlay().roles,
  scenes: teaPlay().scenes,
  blocks: [
    cue('l1', 'Morgenlicht'),
    line('a', 's1', 'Ida deckt den Tisch.'),
    const SourceBlock(
      id: 'b',
      sceneId: 's1',
      kind: BlockKind.dialogue,
      roles: ['ida'],
      text: 'Der Tee ist schon wieder kalt.',
      microphone: '1',
    ),
    cue('l2', 'Klingel', BlockKind.audio),
    line('c', 's1', 'Dann trink ihn schnell.', ['otto']),
    cue('m', 'Mikrofon 2 an', BlockKind.microphone),
    line('d', 's1', 'Kalter Tee wird nicht wärmer.', ['ida']),
    cue('l3', 'Abendlicht'),
    line('e', 's2', 'Es klopft.'),
  ],
  notes: [
    for (final target in ['c', 'l2'])
      SourceNote(
        id: 'n-$target',
        on: NoteTarget.block,
        target: target,
        text: 'Hier.',
      ),
  ],
);

/// 'a (Ida deckt den Tisch.)' for each line of the scene; a new one is '+'.
List<String> lines(ScriptEditor editor, [String scene = 's1']) => [
  for (final block in editor.source.blocks)
    if (block.sceneId == scene)
      '${block.id.length > 2 ? '+' : block.id} '
          '${switch (block.kind) {
            BlockKind.dialogue => '${editor.speakersOf(block)}: ',
            BlockKind.direction => '',
            _ => '~ ',
          }}${block.text}',
];

extension on ScriptEditor {
  String speakersOf(SourceBlock block) => [
    for (final id in block.roles)
      source.roles.firstWhere((r) => r.id == id).name,
  ].join(' & ');

  /// Opens the scene as a page, writes [text] there and puts it in order.
  void rewrite(String Function(String page) text, [String scene = 's1']) {
    updateScene(scene, draft: text(freeTextOf(source, scene)));
    applyStructure(
      this,
      scene,
      planLocally(source.scenes.firstWhere((s) => s.id == scene).draft, source),
    );
  }
}

/// The lines of the play as they are when nothing has to be decided on.
List<String> texts(ScriptEditorSession editor) => [
  for (final b in editor.source.blocks)
    '${b.id}|${b.kind.name}|${b.roles}|${b.text}|${b.microphone}',
];

void main() {
  testWidgets('hin und zurück ohne Änderung ändert keine Zeile', (
    tester,
  ) async {
    final server = ScriptServer(litPlay());
    final device = Device(server, 'Leo'), editor = await tester.open(device);
    final before = fingerprint(editor.source);
    applyStructure(
      editor,
      's1',
      planLocally(freeTextOf(editor.source, 's1'), editor.source),
    );
    await tester.pass(3);
    expect(fingerprint(editor.source), before);
    expect(editor.canUndo, isFalse);
    expect(device.sent, isEmpty);

    final page = freeTextOf(editor.source, 's1');
    editor.updateScene('s1', draft: page);
    await tester.pass(3);
    applyStructure(editor, 's1', planLocally(page, editor.source));
    await tester.pass(3);
    expect(
      [
        for (final body in device.sent)
          for (final op in body['ops'] as List)
            '${(op as Map)['op']} ${op['set']}',
      ],
      ['scene.update {draft: $page}', 'scene.update {draft: }'],
      reason: 'nur der freie Text kam und ging',
    );
    expect(fingerprint(editor.source), before);
    await tester.close(editor);
  });

  testWidgets(
    'leicht geänderte Zeilen bleiben dieselben, Einsätze bleiben stehen',
    (tester) async {
      final server = ScriptServer(litPlay());
      final editor = await tester.open(Device(server, 'Leo'));
      editor.rewrite(
        (page) => page
            .replaceFirst('schon wieder kalt', 'leider schon wieder kalt')
            .replaceFirst(
              'OTTO: Dann trink ihn schnell.',
              'GAST: Dann trink ihn schnell!',
            )
            .replaceFirst('IDA: Kalter', 'KLARA: Das stimmt.\n\nIDA: Kalter'),
      );
      expect(lines(editor), [
        'l1 ~ Morgenlicht',
        'a Ida deckt den Tisch.',
        'b IDA: Der Tee ist leider schon wieder kalt.',
        'l2 ~ Klingel',
        'c GAST: Dann trink ihn schnell!',
        'm ~ Mikrofon 2 an',
        '+ KLARA: Das stimmt.',
        'd IDA: Kalter Tee wird nicht wärmer.',
        'l3 ~ Abendlicht',
      ]);
      expect(editor.block('b').value!.microphone, '1');
      expect(editor.source.notes.map((n) => n.target), ['c', 'l2']);
      expect(editor.source.scenes.first.draft, '');
      expect(editor.source.roles.last.name, 'KLARA');
      await tester.pass(3);
      expect(
        fingerprintInAnyOrder(server.model.source),
        fingerprintInAnyOrder(editor.source),
      );
      await tester.close(editor);
    },
  );

  testWidgets(
    'neue Einsätze kommen dazu, die alten bleiben, und keiner doppelt',
    (tester) async {
      final server = ScriptServer(litPlay());
      final device = Device(server, 'Leo'), editor = await tester.open(device);
      final before = {
        for (final b in editor.source.blocks)
          if (b.kind.isCue) b.id: '${b.text}|${b.sceneId}',
      };
      const text = 'Licht: Es wird langsam hell.';
      editor.rewrite(
        (page) => page
            .replaceFirst('\n\nOTTO', '\n\n$text\n\nOTTO')
            .replaceFirst('\n\nIDA: Kalter', '\n(Ton: Regen)\n\nIDA: Kalter'),
      );
      const now = [
        'l1 ~ Morgenlicht',
        'a Ida deckt den Tisch.',
        'b IDA: Der Tee ist schon wieder kalt.',
        'l2 ~ Klingel',
        '+ ~ Es wird langsam hell.',
        'c OTTO: Dann trink ihn schnell.',
        'm ~ Mikrofon 2 an',
        '+ ~ Regen',
        'd IDA: Kalter Tee wird nicht wärmer.',
        'l3 ~ Abendlicht',
      ];
      expect(lines(editor), now);
      expect(
        [
          for (final b in editor.source.blocks)
            if (b.id.length > 2) '${b.kind.name} ${b.roles}',
        ],
        ['lighting []', 'audio []'],
      );
      expect({
        for (final b in editor.source.blocks)
          if (before.containsKey(b.id)) b.id: '${b.text}|${b.sceneId}',
      }, before);
      await tester.pass(3);

      // Freely and back again: they are not on the page, and stay one each.
      final sent = device.sent.length;
      expect(freeTextOf(editor.source, 's1'), isNot(contains('hell')));
      applyStructure(
        editor,
        's1',
        planLocally(freeTextOf(editor.source, 's1'), editor.source),
      );
      await tester.pass(3);
      expect(lines(editor), now);
      expect(device.sent.length, sent);
      editor.rewrite((page) => page.replaceFirst('schnell', 'gleich'));
      expect(lines(editor), [
        for (final line in now) line.replaceFirst('schnell', 'gleich'),
      ]);
      await tester.close(editor);
    },
  );

  testWidgets('aus einer Zeile wird ein Einsatz und wieder eine Regie', (
    tester,
  ) async {
    final editor = await tester.open(Device(ScriptServer(litPlay()), 'Leo'));
    editor.rewrite(
      (page) => page.replaceFirst('(Ida deckt den Tisch.)', 'LICHT: blau'),
    );
    expect(lines(editor)[1], '+ ~ blau');
    // Said to be a direction, the word is part of it, there and back.
    editor.updateScene('s1', draft: 'LICHT: blau');
    final plan = planLocally('LICHT: blau', editor.source);
    applyStructure(
      editor,
      's1',
      StructurePlan(
        lines: [plan.lines.single.copyWith(kind: BlockKind.direction)],
      ),
    );
    final direction = editor.source.blocks.firstWhere(
      (b) => b.sceneId == 's1' && b.kind == BlockKind.direction,
    );
    expect(direction.text, 'LICHT: blau');
    expect(freeTextOf(editor.source, 's1'), 'REGIE: LICHT: blau');
    final again = planLocally('REGIE: LICHT: blau', editor.source);
    expect(again.lines.single.kind, BlockKind.direction);
    expect(again.lines.single.text, 'LICHT: blau');
    await tester.close(editor);
  });

  testWidgets('ein Rückgängig stellt alles samt freiem Text wieder her', (
    tester,
  ) async {
    final server = ScriptServer(litPlay());
    final editor = await tester.open(Device(server, 'Leo'));
    const text =
        'WIRT: Alles anders!\n\nIDA: Der Tee ist schon wieder kalt.\n\n(Es wird dunkel.)';
    editor.updateScene('s1', draft: text);
    await tester.pass(3);
    final before = fingerprintInAnyOrder(editor.source);
    applyStructure(editor, 's1', planLocally(text, editor.source));
    final after = fingerprintInAnyOrder(editor.source);
    expect(after, isNot(before));
    await tester.pass(3);
    editor.undo();
    expect(fingerprintInAnyOrder(editor.source), before);
    expect(editor.source.scenes.first.draft, text);
    expect(editor.draft('s1').value, text);
    editor.redo();
    expect(fingerprintInAnyOrder(editor.source), after);
    editor.undo();
    await tester.pass(3);
    expect(fingerprintInAnyOrder(server.model.source), before);
    await tester.close(editor);
  });

  testWidgets('verschobene Zeilen nehmen ihre Notizen mit', (tester) async {
    final editor = await tester.open(Device(ScriptServer(litPlay()), 'Leo'));
    editor.rewrite((page) {
      final parts = page.split('\n\n');
      return [parts[2], parts[0], parts[1], parts[3]].join('\n\n');
    });
    expect(lines(editor).where((l) => !l.contains('~')), [
      'c OTTO: Dann trink ihn schnell.',
      'a Ida deckt den Tisch.',
      'b IDA: Der Tee ist schon wieder kalt.',
      'd IDA: Kalter Tee wird nicht wärmer.',
    ]);
    expect(editor.source.notes.map((n) => n.target), ['c', 'l2']);
    await tester.close(editor);
  });

  testWidgets('eine geteilte Zeile behält ihre Kennung am größeren Stück', (
    tester,
  ) async {
    final editor = await tester.open(Device(ScriptServer(litPlay()), 'Leo'));
    editor.rewrite(
      (page) => page.replaceFirst(
        'Kalter Tee wird nicht wärmer.',
        'Kalter Tee\n\n(Sie seufzt.)\n\nIDA: wird nicht wärmer.',
      ),
    );
    expect(lines(editor).skip(5), [
      'm ~ Mikrofon 2 an',
      '+ IDA: Kalter Tee',
      '+ Sie seufzt.',
      'd IDA: wird nicht wärmer.',
      'l3 ~ Abendlicht',
    ]);
    await tester.close(editor);
  });

  testWidgets('ganz neu geschrieben bleiben die Einsätze an ihrer Stelle', (
    tester,
  ) async {
    final editor = await tester.open(Device(ScriptServer(litPlay()), 'Leo'));
    editor.rewrite(
      (_) => [
        for (var i = 1; i <= 8; i++) 'GAST: Satz Nummer $i ohne jeden Bezug.',
      ].join('\n\n'),
    );
    final now = lines(editor);
    expect(now.length, 12);
    expect(now.first, 'l1 ~ Morgenlicht');
    expect(now.last, 'l3 ~ Abendlicht');
    expect(now.indexOf('l2 ~ Klingel'), 5, reason: 'nach der Hälfte');
    expect(now.indexOf('m ~ Mikrofon 2 an'), 8);
    await tester.close(editor);
  });

  testWidgets('eine leere Szene und ein leerer Plan', (tester) async {
    final editor = await tester.open(Device(ScriptServer(litPlay()), 'Leo'));
    editor.rewrite((_) => 'IDA: Endlich.\nOTTO: Ja.', 's3');
    expect(lines(editor, 's3'), ['+ IDA: Endlich.', '+ OTTO: Ja.']);
    editor.updateScene('s3', draft: '???');
    applyStructure(editor, 's3', const StructurePlan(lines: []));
    expect(editor.source.scenes.last.draft, '???');
    applyStructure(editor, 'weg', planLocally('IDA: Ja.', editor.source));
    await tester.close(editor);
  });

  testWidgets(
    'angefangene leere Zeilen gehen erst mit, wenn sich etwas ändert',
    (tester) async {
      final play = litPlay();
      final editor = await tester.open(
        Device(
          ScriptServer(
            ScriptSource(
              productionId: 'tee',
              roles: play.roles,
              scenes: play.scenes,
              blocks: [
                ...play.blocks,
                line('x', 's1', '', ['ida']),
              ],
            ),
          ),
          'Leo',
        ),
      );
      editor.rewrite((page) => page);
      expect(editor.block('x').value, isNotNull);
      editor.rewrite((page) => '$page\n\nOTTO: Schluss.');
      expect(editor.block('x').value, isNull);
      expect(lines(editor).last, '+ OTTO: Schluss.');
      await tester.close(editor);
    },
  );

  group('Zufällige Szenen', () {
    const words = [
      'Tee',
      'kalt.',
      'Warum?',
      'Ida',
      'OTTO',
      'geht',
      'ab.',
      '(leise)',
      'Ja!',
      '–',
      'Licht:',
      'und',
      '...',
      'Nein',
      'REGIE:',
      'Szene',
      '2.',
      'IDA:',
      '„Gut“',
      '(',
      ')',
      '\n',
      '*',
      'Musik',
      'Ton:',
      '\n(Nebel:',
    ];
    ScriptSource play(Random random) {
      String text() => [
        for (var i = random.nextInt(9); i >= 0; i--)
          words[random.nextInt(words.length)],
      ].join(random.nextInt(8) == 0 ? '  ' : ' ');
      const roles = [
        SourceRole(id: 'ida', name: 'IDA'),
        SourceRole(id: 'otto', name: 'Otto'),
        SourceRole(id: 'fk', name: 'FRAU KLEIN'),
        SourceRole(id: 'g1', name: 'Gast 1'),
        SourceRole(id: 'd', name: 'Die drei Damen vom Grill & Co'),
        SourceRole(id: 'l', name: 'LICHT'),
      ];
      return ScriptSource(
        productionId: 'tee',
        roles: roles,
        scenes: teaPlay().scenes,
        blocks: [
          for (var i = random.nextInt(14); i > 0; i--)
            if (random.nextInt(10) case final dice)
              SourceBlock(
                id: 'b$i',
                sceneId: 's1',
                kind: switch (dice) {
                  < 6 => BlockKind.dialogue,
                  < 8 => BlockKind.direction,
                  _ => BlockKind.values[2 + random.nextInt(5)],
                },
                roles: dice > 5
                    ? const []
                    : switch (random.nextInt(8)) {
                        0 => const [],
                        1 => const ['ida', 'fk'],
                        _ => [roles[random.nextInt(roles.length)].id],
                      },
                text: random.nextInt(12) == 0 ? '' : text(),
              ),
        ],
      );
    }

    testWidgets('hin und zurück ohne Änderung erzeugt keine einzige Op', (
      tester,
    ) async {
      final random = Random(1);
      for (var run = 0; run < 300; run++) {
        final device = Device(ScriptServer(play(random)), 'Leo');
        final editor = await tester.open(device);
        final page = freeTextOf(editor.source, 's1');
        final before = texts(editor);
        applyStructure(editor, 's1', planLocally(page, editor.source));
        expect(texts(editor), before, reason: '$run\n$page');
        expect(editor.canUndo, isFalse, reason: '$run\n$page');
        await tester.close(editor);
        expect(device.sent, isEmpty);
      }
    });

    testWidgets(
      'umgeschrieben sagt sie danach, was dasteht, und nichts sonst geht verloren',
      (tester) async {
        final random = Random(2);
        for (var run = 0; run < 300; run++) {
          final server = ScriptServer(play(random));
          final editor = await tester.open(Device(server, 'Leo'));
          final cues = [
            for (final b in editor.source.blocks)
              if (b.kind.index > 1) b.id,
          ];
          final parts = freeTextOf(editor.source, 's1').split('\n\n');
          for (var i = random.nextInt(5); i >= 0; i--) {
            final at = random.nextInt(parts.length);
            switch (random.nextInt(6)) {
              case 0:
                parts[at] = 'NEUER $i: ${words[random.nextInt(8)]} so.';
              case 1:
                parts.insert(at, 'IDA: Noch ein Satz $i.');
              case 5:
                parts.insert(at, 'Ton: Geräusch $i.');
              case 2 when parts.length > 1:
                parts.removeAt(at);
              case 3:
                parts.insert(random.nextInt(parts.length), parts.removeAt(at));
              default:
                parts[at] += ' Wirklich.';
            }
          }
          final text = parts.join('\n\n');
          editor.updateScene('s1', draft: text);
          final before = fingerprintInAnyOrder(editor.source);
          final plan = planLocally(text, editor.source);
          expect(sameWords(text, plan), isTrue);
          applyStructure(editor, 's1', plan);
          String shown(BlockKind kind, List<String> who, String text) =>
              // An indent or a bracket that was there stays there.
              '${kind.name} ${who.map(roleName)} '
              '${(kind == BlockKind.direction ? bareDirection(text) : text).replaceAll(RegExp(r'\n +'), '\n')}';
          expect(
            [
              for (final b in editor.source.blocks)
                if (b.sceneId == 's1' &&
                    !cues.contains(b.id) &&
                    b.text.trim().isNotEmpty)
                  shown(b.kind, [
                    for (final id
                        in b.kind == BlockKind.dialogue
                            ? b.roles
                            : const <String>[])
                      editor.source.roles.firstWhere((r) => r.id == id).name,
                  ], trimmedLines(b.text)),
            ],
            [
              for (final l in plan.lines)
                if (l.text.isNotEmpty)
                  shown(
                    l.kind,
                    l.role == null
                        ? const []
                        : speakersNamed(l.role!, editor.source.roles),
                    l.text,
                  ),
            ],
            reason: '$run\n$text',
          );
          expect(
            [
              for (final b in editor.source.blocks)
                if (cues.contains(b.id)) b.id,
            ],
            cues,
            reason: 'Einsätze bleiben alle, in derselben Reihenfolge',
          );
          editor.undo();
          expect(fingerprintInAnyOrder(editor.source), before, reason: '$run');
          editor.redo();
          await tester.pass(2);
          expect(
            fingerprintInAnyOrder(server.model.source),
            fingerprintInAnyOrder(editor.source),
          );
          await tester.close(editor);
        }
      },
    );
  });

  testWidgets('was für eine Zeile zu lang ist, wird auf mehrere verteilt', (
    tester,
  ) async {
    final server = ScriptServer(litPlay());
    final editor = await tester.open(Device(server, 'Leo'));
    // Paragraphs, then one without any, then one without even a blank.
    final speech = [
      for (var i = 0; i < 9; i++) 'Der Tee „wird kalt.“ ' * 200,
    ].join('\n\n');
    final story = 'Es regnet „immer noch.“ ' * 1000;
    final noise = '${'a' * (lineTextLimit - 1)}\u{1F3AD}${'b' * 50}';
    String plain(String text) => text.replaceAll(RegExp(r'\s'), '');
    final before = [...editor.source.blocks];
    applyStructure(
      editor,
      's2',
      StructurePlan(
        lines: [
          StructuredLine(
            kind: BlockKind.dialogue,
            role: 'IDA & OTTO',
            text: speech,
          ),
          StructuredLine(kind: BlockKind.direction, text: story),
          StructuredLine(kind: BlockKind.direction, text: noise),
        ],
      ),
    );
    final now = [
      for (final block in editor.source.blocks)
        if (block.sceneId == 's2') block,
    ];
    expect(
      [for (final b in now) b.kind.name],
      [...List.filled(3, 'dialogue'), ...List.filled(4, 'direction')],
    );
    expect(now.every((b) => b.text.length <= lineTextLimit), isTrue);
    expect(now.map((b) => plain(b.text)).join(), plain(speech + story + noise));
    for (final block in now.take(3)) {
      expect(editor.speakersOf(block), 'IDA & OTTO');
      expect(block.text, startsWith('Der Tee'));
      expect(block.text, endsWith('kalt.“'));
    }
    expect(now[3].text, endsWith('noch.“'));
    expect(now[6].text, startsWith('\u{1F3AD}'));
    await tester.pass(3);
    editor.undo();
    expect(editor.source.blocks.map((b) => (b.id, b.text)), [
      for (final b in before) (b.id, b.text),
    ]);
    await tester.close(editor);
  });
}
