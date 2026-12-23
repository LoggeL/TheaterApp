import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/deep_links.dart';
import 'package:theater_app/app/shell/app_navigation.dart';
import 'package:theater_app/app/shell/app_section.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/device_services.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/forms/ui/form_response_screen.dart';
import 'package:theater_app/features/messages/messages.dart';
import 'package:theater_app/features/messages/ui/widgets/post_digest.dart';
import 'package:theater_app/features/polls/polls.dart';
import 'package:theater_app/features/slots/slots.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, jsonResponse;
import 'app_controller_test.dart' as base show signIn;
import 'communication_test.dart' show app, goBack, poll, serverAs, signedIn;
import 'messages_test.dart' show message;

JsonMap formMessage(
  String id,
  String title, {
  String? formTitle,
  String? deleteAfter,
  String? submittedAt,
}) => message(
  id,
  title,
  read: true,
  extra: {
    'addressedToMe': true,
    'form': {
      'id': 'template',
      'version': 1,
      'title': formTitle ?? title,
      'confirmationText': 'Stimmt so.',
      'deleteAfter': deleteAfter,
      'fields': <JsonMap>[],
    },
    'myFormSubmittedAt': submittedAt,
  },
);

JsonMap slotPool(String id, String title, {String? myBooking}) => {
  'id': id,
  'title': title,
  'addressedToMe': true,
  'myBooking': myBooking,
  'slots': [
    {
      'id': 'early',
      'startsAt': '2026-09-19T08:00:00Z',
      'endsAt': '2026-09-19T08:20:00Z',
      'capacity': 2,
    },
  ],
};

TestServer memberServer({
  List<JsonMap> messages = const [],
  List<JsonMap> polls = const [],
  List<JsonMap> slotPools = const [],
}) => serverAs(role: 'member', personId: 1)
  ..data['messages'] = messages
  ..data['polls'] = polls
  ..data['slotPools'] = slotPools;

Finder chip(String label) =>
    find.descendant(of: find.byType(ChoiceChip), matching: find.text(label));

