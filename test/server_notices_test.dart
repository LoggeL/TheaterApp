import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/app/shell/server_notices.dart';
import 'package:theater_app/core/app_controller.dart';

import 'app_controller_test.dart'
    show TestServer, jsonResponse, signIn, runningClock;

void main() {
  setUpAll(() => initializeDateFormatting('de'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const notice = {
    'id': 'hinweis-1',
    'title': 'Etwas Neues',
    'points': ['Erster Satz.', 'Zweiter Satz.'],
    'button': 'Alles klar',
    'startsAt': '2026-11-30T23:00:00.000Z',
    'endsAt': '2026-12-24T23:00:00.000Z',
  };

  String path(http.Request request) =>
      request.url.path.replaceFirst(RegExp(r'/$'), '');

  testWidgets(
    'shows the server text once, closes only after a stored confirmation',
    (tester) async {
      final server = TestServer();
      server.data['capabilities'] = {
        'features': ['serverNotices'],
      };
      final confirmed = <String>[];
      var reads = 0, puts = 0;
      server.override = (request) {
        if (path(request).endsWith('/notices')) {
          reads++;
          return Future.value(
            jsonResponse({
              'notices': confirmed.contains('hinweis-1') ? [] : [notice],
            }),
          );
        }
        if (path(request).endsWith('/notices/seen')) {
          puts++;
          final id = (jsonDecode(request.body) as Map)['id'] as String;
          if (puts == 1) {
            return Future.value(jsonResponse({'error': 'Offline'}, 503));
          }
          confirmed.add(id);
          return Future.value(jsonResponse({'notices': []}));
        }
        return null;
      };
      final c = server.controller();
      addTearDown(c.dispose);
      await signIn(c);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final startup = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: ServerNoticeHost(
            controller: c,
            beforeCheck: () => startup.future,
            child: const Scaffold(body: Text('Heute')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Not before the startup dialogs are done.
      expect(reads, 0);
      startup.complete();
      await tester.pumpAndSettle();
      expect(reads, 1);
      expect(find.byKey(const ValueKey('server-notice')), findsOneWidget);
      expect(find.text('Etwas Neues'), findsOneWidget);
      expect(find.text('Erster Satz.'), findsOneWidget);
      expect(find.text('Zweiter Satz.'), findsOneWidget);

      // Neither a tap beside it nor "back" closes it.
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('server-notice')), findsOneWidget);

      // A failed confirmation keeps it open with a hint; the second one closes it.
      await tester.tap(find.text('Alles klar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('nicht gespeichert'), findsOneWidget);
      expect(find.byKey(const ValueKey('server-notice')), findsOneWidget);
      await tester.tap(find.text('Alles klar'));
      await tester.pumpAndSettle();
      expect(confirmed, ['hinweis-1']);
      expect(find.byKey(const ValueKey('server-notice')), findsNothing);

      // Back in the foreground: asked again, nothing comes.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(find.byKey(const ValueKey('server-notice')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a notice that comes later shows on the next check; none '
      'over a pushed page or without the feature', (tester) async {
    final server = TestServer();
    server.data['capabilities'] = {
      'features': ['serverNotices'],
    };
    var due = false, reads = 0;
    server.override = (request) {
      if (path(request).endsWith('/notices')) {
        reads++;
        return Future.value(
          jsonResponse({
            'notices': due ? [notice] : [],
          }),
        );
      }
      return null;
    };
    final c = server.controller(clock: runningClock(tester));
    addTearDown(c.dispose);
    await signIn(c);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: ServerNoticeHost(
          controller: c,
          child: const Scaffold(body: Text('Heute')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.byKey(const ValueKey('server-notice')), findsNothing);

    // Due now, but a page covers the shell: it waits.
    due = true;
    unawaited(
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Lauf')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(ServerNoticeHost.interval);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('server-notice')), findsNothing);
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    await tester.pump(ServerNoticeHost.interval);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('server-notice')), findsOneWidget);
    // With the server's own button label.
    expect(find.text('Alles klar'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    // A server without the feature is never asked.
    server.data['capabilities'] = {'features': <String>[]};
    await c.refresh();
    final before = reads;
    await tester.pumpWidget(
      MaterialApp(
        home: ServerNoticeHost(
          controller: c,
          child: const Scaffold(body: Text('Heute')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(ServerNoticeHost.interval);
    await tester.pumpAndSettle();
    expect(reads, before);
    await tester.pumpWidget(const SizedBox());
  });

  test('ServerNotice.fromJson takes the server text as it is', () {
    final n = ServerNotice.fromJson({
      'id': 'x',
      'title': ' Titel ',
      'points': ['a', '', 3, ' b '],
    })!;
    expect(n.title, 'Titel');
    expect(n.points, ['a', '3', 'b']);
    expect(n.button, isNull);
    expect(ServerNotice.fromJson({'id': '', 'title': 'T'}), isNull);
    expect(ServerNotice.fromJson({'id': 'x'}), isNull);
    expect(ServerNotice.fromJson('kaputt'), isNull);
  });
}
