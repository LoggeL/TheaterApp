import 'dart:ui' show Picture;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/shell/app_navigation.dart';
import 'package:theater_app/app/shell/status_banners.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/main.dart';
import 'package:theater_app/shared/navigation.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show signIn;
import 'messages_test.dart' show message;
import 'probentag_fixture.dart';

const _tabs = ['Heute', 'Termine', 'Drehbuch', 'Post', 'Ich'];

/// The five sections of an admin with more in every list than fits, offline
/// with an answer that waits.
Future<AppController> _pump(WidgetTester tester) async {
  tester.view
    ..padding = const FakeViewPadding(top: 47, bottom: 34)
    ..viewPadding = const FakeViewPadding(top: 47, bottom: 34);
  final server = ensembleServer();
  server.data['messages'] = [
    for (var i = 0; i < 30; i++) message('m$i', 'Mitteilung $i'),
  ];
  server.data['events'] = [
    ...server.data['events'] as List,
    for (var i = 0; i < 40; i++)
      eventJson('e$i', 'Probe $i', Duration(days: 5 + i)),
  ];
  server.data['productions'] = [
    ...server.data['productions'] as List,
    for (var i = 0; i < 16; i++)
      <String, dynamic>{'id': 'p$i', 'title': 'Stück $i', 'active': true},
  ];
  final c = server.controller();
  await signIn(c);
  await tester.pumpWidget(
    TheaterApp(controller: c, enableDeviceServices: false),
  );
  await tester.pumpAndSettle();
  server.offline = true;
  await c.respond('naechste', 'yes');
  await tester.pumpAndSettle();
  expect(c.isOffline, isTrue);
  return c;
}

Future<void> _open(WidgetTester tester, String label) async {
  final wide = find.byType(AppNavigationRail).evaluate().isNotEmpty;
  await tester.tap(
    find.descendant(
      of: find.byType(wide ? AppNavigationRail : AppNavigationBar),
      matching: find.text(label),
    ),
  );
  await tester.pumpAndSettle();
}

/// The list of the section that shows.
ScrollPosition _list(WidgetTester tester) => tester
    .stateList<ScrollableState>(
      find.descendant(
        of: find.byType(StagePage),
        matching: find.byType(Scrollable),
      ),
    )
    .firstWhere((s) => s.position.axis == Axis.vertical)
    .position;

/// What is painted for the head; painting it again makes new pictures.
List<Picture> _pictures(WidgetTester tester) {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find
        .ancestor(
          of: find.byType(StageHeader),
          matching: find.byType(RepaintBoundary),
        )
        .first,
  );
  final pictures = <Picture>[];
  void visit(Layer? layer) {
    if (layer is PictureLayer) pictures.add(layer.picture!);
    if (layer is ContainerLayer) {
      for (var c = layer.firstChild; c != null; c = c.nextSibling) {
        visit(c);
      }
    }
  }

  visit(boundary.debugLayer);
  expect(pictures, isNotEmpty);
  return pictures;
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadRoboto();
  });

  final actions = <String, List<String>>{
    'Heute': [],
    'Termine': ['Kalender', 'Termin anlegen', 'Weitere Optionen'],
    'Drehbuch': [],
    'Post': ['Neu erstellen'],
    'Ich': [],
  };

  for (final (name, size, scale) in [
    ('a phone', const Size(390, 700), 1.0),
    ('a phone on its side', const Size(780, 360), 1.0),
    ('a small phone with large text', const Size(320, 640), 2.0),
  ]) {
    testWidgets('on $name the head stays while its list scrolls', (
      tester,
    ) async {
      setDevice(tester, size, textScale: scale);
      final c = await _pump(tester);
      for (final tab in _tabs) {
        await _open(tester, tab);
        final head = find.byType(StageHeader);
        final before = tester.getRect(head);
        final list = _list(tester);
        expect(list.maxScrollExtent, greaterThan(100), reason: tab);
        // The list keeps most of what is between the head and the tabs.
        final bar = tester.getRect(find.byType(AppNavigationBar));
        expect(
          list.viewportDimension,
          greaterThan((bar.top - 47) * .6),
          reason: '$tab: $before',
        );
        list.jumpTo(list.maxScrollExtent.clamp(0, 900));
        await tester.pumpAndSettle();
        expect(tester.getRect(head), before, reason: tab);
        expect(find.byType(SyncStatusButton).hitTestable(), findsOneWidget);
        expect(find.byType(AdminShortcutButton).hitTestable(), findsOneWidget);
        for (final action in actions[tab]!) {
          expect(
            find.byTooltip(action).hitTestable(),
            findsOneWidget,
            reason: action,
          );
        }
        // Nothing of the list shows above its own edge.
        final top = tester.getTopLeft(
          find.ancestor(
            of: find.byWidgetPredicate((w) => w is Viewport),
            matching: find.byType(RefreshIndicator),
          ),
        );
        expect(top.dy, greaterThanOrEqualTo(before.bottom - .5), reason: tab);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    });
  }

  testWidgets('scrolling neither builds nor paints the head', (tester) async {
    setDevice(tester, const Size(390, 700));
    final c = await _pump(tester);
    for (final tab in _tabs) {
      await _open(tester, tab);
      final painted = _pictures(tester);
      final built = <Type>{};
      debugOnRebuildDirtyWidget = (element, _) =>
          built.add(element.widget.runtimeType);
      try {
        await tester.dragFrom(const Offset(195, 450), const Offset(0, -300));
        await tester.pumpAndSettle();
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(_list(tester).pixels, greaterThan(100), reason: tab);
      final pictures = _pictures(tester);
      expect(pictures.length, painted.length, reason: tab);
      for (final (i, picture) in pictures.indexed) {
        expect(picture, same(painted[i]), reason: tab);
      }
      for (final type in [StagePage, StageHeader, StageHeaderScope]) {
        expect(built, isNot(contains(type)), reason: tab);
      }
    }
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('the active tab brings its list back to the start', (
    tester,
  ) async {
    setDevice(tester, const Size(390, 700));
    final c = await _pump(tester);
    for (final tab in _tabs) {
      await _open(tester, tab);
      final list = _list(tester)..jumpTo(_list(tester).maxScrollExtent);
      await tester.pumpAndSettle();
      expect(list.pixels, greaterThan(100), reason: tab);
      await _open(tester, tab);
      expect(_list(tester).pixels, 0, reason: tab);
    }
    // Another tab leaves the list where it was.
    await _open(tester, 'Termine');
    _list(tester).jumpTo(300);
    await _open(tester, 'Post');
    await _open(tester, 'Termine');
    expect(_list(tester).pixels, 300);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('from a page above, a tab first returns to the list as it was', (
    tester,
  ) async {
    setDevice(tester, const Size(1200, 700));
    final c = await _pump(tester);
    await _open(tester, 'Ich');
    final list = _list(tester)..jumpTo(100);
    await tester.pumpAndSettle();
    openPage(
      tester.element(find.byType(StagePage)),
      const Scaffold(body: Text('leer')),
    );
    await tester.pumpAndSettle();
    await _open(tester, 'Ich');
    expect(find.text('leer'), findsNothing);
    expect(list.pixels, 100);
    await _open(tester, 'Ich');
    expect(list.pixels, 0);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
}
