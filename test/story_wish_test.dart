import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/ui/planning/planning_parts.dart';
import 'package:theater_app/features/script_editor/ui/story/kit/story_builder.dart';
import 'package:theater_app/features/script_editor/ui/story/story_desk.dart';
import 'package:theater_app/features/script_editor/ui/story/wishes/person_label.dart';
import 'package:theater_app/features/script_editor/ui/story/wishes/person_picker.dart';

import 'package:theater_app/shared/widgets.dart' show SearchField;

import 'app_controller_test.dart' show TestServer, signIn;
import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords, ensembleServer, personName;
import 'story_fixture.dart';

TheaterMember person(int id, [String? name]) =>
    TheaterMember(id: id, name: name ?? personName(id));

final ensemble = [for (var id = 1; id <= 14; id++) person(id)];

/// Casts the bus play, which the theatre knows from then on.
void castBus(TestServer server, Map<String, int> casting) =>
    server.data['productions'] = [
      for (final play in jsonList(server.data['productions']))
        if (jsonMap(play)['id'] != 'bus') play,
      {
        'id': 'bus',
        'title': 'Der letzte Bus',
        'roles': const [],
        'casting': casting,
      },
    ];

Future<AppController> theatre(TestServer server) async {
  final controller = server.controller();
  await signIn(controller);
  return controller;
}

StoryDesk deskOf(MemoryEditor editor, [AppController? controller]) {
  final desk = StoryDesk(editor: editor, controller: controller);
  addTearDown(desk.dispose);
  return desk;
}

