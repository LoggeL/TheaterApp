import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/casting/ui/casting_screen.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/story/kit/kit.dart';
import 'package:theater_app/features/script_editor/ui/story/wishes/wish_board.dart';
import 'package:theater_app/features/script_editor/ui/story/wishes/wish_cast_view.dart';

import 'app_controller_test.dart' show TestServer;
import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords, ensembleServer, personName;
import 'script_editor_planning_fixture.dart' show longPlay;
import 'script_editor_ui_memory.dart' show emptySource;
import 'story_fixture.dart';
import 'story_wish_test.dart' show castBus, leave, theatre;

/// Two at once in scenes 1 to 3, a change in no time, somebody cast, somebody
/// from outside and somebody open.
MemoryEditor fullEditor() => storyEditor()
  ..wishFor('role:MARTA', ['7', '12'], guest: 'Robin Fern')
  ..wishFor('role:PAUL', ['7'])
  ..wishFor('role:WIRT', ['9'])
  ..wishFor('role:BUSFAHRER', ['9', '5']);

/// Of somebody who may write, but is no admin.
class _WritersServer extends TestServer {
  @override
  JsonMap get user => {
    ...super.user,
    'role': 'member',
    'permissions': ['script'],
  };
}

void main() {
  setUpAll(loadStoryFonts);

  late AppController controller;
  late TestServer server;
  late List<String> opened;

  // The app starts with real timers.
  Future<void> start(
    WidgetTester tester, {
    int people = 24,
    Map<String, int> casting = const {},
  }) async {
    server = ensembleServer(people: people);
    castBus(server, casting);
    controller = (await tester.runAsync(() => theatre(server)))!;
    addTearDown(controller.dispose);
  }

  Widget page(
    ScriptEditor editor, {
    AppController? controller,
    Brightness brightness = Brightness.light,
  }) {
    opened = [];
    final desk = StoryDesk(
      editor: editor,
      controller: controller,
      openBlock: (id) => opened.add('block:$id'),
      openScene: (id) => opened.add('scene:$id'),
      show: (area) => opened.add(area.name),
    );
    addTearDown(desk.dispose);
    return stageApp(
      Scaffold(
        body: SafeArea(child: WishCastView(story: desk)),
      ),
      brightness: brightness,
    );
  }

  Finder row(String title) =>
      find.ancestor(of: find.text(title), matching: find.byType(SheetRow));
  Finder inRow(String title, String text) =>
      find.descendant(of: row(title), matching: find.text(text));
  Finder inPicker(Finder finder) => find.descendant(
    of: find.byWidgetPredicate((w) => w is Dialog || w is BottomSheet),
    matching: finder,
  );
  Future<void> press(WidgetTester tester, Finder finder) async {
    if (finder.hitTestable().evaluate().isEmpty) {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
    }
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  List<String> people(ScriptEditor editor, String role) =>
      editor.card('figure:$role')?.people ?? const [];

  group('read out of the wishes', () {
    WishBoard board(
      ScriptEditor editor, [
      Map<String, int> casting = const {},
    ]) => WishBoard(
      WishCast.of(
        editor.story,
        members: [
          for (var id = 1; id <= 14; id++)
            TheaterMember(id: id, name: personName(id)),
        ],
        casting: casting,
      ),
    );
    List<String> names(Iterable<Figure> figures) => [
      for (final figure in figures) figure.name,
    ];

    test('the same two characters are one hint, whatever the scenes', () {
      final all = board(fullEditor());
      final clash = all.clashes.single;
      expect(clash.player.personId, 7);
      expect(names(clash.figures), containsAll(['MARTA', 'PAUL']));
      expect(clash.places.map((p) => p.scene.id), ['s1', 's2', 's3']);
      final book = all.cast.book;
      expect(
        all.clashOf(book.figure('role:MARTA')!),
        'In Szene 1, 2 und 3 auch PAUL',
      );
      expect(all.clashOf(book.figure('role:WIRT')!), isNull);
      // MARTA and PAUL are no change: nobody can be both to begin with.
      final change = all.changes.single;
      expect((change.from.name, change.to.name), ('WIRT', 'BUSFAHRER'));
      expect(change.player.personId, 9);
    });

    test('only named in a direction is not certain', () {
      final editor = storyEditor()
        ..wishFor('role:WIRT', ['1'])
        ..wishFor('role:BUSFAHRER', ['1']);
      expect(board(editor).clashes, isEmpty);
      editor.insertBlock(
        sceneId: 's4',
        kind: BlockKind.direction,
        text: 'Der WIRT winkt.',
      );
      final all = board(editor);
      expect(all.clashes.single.certain, isFalse);
      expect(
        all.clashOf(all.cast.book.figure('role:WIRT')!),
        'In Szene 4 vielleicht auch BUSFAHRER',
      );
    });

    test('suggests who was to step in, then who is free for less', () {
      var all = board(fullEditor());
      var swap = all.swapFor(all.clashes.single.figures)!;
      expect((swap.cast.figure.name, swap.by.id), ('MARTA', 12));
      expect(swap.wished, isTrue);

      // The one who was to step in is in scene 2 already.
      final editor = fullEditor()
        ..wishFor('role:FRAU KRÖGER', ['12'])
        ..writeFigure('role:PAUL', {'weight': 'small'});
      all = board(editor);
      swap = all.swapFor(all.clashes.single.figures)!;
      expect(swap.wished, isFalse);
      expect(swap.cast.figure.name, 'PAUL', reason: 'the smaller part');
      expect(all.cast.clashesOf(swap.cast.figure, swap.by.id), isEmpty);

      // What is cast in the app is not for changing here.
      all = board(editor, {'PAUL': 7});
      swap = all.swapFor(all.clashes.single.figures)!;
      expect(swap.cast.figure.name, 'MARTA');
      all = board(editor, {'PAUL': 7, 'MARTA': 7});
      expect(all.clashes, hasLength(1));
      expect(all.swapFor(all.clashes.single.figures), isNull);
    });

    test('taking over keeps everybody else who was wished for', () {
      final editor = storyEditor()
        ..wishFor('role:MARTA', ['7', '99', '12', '4'])
        ..wishFor('role:PAUL', ['7']);
      final all = board(editor), marta = all.cast.castOf('role:MARTA')!;
      editor.takeOver(WishSwap(marta, all.cast.members[3]));
      final by = '${all.cast.members[3].id}';
      expect(people(editor, 'MARTA'), [
        by,
        for (final id in ['99', '12', '4'])
          if (id != by) id,
      ]);
      editor.undo();
      expect(people(editor, 'MARTA'), ['7', '99', '12', '4']);

      // Somebody from outside makes way as well.
      final kind = board(editor).cast.castOf('role:KIND')!;
      editor.takeOver(WishSwap(kind, all.cast.members.first));
      expect(editor.story.figure('role:KIND')!.guest, '');
      editor.undo();
      expect(editor.story.figure('role:KIND')!.guest, 'Nichte von Clara');
    });

    test('people: the most text first, then who is free', () {
      final (busy, free) = board(fullEditor(), {'FRAU KRÖGER': 2}).people;
      expect(busy.map((p) => p.name), [
        personName(7),
        personName(2),
        personName(9),
        'Nichte von Clara',
      ]);
      final greta = busy.first;
      expect(names(greta.plays.map((c) => c.figure)), ['PAUL', 'MARTA']);
      expect(greta.load!.scenes, 3);
      expect(greta.load!.words, greaterThan(0));
      // Everybody else, those who would step in and the outsider too.
      expect(free, hasLength(14 - 3 + 1));
      WishPerson of(String name) => free.firstWhere((p) => p.name == name);
      expect(names(of(personName(12)).standsIn), ['MARTA']);
      expect(names(of(personName(5)).standsIn), ['BUSFAHRER']);
      expect(names(of('Robin Fern').standsIn), ['MARTA']);
      expect(of('Robin Fern').member, isNull);
      expect(of(personName(1)).standsIn, isEmpty);
    });
  });

  testWidgets('a character gets somebody, and it can be taken back', (
    tester,
  ) async {
    setDevice(tester, const Size(1440, 900));
    await start(tester);
    final editor = storyEditor();
    await tester.pumpWidget(page(editor, controller: controller));
    expect(find.text('3 von 7 Figuren haben jemanden'), findsOneWidget);
    expect(find.textContaining('niemand wird benachrichtigt'), findsOneWidget);
    expect(find.textContaining('bleibt davon unberührt'), findsOneWidget);
    expect(inRow('WIRT', 'Offen'), findsOneWidget);

    // With the keyboard, down the list before the hints beside it.
    Focus.of(tester.element(find.text('Nach Menschen'))).requestFocus();
    await tester.pump();
    bool focused(String title) =>
        Focus.of(tester.element(find.text(title))).hasPrimaryFocus;
    for (final title in ['PAUL', 'MARTA', 'WIRT']) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(focused(title), isTrue, reason: title);
      if (title == 'WIRT') break;
      // Its menu.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Wen siehst du als WIRT?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey(1)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey(2)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    expect(people(editor, 'WIRT'), ['1', '2']);
    expect(find.text('4 von 7 Figuren haben jemanden'), findsOneWidget);
    expect(inRow('WIRT', personName(1)), findsOneWidget);
    expect(inRow('WIRT', 'Wunsch'), findsOneWidget);
    expect(inRow('WIRT', 'Ersatz: ${personName(2)}'), findsOneWidget);
    expect(controller.pendingCount, 0, reason: 'nobody hears of it');

    await press(tester, find.byTooltip('Mehr zu WIRT'));
    await tester.tap(find.text('Offen lassen'));
    await tester.pumpAndSettle();
    expect(people(editor, 'WIRT'), isEmpty);
    expect(inRow('WIRT', 'Offen'), findsOneWidget);
    expect(find.text('WIRT bleibt offen'), findsOneWidget);
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(people(editor, 'WIRT'), ['1', '2']);
    expect(inRow('WIRT', personName(1)), findsOneWidget);

    await press(tester, find.byTooltip('Mehr zu WIRT'));
    await tester.tap(find.text('Zum Bogen'));
    await tester.pumpAndSettle();
    expect(opened, ['figures']);
    await leave(tester);
  });

  testWidgets('a clash leads to its places and is solved with one tap', (
    tester,
  ) async {
    setDevice(tester, const Size(1440, 1000));
    await start(tester);
    final editor = fullEditor();
    await tester.pumpWidget(page(editor, controller: controller));
    expect(find.text('Doppelt in einer Szene 1'), findsOneWidget);
    expect(find.text('Schnelle Umzüge 1'), findsOneWidget);
    expect(inRow('MARTA', 'In Szene 1, 2 und 3 auch PAUL'), findsOneWidget);
    Finder chip(String label, [int at = 0]) => find
        .descendant(of: find.byType(RefChip), matching: find.text(label))
        .at(at);
    await press(tester, chip('Szene 3'));
    await press(tester, chip('MARTA'));
    // The change leads to the last line before and the first one after it.
    await press(tester, chip('Szene 1', 1));
    await press(tester, chip('Szene 2', 1));
    final blocks = {for (final b in editor.source.blocks) b.id: b};
    expect(opened, hasLength(4));
    expect(opened[1], 'figures');
    expect(
      [
        for (final at in [0, 2, 3])
          blocks[opened[at].substring('block:'.length)]!.sceneId,
      ],
      ['s3', 's1', 's2'],
    );

    final before = people(editor, 'MARTA');
    await press(tester, find.text('${personName(12)} als MARTA'));
    expect(people(editor, 'MARTA'), ['12']);
    expect(find.text('Doppelt in einer Szene 1'), findsNothing);
    expect(inRow('MARTA', personName(12)), findsOneWidget);
    expect(
      find.text('${personName(12)} statt ${personName(7)} als MARTA'),
      findsOneWidget,
    );
    await shoot(tester, 'view-taken');
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(people(editor, 'MARTA'), before);
    expect(find.text('Doppelt in einer Szene 1'), findsOneWidget);

    await press(tester, find.text('Selbst wählen').first);
    expect(find.text('Wen siehst du als MARTA?'), findsOneWidget);
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();

    // Once nothing is in the way it says so.
    editor
      ..wishFor('role:MARTA', ['12'])
      ..wishFor('role:WIRT', ['1']);
    await tester.pumpAndSettle();
    expect(
      find.text('Niemand müsste in einer Szene zweimal auf die Bühne.'),
      findsOneWidget,
    );
    await leave(tester);
  });

  testWidgets('on a phone the hints wait behind one row', (tester) async {
    setDevice(tester, const Size(390, 844));
    await start(tester);
    final editor = fullEditor();
    await tester.pumpWidget(page(editor, controller: controller));
    expect(find.text('Doppelt in einer Szene 1'), findsNothing);
    await press(tester, find.text('2 Hinweise'));
    expect(find.text('Doppelt in einer Szene 1'), findsOneWidget);
    await press(tester, find.text('${personName(12)} als MARTA'));
    expect(people(editor, 'MARTA'), ['12']);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await tester.pumpAndSettle();
    expect(find.text('1 Hinweis'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('the casting of the app is shown, and changed only there', (
    tester,
  ) async {
    setDevice(tester, const Size(1440, 1000));
    await start(tester, casting: {'MARTA': 8, 'PAUL': 8});
    final editor = storyEditor();
    await tester.pumpWidget(page(editor, controller: controller));
    expect(find.textContaining('2 Figuren sind in der App schon'), findsOne);
    expect(inRow('MARTA', personName(8)), findsOneWidget);
    expect(inRow('MARTA', 'Besetzt'), findsOneWidget);
    expect(
      inRow('MARTA', 'Dein Wunsch: ${personName(7)} und ${personName(12)}'),
      findsOneWidget,
    );
    expect(
      find.text('In der App so besetzt, das ändert sich nur dort.'),
      findsOneWidget,
    );
    expect(find.text('Selbst wählen'), findsNothing);

    // By person as well: what is cast is not offered.
    await press(tester, find.text('Nach Menschen'));
    await press(tester, row(personName(8)));
    expect(
      find.textContaining('In der App besetzt als PAUL und MARTA.'),
      findsOne,
    );
    expect(inPicker(find.text('MARTA')), findsNothing);
    expect(inPicker(find.text('WIRT')), findsOneWidget);
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();

    await press(tester, find.text('Besetzung in der App öffnen'));
    expect(find.byType(CastingScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(controller.pendingCount, 0);
    expect(server.actionBodies, isEmpty);
    await leave(tester);
  });

  testWidgets('only who may cast finds the way there', (tester) async {
    setDevice(tester, const Size(1440, 900));
    final data = ensembleServer(people: 12).data;
    for (final (server, known, found) in [
      (TestServer(), true, findsOneWidget),
      (TestServer(), false, findsNothing),
      (_WritersServer(), true, findsNothing),
    ]) {
      server.data = {...data};
      if (known) castBus(server, const {});
      final controller = (await tester.runAsync(() => theatre(server)))!;
      addTearDown(controller.dispose);
      await tester.pumpWidget(page(storyEditor(), controller: controller));
      expect(find.text('3 von 7 Figuren haben jemanden'), findsOneWidget);
      expect(find.text('Besetzung in der App öffnen'), found);
      await leave(tester);
    }
  });

  testWidgets('who has left is nobody, and may come back', (tester) async {
    setDevice(tester, const Size(1440, 900));
    await start(tester);
    final editor = storyEditor();
    await tester.pumpWidget(page(editor, controller: controller));
    expect(inRow('PAUL', personName(3)), findsOneWidget);
    expect(inRow('MARTA', personName(7)), findsOneWidget);
    final all = jsonList(server.data['members']);
    server.data['members'] = [
      for (final m in all)
        if (!const [3, 7].contains(jsonMap(m)['id'])) m,
    ];
    await tester.runAsync(controller.refresh);
    await tester.pumpAndSettle();
    expect(inRow('PAUL', 'Offen'), findsOneWidget);
    expect(inRow('MARTA', personName(12)), findsOneWidget);
    expect(find.text('2 von 7 Figuren haben jemanden'), findsOneWidget);
    expect(people(editor, 'PAUL'), ['3'], reason: 'the server takes it out');
    server.data['members'] = all;
    await tester.runAsync(controller.refresh);
    await tester.pumpAndSettle();
    expect(inRow('PAUL', personName(3)), findsOneWidget);
    await leave(tester);
  });

  testWidgets('a person gets characters, the way round', (tester) async {
    setDevice(tester, const Size(390, 844));
    await start(tester);
    final editor = storyEditor()..wishFor('role:MARTA', ['7', '99']);
    await tester.pumpWidget(page(editor, controller: controller));
    await press(tester, find.text('Nach Menschen'));
    expect(find.text('Noch frei 22'), findsOneWidget);
    await press(tester, row(personName(1)));
    expect(find.text('Wen könnte ${personName(1)} spielen?'), findsOneWidget);
    final top = tester.getTopLeft(inPicker(find.text('WIRT')));
    await press(tester, inPicker(find.text('WIRT')));
    expect(people(editor, 'WIRT'), ['1']);
    expect(tester.getTopLeft(inPicker(find.text('WIRT'))), top);
    await press(tester, inPicker(find.text('MARTA')));
    expect(people(editor, 'MARTA'), ['7', '1', '99'], reason: 'steps in');
    expect(
      inPicker(find.text('Hauptfigur · Ersatz nach ${personName(7)}')),
      findsOneWidget,
    );
    expect(
      inPicker(find.text('In Szene 1 doppelt: dort auch WIRT')),
      findsWidgets,
      reason: 'so would PAUL be',
    );
    await press(tester, inPicker(find.text('MARTA')));
    expect(people(editor, 'MARTA'), ['7', '99']);
    await press(tester, find.text('Fertig'));
    expect(find.text('Noch frei 21'), findsOneWidget);
    editor.undo();
    editor.undo();
    editor.undo();
    await tester.pumpAndSettle();
    expect(people(editor, 'WIRT'), isEmpty);
    expect(find.text('Noch frei 22'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('without the app free names do', (tester) async {
    setDevice(tester, const Size(1440, 1000));
    final editor = storyEditor();
    await tester.pumpWidget(page(editor));
    // The members on the cards cannot be known here.
    expect(find.text('1 von 7 Figuren hat jemanden'), findsOneWidget);
    expect(find.text('Besetzung in der App öffnen'), findsNothing);
    await press(tester, row('BUSFAHRER'));
    await tester.enterText(
      find.byKey(const ValueKey('wish-guest')),
      'Nichte von Clara',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();
    // One name, one person: the child and the driver meet in scene 4.
    expect(inRow('KIND', 'In Szene 4 auch BUSFAHRER'), findsOneWidget);
    expect(find.text('Doppelt in einer Szene 1'), findsOneWidget);
    expect(find.text('Frei wäre:'), findsNothing);
    await press(tester, find.text('KIND anders besetzen'));
    expect(find.text('Wen siehst du als KIND?'), findsOneWidget);
    await tester.tap(find.text('Fertig'));
    await tester.pumpAndSettle();

    editor.writeFigure('role:WIRT', {'guest': 'Robin Fern'});
    await tester.pumpAndSettle();
    await press(tester, find.text('Nach Menschen'));
    expect(find.textContaining('Noch frei'), findsNothing);
    await press(tester, row('Nichte von Clara'));
    String guest(String role) => editor.story.figure('role:$role')!.guest;
    await press(tester, inPicker(find.text('WIRT')));
    expect(guest('WIRT'), 'Nichte von Clara');
    await press(tester, inPicker(find.text('WIRT')));
    expect(guest('WIRT'), 'Robin Fern', reason: 'who had to make way is back');
    await press(tester, inPicker(find.text('BUSFAHRER')));
    expect(guest('BUSFAHRER'), '');
    await press(tester, find.text('Fertig'));
    expect(editor.card('figure:MARTA')!.people, ['7', '12']);
    await leave(tester);
  });

  testWidgets('no characters yet, and nobody for any of them', (tester) async {
    setDevice(tester, const Size(390, 844));
    final empty = MemoryEditor(emptySource());
    await tester.pumpWidget(page(empty));
    await tester.tap(find.text('Zu den Bögen'));
    expect(opened, ['figures']);
    empty.addFigure('Eine Fremde');
    await tester.pumpAndSettle();
    expect(find.text('Eine Fremde'), findsOneWidget);
    expect(find.text('Hast du beim Schreiben jemanden vor Augen?'), findsOne);
    expect(find.textContaining('Du musst niemanden zuordnen'), findsOne);
    empty.writeFigure(empty.story.figures.single.ref, {'guest': 'Kim'});
    await tester.pumpAndSettle();
    expect(find.text('Die Figur hat jemanden'), findsOneWidget);
    await leave(tester);
  });

  testWidgets('comes back the way it was left', (tester) async {
    setDevice(tester, const Size(390, 844));
    final desk = storyDesk(storyEditor());
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await tester.pumpWidget(
      stageApp(
        Scaffold(
          body: ValueListenableBuilder(
            valueListenable: shown,
            builder: (context, wishes, _) =>
                wishes ? WishCastView(story: desk) : const Text('Bögen'),
          ),
        ),
      ),
    );
    await press(tester, find.text('Nach Menschen'));
    expect(find.text('KIND'), findsOneWidget);
    expect(find.text('Offen'), findsNothing);
    shown.value = false;
    await tester.pumpAndSettle();
    shown.value = true;
    await tester.pumpAndSettle();
    expect(find.text('Offen'), findsNothing, reason: 'still by person');
    await leave(tester);
  });

  testWidgets('forty characters and eighty people stay smooth', (tester) async {
    setDevice(tester, const Size(1440, 900));
    await start(tester, people: 80);
    final play = longPlay(1500);
    final editor = MemoryEditor(play);
    for (var i = play.roles.length; i < 40; i++) {
      final role = editor.roleNamed('FIGUR $i');
      editor.insertBlock(
        sceneId: play.scenes[i].id,
        kind: BlockKind.dialogue,
        roles: [role],
        text: 'Hier bin ich, Nummer $i.',
      );
    }
    for (final (i, figure) in editor.story.figures.indexed) {
      editor.wishFor(figure.ref, ['${i ~/ 2 + 1}', '${i + 30}']);
    }
    await tester.pumpWidget(page(editor, controller: controller));
    expect(find.text('Alle 40 Figuren haben jemanden'), findsOneWidget);
    int rows() => find.byType(SheetRow, skipOffstage: false).evaluate().length;
    expect(rows(), lessThan(25));
    final list = find.byType(CustomScrollView);
    final watch = Stopwatch()..start();
    for (var i = 0; i < 12; i++) {
      await tester.drag(list, const Offset(0, -300));
      await tester.pump();
      expect(rows(), lessThan(25));
    }
    expect(find.text('FIGUR 39'), findsOneWidget);
    await tester.drag(list, const Offset(0, 9000));
    await tester.pumpAndSettle();
    await press(tester, find.text('Nach Menschen'));
    expect(rows(), lessThan(25));
    editor.wishFor(editor.story.figures[5].ref, ['60']);
    await tester.pumpAndSettle();
    // Far more than it takes, but nothing that grows with the play squared.
    // Far from what it takes, but a busy machine is slow.
    expect(watch.elapsed, lessThan(const Duration(seconds: 60)));
    await leave(tester);
  });

  testWidgets('everything is large enough to press', (tester) async {
    for (final width in [390.0, 1440.0]) {
      setDevice(tester, Size(width, 3000));
      await start(tester);
      await tester.pumpWidget(page(fullEditor(), controller: controller));
      if (width < 600) await press(tester, find.text('2 Hinweise'));
      expect(await pageProblems(tester), isEmpty);
      await press(tester, find.text('Nach Menschen'));
      expect(await pageProblems(tester), isEmpty);
      await press(tester, find.text(personName(1)));
      if (width < 600) expect(await pageProblems(tester), isEmpty);
      await leave(tester);
    }
  });

  for (final (name, size, scale, brightness) in [
    ('wide', const Size(1440, 900), 1.0, Brightness.light),
    ('wide-dark', const Size(1440, 900), 1.0, Brightness.dark),
    ('laptop', const Size(1024, 700), 1.0, Brightness.light),
    ('tablet', const Size(800, 1100), 1.0, Brightness.light),
    ('phone', const Size(390, 844), 1.0, Brightness.light),
    ('phone-dark', const Size(390, 844), 1.0, Brightness.dark),
    ('small', const Size(320, 640), 2.0, Brightness.light),
  ]) {
    testWidgets('looks right, $name', (tester) async {
      setDevice(tester, size, textScale: scale);
      await start(tester, casting: {'FRAU KRÖGER': 2});
      Future<void> look(String what) async {
        await tester.pumpAndSettle();
        await shoot(tester, 'view-$what-$name');
        expect(tester.takeException(), isNull, reason: what);
        expect(brokenWords(tester), isEmpty, reason: what);
        if (scale == 1) {
          final problems = await pageProblems(tester, targets: false);
          expect(problems, isEmpty, reason: what);
        }
      }

      final list = find.byType(CustomScrollView);
      Future<void> reach(Finder finder) async {
        await tester.drag(list, const Offset(0, 9000));
        await tester.pumpAndSettle();
        while (finder.evaluate().isEmpty) {
          await tester.drag(list, const Offset(0, -200));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(finder.first);
        await tester.pumpAndSettle();
        await tester.tap(finder.first);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        page(fullEditor(), controller: controller, brightness: brightness),
      );
      await look('figures');
      if (find.text('2 Hinweise').evaluate().isNotEmpty || scale > 1) {
        await reach(find.text('2 Hinweise'));
        await look('hints');
        await tester.drag(list, Offset(0, -size.height / 2));
        await look('hints-2');
        await reach(find.text('2 Hinweise'));
      }
      for (final (what, chip) in [
        ('figures', 'Nach Figuren'),
        ('people', 'Nach Menschen'),
      ]) {
        await reach(find.text(chip));
        await look('$what-1');
        await tester.drag(list, Offset(0, -size.height / 2));
        await look('$what-2');
      }
      await reach(find.text('Ida Dietrich'));
      await look('parts');
      await tester.tap(find.text('Fertig'));
      await tester.pumpAndSettle();
      await leave(tester);

      await tester.pumpWidget(
        page(
          storyEditor()
            ..wishFor('role:MARTA', [])
            ..wishFor('role:PAUL', [])
            ..wishFor('role:KIND', [], guest: ''),
          brightness: brightness,
        ),
      );
      await look('nobody');
      await leave(tester);

      await tester.pumpWidget(
        page(MemoryEditor(emptySource()), brightness: brightness),
      );
      await look('empty');
      await leave(tester);
    });
  }
}
