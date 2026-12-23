import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/messages/messages.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;
import 'editor_requests_test.dart'
    show
        canSave,
        chooseAudience,
        detailValue,
        enterField,
        openDetail,
        openEditor;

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
    expect(detailValue(tester, 'Link'), 'Keiner');
    await openDetail(tester, 'Link');
    await tester.enterText(
      find.widgetWithText(TextField, 'Link'),
      'example.com',
    );
    await tester.pump();
    expect(
      find.text('Bitte einen vollständigen Link mit https:// angeben.'),
      findsOneWidget,
    );
    expect(find.text('Der Link ist nicht vollständig.'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Link'),
      'https://example.com/fest',
    );
    await tester.pump();
    // How many people get it is said beside the choice and on the button.
    expect(find.textContaining('Erreicht 5 Personen'), findsOneWidget);
    expect(find.text('An 5 Personen senden'), findsOneWidget);
    await chooseAudience(tester, ['Technik']);
    expect(find.widgetWithText(InputChip, 'Technik'), findsOneWidget);
    expect(find.textContaining('Erreicht 1 Person'), findsOneWidget);
    await tester.tap(find.text('An 1 Person senden'));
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

  testWidgets('the composer never sends to a selection without anybody', (
    tester,
  ) async {
    final server = TestServer();
    server.data['capabilities'] = {'pushConfigured': true};
    // A role nobody has.
    server.data['personRoles'] = [
      ...server.data['personRoles'] as List,
      {'id': 'role-9', 'name': 'Souffleuse'},
    ];
    final controller = await openEditor(
      tester,
      server,
      (c) => MessageComposerScreen(controller: c),
    );
    await enterField(tester, 'Betreff', 'Fest');
    await enterField(tester, 'Nachricht', 'Bitte eintragen');
    await tester.tap(find.text('Auswahl'));
    await tester.pumpAndSettle();
    expect(find.text('Noch fehlt: Empfänger'), findsOneWidget);
    expect(canSave(tester, 'Mitteilung veröffentlichen'), isFalse);
    await chooseAudience(tester, ['Souffleuse']);
    expect(find.text('Erreicht zurzeit niemanden.'), findsNWidgets(2));
    expect(canSave(tester, 'Mitteilung veröffentlichen'), isFalse);
    await tester.tap(find.text('Alle (5)'));
    await tester.pumpAndSettle();
    // Without a push nothing has to be confirmed.
    await openDetail(tester, 'Push');
    await tester.tap(find.text('Auch als Push benachrichtigen'));
    await tester.pumpAndSettle();
    expect(detailValue(tester, 'Push'), 'Aus');
    server.actionStatus = 409;
    await tester.tap(find.text('An 5 Personen senden'));
    await tester.pumpAndSettle();
    expect(find.text('Termin inzwischen gesperrt'), findsOneWidget);
    expect(find.byType(MessageComposerScreen), findsOneWidget);
    expect(server.actionBodies.last['push'], isFalse);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  for (final (size, scale) in [
    (const Size(320, 700), 2.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets(
      'the composer fits ${size.width.toInt()}px at text size $scale',
      (tester) async {
        final server = TestServer()
          ..data['capabilities'] = {
            'pushConfigured': true,
            'features': ['forms'],
          };
        final controller = await openEditor(
          tester,
          server,
          (c) => MessageComposerScreen(controller: c),
          size: size,
          scale: scale,
        );
        for (final row in ['Push', 'Link', 'Formular']) {
          await openDetail(tester, row);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      },
    );
  }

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
    // The button names the reach before anything is asked.
    await tester.tap(find.widgetWithText(FilledButton, 'An 5 Personen senden'));
    await tester.pumpAndSettle();
    expect(find.text('Push an 5 Personen senden?'), findsOneWidget);
    await tester.tap(find.text('Senden'));
    await tester.pumpAndSettle();
    final sent = server.actionBodies.last;
    expect(sent['action'], 'push.send');
    expect(sent['title'], 'Später');
    expect(sent['audience'], 'all');
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Titel'))
          .controller!
          .text,
      isEmpty,
    );
    expect(detailValue(tester, 'Geräte'), '2 registrierte Geräte');
    expect(detailValue(tester, 'Letzte Sendungen'), 'Zuletzt: Probe fällt aus');
    await openDetail(tester, 'Letzte Sendungen');
    expect(
      find.textContaining(
        'Eigener Push · Zugestellt an Versanddienst · an 2 Personen · 3 Geräte',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a push to nobody is blocked; its history comes in pages', (
    tester,
  ) async {
    final server = TestServer();
    server.data['capabilities'] = {'pushConfigured': true};
    server.data['personRoles'] = [
      ...server.data['personRoles'] as List,
      {'id': 'role-9', 'name': 'Souffleuse'},
    ];
    server.override = (request) => request.url.path.contains('/admin/push')
        ? Future.value(
            jsonResponse({
              'configured': true,
              'devices': [{}],
              'jobs': [
                for (var i = 10; i < 25; i++)
                  {'title': 'Push $i', 'createdAt': '2026-08-${i}T09:00:00Z'},
              ],
            }),
          )
        : null;
    final controller = await openEditor(
      tester,
      server,
      (c) => PushAdminScreen(controller: c),
    );
    expect(find.text('Noch fehlt: Titel'), findsOneWidget);
    await enterField(tester, 'Titel', 'Später');
    await enterField(tester, 'Text', 'Probe beginnt um 20 Uhr.');
    await tester.tap(find.text('Auswahl'));
    await tester.pumpAndSettle();
    expect(find.text('Noch fehlt: Empfänger'), findsOneWidget);
    expect(canSave(tester, 'Push senden'), isFalse);
    await chooseAudience(tester, ['Souffleuse']);
    expect(find.text('Erreicht zurzeit niemanden.'), findsNWidgets(2));
    expect(canSave(tester, 'Push senden'), isFalse);
    await openDetail(tester, 'Letzte Sendungen');
    expect(find.text('Push 24'), findsOneWidget);
    expect(find.text('Push 14'), findsNothing);
    await tester.ensureVisible(find.text('Mehr anzeigen'));
    await tester.tap(find.text('Mehr anzeigen'));
    await tester.pumpAndSettle();
    expect(find.text('Push 10'), findsOneWidget);
    expect(find.text('Mehr anzeigen'), findsNothing);
    expect(server.actionBodies, isEmpty);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  for (final (size, scale) in [
    (const Size(320, 700), 2.0),
    (const Size(1280, 800), 1.0),
  ]) {
    testWidgets(
      'the push page fits ${size.width.toInt()}px at text size $scale',
      (tester) async {
        final server = TestServer();
        server.data['capabilities'] = {'pushConfigured': true};
        server.override = (request) => request.url.path.contains('/admin/push')
            ? Future.value(
                jsonResponse({
                  'configured': true,
                  'devices': [{}],
                  'jobs': [
                    {
                      'title': 'Probe fällt aus wegen der Heizung im Saal',
                      'status': 'failed',
                      'manual': true,
                      'createdAt': '2026-09-12T09:00:00Z',
                      'recipientPersonIds': [1, 2],
                    },
                  ],
                }),
              )
            : null;
        final controller = await openEditor(
          tester,
          server,
          (c) => PushAdminScreen(controller: c),
          size: size,
          scale: scale,
        );
        await openDetail(tester, 'Geräte');
        await openDetail(tester, 'Letzte Sendungen');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      },
    );
  }

  testWidgets('without a push setup the page says so', (tester) async {
    final server = TestServer();
    server.data['capabilities'] = {'pushConfigured': false};
    server.override = (request) => request.url.path.contains('/admin/push')
        ? Future.value(
            jsonResponse({'configured': false, 'devices': [], 'jobs': []}),
          )
        : null;
    final controller = await openEditor(
      tester,
      server,
      (c) => PushAdminScreen(controller: c),
    );
    expect(find.text('Push ist noch nicht eingerichtet'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    await openDetail(tester, 'Geräte');
    expect(find.text('Einrichtung ausstehend'), findsOneWidget);
    expect(detailValue(tester, 'Letzte Sendungen'), 'Noch nichts gesendet');
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}
