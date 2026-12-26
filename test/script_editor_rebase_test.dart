import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';

import 'script_editor_session_fixture.dart';

/// Does something an author might do, whatever comes to hand: with [onlyNew]
/// no undo and redo, and nothing to what starts with a 'z'.
void scribble(
  Random random,
  ScriptEditorSession editor, {
  bool onlyNew = false,
}) {
  T? pick<T>(List<T> list) =>
      list.isEmpty ? null : list[random.nextInt(list.length)];
  final all = editor.source;
  bool mine(String id) => !onlyNew || !id.startsWith('z');
  final source = ScriptSource(
    productionId: all.productionId,
    roles: [...all.roles.where((r) => mine(r.id))],
    scenes: [...all.scenes.where((s) => mine(s.id))],
    blocks: [...all.blocks.where((b) => mine(b.id))],
    notes: [
      // A note whose line is gone cannot come back.
      for (final n in all.notes)
        if (!onlyNew || all.blocks.any((b) => b.id == n.target)) n,
    ],
  );
  final block = pick(source.blocks), scene = pick(source.scenes);
  final role = pick(source.roles), note = pick(source.notes);
  final other = pick(source.blocks), otherScene = pick(source.scenes);
  final after = random.nextInt(4) == 0 ? null : other?.id;
  final word = 'w${random.nextInt(1000)}';
  switch (random.nextInt(37)) {
    case < 8 when block != null:
      editor.updateBlock(
        block.id,
        text: random.nextInt(3) == 0 ? word : '${block.text} $word',
      );
    case 8 || 9 when scene != null:
      editor.insertBlock(
        sceneId: scene.id,
        after: after,
        kind: BlockKind.dialogue,
        roles: [?role?.id],
        text: word,
      );
    case 10 when block != null:
      editor.updateBlock(block.id, kind: pick(BlockKind.values));
    case 11 when block != null && role != null:
      editor.updateBlock(block.id, roles: [role.id]);
    case 12 when block != null:
      editor.updateBlock(block.id, microphone: '${random.nextInt(9)}');
    case 13 when block != null:
      editor.splitBlock(block.id, random.nextInt(block.text.length + 1));
    case 14 when block != null:
      editor.mergeWithPrevious(block.id);
    case 15 || 16 when block != null && scene != null:
      editor.moveBlocks(
        {block.id, if (random.nextBool()) other!.id}.toList(),
        sceneId: scene.id,
        after: after,
      );
    case 17 when block != null:
      editor.deleteBlocks({block.id, other!.id}.toList());
    case 18:
      editor.insertScene(after: scene?.id, title: word);
    case 19 when block != null:
      editor.splitScene(block.id);
    case 20 when scene != null:
      editor.updateScene(scene.id, title: word, status: SceneStatus.draft);
    case 21 when scene != null:
      editor.moveScene(scene.id, after: otherScene!.id);
    case 22 when scene != null && source.scenes.length > 2:
      editor.deleteScene(scene.id);
    case 23 when scene != null:
      scene.parked
          ? editor.unparkScene(scene.id, after: otherScene!.id)
          : editor.parkScene(scene.id);
    case 24 when block != null:
      editor.parkBlocks([block.id]);
    case 25:
      final id = editor.roleNamed('ROLLE ${random.nextInt(6)}');
      if (block != null) editor.updateBlock(block.id, roles: [id]);
    case 26 when role != null:
      editor.updateRole(role.id, name: 'NAME ${random.nextInt(6)}');
    case 27 when role != null:
      editor.mergeRoles(from: role.id, into: pick(source.roles)!.id);
    case 28 when role != null:
      editor.deleteRole(role.id);
    case 29 when block != null:
      editor.addNote(on: NoteTarget.block, target: block.id, text: word);
    case 30 when note != null:
      random.nextBool()
          ? editor.updateNote(note.id, text: word, done: true)
          : editor.deleteNote(note.id);
    case 31:
      editor.setEditing(block?.id);
    case 32:
      editor.renumberScenes();
    case 33 when !onlyNew:
      editor.redo();
    case 34 || 35 when scene != null:
      editor.updateScene(
        scene.id,
        draft: scene.isFree
            ? '${scene.draft}\n\nIDA: $word'
            : '${freeTextOf(source, scene.id)} $word',
      );
    case 36 when scene != null && scene.isFree:
      applyStructure(editor, scene.id, planLocally(scene.draft, source));
    default:
      if (!onlyNew) editor.undo();
  }
}

