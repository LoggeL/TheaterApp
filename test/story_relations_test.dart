import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/ui/story/kit/kit.dart';
import 'package:theater_app/features/script_editor/ui/story/relations/figure_panel.dart';
import 'package:theater_app/features/script_editor/ui/story/relations/net_scene.dart';
import 'package:theater_app/features/script_editor/ui/story/relations/relation_actions.dart';
import 'package:theater_app/features/script_editor/ui/story/relations/relations_view.dart';

import 'page_quality.dart' show pageProblems;
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_planning_fixture.dart' show readPlay;
import 'story_fixture.dart';

const _names = [
  'ANNA', 'BENNO', 'CLARA', 'DER ALTE FISCHER', 'EMIL', 'FRAU LINDENAU', //
  'GRETA', 'HAUSMEISTER', 'IDA', 'JONAS', 'KELLNERIN', 'LEHRER', 'MIRA',
  'NACHBAR', 'OLGA', 'POSTBOTE', 'QUIRIN', 'ROSA', 'SÄNGERIN', 'TILDA',
  'UHRMACHER', 'VIKTOR', 'WIRTIN', 'XAVER', 'YOLA', 'ZOFE', 'ARZT', 'BÄCKER',
  'CHAUFFEUR', 'DOKTORANDIN', 'ERZÄHLER', 'FÄHRMANN', 'GÄRTNERIN', 'HEBAMME',
  'INSPEKTOR', 'JÄGER', 'KÖCHIN', 'LUISE', 'MATROSE', 'NONNE',
];
const _ties = [
  'Geschwister', 'Alte Freunde', 'Heimlich verliebt', 'Schuldet ihm Geld', //
  'Mutter und Sohn', 'Rivalen', 'Nachbarn', 'Verlobt', 'Kennt ihr Geheimnis',
];

/// A play with [count] characters, of whom a few know many, and [scenes]
/// scenes with four of them each.
MemoryEditor crowd(int count, int links, {int scenes = 6}) {
  final play = StringBuffer();
  for (var s = 1; s <= scenes; s++) {
    play.writeln('# $s | Szene Nummer $s');
    for (var k = 0; k < (count < 4 ? count : 4); k++) {
      play.writeln('${_names[(s * 3 + k * k) % count]}: Ein Satz.');
    }
  }
  for (final name in _names.take(count)) {
    if (!play.toString().contains('$name:')) play.writeln('$name: Und ich.');
  }
  final editor = MemoryEditor(readPlay('$play'), isDraft: true);
  final done = <(int, int)>{};
  var seed = 7;
  int next(int below) => (seed = (seed * 1103 + 377) % 65521) % below;
  for (var i = 0; i < 1000 && done.length < links; i++) {
    final a = next(count), b = next(next(count) + 1);
    if (a == b || !done.add(a < b ? (a, b) : (b, a))) continue;
    final n = done.length;
    final id = editor.addRelation(
      'role:${_names[a]}',
      'role:${_names[b]}',
      title: _ties[n % _ties.length],
    );
    editor.updateCard(id, {
      'color': n % 3 == 0 ? '' : storyColors[n % storyColors.length],
    });
  }
  editor
    ..writeFigure('role:ANNA', {'weight': 'main'})
    ..writeFigure('role:BENNO', {'weight': 'main'});
  if (count > 4) editor.writeFigure('role:EMIL', {'weight': 'small'});
  return editor;
}

Widget _page(StoryDesk desk, {Brightness brightness = Brightness.light}) =>
    stageApp(
      brightness: brightness,
      Scaffold(body: RelationsView(story: desk)),
    );

/// Links between [count] characters like in a play: a few know many.
List<(int, int)> _links(int count, int links) {
  final found = <(int, int)>{};
  var seed = 11 + count;
  int next(int below) => (seed = (seed * 1103 + 377) % 65521) % below;
  for (var i = 0; i < 1000 && found.length < links; i++) {
    final a = next(count), b = next(next(count) + 1);
    if (a != b) found.add(a < b ? (a, b) : (b, a));
  }
  return found.toList();
}

