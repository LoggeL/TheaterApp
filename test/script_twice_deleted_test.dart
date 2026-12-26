import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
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

  group('Zeilen, die beim Löschen niemand sah, kommen mit zurück', () {
    SourceBlock copy(String id, String of, JsonMap set) => SourceBlock.fromJson(
      {...server.model.block(of)!.toJson(), 'id': id, ...set},
    );

    /// By what somebody else does, the lines of the scene in the end.
    final others = <String, (List<ScriptOp> Function(), List<String>)>{
      'eingefügt': (
        () => [
          BlockInsert(copy('neu', 'b6', {'text': 'Neu dazu.'}), 'b5'),
          BlockInsert(copy('neu2', 'b6', {'text': 'Auch.'}), 'neu'),
        ],
        ['b5', 'neu', 'neu2', 'b6'],
      ),
      'als erste eingefügt': (
        () => [
          BlockInsert(copy('neu', 'b5', {'kind': 'lighting'}), null),
        ],
        ['neu', 'b5', 'b6'],
      ),
      'hineinverschoben': (
        () => [
          const BlockMove(['b2'], 's2', 'b6'),
        ],
        ['b5', 'b6', 'b2'],
      ),
    };

    for (final MapEntry(key: how, value: (change, lines)) in others.entries) {
      void expectBack(ScriptEditorSession editor, Device device) {
        final own = [
          for (final id in server.model.linesOf('s2'))
            if (lines.contains(id)) id,
        ];
        expect(own, lines);
        expect(server.model.linesOf('s2'), hasLength(lines.length));
        expect(editor.saveState, SaveState.saved);
        expect(editor.hasChoices, isFalse);
        expect(device.hasUnsent, isFalse);
        expect(fingerprint(editor.source), fingerprint(server.model.source));
      }

      void theirs() => server.change(change(), by: 'Ida');

      testWidgets('$how, ohne Netz gelöscht und zurück', (tester) async {
        final (editor, device) = await begin(tester);
        final count = server.model.linesOf('s2').length;
        device.trouble = Trouble.offline;
        editor.deleteScene('s2');
        editor.undo();
        await tester.pass(3);
        theirs();
        device.trouble = Trouble.none;
        await tester.pass(40);
        expect(server.model.linesOf('s2').length, greaterThan(count));
        expectBack(editor, device);
        // Seen by now: deleting takes them along like all others.
        editor.deleteScene('s2');
        await tester.pass(3);
        expect(server.model.block(lines[1]), isNull);
        await tester.close(editor);
      });

      testWidgets('$how, das Paket war schon unterwegs', (tester) async {
        final (editor, device) = await begin(tester);
        await breaksOff(tester, editor, device, (e) => e.deleteScene('s2'));
        theirs();
        device.trouble = Trouble.none;
        await tester.pass(40);
        expectBack(editor, device);
        await tester.close(editor);
      });

      testWidgets('$how, zweimal gelöscht, nach einem Neustart', (
        tester,
      ) async {
        final (editor, device) = await begin(tester);
        await breaksOff(tester, editor, device, (e) => e.deleteScene('s2'));
        editor.deleteScene('s2');
        editor.undo();
        await tester.pass(3);
        await tester.close(editor);
        theirs();
        final again = device.restarted(), next = await tester.open(again);
        await tester.pass(40);
        expectBack(next, again);
        await tester.close(next);
      });

      testWidgets('$how, erst nach dem Speichern zurück', (tester) async {
        final (editor, device) = await begin(tester);
        theirs();
        editor.deleteScene('s2');
        await tester.pass(3);
        expect(server.model.scene('s2'), isNull);
        editor.undo();
        await tester.pass(3);
        expectBack(editor, device);
        await tester.close(editor);
      });
    }

    testWidgets('Was man selbst gelöscht hat, bleibt weg', (tester) async {
      final (editor, device) = await begin(tester);
      device.trouble = Trouble.offline;
      editor.deleteBlocks(['b6']);
      editor.deleteScene('s2');
      editor.undo();
      await tester.pass(3);
      server.changeText('b5', 'Neue Zeile.');
      device.trouble = Trouble.none;
      await tester.pass(40);
      expect(server.model.linesOf('s2'), ['b5']);
      expect(server.model.block('b5')!.text, 'Neue Zeile.');
      await tester.close(editor);
    });

    testWidgets('Gegliedert: der freie Text bleibt und sagt, wie alt er ist', (
      tester,
    ) async {
      final (editor, device) = await begin(tester);
      final known = server.model.seq;
      device.trouble = Trouble.offline;
      editor.deleteScene('s2');
      editor.undo();
      await tester.pass(3);
      server.change([
        BlockInsert(copy('neu', 'b5', {'text': old}), 'b6'),
        UpdateOp(
          EntryType.scene,
          's2',
          rev: server.model.scene('s2')!.rev,
          set: {'draft': ''},
        ),
      ], by: 'Ida');
      device.trouble = Trouble.none;
      await tester.pass(40);
      expect(server.model.scene('s2')!.draft, old);
      expect(server.model.linesOf('s2'), ['b5', 'b6', 'neu']);
      // The server puts into it what is new in the lines.
      final last = device.sent.last;
      expect(last['base'], known);
      expect(jsonMap(jsonList(last['ops']).single)['op'], 'scene.update');
      expect(editor.hasChoices, isFalse);
      expect(fingerprint(editor.source), fingerprint(server.model.source));
      await tester.close(editor);
    });
  });

  testWidgets('Was noch zu entscheiden ist, wird wieder gefragt', (
    tester,
  ) async {
    final (editor, device) = await begin(tester);
    device.trouble = Trouble.offline;
    editor.updateScene('s2', draft: 'EMMI: MEIN.');
    editor.updateBlock('b5', text: 'Meine Zeile.');
    await tester.pass(3);
    theirs();
    device.trouble = Trouble.none;
    await tester.pass(40);
    for (var i = 0; i < 2; i++) {
      final text = editor.textConflicts.single, line = editor.conflicts.single;
      expect((text.mine, text.theirs), ('EMMI: MEIN.', newer));
      expect(line.mine.text, 'Meine Zeile.');
      expect(line.theirs!.text, 'Neue Zeile.');
      expect(server.model.scene('s2')!.draft, newer);
      editor.deleteScene('s2');
      if (i == 1) await tester.pass(3);
      editor.undo();
      await tester.pass(40);
    }
    expect(editor.textConflicts, hasLength(1));
    expect(editor.conflicts, hasLength(1));
    // The page shows theirs by now, so the own one outlasts the scene.
    editor.deleteScene('s2');
    await tester.pass(40);
    expect(editor.conflicts, isEmpty);
    expect(editor.textConflicts.single.mine, 'EMMI: MEIN.');
    expect(editor.saveState, SaveState.saved);
    await tester.close(editor);
  });
}
