import 'dart:io' show Platform;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/story/kit/kit.dart';
import 'package:theater_app/features/script_editor/domain/story/structures.dart';
import 'package:theater_app/features/script_editor/ui/story/structure/act_list.dart';
import 'package:theater_app/features/script_editor/ui/story/structure/arc_painter.dart';
import 'package:theater_app/features/script_editor/ui/story/structure/structure_view.dart';
import 'package:theater_app/features/script_editor/ui/story/structure/tension_arc.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';

import 'page_quality.dart' show testPage;
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_ui_memory.dart' show emptySource;
import 'story_fixture.dart';

/// Pictures of every size and mode are only taken to look at them; else the
/// tightest will do.
final _shooting = Platform.environment.containsKey('STORY_SHOTS');

Future<StoryDesk> show(
  WidgetTester tester,
  MemoryEditor editor, {
  Size size = const Size(1440, 800),
  double textScale = 1,
  Brightness brightness = Brightness.light,
  List<String>? opened,
}) async {
  setDevice(tester, size, textScale: textScale);
  final desk = storyDesk(editor, opened: opened);
  await tester.pumpWidget(
    stageApp(
      Scaffold(body: StructureView(story: desk)),
      brightness: brightness,
    ),
  );
  await tester.pumpAndSettle();
  return desk;
}

final arc = find.byType(TensionArc);

/// The list of the page, not the arc in it.
final page = find
    .descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    )
    .first;

Finder field(String label, {String? about}) => find.byWidgetPredicate((w) {
  if (w is! InlineField) return false;
  final said = w.label.split(', ');
  return said.first == label && (about == null || said.contains(about));
});
Finder caretIn(String label, {String? about}) => find.descendant(
  of: field(label, about: about),
  matching: find.byType(EditableText),
);
bool hasCaret(WidgetTester tester, String label, {String? about}) => tester
    .widget<EditableText>(caretIn(label, about: about))
    .focusNode
    .hasFocus;

Finder rowOf(String title) => find.ancestor(
  of: find.textContaining(title, findRichText: true),
  matching: find.byType(SceneRow),
);

/// What the arc is drawn from: where its scenes stand on the screen.
ArcPainter painterOf(WidgetTester tester) => tester
    .widgetList<CustomPaint>(
      find.descendant(of: arc, matching: find.byType(CustomPaint)),
    )
    .map((paint) => paint.painter)
    .whereType<ArcPainter>()
    .single;
Offset arcOrigin(WidgetTester tester) => tester.getTopLeft(
  find.descendant(
    of: arc,
    matching: find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is ArcPainter,
    ),
  ),
);

/// Where the dot of the scene at [index] is.
Offset dotOf(WidgetTester tester, int index) {
  final painter = painterOf(tester), geometry = painter.geometry;
  return arcOrigin(tester) +
      Offset(geometry.centerOf(index), geometry.yOf(painter.levels[index]));
}

Future<void> tapScene(WidgetTester tester, int index) async {
  await tester.tapAt(dotOf(tester, index));
  await tester.pumpAndSettle();
}

/// An invented play of [count] scenes, five acts, three strands and 300
/// steps.
MemoryEditor longStory([int count = 60]) {
  final editor = MemoryEditor(
    ScriptSource(
      productionId: 'lang',
      roles: const [SourceRole(id: 'EINE', name: 'EINE')],
      scenes: [
        for (var i = 0; i < count; i++)
          SourceScene(id: 's$i', number: '${i + 1}', title: 'Bild ${i + 1}'),
      ],
      blocks: [
        for (var i = 0; i < count; i++)
          for (var n = 0; n < 2 + i * 7 % 11; n++)
            SourceBlock(
              id: 'b$i-$n',
              sceneId: 's$i',
              kind: BlockKind.dialogue,
              roles: const ['EINE'],
              text: 'Wort ' * 20,
            ),
      ],
    ),
  );
  for (var s = 0; s < 3; s++) {
    editor.addCard(
      CardKind.strand,
      id: 'strang$s',
      fields: {
        'title': 'Strang $s',
        'color': storyColors[s + 2],
        'order': 'a$s',
        if (s == 0) 'weight': 'main',
      },
    );
  }
  for (var b = 0; b < 300; b++) {
    editor.addCard(
      CardKind.beat,
      id: 'schritt$b',
      fields: {
        'title': 'Schritt $b',
        'strand': 'strang${b % 3}',
        'scene': b < 240 ? 's${b * 7 % count}' : '',
        'order': 'a${'$b'.padLeft(4, '0')}1',
        if (b % 9 == 0) 'step': 'turn',
      },
    );
  }
  const tension = [1, 2, 2, 3, 2, 4, 3, 3, 4, 5, 2, 1];
  for (var i = 0; i < count; i++) {
    if (i % 13 != 5) {
      editor.writeSceneSheet('s$i', {'level': '${tension[i * 12 ~/ count]}'});
    }
  }
  for (final (i, at) in [0, 10, 26, 41, 52].indexed) {
    editor.addCard(
      CardKind.act,
      id: 'akt$i',
      fields: {'title': 'Akt der Prüfung $i', 'scene': 's$at'},
    );
  }
  editor.writeConcept({'structure': 'five'});
  return editor;
}