void main() {
  Future<void> run(WidgetTester tester, int seed) async {
    final random = Random(seed);
    final server = ScriptServer(teaPlay(), draft: seed.isEven);
    final devices = [Device(server, 'Leo'), Device(server, 'Ida')];
    final editors = [for (final d in devices) await tester.open(d)];

    void check(ScriptEditorSession editor) {
      final source = editor.source;
      final scenes = {for (final s in source.scenes) s.id};
      final roles = {for (final r in source.roles) r.id};
      for (final b in source.blocks) {
        expect(scenes, contains(b.sceneId));
        expect(roles.containsAll(b.roles), isTrue);
        expect(b.kind == BlockKind.dialogue || b.roles.isEmpty, isTrue);
        expect(editor.block(b.id).value, same(b));
      }
      expect(
        {for (final b in source.blocks) b.id}.length,
        source.blocks.length,
      );
    }

    for (var step = 0; step < 60; step++) {
      final i = random.nextInt(2);
      switch (random.nextInt(14)) {
        case 0:
          devices[i].trouble = random.nextBool()
              ? Trouble.offline
              : Trouble.lostAnswer;
        case 1 || 2:
          devices[i].trouble = Trouble.none;
        case 3 when step.isEven:
          // The app is killed and started again.
          final old = devices[i], crashed = editors[i];
          devices[i] = old.restarted();
          old.active = false;
          crashed.dispose();
          editors[i] = await tester.open(devices[i]);
        case 4:
          await tester.pass(random.nextInt(50) / 10);
        default:
          scribble(random, editors[i]);
      }
      check(editors[i]);
      if (random.nextInt(3) == 0) {
        await tester.pump(Duration(milliseconds: random.nextInt(900)));
      }
    }

    for (final device in devices) {
      device.trouble = Trouble.none;
    }
    for (var round = 0; round < 20; round++) {
      await tester.pass(8);
      final open = [
        for (final e in editors)
          for (final c in e.conflicts) (e, c.id),
      ];
      final texts = [
        for (final e in editors)
          for (final c in e.textConflicts) (e, c),
      ];
      if (open.isEmpty && texts.isEmpty && round > 3) break;
      for (final (editor, text) in texts) {
        editor.resolveText(
          text.id,
          keepMine: text.theirs != null && random.nextBool(),
        );
      }
      for (final (editor, id) in open) {
        editor.resolveConflict(id, keepMine: random.nextBool());
      }
    }
    for (final editor in editors) {
      editor.setEditing(null);
    }
    // Nobody asks for it: everything goes out by itself.
    await tester.pass(40);
    for (final (i, editor) in editors.indexed) {
      expect(editor.conflicts, isEmpty, reason: 'Lauf $seed');
      expect(editor.textConflicts, isEmpty, reason: 'Lauf $seed');
      expect(editor.saveState, SaveState.saved, reason: 'Lauf $seed');
      expect(
        fingerprint(editor.source),
        fingerprint(server.model.source),
        reason: 'Lauf $seed, Gerät $i',
      );
      expect(devices[i].hasUnsent, isFalse, reason: 'Lauf $seed');
      await tester.close(editor);
    }
  }

  const only = int.fromEnvironment('only', defaultValue: -1);
  if (only >= 0) {
    testWidgets('Lauf $only', (tester) => run(tester, only));
    return;
  }
  const count = int.fromEnvironment('runs', defaultValue: 120);
  for (var from = 0; from < count; from += 20) {
    testWidgets('Zwei schreiben durcheinander, Läufe ab $from', (tester) async {
      for (var seed = from; seed < from + 20; seed++) {
        await run(tester, seed);
      }
    });
  }
}
