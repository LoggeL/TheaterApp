import 'dart:io' show Platform;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/ui/story/story_desk.dart';

import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_ui_memory.dart' show emptySource;
import 'story_fixture.dart';
import 'story_strands_fixture.dart';

/// Pictures of every size and mode are only taken to look at them; else the
/// tightest will do.
final _shooting = Platform.environment.containsKey('STORY_SHOTS');

void main() {
  setUpAll(loadStoryFonts);

  const wide = Size(1440, 800);
  for (final (name, size, scale, brightness) in [
    ('wide-light', wide, 1.0, Brightness.light),
    if (_shooting) ('wide-dark', wide, 1.0, Brightness.dark),
    ('wide-large', wide, 1.5, Brightness.light),
    if (_shooting) ('tablet', const Size(820, 1100), 1.0, Brightness.light),
    if (_shooting) ('phone-light', const Size(390, 760), 1.0, Brightness.light),
    if (_shooting) ('phone-dark', const Size(390, 760), 1.0, Brightness.dark),
    ('small-large', const Size(320, 640), 2.0, Brightness.light),
  ]) {
    testWidgets('looks: $name', (tester) async {
      setDevice(tester, size, textScale: scale);
      final desk = storyDesk(busyStory());
      Future<void> look(String what) async {
        await tester.pumpAndSettle();
        await shoot(tester, '$name-$what');
        expect(tester.takeException(), isNull);
        expect(brokenWords(tester), isEmpty);
      }

      await tester.pumpWidget(strandsPage(desk, brightness: brightness));
      await look('1');
      desk.open('card:panne');
      await look('2-step');
      desk.open('card:bus');
      await look('3-strand');
      desk.strand.value = null;
      await look('4-closed');
      if (find.text('Nach Szenen').evaluate().isNotEmpty) {
        await tester.drag(find.byType(ListView), const Offset(0, -500));
        await look('5-further');
        while (find.text('Schritt').evaluate().isEmpty) {
          await tester.drag(find.byType(ListView), const Offset(0, -200));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.text('Schritt').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Schritt').first);
        await tester.pumpAndSettle();
        await typeText(tester, 'Jemand lacht im Dunkeln, keiner war es');
        await look('5b-writing');
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pumpAndSettle();
        await tester.testTextInput.receiveAction(TextInputAction.next);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Nach Szenen'));
        await look('6-scenes');
      }
      await leavePage(tester);
      final empty = StoryDesk(editor: MemoryEditor(emptySource()));
      addTearDown(empty.dispose);
      await tester.pumpWidget(strandsPage(empty, brightness: brightness));
      await look('7-empty');
      await leavePage(tester);
    });
  }

  testWidgets(
    'looks: while working',
    (tester) async {
      setDevice(tester, const Size(1280, 800));
      final editor = busyStory();
      await tester.pumpWidget(strandsPage(storyDesk(editor)));
      await tester.pumpAndSettle();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(
        tester.getCenter(said('Neuer Schritt: Strang Marta und Paul, Szene 2')),
      );
      await tester.pumpAndSettle();
      await shoot(tester, 'work-1-hover');
      await tester.tap(said('Neuer Schritt: Strang Marta und Paul, Szene 2'));
      await tester.pumpAndSettle();
      await typeText(tester, 'Sie schweigen beide, und das Radio läuft');
      await tester.pumpAndSettle();
      await shoot(tester, 'work-2-writing');
      await press(tester, LogicalKeyboardKey.enter);
      await shoot(tester, 'work-3-next');
      await press(tester, LogicalKeyboardKey.enter);
      await shoot(tester, 'work-4-chosen');
      await tester.tap(
        find
            .byTooltip(
              'Mehr zu Sie schweigen beide, und das '
              'Radio läuft',
            )
            .first,
      );
      await tester.pumpAndSettle();
      await shoot(tester, 'work-5-menu');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      final hand = await tester.startGesture(
        tester.getCenter(find.text('Der Bus fährt ohne sie').first),
        kind: PointerDeviceKind.mouse,
      );
      await hand.moveBy(const Offset(30, 0));
      await tester.pump();
      final to = tester.getRect(said('Der Schlüssel ist weg'));
      await hand.moveTo(Offset(to.center.dx, to.bottom - 4));
      await tester.pump(const Duration(milliseconds: 50));
      await shoot(tester, 'work-6-carried');
      await hand.up();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Strang').first);
      await tester.pumpAndSettle();
      await typeText(tester, 'Das Kind und der Fahrer');
      await tester.pumpAndSettle();
      await shoot(tester, 'work-7-strand');
      await press(tester, LogicalKeyboardKey.enter);
      await shoot(tester, 'work-8-first');
      expect(tester.takeException(), isNull);
      await leavePage(tester);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  for (final brightness in Brightness.values) {
    testWidgets('the grid can be read and pressed, ${brightness.name}', (
      tester,
    ) async {
      setDevice(tester, const Size(1600, 1100));
      final desk = storyDesk(busyStory());
      await tester.pumpWidget(strandsPage(desk, brightness: brightness));
      await tester.pumpAndSettle();
      expect(await pageProblems(tester), isEmpty);
      for (final ref in ['card:panne', 'card:bus']) {
        desk.open(ref);
        await tester.pumpAndSettle();
        expect(await pageProblems(tester), isEmpty, reason: ref);
      }
      await leavePage(tester);
    });
  }

  testPage('The strands on a phone', (tester, brightness) async {
    final desk = storyDesk(busyStory());
    await tester.pumpWidget(strandsPage(desk, brightness: brightness));
    return () {};
  });
}
