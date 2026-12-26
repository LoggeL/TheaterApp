import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';

import 'script_editor_session_fixture.dart';

/// Deleted and taken back more than once, while somebody else writes there.
void main() {
  late ScriptServer server;
  setUp(() => server = ScriptServer(teaPlay()));

  const old = 'Es war einmal.', newer = 'TOM: NEU.';

  void theirs() => server.change([
    UpdateOp(
      EntryType.scene,
      's2',
      rev: server.model.scene('s2')!.rev,
      set: {'draft': newer, 'summary': 'Neu.'},
    ),
    UpdateOp(
      EntryType.block,
      'b5',
      rev: server.model.block('b5')!.rev,
      set: {'text': 'Neue Zeile.'},
    ),
  ], by: 'Ida');

  /// What both have in the end: nothing of hers is gone, and as nobody else
  /// wrote anything new, nobody is asked.
  void expectAll(ScriptEditorSession editor, Device device) {
    for (final source in [server.model.source, editor.source]) {
      final scene = source.scenes.firstWhere((s) => s.id == 's2');
      expect(scene.draft, newer);
      expect(scene.summary, 'Neu.');
      expect(source.blocks.firstWhere((b) => b.id == 'b5').text, 'Neue Zeile.');
    }
    expect(editor.hasChoices, isFalse);
    expect(editor.saveState, SaveState.saved);
    expect(device.hasUnsent, isFalse);
    expect(fingerprint(editor.source), fingerprint(server.model.source));
  }

  Future<(ScriptEditorSession, Device)> begin(WidgetTester tester) async {
    server.change([
      UpdateOp(
        EntryType.scene,
        's2',
        rev: server.model.scene('s2')!.rev,
        set: {'draft': old, 'summary': 'Alt.'},
      ),
    ]);
    final device = Device(server, 'Leo'), editor = await tester.open(device);
    await tester.pass(1);
    expect(server.model.block('b5')!.sceneId, 's2');
    return (editor, device);
  }

  /// Deletes and takes it back, and the connection breaks just when that goes
  /// out: a batch of its own, whatever comes after.
  Future<void> breaksOff(
    WidgetTester tester,
    ScriptEditorSession editor,
    Device device,
    void Function(ScriptEditorSession) delete, [
    Trouble trouble = Trouble.offline,
  ]) async {
    final before = device.sent.length;
    delete(editor);
    editor.undo();
    while (device.sent.length == before) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    device.trouble = trouble;
    await tester.pass(3);
    expect(editor.saveState, isNot(SaveState.saved));
  }

  /// What is deleted: the scene with all that is in it, or only the line.
  final ways = <String, void Function(ScriptEditorSession)>{
    'Szene': (editor) => editor.deleteScene('s2'),
    'Zeile': (editor) => editor.deleteBlocks(['b5']),
  };

  for (final MapEntry(key: what, value: delete) in ways.entries) {
    group(what, () {
      testWidgets('zweimal ohne Netz, in zwei Paketen', (tester) async {
        final (editor, device) = await begin(tester);
        await breaksOff(tester, editor, device, delete);
        delete(editor);
        editor.undo();
        await tester.pass(3);
        theirs();
        device.trouble = Trouble.none;
        await tester.pass(40);
        expect({
          for (final batch in device.sent) textValue(batch['batchId']),
        }, hasLength(2));
        expectAll(editor, device);
        await tester.close(editor);
      });

      testWidgets('die Antwort auf das erste ging verloren', (tester) async {
        final (editor, device) = await begin(tester);
        await breaksOff(tester, editor, device, delete, Trouble.lostAnswer);
        // She writes in what is there again.
        theirs();
        delete(editor);
        editor.undo();
        await tester.pass(3);
        device.trouble = Trouble.none;
        await tester.pass(40);
        expectAll(editor, device);
        await tester.close(editor);
      });

      testWidgets('jedes für sich, das Löschen schon unterwegs', (
        tester,
      ) async {
        final (editor, device) = await begin(tester);
        device.trouble = Trouble.offline;
        for (var i = 0; i < 2; i++) {
          delete(editor);
          await tester.pass(3);
          editor.undo();
          await tester.pass(3);
        }
        theirs();
        device.trouble = Trouble.none;
        await tester.pass(40);
        expectAll(editor, device);
        await tester.close(editor);
      });

      testWidgets('auch nach einem Neustart', (tester) async {
        final (editor, device) = await begin(tester);
        await breaksOff(tester, editor, device, delete);
        for (var i = 0; i < 2; i++) {
          delete(editor);
          await tester.pass(.2);
          editor.undo();
          await tester.pass(3);
        }
        await tester.close(editor);
        theirs();
        final again = device.restarted(), next = await tester.open(again);
        await tester.pass(40);
        expectAll(next, again);
        await tester.close(next);
      });

      testWidgets('nach etwas anderem, beides wartet noch', (tester) async {
        final (editor, device) = await begin(tester);
        device.trouble = Trouble.offline;
        editor.updateScene('s1', title: 'Im Regen');
        await tester.pass(3);
        for (var i = 0; i < 2; i++) {
          delete(editor);
          editor.undo();
        }
        await tester.pass(3);
        theirs();
        device.trouble = Trouble.none;
        await tester.pass(40);
        expectAll(editor, device);
        await tester.close(editor);
      });

      testWidgets('das zweite Mal, während das erste ankommt', (tester) async {
        final (editor, device) = await begin(tester);
        await breaksOff(tester, editor, device, delete);
        theirs();
        // On its way, and nobody here knows yet what comes back with it.
        delete(editor);
        device.trouble = Trouble.none;
        await tester.pass(40);
        editor.undo();
        await tester.pass(40);
        expectAll(editor, device);
        await tester.close(editor);
      });

      testWidgets('das zweite Mal direkt nach der Rückkehr', (tester) async {
        final (editor, device) = await begin(tester);
        device.trouble = Trouble.offline;
        delete(editor);
        editor.undo();
        await tester.pass(3);
        theirs();
        device.trouble = Trouble.none;
        await tester.pass(40);
        expectAll(editor, device);
        delete(editor);
        await tester.pump(const Duration(milliseconds: 50));
        editor.undo();
        await tester.pass(40);
        expectAll(editor, device);
        await tester.close(editor);
      });

      testWidgets('gelöscht, zurück, gelöscht: dann erst wieder zurück', (
        tester,
      ) async {
        final (editor, device) = await begin(tester);
        device.trouble = Trouble.offline;
        delete(editor);
        editor.undo();
        delete(editor);
        await tester.pass(3);
        theirs();
        device.trouble = Trouble.none;
        await tester.pass(40);
        editor.undo();
        await tester.pass(40);
        expectAll(editor, device);
        await tester.close(editor);
      });

      testWidgets('ihr Text kommt mit dem ersten Löschen an', (tester) async {
        final (editor, device) = await begin(tester);
        theirs();
        delete(editor);
        await tester.pass(40);
        editor.undo();
        delete(editor);
        editor.undo();
        await tester.pass(40);
        expectAll(editor, device);
        await tester.close(editor);
      });

      testWidgets('dazwischen selbst geschrieben: beides ist noch da', (
        tester,
      ) async {
        final (editor, device) = await begin(tester);
        await breaksOff(tester, editor, device, delete);
        editor.updateBlock('b5', text: 'Meine Zeile.');
        if (what == 'Szene') editor.updateScene('s2', draft: 'EMMI: MEIN.');
        await tester.pass(3);
        delete(editor);
        editor.undo();
        await tester.pass(3);
        theirs();
        device.trouble = Trouble.none;
        await tester.pass(40);
        final all = [
          for (final conflict in editor.conflicts) conflict.toString(),
          for (final text in editor.textConflicts)
            '${text.mine} ${text.theirs}',
          for (final scene in editor.source.scenes) scene.draft,
          for (final block in editor.source.blocks) block.text,
          for (final scene in server.model.source.scenes) scene.draft,
          for (final block in server.model.source.blocks) block.text,
        ].join('\n');
        expect(all, contains('Neue Zeile.'));
        expect(all, contains('Meine Zeile.'));
        expect(all, contains(newer));
        if (what == 'Szene') expect(all, contains('EMMI: MEIN.'));
        expect(editor.hasChoices, isTrue);
        await tester.close(editor);
      });
    });
  }
}
