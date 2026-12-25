import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';

import 'script_editor_session_fixture.dart';

/// As the server says it when a play is not there any more.
const _gone = ApiException(
  'Nicht gefunden.',
  statusCode: 404,
  code: 'not_found',
);

void main() {
  String text(ScriptEditorSession editor, String id) =>
      editor.block(id).value!.text;

  group('Speichern', () {
    testWidgets('Getipptes gilt sofort und geht als ein Paket hinaus', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay());
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      expect(editor.saveState, SaveState.saved);
      var lines = 0, structure = 0, others = 0;
      editor.block('b2').addListener(() => lines++);
      editor.block('b3').addListener(() => others++);
      editor.structure.addListener(() => structure++);

      await tester.typeOn(editor, 'b2', ' Wieder.');
      expect(text(editor, 'b2'), 'Der Tee ist kalt. Wieder.');
      expect(lines, 8);
      expect(others + structure, 0);
      expect(editor.saveState, SaveState.saving);
      expect(device.sent, isEmpty);

      await tester.pass(1.5);
      expect(device.sent, hasLength(1));
      expect(device.sent.single['ops'], [
        {
          'op': 'block.update',
          'id': 'b2',
          'rev': 1,
          'set': {'text': 'Der Tee ist kalt. Wieder.'},
        },
      ]);
      expect(server.model.block('b2')!.text, 'Der Tee ist kalt. Wieder.');
      expect(editor.saveState, SaveState.saved);
      expect(editor.savedAt, isNotNull);
      expect(editor.hasUnpublished, isTrue);
      expect(lines, 8);
      expect(device.hasUnsent, isFalse);
      await tester.close(editor);
    });

    testWidgets('Wer lange tippt, speichert zwischendurch', (tester) async {
      final device = Device(ScriptServer(teaPlay()), 'Leo');
      final editor = await tester.open(device);
      await tester.typeOn(editor, 'b2', ' Bla' * 40);
      expect(device.sent, hasLength(greaterThanOrEqualTo(1)));
      expect(device.sent.length, lessThan(4));
      await tester.pass(2);
      expect(device.server.model.block('b2')!.text, text(editor, 'b2'));
      await tester.close(editor);
    });

    testWidgets('Eine Eingabe, die zurückgenommen ist, wird nicht gesendet', (
      tester,
    ) async {
      final device = Device(ScriptServer(teaPlay()), 'Leo');
      final editor = await tester.open(device);
      await tester.typeOn(editor, 'b2', 'xy');
      editor.undo();
      expect(text(editor, 'b2'), 'Der Tee ist kalt.');
      expect(editor.saveState, SaveState.saved);
      await tester.pass(2);
      expect(device.sent, isEmpty);
      await tester.close(editor);
    });

    testWidgets('Der leere Anfang eines leeren Stücks bleibt hier', (
      tester,
    ) async {
      ScriptServer empty() =>
          ScriptServer(const ScriptSource(productionId: 'leer'), draft: true);
      final server = empty(), device = Device(server, 'Leo');
      Future<(ScriptEditorSession, String)> begin() async {
        final editor = await tester.open(device);
        final scene = editor.insertScene();
        final line = editor.insertBlock(
          sceneId: scene,
          kind: BlockKind.dialogue,
        );
        return (editor, line);
      }

      var (editor, line) = await begin();
      expect(editor.saveState, SaveState.saved);
      editor.updateBlock(line, kind: BlockKind.direction);
      editor.updateBlock(line, text: 'x');
      expect(editor.saveState, SaveState.saving);
      editor.updateBlock(line, text: ' ');
      expect(editor.saveState, SaveState.saved);
      await tester.pass(8);
      await tester.close(editor);
      expect([device.sent, device.hasUnsent], [isEmpty, isFalse]);
      expect([server.model.seq, server.batches], [0, isEmpty]);

      // With the first word all of it goes out at once.
      (editor, line) = await begin();
      await tester.typeOn(editor, line, 'Es regnet.');
      await tester.pass(2);
      expect(device.sent, hasLength(1));
      expect(
        jsonList(device.sent.single['ops']).map((op) => op['op']),
        containsAll(['scene.insert', 'block.insert']),
      );
      expect(server.model.blocks.single.text, 'Es regnet.');
      await tester.close(editor);

      // So does anything else somebody does there.
      for (final act in <void Function(ScriptEditorSession)>[
        (editor) => editor.roleNamed('MARTA'),
        (editor) =>
            editor.updateScene(editor.source.scenes.single.id, title: 'A'),
        (editor) => editor.insertScene(after: editor.source.scenes.single.id),
        // Asked for, as before a scene is shared.
        (editor) => unawaited(editor.flush()),
      ]) {
        final server = empty(), device = Device(server, 'Leo');
        final editor = await tester.open(device);
        editor.insertBlock(
          sceneId: editor.insertScene(),
          kind: BlockKind.dialogue,
        );
        act(editor);
        await tester.pass(2);
        expect(server.model.sceneOrder, isNotEmpty);
        await tester.close(editor);
      }
    });

    testWidgets('Der leere Anfang weicht dem, was woanders geschrieben wird', (
      tester,
    ) async {
      final server = ScriptServer(
        const ScriptSource(productionId: 'leer'),
        draft: true,
      );
      final device = Device(server, 'Leo'), editor = await tester.open(device);
      editor.insertBlock(
        sceneId: editor.insertScene(),
        kind: BlockKind.dialogue,
      );
      // A figure alone is no place to write in.
      server.change([const RoleInsert(SourceRole(id: 'ida', name: 'IDA'))]);
      await tester.pass(4);
      expect(editor.source.roles, hasLength(1));
      expect(editor.source.scenes, hasLength(1));
      server.change([
        const SceneInsert(SourceScene(id: 's1', number: '1'), null),
      ]);
      await tester.pass(4);
      expect(editor.source.scenes.map((s) => s.id), ['s1']);
      expect(editor.source.blocks, isEmpty);
      expect(device.sent, isEmpty);
      editor.undo();
      await tester.pass(2);
      expect(server.model.sceneOrder, ['s1']);
      await tester.close(editor);
    });

    testWidgets('Nur ein Paket ist unterwegs', (tester) async {
      final device = Device(ScriptServer(teaPlay()), 'Leo')
        ..latency = const Duration(seconds: 2);
      final editor = await tester.open(device);
      await tester.pass(5);
      editor.updateBlock('b2', text: 'Eins');
      await tester.pass(1.5);
      expect(device.sent, hasLength(1));
      editor.updateBlock('b2', text: 'Zwei');
      await tester.pass(2);
      expect(device.sent, hasLength(1));
      await tester.pass(6);
      expect(device.sent, hasLength(2));
      expect(device.server.model.block('b2')!.text, 'Zwei');
      expect(editor.conflicts, isEmpty);
      await tester.close(editor);
    });

    testWidgets('Beim Schließen geht der Rest hinaus, kein Zeitgeber bleibt', (
      tester,
    ) async {
      final device = Device(ScriptServer(teaPlay()), 'Leo');
      final editor = await tester.open(device);
      editor.updateBlock('b2', text: 'Zum Schluss');
      await tester.close(editor);
      expect(device.server.model.block('b2')!.text, 'Zum Schluss');
      expect(device.hasUnsent, isFalse);
      final count = device.requests.length;
      await tester.pass(20);
      expect(device.requests, hasLength(count));
    });

    testWidgets('Unsichtbar wird gespeichert, aber nicht nachgesehen', (
      tester,
    ) async {
      final device = Device(ScriptServer(teaPlay()), 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      editor.updateBlock('b2', text: 'Weg');
      editor.visible = false;
      await tester.pass(1);
      expect(device.server.model.block('b2')!.text, 'Weg');
      final count = device.requests.length;
      await tester.pass(30);
      expect(device.requests, hasLength(count));
      device.server.changeText('b3', 'Neu von der Regie');
      editor.visible = true;
      await tester.pass(0.5);
      expect(text(editor, 'b3'), 'Neu von der Regie');
      await tester.close(editor);
    });
  });

  group('Ohne Verbindung', () {
    for (final trouble in [Trouble.offline, Trouble.lostAnswer]) {
      testWidgets('$trouble: nichts geht verloren, nichts kommt doppelt an', (
        tester,
      ) async {
        final server = ScriptServer(teaPlay());
        final device = Device(server, 'Leo');
        final editor = await tester.open(device);
        await tester.pass(1);
        device.trouble = trouble;
        final id = editor.insertBlock(
          sceneId: 's1',
          after: 'b2',
          kind: BlockKind.dialogue,
          roles: ['otto'],
          text: 'Neu.',
        );
        await tester.pass(2);
        expect(editor.saveState, SaveState.offline);
        expect(device.hasUnsent, isTrue);
        editor.updateBlock(id, text: 'Neu und länger.');
        await tester.pass(20);
        expect(editor.saveState, SaveState.offline);
        device.trouble = Trouble.none;
        await tester.pass(35);
        expect(editor.saveState, SaveState.saved);
        expect(server.model.linesOf('s1'), ['b1', 'b2', id, 'b3', 'b4']);
        expect(server.model.block(id)!.text, 'Neu und länger.');
        expect({for (final b in device.sent) b['batchId']}, hasLength(2));
        expect(server.applied, 2);
        expect(editor.conflicts, isEmpty);
        expect(fingerprint(editor.source), fingerprint(server.model.source));
        await tester.close(editor);
      });

      testWidgets('$trouble: ein Neustart sendet dasselbe Paket noch einmal', (
        tester,
      ) async {
        final server = ScriptServer(teaPlay());
        final first = Device(server, 'Leo');
        final crashed = await tester.open(first);
        await tester.pass(1);
        first.trouble = trouble;
        crashed.updateBlock('b2', text: 'Eins');
        final id = crashed.insertScene(after: 's1', title: 'Neue Szene');
        await tester.pass(2);
        crashed.updateBlock('b3', text: 'Zwei');
        await tester.pass(1);

        final again = first.restarted();
        crashed.dispose();
        // Offline it opens with everything that was written.
        again.trouble = Trouble.offline;
        final editor = await tester.open(again);
        expect(text(editor, 'b2'), 'Eins');
        expect(text(editor, 'b3'), 'Zwei');
        expect(editor.source.scenes[1].title, 'Neue Szene');
        await tester.pass(1);
        expect(editor.saveState, SaveState.offline);

        again.trouble = Trouble.none;
        await tester.pass(40);
        expect(editor.saveState, SaveState.saved);
        expect(again.sent.first['batchId'], first.sent.first['batchId']);
        expect(server.applied, 2);
        expect(server.model.block('b2')!.text, 'Eins');
        expect(server.model.block('b3')!.text, 'Zwei');
        expect(server.model.sceneOrder, ['s1', id, 's2', 's3']);
        expect(again.hasUnsent, isFalse);
        await tester.close(editor);
      });
    }

    testWidgets('Was gerade getippt ist, übersteht einen Absturz', (
      tester,
    ) async {
      final device = Device(ScriptServer(teaPlay()), 'Leo');
      final crashed = await tester.open(device);
      await tester.pass(1);
      crashed.updateBlock('b2', text: 'Mitten im Wort');
      await tester.pass(0.4);
      expect(device.sent, isEmpty);
      final again = device.restarted();
      crashed.dispose();
      device.active = false;
      final editor = await tester.open(again);
      expect(text(editor, 'b2'), 'Mitten im Wort');
      await tester.pass(3);
      expect(device.server.model.block('b2')!.text, 'Mitten im Wort');
      await tester.close(editor);
    });

    testWidgets('Ohne gespeicherte Fassung sagt das Öffnen, was los ist', (
      tester,
    ) async {
      final device = Device(ScriptServer(teaPlay()), 'Leo')
        ..trouble = Trouble.offline;
      expect(await tester.failure(tester.open(device)), isA<ApiException>());
    });

    testWidgets('Öffnen geht nach einem Neustart ohne den ganzen Text', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay());
      final first = Device(server, 'Leo');
      final editor = await tester.open(first);
      await tester.typeOn(editor, 'b2', ' Ja.');
      await tester.pass(3);
      // Not closed: only the changes are stored next to the source.
      final again = first.restarted();
      editor.dispose();
      server.changeText('b3', 'Unterdessen');
      final next = await tester.open(again);
      expect(text(next, 'b2'), 'Der Tee ist kalt. Ja.');
      await tester.pass(1);
      expect(text(next, 'b3'), 'Unterdessen');
      expect(again.requests.where((r) => r.path.endsWith('/source')), isEmpty);
      await tester.close(next);
    });
  });

  for (final again in [false, true]) {
    testWidgets('Geschrieben, während der erste Versuch nach '
        '${again ? 'einer Ablehnung' : 'einer Störung'} läuft, geht hinaus', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay());
      final device = Device(server, 'Leo')
        ..latency = const Duration(milliseconds: 300);
      final editor = await tester.open(device);
      // Noticed by a look for changes, with nothing on its way.
      if (again) {
        device.refusal = const ApiException('Nein.', statusCode: 403);
      } else {
        device.trouble = Trouble.offline;
      }
      await tester.pass(5);
      editor.updateBlock('b2', text: 'Der Tee ist weg.');
      expect(editor.saveState, again ? SaveState.failed : SaveState.offline);
      device
        ..trouble = Trouble.none
        ..refusal = null;
      final before = device.sent.length;
      while (device.sent.length == before) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      editor.updateBlock('b3', text: 'Der Zucker auch.');
      await tester.pass(5);
      expect(server.model.block('b3')!.text, 'Der Zucker auch.');
      expect(editor.saveState, SaveState.saved);
      expect(device.hasUnsent, isFalse);
      await tester.close(editor);
    });
  }

  group('Andere schreiben mit', () {
    testWidgets('Fremde Änderungen erscheinen, nur ihre Zeilen melden sich', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay());
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      var structure = 0, own = 0, foreign = 0;
      editor.structure.addListener(() => structure++);
      editor.block('b2').addListener(() => own++);
      editor.block('b3').addListener(() => foreign++);
      server.changeText('b3', 'Dann trink ihn langsam.');
      await tester.pass(3.5);
      expect(text(editor, 'b3'), 'Dann trink ihn langsam.');
      expect((structure, own, foreign), (0, 0, 1));
      server.change([
        const BlockMove(['b3'], 's2', null),
      ]);
      await tester.pass(3.5);
      expect((structure, own, foreign), (1, 0, 1));
      await tester.close(editor);
    });

    testWidgets('Verschiedene Felder derselben Zeile vertragen sich', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay());
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      server.change([
        const UpdateOp(EntryType.block, 'b2', rev: 1, set: {'microphone': '7'}),
      ]);
      editor.updateBlock('b2', text: 'Mein Text');
      await tester.pass(5);
      expect(editor.conflicts, isEmpty);
      expect(server.model.block('b2')!.text, 'Mein Text');
      expect(editor.block('b2').value!.microphone, '7');
      await tester.close(editor);
    });

    for (final keepMine in [true, false]) {
      testWidgets('Dasselbe Feld wird ein Konflikt, behalten: $keepMine', (
        tester,
      ) async {
        final server = ScriptServer(teaPlay());
        final device = Device(server, 'Leo');
        final editor = await tester.open(device);
        await tester.pass(1);
        editor.updateBlock('b2', text: 'Mein Text');
        server.changeText('b2', 'Ihr Text');
        await tester.pass(5);
        final conflict = editor.conflicts.single;
        expect(conflict.id, 'b2');
        expect(conflict.mine.text, 'Mein Text');
        expect(conflict.theirs!.text, 'Ihr Text');
        expect(text(editor, 'b2'), 'Mein Text');
        expect(server.model.block('b2')!.text, 'Ihr Text');

        // Writing on stays here, and so does the conflict after a restart.
        editor.updateBlock('b2', text: 'Mein längerer Text');
        await tester.pass(3);
        expect(server.model.block('b2')!.text, 'Ihr Text');
        final again = device.restarted();
        editor.dispose();
        final next = await tester.open(again);
        await tester.pass(1);
        expect(next.conflicts.single.mine.text, 'Mein längerer Text');
        expect(next.conflicts.single.theirs!.text, 'Ihr Text');

        next.resolveConflict('b2', keepMine: keepMine);
        await tester.pass(3);
        final expected = keepMine ? 'Mein längerer Text' : 'Ihr Text';
        expect(next.conflicts, isEmpty);
        expect(text(next, 'b2'), expected);
        expect(server.model.block('b2')!.text, expected);
        expect(again.hasUnsent, isFalse);
        await tester.close(next);
      });

      testWidgets('Gelöscht, während ich schreibe, behalten: $keepMine', (
        tester,
      ) async {
        final server = ScriptServer(teaPlay());
        final editor = await tester.open(Device(server, 'Leo'));
        await tester.pass(1);
        editor.updateBlock('b3', text: 'Mein Text');
        server.change([
          const BlockDelete(['b3']),
        ]);
        await tester.pass(5);
        expect(editor.conflicts.single.theirs, isNull);
        expect(text(editor, 'b3'), 'Mein Text');
        final next = editor.insertBlock(
          sceneId: 's1',
          after: 'b3',
          kind: BlockKind.direction,
          text: 'Dahinter',
        );
        await tester.pass(3);
        expect(server.model.linesOf('s1'), ['b1', 'b2', next, 'b4']);
        editor.resolveConflict('b3', keepMine: keepMine);
        await tester.pass(3);
        expect(server.model.linesOf('s1'), [
          'b1',
          'b2',
          if (keepMine) 'b3',
          next,
          'b4',
        ]);
        expect(fingerprint(editor.source), fingerprint(server.model.source));
        await tester.close(editor);
      });
    }

    testWidgets('Die Szene ist weg: der Text bleibt sichtbar und rettbar', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay());
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      final id = editor.insertBlock(
        sceneId: 's2',
        after: 'b6',
        kind: BlockKind.direction,
        text: 'Gerade erst geschrieben',
      );
      server.change([const SceneDelete('s2')]);
      await tester.pass(5);
      expect(editor.conflicts.single.id, id);
      expect(editor.block(id).value!.sceneId, 's1');
      editor.resolveConflict(id, keepMine: true);
      await tester.pass(3);
      expect(server.model.block(id)!.text, 'Gerade erst geschrieben');
      await tester.close(editor);
    });

    testWidgets('Auch die Zeile unter dem Cursor zeigt, was andere schreiben', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay());
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      editor.setEditing('b2');
      server.changeText('b2', 'Ihr Text');
      await tester.pass(4);
      expect(text(editor, 'b2'), 'Ihr Text');
      expect(editor.conflicts, isEmpty);
      server.change([
        const BlockDelete(['b2']),
      ]);
      await tester.pass(4);
      expect(editor.block('b2').value, isNull);

      // With something unsent in it, both stand to choose.
      editor.setEditing('b3');
      server.change([
        const UpdateOp(EntryType.block, 'b3', rev: 1, set: {'text': 'Ihrer'}),
      ], by: 'Ida');
      await tester.typeOn(editor, 'b3', '!');
      await tester.pass(4);
      final conflict = editor.conflicts.single;
      expect(conflict.mine.text, 'Dann trink ihn schnell.!');
      expect(conflict.theirs!.text, 'Ihrer');
      expect((conflict.by, conflict.byMe), ('Ida', false));
      editor.resolveConflict('b3', keepMine: false);
      expect(text(editor, 'b3'), 'Ihrer');
      await tester.typeOn(editor, 'b3', '!');
      await tester.pass(4);
      expect(editor.conflicts, isEmpty);
      expect(server.model.block('b3')!.text, 'Ihrer!');
      await tester.close(editor);
    });

    testWidgets('Was ein Feld nicht mitbekommen hat, überschreibt es nicht', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay());
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      server.changeText('b2', 'Ihr Text');
      await tester.pass(4);
      editor.writeText(
        EntryType.block,
        'b2',
        'text',
        'Der Tee ist kalt!',
        from: 'Der Tee ist kalt.',
      );
      final conflict = editor.conflicts.single;
      expect(conflict.mine.text, 'Der Tee ist kalt!');
      expect(conflict.theirs!.text, 'Ihr Text');
      await tester.pass(4);
      expect(server.model.block('b2')!.text, 'Ihr Text');
      await tester.close(editor);
    });

    testWidgets('Wer wo schreibt, ist zu sehen', (tester) async {
      final server = ScriptServer(teaPlay());
      final leo = await tester.open(Device(server, 'Leo'));
      final ida = await tester.open(Device(server, 'Ida'));
      ida.setEditing('b4');
      await tester.pass(7);
      expect(leo.others.single.name, 'Ida');
      expect(leo.others.single.blockId, 'b4');
      expect(ida.others.single.blockId, isNull);
      await tester.close(leo);
      await tester.close(ida);
    });

    testWidgets('Zwei legen gleichzeitig eine Ablage an', (tester) async {
      final server = ScriptServer(teaPlay());
      final leo = await tester.open(Device(server, 'Leo'));
      final ida = await tester.open(Device(server, 'Ida'));
      final a = leo.parkBlocks(['b2']), b = ida.parkBlocks(['b3']);
      await tester.pass(9);
      expect(a, isNot(b));
      expect(server.model.linesOf(a), ['b2']);
      expect(server.model.linesOf(b), ['b3']);
      // From now on both use the same one.
      expect(leo.parkBlocks(['b4']), ida.parkBlocks(['b5']));
      await tester.pass(9);
      for (final editor in [leo, ida]) {
        expect(fingerprint(editor.source), fingerprint(server.model.source));
        await tester.close(editor);
      }
    });

    testWidgets('Dieselbe neue Rolle bei zweien wird eine', (tester) async {
      final server = ScriptServer(teaPlay());
      final leo = await tester.open(Device(server, 'Leo'));
      final ida = await tester.open(Device(server, 'Ida'));
      await tester.pass(1);
      String line(ScriptEditorSession editor, String text) => editor.together(
        () => editor.insertBlock(
          sceneId: 's3',
          kind: BlockKind.dialogue,
          roles: [editor.roleNamed('Köchin')],
          text: text,
        ),
      );
      final a = line(leo, 'Suppe!'), b = line(ida, 'Kuchen!');
      await tester.pass(9);
      final role = server.model.named('KÖCHIN')!;
      expect(server.model.roles, hasLength(4));
      expect(server.model.block(a)!.roles, [role.id]);
      expect(server.model.block(b)!.roles, [role.id]);
      // Also what is written later under the own id.
      ida.updateRole(ida.roleNamed('Köchin'), actor: 'Berta');
      await tester.pass(6);
      for (final editor in [leo, ida]) {
        expect(fingerprint(editor.source), fingerprint(server.model.source));
        expect(editor.source.roles.last.actor, 'Berta');
        expect(editor.conflicts, isEmpty);
        await tester.close(editor);
      }
    });

    testWidgets('Derselbe Szenentitel: beide stehen zur Wahl', (tester) async {
      final server = ScriptServer(teaPlay());
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      editor.updateScene('s2', title: 'Besuch');
      server.change([
        const UpdateOp(
          EntryType.scene,
          's2',
          rev: 1,
          set: {'title': 'Störung'},
        ),
      ]);
      await tester.pass(4);
      // As with a line, one's own stays in sight.
      expect(editor.source.scenes[1].title, 'Besuch');
      final conflict = editor.textConflicts.single;
      expect((conflict.mine, conflict.theirs), ('Besuch', 'Störung'));
      expect(conflict.where, 'Szene 2 – Störung');
      expect(editor.saveState, SaveState.saved);
      editor.resolveText(conflict.id, keepMine: false);
      expect(editor.source.scenes[1].title, 'Störung');
      await tester.close(editor);
    });

    testWidgets('reset lädt neu und behält, was offen ist', (tester) async {
      final server = ScriptServer(teaPlay());
      final editor = await tester.open(Device(server, 'Leo'));
      final ida = await tester.open(Device(server, 'Ida'));
      await tester.pass(1);
      ida.updateBlock('b3', text: 'Vor der Rückkehr');
      await tester.pass(4);
      expect(text(editor, 'b3'), 'Vor der Rückkehr');
      ida.restore(1).ignore();
      await tester.pump(const Duration(milliseconds: 20));
      editor.updateBlock('b2', text: 'Noch offen');
      await tester.pass(8);
      expect(text(editor, 'b3'), 'Dann trink ihn schnell.');
      expect(text(editor, 'b2'), 'Noch offen');
      expect(server.model.block('b2')!.text, 'Noch offen');
      expect(text(ida, 'b2'), 'Noch offen');
      await tester.close(editor);
      await tester.close(ida);
    });
  });

  testWidgets('reset in der Antwort auf ein Paket: es ist gespeichert', (
    tester,
  ) async {
    final server = ScriptServer(teaPlay());
    final device = Device(server, 'Leo');
    final editor = await tester.open(device);
    await tester.pass(1);
    server
      ..changeText('b3', 'Von der Regie')
      ..batches.clear()
      ..resetSeq = server.model.seq
      ..applied = 0;
    final id = editor.insertBlock(
      sceneId: 's3',
      kind: BlockKind.direction,
      text: 'Einmal',
    );
    await tester.pass(1.3);
    expect(editor.saveState, SaveState.saved);
    expect(server.applied, 1);
    expect(server.model.linesOf('s3'), [id]);
    expect(text(editor, 'b3'), 'Von der Regie');
    expect(fingerprint(editor.source), fingerprint(server.model.source));
    await tester.close(editor);
  });

  testWidgets('Gelöschtes kommt zurück und wird gleich weiter geändert', (
    tester,
  ) async {
    final server = ScriptServer(teaPlay());
    final editor = await tester.open(Device(server, 'Leo'));
    editor.parkScene('s2');
    await tester.pass(2);
    editor.deleteScene('s2');
    await tester.pass(2);
    expect(server.model.scene('s2'), isNull);
    // Both in one go: put in again, and back to its place in the play.
    editor
      ..undo()
      ..undo();
    final before = fingerprint(editor.source);
    await tester.pass(4);
    expect(server.model.sceneOrder, ['s1', 's2', 's3']);
    expect(fingerprint(editor.source), before);
    expect(fingerprint(server.model.source), before);
    await tester.close(editor);
  });

  group('Wenn der Server ablehnt', () {
    testWidgets('Entzogenes Recht: verständlich, Eingaben bleiben', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay());
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.refusal = const ApiException('Verboten', statusCode: 403);
      editor.updateBlock('b2', text: 'Trotzdem');
      await tester.pass(2);
      expect(editor.saveState, SaveState.failed);
      expect(editor.problem, contains('nicht mehr bearbeiten'));
      expect(text(editor, 'b2'), 'Trotzdem');
      expect(device.hasUnsent, isTrue);
      // The script itself is no longer theirs to keep.
      expect(device.stored.keys.single, startsWith('unsent/'));
      device.refusal = null;
      await tester.during(editor.flush());
      expect(editor.saveState, SaveState.saved);
      expect(editor.problem, isNull);
      expect(server.model.block('b2')!.text, 'Trotzdem');
      await tester.pass(4);
      expect(device.stored.keys, contains('script_source:tee'));
      await tester.close(editor);
    });

    testWidgets('Der Entwurf ist gelöscht: lesbar, aufgehoben, Ruhe', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay(), draft: true);
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.refusal = _gone;
      editor.updateBlock('b2', text: 'Zu spät');
      await tester.pass(2);
      expect(editor.saveState, SaveState.failed);
      expect(editor.isDeleted, isTrue);
      expect(editor.problem, contains('gelöscht'));
      final count = device.requests.length;
      editor.updateBlock('b3', text: 'Noch später');
      editor.visible = false;
      await tester.pass(120);
      editor.visible = true;
      await tester.pass(120);
      expect(device.requests, hasLength(count));
      expect(editor.source.blocks[1].text, 'Zu spät');
      await tester.close(editor);

      // Only what they wrote stays on the device, to be read.
      expect(device.stored.keys.single, startsWith('unsent/script_lost:tee/'));
      final lost = jsonMap(jsonDecode(device.stored.values.single));
      expect(lost['text'], contains('Zu spät'));
      expect(lost['text'], contains('Noch später'));
    });

    testWidgets('Ein 404 von unterwegs heißt nicht gelöscht', (tester) async {
      final server = ScriptServer(teaPlay());
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      // Without the server's code: it is just being replaced.
      device.refusal = const ApiException('Keine Antwort.', statusCode: 404);
      editor.updateBlock('b2', text: 'Während des Neustarts');
      await tester.pass(5);
      expect(editor.saveState, SaveState.offline);
      expect(editor.isDeleted, isFalse);
      expect(device.unsent, contains('Während des Neustarts'));
      device.refusal = null;
      await tester.pass(30);
      expect(editor.saveState, SaveState.saved);
      expect(server.model.block('b2')!.text, 'Während des Neustarts');
      await tester.close(editor);
    });

    testWidgets('Gelöscht, bevor man es öffnet', (tester) async {
      final device = Device(ScriptServer(teaPlay(), draft: true), 'Leo')
        ..refusal = _gone;
      expect(
        await tester.failure(tester.open(device)),
        isA<ApiException>().having((e) => e.statusCode, 'Status', 404),
      );
    });

    testWidgets('Ein abgelehntes Paket geht in Teilen hinaus', (tester) async {
      final server = ScriptServer(teaPlay());
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      for (final id in ['b1', 'b2', 'b3', 'b4']) {
        editor.updateBlock(id, text: 'Neu $id');
      }
      // The server takes no more than one change at a time.
      final strict = _OneByOne(server);
      device.refusal = null;
      final other = Device(strict, 'Leo', stored: {...device.stored});
      device.dead = true;
      await tester.pass(0.5);
      other.stored.addAll(device.stored);
      device.active = false;
      editor.dispose();
      final next = await tester.open(other);
      for (final id in ['b1', 'b2', 'b3', 'b4']) {
        next.updateBlock(id, text: 'Neu $id!');
      }
      await tester.pass(6);
      expect(next.saveState, SaveState.saved);
      expect(strict.model.block('b1')!.text, 'Neu b1!');
      expect(strict.model.block('b4')!.text, 'Neu b4!');
      await tester.close(next);
    });

    testWidgets('Kontowechsel: nichts geht unter fremdem Namen hinaus', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay());
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      editor.updateBlock('b2', text: 'Von Leo');
      device.active = false;
      await tester.pass(2);
      expect(editor.saveState, SaveState.failed);
      expect(editor.problem, contains('nicht mehr angemeldet'));
      await tester.close(editor);
      expect(device.sent, isEmpty);

      final back = device.restarted();
      final next = await tester.open(back);
      await tester.pass(3);
      expect(server.model.block('b2')!.text, 'Von Leo');
      await tester.close(next);
    });
  });

  group('Veröffentlichen', () {
    testWidgets('Vergleich, neue Ausgabe, Verlauf', (tester) async {
      final server = ScriptServer(teaPlay());
      final editor = await tester.open(Device(server, 'Leo'));
      expect(editor.isDraft, isFalse);
      expect(editor.hasUnpublished, isFalse);
      expect(
        (await tester.during(editor.unpublishedChanges())).isEmpty,
        isTrue,
      );
      editor.addNote(on: NoteTarget.block, target: 'b2', text: 'Kürzen?');
      await tester.pass(2);
      expect(editor.hasUnpublished, isFalse);
      editor.updateBlock('b2', text: 'Der Tee war kalt.');
      final diff = await tester.during(editor.unpublishedChanges());
      expect(diff.changed.single.after.text, 'Der Tee war kalt.');
      expect(diff.roleIds, {'ida'});
      expect(editor.hasUnpublished, isTrue);

      final edition = await tester.during(editor.publish(note: ' Zweite '));
      expect(edition.edition, 2);
      expect(edition.note, 'Zweite');
      expect(editor.hasUnpublished, isFalse);
      final all = await tester.during(editor.editions());
      expect([for (final e in all) e.edition], [2, 1]);
      expect(all.last.by, 'Regie');
      final first = await tester.during(editor.edition(1));
      expect(first.blocks[1].text, 'Der Tee ist kalt.');
      expect(
        editor.compare(first, editor.source).changed.single.before.id,
        'b2',
      );

      await tester.during(editor.restore(1));
      expect(text(editor, 'b2'), 'Der Tee ist kalt.');
      expect(editor.hasUnpublished, isTrue);
      expect(editor.canUndo, isFalse);
      final backup = (await tester.during(editor.backups())).single;
      expect(
        (await tester.during(editor.backup(backup.backup))).blocks[1].text,
        'Der Tee war kalt.',
      );
      await tester.during(editor.restoreBackup(backup.backup));
      expect(text(editor, 'b2'), 'Der Tee war kalt.');
      await tester.close(editor);
    });

    testWidgets('Zurückgenommen heißt nicht mehr unveröffentlicht', (
      tester,
    ) async {
      final editor = await tester.open(Device(ScriptServer(teaPlay()), 'Leo'));
      editor.updateBlock('b2', text: 'Kurz anders');
      await tester.pass(3);
      editor.undo();
      await tester.pass(3);
      expect(editor.hasUnpublished, isTrue);
      expect(
        (await tester.during(editor.unpublishedChanges())).isEmpty,
        isTrue,
      );
      expect(editor.hasUnpublished, isFalse);
      await tester.close(editor);
    });

    testWidgets('Ohne Rolle geht es nicht', (tester) async {
      final server = ScriptServer(teaPlay());
      final editor = await tester.open(Device(server, 'Leo'));
      editor.insertBlock(sceneId: 's1', kind: BlockKind.dialogue, text: 'Wer?');
      expect(
        await tester.failure(tester.during(editor.publish())),
        isA<ApiException>().having((e) => e.code, 'code', 'missing_role'),
      );
      expect(editor.saveState, SaveState.saved);
      expect(server.editions, hasLength(1));
      await tester.close(editor);
    });

    testWidgets('Offline und mit offenem Konflikt geht es nicht', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay());
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      expect(
        await tester.failure(tester.during(editor.publish())),
        isA<ApiException>(),
      );
      device.trouble = Trouble.none;
      editor.updateBlock('b2', text: 'Meins');
      server.changeText('b2', 'Ihres');
      expect(
        await tester.failure(tester.during(editor.publish())),
        isA<ApiException>().having((e) => e.code, 'code', 'conflict'),
      );
      expect(server.editions, hasLength(1));
      await tester.close(editor);
    });
  });
}

/// Refuses every batch of more than one change.
class _OneByOne extends ScriptServer {
  _OneByOne(ScriptServer server) : super(server.model.source);
  @override
  Map<String, dynamic> handle(
    String member,
    String method,
    String path,
    Map<String, dynamic>? body,
  ) {
    if (path.endsWith('/ops') && (body!['ops'] as List).length > 1) {
      throw const ApiException('Zu groß', statusCode: 413);
    }
    return super.handle(member, method, path, body);
  }
}
