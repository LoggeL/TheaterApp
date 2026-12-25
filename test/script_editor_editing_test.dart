import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_mentions.dart';
import 'package:theater_app/features/script_editor/domain/script_search.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';

import 'script_editor_session_fixture.dart';

String text(ScriptEditorSession editor, String id) =>
    editor.block(id).value!.text;
List<String> linesOf(ScriptEditorSession editor, String scene) => [
  for (final b in editor.source.blocks)
    if (b.sceneId == scene) b.id,
];
List<String> numbers(ScriptEditorSession editor) => [
  for (final s in editor.source.scenes) s.number,
];

void main() {
  /// Runs [body] in a fresh play; afterwards all of it can be taken back
  /// and done again, and the server ends up with the same.
  void editing(
    String description,
    Future<void> Function(
      WidgetTester tester,
      ScriptEditorSession editor,
      ScriptServer server,
    )
    body, {
    bool draft = false,
    bool undoAll = true,
  }) => testWidgets(description, (tester) async {
    final server = ScriptServer(teaPlay(), draft: draft);
    final editor = await tester.open(Device(server, 'Leo'));
    final before = fingerprint(editor.source);
    await body(tester, editor, server);
    if (undoAll) {
      while (editor.canRedo) {
        editor.redo();
      }
      final after = fingerprint(editor.source);
      while (editor.canUndo) {
        editor.undo();
      }
      expect(fingerprint(editor.source), before);
      while (editor.canRedo) {
        editor.redo();
      }
      expect(fingerprint(editor.source), after);
    }
    await tester.pass(3);
    expect(editor.saveState, SaveState.saved);
    expect(fingerprint(server.model.source), fingerprint(editor.source));
    await tester.close(editor);
  });

  group('Rückgängig', () {
    editing('Getipptes in Schritten, Pausen trennen', (
      tester,
      editor,
      _,
    ) async {
      await tester.typeOn(editor, 'b2', ' Leider.');
      await tester.seconds(3);
      await tester.typeOn(editor, 'b2', ' Sehr.');
      expect(editor.undo(), 'b2');
      expect(text(editor, 'b2'), 'Der Tee ist kalt. Leider.');
      editor.undo();
      expect(text(editor, 'b2'), 'Der Tee ist kalt.');
      expect(editor.canUndo, isFalse);
      editor.redo();
      expect(text(editor, 'b2'), 'Der Tee ist kalt. Leider.');
    });

    editing('Langes Tippen wird an Wortgrenzen geteilt, Löschen auch', (
      tester,
      editor,
      _,
    ) async {
      await tester.typeOn(
        editor,
        'b2',
        ' Und das schon seit einer Stunde, wie immer.',
      );
      editor.updateBlock('b2', text: 'Der Tee');
      editor.undo();
      expect(text(editor, 'b2'), endsWith('wie immer.'));
      editor.undo();
      expect(text(editor, 'b2'), startsWith('Der Tee ist kalt. Und das'));
      expect(text(editor, 'b2'), isNot(endsWith('wie immer.')));
    });

    editing('together ist ein Schritt und meldet sich einmal', (
      tester,
      editor,
      _,
    ) async {
      var told = 0;
      void tell() => told++;
      editor.structure.addListener(tell);
      editor.together(() {
        editor
          ..updateBlock('b1', kind: BlockKind.lighting)
          ..updateBlock('b2', text: 'Neu')
          ..deleteBlocks(['b3']);
      });
      expect(told, 1);
      editor.structure.removeListener(tell);
      editor.undo();
      expect(text(editor, 'b2'), 'Der Tee ist kalt.');
      expect(linesOf(editor, 's1'), ['b1', 'b2', 'b3', 'b4']);
      expect(editor.canUndo, isFalse);
      editor.redo();
    });

    testWidgets('Fremdes wird nie überschrieben', (tester) async {
      final server = ScriptServer(teaPlay());
      final editor = await tester.open(Device(server, 'Leo'));
      editor.updateBlock('b2', text: 'Von mir');
      editor.updateBlock('b3', text: 'Auch von mir');
      await tester.pass(2);
      server.changeText('b2', 'Von der Regie');
      await tester.pass(4);
      expect(editor.undo(), 'b3');
      // The other step has nothing left to take back.
      editor.undo();
      expect(text(editor, 'b2'), 'Von der Regie');
      expect(editor.canUndo, isFalse);

      // What somebody wrote behind a new line of mine stays, too.
      final id = editor.insertBlock(
        sceneId: 's3',
        kind: BlockKind.direction,
        text: 'Vorhang',
      );
      await tester.pass(2);
      server.changeText(id, 'Vorhang zu');
      await tester.pass(4);
      editor.undo();
      expect(text(editor, id), 'Vorhang zu');
      await tester.close(editor);
    });
  });

  group('Zeilen', () {
    editing('Teilen und wieder verbinden', (tester, editor, _) async {
      final id = editor.splitBlock('b2', 7);
      expect(text(editor, 'b2'), 'Der Tee');
      expect(text(editor, id), 'ist kalt.');
      expect(editor.block(id).value!.roles, ['ida']);
      expect(linesOf(editor, 's1'), ['b1', 'b2', id, 'b3', 'b4']);
      final joined = editor.mergeWithPrevious(id)!;
      expect(joined.id, 'b2');
      expect(text(editor, 'b2'), 'Der Tee ist kalt.');
      expect(text(editor, 'b2').substring(joined.offset).trim(), 'ist kalt.');
      expect(editor.mergeWithPrevious('b1'), isNull);
    });

    editing('Verschieben und Löschen mehrerer', (tester, editor, _) async {
      editor.moveBlocks(['b4', 'b2'], sceneId: 's2', after: 'b5');
      expect(linesOf(editor, 's2'), ['b5', 'b4', 'b2', 'b6']);
      editor.deleteBlocks(['b1', 'b6']);
      expect(linesOf(editor, 's1'), ['b3']);
      expect(editor.block('b1').value, isNull);
    });

    editing('Nur Sprechtext behält seine Rollen', (tester, editor, _) async {
      editor.updateBlock('b2', kind: BlockKind.direction);
      expect(editor.block('b2').value!.roles, isEmpty);
      editor.updateBlock(
        'b1',
        kind: BlockKind.dialogue,
        roles: ['ida', 'otto'],
      );
      expect(editor.block('b1').value!.roles, ['ida', 'otto']);
    });
  });

  group('Szenen', () {
    editing('Einfügen, Teilen, Verschieben und Löschen', (
      tester,
      editor,
      _,
    ) async {
      final id = editor.insertScene(after: 's1', title: 'Zwischendurch');
      expect(numbers(editor), ['1', '1.5', '2', '3']);
      expect(id, matches(RegExp(r'^[B-Z][B-Z2-9]{4}$')));
      final rest = editor.splitScene('b3', title: 'Danach');
      expect(linesOf(editor, 's1'), ['b1', 'b2']);
      expect(linesOf(editor, rest), ['b3', 'b4']);
      editor.moveScene('s3');
      expect(editor.source.scenes.first.id, 's3');
      editor.deleteScene('s1');
      expect(editor.block('b2').value, isNull);
      editor.renumberScenes();
      expect(numbers(editor), ['1', '2', '3', '4']);
    });

    editing('Ein Entwurf zählt von selbst durch', draft: true, (
      tester,
      editor,
      _,
    ) async {
      editor.insertScene(after: 's1');
      expect(numbers(editor), ['1', '2', '3', '4']);
      editor.deleteScene('s1');
      expect(numbers(editor), ['1', '2', '3']);
      editor.undo();
      expect(numbers(editor), ['1', '2', '3', '4']);
      expect(linesOf(editor, 's1'), hasLength(4));
      editor.redo();
    });

    editing('Ablegen, zurückholen, lose Zeilen', (tester, editor, _) async {
      editor.parkScene('s1');
      expect(editor.source.scenes.last.id, 's1');
      expect(editor.source.scenes.last.number, '');
      expect(editor.source.played.blocks, hasLength(2));
      editor.unparkScene('s1', after: 's2');
      expect([for (final s in editor.source.scenes) s.id], ['s2', 's1', 's3']);
      expect(numbers(editor), ['2', '2.5', '3']);
      final loose = editor.parkBlocks(['b6', 'b2']);
      expect(editor.parkBlocks(['b3']), loose);
      expect(linesOf(editor, loose), ['b6', 'b2', 'b3']);
      expect(editor.source.scenes.last.parked, isTrue);
    });
  });

  group('Rollen und Notizen', () {
    editing('Anlegen, umbenennen, zusammenlegen, löschen', (
      tester,
      editor,
      _,
    ) async {
      expect(editor.roleNamed('otto'), 'otto');
      final id = editor.roleNamed('  frau  krause ');
      expect(editor.source.roles.last.name, 'FRAU KRAUSE');
      editor.updateBlock('b3', roles: [id]);
      editor.updateRole(id, name: 'Otto');
      expect(editor.problem, contains('OTTO'));
      expect(editor.source.roles.last.name, 'FRAU KRAUSE');
      editor.dismissProblem();
      expect(editor.problem, isNull);
      // One with lines stays.
      editor.deleteRole(id);
      expect(editor.source.roles, hasLength(4));
      editor.mergeRoles(from: id, into: 'gast');
      expect(editor.block('b3').value!.roles, ['gast']);
      expect(editor.source.roles, hasLength(3));
    });

    testWidgets('Eine gelöschte Rolle kommt zurück, wenn auch hinten', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay());
      final editor = await tester.open(Device(server, 'Leo'));
      editor.together(() {
        editor.updateBlock('b3', roles: ['ida']);
        editor.deleteRole('otto');
      });
      expect(editor.source.roles, hasLength(2));
      editor.undo();
      expect(editor.source.roles.last.name, 'OTTO');
      expect(editor.block('b3').value!.roles, ['otto']);
      await tester.close(editor);
    });

    editing('Notizen melden sich eigens', (tester, editor, _) async {
      var structure = 0, notes = 0;
      editor.structure.addListener(() => structure++);
      editor.notes.addListener(() => notes++);
      final id = editor.addNote(
        on: NoteTarget.block,
        target: 'b2',
        text: 'Kürzer?',
      );
      expect(editor.source.notes.single.byName, 'Leo');
      editor.updateNote(id, done: true);
      expect(editor.source.notes.single.done, isTrue);
      expect((structure, notes), (0, 2));
      editor.deleteNote(id);
      expect(editor.source.notes, isEmpty);
    });

    editing('Umbenennen samt Regieanweisungen ist ein Schritt', (
      tester,
      editor,
      _,
    ) async {
      editor.updateBlock(
        'b5',
        text: 'IDA öffnet, Idas Tasse fällt. OTTO lacht.',
      );
      await tester.seconds(3);
      expect(editor.mentionsOf('ida'), hasLength(3));
      expect(editor.renameRole('ida', 'Tante Ida'), 3);
      expect(text(editor, 'b1'), 'Tante Ida deckt den Tisch.');
      expect(
        text(editor, 'b5'),
        'TANTE IDA öffnet, Tante Idas Tasse fällt. OTTO lacht.',
      );
      editor.undo();
      expect(editor.source.roles.first.name, 'IDA');
      expect(text(editor, 'b1'), 'Ida deckt den Tisch.');
      expect(text(editor, 'b5'), startsWith('IDA öffnet'));
      editor.redo();

      // A name that is taken changes nothing.
      final before = fingerprint(editor.source);
      expect(editor.renameRole('ida', 'Otto'), 0);
      expect(fingerprint(editor.source), before);

      // Renamed without the directions: they are found.
      expect(editor.renameRole('otto', 'Karl', mentions: false), 0);
      final stale = editor.findStaleMentions().single;
      expect((stale.found, stale.roleId, stale.former), ('OTTO', 'otto', true));
      expect(replaceMentions(editor, [stale.hit], 'Karl'), 1);
      expect(editor.findStaleMentions(), isEmpty);
    });
  });

  editing('Wo der neue Name schon steht, bleibt er; der Genitiv geht mit', (
    tester,
    editor,
    _,
  ) async {
    void expectRenamed(String before, String name, int count, String after) {
      editor.updateBlock('b5', text: before);
      expect(editor.renameRole('otto', name), count, reason: before);
      expect(text(editor, 'b5'), after);
      editor
        ..undo()
        ..undo();
    }

    expectRenamed(
      'Onkel Otto lacht. Ottos Hut fällt. ONKEL  OTTO hebt OTTOS Hut auf.',
      'Onkel Otto',
      2,
      'Onkel Otto lacht. Onkel Ottos Hut fällt. ONKEL  OTTO hebt ONKEL OTTOS '
          'Hut auf.',
    );
    expectRenamed(
      'Otto Krause geht. Otto bleibt, Otto‘s Hut auch.',
      'Otto Krause',
      2,
      'Otto Krause geht. Otto Krause bleibt, Otto Krause‘s Hut auch.',
    );
    expectRenamed(
      "Ottos Hut, OTTOS Hut, Otto's Hut, Lotto, Ottosson",
      'Klaus',
      3,
      "Klaus’ Hut, KLAUS’ Hut, Klaus’ Hut, Lotto, Ottosson",
    );
    editor.renameRole('otto', 'Klaus');
    expectRenamed(
      "Klaus’ Hut, KLAUS' Hut, der Name 'Klaus' und Klaus.",
      'Otto',
      4,
      "Ottos Hut, OTTOS Hut, der Name 'Otto' und Otto.",
    );
    editor.renameRole('otto', 'Ein');
    expectRenamed('Eins, zwei, eins.', 'Otto', 1, 'Ottos, zwei, eins.');
  });

  group('Vorschläge für die nächste Rolle', () {
    testWidgets('Wer antwortet, wer in der Szene ist, wer viel spricht', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay());
      final editor = await tester.open(Device(server, 'Leo'));
      List<String> after(String scene, String? id) => [
        for (final r in editor.suggestRoles(sceneId: scene, after: id)) r.id,
      ];
      expect(after('s1', 'b2'), ['otto', 'ida', 'gast']);
      expect(after('s1', 'b3').first, 'ida');
      expect(after('s1', 'b4').first, 'otto');
      expect(after('s2', 'b6'), ['ida', 'gast', 'otto']);
      expect(after('s3', null).first, 'ida');
      for (final list in [after('s1', 'b2'), after('s3', null)]) {
        expect(list.toSet(), {'ida', 'otto', 'gast'});
        expect(list, hasLength(3));
      }
      await tester.close(editor);
    });
  });

  group('Einfügen von Text', () {
    const pasted = '''
Szene 4 – Der Keks

KARLA: Wo ist der Keks?
OTTO: Welcher Keks?
(Karla schweigt.)
''';
    editing('Ein Schritt, neue Rollen, neue Szene', (tester, editor, _) async {
      final ids = editor.insertParsed(editor.parse(pasted), sceneId: 's3');
      expect(ids, hasLength(3));
      final karla = editor.source.roles.last;
      expect(karla.name, 'KARLA');
      expect(editor.block(ids[0]).value!.roles, [karla.id]);
      expect(editor.block(ids[1]).value!.roles, ['otto']);
      expect(editor.block(ids[2]).value!.kind, BlockKind.direction);
      expect(editor.source.scenes.map((s) => s.title), contains('Der Keks'));
      editor.undo();
      expect(editor.canUndo, isFalse);
      expect(editor.source.roles, hasLength(3));
      editor.redo();
    });

    editing('Mitten hinein, eine leere Zeile macht Platz', (
      tester,
      editor,
      _,
    ) async {
      final empty = editor.insertBlock(
        sceneId: 's1',
        after: 'b2',
        kind: BlockKind.dialogue,
      );
      final ids = editor.insertParsed(
        editor.parse('IDA: Hallo?\nOTTO: Ja?'),
        sceneId: 's1',
        after: empty,
      );
      expect(linesOf(editor, 's1'), ['b1', 'b2', ...ids, 'b3', 'b4']);
      expect(editor.block(empty).value, isNull);
    });

    // What is copied out of an exported file comes back as it was.
    const exported = '''
Der Keks
Arbeitsfassung vom 25.12.2026 aus der Theater-App

Personen
IDA
KARLA (ALT) – Sucht: immer.

Akt 1 – Zu Hause

Szene 10.5 – Der Keks
Ort und Zeit: Küche, nachts

KARLA (ALT): Ja: genau hier.

Akt 2

Szene 11 – Danach

IDA: Krümel.

Ablage

Szene – Der Traum

IDA: Ein Meer aus Tee.
''';
    editing('Aus einer exportierten Datei', (tester, editor, _) async {
      editor.insertParsed(editor.parse(exported), sceneId: 's3');
      final source = editor.source;
      expect(source.roles.last.name, 'KARLA (ALT)');
      expect(source.roles.last.description, 'Sucht: immer.');
      final keks = source.scenes.firstWhere((s) => s.title == 'Der Keks');
      expect((keks.number, keks.setting), ('10.5', 'Küche, nachts'));
      final dream = source.scenes.firstWhere((s) => s.title == 'Der Traum');
      expect(dream.parked, isTrue);
      expect(
        source.blocks.where((b) => b.sceneId == dream.id).single.text,
        'Ein Meer aus Tee.',
      );
      // The acts belong to the story, which somebody else may have here.
      expect(source.cards, isEmpty);
    });

    testWidgets('Die Akte nur in der eigenen Story, und nur einmal', (
      tester,
    ) async {
      final server = ScriptServer(teaPlay())
        ..share(
          'Leo',
          StoryAccess(
            isOwner: true,
            writes: true,
            areas: StoryArea.values.toSet(),
          ),
        );
      final editor = await tester.open(Device(server, 'Leo'));
      editor.insertParsed(editor.parse(exported), sceneId: 's3');
      List<(String, String)> acts() => [
        for (final act in editor.story.acts)
          (
            act.title,
            editor.source.scenes.firstWhere((s) => s.id == act.scene).title,
          ),
      ];
      expect(acts(), [('Zu Hause', 'Der Keks'), ('', 'Danach')]);
      editor.undo();
      expect(acts(), isEmpty);
      await tester.close(editor);
    });
  });

  editing('Suchen und Ersetzen', (tester, editor, _) async {
    const search = ScriptSearch('tee', wholeWords: true);
    final hits = findInScript(editor.source, search);
    expect([for (final h in hits) h.blockId], ['b2', 'b4']);
    expect(replaceHit(editor, search, hits.first, 'Kaffee'), isTrue);
    expect(text(editor, 'b2'), 'Der Kaffee ist kalt.');
    expect(replaceHit(editor, search, hits.first, 'Kaffee'), isFalse);
    editor.undo();
    expect(replaceInScript(editor, search, 'Kakao'), 2);
    expect(text(editor, 'b4'), 'Kalter Kakao wird nicht wärmer.');
    editor.undo();
    expect(editor.canUndo, isFalse);
    editor.redo();
  });
}
