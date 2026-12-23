import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/features/polls/polls.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer;
import 'editor_requests_test.dart' show enterField, openDetail, openEditor;
import 'probentag_fixture.dart';

/// What the button that saves says: whoever it informs is named on it, as
/// nothing asks before the push goes out.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadRoboto();
  });

  String label(WidgetTester tester) => tester
      .widget<Text>(
        find.descendant(
          of: find.byKey(EditorPage.save),
          matching: find.byType(Text),
        ),
      )
      .data!;

  Future<void> close(WidgetTester tester, AppController controller) async {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  TestServer server({bool push = true}) =>
      ensembleServer()
        ..data['capabilities'] = {
          'pushConfigured': push,
          'features': ['pollPush', 'autoAccept'],
        };

  testWidgets('a new poll', (tester) async {
    final s = server();
    final c = await openEditor(
      tester,
      s,
      (c) => PollEditorScreen(controller: c),
    );
    expect(label(tester), 'Speichern und 40 Personen informieren');
    await enterField(tester, 'Frage', 'Wann grillen wir?');
    await enterField(tester, 'Antwort 1', 'Freitag');
    await enterField(tester, 'Antwort 2', 'Samstag');
    await openDetail(tester, 'Push');
    await tester.tap(find.text('Per Push informieren'));
    await tester.pumpAndSettle();
    expect(label(tester), 'Speichern');
    await tester.tap(find.text('Per Push informieren'));
    await tester.pumpAndSettle();
    expect(label(tester), 'Speichern und 40 Personen informieren');
    // One tap, no question.
    await tester.tap(find.byKey(EditorPage.save));
    await tester.pumpAndSettle();
    expect(s.actionBodies.single['push'], isTrue);
    await close(tester, c);
  });

  testWidgets('a changed poll is never announced', (tester) async {
    final c = await openEditor(
      tester,
      server(),
      (c) => PollEditorScreen(controller: c, poll: c.polls.first),
    );
    expect(label(tester), 'Speichern');
    await close(tester, c);
  });

  testWidgets('a new event', (tester) async {
    final c = await openEditor(
      tester,
      server(),
      (c) => EventEditorScreen(controller: c),
    );
    expect(label(tester), 'Speichern und 40 Personen informieren');
    await close(tester, c);
  });

  testWidgets('without push there is nobody to inform', (tester) async {
    final c = await openEditor(
      tester,
      server(push: false),
      (c) => EventEditorScreen(controller: c),
    );
    expect(label(tester), 'Termin speichern');
    await close(tester, c);
  });

  testWidgets('a changed event informs those who come, once it moves', (
    tester,
  ) async {
    final s = server();
    final c = await openEditor(
      tester,
      s,
      (c) => EventEditorScreen(controller: c, event: c.eventById('naechste')),
    );
    expect(label(tester), 'Termin speichern');
    await enterField(tester, 'Titel', 'Neuer Titel');
    await tester.pumpAndSettle();
    expect(label(tester), 'Termin speichern');
    // The bar follows what is typed. Of 40 people 4 declined and 4 are open.
    await enterField(tester, 'Ort', 'Gemeindehaus');
    await tester.pumpAndSettle();
    expect(label(tester), 'Speichern und 32 Personen informieren');
    await tester.tap(find.byKey(EditorPage.save));
    await tester.pumpAndSettle();
    expect(s.actionBodies.single['push'], isTrue);
    await close(tester, c);
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.0), (320.0, 2.0)]) {
    testWidgets('the button fits ${width.toInt()} at ${scale}x', (
      tester,
    ) async {
      final c = await openEditor(
        tester,
        server(),
        (c) => EventEditorScreen(controller: c),
        size: Size(width, 800),
        scale: scale,
      );
      final save = find.byKey(EditorPage.save);
      // At most two lines beside or below the state of the page.
      expect(tester.getSize(save).height, lessThan(110));
      expect(
        find.ancestor(of: save, matching: find.byType(BottomActionBar)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(
        brokenWords(tester).where((t) => t.contains('Speichern')),
        isEmpty,
      );
      await close(tester, c);
    });
  }
}