/// A page with the labels of all characters; a tap on one opens the choice.
Widget labels(StoryDesk desk, {Key? key, bool large = true}) => Scaffold(
  key: key,
  body: SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: StoryBuilder(
        editor: desk.editor,
        builder: (context, book) => WishCastBuilder(
          story: desk,
          book: book,
          builder: (context, cast) => ListView(
            children: [
              for (final figure in cast.casts) ...[
                Text(figure.figure.name),
                PersonLabel(
                  key: ValueKey('label-${figure.figure.ref}'),
                  cast: figure,
                  controller: desk.controller,
                  large: large,
                  onTap: () => pickWishes(
                    context,
                    story: desk,
                    figure: figure.figure.ref,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  ),
);

Future<void> openPicker(WidgetTester tester, String ref) async {
  final label = find.byKey(ValueKey('label-$ref'));
  await tester.ensureVisible(label);
  await tester.tap(label);
  await tester.pumpAndSettle();
}

Finder inPicker(Finder finder) => find.descendant(
  of: find.byWidgetPredicate((w) => w is Dialog || w is BottomSheet),
  matching: finder,
);
Finder personRow(int id) => find.byKey(ValueKey(id));

/// Ends the page, and with it the timers that look for changes.
Future<void> leave(WidgetTester tester) => tester.pumpWidget(const SizedBox());

void main() {
  group('who plays whom', () {
    WishCast read(
      MemoryEditor editor, {
      List<TheaterMember>? members,
      Map<String, int> casting = const {},
    }) => WishCast.of(
      editor.story,
      members: members ?? ensemble,
      casting: casting,
    );

    test('the casting counts, then the wish, a free name, the cast list', () {
      final editor = storyEditor()
        ..updateRole('WIRT', actor: personName(5))
        ..updateRole('FRAU KRÖGER', actor: 'Nora Nirgendwo');
      final cast = read(editor, casting: {'PAUL': 9});
      FigureCast of(String role) => cast.castOf('role:$role')!;

      expect(of('PAUL').origin, CastOrigin.cast);
      expect(of('PAUL').name, personName(9));
      expect(of('PAUL').wishes.single.id, 3, reason: 'the wish is still known');
      expect(of('PAUL').others, 0);
      expect(of('MARTA').origin, CastOrigin.wish);
      expect(of('MARTA').member!.id, 7);
      expect(of('MARTA').others, 1);
      expect(of('KIND').origin, CastOrigin.guest);
      expect(of('KIND').name, 'Nichte von Clara');
      expect(of('KIND').member, isNull);
      expect(of('WIRT').origin, CastOrigin.script);
      expect(of('WIRT').member!.id, 5, reason: 'one member of that name');
      expect(of('FRAU KRÖGER').member, isNull);
      expect(of('BUSFAHRER').isOpen, isTrue);
      expect(of('BUSFAHRER').player, isNull);
      expect(cast.castOf('card:fahrgast')!.isOpen, isTrue);
      expect(cast.castOf('role:NIEMAND'), isNull);
    });

    test('members who are gone count as if they were never named', () {
      final editor = storyEditor();
      final cast = read(
        editor,
        members: [
          const TheaterMember(id: 7, name: 'Weg', active: false),
          person(12),
        ],
        casting: {'PAUL': 99},
      );
      final marta = cast.castOf('role:MARTA')!;
      expect(marta.member!.id, 12);
      expect(marta.others, 0);
      final paul = cast.castOf('role:PAUL')!;
      expect(paul.isOpen, isTrue, reason: 'cast and wish both lead nowhere');
      expect(cast.members.map((m) => m.id), [12]);
      expect(editor.card('figure:MARTA')!.people, ['7', '12']);
    });

    test('who is on stage is read again only after a change of the script', () {
      final editor = storyEditor()..wishFor('role:PAUL', ['3']);
      final first = read(editor);
      List<String> clashes(WishCast cast) => [
        for (final clash in cast.clashesOf(cast.book.figure('role:MARTA')!, 3))
          clash.scene.id,
      ];
      expect(clashes(first), ['s1', 's2', 's3']);
      editor.wishFor('role:PAUL', ['4']);
      WishCast next(WishCast before) =>
          WishCast.of(editor.story, members: ensemble, before: before);
      final second = next(first);
      expect(clashes(second), isEmpty);
      editor
        ..wishFor('role:PAUL', ['3'])
        ..parkScene('s3');
      expect(clashes(next(second)), ['s1', 's2']);
    });

    test('two members of one name are nobody, but the name stays', () {
      final editor = storyEditor()..updateRole('WIRT', actor: 'Alex Berg');
      final wirt = read(
        editor,
        members: [person(1, 'Alex Berg'), person(2, 'Alex Berg')],
      ).castOf('role:WIRT')!;
      expect(wirt.member, isNull);
      expect(wirt.name, 'Alex Berg');
    });

    test('one person in two roles of a scene is found, and quick changes', () {
      final editor = storyEditor()
        ..wishFor('role:MARTA', ['1'])
        ..wishFor('role:PAUL', ['1'])
        ..wishFor('role:BUSFAHRER', ['2'])
        ..wishFor('role:WIRT', ['2']);
      final cast = read(editor), check = cast.check;
      expect(check.doubles.map((d) => d.scene.id), ['s1', 's2', 's3']);
      expect(check.doubles.first.player.personId, 1);
      expect(check.doubles.first.certain, isTrue);
      final change = check.changes.firstWhere((c) => c.player.personId == 2);
      expect((change.from.name, change.to.name), ('WIRT', 'BUSFAHRER'));
      expect(check.loads.first.player.personId, 1);
      expect(check.loads.first.words, greaterThan(check.loads.last.words));
    });

    test('the same outsider in two roles is one person', () {
      final editor = storyEditor()
        ..wishFor('role:PAUL', const [], guest: 'Юля')
        ..wishFor('role:MARTA', const [], guest: ' юля ');
      final double = read(editor).check.doubles.first;
      expect(double.roles.map((r) => r.id), containsAll(['PAUL', 'MARTA']));
      expect(double.player.personId, isNull);
    });

    test('tells where somebody would be two at once', () {
      final editor = storyEditor()
        ..wishFor('role:PAUL', ['3'])
        ..wishFor('role:WIRT', ['3']);
      final cast = read(editor), book = cast.book;
      final marta = book.figure('role:MARTA')!;
      expect(
        cast
            .clashesOf(marta, 3)
            .map((c) => '${c.scene.id} ${c.other.name} ${c.certain}'),
        ['s1 PAUL true', 's1 WIRT true', 's2 PAUL true', 's3 PAUL true'],
      );
      // The one they have already is no clash with itself.
      expect(
        cast.clashesOf(book.figure('role:PAUL')!, 3).single.other.name,
        'WIRT',
      );
      // Only an idea: in no scene.
      expect(cast.clashesOf(book.figure('card:fahrgast')!, 3), isEmpty);
      expect(cast.partsOf(3, but: marta).map((p) => p.figure.name), [
        'PAUL',
        'WIRT',
      ]);
      expect(cast.partsOf(12).single.plays, isFalse, reason: 'second wish');
    });

    test('suggests who is free in the scenes, least text first', () {
      final editor = storyEditor()
        ..wishFor('role:PAUL', ['3'])
        ..wishFor('role:KIND', ['4'], guest: '')
        ..wishFor('role:WIRT', ['5'])
        ..wishFor('role:MARTA', ['1']);
      final cast = read(
        editor,
        members: [for (var i = 1; i < 7; i++) person(i)],
      );
      final driver = cast.book.figure('role:BUSFAHRER')!;
      expect(cast.scenesOf(driver).map((s) => s.id), ['s2', 's4']);
      // 1 and 3 are in scene 2, 4 is in scene 4; 5 has some text, 2 and 6
      // have none.
      expect(cast.freeFor(driver).map((m) => m.id), [2, 6, 5]);
      final idea = cast.book.figure('card:fahrgast')!;
      expect(cast.freeFor(idea), hasLength(6));
    });

    test('says what somebody has already', () {
      final editor = storyEditor()
        ..wishFor('role:PAUL', ['3'])
        ..wishFor('role:WIRT', ['8', '3'])
        ..wishFor('role:KIND', ['4'], guest: '');
      final cast = read(editor, casting: {'BUSFAHRER': 4});
      final book = cast.book;
      final marta = book.figure('role:MARTA')!;
      expect(wishHint(cast, marta, 3), (
        text:
            'In Szene 1, 2 und 3 doppelt: dort auch PAUL\n'
            'Weiterer Wunsch für WIRT',
        clash: true,
      ));
      expect(wishHint(cast, marta, 9), isNull);
      final idea = book.figure('card:fahrgast')!;
      expect(wishHint(cast, idea, 4), (
        text: 'Spielt BUSFAHRER · Wunsch für KIND',
        clash: false,
      ));
    });
  });

  group('choosing', () {
    setUpAll(loadStoryFonts);
    late AppController controller;
    late TestServer server;
    // The app starts with real timers.
    Future<void> start(
      WidgetTester tester, {
      Map<String, int> casting = const {},
    }) async {
      server = ensembleServer(people: 24);
      castBus(server, casting);
      controller = (await tester.runAsync(() => theatre(server)))!;
      addTearDown(controller.dispose);
    }

    List<String> people(MemoryEditor editor, String role) =>
        editor.card('figure:$role')?.people ?? const [];

    testWidgets('chosen in order, swapped with a key and taken back', (
      tester,
    ) async {
      setDevice(tester, const Size(1440, 900));
      await start(tester);
      final editor = storyEditor();
      await tester.pumpWidget(stageApp(labels(deskOf(editor, controller))));
      await openPicker(tester, 'role:WIRT');
      expect(find.text('Wen siehst du als WIRT?'), findsOneWidget);
      expect(find.textContaining('niemand wird benachrichtigt'), findsOne);
      expect(find.text('Fertig'), findsNothing);

      await tester.tap(personRow(1));
      await tester.pumpAndSettle();
      await tester.tap(personRow(2));
      await tester.pumpAndSettle();
      expect(people(editor, 'WIRT'), ['1', '2']);
      expect(find.text('Fertig'), findsOneWidget);

      // The button keeps the focus while its row moves.
      final up = inPicker(find.byTooltip('Weiter nach vorn'));
      Focus.of(
        tester.element(find.descendant(of: up, matching: find.byType(Icon))),
      ).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(people(editor, 'WIRT'), ['2', '1']);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(people(editor, 'WIRT'), ['1', '2']);

      await tester.tap(inPicker(find.byTooltip('Entfernen')).first);
      await tester.pumpAndSettle();
      expect(people(editor, 'WIRT'), ['2']);
      editor.undo();
      await tester.pumpAndSettle();
      expect(people(editor, 'WIRT'), ['1', '2']);
      expect(inPicker(find.byTooltip('Entfernen')), findsNWidgets(2));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('label-role:WIRT')),
          matching: find.text(personName(1)),
        ),
        findsOneWidget,
      );
      expect(controller.pendingCount, 0, reason: 'nothing for the casting');
      await leave(tester);
    });

    testWidgets(
      'dragged onto another one it takes that place',
      (tester) async {
        setDevice(tester, const Size(390, 844));
        await start(tester);
        final editor = storyEditor()..wishFor('role:WIRT', ['1', '2', '4']);
        await tester.pumpWidget(stageApp(labels(deskOf(editor, controller))));
        await openPicker(tester, 'role:WIRT');
        final names = inPicker(find.text(personName(4)));
        final drag = await tester.startGesture(tester.getCenter(names.first));
        await tester.pump(const Duration(milliseconds: 700));
        await drag.moveTo(
          tester.getCenter(inPicker(find.text(personName(1))).first),
        );
        await tester.pump();
        await drag.up();
        await tester.pumpAndSettle();
        expect(people(editor, 'WIRT'), ['4', '1', '2']);
        await leave(tester);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.macOS,
      }),
    );

    testWidgets('leaving it open can be taken back at once', (tester) async {
      setDevice(tester, const Size(390, 844));
      await start(tester);
      final editor = storyEditor()..wishFor('role:PAUL', ['3'], guest: 'Kim');
      await tester.pumpWidget(stageApp(labels(deskOf(editor, controller))));
      await openPicker(tester, 'role:PAUL');
      await tester.tap(find.text('Offen lassen'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(editor.story.figure('role:PAUL')!.hasWish, isFalse);
      expect(find.text('PAUL bleibt offen'), findsOneWidget);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(people(editor, 'PAUL'), ['3']);
      expect(editor.story.figure('role:PAUL')!.guest, 'Kim');

      // Open already: nothing is written, not even an empty sheet.
      await openPicker(tester, 'role:WIRT');
      final changes = editor.changes;
      await tester.tap(find.text('Offen lassen'));
      await tester.pumpAndSettle();
      expect(editor.changes, changes);
      expect(editor.card('figure:WIRT'), isNull);
      await leave(tester);
    });

    testWidgets('found by name, or entered as somebody from outside', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 844));
      await start(tester);
      final editor = storyEditor();
      await tester.pumpWidget(stageApp(labels(deskOf(editor, controller))));
      await openPicker(tester, 'role:WIRT');
      final search = inPicker(find.byType(SearchField));
      await tester.enterText(search, 'kohl dav');
      await tester.pumpAndSettle();
      expect(personRow(4), findsNothing, reason: 'Köhler is koehler');
      await tester.enterText(search, 'köh dav');
      await tester.pumpAndSettle();
      expect(personRow(4), findsOneWidget);
      expect(personRow(1), findsNothing);
      await tester.tap(personRow(4));
      await tester.pumpAndSettle();
      expect(people(editor, 'WIRT'), ['4']);

      await tester.enterText(search, 'Robin Fern');
      await tester.pumpAndSettle();
      expect(find.text('Niemand in der App heißt „Robin Fern“.'), findsOne);
      await tester.tap(find.text('„Robin Fern“ als Namen eintragen'));
      await tester.pumpAndSettle();
      expect(editor.story.figure('role:WIRT')!.guest, 'Robin Fern');
      expect(people(editor, 'WIRT'), ['4']);
      expect(personRow(1), findsOneWidget);
      await leave(tester);
    });

    testWidgets('a row stays under the finger when the choice grows', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 844));
      await start(tester);
      final editor = storyEditor();
      await tester.pumpWidget(stageApp(labels(deskOf(editor, controller))));
      await openPicker(tester, 'role:WIRT');
      await tester.drag(personRow(1), const Offset(0, -500));
      await tester.pumpAndSettle();
      final id =
          [
            for (var i = 1; i <= 24; i++)
              if (personRow(i).evaluate().isNotEmpty) i,
          ].firstWhere((i) {
            final y = tester.getCenter(personRow(i)).dy;
            return y > 350 && y < 600;
          });
      final before = tester.getTopLeft(personRow(id));
      await tester.tap(personRow(id));
      await tester.pumpAndSettle();
      expect(people(editor, 'WIRT'), ['$id']);
      expect(tester.getTopLeft(personRow(id)), before);
      await tester.tap(personRow(id));
      await tester.pumpAndSettle();
      expect(people(editor, 'WIRT'), isEmpty);
      expect(tester.getTopLeft(personRow(id)), before);
      await leave(tester);
    });

    testWidgets('who is gone stays on the card, unseen', (tester) async {
      setDevice(tester, const Size(1440, 900));
      await start(tester);
      final editor = storyEditor()..wishFor('role:WIRT', ['99', '2']);
      await tester.pumpWidget(stageApp(labels(deskOf(editor, controller))));
      await openPicker(tester, 'role:WIRT');
      expect(inPicker(find.byTooltip('Entfernen')), findsOneWidget);
      await tester.tap(personRow(1));
      await tester.pumpAndSettle();
      expect(people(editor, 'WIRT'), ['2', '1', '99']);
      await leave(tester);
    });

    testWidgets('the casting of the app stays as it is', (tester) async {
      setDevice(tester, const Size(1440, 900));
      await start(tester, casting: {'WIRT': 5});
      final editor = storyEditor();
      await tester.pumpWidget(stageApp(labels(deskOf(editor, controller))));
      expect(find.text('Besetzt'), findsOneWidget);
      await openPicker(tester, 'role:WIRT');
      expect(
        find.text(
          'Besetzt ist ${personName(5)}. Ein Wunsch ändert daran nichts.',
        ),
        findsOneWidget,
      );
      await tester.tap(personRow(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fertig'));
      await tester.pumpAndSettle();
      expect(people(editor, 'WIRT'), ['1']);
      expect(find.text(personName(5)), findsOneWidget);
      expect(controller.pendingCount, 0);
      await leave(tester);
    });

    testWidgets('a new casting shows as soon as it is known', (tester) async {
      setDevice(tester, const Size(390, 844));
      await start(tester);
      final editor = storyEditor();
      await tester.pumpWidget(stageApp(labels(deskOf(editor, controller))));
      expect(find.text(personName(3)), findsOneWidget);
      castBus(server, {'PAUL': 8});
      await tester.runAsync(controller.refresh);
      await tester.pump();
      expect(find.text(personName(8)), findsOneWidget);
      expect(find.text(personName(3)), findsNothing);
      await leave(tester);
    });

    testWidgets('a label says whether it is settled', (tester) async {
      final figure = storyEditor().story.figure('role:MARTA')!;
      final both = [person(1), person(2)];
      final semantics = tester.ensureSemantics();
      for (final large in [true, false]) {
        for (final (cast, spoken) in [
          (FigureCast(figure: figure), 'Besetzung offen'),
          (
            FigureCast(
              figure: figure,
              origin: CastOrigin.wish,
              name: both.first.name,
              member: both.first,
              wishes: both,
            ),
            'Wunsch: Anna Ackermann und eine weitere Person',
          ),
          (
            FigureCast(
              figure: figure,
              origin: CastOrigin.cast,
              name: both.first.name,
              member: both.first,
              wishes: both,
            ),
            'Besetzt: Anna Ackermann',
          ),
        ]) {
          await tester.pumpWidget(
            stageApp(
              Center(
                child: PersonLabel(cast: cast, large: large),
              ),
            ),
          );
          expect(find.bySemanticsLabel(spoken), findsOneWidget);
          expect(find.text('+1'), cast.others > 0 ? findsOne : findsNothing);
        }
        expect(find.text('Besetzt'), large ? findsOne : findsNothing);
      }
      semantics.dispose();
    });

    testWidgets('without the app there is only the free name', (tester) async {
      setDevice(tester, const Size(390, 844));
      final editor = storyEditor();
      await tester.pumpWidget(stageApp(labels(deskOf(editor))));
      await openPicker(tester, 'role:MARTA');
      expect(inPicker(find.byType(SearchField)), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('wish-guest')),
        'Robin Fern',
      );
      await tester.pumpAndSettle();
      final marta = editor.story.figure('role:MARTA')!;
      expect(marta.guest, 'Robin Fern');
      expect(marta.people, ['7', '12'], reason: 'nobody can see them here');
      await tester.tap(find.text('Fertig'));
      await tester.pumpAndSettle();
      expect(find.text('Robin Fern'), findsOneWidget);
      await leave(tester);
    });

    testWidgets('a figure deleted meanwhile says so', (tester) async {
      setDevice(tester, const Size(390, 844));
      await start(tester);
      final editor = storyEditor();
      await tester.pumpWidget(stageApp(labels(deskOf(editor, controller))));
      await openPicker(tester, 'card:fahrgast');
      editor.deleteCard('fahrgast');
      await tester.pumpAndSettle();
      expect(find.text('Diese Figur gibt es nicht mehr.'), findsOneWidget);
      await tester.tap(find.text('Schließen'));
      await tester.pumpAndSettle();
      await leave(tester);
    });

    /// Everything the choice can show: an order, a clash, a free name.
    MemoryEditor full() => storyEditor()
      ..wishFor('role:MARTA', ['7', '11', '3'], guest: 'Robin Fern')
      ..wishFor('role:PAUL', ['3'])
      ..wishFor('role:WIRT', ['9'])
      ..wishFor('role:FRAU KRÖGER', ['2'])
      ..wishFor('role:BUSFAHRER', ['1', '9']);

    for (final (name, size, scale, brightness) in [
      ('wide', const Size(1440, 900), 1.0, Brightness.light),
      ('wide-dark', const Size(1440, 900), 1.0, Brightness.dark),
      ('phone', const Size(390, 844), 1.0, Brightness.light),
      ('phone-dark', const Size(390, 844), 1.0, Brightness.dark),
      ('small', const Size(320, 640), 2.0, Brightness.light),
    ]) {
      testWidgets('looks right, $name', (tester) async {
        setDevice(tester, size, textScale: scale);
        await start(tester, casting: {'WIRT': 5});
        Future<void> look(String what) async {
          await shoot(tester, 'wish-$what-$name');
          expect(tester.takeException(), isNull, reason: what);
          expect(brokenWords(tester), isEmpty, reason: what);
          if (scale == 1) {
            // Rows half behind the edge of the list count as too small;
            // the test below measures them all.
            final problems = await pageProblems(tester, targets: false);
            expect(problems, isEmpty, reason: what);
          }
        }

        final desk = deskOf(full(), controller);
        await tester.pumpWidget(stageApp(labels(desk), brightness: brightness));
        await tester.pumpAndSettle();
        await look('labels');
        await openPicker(tester, 'role:MARTA');
        await look('full');
        await tester.drag(
          inPicker(find.byType(CustomScrollView)),
          const Offset(0, -330),
        );
        await tester.pumpAndSettle();
        await look('scrolled');
        await tester.tap(find.text('Fertig'));
        await tester.pumpAndSettle();
        await openPicker(tester, 'role:KIND');
        await tester.enterText(find.byKey(const ValueKey('wish-guest')), '');
        await tester.pumpAndSettle();
        await look('empty');
        final search = inPicker(find.byType(SearchField));
        await tester.enterText(search, 'Robin Fern');
        await tester.pumpAndSettle();
        await look('nobody');
        await leave(tester);

        await tester.pumpWidget(
          stageApp(
            labels(deskOf(full()), large: false),
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();
        await look('labels-small');
        await openPicker(tester, 'role:KIND');
        await look('outside');
        await leave(tester);
      });
    }

    testWidgets('everything is large enough to press', (tester) async {
      for (final width in [390.0, 1440.0]) {
        setDevice(tester, Size(width, 2600));
        await start(tester);
        await tester.pumpWidget(
          stageApp(labels(key: ValueKey(width), deskOf(full(), controller))),
        );
        expect(await pageProblems(tester), isEmpty);
        await openPicker(tester, 'role:MARTA');
        await tester.enterText(inPicker(find.byType(SearchField)), 'cl');
        await tester.pumpAndSettle();
        expect(await pageProblems(tester), isEmpty);
        await tester.tap(find.byTooltip('Suche löschen'));
        await tester.pumpAndSettle();
        // The dialog never grows as high as its list.
        if (width < 600) expect(await pageProblems(tester), isEmpty);
        await leave(tester);
      }
    });

    testWidgets('large ensembles are only built where they are seen', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 844));
      await start(tester);
      await tester.pumpWidget(
        stageApp(labels(deskOf(storyEditor(), controller))),
      );
      await openPicker(tester, 'role:WIRT');
      expect(find.byType(PersonFace).evaluate().length, lessThan(24));
      expect(find.byType(InlineField), findsOneWidget);
      await leave(tester);
    });
  });
}
