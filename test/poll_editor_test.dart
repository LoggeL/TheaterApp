import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/polls/polls.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer;
import 'editor_requests_test.dart'
    show
        canSave,
        chooseAudience,
        detailValue,
        enterField,
        openDetail,
        openEditor;

JsonMap _poll(Map<String, dynamic> extra) => {
  'id': 'p',
  'version': 3,
  'title': 'Essen?',
  'anonymous': true,
  'participantCount': 0,
  'options': [
    {'id': 'a', 'label': 'Pizza', 'votes': 0},
    {'id': 'b', 'label': 'Salat', 'votes': 0},
  ],
  ...extra,
};

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  TestServer server([Map<String, dynamic>? poll]) => TestServer()
    ..data['capabilities'] = {
      'pushConfigured': true,
      'features': ['pollPush', 'pollMultiSelect'],
    }
    ..data['polls'] = [if (poll != null) _poll(poll)];

  Future<void> close(WidgetTester tester, ChangeNotifier controller) async {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  testWidgets('a selection without anybody is missing and never saved', (
    tester,
  ) async {
    final s = server();
    final c = await openEditor(
      tester,
      s,
      (c) => PollEditorScreen(controller: c),
    );
    expect(find.text('Noch fehlt: Frage'), findsOneWidget);
    await enterField(tester, 'Frage', 'Wann grillen wir?');
    expect(find.text('Noch fehlt: Antwort 1'), findsOneWidget);
    await enterField(tester, 'Antwort 1', 'Freitag');
    await enterField(tester, 'Antwort 2', 'Samstag');
    expect(canSave(tester, 'Speichern'), isTrue);
    expect(detailValue(tester, 'Push'), 'An, 5 Personen');

    await tester.tap(find.text('Auswahl'));
    await tester.pumpAndSettle();
    // Three empty lists would let everyone vote.
    expect(find.text('Noch fehlt: Teilnehmende'), findsOneWidget);
    expect(canSave(tester, 'Speichern'), isFalse);
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(s.actionBodies, isEmpty);

    await chooseAudience(tester, ['Technik']);
    expect(find.textContaining('Erreicht 1 Person'), findsOneWidget);
    expect(detailValue(tester, 'Push'), 'An, 1 Person');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(s.actionBodies.single['roleIds'], ['role-3']);
    await close(tester, c);
  });

  testWidgets('a poll for everyone says so and stays for everyone', (
    tester,
  ) async {
    final s = server({});
    final c = await openEditor(
      tester,
      s,
      (c) => PollEditorScreen(controller: c, poll: c.polls.single),
    );
    final scope = find.descendant(
      of: find.byType(AudienceField),
      matching: find.byType(SegmentedButton<bool>),
    );
    expect(tester.widget<SegmentedButton<bool>>(scope).selected, {true});
    // Nobody gets a push about a change.
    expect(find.widgetWithText(EditorDetail, 'Push'), findsNothing);
    await chooseAudience(tester, ['Technik']);
    await tester.tap(find.text('Alle (5)'));
    await tester.pumpAndSettle();
    expect(find.text('Keine Änderungen'), findsOneWidget);
    await enterField(tester, 'Frage', 'Was essen wir?');
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    final body = s.actionBodies.single;
    expect(
      [body['roleIds'], body['personIds'], body['productionIds']],
      [isEmpty, isEmpty, isEmpty],
    );
    await close(tester, c);
  });

  testWidgets('unusual settings are open from the start', (tester) async {
    final c = await openEditor(
      tester,
      server({'anonymous': false, 'closesAt': '2030-01-02T19:30:00.000Z'}),
      (c) => PollEditorScreen(controller: c, poll: c.polls.single),
    );
    expect(detailValue(tester, 'Abstimmungsart'), 'Namentlich · eine Antwort');
    expect(find.text('Mehrere Antworten erlauben'), findsOneWidget);
    expect(detailValue(tester, 'Frist'), startsWith('Bis 2. Januar 2030'));
    expect(find.byKey(const ValueKey('poll-closes-day')), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Beschreibung'), findsNothing);
    await close(tester, c);
  });

  testWidgets('answers are added and removed; a refused save says why', (
    tester,
  ) async {
    final s = server();
    final c = await openEditor(
      tester,
      s,
      (c) => PollEditorScreen(controller: c),
    );
    await enterField(tester, 'Frage', 'Wann grillen wir?');
    await enterField(tester, 'Antwort 1', 'Freitag');
    await enterField(tester, 'Antwort 2', 'Samstag');
    expect(find.byTooltip('Antwort entfernen'), findsNothing);
    await tester.tap(find.text('Antwort hinzufügen'));
    await tester.pumpAndSettle();
    // Typing goes on in the new field, which has to be filled.
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Antwort 3'))
          .focusNode!
          .hasFocus,
      isTrue,
    );
    expect(find.text('Noch fehlt: Antwort 3'), findsOneWidget);
    await tester.tap(find.byTooltip('Antwort entfernen').last);
    await tester.pumpAndSettle();
    s.actionStatus = 409;
    await tester.tap(find.text('Speichern'));
    await tester.pumpAndSettle();
    expect(find.text('Termin inzwischen gesperrt'), findsOneWidget);
    expect(find.byType(PollEditorScreen), findsOneWidget);
    s.actionStatus = 200;
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(find.byType(PollEditorScreen), findsNothing);
    expect(s.actionBodies.last['options'], [
      {'label': 'Freitag'},
      {'label': 'Samstag'},
    ]);
    await close(tester, c);
  });

  for (final (size, scale) in [
    (const Size(320, 700), 2.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets('fits ${size.width.toInt()}px at text size $scale', (
      tester,
    ) async {
      final c = await openEditor(
        tester,
        server({'closesAt': '2030-01-02T19:30:00.000Z'}),
        (c) => PollEditorScreen(controller: c, poll: c.polls.single),
        size: size,
        scale: scale,
      );
      for (final row in ['Beschreibung', 'Abstimmungsart', 'Frist']) {
        await openDetail(tester, row);
      }
      expect(tester.takeException(), isNull);
      await close(tester, c);
    });
  }
}
