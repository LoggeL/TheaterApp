import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_mentions.dart';
import 'package:theater_app/features/script_editor/domain/script_model.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/domain/story/story_book.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/domain/unsent_text.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';
import 'package:theater_app/features/script_editor/ui/dialogs/text_conflicts_dialog.dart';

import 'script_editor_session_fixture.dart';

StoryCard card(CardKind kind, String id, [JsonMap fields = const {}]) =>
    StoryCard.of(kind, id: id, fields: fields);

/// The tea play with a story behind it: a strand with two beats, a page, a
/// relation, and sheets for Ida and the guest.
ScriptSource teaStory() => teaPlay(
  cards: [
    card(CardKind.concept, conceptId, {'logline': 'Der Tee wird kalt.'}),
    card(CardKind.figure, 'figure:ida', {
      'title': 'IDA',
      'role': 'ida',
      'want': 'Ruhe',
    }),
    card(CardKind.figure, 'figure:gast', {
      'title': 'GAST',
      'role': 'gast',
      'want': 'Kuchen',
      'links': ['role:ida', 'scene:s2'],
    }),
    card(CardKind.strand, 'tee', {'title': 'Der kalte Tee', 'order': 'i'}),
    card(CardKind.beat, 'deckt', {
      'title': 'Ida deckt',
      'strand': 'tee',
      'scene': 's1',
      'order': 'i',
    }),
    card(CardKind.beat, 'klopft', {
      'title': 'Es klopft',
      'strand': 'tee',
      'scene': 's2',
      'order': 'j',
    }),
    card(CardKind.relation, 'paar', {
      'title': 'Fremd',
      'links': ['role:ida', 'role:gast'],
      'order': 'i',
    }),
    card(CardKind.page, 'idee', {'title': 'Kekse', 'text': 'Trocken.'}),
  ],
);

String brief(TextConflict c) => '${c.field}: ${c.mine} / ${c.theirs ?? '-'}';

/// Counts what the editor tells.
class _Told {
  _Told(this.editor) {
    editor.cards.addListener(() => cards++);
    editor.structure.addListener(() => structure++);
    editor.notes.addListener(() => notes++);
  }
  final ScriptEditorSession editor;
  int cards = 0, structure = 0, notes = 0;

  /// Since the last time.
  (int, int, int) take() {
    final now = (cards, structure, notes);
    cards = structure = notes = 0;
    return now;
  }
}

