import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';

import 'script_editor_rebase_test.dart' show scribble;
import 'script_editor_session_fixture.dart';

/// [teaPlay], or an empty page, and a scene in which only somebody else
/// writes.
ScriptSource sharedPlay({required bool empty}) {
  final tea = empty ? const ScriptSource(productionId: 'tee') : teaPlay();
  return ScriptSource(
    productionId: tea.productionId,
    roles: [
      ...tea.roles,
      const SourceRole(id: 'z', name: 'ZOFE'),
    ],
    scenes: [
      ...tea.scenes,
      SourceScene(id: 'z', number: empty ? '1' : '4'),
    ],
    blocks: [
      ...tea.blocks,
      line('z1', 'z', 'Fremd.', ['z']),
    ],
  );
}

/// What is mine in the script.
String mine(ScriptEditorSession editor) {
  final all = editor.source;
  bool own(String id) => !id.startsWith('z');
  return fingerprintInAnyOrder(
    ScriptSource(
      productionId: all.productionId,
      roles: [...all.roles.where((r) => own(r.id))],
      scenes: all.scenes,
      blocks: [...all.blocks.where((b) => own(b.id))],
      notes: all.notes,
    ),
  );
}

void main() {
  /// Writes, goes back to the beginning and forth to the end, twice; the
  /// server answers, fails and passes on what others write all the while.
  Future<void> run(WidgetTester tester, int seed) async {
    final random = Random(seed);
    final server = ScriptServer(
      sharedPlay(empty: seed % 4 == 0),
      draft: seed % 3 == 0,
    );
    final device = Device(server, 'Leo')
      ..latency = Duration(milliseconds: random.nextInt(400));
    final editor = await tester.open(device);
    var foreign = 0;

    Future<void> meanwhile() async {
      switch (random.nextInt(10)) {
        case 0:
          device.trouble =
              Trouble.values[random.nextInt(Trouble.values.length)];
        case 1:
          device.trouble = Trouble.none;
        case 2:
          server.changeText('z1', 'Fremd ${++foreign}');
        case 3:
          server.change([
            BlockInsert(line('z-${++foreign}', 'z', 'Neu.'), 'z1'),
          ]);
        case < 7:
          await tester.pump(Duration(milliseconds: random.nextInt(900)));
        case 7:
          await tester.pass(random.nextInt(40) / 10);
      }
    }

    Future<void> type() async {
      final lines = editor.source.blocks.where((b) => !b.id.startsWith('z'));
      if (lines.isEmpty) return;
      final id = lines.elementAt(random.nextInt(lines.length)).id;
      editor.setEditing(id);
      for (var i = random.nextInt(12); i > 0; i--) {
        final text = editor.block(id).value!.text;
        editor.updateBlock(
          id,
          text: random.nextInt(6) == 0 && text.isNotEmpty
              ? text.substring(0, text.length - 1)
              : '$text${'Kalt. '[random.nextInt(6)]}',
        );
        await tester.pump(Duration(milliseconds: random.nextInt(300)));
      }
    }

    final start = mine(editor);
    if (seed % 4 == 0) {
      final scene = editor.insertScene(title: 'Anfang');
      editor.insertBlock(sceneId: scene, kind: BlockKind.dialogue);
      await type();
    }
    for (var i = 0; i < 25; i++) {
      random.nextInt(3) == 0
          ? await type()
          : scribble(random, editor, onlyNew: true);
      await meanwhile();
    }
    for (var round = 0; round < 2; round++) {
      final states = [mine(editor)];
      while (editor.canUndo) {
        editor.undo();
        states.add(mine(editor));
        await meanwhile();
        expect(mine(editor), states.last, reason: 'Lauf $seed: zurück');
      }
      expect(states.last, start, reason: 'Lauf $seed: am Anfang');
      while (editor.canRedo) {
        editor.redo();
        states.removeLast();
        expect(mine(editor), states.last, reason: 'Lauf $seed: vor');
        await meanwhile();
        expect(mine(editor), states.last, reason: 'Lauf $seed: danach');
      }
      expect(states, hasLength(1), reason: 'Lauf $seed: am Ende');
    }

    device.trouble = Trouble.none;
    editor.setEditing(null);
    // Nobody asks for it: everything goes out by itself.
    await tester.pass(50);
    expect(editor.conflicts, isEmpty);
    expect(editor.saveState, SaveState.saved);
    expect(fingerprint(editor.source), fingerprint(server.model.source));
    await tester.close(editor);
  }

  const count = int.fromEnvironment('runs', defaultValue: 100);
  const only = int.fromEnvironment('only', defaultValue: -1);
  if (only >= 0) {
    testWidgets('Lauf $only', (tester) => run(tester, only));
    return;
  }
  for (var from = 0; from < count; from += 20) {
    testWidgets('Zurück bis zum Anfang, vor bis zum Ende, ab $from', (
      tester,
    ) async {
      for (var seed = from; seed < from + 20; seed++) {
        await run(tester, seed);
      }
    });
  }
}
