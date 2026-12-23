import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/features/forms/ui/form_editor_screen.dart';
import 'package:theater_app/features/messages/ui/message_composer_screen.dart';
import 'package:theater_app/features/messages/ui/push_admin_screen.dart';
import 'package:theater_app/features/polls/polls.dart';
import 'package:theater_app/features/slots/slots.dart';
import 'package:theater_app/shared/audience/audience_picker_screen.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;

/// What every editor sends to the server, complete: an entry that uses every
/// field keeps all of them when only its title is changed, and a new one
/// starts with the known defaults. The expected requests were recorded with
/// the editors as they were before they moved to the shared editor page.
void main() {
  setUpAll(() => initializeDateFormatting('de'));

  String utc(DateTime local) => local.toUtc().toIso8601String();

  /// Presses the save button and compares the one request sent.
  Future<void> expectSent(
    WidgetTester tester,
    AppController controller,
    TestServer server,
    Finder save,
    JsonMap expected, {
    String? confirm,
  }) async {
    await tester.tap(save);
    await tester.pumpAndSettle();
    if (confirm != null) {
      await tester.tap(find.text(confirm));
      await tester.pumpAndSettle();
    }
    expect(server.actionBodies, [expected]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  TestServer server({List<String> features = const [], bool push = true}) =>
      TestServer()
        ..data['capabilities'] = {'pushConfigured': push, 'features': features};

  final play = DemoData.mainProductionId;

  group('event', () {
    final save = find.widgetWithText(FilledButton, 'Termin speichern');

    testWidgets('new', (tester) async {
      final s = server(features: ['autoAccept']);
      final c = await openEditor(
        tester,
        s,
        (c) =>
            EventEditorScreen(controller: c, initialDay: DateTime(2026, 9, 15)),
      );
      await enterField(tester, 'Titel', '  Leseprobe ');
      await expectSent(tester, c, s, save, {
        'action': 'event.save',
        'id': null,
        'version': null,
        'title': 'Leseprobe',
        'description': '',
        'startsAt': utc(DateTime(2026, 9, 15, 19)),
        'endsAt': utc(DateTime(2026, 9, 15, 21)),
        'place': 'Kolpingheim',
        'locked': false,
        'autoAccept': false,
        'type': 'rehearsal',
        'productionId': null,
        'roleIds': [],
        'personIds': [],
        'productionIds': [],
        'sceneIds': [],
        'push': true,
      });
    });

    JsonMap stored({bool everyone = false}) => {
      'id': 'e',
      'version': 7,
      'title': 'Durchlauf',
      'description': 'Bitte Textbuch mitbringen.\nZweite Zeile.',
      'startsAt': utc(DateTime(2026, 9, 15, 18, 30)),
      'endsAt': utc(DateTime(2026, 9, 16, 0, 45)),
      'place': 'Großer Saal',
      'locked': true,
      'autoAccept': true,
      'type': 'technical',
      'productionId': play,
      'sceneIds': ['s-1', 's-2'],
      'roleIds': everyone ? [] : ['role-3'],
      'personIds': everyone ? [] : [2, 4],
      'productionIds': everyone ? [] : [play],
    };

    for (final everyone in [false, true]) {
      testWidgets('changed, for ${everyone ? 'everyone' : 'a selection'}', (
        tester,
      ) async {
        final s = server(features: ['autoAccept'])
          ..data['events'] = [stored(everyone: everyone)];
        final c = await openEditor(
          tester,
          s,
          (c) => EventEditorScreen(controller: c, event: c.events.single),
        );
        await enterField(tester, 'Titel', 'Durchlauf Akt 1');
        await expectSent(tester, c, s, save, {
          ...stored(everyone: everyone),
          'action': 'event.save',
          'title': 'Durchlauf Akt 1',
          'push': false,
        });
      });
    }
  });

  group('poll', () {
    final save = find.widgetWithText(FilledButton, 'Speichern');

    testWidgets('new', (tester) async {
      final s = server(features: ['pollPush', 'pollMultiSelect']);
      final c = await openEditor(
        tester,
        s,
        (c) => PollEditorScreen(controller: c),
      );
      await enterField(tester, 'Frage', 'Wann grillen wir?');
      await enterField(tester, 'Antwort 1', 'Freitag');
      await enterField(tester, 'Antwort 2', 'Samstag');
      await expectSent(tester, c, s, save, {
        'action': 'poll.save',
        'id': null,
        'version': null,
        'title': 'Wann grillen wir?',
        'description': '',
        'anonymous': true,
        'roleIds': [],
        'personIds': [],
        'productionIds': [],
        'allowMultiple': false,
        'options': [
          {'label': 'Freitag'},
          {'label': 'Samstag'},
        ],
        'closesAt': null,
        'push': true,
      });
    });

    for (final everyone in [false, true]) {
      testWidgets('changed, for ${everyone ? 'everyone' : 'a selection'}', (
        tester,
      ) async {
        final s = server(features: ['pollPush', 'pollMultiSelect'])
          ..data['polls'] = [
            {
              'id': 'p',
              'version': 3,
              'title': 'Essen?',
              'description': 'Für die Premierenfeier.',
              'anonymous': false,
              'allowMultiple': true,
              'roleIds': everyone ? [] : ['role-1'],
              'personIds': everyone ? [] : [3],
              'productionIds': everyone ? [] : [play],
              'closesAt': '2030-01-02T19:30:00.000Z',
              'participantCount': 1,
              'options': [
                {'id': 'a', 'label': 'Pizza', 'votes': 1},
                {'id': 'b', 'label': 'Salat', 'votes': 0},
                {'id': 'c', 'label': 'Suppe', 'votes': 0},
              ],
            },
          ];
        final c = await openEditor(
          tester,
          s,
          (c) => PollEditorScreen(controller: c, poll: c.polls.single),
        );
        await enterField(tester, 'Frage', 'Was essen wir?');
        await expectSent(tester, c, s, save, {
          'action': 'poll.save',
          'id': 'p',
          'version': 3,
          'title': 'Was essen wir?',
          'description': 'Für die Premierenfeier.',
          'anonymous': false,
          'roleIds': everyone ? [] : ['role-1'],
          'personIds': everyone ? [] : [3],
          'productionIds': everyone ? [] : [play],
          'allowMultiple': true,
          'options': [
            {'id': 'a', 'label': 'Pizza'},
            {'id': 'b', 'label': 'Salat'},
            {'id': 'c', 'label': 'Suppe'},
          ],
          'closesAt': '2030-01-02T19:30:00.000Z',
        });
      });
    }
  });

  group('slot pool', () {
    final save = find.text('Speichern');

    testWidgets('new', (tester) async {
      final s = server();
      final c = await openEditor(
        tester,
        s,
        (c) => SlotPoolEditorScreen(controller: c),
      );
      await enterField(tester, 'Titel', 'Fototermin');
      await tester.tap(find.byKey(const ValueKey('slot-minutes')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('60 Minuten').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Zeitfenster hinzufügen'));
      await tester.pumpAndSettle(const Duration(seconds: 5));
      await expectSent(tester, c, s, save, {
        'action': 'slotPool.save',
        'id': null,
        'version': null,
        'title': 'Fototermin',
        'description': '',
        'place': 'Kolpingheim',
        'type': 'other',
        'roleIds': [],
        'personIds': [],
        'productionIds': [],
        'slots': [
          for (final hour in [10, 11])
            {
              'startsAt': utc(DateTime(2026, 9, 13, hour)),
              'endsAt': utc(DateTime(2026, 9, 13, hour + 1)),
              'capacity': 1,
            },
        ],
      });
    });

    for (final everyone in [false, true]) {
      testWidgets('changed, for ${everyone ? 'everyone' : 'a selection'}', (
        tester,
      ) async {
        final slots = [
          {
            'id': 's1',
            'startsAt': '2026-09-19T08:00:00.000Z',
            'endsAt': '2026-09-19T08:15:00.000Z',
            'capacity': 2,
          },
          {
            'id': 's2',
            'startsAt': '2026-09-20T08:00:00.000Z',
            'endsAt': '2026-09-20T08:45:00.000Z',
            'capacity': 5,
          },
        ];
        final s = server()
          ..data['slotPools'] = [
            {
              'id': 'pool',
              'version': 4,
              'title': 'Anprobe',
              'description': 'Bitte pünktlich.',
              'place': 'Fundus',
              'type': 'costume',
              'roleIds': everyone ? [] : ['role-2'],
              'personIds': everyone ? [] : [5],
              'productionIds': everyone ? [] : [play],
              'slots': [
                for (final slot in slots) {...slot, 'booked': 1, 'people': []},
              ],
            },
          ];
        final c = await openEditor(
          tester,
          s,
          (c) => SlotPoolEditorScreen(controller: c, pool: c.slotPools.single),
        );
        await enterField(tester, 'Titel', 'Kostümanprobe');
        await expectSent(tester, c, s, save, {
          'action': 'slotPool.save',
          'id': 'pool',
          'version': 4,
          'title': 'Kostümanprobe',
          'description': 'Bitte pünktlich.',
          'place': 'Fundus',
          'type': 'costume',
          'roleIds': everyone ? [] : ['role-2'],
          'personIds': everyone ? [] : [5],
          'productionIds': everyone ? [] : [play],
          'slots': slots,
        });
      });
    }
  });

  testWidgets('form changed', (tester) async {
    final template = {
      'id': 'f',
      'version': 2,
      'title': 'Anmeldung',
      'description': 'Für die Freizeit.',
      'fields': [
        {'id': 'n', 'type': 'text', 'label': 'Name', 'required': true},
        {
          'id': 'z',
          'type': 'choice',
          'label': 'Zimmer',
          'required': false,
          'options': ['Einzel', 'Doppel'],
        },
      ],
      'signatureRequired': true,
      'confirmationText': 'Alles stimmt.',
      'deleteAfter': '2027-03-01',
    };
    final s = server(features: ['forms']);
    final c = await openEditor(
      tester,
      s,
      (c) => FormEditorScreen(controller: c, template: template),
    );
    await enterField(tester, 'Formularname', 'Anmeldung 2027');
    await expectSent(tester, c, s, find.text('Formular speichern'), {
      ...template,
      'action': 'form.save',
      'title': 'Anmeldung 2027',
    });
  });

  group('message', () {
    for (final everyone in [true, false]) {
      testWidgets('to ${everyone ? 'everyone' : 'a selection'}', (
        tester,
      ) async {
        final s = server();
        final c = await openEditor(
          tester,
          s,
          (c) => MessageComposerScreen(controller: c),
        );
        await enterField(tester, 'Betreff', 'Fest');
        await enterField(tester, 'Nachricht', 'Bitte eintragen.');
        if (!everyone) {
          await tester.tap(find.text('Auswahl'));
          await tester.pumpAndSettle();
          await chooseRole(tester, 'Technik');
        }
        await expectSent(tester, c, s, find.byType(FilledButton).last, {
          'action': 'message.send',
          'title': 'Fest',
          'body': 'Bitte eintragen.',
          'link': '',
          'linkLabel': '',
          'audience': everyone ? 'all' : 'selected',
          'roleIds': everyone ? [] : ['role-3'],
          'recipientPersonIds': [],
          'productionIds': [],
          'push': true,
        }, confirm: 'Veröffentlichen');
      });
    }
  });

  testWidgets('push', (tester) async {
    final s = server();
    s.override = (request) => request.url.path.contains('/admin/push')
        ? Future.value(
            jsonResponse({'configured': true, 'devices': [], 'jobs': []}),
          )
        : null;
    final c = await openEditor(
      tester,
      s,
      (c) => PushAdminScreen(controller: c),
    );
    await enterField(tester, 'Titel', 'Später');
    await enterField(tester, 'Text', 'Probe beginnt um 20 Uhr.');
    await expectSent(tester, c, s, find.byType(FilledButton).last, {
      'action': 'push.send',
      'title': 'Später',
      'body': 'Probe beginnt um 20 Uhr.',
      'audience': 'all',
      'roleIds': [],
      'recipientPersonIds': [],
      'productionIds': [],
    }, confirm: 'Senden');
  });
}

/// Signs in and opens [screen] on top of another page, so that it can close
/// itself after saving.
Future<AppController> openEditor(
  WidgetTester tester,
  TestServer server,
  Widget Function(AppController) screen, {
  Size size = const Size(1000, 6000),
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = server.controller();
  await signIn(controller);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => screen(controller)),
            ),
            child: const Text('öffnen'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('öffnen'));
  await tester.pumpAndSettle();
  return controller;
}

/// Types into the field with this [label].
Future<void> enterField(WidgetTester tester, String label, String text) async {
  await tester.enterText(find.widgetWithText(TextField, label), text);
  await tester.pump();
}

/// Whether the save button with this [label] can be pressed.
bool canSave(WidgetTester tester, String label) =>
    tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, label))
        .onPressed !=
    null;

/// Chooses a role once „Auswahl“ is on.
Future<void> chooseRole(WidgetTester tester, String role) async {
  await tester.tap(find.widgetWithText(FilterChip, role));
  await tester.pumpAndSettle();
}

/// Opens a collapsed row of „Weitere Angaben“; one that is open stays so.
Future<void> openDetail(WidgetTester tester, String title) async {
  final row = find.descendant(
    of: find.widgetWithText(EditorDetail, title),
    matching: find.byType(SheetRow),
  );
  if (tester.widget<SheetRow>(row).expanded == true) return;
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

/// What a row of „Weitere Angaben“ says while it is closed.
String detailValue(WidgetTester tester, String title) => tester
    .widget<SheetRow>(
      find.descendant(
        of: find.widgetWithText(EditorDetail, title),
        matching: find.byType(SheetRow),
      ),
    )
    .subtitle!;

/// Switches an [AudienceField] to „Auswahl“ and picks the plays, roles or
/// people with these [names].
Future<void> chooseAudience(WidgetTester tester, List<String> names) async {
  final field = find.byType(AudienceField);
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: field, matching: find.text('Auswahl')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Hinzufügen'));
  await tester.pumpAndSettle();
  final picker = find.byType(AudiencePickerScreen);
  for (final name in names) {
    await tester.tap(
      find.descendant(of: picker, matching: find.textContaining(name)).first,
    );
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text('Übernehmen'));
  await tester.pumpAndSettle();
}
