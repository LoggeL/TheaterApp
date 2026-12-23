import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';

import 'script_editor_session_fixture.dart';

const _note = SourceNote(
  id: 'n1',
  on: NoteTarget.block,
  target: 'b2',
  text: 'Pointe schärfen',
);

/// What the page of [editor] still offers of texts that were not taken over.
String offered(ScriptEditorSession editor) => [
  for (final c in editor.conflicts) ...[c.mine.text, ?c.theirs?.text],
  for (final t in editor.textConflicts) ...[t.mine, ?t.theirs],
].join('\n');

/// A conflict in short: 'field: mine / theirs', '-' without a place left.
String brief(TextConflict c) => '${c.field}: ${c.mine} / ${c.theirs ?? '-'}';

void main() {
  late ScriptServer server;

  void expectKept(ScriptEditorSession editor, List<String> texts) {
    final known =
        '${jsonEncode(server.model.source.toJson())}\n'
        '${offered(editor)}';
    for (final text in texts) {
      expect(known, contains(text));
    }
  }

  setUp(() => server = ScriptServer(teaPlay(notes: const [_note])));

  UpdateOp foreign(EntryType type, String id, Map<String, dynamic> set) =>
      UpdateOp(type, id, rev: 1, set: set);
  TextConflict on(ScriptEditorSession editor, String field) =>
      editor.textConflicts.singleWhere((c) => c.field == field);

  group('Ein Text ohne Platz', () {
    testWidgets('Die Szene wird gelöscht, während ich ihren Inhalt schreibe', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      editor.updateScene('s2', summary: 'Der Gast bringt Kuchen.');
      server.change([const SceneDelete('s2')]);
      await tester.pass(5);
      expectKept(editor, ['Der Gast bringt Kuchen.']);
      final kept = editor.textConflicts.single;
      expect(brief(kept), 'summary: Der Gast bringt Kuchen. / -');
      expect((kept.type, kept.where), (EntryType.scene, 'Szene 2 – Der Gast'));
      expect(editor.saveState, SaveState.saved);

      // It stays until somebody gives it up.
      editor.resolveText(kept.id, keepMine: true);
      expect(editor.textConflicts, hasLength(1));
      await tester.close(editor);
      final again = device.restarted();
      final next = await tester.open(again);
      await tester.pass(2);
      expect(next.textConflicts.single.where, 'Szene 2 – Der Gast');
      next.resolveText(next.textConflicts.single.id, keepMine: false);
      expect(next.textConflicts, isEmpty);
      await tester.pass(1);
      expect(again.hasUnsent, isFalse);
      await tester.close(next);
    });

    testWidgets('Die Notiz wird gelöscht, während ich sie ändere', (
      tester,
    ) async {
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      editor.updateNote('n1', text: 'Pointe ganz anders');
      server.change([const NoteDelete('n1')]);
      await tester.pass(5);
      expectKept(editor, ['Pointe ganz anders']);
      expect(editor.textConflicts.single.where, 'Szene 1 – Teestunde');
      await tester.close(editor);
    });

    testWidgets('Eine neue Notiz an einer gelöschten Zeile und Rolle', (
      tester,
    ) async {
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      editor
        ..addNote(on: NoteTarget.block, target: 'b3', text: 'Lauter!')
        ..addNote(on: NoteTarget.role, target: 'gast', text: 'Mit Hut')
        ..updateRole('gast', description: 'Hungrig');
      server.change([
        const BlockDelete(['b3', 'b6']),
        const RoleDelete('gast'),
      ]);
      await tester.pass(5);
      expect(editor.textConflicts.map(brief), {
        'text: Lauter! / -',
        'text: Mit Hut / -',
        'description: Hungrig / -',
      });
      expect(
        [for (final c in editor.textConflicts) c.where],
        ['Szene 1 – Teestunde', 'GAST', 'GAST'],
      );
      await tester.close(editor);
    });

    testWidgets('Die Zeile ist weg, und das Gerät kennt sie nicht mehr', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final offline = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      offline.updateBlock('b3', text: 'Trink aus!');
      await tester.pass(2);
      await tester.close(offline);
      server.change([
        const BlockDelete(['b3']),
      ]);
      // As after signing out and in again.
      device
        ..trouble = Trouble.none
        ..stored.removeWhere((key, _) => !key.startsWith('unsent/'));
      final editor = await tester.open(device);
      await tester.pass(3);
      expectKept(editor, ['Trink aus!']);
      expect(brief(editor.textConflicts.single), 'text: Trink aus! / -');
      await tester.close(editor);
    });

    testWidgets('Kommt die Szene zurück, gibt es wieder die Wahl', (
      tester,
    ) async {
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      editor.updateScene('s2', summary: 'Kuchen');
      final scene = server.model.scene('s2')!;
      server.change([const SceneDelete('s2')]);
      await tester.pass(5);
      expect(editor.textConflicts.single.theirs, isNull);
      server.change([SceneInsert(scene, 's1')]);
      await tester.pass(4);
      expect(editor.textConflicts.single.theirs, '');
      editor.resolveText(editor.textConflicts.single.id, keepMine: true);
      await tester.pass(3);
      expect(server.model.scene('s2')!.summary, 'Kuchen');
      expect(editor.textConflicts, isEmpty);
      await tester.close(editor);
    });

    testWidgets('Was ich selbst lösche, fragt niemand mehr', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      editor
        ..updateScene('s2', summary: 'Kuchen')
        ..updateNote('n1', text: 'Doch nicht')
        ..updateBlock('b3', text: 'Weg damit');
      await tester.pass(2);
      editor
        ..deleteScene('s2')
        ..deleteNote('n1')
        ..deleteBlocks(['b3']);
      server.change([
        foreign(EntryType.scene, 's2', {'summary': 'Torte'}),
        foreign(EntryType.note, 'n1', {'text': 'Oder doch'}),
        foreign(EntryType.block, 'b3', {'text': 'Bleibt!'}),
      ]);
      device.trouble = Trouble.none;
      await tester.pass(40);
      expect(editor.textConflicts, isEmpty);
      expect(editor.conflicts, isEmpty);
      expect(server.model.scene('s2'), isNull);
      expect(device.hasUnsent, isFalse);
      await tester.close(editor);
    });

    testWidgets('Aus einem gelöschten Entwurf kommt auch er mit', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      editor.updateScene('s2', summary: 'Der Gast bringt Kuchen.');
      server.change([const SceneDelete('s2')]);
      await tester.pass(5);
      device.refusal = const ApiException(
        'Produktion nicht gefunden.',
        statusCode: 404,
        code: 'not_found',
      );
      await tester.pass(5);
      expect(editor.isDeleted, isTrue);
      expect(
        device.unsent,
        contains('Szene 2 – Der Gast: Der Gast bringt Kuchen.'),
      );
      await tester.close(editor);
    });
  });

  group('Zwei Texte an derselben Stelle', () {
    testWidgets('Titel, Inhalt und Ort derselben Szene', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      editor.updateScene(
        's2',
        title: 'Besuch',
        summary: 'Mein Inhalt',
        setting: 'Mein Ort',
      );
      server.change([
        foreign(EntryType.scene, 's2', {
          'title': 'Störung',
          'summary': 'Ihr Inhalt',
          'setting': 'Ihr Ort',
        }),
      ]);
      await tester.pass(5);
      expectKept(editor, ['Besuch', 'Mein Inhalt', 'Mein Ort']);
      expect(editor.textConflicts.map(brief), {
        'title: Besuch / Störung',
        'summary: Mein Inhalt / Ihr Inhalt',
        'setting: Mein Ort / Ihr Ort',
      });
      // The page shows one's own, and writing goes on there.
      expect(editor.source.scenes[1].summary, 'Mein Inhalt');
      editor.updateScene('s2', summary: 'Mein Inhalt, länger');
      server.change([
        const UpdateOp(
          EntryType.scene,
          's2',
          rev: 9,
          set: {'summary': 'Ihrer, auch länger'},
        ),
      ]);
      await tester.pass(4);
      expect(
        brief(on(editor, 'summary')),
        'summary: Mein Inhalt, länger / Ihrer, auch länger',
      );
      expect(server.model.scene('s2')!.summary, 'Ihrer, auch länger');

      editor
        ..resolveText(on(editor, 'title').id, keepMine: true)
        ..resolveText(on(editor, 'summary').id, keepMine: true)
        ..resolveText(on(editor, 'setting').id, keepMine: false);
      expect(editor.textConflicts, isEmpty);
      await tester.pass(3);
      final scene = server.model.scene('s2')!;
      expect(
        (scene.title, scene.summary, scene.setting),
        ('Besuch', 'Mein Inhalt, länger', 'Ihr Ort'),
      );
      expect(fingerprint(editor.source), fingerprint(server.model.source));
      expect(device.hasUnsent, isFalse);
      await tester.close(editor);
    });

    testWidgets('Zwei Figurennotizen', (tester) async {
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      editor.updateRole('ida', description: 'Mürrisch');
      editor.updateRole('otto', description: 'Verfressen');
      server.change([
        foreign(EntryType.role, 'ida', {'description': 'Heiter'}),
        foreign(EntryType.role, 'otto', {'description': 'Hager'}),
      ]);
      await tester.pass(5);
      expectKept(editor, ['Mürrisch', 'Verfressen']);
      expect([for (final c in editor.textConflicts) c.where], ['IDA', 'OTTO']);
      await tester.close(editor);
    });

    testWidgets('Weitergeschrieben, während gesendet wird: nur ein Fall', (
      tester,
    ) async {
      final device = Device(server, 'Leo')
        ..latency = const Duration(seconds: 1);
      final editor = await tester.open(device);
      await tester.pass(3);
      editor.updateScene('s2', summary: 'Kuchen');
      server.change([
        foreign(EntryType.scene, 's2', {'summary': 'Torte'}),
      ]);
      await tester.pass(1.5);
      editor.updateScene('s2', summary: 'Nur Kekse');
      await tester.pass(12);
      expect(editor.textConflicts.map(brief), ['summary: Nur Kekse / Torte']);
      await tester.close(editor);
    });

    testWidgets('Dieselbe neue Rolle mit zwei Figurennotizen', (tester) async {
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      editor.updateRole(
        editor.roleNamed('Köchin'),
        description: 'Rußig',
        actor: 'Berta',
      );
      server.change([
        const RoleInsert(
          SourceRole(id: 'r9', name: 'KÖCHIN', description: 'Alt'),
        ),
      ]);
      await tester.pass(5);
      expectKept(editor, ['Rußig', 'Alt']);
      final conflict = editor.textConflicts.single;
      expect(brief(conflict), 'description: Rußig / Alt');
      // What the other one left empty is simply added.
      expect(server.model.role('r9')!.actor, 'Berta');
      editor.resolveText(conflict.id, keepMine: true);
      await tester.pass(3);
      expect(server.model.role('r9')!.description, 'Rußig');
      await tester.close(editor);
    });

    testWidgets('Der Name ist inzwischen vergeben', (tester) async {
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      editor.updateRole('gast', name: 'Wirt', actor: 'Berta');
      server.change([const RoleInsert(SourceRole(id: 'r9', name: 'WIRT'))]);
      await tester.pass(6);
      expect(brief(editor.textConflicts.single), 'name: WIRT / GAST');
      expect(server.model.role('gast')!.actor, 'Berta');
      editor
        ..dismissProblem()
        ..resolveText(editor.textConflicts.single.id, keepMine: true);
      expect(editor.problem, contains('WIRT'));
      expect(editor.textConflicts, hasLength(1));
      editor.resolveText(editor.textConflicts.single.id, keepMine: false);
      await tester.pass(3);
      expect(editor.textConflicts, isEmpty);
      expect(fingerprint(editor.source), fingerprint(server.model.source));
      await tester.close(editor);
    });

    testWidgets('Veröffentlichen geht erst nach der Entscheidung', (
      tester,
    ) async {
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      editor.updateScene('s2', title: 'Besuch');
      server.change([
        foreign(EntryType.scene, 's2', {'title': 'Störung'}),
      ]);
      await tester.pass(5);
      expect(
        await tester.failure(tester.during(editor.publish())),
        isA<ApiException>().having((e) => e.code, 'Code', 'conflict'),
      );
      editor.resolveText(editor.textConflicts.single.id, keepMine: true);
      expect((await tester.during(editor.publish())).edition, 2);
      await tester.close(editor);
    });
  });

  testWidgets('Schreiben andere dasselbe, ist nichts mehr offen', (
    tester,
  ) async {
    final device = Device(server, 'Leo');
    final editor = await tester.open(device);
    await tester.pass(1);
    server.change([
      foreign(EntryType.scene, 's2', {'summary': 'Kuchen'}),
      foreign(EntryType.block, 'b5', {'text': 'Es klopft dreimal.'}),
    ]);
    editor
      ..updateScene('s2', summary: 'Torte')
      ..updateBlock('b5', text: 'Es klopft leise.');
    await tester.pass(3);
    expect(editor.conflicts, hasLength(1));
    expect(editor.textConflicts, hasLength(1));
    expect(device.hasUnsent, isTrue);
    server.change(const [
      UpdateOp(EntryType.scene, 's2', rev: 2, set: {'summary': 'Torte'}),
      UpdateOp(
        EntryType.block,
        'b5',
        rev: 2,
        set: {'text': 'Es klopft leise.'},
      ),
    ]);
    await tester.pass(6);
    expect(editor.hasChoices, isFalse);
    expect(device.hasUnsent, isFalse);
    await tester.close(editor);
  });

  group('Gelöscht und zurückgeholt', () {
    testWidgets('Was andere inzwischen dort schrieben, kommt mit zurück', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      editor
        ..updateBlock('b6', text: 'Störe ich sehr?')
        ..deleteScene('s2')
        ..undo();
      server.change([
        foreign(EntryType.scene, 's2', {'summary': 'Kuchen'}),
        foreign(EntryType.block, 'b5', {'text': 'Es klopft dreimal.'}),
      ]);
      await tester.pass(3);
      device.trouble = Trouble.none;
      await tester.pass(40);
      expect(server.model.scene('s2')!.summary, 'Kuchen');
      expect(server.model.block('b5')!.text, 'Es klopft dreimal.');
      expect(server.model.block('b6')!.text, 'Störe ich sehr?');
      expect(editor.textConflicts, isEmpty);
      await tester.close(editor);
    });

    testWidgets('Hatte ich dort selbst geschrieben, steht beides zur Wahl', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      editor
        ..updateBlock('b5', text: 'Es klopft leise.')
        ..updateScene('s2', summary: 'Torte')
        ..deleteScene('s2')
        ..undo();
      server.change([
        foreign(EntryType.scene, 's2', {'summary': 'Kuchen'}),
        foreign(EntryType.block, 'b5', {'text': 'Es klopft dreimal.'}),
      ]);
      await tester.pass(3);
      device.trouble = Trouble.none;
      await tester.pass(40);
      final conflict = editor.conflicts.single;
      expect(
        (conflict.mine.text, conflict.theirs!.text),
        ('Es klopft leise.', 'Es klopft dreimal.'),
      );
      expect(brief(editor.textConflicts.single), 'summary: Torte / Kuchen');
      await tester.close(editor);
    });

    testWidgets('Auch nach einem Neustart dazwischen', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      editor
        ..deleteScene('s2')
        ..undo();
      await tester.close(editor);
      server.change([
        foreign(EntryType.block, 'b5', {'text': 'Es klopft dreimal.'}),
      ]);
      final next = await tester.open(device.restarted());
      await tester.pass(5);
      expect(server.model.block('b5')!.text, 'Es klopft dreimal.');
      await tester.close(next);
    });

    testWidgets('Auch wenn ein anderer Tab den neuen Stand schon geholt hat', (
      tester,
    ) async {
      final device = Device(server, 'Leo'), other = device.tab();
      final editor = await tester.open(device);
      final second = await tester.open(other);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      editor
        ..deleteBlocks(['b5'])
        ..undo();
      await tester.pass(1);
      device.crash();
      await tester.close(editor);
      server.changeText('b5', 'Es klopft dreimal.');
      await tester.pass(5);
      expect(second.block('b5').value!.text, 'Es klopft dreimal.');
      await tester.close(second);
      final next = await tester.open(device.tab());
      await tester.pass(5);
      expect(server.model.block('b5')!.text, 'Es klopft dreimal.');
      await tester.close(next);
    });

    testWidgets(
      'Was ich davor selbst gespeichert hatte, gilt nicht als fremd',
      (tester) async {
        final editor = await tester.open(Device(server, 'Leo'));
        await tester.pass(1);
        final id = editor.insertScene(after: 's1', title: 'Kalt.');
        await tester.pass(3);
        editor.updateScene(id, title: 'Kalt und dunkel.');
        // On its way when all of it is taken back.
        await tester.pump(const Duration(seconds: 1));
        while (editor.canUndo) {
          editor.undo();
        }
        await tester.pass(3);
        while (editor.canRedo) {
          editor.redo();
        }
        await tester.pass(3);
        expect(server.model.scene(id)!.title, 'Kalt und dunkel.');
        expect(
          editor.source.scenes.map((s) => s.title),
          contains('Kalt und dunkel.'),
        );
        expect(editor.hasChoices, isFalse);
        await tester.close(editor);
      },
    );

    testWidgets('Auch wenn das Löschen schon angekommen war', (tester) async {
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      server.change([
        foreign(EntryType.block, 'b5', {'text': 'Es klopft dreimal.'}),
      ]);
      editor.deleteBlocks(['b5']);
      await tester.during(editor.flush());
      expect(server.model.block('b5'), isNull);
      editor.undo();
      await tester.pass(3);
      expect(server.model.block('b5')!.text, 'Es klopft dreimal.');
      await tester.close(editor);
    });
  });

  testWidgets('Zwei Rollen zusammengelegt und gleich ihre Figurennotiz '
      'geschrieben', (tester) async {
    server.change([
      foreign(EntryType.role, 'gast', {'description': 'Fremd'}),
      foreign(EntryType.role, 'otto', {'description': 'Müde'}),
    ]);
    final device = Device(server, 'Leo');
    final editor = await tester.open(device);
    await tester.pass(1);
    device.trouble = Trouble.offline;
    editor
      ..mergeRoles(from: 'gast', into: 'otto')
      ..updateRole('otto', description: 'Müde und fremd');
    server.change([
      const UpdateOp(
        EntryType.role,
        'otto',
        rev: 2,
        set: {'description': 'Müde, hinkt'},
      ),
    ]);
    await tester.pass(3);
    device.trouble = Trouble.none;
    await tester.pass(40);
    expectKept(editor, ['Müde, hinkt', 'Müde und fremd']);
    await tester.close(editor);
  });

  testWidgets('Meine Zeile kam in die Szene, die ich gerade lösche', (
    tester,
  ) async {
    final device = Device(server, 'Leo');
    final editor = await tester.open(device);
    await tester.pass(1);
    device.trouble = Trouble.offline;
    editor
      ..updateBlock('b5', text: 'Es klopft leise.')
      ..deleteScene('s3');
    server.change([
      foreign(EntryType.block, 'b5', {'text': 'Es klopft laut.'}),
      const BlockMove(['b5'], 's3', null),
    ]);
    await tester.close(editor);
    final next = await tester.open(device.restarted());
    await tester.pass(5);
    expect(offered(next), contains('Es klopft leise.'));
    await tester.close(next);
  });

  testWidgets('Versand ohne Oberfläche, gezeigt beim nächsten Öffnen', (
    tester,
  ) async {
    final device = Device(server, 'Leo');
    final offline = await tester.open(device);
    await tester.pass(1);
    device.trouble = Trouble.offline;
    offline
      ..updateScene('s2', summary: 'Mein Inhalt')
      ..updateRole('ida', description: 'Mürrisch')
      ..addNote(on: NoteTarget.block, target: 'b3', text: 'Lauter!');
    await tester.pass(2);
    await tester.close(offline);
    server.change([
      foreign(EntryType.scene, 's2', {'summary': 'Ihr Inhalt'}),
      foreign(EntryType.role, 'ida', {'description': 'Heiter'}),
      const BlockDelete(['b3']),
    ]);
    device.trouble = Trouble.none;

    final unseen = await tester.open(device);
    await tester.during(unseen.flush());
    await tester.close(unseen);
    final editor = await tester.open(device.restarted());
    await tester.pass(2);
    expectKept(editor, ['Mein Inhalt', 'Mürrisch', 'Lauter!']);
    expect(editor.textConflicts, hasLength(3));
    await tester.close(editor);
  });

  group('Zwei Tabs im selben Browser', () {
    late Device first, second;
    setUp(() {
      first = Device(server, 'Leo');
      second = first.tab();
    });

    testWidgets('Der zweite sendet nichts Angefangenes aus dem ersten', (
      tester,
    ) async {
      final one = await tester.open(first);
      await tester.pass(1);
      final id = one.insertBlock(
        sceneId: 's3',
        kind: BlockKind.direction,
        text: 'Sie setzt',
      );
      await tester.seconds(.5);
      final two = await tester.open(second);
      one.updateBlock(id, text: 'Sie setzt sich an den Tisch.');
      await tester.pass(6);
      expect(one.saveState, SaveState.saved);
      expect(one.block(id).value!.text, 'Sie setzt sich an den Tisch.');
      expect(server.model.block(id)!.text, 'Sie setzt sich an den Tisch.');
      expect(second.sent, isEmpty);
      await tester.close(one);
      await tester.close(two);
    });

    testWidgets('Der zweite lässt die Sicherung des ersten stehen', (
      tester,
    ) async {
      final one = await tester.open(first), two = await tester.open(second);
      await tester.pass(1);
      first.trouble = Trouble.offline;
      one.updateBlock('b2', text: 'Nur hier gespeichert');
      await tester.seconds(.5);
      two.updateBlock('b5', text: 'Es klopft laut.');
      await tester.pass(4);
      expect(server.model.block('b5')!.text, 'Es klopft laut.');
      expect(first.stored.values.join(), contains('Nur hier gespeichert'));
      // The first one crashes: nothing goes out from it any more.
      first.crash();
      final next = await tester.open(first.tab());
      await tester.pass(3);
      expect(server.model.block('b2')!.text, 'Nur hier gespeichert');
      await tester.close(next);
      await tester.close(two);
      await tester.close(one);
      expect(first.hasUnsent, isFalse);
    });

    testWidgets('Ein offener Tab übernimmt, was ein anderer hinterlässt', (
      tester,
    ) async {
      final one = await tester.open(first), two = await tester.open(second);
      await tester.pass(1);
      first.trouble = Trouble.offline;
      one
        ..updateBlock('b2', text: 'Aus dem ersten')
        ..updateScene('s2', summary: 'Auch von dort');
      await tester.pass(2);
      second.trouble = Trouble.offline;
      two.updateBlock('b2', text: 'Aus dem zweiten');
      await tester.pass(2);
      await tester.close(one);
      await tester.pass(90);
      // The line shows what was written here.
      expect(two.block('b2').value!.text, 'Aus dem zweiten');
      expect(two.source.scenes[1].summary, 'Auch von dort');
      expect(first.unsent, contains('Aus dem ersten'));
      second.trouble = Trouble.none;
      await tester.pass(60);
      expect(server.model.block('b2')!.text, 'Aus dem zweiten');
      expect(server.model.scene('s2')!.summary, 'Auch von dort');
      final conflict = two.conflicts.single;
      expect(conflict.mine.text, 'Aus dem ersten');
      expect(conflict.theirs!.text, 'Aus dem zweiten');
      two.resolveConflict('b2', keepMine: true);
      await tester.pass(3);
      expect(server.model.block('b2')!.text, 'Aus dem ersten');
      expect(first.hasUnsent, isFalse);
      await tester.close(two);
    });

    testWidgets('Zwei verlassene Tabs: beides kommt an, nichts doppelt', (
      tester,
    ) async {
      final one = await tester.open(first), two = await tester.open(second);
      await tester.pass(1);
      // The answer of the first gets lost: its batch is at the server.
      first.trouble = Trouble.lostAnswer;
      second.trouble = Trouble.offline;
      final a = one.insertBlock(
        sceneId: 's3',
        kind: BlockKind.direction,
        text: 'Vom ersten',
      );
      final b = two.insertBlock(
        sceneId: 's3',
        kind: BlockKind.direction,
        text: 'Vom zweiten',
      );
      await tester.pass(2);
      one.updateBlock(a, text: 'Vom ersten, weiter');
      await tester.pass(1);
      first.crash();
      second.crash();
      final last = first.tab();
      final next = await tester.open(last);
      await tester.pass(5);
      expect(next.saveState, SaveState.saved);
      expect(server.model.linesOf('s3').toSet(), {a, b});
      expect(server.model.block(a)!.text, 'Vom ersten, weiter');
      expect(server.model.block(b)!.text, 'Vom zweiten');
      expect(next.conflicts, isEmpty);
      expect(next.textConflicts, isEmpty);
      expect(last.hasUnsent, isFalse);
      await tester.close(next);
      await tester.close(one);
      await tester.close(two);
    });

    for (final longer in [true, false]) {
      testWidgets('Zu früh für tot gehalten, Text '
          '${longer ? 'weitergeschrieben' : 'anders'}', (tester) async {
        final one = await tester.open(first);
        await tester.pass(1);
        first.trouble = Trouble.offline;
        final id = one.insertBlock(
          sceneId: 's3',
          kind: BlockKind.dialogue,
          text: 'Sie setzt',
        );
        await tester.seconds(.5);
        // A browser without locks, and a tab that slept for long.
        first.claims.clear();
        final two = await tester.open(second);
        final mine = longer ? 'Sie setzt sich.' : 'Er steht.';
        one.updateBlock(id, text: mine, roles: ['ida']);
        await tester.pass(3);
        expect(server.model.block(id)!.text, 'Sie setzt');
        first.trouble = Trouble.none;
        await tester.pass(60);
        if (longer) {
          expect(one.conflicts, isEmpty);
        } else {
          final conflict = one.conflicts.single;
          expect(conflict.mine.text, mine);
          expect(conflict.theirs!.text, 'Sie setzt');
          one.resolveConflict(id, keepMine: true);
          await tester.pass(3);
        }
        expect(one.block(id).value!.text, mine);
        expect(server.model.block(id)!.text, mine);
        expect(server.model.block(id)!.roles, ['ida']);
        await tester.close(one);
        await tester.close(two);
        expect(first.hasUnsent, isFalse);
      });
    }

    testWidgets('Ist der Speicher voll, bleibt die Ablage des anderen', (
      tester,
    ) async {
      final one = await tester.open(first);
      await tester.pass(1);
      first.trouble = Trouble.offline;
      one.updateBlock('b2', text: 'Nur hier');
      await tester.pass(1);
      first.crash();
      second
        ..trouble = Trouble.offline
        ..full = true;
      final two = await tester.open(second);
      await tester.pass(2);
      expect(two.block('b2').value!.text, 'Nur hier');
      two.updateBlock('b3', text: 'Und weiter');
      await tester.pass(2);
      expect(first.unsent, contains('Nur hier'));
      second
        ..full = false
        ..trouble = Trouble.none;
      await tester.pass(60);
      expect(server.model.block('b2')!.text, 'Nur hier');
      expect(server.model.block('b3')!.text, 'Und weiter');
      expect(first.hasUnsent, isFalse);
      await tester.close(two);
      await tester.close(one);
    });

    testWidgets('Die gemeinsame Kopie des Drehbuchs hat keine Lücken', (
      tester,
    ) async {
      final one = await tester.open(first);
      await tester.pass(1);
      // The second one opens later and stores the script anew.
      server.changeText('b1', 'Ida deckt den großen Tisch.');
      final source = first.stored['script_source:tee']!;
      first.stored.removeWhere((key, _) => !key.startsWith('unsent/'));
      final two = await tester.open(second);
      await tester.pass(1);
      server.changeText('b5', 'Es klopft dreimal.');
      await tester.pass(4);
      await tester.close(two);
      await tester.close(one);
      // The older copy with the newer batches: one is missing in between.
      first.stored['script_source:tee'] = source;
      final log = jsonDecode(first.stored['script_log:tee'] ?? '{}');
      final offline = first.restarted();
      if ((log as Map).isEmpty) {
        offline.stored['script_log:tee'] = jsonEncode({
          'batches': [server.batches.last],
        });
      }
      offline.trouble = Trouble.offline;
      final next = await tester.open(offline);
      await tester.pass(2);
      expect(next.block('b5').value!.text, 'Es klopft.');
      offline.trouble = Trouble.none;
      await tester.pass(40);
      expect(fingerprint(next.source), fingerprint(server.model.source));
      await tester.close(next);
    });
  });
}