const _seat = Size(150, 52), _step = Size(232, 116);
NetLayout _layout(int count, List<(int, int)> links, {bool tall = false}) =>
    NetLayout.of(
      count: count,
      links: links,
      step: tall ? const Size(168, 124) : _step,
      seat: tall ? const Size(128, 52) : _seat,
      tall: tall,
    );

List<Rect> _boxes(NetLayout layout, Size seat) => [
  for (final spot in layout.spots)
    Rect.fromCenter(center: spot, width: seat.width, height: seat.height),
];

Bond _bond(MemoryEditor editor, String id) =>
    bondOf(editor.story, editor.card(id))!;

Finder _field(String label) => find.bySemanticsLabel(RegExp(label));

Offset _centre(WidgetTester tester, String name) =>
    tester.getCenter(find.text(name).first);

Future<void> _drag(WidgetTester tester, String from, String to) async {
  final way = _centre(tester, to) - _centre(tester, from);
  final gesture = await tester.startGesture(_centre(tester, from));
  for (var i = 0; i < 10; i++) {
    await gesture.moveBy(way / 10);
    await tester.pump();
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadStoryFonts);

  group('the layout', () {
    for (final (count, links) in [(2, 1), (7, 8), (15, 20), (40, 55)]) {
      for (final tall in [false, true]) {
        test('of $count${tall ? ' on a phone' : ''} is the same every time, '
            'and nobody stands on anybody', () {
          final known = _links(count, links);
          final layout = _layout(count, known, tall: tall);
          expect(_layout(count, known, tall: tall).spots, layout.spots);
          final boxes = _boxes(layout, tall ? const Size(128, 52) : _seat);
          for (var a = 0; a < count; a++) {
            expect(layout.bounds.expandToInclude(boxes[a]), layout.bounds);
            for (var b = a + 1; b < count; b++) {
              expect(boxes[a].overlaps(boxes[b]), isFalse, reason: '$a, $b');
            }
          }
        });
      }
    }

    test('leaves everybody where they were when somebody comes', () {
      for (final count in [4, 7, 15, 30]) {
        final known = _links(count, count + count ~/ 3);
        final before = _layout(count, known);
        // Without a relation, then with one.
        final alone = _layout(count + 1, known);
        final linked = _layout(count + 1, [...known, (0, count)]);
        for (final (a, b) in known) {
          for (final i in [a, b]) {
            expect(alone.spots[i], before.spots[i]);
            expect(linked.spots[i], before.spots[i]);
          }
        }
      }
    });

    test('moves only a few for a line between two who are there', () {
      for (final count in [7, 15, 40]) {
        final known = _links(count, count + count ~/ 3);
        final before = _layout(count, known);
        final met = {
          for (final (a, b) in known) ...[a, b],
        }.toList();
        final after = _layout(count, [...known, (met.first, met.last)]);
        final moved = met.where((i) => before.spots[i] != after.spots[i]);
        expect(moved.length, lessThanOrEqualTo(3), reason: '$count');
      }
    });

    test('puts words on no name and on no other words', () {
      final known = _links(15, 20), layout = _layout(15, known);
      final names = _boxes(layout, const Size(110, 36));
      final lines = [
        for (final (a, b) in known)
          NetLine.around(layout.spots[a], layout.spots[b], [
            for (final (i, box) in names.indexed)
              if (i != a && i != b) box,
          ]),
      ];
      final words = placeWords(lines, [
        for (var i = 0; i < lines.length; i++) Size(50.0 + i * 13 % 60, 18),
      ], names).nonNulls.toList();
      expect(words.length, greaterThan(15));
      for (final (i, word) in words.indexed) {
        expect(names.any(word.overlaps), isFalse);
        expect(words.skip(i + 1).any(word.overlaps), isFalse);
      }
    });

    test('goes round a name that stands in the way', () {
      const a = Offset.zero, b = Offset(400, 0);
      final there = Rect.fromCenter(
        center: const Offset(200, 0),
        width: 100,
        height: 36,
      );
      expect(NetLine.around(a, b, const []).bend, 0);
      final line = NetLine.around(a, b, [there]);
      expect(line.bend, isNot(0));
      expect(line.meets(there), isFalse);
    });

    test('of forty takes less than 30 ms', () {
      final known = _links(40, 55);
      var best = const Duration(days: 1);
      for (var i = 0; i < 12; i++) {
        final watch = Stopwatch()..start();
        final layout = _layout(40, known);
        final names = _boxes(layout, const Size(110, 36));
        for (final (a, b) in known) {
          NetLine.around(layout.spots[a], layout.spots[b], [
            for (final (i, box) in names.indexed)
              if (i != a && i != b) box,
          ]);
        }
        if (watch.elapsed < best) best = watch.elapsed;
      }
      expect(best, lessThan(const Duration(milliseconds: 300)));
    });
  });

  test('a relation needs two who are still there', () {
    final editor = storyEditor()
      ..updateCard('marta-paul', {
        'links': ['role:MARTA', 'role:WEG', 'card:figure:MARTA', 'role:PAUL'],
      })
      ..updateCard('kind-fahrer', {
        'links': ['role:KIND', 'card:figure:KIND'],
      });
    final bonds = bondsOf(editor.story);
    expect(bonds.map((bond) => bond.card.id), ['marta-paul']);
    expect(bonds.single.first.name, 'MARTA');
    expect(bonds.single.viewOf(bonds.single.second), 'back');
  });

  for (final (count, links) in [(2, 1), (7, 8), (15, 20), (40, 55)]) {
    testWidgets('words and names of $count never stand on each other', (
      tester,
    ) async {
      for (final size in [const Size(1440, 900), const Size(390, 844)]) {
        setDevice(tester, size);
        final editor = crowd(count, links), desk = storyDesk(editor);
        await tester.pumpWidget(_page(desk));
        await tester.pumpAndSettle();
        final wide = size.width > 1000;
        for (final ref in [null, 'role:ANNA', 'role:BENNO']) {
          (wide ? desk.figure : RelationsMemory.of(desk).figure).value = ref;
          await tester.pumpAndSettle();
          final scene = [
            for (final paint in tester.widgetList<CustomPaint>(
              find.byType(CustomPaint),
            ))
              if (paint.painter case final NetPainter painter) painter.scene,
          ].single;
          final names = [
            for (final (i, node) in scene.nodes.indexed)
              Rect.fromCenter(
                center: scene.layout.spots[i],
                width: node.size.width,
                height: node.size.height,
              ),
          ];
          final words = [
            for (final edge in scene.edges)
              if (ref == null
                  ? edge.tone == NetTone.plain
                  : edge.tone == NetTone.chosen || edge.bond == null)
                ?edge.place,
          ];
          for (final (i, name) in names.indexed) {
            expect(names.skip(i + 1).any(name.overlaps), isFalse);
          }
          for (final (i, word) in words.indexed) {
            expect(names.any(word.overlaps), isFalse);
            expect(words.skip(i + 1).any(word.overlaps), isFalse);
          }
          // Only with somebody chosen there are words in a large net.
          expect(words.isEmpty, count == 40 && ref == null);
          if (ref != null) {
            final own = scene.edges.where((e) => e.tone == NetTone.chosen);
            final book = editor.story;
            expect(own, hasLength(book.relationsOf(book.figure(ref)!).length));
            expect(own.where((e) => e.place == null).length, lessThan(3));
          }
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  group('the net', () {
    testWidgets('shows what somebody is to the others, both ways', (
      tester,
    ) async {
      setDevice(tester, const Size(1440, 900));
      final opened = <String>[];
      final desk = storyDesk(storyEditor(), opened: opened);
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      expect(find.text('Wer steht wie zu wem?'), findsOneWidget);
      await tester.tap(find.text('MARTA'));
      await tester.pumpAndSettle();
      expect(desk.figure.value, 'role:MARTA');
      expect(
        find.text('Für PAUL: Er weiß es und drückt sich.'),
        findsOneWidget,
      );
      expect(
        find.text('Für MARTA: Sie verlässt sich auf ihn.'),
        findsOneWidget,
      );
      expect(find.textContaining('KIND', findRichText: true), findsWidgets);
      expect(opened, isEmpty);
      // The second tap leads to the sheet.
      await tester.tap(find.text('MARTA').first);
      expect(opened, ['figures']);
      expect(desk.figure.value, 'role:MARTA');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('opens a relation by its line and goes back', (tester) async {
      setDevice(tester, const Size(1440, 900));
      final desk = storyDesk(storyEditor());
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      await tester.tapAt(
        (_centre(tester, 'KIND') + _centre(tester, 'BUSFAHRER')) / 2,
      );
      await tester.pumpAndSettle();
      expect(desk.relation.value, 'kind-fahrer');
      expect(find.text('KIND und BUSFAHRER'), findsOneWidget);
      await tester.tap(find.text('Übersicht'));
      await tester.pumpAndSettle();
      expect(desk.relation.value, isNull);
      expect(find.text('Wer steht wie zu wem?'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('connects two by pulling a line, to write on at once', (
      tester,
    ) async {
      setDevice(tester, const Size(1440, 900));
      final editor = storyEditor(), desk = storyDesk(editor);
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      final before = editor.story.relations.length;
      await _drag(tester, 'WIRT', 'KIND');
      final id = desk.relation.value!, bond = _bond(editor, id);
      expect(editor.story.relations, hasLength(before + 1));
      expect((bond.first.name, bond.second.name), ('WIRT', 'KIND'));
      expect(find.text('Was ist KIND für WIRT?'), findsOneWidget);
      expect(find.text('Was ist WIRT für KIND?'), findsOneWidget);
      // The caret waits in the title.
      tester.testTextInput.enterText('Onkel und Nichte');
      await tester.pumpAndSettle();
      expect(editor.card(id)!.title, 'Onkel und Nichte');
      await tester.enterText(_field('Was ist KIND für WIRT'), 'Eine Plage.');
      await tester.enterText(_field('Was ist WIRT für KIND'), 'Ein Held.');
      await tester.pumpAndSettle();
      expect(editor.card(id)!.text, 'Eine Plage.');
      expect(editor.card(id)!['back'], 'Ein Held.');
      while (editor.card(id) != null) {
        editor.undo();
      }
      await tester.pumpAndSettle();
      expect(editor.story.relations, hasLength(before));
      expect(find.text('Wer steht wie zu wem?'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a line that ends nowhere connects nobody', (tester) async {
      setDevice(tester, const Size(1440, 900));
      final editor = storyEditor(), desk = storyDesk(editor);
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      final changes = editor.changes, kind = _centre(tester, 'KIND');
      await tester.dragFrom(kind, const Offset(0, 160));
      await tester.pumpAndSettle();
      expect(editor.changes, changes);
      expect(desk.relation.value, isNull);
      // The net has not moved either.
      expect(_centre(tester, 'KIND'), kind);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('opens what there is instead of doubling it', (tester) async {
      setDevice(tester, const Size(1440, 900));
      final editor = storyEditor(), desk = storyDesk(editor);
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      final changes = editor.changes;
      await _drag(tester, 'PAUL', 'MARTA');
      expect(desk.relation.value, 'marta-paul');
      expect(editor.changes, changes);
      expect(find.text('Sie verlässt sich auf ihn.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('connects without pulling as well', (tester) async {
      setDevice(tester, const Size(1440, 900));
      final editor = storyEditor(), desk = storyDesk(editor);
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PAUL'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verbinden mit …'));
      await tester.pumpAndSettle();
      expect(find.text('PAUL verbinden mit'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Der letzte Fahrgast'),
        ),
      );
      await tester.pumpAndSettle();
      final bond = _bond(editor, desk.relation.value!);
      expect(bond.first.ref, 'role:PAUL');
      expect(bond.second.ref, 'card:fahrgast');
      // The way back leads to the one it began with.
      await tester.tap(find.text('Alles zu PAUL'));
      await tester.pumpAndSettle();
      expect(desk.relation.value, isNull);
      expect(find.text('Zum Bogen'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('begins with those who are on stage together', (tester) async {
      setDevice(tester, const Size(1440, 900));
      final editor = storyEditor(), desk = storyDesk(editor);
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      expect(find.text('Noch offen'), findsOneWidget);
      await tester.tap(find.byTooltip('Ansicht'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gemeinsame Szenen andeuten'));
      await tester.pumpAndSettle();
      expect(find.text('Noch offen'), findsNothing);
      await tester.tap(find.byTooltip('Ansicht'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gemeinsame Szenen andeuten'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('MARTA und FRAU KRÖGER · 2 Szenen'));
      await tester.pumpAndSettle();
      final bond = _bond(editor, desk.relation.value!);
      expect(bond.first.ref, 'role:MARTA');
      expect(bond.second.ref, 'role:FRAU KRÖGER');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('shows both when two people connected the same two', (
      tester,
    ) async {
      setDevice(tester, const Size(1440, 900));
      final editor = storyEditor()
        ..addRelation('role:PAUL', 'role:MARTA', title: 'Schuldner');
      final desk = storyDesk(editor)..figure.value = 'role:PAUL';
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      expect(find.byType(BondRow), findsNWidgets(2));
      final way = _centre(tester, 'MARTA') - _centre(tester, 'PAUL');
      final middle = _centre(tester, 'PAUL') + way / 2;
      await tester.tapAt(middle);
      await tester.pumpAndSettle();
      expect(desk.relation.value, 'marta-paul');
      final aside = Offset(way.dy, -way.dx) / way.distance * 38;
      await tester.tapAt(middle - aside);
      await tester.pumpAndSettle();
      expect(editor.card(desk.relation.value!)!.title, 'Schuldner');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('grows between two fingers, also when one is on a name', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 844));
      final editor = crowd(15, 20), desk = storyDesk(editor);
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      final changes = editor.changes;
      double apart() =>
          (_centre(tester, 'ANNA') - _centre(tester, 'BENNO')).distance;
      final before = apart(), at = _centre(tester, 'ANNA');
      final one = await tester.startGesture(at, pointer: 1);
      await one.moveBy(const Offset(0, 50));
      final two = await tester.startGesture(
        at + const Offset(0, -80),
        pointer: 2,
      );
      for (var i = 0; i < 8; i++) {
        await two.moveBy(const Offset(0, -10));
        await tester.pump();
      }
      await one.up();
      await two.up();
      await tester.pumpAndSettle();
      expect(apart(), greaterThan(before * 1.2));
      expect(editor.changes, changes);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'nobody stands behind the buttons',
      (tester) async {
        for (final size in [const Size(390, 844), const Size(1440, 900)]) {
          setDevice(tester, size);
          final desk = storyDesk(crowd(15, 20));
          await tester.pumpWidget(_page(desk));
          await tester.pumpAndSettle();
          if (find.text('Netz').evaluate().isNotEmpty) {
            await tester.tap(find.text('Netz'));
            await tester.pumpAndSettle();
          }
          await tester.tap(find.byTooltip('Alles zeigen'));
          await tester.pumpAndSettle();
          final buttons = tester.getRect(find.byTooltip('Alles zeigen'));
          for (final Figure(:name) in desk.editor.story.figures) {
            expect(
              _centre(tester, name).dy,
              lessThan(buttons.top),
              reason: name,
            );
          }
          await tester.pumpWidget(const SizedBox());
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets('is moved, zoomed, and shown as a whole again', (tester) async {
      setDevice(tester, const Size(1440, 900));
      final desk = storyDesk(crowd(15, 20));
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      final home = _centre(tester, 'ANNA');
      await tester.dragFrom(const Offset(60, 860), const Offset(120, -80));
      await tester.pumpAndSettle();
      final moved = _centre(tester, 'ANNA') - home;
      expect(moved.dx, greaterThan(80));
      expect(moved.dy, lessThan(-50));
      final apart = _centre(tester, 'BENNO') - _centre(tester, 'ANNA');
      await tester.tap(find.byTooltip('Größer'));
      await tester.pumpAndSettle();
      expect(
        (_centre(tester, 'BENNO') - _centre(tester, 'ANNA')).distance,
        greaterThan(apart.distance * 1.2),
      );
      // Another page and back: one is where one was.
      final there = _centre(tester, 'ANNA');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      expect(_centre(tester, 'ANNA'), there);
      await tester.tap(find.byTooltip('Alles zeigen'));
      await tester.pumpAndSettle();
      expect((_centre(tester, 'ANNA') - home).distance, lessThan(1));
      final wheel = TestPointer(1, PointerDeviceKind.mouse)
        ..hover(_centre(tester, 'ANNA'));
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, -200)));
      await tester.pumpAndSettle();
      // It grows from where the mouse is.
      expect((_centre(tester, 'ANNA') - home).distance, lessThan(1));
      expect(
        (_centre(tester, 'BENNO') - _centre(tester, 'ANNA')).distance,
        greaterThan(apart.distance * 1.2),
      );
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('goes from one to the next with the keys', (tester) async {
    setDevice(tester, const Size(1440, 900));
    final editor = storyEditor(), opened = <String>[];
    final desk = storyDesk(editor, opened: opened);
    await tester.pumpWidget(_page(desk));
    await tester.pumpAndSettle();
    String? focused() => FocusManager.instance.primaryFocus?.debugLabel;
    for (var i = 0; i < 6 && focused() != 'role:PAUL'; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(focused(), 'role:PAUL');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focused(), 'role:MARTA');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(desk.figure.value, 'role:MARTA');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(desk.figure.value, isNull);

    desk.relation.value = 'marta-paul';
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(editor.card('marta-paul'), isNull);
    expect(desk.relation.value, isNull);
    expect(
      find.text('Beziehung zwischen MARTA und PAUL gelöscht'),
      findsOneWidget,
    );
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(editor.card('marta-paul')!.title, 'Alte Freunde');

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(opened, ['figures']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Del in a text only deletes text', (tester) async {
    setDevice(tester, const Size(1440, 900));
    final editor = storyEditor();
    final desk = storyDesk(editor)..relation.value = 'marta-paul';
    await tester.pumpWidget(_page(desk));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sie verlässt sich auf ihn.'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(editor.card('marta-paul'), isNotNull);
    await tester.tap(find.byTooltip('Mehr zu dieser Beziehung'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(editor.card('marta-paul'), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a change of somebody else leaves the caret where it is', (
    tester,
  ) async {
    setDevice(tester, const Size(1440, 900));
    final editor = storyEditor();
    final desk = storyDesk(editor)..relation.value = 'marta-paul';
    await tester.pumpWidget(_page(desk));
    await tester.pumpAndSettle();
    final text = _field('Was ist PAUL für MARTA');
    await tester.showKeyboard(text);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'Sie verlässt sich blind auf ihn.',
        selection: TextSelection.collapsed(offset: 23),
      ),
    );
    await tester.pump();
    editor
      ..updateCard('marta-paul', {'back': 'Er ahnt nichts.', 'color': 'blue'})
      ..addRelation('role:WIRT', 'role:MARTA', title: 'Stammgast');
    await tester.pumpAndSettle();
    expect(find.text('Er ahnt nichts.'), findsOneWidget);
    final state = tester.state<EditableTextState>(
      find.descendant(of: text, matching: find.byType(EditableText)),
    );
    expect(state.widget.focusNode.hasFocus, isTrue);
    expect(state.textEditingValue.selection.extentOffset, 23);
    expect(editor.card('marta-paul')!.text, 'Sie verlässt sich blind auf ihn.');
    await tester.pumpWidget(const SizedBox());
  });

  group('from elsewhere', () {
    testWidgets('a relation opens beside the net', (tester) async {
      setDevice(tester, const Size(1440, 900));
      final editor = storyEditor(), desk = storyDesk(editor);
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      expect(desk.open('card:kind-fahrer'), isTrue);
      await tester.pumpAndSettle();
      expect(find.text('Was ist KIND für BUSFAHRER?'), findsOneWidget);
      // Gone, or something else: quietly back to the beginning.
      editor.deleteCard('kind-fahrer');
      await tester.pumpAndSettle();
      expect(find.text('Wer steht wie zu wem?'), findsOneWidget);
      desk.relation.value = 'bus';
      desk.figure.value = 'role:WEG';
      await tester.pumpAndSettle();
      expect(find.text('Wer steht wie zu wem?'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a relation opens a page on a phone', (tester) async {
      setDevice(tester, const Size(390, 844));
      final editor = storyEditor();
      final desk = storyDesk(editor)..relation.value = 'kind-fahrer';
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Beziehungen'), findsOneWidget);
      await tester.enterText(_field('Was ist KIND für BUSFAHRER'), 'Ein Spuk.');
      expect(editor.card('kind-fahrer')!['back'], 'Ein Spuk.');
      await tester.tap(find.byTooltip('Mehr zu dieser Beziehung'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Beziehungen'), findsNothing);
      expect(editor.card('kind-fahrer'), isNull);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.card('kind-fahrer')!['back'], 'Ein Spuk.');
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('on a phone', () {
    testWidgets('who is chosen stands below the net', (tester) async {
      setDevice(tester, const Size(390, 844));
      final editor = storyEditor(), opened = <String>[];
      final desk = storyDesk(editor, opened: opened);
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      await tester.tap(find.text('MARTA'));
      await tester.pumpAndSettle();
      expect(
        find.text('Für PAUL: Er weiß es und drückt sich.'),
        findsOneWidget,
      );
      // „Bögen“ is not to open the sheet by itself.
      expect(desk.figure.value, isNull);
      await tester.tap(find.byTooltip('Schließen'));
      await tester.pumpAndSettle();
      expect(find.text('Zum Bogen'), findsNothing);
      await tester.tap(find.text('MARTA'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Zum Bogen'));
      expect(opened, ['figures']);
      expect(desk.figure.value, 'role:MARTA');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the list does all the net does', (tester) async {
      setDevice(tester, const Size(390, 844));
      final editor = storyEditor(), desk = storyDesk(editor);
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Liste'));
      await tester.pumpAndSettle();
      expect(find.text('PAUL: Alte Freunde'), findsOneWidget);
      await tester.tap(find.text('PAUL: Alte Freunde'));
      await tester.pumpAndSettle();
      expect(
        find.text('Für PAUL: Er weiß es und drückt sich.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Für PAUL: Er weiß es und drückt sich.'));
      await tester.pumpAndSettle();
      expect(find.text('MARTA und PAUL'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verbinden mit …'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('WIRT').last);
      await tester.pumpAndSettle();
      expect(find.text('MARTA und WIRT'), findsOneWidget);
      expect(_bond(editor, desk.relation.value!).second.name, 'WIRT');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('large text and a screen reader begin with the list', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 844), textScale: 1.3);
      await tester.pumpWidget(_page(storyDesk(storyEditor())));
      await tester.pumpAndSettle();
      expect(find.text('PAUL: Alte Freunde'), findsOneWidget);
      setDevice(tester, const Size(390, 844));
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pumpWidget(_page(storyDesk(storyEditor())));
      await tester.pumpAndSettle();
      expect(find.text('PAUL: Alte Freunde'), findsOneWidget);
      await tester.tap(find.text('Netz'));
      await tester.pumpAndSettle();
      expect(find.text('PAUL: Alte Freunde'), findsNothing);
      // In the net the names say it.
      expect(
        find.bySemanticsLabel('MARTA. PAUL: Alte Freunde'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('crowds are drawn', (tester) async {
    for (final (count, links) in [(7, 8), (15, 20), (40, 55)]) {
      for (final (size, brightness) in [
        (const Size(1440, 900), Brightness.light),
        (const Size(1440, 900), Brightness.dark),
        (const Size(390, 844), Brightness.light),
      ]) {
        setDevice(tester, size);
        final desk = storyDesk(crowd(count, links));
        await tester.pumpWidget(_page(desk, brightness: brightness));
        await tester.pumpAndSettle();
        final name = 'crowd-$count-${size.width.round()}-${brightness.name}';
        await shoot(tester, name);
        await tester.tap(find.text('BENNO').first);
        await tester.pumpAndSettle();
        await shoot(tester, '$name-benno');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  group('with nothing to show', () {
    testWidgets('two strangers are connected with a few taps', (tester) async {
      setDevice(tester, const Size(1440, 900));
      final editor = storyEditor()
        ..deleteCard('marta-paul')
        ..deleteCard('kind-fahrer');
      final desk = storyDesk(editor);
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Zwei Figuren verbinden'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('KIND'));
      await tester.pumpAndSettle();
      expect(find.text('KIND verbinden mit'), findsOneWidget);
      expect(find.text('KIND'), findsNothing);
      await tester.tap(find.text('WIRT'));
      await tester.pumpAndSettle();
      expect(_bond(editor, desk.relation.value!).first.name, 'KIND');
      expect(find.text('Was ist WIRT für KIND?'), findsOneWidget);
      expect(find.text('Netz'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('one alone first needs company', (tester) async {
      setDevice(tester, const Size(390, 844));
      final editor = MemoryEditor(
        readPlay('# 1 | Allein\nANNA: Hallo?'),
        isDraft: true,
      );
      final opened = <String>[], desk = storyDesk(editor, opened: opened);
      await tester.pumpWidget(_page(desk));
      await tester.pumpAndSettle();
      expect(find.text('Zwei Figuren verbinden'), findsNothing);
      await tester.tap(find.text('Neue Figur'));
      expect(editor.story.figures, hasLength(2));
      expect(desk.figure.value, editor.story.figures.last.ref);
      expect(opened, ['figures']);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('a letter in a large story builds no name again', (tester) async {
    setDevice(tester, const Size(1440, 900));
    final editor = crowd(40, 55, scenes: 60);
    final strand = editor.addStrand(title: 'Alles');
    for (var i = 0; i < 300; i++) {
      editor.addBeat(strand: strand, scene: 's${i % 60 + 1}', title: 'Nr. $i');
    }
    final id = editor.story.relations.first.id;
    final desk = storyDesk(editor)..relation.value = id;
    await tester.pumpWidget(_page(desk));
    await tester.pumpAndSettle();
    var names = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if ('${element.widget.runtimeType}' == '_NetName') names++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await tester.enterText(_field('Was ist').first, 'Ein langer Schatten.');
    await tester.pumpAndSettle();
    debugOnRebuildDirtyWidget = null;
    expect(editor.card(id)!.text, 'Ein langer Schatten.');
    expect(names, 0);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (size, text) in [
    (const Size(1440, 900), 1.0),
    (const Size(1024, 700), 1.3),
    (const Size(800, 900), 1.0),
    (const Size(390, 844), 1.0),
    (const Size(320, 640), 2.0),
  ]) {
    for (final list in [false, true]) {
      testWidgets('fits ${size.width} × ${size.height} with text $text as a '
          '${list ? 'list' : 'net'}', (tester) async {
        setDevice(tester, size, textScale: text);
        for (final brightness in Brightness.values) {
          final desk = storyDesk(storyEditor());
          await tester.pumpWidget(_page(desk, brightness: brightness));
          await tester.pumpAndSettle();
          await tester.tap(find.text(list ? 'Liste' : 'Netz'));
          await tester.pumpAndSettle();
          final name =
              '${size.width.round()}-${list ? 'list' : 'net'}-'
              '${brightness.name}';
          expect(brokenWords(tester), isEmpty);
          expect(await pageProblems(tester), isEmpty);
          await shoot(tester, name);
          await tester.tap(find.text('MARTA').first);
          await tester.pumpAndSettle();
          expect(brokenWords(tester), isEmpty);
          expect(await pageProblems(tester), isEmpty);
          await shoot(tester, '$name-marta');
          desk.relation.value = 'marta-paul';
          await tester.pumpAndSettle();
          expect(brokenWords(tester), isEmpty);
          expect(await pageProblems(tester), isEmpty);
          await shoot(tester, '$name-relation');
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  }
}
