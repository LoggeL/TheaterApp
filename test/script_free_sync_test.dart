import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/unsent_text.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';

import 'script_editor_session_fixture.dart';

void main() {
  late ScriptServer server;
  setUp(() => server = ScriptServer(teaPlay()));

  String there([String scene = 's2']) => server.model.scene(scene)!.draft;
  void theirs(String text, [String scene = 's2']) => server.change([
    UpdateOp(
      EntryType.scene,
      scene,
      rev: server.model.scene(scene)!.rev,
      set: {'draft': text},
    ),
  ], by: 'Ida');

  Future<void> type(
    WidgetTester tester,
    ScriptEditorSession editor,
    String text, [
    String scene = 's2',
  ]) async {
    for (final letter in text.split('')) {
      editor.updateScene(scene, draft: '${editor.draft(scene).value}$letter');
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  void expectSettled(ScriptEditorSession editor, Device device) {
    expect(editor.saveState, SaveState.saved);
    expect(device.hasUnsent, isFalse);
    expect(fingerprint(editor.source), fingerprint(server.model.source));
  }

  testWidgets(
    'Tippen ist ein Schritt, geht zusammen hinaus und rührt sonst nichts an',
    (tester) async {
      final device = Device(server, 'Leo'), editor = await tester.open(device);
      await tester.pass(1);
      var page = 0, others = 0, any = 0, structure = 0;
      editor.draft('s2').addListener(() => page++);
      editor.draft('s1').addListener(() => others++);
      editor.drafts.addListener(() => any++);
      editor.structure.addListener(() => structure++);
      await type(tester, editor, 'Es regnet.');
      expect((page, others, any), (10, 0, 10));
      expect(structure, 1, reason: 'nur beim ersten Zeichen wird sie frei');
      await tester.pass(2);
      final ops = [for (final b in device.sent) ...jsonList(b['ops'])];
      expect(ops.single, {
        'op': 'scene.update',
        'id': 's2',
        'rev': 1,
        'set': {'draft': 'Es regnet.'},
      });
      expect(editor.hasUnpublished, isFalse);
      expect(
        (await tester.during(editor.unpublishedChanges())).isEmpty,
        isTrue,
      );

      editor.undo();
      expect(editor.draft('s2').value, '');
      expect(editor.canUndo, isFalse);
      expect(structure, 2);
      editor.redo();
      expect(editor.draft('s2').value, 'Es regnet.');
      // A pause begins a new step.
      await tester.pass(3);
      await type(tester, editor, ' Und wie.');
      editor.undo();
      expect(editor.draft('s2').value, 'Es regnet.');
      await tester.pass(2);
      expect(there(), 'Es regnet.');
      expectSettled(editor, device);
      await tester.close(editor);
    },
  );

  testWidgets(
    'Eine neue Szene kann mit freiem Text kommen, gelöscht nimmt sie ihn mit und bringt ihn zurück',
    (tester) async {
      final device = Device(server, 'Leo'), editor = await tester.open(device);
      final id = editor.insertScene(after: 's1', draft: 'IDA: Endlich.');
      await tester.pass(2);
      expect(there(id), 'IDA: Endlich.');
      editor.deleteScene(id);
      await tester.pass(2);
      expect(server.model.scene(id), isNull);
      editor.undo();
      expect(editor.draft(id).value, 'IDA: Endlich.');
      await tester.pass(2);
      expect(there(id), 'IDA: Endlich.');
      expectSettled(editor, device);
      await tester.close(editor);
    },
  );

  for (final keepMine in [true, false]) {
    testWidgets(
      'Auf zwei Geräten verschieden: beide zur Wahl, behalten: $keepMine',
      (tester) async {
        final device = Device(server, 'Leo'),
            editor = await tester.open(device);
        await tester.pass(1);
        editor.updateScene('s2', draft: 'Es regnet.');
        theirs('Die Sonne scheint.');
        await tester.pass(4);
        final conflict = editor.textConflicts.single;
        expect(
          (conflict.type, conflict.entry, conflict.field),
          (EntryType.scene, 's2', 'draft'),
        );
        expect(
          (conflict.mine, conflict.theirs, conflict.by),
          ('Es regnet.', 'Die Sonne scheint.', 'Ida'),
        );
        expect(conflict.where, 'Szene 2 – Der Gast');
        // The page goes on showing one's own, and writing goes on there.
        expect(editor.draft('s2').value, 'Es regnet.');
        await type(tester, editor, ' Und wie.');
        await tester.pass(2);
        expect(there(), 'Die Sonne scheint.');
        expect(editor.textConflicts.single.mine, 'Es regnet. Und wie.');
        editor.resolveText(editor.textConflicts.single.id, keepMine: keepMine);
        await tester.pass(3);
        expect(
          there(),
          keepMine ? 'Es regnet. Und wie.' : 'Die Sonne scheint.',
        );
        expect(editor.draft('s2').value, there());
        expectSettled(editor, device);
        await tester.close(editor);
      },
    );
  }

  testWidgets('Was andere schreiben, kommt an und meldet nur diese Seite', (
    tester,
  ) async {
    final device = Device(server, 'Leo'), editor = await tester.open(device);
    await tester.pass(1);
    theirs('Die Sonne');
    await tester.pass(6);
    var page = 0, structure = 0;
    editor.draft('s2').addListener(() => page++);
    editor.structure.addListener(() => structure++);
    theirs('Die Sonne scheint.');
    await tester.pass(6);
    expect(editor.draft('s2').value, 'Die Sonne scheint.');
    expect((page, structure), (1, 0));
    // Undoing something of one's own leaves it alone.
    editor.updateScene('s2', summary: 'Wetter');
    theirs('Der Mond scheint.');
    await tester.pass(4);
    editor.undo();
    await tester.pass(2);
    expect(there(), 'Der Mond scheint.');
    expectSettled(editor, device);
    await tester.close(editor);
  });

  testWidgets('Übersteht den Neustart ohne Verbindung', (tester) async {
    final device = Device(server, 'Leo'), editor = await tester.open(device);
    await tester.pass(1);
    for (var i = 1; i <= 30; i++) {
      editor.updateScene('s2', draft: 'Seite ' * i);
      await tester.pass(1.5);
    }
    final log = device.stored.entries
        .where((e) => !e.key.startsWith('unsent/'))
        .map((e) => e.value)
        .where((v) => v.contains('Seite '));
    expect(
      log.fold<int>(0, (sum, v) => sum + 'Seite '.allMatches(v).length),
      lessThan(70),
      reason: 'nur der letzte Stand liegt auf dem Gerät',
    );
    device.trouble = Trouble.offline;
    editor.updateScene('s2', draft: 'Offen.');
    editor.updateScene('s1', draft: 'Auch offen.');
    await tester.pass(2);
    expect(editor.saveState, SaveState.offline);
    final shown = fingerprint(editor.source);
    await tester.close(editor);

    final again = device.restarted()..trouble = Trouble.offline;
    final next = await tester.open(again);
    expect(fingerprint(next.source), shown);
    await tester.pass(2);
    again.trouble = Trouble.none;
    await tester.pass(40);
    expect((there('s1'), there()), ('Auch offen.', 'Offen.'));
    expectSettled(next, again);
    await tester.close(next);
    // And once more from what is stored.
    final last = again.restarted()..trouble = Trouble.offline;
    final third = await tester.open(last);
    expect(fingerprint(third.source), fingerprint(server.model.source));
    await tester.close(third);
  });

  testWidgets('Zwei Fassungen überstehen den Neustart auch', (tester) async {
    final device = Device(server, 'Leo'), editor = await tester.open(device);
    await tester.pass(1);
    editor.updateScene('s2', draft: 'Es regnet.');
    theirs('Die Sonne scheint.');
    await tester.pass(4);
    expect(editor.textConflicts, hasLength(1));
    await tester.close(editor);
    final next = await tester.open(device.restarted());
    await tester.pass(2);
    expect(next.textConflicts.single.mine, 'Es regnet.');
    expect(next.textConflicts.single.theirs, 'Die Sonne scheint.');
    await tester.close(next);
  });

  testWidgets('Ohne Netz frei gemacht: der Server erfährt, seit wann', (
    tester,
  ) async {
    final device = Device(server, 'Leo'), editor = await tester.open(device);
    await tester.pass(1);
    final known = server.model.seq;
    List<int> bases(Device of) => [
      for (final batch in of.sent)
        if (jsonEncode(batch['ops']).contains('"draft":"'))
          intValue(batch['base']),
    ];
    device.trouble = Trouble.offline;
    // This goes out first, and with its answer the device hears of the rest.
    editor.updateScene('s1', title: 'Im Regen');
    await tester.pass(2);
    editor.updateScene('s2', draft: 'Es regnet.');
    await tester.pass(2);
    await tester.close(editor);
    server.changeText('b5', 'Das war vorher anders.');
    final again = device.restarted()..trouble = Trouble.offline;
    final next = await tester.open(again);
    await type(tester, next, ' Und wie.');
    again.trouble = Trouble.none;
    await tester.pass(40);
    expect(there(), 'Es regnet. Und wie.');
    expect(bases(again), [known]);
    expectSettled(next, again);
    // Once the server has it, typing on is nothing special.
    await type(tester, next, ' Sehr.');
    await tester.pass(2);
    expect(bases(again).last, greaterThan(known));
    // Neither is a scene somebody makes free with everything in view.
    final now = server.model.seq;
    next.updateScene('s1', draft: 'Auch hier.');
    await tester.pass(2);
    expect(bases(again).last, now);
    expectSettled(next, again);
    await tester.close(next);
  });

  testWidgets('Eigene Zeilen zählen dabei nicht als neu', (tester) async {
    final device = Device(server, 'Leo'), editor = await tester.open(device);
    await tester.pass(1);
    device.trouble = Trouble.offline;
    editor.insertBlock(sceneId: 's2', kind: BlockKind.direction, text: 'Ah.');
    await tester.pass(2);
    editor.updateScene('s2', draft: 'Es regnet.');
    // Whoever changed something was elsewhere.
    server.changeText('b1', 'Das war vorher anders.');
    device.trouble = Trouble.none;
    await tester.pass(40);
    final sent = {
      for (final batch in device.sent) textValue(batch['batchId']): batch,
    };
    expect(sent, hasLength(2));
    expect(sent.values.last['base'], server.model.seq - 1);
    expectSettled(editor, device);
    await tester.close(editor);
  });

  group('Ein alter freier Text sagt dem Server, wie alt er ist', () {
    /// The `base` of the last batch that brought the free text [text].
    int baseOf(Device device, String text) => intValue(
      device.sent.lastWhere(
        (batch) => jsonEncode(batch['ops']).contains('"draft":"$text"'),
      )['base'],
    );

    testWidgets('Gliedern rückgängig', (tester) async {
      const page = 'Es klopft.\\n\\nGAST: Störe ich? Nein?';
      theirs(jsonDecode('"$page"') as String);
      final device = Device(server, 'Leo'), editor = await tester.open(device);
      await tester.pass(1);
      final plan = planLocally(editor.draft('s2').value, editor.source);
      expect(applyStructure(editor, 's2', plan), isTrue);
      await tester.pass(2);
      expect(there(), '');
      final lines = server.model.seq;
      // Nothing that matters to it, then something that does, both seen here.
      server.changeText('b1', 'Woanders.');
      await tester.pass(6);
      final last = server.model.linesOf('s2').last;
      server.changeText(last, 'Störe ich? NEU.');
      await tester.pass(6);
      expect(
        editor.source.blocks.firstWhere((b) => b.id == last).text,
        'Störe ich? NEU.',
      );
      editor.undo();
      await tester.pass(2);
      expect(baseOf(device, page), lines + 1);
      // Once it is there, it is known like everything else.
      editor.updateScene('s2', draft: 'Es klopft. Oder?');
      await tester.pass(2);
      expect(baseOf(device, 'Es klopft. Oder?'), server.model.seq - 1);
      expectSettled(editor, device);
      await tester.close(editor);
    });

    testWidgets('Frei machen, rückgängig und wiederholen', (tester) async {
      final device = Device(server, 'Leo'), editor = await tester.open(device);
      await tester.pass(1);
      editor.updateScene('s2', draft: 'Es klopft.');
      await tester.pass(2);
      editor.undo();
      await tester.pass(2);
      final back = server.model.seq;
      server.changeText('b5', 'Es klopft. NEU.');
      await tester.pass(6);
      editor.redo();
      await tester.pass(2);
      expect(baseOf(device, 'Es klopft.'), back);
      // Another text is a new one.
      editor.updateScene('s2', draft: '');
      await tester.pass(2);
      editor.updateScene('s2', draft: 'Ganz neu.');
      await tester.pass(2);
      expect(baseOf(device, 'Ganz neu.'), server.model.seq - 1);
      expectSettled(editor, device);
      await tester.close(editor);
    });
  });

  testWidgets('Gelöscht und zurück, während jemand gliedert', (tester) async {
    theirs('TOM: Nein.');
    final device = Device(server, 'Leo'), editor = await tester.open(device);
    await tester.pass(1);
    device.trouble = Trouble.offline;
    editor.deleteScene('s2');
    editor.undo();
    await tester.pass(3);
    theirs('');
    device.trouble = Trouble.none;
    await tester.pass(40);
    expect(there(), 'TOM: Nein.');
    expect(editor.hasChoices, isFalse);
    expectSettled(editor, device);
    await tester.close(editor);
  });

  testWidgets('Die Szene ist weg: der Text bleibt', (tester) async {
    final device = Device(server, 'Leo'), editor = await tester.open(device);
    await tester.pass(1);
    device.trouble = Trouble.offline;
    editor.updateScene('s2', draft: 'Es regnet.');
    server.change([
      const BlockDelete(['b5', 'b6']),
      const SceneDelete('s2'),
    ]);
    await tester.pass(1);
    device.trouble = Trouble.none;
    await tester.pass(40);
    expect(editor.textConflicts.single.mine, 'Es regnet.');
    expect(editor.textConflicts.single.theirs, isNull);
    await tester.close(editor);
  });

  testWidgets('Eingefügtes verschwindet nicht unter dem freien Text', (
    tester,
  ) async {
    final editor = await tester.open(Device(server, 'Leo'));
    editor.updateScene('s3', draft: 'Alles offen.');
    editor.updateScene('s3', title: '');
    final before = editor.source.scenes.length;
    final loose = editor.insertParsed(
      editor.parse('IDA: Hallo.\nOTTO: Ja.'),
      sceneId: 's3',
    );
    final into = editor.block(loose.first).value!.sceneId;
    expect(into, isNot('s3'));
    expect(editor.source.scenes.last.id, into);
    editor.insertParsed(
      editor.parse('Szene 1: Neu\nIDA: Hallo.\nSzene 2: Noch eine\nIDA: Ja.'),
      sceneId: 's3',
    );
    expect(editor.source.scenes.length, before + 3);
    final page = editor.source.scenes.firstWhere((s) => s.id == 's3');
    expect((page.title, page.draft), ('', 'Alles offen.'));
    expect(editor.source.blocks.where((b) => b.sceneId == 's3'), isEmpty);
    await tester.close(editor);
  });

  test('Nicht gesendeter freier Text steht bei seiner Szene', () {
    expect(
      unsentText(const [
        UpdateOp(EntryType.scene, 's2', set: {'draft': 'Es regnet.\nUnd wie.'}),
      ], script: server.model),
      'Szene 2 – Der Gast\nEs regnet.\nUnd wie.',
    );
  });

  test('In der Datei der Szene fehlt er, solange er leer ist', () {
    const scene = SourceScene(id: 's', number: '1');
    expect(
      jsonDecode(jsonEncode(SceneInsert(scene, null).toJson())),
      isNot(contains('draft')),
    );
    final written = SceneInsert(scene.copyWith(draft: 'Es regnet.'), null);
    expect(jsonMap(written.toJson())['draft'], 'Es regnet.');
    expect(
      (ScriptOp.fromJson(jsonMap(jsonDecode(jsonEncode(written.toJson()))))
              as SceneInsert)
          .scene
          .draft,
      'Es regnet.',
    );
  });
}