Future<void> showPost(WidgetTester tester, AppController controller) async {
  await tester.pumpWidget(
    app(Scaffold(body: CommunicationScreen(controller: controller))),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('everything to answer comes first, the nearest deadline on top', (
    tester,
  ) async {
    final server = memberServer(
      messages: [
        message('m', 'Heizung läuft', read: true),
        formMessage(
          'f',
          'Bitte ausfüllen',
          formTitle: 'Größenabfrage',
          deleteAfter: '2026-09-25',
        ),
      ],
      polls: [
        poll('open', 'Welche Farbe?'),
        // Six in the evening wherever the test runs.
        poll(
          'soon',
          'Welches Essen?',
          closesAt: DateTime(2026, 9, 13, 18).toUtc().toIso8601String(),
        ),
        poll('done', 'Schon beantwortet', choice: 'a'),
        poll('over', 'Längst vorbei', closed: true),
      ],
      slotPools: [slotPool('s', 'Kostümanprobe')],
    );
    await showPost(tester, await signedIn(tester, server));
    expect(find.text('Wartet auf dich 4', findRichText: true), findsOneWidget);
    expect(find.text('4 zu beantworten'), findsOneWidget);
    final tops = [
      for (final title in [
        'Welches Essen?',
        'Kostümanprobe',
        'Größenabfrage',
        'Welche Farbe?',
        'Heute',
        'Heizung läuft',
      ])
        top(tester, title),
    ];
    expect(tops, [...tops]..sort());
    expect(find.text('Abstimmung · bis morgen, 18:00'), findsOneWidget);
    // The day of deletion itself no longer takes answers.
    expect(find.text('Formular · bis Do. 24. Sept.'), findsOneWidget);
    // Answered and ended polls step back, but are one tap away.
    expect(find.text('Schon beantwortet'), findsNothing);
    expect(find.text('Längst vorbei'), findsNothing);
    await tester.tap(chip('Abstimmungen'));
    await tester.pumpAndSettle();
    expect(top(tester, 'Läuft noch'), lessThan(top(tester, 'Beendet')));
    expect(find.text('Schon beantwortet'), findsOneWidget);
    expect(find.text('Längst vorbei'), findsOneWidget);
  });

  testWidgets('many tasks leave the messages in reach', (tester) async {
    final server = memberServer(
      messages: [message('m', 'Heizung läuft', read: true)],
      polls: [for (var i = 1; i <= 7; i++) poll('p$i', 'Frage $i')],
    );
    await showPost(tester, await signedIn(tester, server));
    expect(find.textContaining(RegExp(r'^Frage \d')), findsNWidgets(4));
    expect(find.text('Heizung läuft'), findsOneWidget);
    await tester.tap(find.text('Alle 7 zeigen'));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^Frage \d')), findsNWidgets(7));
    expect(find.textContaining('zeigen'), findsNothing);
  });

  testWidgets('each task opens its page and leaves once it is answered', (
    tester,
  ) async {
    final form = formMessage('f', 'Größenabfrage');
    final server = memberServer(
      messages: [form],
      polls: [poll('p', 'Welche Farbe?')],
      slotPools: [slotPool('s', 'Kostümanprobe')],
    );
    final snapshot = server.override!;
    server.override = (request) =>
        request.url.path.contains('/forms/messages/f')
        ? Future.value(
            jsonResponse({
              'form': form['form'],
              'mySubmission': null,
              'submissionGeneration': 0,
              'addressedToMe': true,
            }),
          )
        : snapshot(request);
    final controller = await signedIn(tester, server);
    await showPost(tester, controller);
    Finder task(String id) => find.byKey(ValueKey('task-$id'));

    await tester.tap(task('s'));
    await tester.pumpAndSettle();
    expect(find.byType(SlotPoolScreen), findsOneWidget);
    await goBack(tester);

    await tester.tap(task('f'));
    await tester.pumpAndSettle();
    expect(find.byType(FormResponseScreen), findsOneWidget);
    // Handed in meanwhile: coming back brings the new state.
    server.data['messages'] = [
      formMessage('f', 'Größenabfrage', submittedAt: '2026-09-12T10:00:00Z'),
    ];
    await goBack(tester);
    expect(task('f'), findsNothing);

    // Offline the vote is kept for later and counts as answered here.
    server.offline = true;
    await tester.tap(task('p'));
    await tester.pumpAndSettle();
    expect(find.byType(PollDetailScreen), findsOneWidget);
    await tester.tap(find.text('Ja'));
    await tester.pumpAndSettle();
    await goBack(tester);
    expect(task('p'), findsNothing);
    expect(task('s'), findsOneWidget);

    await tester.tap(chip('Abstimmungen'));
    await tester.pumpAndSettle();
    expect(find.text('Abgestimmt'), findsOneWidget);
    await tester.tap(chip('Formulare'));
    await tester.pumpAndSettle();
    expect(find.text('Keine offenen Formulare'), findsOneWidget);
    expect(find.text('Erledigt'), findsOneWidget);
    expect(find.text('Abgegeben'), findsOneWidget);
    await tester.tap(chip('Terminfinder'));
    await tester.pumpAndSettle();
    expect(find.text('Zeit wählen'), findsOneWidget);
  });

  testWidgets('a poll that ends while the list is open leaves the tasks', (
    tester,
  ) async {
    var now = fixedNow;
    final server = memberServer(
      polls: [
        poll(
          'p',
          'Welches Essen?',
          closesAt: fixedNow
              .add(const Duration(minutes: 5))
              .toUtc()
              .toIso8601String(),
        ),
      ],
    );
    final controller = AppController(
      apiClient: ApiClient(client: MockClient(server.handle)),
      localStore: MemoryLocalStore(),
      credentialStore: MemoryCredentialStore(),
      clock: () => now,
    );
    addTearDown(controller.dispose);
    await base.signIn(controller);
    await showPost(tester, controller);
    expect(find.text('Welches Essen?'), findsOneWidget);
    now = now.add(const Duration(minutes: 5, seconds: 1));
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Welches Essen?'), findsNothing);
    expect(find.text('Nachrichten der Theaterleitung'), findsOneWidget);
    await tester.tap(chip('Abstimmungen'));
    await tester.pumpAndSettle();
    expect(find.text('Beendet'), findsOneWidget);
    expect(find.text('Noch nicht abgestimmt'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Terminfinder show only for people who are invited', (
    tester,
  ) async {
    final server = memberServer(messages: [message('m', 'Heizung läuft')]);
    final controller = await signedIn(tester, server);
    await showPost(tester, controller);
    expect(chip('Terminfinder'), findsNothing);
    server.data['slotPools'] = [
      slotPool('s', 'Kostümanprobe', myBooking: 'early'),
    ];
    await controller.refresh();
    await tester.pumpAndSettle();
    // Chosen already: nothing to do, but the time can be looked up.
    expect(find.text('1 ungelesene Mitteilung'), findsOneWidget);
    await tester.tap(chip('Terminfinder'));
    await tester.pumpAndSettle();
    expect(find.text('Keine Zeit zu wählen'), findsOneWidget);
    expect(find.textContaining('Deine Zeit: Sa 19.9.'), findsOneWidget);
  });

  testWidgets('members see no way to create, admins one in the header', (
    tester,
  ) async {
    await showPost(tester, await signedIn(tester, memberServer()));
    expect(find.text('Noch keine Mitteilungen'), findsOneWidget);
    expect(find.byTooltip('Neu erstellen'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await showPost(tester, await signedIn(tester, serverAs(personId: 1)));
    expect(find.byTooltip('Neu erstellen'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('the badge of Post counts what waits there, each thing once', (
    tester,
  ) async {
    final server = memberServer(
      messages: [
        message('news', 'Heizung läuft'),
        message('done', 'Schon gelesen', read: true),
        // Unread and with an open form: one thing.
        {...formMessage('both', 'Freizeit'), 'read': false},
        formMessage('form', 'Kostümgrößen'),
        formMessage('sent', 'Abgegeben', submittedAt: '2026-09-01T10:00:00Z'),
      ],
      polls: [
        poll('open', 'Welches Essen?'),
        poll('voted', 'Welche Farbe?', choice: 'a'),
        poll('over', 'Welcher Tag?', closed: true),
      ],
      slotPools: [
        slotPool('choose', 'Kostümanprobe'),
        slotPool('chosen', 'Fototermin', myBooking: 'early'),
      ],
    );
    server.data['events'] = <dynamic>[];
    final controller = await signedIn(tester, server);
    AppDestination tab(AppSection section) =>
        appNavigationDestinations(controller)[section.index];
    final post = tab(AppSection.messages);
    expect(
      post.status,
      '2 ungelesen · 2 Formulare offen · 1 Abstimmung offen · '
      '1 Terminfinder offen',
    );
    // The same as on the page: its tasks, and the unread messages that are
    // not among them.
    final digest = PostDigest.of(controller);
    final waiting = {
      for (final task in digest.tasks) task.id,
      for (final entry in digest.messages.entries)
        if (entry.unread) entry.id,
    };
    expect(waiting, {'both', 'form', 'open', 'choose', 'news'});
    expect(post.count, waiting.length);
    // The Terminfinder waits in Post only.
    expect(tab(AppSection.schedule).count, 0);

    // Everything answered and read: no badge.
    server.data
      ..['messages'] = [message('done', 'Schon gelesen', read: true)]
      ..['polls'] = [poll('voted', 'Welche Farbe?', choice: 'a')]
      ..['slotPools'] = [slotPool('c', 'Fototermin', myBooking: 'early')];
    await controller.refresh();
    expect(tab(AppSection.messages).count, 0);
    expect(tab(AppSection.messages).status, isEmpty);
  });

  testWidgets('a notification about a Terminfinder still leads to Termine', (
    tester,
  ) async {
    final server = memberServer(slotPools: [slotPool('s', 'Kostümanprobe')]);
    final controller = await signedIn(tester, server);
    final navigator = GlobalKey<NavigatorState>();
    final messenger = GlobalKey<ScaffoldMessengerState>();
    final selection = ValueNotifier(AppSection.today.index);
    addTearDown(selection.dispose);
    await tester.pumpWidget(
      AppNavigationScope(
        selection: selection,
        controller: controller,
        child: MaterialApp(
          navigatorKey: navigator,
          scaffoldMessengerKey: messenger,
          theme: StageTheme.build(Brightness.light),
          home: const Scaffold(body: Text('Start')),
        ),
      ),
    );
    DeepLinkRouter(
      controller: controller,
      navigator: navigator,
      messenger: messenger,
      isMounted: () => true,
    ).handle(const AppTarget('slots', 's'));
    await tester.pumpAndSettle();
    expect(selection.value, AppSection.schedule.index);
    expect(find.byType(SlotPoolScreen), findsOneWidget);
    expect(postFilterOf(controller).value, PostFilter.all);
  });

  testWidgets('losing the connection leaves the list as it was built', (
    tester,
  ) async {
    final server = memberServer(messages: [message('m', 'Heizung läuft')]);
    final controller = await signedIn(tester, server);
    await showPost(tester, controller);
    final scroll = find.byType(CustomScrollView);
    final before = tester.widget(scroll), version = controller.dataVersion;
    var told = 0;
    controller.addListener(() => told++);
    server.offline = true;
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(told, greaterThan(0));
    expect(controller.dataVersion, version);
    expect(tester.widget(scroll), same(before));
    server
      ..offline = false
      ..data['messages'] = [message('m2', 'Neue Probe')];
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Neue Probe'), findsOneWidget);
    expect(find.text('Heizung läuft'), findsNothing);
  });

  for (final brightness in Brightness.values) {
    testWidgets('large text on a small ${brightness.name} phone fits', (
      tester,
    ) async {
      const long = 'Donaudampfschifffahrtsgesellschaftskapitänsmütze';
      final server = memberServer(
        messages: [
          message(
            'm',
            '$long für alle',
            extra: {
              'body': 'https://theater.example.org/$long/$long?seite=2 $long',
              'link': 'https://theater.example.org/$long',
              'linkLabel': 'Zur $long',
            },
          ),
          formMessage('f', long, formTitle: '$long bestellen'),
          formMessage('g', long, submittedAt: '2026-09-12T10:00:00Z'),
        ],
        polls: [
          poll('p', '$long?', closesAt: '2026-10-01T18:00:00Z'),
          poll('q', long, choice: 'a'),
        ],
        slotPools: [
          slotPool('s', long),
          slotPool('t', long, myBooking: 'early'),
        ],
      );
      final controller = await signedIn(
        tester,
        server,
        size: const Size(320, 640),
      );
      Future<void> show(Widget page) async {
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: StageTheme.build(brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: page,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -4000),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      for (final filter in PostFilter.values) {
        postFilterOf(controller).value = filter;
        await show(Scaffold(body: CommunicationScreen(controller: controller)));
      }
      await show(
        MessageDetailScreen(
          controller: controller,
          message: controller.messages.first,
        ),
      );
      await show(PollDetailScreen(controller: controller, pollId: 'p'));
      await show(MessagesScreen(controller: controller));
      await show(PollsScreen(controller: controller));
    });
  }
}