void main() {
  setUpAll(loadStoryFonts);

  group('looks', () {
    for (final (name, size, scale, brightness) in [
      if (_shooting)
        ('wide-light', const Size(1440, 800), 1.0, Brightness.light),
      if (_shooting) ('wide-dark', const Size(1440, 800), 1.0, Brightness.dark),
      if (_shooting)
        ('phone-light', const Size(390, 844), 1.0, Brightness.light),
      if (_shooting) ('phone-dark', const Size(390, 844), 1.0, Brightness.dark),
      ('small-large', const Size(320, 640), 2.0, Brightness.light),
    ]) {
      testWidgets(name, (tester) async {
        Future<void> look(String what) async {
          expect(tester.takeException(), isNull, reason: '$name $what');
          expect(brokenWords(tester), isEmpty, reason: '$name $what');
          await shoot(tester, '$name-$what');
        }

        for (final (what, editor) in [
          ('bus', storyEditor()),
          (
            'bus-dreiakter',
            storyEditor()..writeConcept({'structure': 'three'}),
          ),
          ('lang', longStory()),
          ('leer', MemoryEditor(emptySource())),
        ]) {
          await show(
            tester,
            editor,
            size: size,
            textScale: scale,
            brightness: brightness,
          );
          await look(what);
          if (what == 'leer') continue;
          for (var i = 1; i < 4; i++) {
            await tester.drag(
              find.byType(CustomScrollView),
              Offset(0, -size.height * .5),
            );
            await tester.pumpAndSettle();
            await look('$what-$i');
          }
          await tester.pumpWidget(const SizedBox());
        }
      });

      testWidgets('$name, what opens', (tester) async {
        Future<void> look(String what) async {
          expect(tester.takeException(), isNull, reason: '$name $what');
          expect(brokenWords(tester), isEmpty, reason: '$name $what');
          await shoot(tester, '$name-$what');
        }

        final editor = storyEditor()
          ..updateCard('akt1', {'scene': 's2'})
          ..updateCard('akt2', {'scene': 's4', 'title': ''})
          ..addAct(scene: 's7', title: 'Zugabe');
        await show(
          tester,
          editor,
          size: size,
          textScale: scale,
          brightness: brightness,
        );
        await tapScene(tester, 2);
        await look('szene');
        final pill = find.bySemanticsLabel('Vorlage');
        await tester.ensureVisible(pill);
        await tester.tap(pill);
        await tester.pumpAndSettle();
        await look('vorlagen');
        await tester.tap(find.textContaining('Dreiakter').last);
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView).last, const Offset(0, -260));
        await tester.pumpAndSettle();
        await look('vorlage');
        await tester.ensureVisible(find.text('Verwenden'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Verwenden'));
        await tester.pumpAndSettle();
        await look('verwendet');
        await tester.pumpWidget(const SizedBox());

        final empty = MemoryEditor(emptySource());
        applyStructure(empty, storyStructures.first);
        await show(
          tester,
          empty,
          size: size,
          textScale: scale,
          brightness: brightness,
        );
        await look('nur-schritte');
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('quality', () {
    for (final (name, make) in [
      ('The arc', () => storyEditor()..writeConcept({'structure': 'three'})),
      (
        'Only steps',
        () {
          final editor = MemoryEditor(emptySource());
          applyStructure(editor, storyStructures.last);
          return editor;
        },
      ),
      ('An empty play', () => MemoryEditor(emptySource())),
    ]) {
      testPage(name, (tester, brightness) async {
        final desk = storyDesk(make());
        await tester.pumpWidget(
          stageApp(
            Scaffold(body: StructureView(story: desk)),
            brightness: brightness,
          ),
        );
        await tester.pump();
        if (arc.evaluate().isNotEmpty) await tapScene(tester, 2);
        return () {};
      });
    }

    for (final now in ['', 'three']) {
      testPage(now.isEmpty ? 'The structures' : 'The structures, one chosen', (
        tester,
        brightness,
      ) async {
        final desk = storyDesk(storyEditor()..writeConcept({'structure': now}));
        await tester.pumpWidget(
          stageApp(
            Scaffold(body: StructureView(story: desk)),
            brightness: brightness,
          ),
        );
        await tester.pump();
        await tester.tap(find.text(now.isEmpty ? 'Vorlage' : 'Dreiakter'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.textContaining('Heldenreise', findRichText: true).last,
        );
        await tester.pumpAndSettle();
        expect(
          find.text(now.isEmpty ? 'Verwenden' : 'Wechseln'),
          findsOneWidget,
        );
        return () {};
      });
    }
  });

  group('tension', () {
    testWidgets('a dot is dragged with the mouse, as one step of undo', (
      tester,
    ) async {
      final editor = storyEditor();
      await show(tester, editor);
      final painter = painterOf(tester);
      expect(painter.levels, [2, null, 4, null, null, null]);
      // Who has said nothing stands apart, and is not calm.
      expect(painter.geometry.yOf(null), greaterThan(painter.geometry.yOf(1)));

      final gap = painter.geometry.gap;
      final hand = await tester.startGesture(
        dotOf(tester, 2),
        kind: PointerDeviceKind.mouse,
      );
      await hand.moveBy(Offset(0, gap));
      await tester.pump();
      await hand.moveBy(Offset(0, gap));
      await tester.pump();
      expect(painterOf(tester).levels[2], 2);
      expect(editor.card('scene:s3')!['level'], '4');
      await shoot(tester, 'drag');
      await hand.up();
      await tester.pumpAndSettle();
      expect(editor.card('scene:s3')!['level'], '2');
      expect(find.text('Szene 3 – An der Haltestelle'), findsOneWidget);
      editor.undo();
      await tester.pumpAndSettle();
      expect(painterOf(tester).levels[2], 4);

      // All the way down it is open again.
      await tester.dragFrom(
        dotOf(tester, 2),
        Offset(0, gap * 5),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(editor.card('scene:s3')!['level'], '');
      expect(painterOf(tester).levels[2], null);
    });

    testWidgets('a dot stays with its scene while others move that', (
      tester,
    ) async {
      final editor = storyEditor();
      await show(tester, editor);
      final gap = painterOf(tester).geometry.gap;
      final hand = await tester.startGesture(
        dotOf(tester, 2),
        kind: PointerDeviceKind.mouse,
      );
      await hand.moveBy(Offset(0, gap));
      await tester.pump();
      await hand.moveBy(Offset(0, gap));
      await tester.pump();
      editor.insertScene();
      await tester.pump();
      await hand.up();
      await tester.pumpAndSettle();
      expect(editor.card('scene:s3')!['level'], '2');
      expect(editor.card('scene:s2'), isNull);
    });

    testWidgets('a finger scrolls the page, and bends only what it chose', (
      tester,
    ) async {
      final editor = storyEditor();
      await show(tester, editor, size: const Size(390, 844));
      final before = tester.getTopLeft(arc);
      await tester.dragFrom(dotOf(tester, 0), const Offset(0, -60));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(arc).dy, lessThan(before.dy));
      expect(editor.card('scene:s1')!['level'], '2');

      await tapScene(tester, 0);
      final there = tester.getTopLeft(arc);
      await tester.dragFrom(
        dotOf(tester, 0),
        Offset(0, -painterOf(tester).geometry.gap * 2),
      );
      await tester.pumpAndSettle();
      expect(editor.card('scene:s1')!['level'], '4');
      expect(tester.getTopLeft(arc), there);
    });

    testWidgets('two fingers on a trackpad leave it alone', (tester) async {
      final editor = storyEditor();
      await show(tester, editor);
      await tester.tapAt(dotOf(tester, 2), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      final pad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      final at = dotOf(tester, 2);
      await pad.panZoomStart(at);
      await pad.panZoomUpdate(at, pan: const Offset(0, 60));
      await pad.panZoomUpdate(at, pan: const Offset(0, 90));
      await pad.panZoomEnd();
      await tester.pumpAndSettle();
      expect(editor.card('scene:s3')!['level'], '4');
    });

    testWidgets('all of it goes with the keys', (tester) async {
      final editor = storyEditor(), opened = <String>[];
      await show(tester, editor, opened: opened);
      String level(int scene) =>
          editor.card('scene:s$scene')?['level'] ?? 'no sheet';
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      await tapScene(tester, 0);
      await press(LogicalKeyboardKey.arrowRight);
      expect(find.text('Szene 2 – Fahrt ins Blaue'), findsOneWidget);
      await shoot(tester, 'keys');
      await press(LogicalKeyboardKey.arrowDown);
      expect(level(2), 'no sheet');
      await press(LogicalKeyboardKey.arrowUp);
      await press(LogicalKeyboardKey.arrowUp);
      expect(level(2), '2');
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.arrowDown);
      expect(level(2), '');
      await press(LogicalKeyboardKey.digit5);
      await press(LogicalKeyboardKey.arrowUp);
      expect(level(2), '5');
      await press(LogicalKeyboardKey.delete);
      expect(level(2), '');
      await press(LogicalKeyboardKey.end);
      await press(LogicalKeyboardKey.arrowRight);
      await press(LogicalKeyboardKey.digit3);
      expect(level(6), '3');
      await press(LogicalKeyboardKey.home);
      await press(LogicalKeyboardKey.enter);
      expect(opened, ['scene:s1']);
    });

    testWidgets(
      'the keys are said while they go to the arc',
      (tester) async {
        final editor = storyEditor();
        await show(tester, editor);
        const help =
            'Pfeil hoch, runter: Spannung · links, rechts: Szene · '
            'mit Umschalt: Aktbeginn';
        expect(find.text(help), findsNothing);
        await tapScene(tester, 1);
        expect(find.text(help), findsOneWidget);
        expect(tester.takeException(), isNull);
        await shoot(tester, 'keys-help');
        // Writing somewhere else takes the keys along.
        await tester.tap(caretIn('Worum es im Akt geht', about: 'Akt 1'));
        await tester.pumpAndSettle();
        expect(find.text(help), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
        expect(editor.card('scene:s2')?['level'] ?? '', '');
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets('the menu in the list does the same, wide and on a phone', (
      tester,
    ) async {
      for (final size in const [Size(1440, 800), Size(390, 844)]) {
        final editor = storyEditor();
        await show(tester, editor, size: size);
        final row = rowOf('Fahrt ins Blaue');
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(of: row, matching: find.byType(ChoiceMenu)),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Zum Zerreißen').last);
        await tester.pumpAndSettle();
        expect(editor.card('scene:s2')!['level'], '5');
        expect(painterOf(tester).levels[1], 5);
        editor.undo();
        await tester.pumpAndSettle();
        expect(painterOf(tester).levels[1], null);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a screen reader gets a list and turns the level', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final editor = storyEditor();
      await show(tester, editor);
      final scene = find.semantics.byPredicate(
        (node) =>
            node.label.startsWith('Szene 3 – An der Haltestelle, hier beginnt'),
      );
      expect(scene, findsOne);
      final data = scene.evaluate().single.getSemanticsData();
      expect(data.label, contains('Stillstand'));
      expect(data.label, contains('Wendepunkt: Der Schlüssel ist weg'));
      expect(data.value, 'Sehr gespannt');
      expect(data.increasedValue, 'Zum Zerreißen');
      tester.semantics.increase(scene);
      await tester.pumpAndSettle();
      expect(editor.card('scene:s3')!['level'], '5');
      final open = find.semantics.byPredicate(
        (node) => node.label == 'Szene 4 – Der Schlüssel' && node.value != '',
      );
      expect(open.evaluate().first.value, 'Noch offen');
      handle.dispose();
    });

    testWidgets('the chosen scene says what it does, and is written on', (
      tester,
    ) async {
      final editor = storyEditor(), opened = <String>[];
      await show(tester, editor, opened: opened);
      await tapScene(tester, 2);
      expect(find.text('Schritte 2', findRichText: true), findsOneWidget);
      await tester.enterText(caretIn('Wendung'), 'Der Schlüssel fehlt.');
      expect(editor.card('scene:s3')!['turn'], 'Der Schlüssel fehlt.');
      // Somebody else writes in the same scene meanwhile.
      editor.writeSceneSheet('s3', {'goal': 'Heimkommen'});
      await tester.pumpAndSettle();
      expect(hasCaret(tester, 'Wendung'), isTrue);
      expect(
        tester.widget<EditableText>(caretIn('Wendung')).controller.selection,
        const TextSelection.collapsed(offset: 20),
      );
      expect(find.text('Heimkommen'), findsOneWidget);

      await tester.ensureVisible(find.text('Schritt').last);
      await tester.tap(find.text('Schritt').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Neuer Schritt'));
      await tester.pumpAndSettle();
      tester.testTextInput.enterText('Es regnet');
      await tester.pumpAndSettle();
      final beat = editor.story.beats.singleWhere(
        (b) => b.title == 'Es regnet',
      );
      expect((beat.strand, beat.scene), ('bus', 's3'));

      await tester.ensureVisible(find.text('Zum Text'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Zum Text'));
      expect(opened, ['scene:s3']);
    });

    testWidgets('the strand below the arc can be changed, and stays', (
      tester,
    ) async {
      final editor = storyEditor();
      final desk = await show(tester, editor);
      List<String> steps() => [
        for (final beats in painterOf(tester).lanes)
          for (final beat in beats) beat.id,
      ];
      expect(steps(), ['aushang', 'panne']);
      await tester.tap(find.text('Kommt der Bus noch?').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marta und Paul').last);
      await tester.pumpAndSettle();
      expect(steps(), ['stuhl', 'bank']);
      await tapScene(tester, 3);

      // Off to the timeline and back.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        stageApp(Scaffold(body: StructureView(story: desk))),
      );
      await tester.pumpAndSettle();
      expect(steps(), ['stuhl', 'bank']);
      expect(find.text('Szene 4 – Der Schlüssel'), findsOneWidget);
      // A strand that goes makes way for the main one.
      editor.deleteStrand('paar');
      await tester.pumpAndSettle();
      expect(steps(), ['aushang', 'panne']);
    });
  });

  group('acts', () {
    Future<void> menu(WidgetTester tester, String of, String item) async {
      final button = find.byWidgetPredicate(
        (w) => w is MoreMenu && w.tooltip == 'Mehr zu $of',
      );
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    testWidgets('are added from a scene, with the caret in the name', (
      tester,
    ) async {
      final editor = storyEditor();
      await show(tester, editor);
      await tester.tap(find.text('Akt anlegen'));
      await tester.pumpAndSettle();
      // Those that begin an act already are not offered.
      expect(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.text('Szene 3 – An der Haltestelle'),
        ),
        findsNothing,
      );
      await tester.tap(find.text('Szene 5 – Mitternacht').last);
      await tester.pumpAndSettle();
      expect(hasCaret(tester, 'Name des Akts', about: 'Akt 3'), isTrue);
      tester.testTextInput.enterText('Heimweg');
      await tester.pumpAndSettle();
      final act = editor.story.acts.last;
      expect((act.title, act.scene), ('Heimweg', 's5'));
      expect(
        [for (final s in painterOf(tester).spans) s.name],
        ['Aufbruch', 'Stillstand', 'Heimweg'],
      );
      editor
        ..undo()
        ..undo();
      await tester.pumpAndSettle();
      expect(painterOf(tester).spans, hasLength(2));
    });

    testWidgets('are added on a phone from the page of a scene', (
      tester,
    ) async {
      final editor = storyEditor();
      await show(tester, editor, size: const Size(390, 844));
      final row = find.text('Mitternacht');
      await tester.scrollUntilVisible(row, 200, scrollable: page);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);
      await shoot(tester, 'phone-page');
      await tester.ensureVisible(find.text('Akt ab hier'));
      await tester.tap(find.text('Akt ab hier'));
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(editor.story.acts.last.scene, 's5');
      expect(hasCaret(tester, 'Name des Akts', about: 'Akt 3'), isTrue);
    });

    testWidgets('begin earlier or later, but never pass each other', (
      tester,
    ) async {
      final editor = storyEditor();
      await show(tester, editor);
      String begin() => editor.card('akt2')!.scene;
      await menu(tester, 'Stillstand', 'Eine Szene früher beginnen');
      expect(begin(), 's2');
      // Scene 1 belongs to the first act.
      await menu(tester, 'Stillstand', 'Eine Szene früher beginnen');
      expect(begin(), 's2');
      await tester.tapAt(const Offset(4, 400));
      await tester.pumpAndSettle();
      editor.undo();
      await tester.pumpAndSettle();
      expect(begin(), 's3');

      // With the keys, from any scene of the act.
      await tapScene(tester, 4);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pumpAndSettle();
      expect(begin(), 's5');
      expect(find.text('Szene 5 – Mitternacht'), findsOneWidget);

      await menu(tester, 'Stillstand', 'Erste Szene wählen …');
      await tester.tap(find.text('Szene 4 – Der Schlüssel').last);
      await tester.pumpAndSettle();
      expect(begin(), 's4');
    });

    testWidgets('have edges to drag', (tester) async {
      final editor = storyEditor();
      await show(tester, editor);
      Offset edge(int scene) =>
          arcOrigin(tester) +
          Offset(painterOf(tester).geometry.edges[scene], 10);
      final hand = await tester.startGesture(
        edge(2),
        kind: PointerDeviceKind.mouse,
      );
      await hand.moveBy(const Offset(40, 0));
      await hand.moveTo(edge(4));
      await tester.pump();
      expect(painterOf(tester).spans.last.from, 4);
      expect(editor.card('akt2')!.scene, 's3');
      await shoot(tester, 'edge');
      await hand.up();
      await tester.pumpAndSettle();
      expect(editor.card('akt2')!.scene, 's5');
      // As far as one drags, a scene is left for the act before.
      await tester.dragFrom(
        edge(4),
        const Offset(-3000, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(editor.card('akt2')!.scene, 's2');
      editor.undo();
      expect(editor.card('akt2')!.scene, 's5');
    });

    testWidgets('are deleted without a question, and come back', (
      tester,
    ) async {
      final editor = storyEditor();
      await show(tester, editor);
      await menu(tester, 'Aufbruch', 'Akt entfernen');
      expect(editor.card('akt1'), null);
      expect(find.text('Akt entfernt, seine Szenen bleiben'), findsOneWidget);
      expect(find.text('Vor dem ersten Akt · Szene 1–2'), findsOneWidget);
      expect(painterOf(tester).spans.first.id, null);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.card('akt1')!.title, 'Aufbruch');
      expect(find.textContaining('Vor dem ersten Akt'), findsNothing);
    });

    testWidgets('take in the scenes before the first one', (tester) async {
      final editor = storyEditor()..deleteCard('akt1');
      await show(tester, editor);
      await tester.tap(find.text('Zu „Stillstand“ nehmen'));
      await tester.pumpAndSettle();
      expect(editor.card('akt2')!.scene, 's1');
    });

    testWidgets('without their scene wait for another', (tester) async {
      final editor = storyEditor()
        ..parkScene('s3')
        ..updateCard('akt1', {'scene': 'weg'});
      await show(tester, editor);
      expect(painterOf(tester).spans, isEmpty);
      await tester.scrollUntilVisible(
        find.text('Die erste Szene gibt es nicht mehr.'),
        200,
        scrollable: page,
      );
      expect(find.text('Akte ohne Platz'), findsOneWidget);
      expect(find.text('Die erste Szene liegt in der Ablage.'), findsOneWidget);
      await tester.pumpAndSettle();
      await shoot(tester, 'ohne-platz');
      await tester.tap(find.text('Erste Szene wählen').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Szene 2 – Fahrt ins Blaue').last);
      await tester.pumpAndSettle();
      expect(painterOf(tester).spans.last.name, isNotEmpty);
      expect(editor.story.acts.first.scene, 's2');
      // Back in the play, the other one is where it was.
      editor.unparkScene('s3', after: 's2');
      await tester.pumpAndSettle();
      expect(find.text('Akte ohne Platz'), findsNothing);
      expect(painterOf(tester).spans, hasLength(3));
    });

    testWidgets('two with the same first scene do not get in the way', (
      tester,
    ) async {
      final editor = storyEditor()..updateCard('akt1', {'scene': 's3'});
      await show(tester, editor);
      expect(
        find.textContaining('noch ohne eigene Szene', findRichText: true),
        findsOneWidget,
      );
      await menu(tester, 'Stillstand', 'Eine Szene später beginnen');
      expect(editor.card('akt2')!.scene, 's4');
      expect(tester.takeException(), isNull);
    });

    testWidgets('keep the caret while others write', (tester) async {
      final editor = storyEditor();
      await show(tester, editor);
      final text = caretIn('Worum es im Akt geht', about: 'Akt 2');
      await tester.enterText(text, 'Niemand kommt');
      editor
        ..updateCard('akt1', {'text': 'Alle steigen ein.'})
        ..addCard(CardKind.act, id: 'akt0', fields: {'scene': 's2'});
      await tester.pumpAndSettle();
      expect(hasCaret(tester, 'Worum es im Akt geht', about: 'Akt 3'), isTrue);
      expect(editor.card('akt2')!.text, 'Niemand kommt');
    });
  });

  group('shown from outside', () {
    for (final (name, size) in const [
      ('wide', Size(1440, 800)),
      ('phone', Size(390, 844)),
    ]) {
      testWidgets('an act is scrolled to, $name', (tester) async {
        final editor = longStory();
        final desk = storyDesk(editor)..act.value = 'akt4';
        setDevice(tester, size);
        await tester.pumpWidget(
          stageApp(Scaffold(body: StructureView(story: desk))),
        );
        await tester.pumpAndSettle();
        final view = Offset.zero & size;
        Rect head(String id) => tester.getRect(
          find.byWidgetPredicate((w) => w is ActHead && w.card.id == id),
        );
        expect(view.contains(head('akt4').topLeft), isTrue);
        desk.open('card:akt1');
        await tester.pumpAndSettle();
        expect(view.contains(head('akt1').topLeft), isTrue);
        expect(desk.act.value, 'akt1');
        expect(
          tester
              .widgetList<ActHead>(find.byType(ActHead))
              .singleWhere((head) => head.chosen)
              .card
              .id,
          'akt1',
        );
        // One that is gone changes nothing.
        desk.act.value = 'weg';
        await tester.pumpAndSettle();
        expect(view.contains(head('akt1').topLeft), isTrue);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a scene that goes takes nothing along', (tester) async {
      final editor = storyEditor();
      await show(tester, editor, size: const Size(390, 844));
      await tester.scrollUntilVisible(
        find.text('Der Aushang').last,
        200,
        scrollable: page,
      );
      await tester.tap(find.text('Der Aushang').last);
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);
      editor.parkScene('s1');
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(painterOf(tester).levels, hasLength(5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a page gives way when all has room', (tester) async {
      final editor = storyEditor();
      await show(tester, editor, size: const Size(390, 844));
      await tester.scrollUntilVisible(
        find.text('Mitternacht'),
        200,
        scrollable: page,
      );
      await tester.tap(find.text('Mitternacht'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(1200, 900);
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('Szene 5 – Mitternacht'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('structures', () {
    Future<void> open(WidgetTester tester, String now) async {
      await tester.tap(find.text(now).first);
      await tester.pumpAndSettle();
    }

    Future<void> press(WidgetTester tester, String button) async {
      await tester.ensureVisible(find.text(button));
      await tester.pumpAndSettle();
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
    }

    testWidgets('are used and taken back in one step', (tester) async {
      final editor = MemoryEditor(longStory(12).source);
      for (final act in editor.story.acts) {
        editor.deleteCard(act.id);
      }
      editor.writeConcept({'structure': ''});
      await show(tester, editor);
      final before = editor.source;
      expect(painterOf(tester).plan.scenes.first.expected, null);
      await open(tester, 'Vorlage');
      expect(find.textContaining('keine Vorschrift'), findsOneWidget);
      await tester.tap(find.textContaining('Fünfakter', findRichText: true));
      await tester.pumpAndSettle();
      expect(find.textContaining('Der Funke', findRichText: true), findsOne);
      await press(tester, 'Verwenden');
      expect(
        find.text('„Fünfakter“: 7 Schritte in „Strang 0“ und 5 Akte angelegt'),
        findsOneWidget,
      );
      expect(painterOf(tester).spans, hasLength(5));
      expect(painterOf(tester).plan.scenes.first.expected, isNotNull);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.source.cards.length, before.cards.length);
      expect(editor.story.acts, isEmpty);
      expect(painterOf(tester).plan.structure, null);
    });

    testWidgets('are changed and removed without touching what is written', (
      tester,
    ) async {
      final editor = storyEditor();
      applyStructure(editor, structureNamed('three')!);
      await show(tester, editor);
      final beats = editor.story.beats.length;
      await open(tester, 'Dreiakter');
      await tester.tap(find.textContaining('Heldenreise', findRichText: true));
      await tester.pumpAndSettle();
      await press(tester, 'Wechseln');
      expect(editor.story.concept!['structure'], 'hero');
      expect(editor.story.beats, hasLength(beats));
      expect(find.text('Heldenreise'), findsOneWidget);

      await open(tester, 'Heldenreise');
      await tester.tap(find.text('Heldenreise  gewählt', findRichText: true));
      await tester.pumpAndSettle();
      await press(tester, 'Vorlage entfernen');
      expect(editor.story.concept!['structure'], '');
      expect(editor.story.concept!['premise'], isNotEmpty);
      expect(editor.story.beats, hasLength(beats));
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.story.concept!['structure'], 'hero');
    });
  });

  testWidgets('a structure in use gives back what was deleted', (tester) async {
    final editor = storyEditor();
    final strand = applyStructure(editor, structureNamed('three')!);
    List<StoryCard> steps() => [
      for (final beat in editor.story.beats)
        if (beat.strand == strand) beat,
    ];
    final all = steps().length;
    editor.updateCard(steps().last.id, {'text': 'Von mir'});
    final gone = steps()[steps().length - 2];
    editor.deleteCard(gone.id);
    await show(tester, editor);
    await tester.tap(find.text('Dreiakter').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dreiakter  gewählt', findRichText: true));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Fehlendes ergänzen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fehlendes ergänzen'));
    await tester.pumpAndSettle();
    expect(steps(), hasLength(all));
    expect(steps().where((beat) => beat.title == gone.title), hasLength(1));
    expect(steps().where((beat) => beat.text == 'Von mir'), hasLength(1));
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(steps(), hasLength(all - 1));
  });

  group('small and empty plays', () {
    testWidgets('nothing yet: a structure or scenes', (tester) async {
      final editor = MemoryEditor(emptySource()), opened = <String>[];
      await show(tester, editor, opened: opened);
      await tester.tap(find.text('Szenen anlegen'));
      expect(opened, ['scenes']);
      await tester.tap(find.text('Vorlage wählen'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Dreiakter', findRichText: true));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Verwenden'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verwenden'));
      await tester.pumpAndSettle();
      expect(editor.story.beats, hasLength(9));

      // From here the play grows out of its steps.
      await tester.tap(find.text('Aus den Schritten Szenen machen'));
      await tester.pumpAndSettle();
      expect([for (final s in editor.story.scenes) s.title].take(3), [
        'So war es immer',
        'Etwas kommt dazwischen',
        'Kein Zurück',
      ]);
      expect(editor.story.acts, hasLength(3));
      expect(find.text('9 Szenen und 3 Akte angelegt'), findsOneWidget);
      await shoot(tester, 'aus-schritten');
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(editor.story.scenes, isEmpty);
      expect(editor.story.beats, hasLength(9));

      await tester.tap(find.text('Kein Zurück'));
      await tester.pumpAndSettle();
      expect(editor.story.scenes.single.title, 'Kein Zurück');
      await tester.tap(find.text('So war es immer'));
      await tester.pumpAndSettle();
      expect(find.text('Wo geschieht „So war es immer“?'), findsOneWidget);
    });

    testWidgets('scenes from the steps of another strand bring no more steps', (
      tester,
    ) async {
      final editor = MemoryEditor(emptySource());
      final own = editor.addCard(
        CardKind.strand,
        fields: {'title': 'Das Feuer', 'order': 'i'},
      );
      for (var i = 0; i < 6; i++) {
        editor.addCard(
          CardKind.beat,
          fields: {'title': 'Eigener Schritt $i', 'strand': own},
        );
      }
      applyStructure(editor, structureNamed('three')!);
      final steps = editor.story.beats.length;
      await show(tester, editor);
      await tester.tap(find.text('Haupthandlung').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Das Feuer').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aus den Schritten Szenen machen'));
      await tester.pumpAndSettle();
      expect(editor.story.scenes, hasLength(6));
      expect(editor.story.acts, hasLength(3));
      expect(editor.story.beats, hasLength(steps));
    });

    testWidgets('a step finds its scene', (tester) async {
      final editor = storyEditor();
      await show(tester, editor);
      await tester.tap(find.text('1 Schritt noch ohne Szene'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Der Bus fährt ohne sie'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Szene 5 – Mitternacht').last);
      await tester.pumpAndSettle();
      expect(editor.card('finale')!.scene, 's5');
      expect(find.text('1 Schritt noch ohne Szene'), findsNothing);
      expect(painterOf(tester).lanes[4].single.id, 'finale');
    });

    testWidgets('one scene is an arc of one dot', (tester) async {
      for (final size in const [Size(1440, 800), Size(390, 844)]) {
        final editor = MemoryEditor(emptySource())..insertScene(title: 'Bild');
        await show(tester, editor, size: size);
        await tapScene(tester, 0);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
        await tester.pumpAndSettle();
        expect(painterOf(tester).levels, [4]);
        await shoot(tester, 'eine-${size.width.round()}');
        await tester.ensureVisible(find.text('Akt anlegen'));
        await tester.tap(find.text('Akt anlegen'));
        await tester.pumpAndSettle();
        expect(editor.story.acts.single.scene, editor.story.scenes.single.id);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('has its place in the editor, at every width', (tester) async {
    for (final size in const [
      Size(1440, 900),
      Size(1000, 700),
      Size(1100, 560),
      Size(700, 900),
      Size(390, 844),
    ]) {
      setDevice(tester, size);
      await tester.pumpWidget(
        stageApp(
          EditorWorkspace(
            key: ValueKey(size),
            editor: storyEditor()..writeConcept({'structure': 'three'}),
            title: 'Der letzte Bus',
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Stränge').first);
      await tester.tap(find.text('Stränge').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aufbau'));
      await tester.pumpAndSettle();
      expect(arc, findsOneWidget);
      expect(tester.takeException(), isNull);
      await shoot(tester, 'editor-${size.width.round()}');
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a long play builds what is seen, and not all of it again', (
    tester,
  ) async {
    final editor = longStory();
    await show(tester, editor);
    expect(painterOf(tester).levels, hasLength(60));
    final rows = find.byType(SceneRow).evaluate().length;
    expect(rows, lessThan(25));

    var built = 0;
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is SceneRow) built++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await tester.enterText(
      caretIn('Worum es im Akt geht', about: 'Akt 1'),
      'Alle kommen an.',
    );
    await tester.pumpAndSettle();
    expect(editor.card('akt0')!.text, 'Alle kommen an.');
    expect(built, 0);
    editor.writeSceneSheet('s1', {'level': '5'});
    await tester.pumpAndSettle();
    expect(built, lessThanOrEqualTo(1));
    debugOnRebuildDirtyWidget = null;

    // On a phone it is wider than the screen, and follows the keys.
    await show(tester, longStory(), size: const Size(390, 844));
    await tapScene(tester, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    final last = dotOf(tester, 59);
    expect(last.dx, inInclusiveRange(0, 390));
    await shoot(tester, 'phone-lang-ende');
  });
}
