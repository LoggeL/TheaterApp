import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/messages/messages.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;

JsonMap message(
  String id,
  String title, {
  bool read = false,
  String createdAt = '2026-09-12T08:00:00Z',
  JsonMap extra = const {},
}) => {
  'id': id,
  'title': title,
  'body': 'Text zu $title',
  'audience': 'all',
  'roleIds': <String>[],
  'productionIds': <String>[],
  'recipientPersonIds': <int>[],
  'authorId': 4,
  'authorName': 'Kim Kulisse',
  'createdAt': createdAt,
  'read': read,
  ...extra,
};

Future<(TestServer, dynamic)> setUpController(
  WidgetTester tester, {
  List<JsonMap> messages = const [],
}) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final server = TestServer();
  server.data['messages'] = messages;
  // Only messages: what else waits for an answer is up to the Post tests.
  server.data['polls'] = <JsonMap>[];
  server.data['slotPools'] = <JsonMap>[];
  server.data['capabilities'] = {'pushConfigured': true};
  final controller = server.controller();
  await signIn(controller);
  return (server, controller);
}

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  test('message times read relative to now', () {
    final now = DateTime(2026, 9, 12, 12);
    expect(messageTime(DateTime(2026, 9, 12, 8, 5), now), 'Heute, 08:05');
    expect(messageTime(DateTime(2026, 9, 11, 20), now), 'Gestern, 20:00');
    expect(messageTime(DateTime(2026, 9, 8, 9), now), 'Dienstag, 09:00');
    expect(messageTime(DateTime(2026, 7, 1, 9), now), '1. Juli');
    expect(messageTime(DateTime(2025, 7, 1, 9), now), '1. Juli 2025');
  });

  testWidgets(
    'the Post tab groups messages by date, filters unread and marks all read',
    (tester) async {
      final (server, controller) = await setUpController(
        tester,
        messages: [
          message('m1', 'Kostümprobe'),
          message(
            'm2',
            'Sommerfest',
            read: true,
            createdAt: '2026-08-01T10:00:00Z',
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: StageTheme.build(Brightness.light),
          home: Scaffold(body: CommunicationScreen(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Post.'), findsOneWidget);
      expect(find.text('1 ungelesene Mitteilung'), findsOneWidget);
      expect(find.text('Heute'), findsOneWidget);
      expect(find.text('Früher'), findsOneWidget);
      await tester.tap(find.text('Ungelesen'));
      await tester.pumpAndSettle();
      expect(find.text('Kostümprobe'), findsOneWidget);
      expect(find.text('Sommerfest'), findsNothing);
      await tester.tap(find.byTooltip('Alle als gelesen markieren'));
      await tester.pumpAndSettle();
      expect(
        server.actionBodies.map((b) => b['action']),
        contains('message.readAll'),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a long list builds only the messages in view', (tester) async {
    final (_, controller) = await setUpController(
      tester,
      messages: [
        for (var i = 0; i < 300; i++)
          message(
            'm$i',
            'Mitteilung Nummer $i',
            read: true,
            createdAt: '2026-08-01T10:00:00Z',
          ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: MessagesScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mitteilung Nummer 0'), findsOneWidget);
    expect(
      find.textContaining('Mitteilung Nummer', skipOffstage: false),
      findsAtLeastNWidgets(10),
    );
    expect(
      find
          .textContaining('Mitteilung Nummer', skipOffstage: false)
          .evaluate()
          .length,
      lessThan(40),
    );
  });

  testWidgets('a message without a known author shows an icon, no character '
      'the font lacks', (tester) async {
    final m = message('m1', 'Willkommen', extra: {'authorId': 9999});
    final (_, controller) = await setUpController(tester, messages: [m]);
    for (final page in [
      MessagesScreen(controller: controller) as Widget,
      MessageDetailScreen(controller: controller, message: m),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: StageTheme.build(Brightness.light),
          home: page,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.mail_outline), findsOneWidget);
      expect(find.text('✉'), findsNothing);
    }
  });

  testWidgets('a linked message says offline that it is not loaded yet', (
    tester,
  ) async {
    final (server, dynamic c) = await setUpController(tester);
    final controller = c as AppController;
    server.offline = true;
    await controller.refresh();
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: MessageTargetScreen(controller: controller, messageId: 'm9'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Mitteilung noch nicht geladen'), findsOneWidget);
    expect(find.text('Mitteilung nicht verfügbar'), findsNothing);
    server
      ..offline = false
      ..data['messages'] = [message('m9', 'Neue Probe')];
    await tester.tap(find.text('Erneut versuchen'));
    await tester.pumpAndSettle();
    expect(find.text('Neue Probe'), findsOneWidget);
  });

  testWidgets('admins see the read status, remind the rest and open links', (
    tester,
  ) async {
    final m = message(
      'm1',
      'Anmeldung',
      read: true,
      extra: {
        'link': 'https://example.com/formular',
        'linkLabel': 'Zum Formular',
        'recipientIds': [1, 2, 3],
        'readerIds': [1],
      },
    );
    final (server, controller) = await setUpController(tester, messages: [m]);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: MessageDetailScreen(controller: controller, message: m),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Zum Formular'), findsOneWidget);
    expect(find.text('example.com'), findsOneWidget);
    expect(find.text('1 von 3 gelesen'), findsOneWidget);
    expect(find.text('Noch nicht gelesen (2)'), findsOneWidget);
    expect(find.widgetWithText(Chip, 'Robin Spielmann'), findsOneWidget);
    expect(find.widgetWithText(Chip, 'Toni Lichtblick'), findsOneWidget);
    expect(find.text('Gelesen (1)'), findsOneWidget);
    await tester.ensureVisible(find.text('2 Personen per Push erinnern'));
    await tester.tap(find.text('2 Personen per Push erinnern'));
    await tester.pumpAndSettle();
    expect(find.text('2 Personen per Push erinnern?'), findsOneWidget);
    expect(
      find.text('Noch nicht gelesen haben: Robin Spielmann, Toni Lichtblick.'),
      findsOneWidget,
    );
    expect(
      server.actionBodies.where((b) => b['action'] == 'message.remind'),
      isEmpty,
    );
    await tester.tap(find.text('Erinnern'));
    await tester.pumpAndSettle();
    expect(server.actionBodies.last, {'action': 'message.remind', 'id': 'm1'});
    // Only one reminder per message and session.
    final reminded = find.widgetWithText(FilledButton, 'Erinnerung gesendet');
    expect(reminded, findsOneWidget);
    expect(tester.widget<FilledButton>(reminded).onPressed, isNull);
  });

  testWidgets('the last reminder comes from the server and blocks briefly', (
    tester,
  ) async {
    JsonMap reminded(int minutesAgo) => message(
      'm1',
      'Anmeldung',
      read: true,
      extra: {
        'recipientIds': [1, 2, 3],
        'readerIds': [1],
        'lastRemindedAt': DateTime(
          2026,
          9,
          12,
          12,
        ).subtract(Duration(minutes: minutesAgo)).toUtc().toIso8601String(),
        'remindCount': 2,
      },
    );
    final (server, dynamic created) = await setUpController(
      tester,
      messages: [reminded(3)],
    );
    final controller = created as AppController;
    server.data['capabilities'] = {
      'pushConfigured': true,
      'features': ['nudges'],
    };
    await controller.refresh();
    Future<void> show(JsonMap m) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: StageTheme.build(Brightness.light),
          home: MessageDetailScreen(controller: controller, message: m),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(reminded(3));
    expect(find.text('Zuletzt erinnert: heute, 11:57 (2×)'), findsOneWidget);
    final button = find.widgetWithText(FilledButton, 'Erinnerung gesendet');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    // After the cooldown the next reminder may go out.
    server.data['messages'] = [reminded(30)];
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Zuletzt erinnert: heute, 11:30 (2×)'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, '2 Personen per Push erinnern'),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('the composer validates links and sends roles with the link', (
    tester,
  ) async {
    final (server, controller) = await setUpController(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: MessageComposerScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Betreff'), 'Fest');
    await tester.enterText(
      find.widgetWithText(TextField, 'Nachricht'),
      'Bitte eintragen',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Link (optional)'),
      'example.com',
    );
    await tester.pump();
    expect(
      find.text('Bitte einen vollständigen Link mit https:// angeben.'),
      findsOneWidget,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Link (optional)'),
      'https://example.com/fest',
    );
    await tester.pump();
    expect(find.text('Erreicht alle 5 aktiven Personen.'), findsOneWidget);
    await tester.tap(find.text('Auswahl'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(FilterChip, 'Technik'));
    await tester.tap(find.widgetWithText(FilterChip, 'Technik'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Erreicht 1 Person: Technik'), findsOneWidget);
    await tester.ensureVisible(find.text('Mitteilung veröffentlichen'));
    await tester.tap(find.text('Mitteilung veröffentlichen'));
    await tester.pumpAndSettle();
    // Push is on, so the reach is confirmed first.
    expect(
      find.text('Mitteilung an 1 Person veröffentlichen?'),
      findsOneWidget,
    );
    expect(server.actionBodies, isEmpty);
    await tester.tap(find.text('Veröffentlichen'));
    await tester.pumpAndSettle();
    final sent = server.actionBodies.last;
    expect(sent['action'], 'message.send');
    expect(sent['link'], 'https://example.com/fest');
    expect(sent['audience'], 'selected');
    expect(sent['roleIds'], ['role-3']);
  });

  testWidgets('admins send a custom push after confirming the reach', (
    tester,
  ) async {
    final (server, controller) = await setUpController(tester);
    server.override = (request) => request.url.path.contains('/admin/push')
        ? Future.value(
            jsonResponse({
              'configured': true,
              'devices': [{}, {}],
              'jobs': [
                {
                  'title': 'Probe fällt aus',
                  'status': 'accepted_by_provider',
                  'manual': true,
                  'createdAt': '2026-09-12T09:00:00Z',
                  'recipientPersonIds': [1, 2],
                  'accepted': 3,
                },
              ],
            }),
          )
        : null;
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: PushAdminScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Titel'), 'Später');
    await tester.enterText(
      find.widgetWithText(TextField, 'Text'),
      'Probe beginnt 30 Minuten später.',
    );
    await tester.pump();
    // Field and lock-screen preview.
    expect(find.text('Probe beginnt 30 Minuten später.'), findsNWidgets(2));
    final send = find.widgetWithText(FilledButton, 'Push senden');
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(find.text('Push an 5 Personen senden?'), findsOneWidget);
    await tester.tap(find.text('Senden'));
    await tester.pumpAndSettle();
    final sent = server.actionBodies.last;
    expect(sent['action'], 'push.send');
    expect(sent['title'], 'Später');
    expect(sent['audience'], 'all');
    await tester.scrollUntilVisible(
      find.text('Probe fällt aus'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.textContaining(
        'Eigener Push · Zugestellt an Versanddienst · an 2 Personen · 3 Geräte',
      ),
      findsOneWidget,
    );
  });
}
