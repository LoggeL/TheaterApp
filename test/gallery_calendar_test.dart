import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/features/galleries/galleries.dart';

import 'app_controller_test.dart' show TestServer, signIn, jsonResponse;

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  test(
    'calendar uses Monday-first civil days across leap months and year boundaries',
    () {
      final feb = calendarDays(DateTime(2028, 2));
      expect(feb.length, 42);
      expect(feb.first.weekday, DateTime.monday);
      expect(feb.where((d) => d.month == 2).length, 29);
      final jan = calendarDays(DateTime(2027, 1));
      expect(jan.first, DateTime(2026, 12, 28));
    },
  );

  test(
    'multi-day rehearsals appear on every occupied day, end midnight is exclusive',
    () {
      final e = TheaterEvent(
        id: 'night',
        title: 'Night',
        startsAt: DateTime(2026, 10, 24, 20),
        endsAt: DateTime(2026, 10, 26),
      );
      expect(eventOnDay(e, DateTime(2026, 10, 24)), true);
      expect(eventOnDay(e, DateTime(2026, 10, 25)), true);
      expect(eventOnDay(e, DateTime(2026, 10, 26)), false);
    },
  );

  test(
    'JSON and binary API retain pagination query without placing bearer tokens in URLs',
    () async {
      final requests = <http.Request>[];
      final api = ApiClient(
        client: MockClient((r) async {
          requests.add(r);
          return r.url.path.contains('/assets/')
              ? http.Response.bytes(
                  [1, 2, 3],
                  200,
                  headers: {'content-type': 'image/jpeg'},
                )
              : jsonResponse({});
        }),
      );
      await api.request(
        'https://example.com',
        'GET',
        '/galleries/g?offset=60&limit=60',
        token: 'private-token',
      );
      final image = await api.binary(
        'https://example.com',
        '/galleries/g/assets/a?size=preview',
        token: 'private-token',
      );
      expect(requests.first.url.path, '/api/mobile/v1/galleries/g/');
      expect(requests.first.url.queryParameters['offset'], '60');
      expect(requests.last.url.queryParameters, {'size': 'preview'});
      expect(requests.last.headers['Authorization'], 'Bearer private-token');
      expect(image.mime, 'image/jpeg');
      expect(
        requests.every(
          (r) =>
              !r.followRedirects && !r.url.toString().contains('private-token'),
        ),
        true,
      );
      api.close();
    },
  );

  group('pictures', () {
    late TestServer server;
    late AppController c;

    /// The requests on their way, by path, and all paths asked for so far.
    late Map<String, Completer<http.Response>> open;
    late List<String> asked;
    http.Response picture([int bytes = 1]) => http.Response.bytes(
      Uint8List(bytes),
      200,
      headers: {'content-type': 'image/webp'},
    );
    void answer(String path, [int bytes = 1]) =>
        open.remove(path)!.complete(picture(bytes));

    setUp(() async {
      server = TestServer();
      open = {};
      asked = [];
      server.override = (r) {
        if (!r.url.path.contains('/media/')) return null;
        final path = r.url.path
            .replaceFirst(ApiClient.pathPrefix, '')
            .replaceFirst(RegExp(r'/$'), '');
        asked.add(path);
        return (open[path] = Completer()).future;
      };
      c = server.controller();
      addTearDown(c.dispose);
      await signIn(c);
    });

    test('load six at a time, those of the newest frame first', () async {
      final first = [for (var i = 0; i < 9; i++) c.mediaBytes('/media/a$i')];
      await pumpEventQueue();
      expect(asked, [for (var i = 0; i < 6; i++) '/media/a$i']);
      final second = [for (var i = 0; i < 2; i++) c.mediaBytes('/media/b$i')];
      // Asked for again: it moves up with them, and still loads only once.
      final again = c.mediaBytes('/media/a8');
      await pumpEventQueue();
      expect(asked, hasLength(6));
      asked.clear();
      // A failure makes room as well, and can be tried again.
      final failed = expectLater(first[0], throwsA(isA<ApiException>()));
      open.remove('/media/a0')!.complete(http.Response('', 500));
      await failed;
      for (var i = 1; i < 6; i++) {
        answer('/media/a$i');
      }
      await pumpEventQueue();
      expect(asked, [
        '/media/b0',
        '/media/b1',
        '/media/a8',
        '/media/a6',
        '/media/a7',
      ]);
      open.keys.toList().forEach(answer);
      await Future.wait([...first.skip(1), ...second, again]);
      expect(c.cachedMedia('/media/a8'), same(await again));
      expect(c.cachedMedia('/media/a0'), isNull);
      asked.clear();
      final retry = c.mediaBytes('/media/a0');
      await pumpEventQueue();
      expect(asked, ['/media/a0']);
      answer('/media/a0');
      await retry;
    });

    test('are dropped when nobody wants them at their turn', () async {
      var shown = true;
      for (var i = 0; i < 6; i++) {
        c.mediaBytes('/media/a$i').ignore();
      }
      final gone = c.mediaBytes('/media/gone', wanted: () => shown);
      final shared = c.mediaBytes('/media/shared', wanted: () => shown);
      final other = c.mediaBytes('/media/shared');
      final dropped = expectLater(gone, throwsA(isA<ApiException>()));
      await pumpEventQueue();
      asked.clear();
      shown = false;
      answer('/media/a0');
      answer('/media/a1');
      await dropped;
      await pumpEventQueue();
      expect(asked, ['/media/shared']);
      answer('/media/shared');
      expect(await shared, same(await other));
      // Shown again, it loads like any other.
      shown = true;
      final back = c.mediaBytes('/media/gone', wanted: () => shown);
      await pumpEventQueue();
      expect(asked.last, '/media/gone');
      answer('/media/gone');
      await back;
    });

    test('stay in memory by their size, not by their number', () async {
      Future<void> load(String path, int bytes) async {
        final picture = c.mediaBytes(path);
        await pumpEventQueue(times: 5);
        answer(path, bytes);
        await picture;
      }

      for (var i = 0; i < 100; i++) {
        await load('/media/small$i', 10);
      }
      expect(c.cachedMedia('/media/small0'), isNotNull);
      const quarter = AppController.mediaCacheBytes ~/ 4;
      for (var i = 0; i < 4; i++) {
        await load('/media/big$i', quarter);
      }
      // The oldest went; small0 was looked at last.
      expect(c.cachedMedia('/media/small1'), isNull);
      expect(c.cachedMedia('/media/big0'), isNotNull);
      await load('/media/big4', quarter);
      expect(c.cachedMedia('/media/big1'), isNull);
      expect(c.cachedMedia('/media/big0'), isNotNull);
      expect(c.cachedMedia('/media/big4'), isNotNull);
    });

    test('a download does not wait for them', () async {
      for (var i = 0; i < 8; i++) {
        c.mediaBytes('/media/a$i').ignore();
      }
      final file = c.mediaBytes('/media/original', cache: false);
      await pumpEventQueue();
      expect(asked.last, '/media/original');
      answer('/media/original');
      await file;
      expect(c.cachedMedia('/media/original'), isNull);
    });

    test('of another account do not hold up the new one', () async {
      final old = [for (var i = 0; i < 8; i++) c.mediaBytes('/media/a$i')];
      final rejected = [
        for (final picture in old)
          expectLater(
            picture,
            throwsA(
              isA<ApiException>().having((e) => e.statusCode, 'status', 401),
            ),
          ),
      ];
      await pumpEventQueue();
      final late = {...open};
      server.userId = 'member-b';
      await c.login(
        email: 'other@example.invalid',
        password: 'secret-long-password',
        baseUrl: 'https://theater.example.invalid',
      );
      asked.clear();
      final own = c.mediaBytes('/media/a0');
      await pumpEventQueue();
      expect(asked, ['/media/a0']);
      answer('/media/a0', 3);
      expect((await own).bytes, hasLength(3));
      for (final request in late.values) {
        request.complete(picture());
      }
      await Future.wait(rejected);
      // The waiting ones never went out, and nothing old was kept.
      expect(asked, ['/media/a0']);
      expect(c.cachedMedia('/media/a0')!.bytes, hasLength(3));
      expect(c.cachedMedia('/media/a1'), isNull);
    });
  });

  test('late image fetch cannot populate a new account session', () async {
    final server = TestServer(),
        gate = Completer<http.Response>(),
        requested = Completer<void>();
    server.override = (r) {
      if (r.url.path.contains('/media/')) {
        requested.complete();
        return gate.future;
      }
      return null;
    };
    final c = server.controller();
    await signIn(c);
    final pending = c.mediaBytes('/media/old');
    final rejected = expectLater(pending, throwsA(isA<ApiException>()));
    await requested.future;
    await c.logout();
    gate.complete(
      http.Response.bytes([1], 200, headers: {'content-type': 'image/webp'}),
    );
    await rejected;
    c.dispose();
  });

  testWidgets(
    'gallery pagination opens and advances lightbox without exposing forbidden downloads',
    (tester) async {
      final server = TestServer();
      final offsets = <String>[];
      final transparent = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==',
      );
      server.override = (r) {
        if (r.url.path.contains('/assets/')) {
          return Future.value(
            http.Response.bytes(
              transparent,
              200,
              headers: {'content-type': 'image/png'},
            ),
          );
        }
        if (r.url.path.endsWith('/galleries/g/')) {
          final offset = int.parse(r.url.queryParameters['offset']!);
          offsets.add('$offset');
          return Future.value(
            jsonResponse({
              'gallery': {'id': 'g', 'title': 'Probenbilder'},
              'assets': List.generate(
                offset == 0 ? 60 : 1,
                (i) => {
                  'id': '${offset + i}',
                  'path': '/galleries/g/assets/${offset + i}',
                  'previewPath':
                      '/galleries/g/assets/${offset + i}?size=preview',
                  'type': 'IMAGE',
                  'canDownload': false,
                },
              ),
              'nextOffset': offset == 0 ? 60 : null,
              'total': 61,
            }),
          );
        }
        return null;
      };
      final c = server.controller();
      await signIn(c);
      await tester.pumpWidget(
        MaterialApp(
          home: GalleryScreen(
            controller: c,
            gallery: const {'id': 'g', 'title': 'Probenbilder'},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('61 Aufnahmen'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Aufnahme 1 öffnen'));
      await tester.pumpAndSettle();
      expect(find.text('1 / 61'), findsOneWidget);
      expect(find.byTooltip('Original herunterladen'), findsNothing);
      await tester.tap(find.byTooltip('Nächstes Bild'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 61'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -8000));
      await tester.pumpAndSettle();
      expect(offsets, contains('60'));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
}