void main() {
  late ScriptServer server;
  setUp(() => server = ScriptServer(teaStory()));

  StoryCard there(String id) => server.model.card(id)!;
  List<JsonMap> opsOf(Device device) => [
    for (final body in device.sent) ...jsonList(body['ops']).map(jsonMap),
  ];

  /// Somebody else changes a card and knows its latest state.
  void theirs(String id, Map<String, dynamic> set, {String by = 'Regie'}) =>
      server.change([
        UpdateOp(EntryType.card, id, rev: there(id).rev, set: set),
      ], by: by);

  void expectSettled(ScriptEditorSession editor, Device device) {
    expect(editor.saveState, SaveState.saved);
    expect(editor.hasChoices, isFalse);
    expect(device.hasUnsent, isFalse, reason: device.unsent);
    expect(
      fingerprintInAnyOrder(editor.source),
      fingerprintInAnyOrder(server.model.source),
    );
  }

  group('Anlegen, ändern, löschen', () {
    testWidgets('Jede Änderung ist eine Op ohne leere Felder', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      final told = _Told(editor);
      final id = editor.addCard(
        CardKind.page,
        fields: {
          'title': 'Zucker',
          'text': '',
          'done': false,
          'links': <String>[],
          'folder': null,
        },
      );
      expect(told.take(), (1, 0, 0));
      await tester.pass(2);
      editor.updateCard(id, {
        'text': 'Zwei Stück.',
        'pinned': true,
        'links': ['role:ida', 'role:ida'],
      });
      expect(told.take(), (1, 0, 0));
      await tester.pass(2);
      editor.updateCard(id, {'pinned': false, 'links': <String>[]});
      await tester.pass(2);
      editor.deleteCard(id);
      expect(told.take(), (2, 0, 0));
      await tester.pass(2);
      expect(opsOf(device), [
        {'op': 'card.insert', 'id': id, 'kind': 'page', 'title': 'Zucker'},
        {
          'op': 'card.update',
          'id': id,
          'rev': 1,
          'set': {
            'text': 'Zwei Stück.',
            'pinned': true,
            'links': ['role:ida'],
          },
        },
        {
          'op': 'card.update',
          'id': id,
          'rev': 2,
          'set': {'pinned': false, 'links': <String>[]},
        },
        {'op': 'card.delete', 'id': id},
      ]);
      // What comes back from the server is what is shown already.
      expect(told.take(), (0, 0, 0));
      expectSettled(editor, device);
      await tester.close(editor);
    });

    testWidgets('Ohne Änderung geschieht nichts', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      final told = _Told(editor);
      editor
        ..updateCard('idee', {'title': 'Kekse', 'done': false, 'text': null})
        ..updateCard('weg', {'title': 'Niemand'})
        ..deleteCard('weg');
      await tester.pass(2);
      expect(told.take(), (0, 0, 0));
      expect(editor.canUndo, isFalse);
      expect(device.sent, isEmpty);
      await tester.close(editor);
    });

    testWidgets('Tippen ist ein Schritt und eine Op, auch in einer neuen '
        'Karte', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      Future<void> type(String id, String text) async {
        for (final letter in text.split('')) {
          editor.updateCard(id, {'text': '${editor.card(id)!.text}$letter'});
          await tester.pump(const Duration(milliseconds: 60));
        }
      }

      await type('idee', ' Sehr.');
      await tester.pass(2);
      expect(opsOf(device).single['set'], {'text': 'Trocken. Sehr.'});
      editor.undo();
      expect(editor.card('idee')!.text, 'Trocken.');
      expect(editor.canUndo, isFalse);
      await tester.pass(2);
      final id = editor.addCard(CardKind.page);
      await type(id, 'Neu');
      editor.updateCard(id, {'state': 'task', 'done': true});
      await tester.pass(2);
      expect(opsOf(device), hasLength(3));
      expect(opsOf(device).last, {
        'op': 'card.insert',
        'id': id,
        'kind': 'page',
        'text': 'Neu',
        'state': 'task',
        'done': true,
      });
      // The first letter brings the card, and goes with the others.
      final goal = sceneSheetId('s2');
      for (var i = 1; i <= 5; i++) {
        editor.writeSceneSheet('s2', {'goal': 'Regen'.substring(0, i)});
        await tester.pump(const Duration(milliseconds: 60));
      }
      editor.undo();
      expect(editor.card(goal), isNull);
      editor.redo();
      expect(editor.card(goal)!['goal'], 'Regen');
      editor.undo();
      // On the sheet of a role as well, which writes in several places.
      editor.writeFigure('role:otto', {'weight': 'main'});
      for (var i = 1; i <= 5; i++) {
        editor.writeFigure('role:otto', {'want': 'Kekse'.substring(0, i)});
        await tester.pump(const Duration(milliseconds: 60));
      }
      editor.undo();
      final sheet = editor.story.figure('role:otto')!;
      expect((sheet['weight'], sheet['want']), ('main', ''));
      editor.undo();
      // Also when the name of the role is no longer than what was typed.
      final short = 'role:${editor.roleNamed('Jo')}';
      for (var i = 1; i <= 5; i++) {
        editor.writeFigure(short, {'want': 'Kekse'.substring(0, i)});
        await tester.pump(const Duration(milliseconds: 60));
      }
      editor.undo();
      expect(editor.story.figure(short)!.card, isNull);
      editor.undo();
      // So is a name that several cards share.
      final pages = [
        for (var i = 0; i < 3; i++) editor.addPage(folder: 'Alt', text: '$i'),
      ];
      for (final name in ['Al', 'A', 'Ab', 'Abc']) {
        editor.together(() {
          for (final id in pages) {
            editor.updateCard(id, {'folder': name});
          }
        });
      }
      editor.undo();
      expect(pages.map((id) => editor.card(id)!.folder).toSet(), {'A'});
      editor.undo();
      expect(pages.map((id) => editor.card(id)!.folder).toSet(), {'Alt'});
      for (final id in pages) {
        editor.deleteCard(id);
      }
      await tester.pass(2);
      // Choosing is a step of its own each time.
      editor
        ..updateCard('klopft', {'step': 'turn'})
        ..updateCard('klopft', {'step': 'end'})
        ..undo();
      expect(editor.card('klopft')!['step'], 'turn');
      await tester.pass(2);
      expectSettled(editor, device);
      await tester.close(editor);
    });

    testWidgets('Zurück bis zum Anfang und wieder vor', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      final told = _Told(editor);
      final edits = <void Function()>[
        () => editor.addCard(CardKind.act, id: 'akt', fields: {'scene': 's1'}),
        () => editor.updateCard('akt', {'title': 'Vor dem Tee'}),
        () => editor.updateCard('klopft', {'scene': '', 'done': true}),
        () => editor.updateCard('paar', {
          'links': ['role:ida', 'role:otto'],
        }),
        () => editor.deleteStrand('tee'),
        () => editor.deleteCard('idee'),
      ];
      final states = [fingerprintInAnyOrder(editor.source)];
      for (final edit in edits) {
        edit();
        expect(told.take(), (1, 0, 0));
        states.add(fingerprintInAnyOrder(editor.source));
        await tester.pass(2);
      }
      for (var round = 0; round < 2; round++) {
        for (var i = edits.length - 1; i >= 0; i--) {
          editor.undo();
          expect(told.take(), (1, 0, 0));
          expect(fingerprintInAnyOrder(editor.source), states[i]);
          if (round == 0) await tester.pass(2);
          expect(
            fingerprintInAnyOrder(editor.source),
            states[i],
            reason: 'nach dem Speichern',
          );
        }
        expect(editor.canUndo, isFalse);
        for (var i = 1; i <= edits.length; i++) {
          editor.redo();
          expect(fingerprintInAnyOrder(editor.source), states[i]);
          if (round == 0) await tester.pass(2);
        }
        told.take();
        await tester.pass(3);
      }
      expectSettled(editor, device);
      await tester.close(editor);
    });

    testWidgets('Ein falscher Typ hält nicht alles andere auf', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      editor
        ..addCard(CardKind.scene, id: 'scene:s1', fields: {'level': 3})
        ..updateBlock('b2', text: 'Der Tee ist warm.');
      await tester.pass(2);
      expect(there('scene:s1')['level'], '3');
      expect(server.model.block('b2')!.text, 'Der Tee ist warm.');
      expectSettled(editor, device);
      await tester.close(editor);
    });

    testWidgets('Ein zu langer Text kostet nicht die ganze Karte', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      final long = 'Lang. ' * 4000;
      final id = editor.addCard(
        CardKind.page,
        fields: {'title': 'Exposé', 'text': long, 'folder': 'Ideen'},
      );
      editor.updateCard('figure:ida', {'want': long, 'fear': 'Kälte'});
      await tester.pass(6);
      expect((there(id).title, there(id).folder), ('Exposé', 'Ideen'));
      expect(there('figure:ida')['fear'], 'Kälte');
      expect(editor.card(id)!.text, long, reason: 'the page goes on showing');
      expect(editor.saveState, SaveState.saved);
      expect(editor.textConflicts.map((c) => (c.field, c.mine, c.theirs)), {
        ('text', long, ''),
        ('want', long, 'Ruhe'),
      });
      expect(editor.problem, contains('zu lang'));
      final count = device.sent.length;
      await tester.pass(10);
      expect(device.sent, hasLength(count), reason: 'nobody tries it again');
      // Shortened on the page and then taken.
      editor
        ..updateCard(id, {'text': 'Kurz.'})
        ..resolveText(editor.textConflicts.first.id, keepMine: true)
        ..resolveText(editor.textConflicts.single.id, keepMine: false);
      await tester.pass(3);
      expect(there(id).text, 'Kurz.');
      expectSettled(editor, device);
      await tester.close(editor);
    });
  });

  group('Was das Ensemble liest', () {
    testWidgets('Karten zählen nicht als unveröffentlicht', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      expect(editor.hasUnpublished, isFalse);
      editor
        ..updateCard('idee', {'text': 'Feucht.'})
        ..addCard(CardKind.strand, fields: {'title': 'Neu'})
        ..deleteCard('klopft');
      expect(editor.hasUnpublished, isFalse);
      await tester.pass(2);
      theirs('idee', {'title': 'Torte'});
      await tester.pass(4);
      expect(editor.hasUnpublished, isFalse);
      // Known also without what happened in between.
      server
        ..resetSeq = server.model.seq + 1
        ..change([const CardDelete('tee')]);
      await tester.pass(4);
      expect(editor.card('tee'), isNull);
      expect(editor.hasUnpublished, isFalse);
      await tester.close(editor);
      final next = await tester.open(device.restarted());
      await tester.pass(2);
      expect(next.hasUnpublished, isFalse);
      next.updateBlock('b2', text: 'Der Tee ist weg.');
      expect(next.hasUnpublished, isTrue);
      await tester.pass(2);
      server
        ..resetSeq = server.model.seq + 1
        ..change([const CardDelete('deckt')]);
      await tester.pass(4);
      expect(next.hasUnpublished, isTrue);
      await tester.close(next);
    });

    testWidgets('Zurück zur alten Fassung heißt nicht veröffentlicht', (
      tester,
    ) async {
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      final was = server.model.block('b2')!.text;
      server
        ..changeText('b2', 'Der Tee ist warm.')
        ..handle('Ida', 'POST', '/x/script/publish', {
          'seq': server.model.seq,
          'note': '',
        })
        ..resetSeq = server.model.seq + 1
        ..changeText('b2', was);
      await tester.pass(4);
      expect(editor.block('b2').value!.text, was);
      expect(editor.hasUnpublished, isTrue);
      await tester.close(editor);
    });

    testWidgets('Zwei Fassungen einer Karte halten nichts auf', (tester) async {
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      editor
        ..updateCard('idee', {'text': 'Meiner'})
        ..updateBlock('b2', text: 'Der Tee ist warm.');
      theirs('idee', {'text': 'Ihrer'});
      await tester.pass(4);
      expect(editor.textConflicts, hasLength(1));
      expect((await tester.during(editor.publish())).edition, 2);
      await tester.close(editor);
    });

    testWidgets('Eine alte Ausgabe zurückholen lässt die Karten stehen', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      editor
        ..updateCard('idee', {'text': 'Feucht.'})
        ..updateBlock('b2', text: 'Der Tee ist warm.');
      await tester.pass(2);
      expect((await tester.during(editor.edition(1))).cards, isEmpty);
      await tester.during(editor.restore(1));
      expect(editor.block('b2').value!.text, 'Der Tee ist kalt.');
      expect(editor.card('idee')!.text, 'Feucht.');
      expectSettled(editor, device);
      await tester.close(editor);
    });

    testWidgets('Eine Op, die diese App nicht kennt, lädt alles neu', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      editor.updateCard('idee', {'text': 'Feucht.'});
      server.change([
        CardInsert(card(CardKind.act, 'akt', {'title': 'Eins'})),
      ]);
      server.batches.last['ops'] = [
        {'op': 'card.dance', 'id': 'akt'},
      ];
      await tester.pass(3);
      device.trouble = Trouble.none;
      await tester.pass(40);
      expect(editor.card('akt')!.title, 'Eins');
      expect(there('idee').text, 'Feucht.');
      expect(editor.hasUnpublished, isFalse);
      expectSettled(editor, device);
      await tester.close(editor);
    });
  });

  group('Ohne Verbindung', () {
    testWidgets('Alles übersteht den Neustart und geht danach hinaus', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.lostAnswer;
      // On its way, its answer gets lost.
      editor.updateCard('idee', {
        'title': 'Kuchen',
        'links': ['scene:s1'],
      });
      await tester.pass(1.5);
      device.trouble = Trouble.offline;
      // Waiting.
      final id = editor.addCard(
        CardKind.beat,
        fields: {'title': 'Ida seufzt', 'strand': 'tee', 'done': true},
      );
      editor
        ..updateCard('idee', {'text': 'Mit Sahne.', 'pinned': true})
        ..updateCard('klopft', {'scene': ''})
        ..deleteCard('deckt')
        ..deleteCard('paar')
        // Taken back: what others wrote there meanwhile comes with it.
        ..undo();
      final shown = fingerprintInAnyOrder(editor.source);
      await tester.pass(2);
      expect(editor.saveState, SaveState.offline);
      await tester.close(editor);
      theirs('paar', {'text': 'Er kennt sie doch.', 'color': 'red'});
      final open = jsonMap(
        jsonDecode(
          device.stored.entries
              .singleWhere((e) => e.key.startsWith('unsent/'))
              .value,
        ),
      );
      expect(jsonList(open['sending']), hasLength(1));
      expect(jsonList(open['pending']), isNotEmpty);
      expect(jsonList(open['removed']).single['id'], 'paar');

      final again = device.restarted()..trouble = Trouble.offline;
      final next = await tester.open(again);
      expect(fingerprintInAnyOrder(next.source), shown);
      await tester.pass(2);
      again.trouble = Trouble.none;
      await tester.pass(40);
      expect(
        (there('idee').title, there('idee').text, there('idee').pinned),
        ('Kuchen', 'Mit Sahne.', true),
      );
      expect(there('idee').links, ['scene:s1']);
      expect(there(id).done, isTrue);
      expect(there('klopft').scene, '');
      expect(server.model.card('deckt'), isNull);
      expect(
        (there('paar').title, there('paar').text, there('paar').color),
        ('Fremd', 'Er kennt sie doch.', 'red'),
      );
      expectSettled(next, again);
      await tester.close(next);
    });

    testWidgets('Zwei Fassungen und ein Text ohne Platz überstehen ihn auch', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      editor
        ..updateCard('figure:ida', {'want': 'Gesellschaft'})
        ..updateCard('idee', {'text': 'Meiner'});
      server.change([
        UpdateOp(EntryType.card, 'figure:ida', rev: 1, set: {'want': 'Zucker'}),
        const CardDelete('idee'),
      ]);
      await tester.pass(4);
      expect(editor.textConflicts, hasLength(2));
      await tester.close(editor);
      final again = device.restarted();
      final next = await tester.open(again);
      await tester.pass(2);
      expect(
        {for (final c in next.textConflicts) '${c.where}, ${brief(c)}'},
        {
          'IDA, want: Gesellschaft / Zucker',
          'Notizbuch – Kekse, text: Meiner / -',
        },
      );
      expect(next.card('figure:ida')!['want'], 'Gesellschaft');
      next.updateCard('figure:ida', {'want': 'Gesellschaft und Tee'});
      expect(there('figure:ida')['want'], 'Zucker');
      for (final conflict in next.textConflicts) {
        next.resolveText(conflict.id, keepMine: conflict.theirs != null);
      }
      await tester.pass(3);
      expect(there('figure:ida')['want'], 'Gesellschaft und Tee');
      expectSettled(next, again);
      await tester.close(next);
    });

    testWidgets('Eine Kopie von vor den Karten lädt sie nach', (tester) async {
      final device = Device(server, 'Leo');
      await tester.close(await tester.open(device));
      const key = 'script_source:tee';
      final stored = jsonMap(jsonDecode(device.stored[key]!));
      stored['source'] = {...jsonMap(stored['source'])}..remove('cards');
      device.stored[key] = jsonEncode(stored);

      final offline = device.restarted()..trouble = Trouble.offline;
      final editor = await tester.open(offline);
      expect(editor.block('b2').value!.text, 'Der Tee ist kalt.');
      editor.writeConcept({'theme': 'Kälte'});
      await tester.pass(3);
      offline.trouble = Trouble.none;
      await tester.pass(40);
      expect(editor.card('idee')!.title, 'Kekse');
      expect(there(conceptId)['logline'], 'Der Tee wird kalt.');
      expect(there(conceptId)['theme'], 'Kälte');
      expect(editor.hasUnpublished, isFalse);
      expectSettled(editor, offline);
      await tester.close(editor);
      // Once is enough.
      final next = await tester.open(offline.restarted());
      expect(next.card('idee')!.title, 'Kekse');
      await tester.close(next);
    });
  });

  group('Zwei schreiben dasselbe Feld', () {
    /// One card of each kind, where it is in words and what it is called.
    final places = <(CardKind, JsonMap, String)>[
      (CardKind.concept, {}, 'Stoff'),
      (CardKind.page, {'title': 'Titel'}, 'Notizbuch – Titel'),
      (CardKind.page, {}, 'Notizbuch'),
      (CardKind.figure, {'title': 'Alt', 'role': 'otto'}, 'OTTO'),
      (CardKind.figure, {'title': 'Die Katze'}, 'Die Katze'),
      (CardKind.figure, {}, 'Figur ohne Namen'),
      (CardKind.scene, {'scene': 's2'}, 'Szene 2 – Der Gast'),
      (CardKind.scene, {'scene': 'weg'}, 'Szenenbogen'),
      (CardKind.strand, {'title': 'Zucker'}, 'Strang – Zucker'),
      (CardKind.strand, {}, 'Strang'),
      (CardKind.beat, {'title': 'Ein Löffel'}, 'Schritt – Ein Löffel'),
      (CardKind.act, {'title': 'Danach'}, 'Akt – Danach'),
      (CardKind.act, {'scene': 's3'}, 'Akt ab Szene 3 – Abschied'),
      (CardKind.event, {'title': 'Die Ernte'}, 'Zeitleiste – Die Ernte'),
      (
        CardKind.relation,
        {
          'title': 'Verwandt',
          'links': ['role:ida', 'card:katze'],
        },
        'IDA und Katze',
      ),
      (
        CardKind.relation,
        {
          'title': 'Verwandt',
          'links': ['role:ida', 'role:weg'],
        },
        'Beziehung – Verwandt',
      ),
    ];
    testWidgets('Der Ort steht bei jeder Art Karte in Worten', (tester) async {
      server = ScriptServer(
        teaPlay(
          cards: [
            card(CardKind.figure, 'katze', {'title': 'Katze'}),
            for (final (i, (kind, fields, _)) in places.indexed)
              card(kind, 'k$i', fields),
          ],
        ),
      );
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      for (final (i, _) in places.indexed) {
        editor.updateCard('k$i', {'text': 'Meiner'});
        theirs('k$i', {'text': 'Ihrer'});
      }
      await tester.pass(5);
      expect(
        [for (final c in editor.textConflicts) c.where],
        [for (final (_, _, where) in places) where],
      );
      expect({for (final c in editor.textConflicts) c.by}, {'Regie'});
      await tester.close(editor);
    });

    testWidgets('Der Dialog nennt die Frage beim Namen, den sie dort hat', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      editor
        ..updateCard('paar', {'text': 'Vertraut'})
        ..updateCard('tee', {'conflict': 'Der Gast', 'text': 'Er wird kalt'})
        ..updateCard('idee', {'title': 'Torte'});
      theirs('paar', {'text': 'Fremd'});
      theirs('tee', {'conflict': 'Ida'});
      server.change([const CardDelete('idee')]);
      await tester.pass(4);
      await tester.pumpWidget(
        MaterialApp(
          theme: StageTheme.build(Brightness.light),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTextConflicts(context, editor),
              child: const Text('Zeigen'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Zeigen'));
      await tester.pumpAndSettle();
      for (final title in [
        'IDA und GAST, So sieht es die eine Seite',
        'Strang – Der kalte Tee, Was im Weg steht',
        'Notizbuch – Torte, Titel',
        'Diesen Eintrag gibt es nicht mehr.',
      ]) {
        expect(find.text(title, skipOffstage: false), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.close(editor);
    });

    for (final keepMine in [true, false]) {
      testWidgets('Beide stehen zur Wahl, behalten: $keepMine', (tester) async {
        final device = Device(server, 'Leo');
        final editor = await tester.open(device);
        await tester.pass(1);
        editor.updateCard('figure:ida', {
          'want': 'Gesellschaft',
          'fear': 'Stille',
          'age': 'Um die 60',
        });
        theirs('figure:ida', {'want': 'Zucker', 'age': '70', 'job': 'Köchin'});
        await tester.pass(4);
        expect(editor.textConflicts.map(brief), {
          'want: Gesellschaft / Zucker',
          'age: Um die 60 / 70',
        });
        // Where there is nothing to decide, both are there.
        expect(there('figure:ida')['fear'], 'Stille');
        expect(editor.card('figure:ida')!['job'], 'Köchin');
        // The page goes on showing one's own, and writing goes on there.
        editor.updateCard('figure:ida', {
          'want': 'Gesellschaft, und zwar bald',
        });
        await tester.pass(2);
        expect(there('figure:ida')['want'], 'Zucker');
        expect(editor.saveState, SaveState.saved);
        for (final conflict in [...editor.textConflicts]) {
          editor.resolveText(conflict.id, keepMine: keepMine);
        }
        await tester.pass(3);
        expect(
          (there('figure:ida')['want'], there('figure:ida')['age']),
          keepMine
              ? ('Gesellschaft, und zwar bald', 'Um die 60')
              : ('Zucker', '70'),
        );
        expectSettled(editor, device);
        await tester.close(editor);
      });
    }

    testWidgets('Auswahl, Schalter und Listen: still gilt, was zuerst ankam', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      final told = _Told(editor);
      editor
        ..updateCard('klopft', {'scene': 's3', 'step': 'turn'})
        ..updateCard('klopft', {'order': 'x'})
        ..updateCard('paar', {
          'links': ['role:ida', 'role:otto'],
        })
        ..updateCard('idee', {'pinned': true, 'done': true});
      theirs('klopft', {'scene': 's1', 'order': 'b'});
      theirs('paar', {
        'links': ['role:otto', 'role:gast'],
      });
      theirs('idee', {'pinned': true});
      theirs('idee', {'pinned': false, 'title': 'Torte'});
      told.take();
      await tester.pass(4);
      expect(editor.hasChoices, isFalse);
      expect(editor.problem, isNull);
      expect(
        (there('klopft').scene, there('klopft').order, there('klopft')['step']),
        ('s1', 'b', 'turn'),
      );
      expect(there('paar').links, ['role:otto', 'role:gast']);
      expect(there('idee').done, isTrue);
      expect(told.take().$1, 1);
      expectSettled(editor, device);
      final count = device.sent.length;
      expect(count, lessThan(4));
      await tester.pass(30);
      expect(device.sent, hasLength(count));
      await tester.close(editor);
    });

    testWidgets('Von jemandem, der lange tippt, bleibt nur das letzte Paket', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      editor.updateCard('idee', {'title': 'Torte'});
      for (final text in ['Sahne', 'Sahne und', 'Sahne und Kirschen']) {
        theirs('idee', {'text': text}, by: 'Ida');
      }
      expect(jsonList(server.batches.first['ops']), isEmpty);
      await tester.pass(2);
      device.trouble = Trouble.none;
      await tester.pass(40);
      expect(editor.card('idee')!.text, 'Sahne und Kirschen');
      expect(there('idee').title, 'Torte');
      expectSettled(editor, device);
      await tester.close(editor);
    });

    testWidgets('Auch das eigene Paket, dessen Antwort verloren ging', (
      tester,
    ) async {
      final device = Device(server, 'Leo'), phone = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.lostAnswer;
      editor.updateCard('idee', {'text': 'Erst'});
      await tester.pass(2);
      expect(there('idee').text, 'Erst');
      final other = await tester.open(phone);
      await tester.pass(1);
      other.updateCard('idee', {'text': 'Erst das, dann mehr'});
      await tester.pass(2);
      expect(jsonList(server.batches.first['ops']), isEmpty);
      device.trouble = Trouble.none;
      await tester.pass(40);
      expect(editor.card('idee')!.text, 'Erst das, dann mehr');
      expectSettled(editor, device);
      expectSettled(other, phone);
      await tester.close(editor);
      await tester.close(other);
    });
  });

  group('Zwei beginnen denselben Bogen', () {
    testWidgets('Was fehlt, kommt dazu; was beide schrieben, steht zur Wahl', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      editor
        ..writeFigure('role:otto', {
          'want': 'Kuchen',
          'fear': 'Den Winter',
          'weight': 'main',
          'age': '50',
          'people': ['7'],
        })
        ..writeSceneSheet('s2', {'goal': 'Eintreten', 'level': '2'});
      server.change([
        CardInsert(
          card(CardKind.figure, 'figure:otto', {
            'title': 'OTTO',
            'role': 'otto',
            'want': 'Ruhe',
            'weight': 'side',
            'fear': 'Den',
          }),
        ),
        CardInsert(
          card(CardKind.scene, 'scene:s2', {'scene': 's2', 'turn': 'Er geht'}),
        ),
      ]);
      await tester.pass(5);
      expect(editor.textConflicts.map(brief), ['want: Kuchen / Ruhe']);
      expect(
        (editor.textConflicts.single.where, editor.textConflicts.single.by),
        ('OTTO', 'Regie'),
      );
      final otto = there('figure:otto');
      expect((otto['weight'], otto['age']), ('side', '50'));
      expect(otto.people, ['7']);
      // One is what the other said, and more.
      expect(otto['fear'], 'Den Winter');
      final sheet = there('scene:s2');
      expect(
        (sheet['goal'], sheet['turn'], sheet['level']),
        ('Eintreten', 'Er geht', '2'),
      );
      expect(editor.saveState, SaveState.saved);
      editor.resolveText(editor.textConflicts.single.id, keepMine: true);
      await tester.pass(3);
      expect(there('figure:otto')['want'], 'Kuchen');
      expectSettled(editor, device);
      await tester.close(editor);
    });

    testWidgets('Weitergetippt, während der Anfang unterwegs ist', (
      tester,
    ) async {
      server = ScriptServer(teaPlay());
      final device = Device(server, 'Leo')
        ..latency = const Duration(seconds: 1);
      final editor = await tester.open(device);
      await tester.pass(3);
      editor.writeConcept({'logline': 'Ein Kö', 'theme': 'Hun'});
      server.change([
        CardInsert(card(CardKind.concept, conceptId, {'logline': 'Tee'})),
      ]);
      await tester.pass(1.5);
      editor
        ..writeConcept({'logline': 'Eine Königin friert'})
        ..writeConcept({'theme': 'Kälte'});
      await tester.pass(12);
      expect(
        editor.textConflicts.map(brief),
        ['logline: Eine Königin friert / Tee'],
        reason: 'what was corrected is no version of its own',
      );
      expect(editor.card(conceptId)!['logline'], 'Eine Königin friert');
      expect(there(conceptId)['theme'], 'Kälte');
      expect(editor.saveState, SaveState.saved);
      await tester.close(editor);
    });

    testWidgets('Zurücknehmen löscht nicht, was der andere begonnen hat', (
      tester,
    ) async {
      for (final reload in [false, true]) {
        server = ScriptServer(teaPlay());
        final device = Device(server, 'Leo');
        final editor = await tester.open(device);
        await tester.pass(1);
        device.trouble = Trouble.offline;
        editor.writeConcept({'theme': 'Kälte'});
        server.change([
          CardInsert(card(CardKind.concept, conceptId, {'logline': 'Tee'})),
        ]);
        if (reload) server.resetSeq = server.model.seq;
        await tester.pass(2);
        device.trouble = Trouble.none;
        await tester.pass(40);
        expect(there(conceptId)['theme'], 'Kälte');
        editor.undo();
        await tester.pass(3);
        expect(there(conceptId)['logline'], 'Tee');
        expectSettled(editor, device);
        await tester.close(editor);
      }
    });

    testWidgets('Zurück nimmt dort nur das Eigene, nicht den Schritt davor', (
      tester,
    ) async {
      for (final reload in [false, true]) {
        server = ScriptServer(teaPlay());
        final device = Device(server, 'Leo');
        final editor = await tester.open(device);
        await tester.pass(1);
        editor.addPage(title: 'Davor');
        await tester.pass(3);
        device.trouble = Trouble.offline;
        for (final want in ['K', 'Ku', 'Kuchen']) {
          editor.writeFigure('role:otto', {'want': want});
        }
        editor.writeFigure('role:otto', {'fear': 'Den Winter'});
        server.change([
          CardInsert(
            card(CardKind.figure, 'figure:otto', {
              'title': 'OTTO',
              'role': 'otto',
              'secret': 'Kann nicht lesen',
              'fear': 'Den',
            }),
          ),
        ]);
        if (reload) server.resetSeq = server.model.seq;
        await tester.pass(2);
        device.trouble = Trouble.none;
        await tester.pass(40);
        List<String> sheet() => [
          for (final field in ['want', 'fear', 'secret'])
            there('figure:otto')[field],
        ];
        expect(sheet(), ['Kuchen', 'Den Winter', 'Kann nicht lesen']);
        editor
          ..undo()
          ..undo();
        await tester.pass(3);
        final now = sheet(), why = 'reload: $reload';
        expect((now.first, now.last), ('', 'Kann nicht lesen'), reason: why);
        expect(there('figure:otto').role, 'otto');
        expect(
          editor.story.pages.map((page) => page.title),
          contains('Davor'),
          reason: why,
        );
        editor.redo();
        await tester.pass(3);
        expect(sheet().first, 'Kuchen', reason: why);
        expectSettled(editor, device);
        await tester.close(editor);
      }
    });

    testWidgets('Zurück und wieder vor, ehe der Server den Anfang bestätigt '
        'hat: der andere behält seinen Text', (tester) async {
      // Begun by the other one, or by oneself and then written on by them.
      for (final (begunHere, reload) in [
        (false, false),
        (false, true),
        (true, false),
        (true, true),
      ]) {
        server = ScriptServer(teaPlay());
        final device = Device(server, 'Leo');
        final editor = await tester.open(device);
        await tester.pass(1);
        void theirs() => server.change([
          if (begunHere)
            UpdateOp(EntryType.card, conceptId, set: {'logline': 'Tee'})
          else
            CardInsert(card(CardKind.concept, conceptId, {'logline': 'Tee'})),
        ]);
        if (!begunHere) theirs();
        device.trouble = Trouble.lostAnswer;
        editor.writeConcept({'theme': 'Kälte'});
        await tester.pass(3);
        if (begunHere) theirs();
        editor
          ..undo()
          ..redo();
        if (reload) server.resetSeq = server.model.seq;
        await tester.pass(1);
        device.trouble = Trouble.none;
        await tester.pass(40);
        final now = there(conceptId), why = '$begunHere, $reload';
        expect(now['logline'], 'Tee', reason: why);
        expect(
          [now['theme'], ...editor.textConflicts.map((c) => c.mine)],
          contains('Kälte'),
          reason: why,
        );
        await tester.close(editor);
      }
    });

    testWidgets('Der eigene Anfang lässt sich ganz zurücknehmen', (
      tester,
    ) async {
      server = ScriptServer(teaPlay());
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.lostAnswer;
      editor.writeConcept({'theme': 'Kälte'});
      await tester.pass(3);
      server.resetSeq = server.model.seq;
      device.trouble = Trouble.none;
      await tester.pass(40);
      editor.undo();
      await tester.pass(3);
      expect(server.model.card(conceptId), isNull);
      expectSettled(editor, device);
      await tester.close(editor);
    });
  });

  group('Löschen und Zurückholen', () {
    testWidgets('Gelöscht, während ich schreibe: der Text bleibt', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      editor.updateCard('klopft', {
        'text': 'Dreimal, dann Stille.',
        'step': 'turn',
      });
      server.change([const CardDelete('klopft')]);
      await tester.pass(5);
      expect(editor.card('klopft'), isNull);
      final kept = editor.textConflicts.single;
      expect(brief(kept), 'text: Dreimal, dann Stille. / -');
      expect(kept.where, 'Schritt – Es klopft');
      expect(editor.saveState, SaveState.saved);
      // It comes back: the choice is there again.
      server.change([
        CardInsert(card(CardKind.beat, 'klopft', {'title': 'Es klopft'})),
      ]);
      await tester.pass(4);
      expect(editor.textConflicts.single.theirs, '');
      editor.resolveText(kept.id, keepMine: true);
      await tester.pass(3);
      expect(there('klopft').text, 'Dreimal, dann Stille.');
      expectSettled(editor, device);
      await tester.close(editor);
    });

    testWidgets('Was ich selbst lösche, fragt niemand mehr', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      editor
        ..updateCard('idee', {'text': 'Meiner'})
        ..deleteCard('idee');
      theirs('idee', {'text': 'Ihrer'});
      await tester.pass(2);
      device.trouble = Trouble.none;
      await tester.pass(40);
      expect(server.model.card('idee'), isNull);
      expectSettled(editor, device);
      await tester.close(editor);
    });

    for (final sent in [false, true]) {
      testWidgets('Zurückgeholt mit allem, was andere dort änderten'
          '${sent ? ', auch wenn das Löschen schon angekommen war' : ''}', (
        tester,
      ) async {
        final device = Device(server, 'Leo');
        final editor = await tester.open(device);
        await tester.pass(1);
        if (!sent) device.trouble = Trouble.offline;
        theirs('klopft', {'text': 'Dreimal.', 'scene': 's3', 'done': true});
        theirs('klopft', {
          'links': ['role:gast'],
          'order': '',
        });
        editor.deleteCard('klopft');
        if (sent) await tester.during(editor.flush());
        editor.undo();
        await tester.pass(2);
        device.trouble = Trouble.none;
        await tester.pass(40);
        final beat = there('klopft');
        expect(
          (beat.title, beat.text, beat.scene, beat.done, beat.order),
          ('Es klopft', 'Dreimal.', 's3', true, ''),
        );
        expect(beat.links, ['role:gast']);
        expectSettled(editor, device);
        await tester.close(editor);
      });
    }

    testWidgets('Hatte ich dort selbst geschrieben, steht beides zur Wahl', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      editor
        ..updateCard('idee', {'text': 'Meiner', 'pinned': true})
        ..deleteCard('idee')
        ..undo();
      theirs('idee', {'text': 'Ihrer', 'title': 'Torte'});
      await tester.pass(2);
      device.trouble = Trouble.none;
      await tester.pass(40);
      expect(editor.textConflicts.map(brief), ['text: Meiner / Ihrer']);
      expect((there('idee').title, there('idee').pinned), ('Torte', true));
      expect(editor.saveState, SaveState.saved);
      await tester.close(editor);
    });

    testWidgets('Inzwischen neu begonnen: beides bleibt', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      editor
        ..updateCard(conceptId, {'theme': 'Kälte'})
        ..deleteCard(conceptId);
      await tester.pass(2);
      server.change([
        CardInsert(card(CardKind.concept, conceptId, {'logline': 'Neu.'})),
      ]);
      await tester.pass(4);
      editor.undo();
      await tester.pass(3);
      expect(editor.textConflicts.map(brief), [
        'logline: Der Tee wird kalt. / Neu.',
      ]);
      expect(there(conceptId)['theme'], 'Kälte');
      // Going on from here takes back only what came with it.
      editor
        ..resolveText(editor.textConflicts.single.id, keepMine: false)
        ..redo();
      await tester.pass(3);
      expect(there(conceptId)['logline'], 'Neu.');
      expectSettled(editor, device);
      await tester.close(editor);
    });
  });

  group('Rollen in Karten', () {
    testWidgets('Zusammengelegt nimmt die Karten mit und gibt sie zurück', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      final before = fingerprintInAnyOrder(editor.source);
      final told = _Told(editor);
      // Otto has no sheet yet: he gets the one of the guest.
      editor.mergeRoles(from: 'gast', into: 'otto');
      expect(told.take(), (1, 1, 0));
      expect(editor.card('figure:gast')!.role, 'otto');
      expect(editor.card('paar')!.links, ['role:ida', 'role:otto']);
      final merged = fingerprintInAnyOrder(editor.source);
      await tester.pass(2);
      expect([for (final op in opsOf(device)) op['op']], ['role.merge']);
      expect(
        [for (final op in jsonList(server.batches.last['ops'])) op['op']],
        ['role.merge', 'card.update', 'card.update'],
      );
      expect(fingerprintInAnyOrder(editor.source), merged);
      expect(told.take(), (0, 0, 0));
      editor.undo();
      expect(told.take(), (1, 1, 0));
      expect(fingerprintInAnyOrder(editor.source), before);
      await tester.pass(3);
      expect(fingerprintInAnyOrder(editor.source), before);
      expectSettled(editor, device);
      editor.redo();
      await tester.pass(3);
      expect(fingerprintInAnyOrder(editor.source), merged);
      expectSettled(editor, device);
      await tester.close(editor);
    });

    testWidgets('Haben beide einen Bogen, bleibt einer ohne Rolle', (
      tester,
    ) async {
      server.change([
        const UpdateOp(
          EntryType.card,
          'figure:gast',
          rev: 1,
          set: {'title': ''},
        ),
      ]);
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      final before = fingerprintInAnyOrder(editor.source);
      editor.mergeRoles(from: 'gast', into: 'ida');
      final guest = editor.card('figure:gast')!;
      expect((guest.title, guest.role, guest['want']), ('GAST', '', 'Kuchen'));
      expect(guest.links, ['role:ida', 'scene:s2']);
      expect(editor.card('paar')!.links, ['role:ida']);
      await tester.pass(2);
      expectSettled(editor, device);
      editor.undo();
      await tester.pass(3);
      expect(fingerprintInAnyOrder(editor.source), before);
      expectSettled(editor, device);
      await tester.close(editor);
    });

    for (final deleted in [true, false]) {
      testWidgets('Umbenannt und dann ohne Rolle heißt der Bogen wie zuletzt '
          '(${deleted ? 'gelöscht' : 'zusammengelegt'})', (tester) async {
        final device = Device(server, 'Leo');
        final editor = await tester.open(device);
        final id = editor.roleNamed('ALMA');
        editor.writeFigure(roleRef(id), {'want': 'Kuchen'});
        await tester.pass(2);
        editor.renameRole(id, 'CLARA');
        await tester.pass(30);
        deleted
            ? editor.deleteRole(id)
            : editor.mergeRoles(from: id, into: 'ida');
        final idea = editor.story.figures.last;
        expect((idea.name, idea.inPlay), ('CLARA', false));
        await tester.pass(2);
        expectSettled(editor, device);
        editor.undo();
        expect(editor.story.figure(roleRef(id))!['want'], 'Kuchen');
        await tester.pass(2);
        expectSettled(editor, device);
        await tester.close(editor);
      });
    }

    testWidgets('Auch ohne Verbindung und mit einem Bogen von anderswo', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      editor
        ..mergeRoles(from: 'gast', into: 'otto')
        ..updateCard('figure:gast', {'fear': 'Regen'})
        ..updateCard('paar', {'title': 'Verwandt'});
      server.change([
        CardInsert(
          card(CardKind.figure, 'figure:otto', {
            'title': 'OTTO',
            'role': 'otto',
          }),
        ),
      ]);
      await tester.pass(2);
      device.trouble = Trouble.none;
      await tester.pass(40);
      expect(there('figure:gast').role, '');
      expect(there('figure:gast')['fear'], 'Regen');
      expect(there('figure:otto').role, 'otto');
      expect(there('paar').title, 'Verwandt');
      expect(there('paar').links, ['role:ida', 'role:otto']);
      expectSettled(editor, device);
      await tester.close(editor);
    });

    testWidgets('Geschrieben über eine Rolle, die inzwischen eine andere ist', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      editor
        ..updateCard('paar', {
          'links': ['role:ida', 'role:gast', 'scene:s1'],
        })
        ..updateCard('idee', {
          'links': ['role:gast'],
        });
      final id = editor.addCard(
        CardKind.event,
        fields: {
          'title': 'Ankunft',
          'links': ['role:gast', 'role:otto'],
        },
      );
      server.change([const RoleMerge('gast', 'otto')]);
      await tester.pass(2);
      device.trouble = Trouble.none;
      await tester.pass(40);
      expect(there('paar').links, ['role:ida', 'role:otto', 'scene:s1']);
      expect(there('idee').links, ['role:otto']);
      expect(there(id).links, ['role:otto']);
      expectSettled(editor, device);
      await tester.close(editor);
    });

    for (final latency in [40, 1000]) {
      testWidgets('Dieselbe neue Rolle bei zweien: Karten zeigen auf die, die '
          'es gibt, nach $latency ms', (tester) async {
        final device = Device(server, 'Leo')
          ..latency = Duration(milliseconds: latency);
        final editor = await tester.open(device);
        await tester.pass(3);
        // Begun as an idea and taken into the play in the same breath.
        final ref = editor.addFigure('Köchin', fields: {'want': 'Feierabend'});
        final cook = editor.takeIntoPlay(ref)!;
        final id = ref.substring('card:'.length);
        final page = editor.addPage(title: 'Herd', links: ['role:$cook']);
        server.change([const RoleInsert(SourceRole(id: 'r9', name: 'KÖCHIN'))]);
        await tester.pass(1.5);
        // With a long way, while all of that is on its way.
        final late = editor.addPage(
          title: 'Ofen',
          links: [if (latency == 1000) 'role:$cook' else 'role:r9'],
        );
        final line = editor.insertBlock(
          sceneId: 's3',
          kind: BlockKind.dialogue,
          text: 'Heiß!',
          roles: [if (latency == 1000) cook else 'r9'],
        );
        if (latency == 1000) editor.updateRole(cook, description: 'Müde');
        await tester.pass(20);
        expect(there(id).role, 'r9');
        expect(there(page).links, ['role:r9']);
        expect(there(late).links, ['role:r9']);
        expect(server.model.block(line)!.roles, ['r9']);
        if (latency == 1000) {
          expect(server.model.role('r9')!.description, 'Müde');
        }
        expectSettled(editor, device);
        // Going back still finds it under its new id.
        while (editor.canUndo) {
          editor.undo();
        }
        await tester.pass(10);
        expect(server.model.card(id), isNull);
        expectSettled(editor, device);
        await tester.close(editor);
      });
    }
  });

  group('Begonnen und gleich wieder gelöscht', () {
    // What somebody else began under the same id is not meant.
    for (final (name, trouble, latency) in [
      ('ohne Verbindung', Trouble.offline, 40),
      ('unterwegs', Trouble.none, 1500),
    ]) {
      for (final (reload, logline) in [
        (false, 'Tee'),
        (true, 'Tee'),
        // What was begun here is part of theirs: the server sees no quarrel.
        (false, 'Kälte'),
      ]) {
        testWidgets('Der Stoff des anderen bleibt, $name, $logline'
            '${reload ? ', alles neu geladen' : ''}', (tester) async {
          server = ScriptServer(teaPlay());
          final device = Device(server, 'Leo');
          final editor = await tester.open(device);
          await tester.pass(1);
          device
            ..trouble = trouble
            ..latency = Duration(milliseconds: latency);
          editor.writeConcept({'logline': 'Kälte'});
          final theirs = {'logline': logline, 'theme': 'Hunger'};
          server.change([
            CardInsert(card(CardKind.concept, conceptId, theirs)),
          ]);
          if (reload) server.resetSeq = server.model.seq;
          await tester.pass(1.2);
          editor.writeConcept({'logline': 'Kälte und Eis'});
          editor.undo();
          while (editor.canUndo) {
            editor.undo();
          }
          expect(editor.card(conceptId), isNull);
          await tester.pass(2);
          device.trouble = Trouble.none;
          await tester.pass(50);
          expect(there(conceptId).fields, theirs);
          expectSettled(editor, device);
          await tester.close(editor);
        });
      }
    }

    testWidgets('Nichts davon geht hinaus', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      final id = editor.addCard(CardKind.page, fields: {'title': 'Ups'});
      editor
        ..updateCard(id, {'pinned': true})
        ..deleteCard(id);
      expect(device.hasUnsent, isFalse, reason: device.unsent);
      await tester.pass(3);
      expect(opsOf(device), isEmpty);
      // It can come back all the same.
      editor.undo();
      await tester.pass(3);
      expect((there(id).title, there(id).pinned), ('Ups', true));
      expectSettled(editor, device);
      await tester.close(editor);
    });
  });

  group('Viel auf einmal', () {
    testWidgets('Lange Texte gehen in mehreren Paketen, kein Wort fehlt', (
      tester,
    ) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      final ids = [
        for (var i = 0; i < 90; i++)
          editor.addCard(
            CardKind.page,
            fields: {'title': 'Seite $i', 'text': '$i ${'ä' * 19000}'},
          ),
      ];
      editor.flush();
      await tester.pass(20);
      expect(device.sent.length, greaterThan(1));
      for (final body in device.sent) {
        expect(utf8.encode(jsonEncode(body)).length, lessThan(4 * 1024 * 1024));
      }
      for (final (i, id) in ids.indexed) {
        expect(there(id).text, startsWith('$i ä'));
      }
      expectSettled(editor, device);
      await tester.close(editor);
    });

    testWidgets('Dieselbe Karte mehrmals in einem Paket', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      device.trouble = Trouble.offline;
      final cook = editor.takeIntoPlay(editor.addFigure('KÖCHIN'))!;
      editor
        ..updateCard('klopft', {'text': 'Erst'})
        // In between, so that the second change cannot join the first.
        ..mergeRoles(from: 'gast', into: 'otto')
        ..updateCard('klopft', {'text': 'Erst und dann'})
        ..updateCard('klopft', {
          'links': ['role:$cook'],
        })
        ..deleteCard('idee')
        ..undo()
        ..updateCard('idee', {'text': 'Wieder da'});
      theirs('klopft', {'title': 'Es pocht'});
      await tester.pass(2);
      device.trouble = Trouble.none;
      await tester.pass(40);
      final ops = opsOf(device);
      expect(
        ops.where((op) => op['op'] == 'card.update' && op['id'] == 'klopft'),
        hasLength(greaterThan(1)),
      );
      expect(
        (there('klopft').title, there('klopft').text),
        ('Es pocht', 'Erst und dann'),
      );
      expect(there('klopft').links, ['role:$cook']);
      expect(there('idee').text, 'Wieder da');
      expectSettled(editor, device);
      await tester.close(editor);
    });

    testWidgets('Fehlt hier eine Karte, die es gibt, wird alles neu geladen', (
      tester,
    ) async {
      server = ScriptServer(teaPlay());
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      // Without a batch that says so.
      server.model.apply(
        CardInsert(card(CardKind.concept, conceptId, {'logline': 'Tee'})),
      );
      editor.writeConcept({'theme': 'Kälte', 'structure': 'three'});
      await tester.pass(6);
      expect(editor.card(conceptId)!['logline'], 'Tee');
      expect(
        (there(conceptId)['theme'], there(conceptId)['structure']),
        ('Kälte', 'three'),
      );
      expectSettled(editor, device);
      await tester.close(editor);
    });
  });

  group('Text aus einem gelöschten Entwurf', () {
    test('Jede Karte steht mit ihrem Namen und den Fragen des Bogens da', () {
      final script = ScriptModel.of(teaStory());
      final ops = <ScriptOp>[
        const UpdateOp(
          EntryType.card,
          conceptId,
          set: {'theme': 'Kälte', 'structure': 'three'},
        ),
        const UpdateOp(EntryType.card, 'figure:ida', set: {'want': 'Zucker'}),
        // Nobody wrote anything there.
        const UpdateOp(EntryType.card, 'klopft', set: {'order': 'x'}),
        CardInsert(
          card(CardKind.figure, 'figure:otto', {
            'title': 'OTTO',
            'role': 'otto',
          }),
        ),
        CardInsert(
          card(CardKind.scene, 'scene:s2', {'scene': 's2', 'goal': 'Rein'}),
        ),
        CardInsert(
          card(CardKind.page, 'neu', {'title': 'Zucker', 'text': 'Zwei\nDrei'}),
        ),
        CardInsert(card(CardKind.strand, 'frost', {'title': 'Frost'})),
        const UpdateOp(EntryType.card, 'paar', set: {'back': 'Ein Fremder'}),
        const UpdateOp(EntryType.card, 'paar', set: {'title': 'Verwandt'}),
        const UpdateOp(EntryType.card, 'idee', set: {'text': 'Weg damit'}),
        const CardDelete('idee'),
      ];
      ops.forEach(script.apply);
      expect(unsentText(ops, script: script).split('\n\n'), [
        'Stoff\nThema: Kälte',
        'IDA\nWill: Zucker',
        'Szene 2 – Der Gast\nZiel: Rein',
        'Notizbuch – Zucker\nZwei\nDrei',
        'Strang – Frost',
        'IDA und GAST\nVerhältnis: Verwandt\n'
            'So sieht es die andere Seite: Ein Fremder',
      ]);
      // Of a script this device does not know, only the text is left.
      expect(unsentText(ops).split('\n\n'), [
        'Thema: Kälte',
        'Will: Zucker',
        'Szenenbogen\nZiel: Rein',
        'Notizbuch – Zucker\nZwei\nDrei',
        'Strang – Frost',
        'Titel: Verwandt\nSo sieht es die andere Seite: Ein Fremder',
      ]);
    });

    testWidgets('Auch was zur Wahl stand, mit seiner Frage', (tester) async {
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      editor
        ..updateCard('figure:ida', {'want': 'Gesellschaft'})
        ..updateCard('paar', {'text': 'Vertraut'});
      theirs('figure:ida', {'want': 'Zucker'});
      theirs('paar', {'text': 'Fremd'});
      await tester.pass(4);
      expect(editor.textConflicts, hasLength(2));
      device.trouble = Trouble.offline;
      editor.updateCard('idee', {'text': 'Feucht.'});
      await tester.pass(2);
      device.refusal = const ApiException(
        'Dieses Drehbuch gibt es nicht mehr.',
        statusCode: 404,
        code: 'not_found',
      );
      device.trouble = Trouble.none;
      await tester.pass(40);
      await tester.close(editor);
      final lost = jsonMap(
        jsonDecode(
          device.stored.entries
              .singleWhere((e) => e.key.startsWith('unsent/script_lost:'))
              .value,
        ),
      );
      expect(textValue(lost['text']).split('\n\n'), [
        'Notizbuch – Kekse\nFeucht.',
        'IDA, Will: Gesellschaft\n'
            'IDA und GAST, So sieht es die eine Seite: Vertraut',
      ]);
    });
  });

  group('Wer was sieht', () {
    const figures = StoryAccess(writes: true, areas: {StoryArea.figures});

    testWidgets('Ohne Angabe des Servers ist alles offen', (tester) async {
      final editor = await tester.open(Device(server, 'Leo'));
      await tester.pass(1);
      expect(editor.access.value, StoryAccess.all);
      await tester.close(editor);
    });

    testWidgets('Der Rest kommt nicht an und lässt sich nicht schreiben', (
      tester,
    ) async {
      server.share('Leo', figures);
      final device = Device(server, 'Leo');
      final editor = await tester.open(device);
      await tester.pass(1);
      expect(editor.access.value, figures);
      expect({for (final c in editor.source.cards) c.kind}, {CardKind.figure});

      editor
        ..addPage(title: 'Heimlich')
        ..addStrand(title: 'Heimlich')
        ..updateCard('figure:ida', {
          'people': ['7'],
        })
        ..deleteCard('idee');
      expect(editor.canUndo, isFalse);
      editor.updateCard('figure:ida', {'want': 'Kuchen'});
      await tester.pass(3);
      expect(
        [for (final op in opsOf(device)) op['set']],
        [
          {'want': 'Kuchen'},
        ],
      );
      await tester.close(editor);
    });

    testWidgets('Eine zurückgenommene Freigabe nimmt die Karten mit', (
      tester,
    ) async {
      server.share('Leo', StoryAccess.all);
      var device = Device(server, 'Leo');
      var editor = await tester.open(device);
      await tester.pass(1);
      expect(device.stored.values.join(), contains('Trocken.'));

      server.share('Leo', figures);
      var told = 0;
      editor.access.addListener(() => told++);
      await tester.pass(8);
      expect(told, 1);
      expect(editor.access.value, figures);
      expect(editor.card('idee'), isNull);
      expect(editor.saveState, SaveState.saved);

      server.share('Leo', StoryAccess.none);
      await tester.pass(8);
      expect(editor.source.cards, isEmpty);
      await tester.close(editor);
      // Not on the device either, where one could look it up without the app.
      final kept = device.stored.values.join();
      for (final secret in ['Trocken.', 'Kuchen', 'Der kalte Tee']) {
        expect(kept, isNot(contains(secret)));
      }

      // And it is known right away the next time, also without the net.
      device = device.restarted()..trouble = Trouble.offline;
      editor = await tester.open(device);
      expect(editor.access.value, StoryAccess.none);
      await tester.close(editor);
    });

    testWidgets(
      'Was unterwegs war, geht nicht mehr hin, aber auch nicht verloren',
      (tester) async {
        server.share('Leo', StoryAccess.all);
        final device = Device(server, 'Leo');
        final editor = await tester.open(device);
        await tester.pass(1);
        device.trouble = Trouble.offline;
        editor
          ..updateCard('idee', {'text': 'Mit Zucker.'})
          ..addPage(text: 'Noch ein Einfall')
          ..updateBlock('b1', text: 'Tee?');
        await tester.pass(2);
        server.share('Leo', figures);
        device.trouble = Trouble.none;
        await tester.pass(40);
        expect(there('idee').text, 'Trocken.');
        expect(server.model.block('b1')!.text, 'Tee?');
        expect(editor.saveState, SaveState.saved);
        // What one wrote oneself is there to be copied, and only that.
        expect(editor.textConflicts.map((c) => c.mine), [
          'Mit Zucker.',
          'Noch ein Einfall',
        ]);
        for (final text in [...editor.textConflicts]) {
          expect(text.theirs, isNull);
          editor.resolveText(text.id, keepMine: false);
        }
        await tester.pass(2);
        expect(device.hasUnsent, isFalse, reason: device.unsent);
        await tester.close(editor);
      },
    );

    testWidgets('Eine Kopie ohne Angabe gilt nichts mehr', (tester) async {
      server.share('Leo', figures);
      var device = Device(server, 'Leo');
      var editor = await tester.open(device);
      await tester.pass(1);
      await tester.close(editor);
      // As 0.20.0 has left it.
      device = device.restarted();
      for (final key in [...device.stored.keys]) {
        final copy = decoded(device.stored[key]!);
        if (!copy.containsKey('source')) continue;
        copy
          ..remove('story')
          ..['source'] = server.model.source.toJson();
        device.stored[key] = jsonEncode(copy);
      }
      editor = await tester.open(device);
      expect(editor.access.value, isNot(StoryAccess.all));
      await tester.pass(3);
      expect(editor.access.value, figures);
      expect(editor.card('idee'), isNull);
      expect(device.stored.values.join(), isNot(contains('Trocken.')));
      await tester.close(editor);
    });
  });
}
