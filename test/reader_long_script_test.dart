import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/features/scripts/scripts.dart';
import 'package:theater_app/features/scripts/ui/widgets/cue_card.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;

const _id = DemoData.mainProductionId;
const _roles = ['VIKTORIA', 'KRANICH', 'JOSEFINE', 'EMIL', 'LOTTE'];
const _cues = 1600, _perScene = 80;
const _words =
    'Wir haben den Brief aus dem Salon nie wieder gesehen und niemand hat '
    'das letzte Licht mit eigenen Augen brennen sehen';

String _text(int i) => i % 26 == 5
    ? 'Die Gräfin tritt auf, Nummer $i.'
    : '$i ${_words.substring(0, 20 + (i * 37) % 90)}.';
bool _isDirection(int i) => i % 13 == 5;
bool _isLight(int i) => !_isDirection(i) && i % 17 == 9;

/// A play as long as a real one: 1600 cues of very different length in 20
/// scenes, with stage directions, light cues and microphones.
JsonMap longScript({String revision = 'long', int skip = 0}) => {
  'productionId': _id,
  'revision': revision,
  'roles': [
    for (final role in _roles)
      {
        'id': role,
        'name': role[0] + role.substring(1).toLowerCase(),
        'actor': 'Person $role',
        if (role == 'VIKTORIA') 'directionAliases': ['Gräfin'],
      },
  ],
  'scenes': [
    for (var s = 0; s < _cues ~/ _perScene; s++)
      {'id': 's$s', 'title': 'Bild $s', 'ordinal': s},
  ],
  'cues': [
    for (var i = skip; i < _cues; i++)
      {
        'id': 'c$i',
        'sceneId': 's${i ~/ _perScene}',
        'ordinal': i,
        'category': _isDirection(i)
            ? 'direction'
            : _isLight(i)
            ? 'lighting'
            : 'dialogue',
        if (!_isDirection(i) && !_isLight(i)) ...{
          'role': _roles[(i * 7) % 5],
          'microphone': '${(i * 7) % 5 + 1}',
        },
        'text': _text(i),
      },
  ],
};

void main() {
  late TestServer server;
  late JsonMap script;
  String? focusCueId;
  var sequence = 1;
  List<JsonMap> comments = const [];

  setUp(() {
    script = longScript();
    server = TestServer();
    focusCueId = null;
    sequence = 1;
    comments = const [];
    server.override = (request) {
      final path = request.url.path;
      if (path.endsWith('/script/')) return Future.value(jsonResponse(script));
      if (path.endsWith('/comments/')) {
        return Future.value(jsonResponse({'comments': comments}));
      }
      if (!path.endsWith('/focus/')) return null;
      if (request.method != 'GET') {
        focusCueId = jsonMap(jsonDecode(request.body))['cueId'] as String?;
        sequence++;
      }
      return Future.value(
        jsonResponse({
          'productionId': _id,
          'revision': 'long',
          'cueId': focusCueId,
          'sequence': sequence,
          'canDirect': true,
        }),
      );
    };
  });

  Future<AppController> signedIn(
    WidgetTester tester, {
    Map<String, Object?> reader = const {},
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = server.controller();
    addTearDown(controller.dispose);
    await signIn(controller);
    await controller.loadScript(_id);
    for (final MapEntry(:key, :value) in reader.entries) {
      await controller.setPreference('reader.$_id.$key', value);
    }
    await controller.setPreference(ReaderPreferences.hintCueActionsKey, true);
    return controller;
  }

  Widget app(
    AppController controller, {
    String? sceneId,
    String? cueId,
    double scale = 1,
  }) => MaterialApp(
    theme: StageTheme.build(Brightness.light),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: ScriptReaderScreen(
      controller: controller,
      productionId: _id,
      initialSceneId: sceneId,
      initialCueId: cueId,
    ),
  );

  Future<void> close(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox.shrink());

  Finder cue(int i) => find.byKey(ValueKey('c$i'));
  Finder card(int i) =>
      find.byWidgetPredicate((w) => w is CueCard && w.cue.id == 'c$i');
  double top(WidgetTester tester, int i) => tester.getTopLeft(cue(i)).dy;
  Object? place(AppController controller) =>
      controller.preferences['reader.$_id.lastCueId'];

  group('opening', () {
    testWidgets('builds the text once, right at the last place read', (
      tester,
    ) async {
      final controller = await signedIn(tester, reader: {'lastCueId': 'c900'});
      final built = <String>{};
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget case final CueCard card) built.add(card.cue.id);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      await tester.pumpWidget(app(controller));
      expect(cue(900), findsOneWidget);
      final first = top(tester, 900);
      await tester.pumpAndSettle();
      debugOnRebuildDirtyWidget = null;
      expect(top(tester, 900), first);
      expect(built, isNot(contains('c0')));
      expect(find.widgetWithText(AppBar, 'Bild 11'), findsOneWidget);
      await close(tester);
    });

    testWidgets('begins exactly where a jump to that place ends', (
      tester,
    ) async {
      for (final i in [0, 3, 900, 1597, 1599]) {
        final controller = await signedIn(
          tester,
          reader: {
            'lastCueId': 'c$i',
            'bookmarks': ['c400', 'c$i'],
          },
        );
        await tester.pumpWidget(app(controller));
        await tester.pumpAndSettle();
        final opened = top(tester, i);
        for (final target in [400, i]) {
          await tester.tap(find.byTooltip('Merkzettel'));
          await tester.pumpAndSettle();
          await tester.tap(find.text(_text(target)).last);
          await tester.pumpAndSettle();
          expect(cue(target), findsOneWidget);
        }
        expect(top(tester, i), closeTo(opened, 1), reason: 'c$i');
        await close(tester);
      }
    });

    testWidgets('again and again does not move the place', (tester) async {
      final controller = await signedIn(tester, reader: {'lastCueId': 'c900'});
      for (var i = 0; i < 4; i++) {
        await tester.pumpWidget(app(controller));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 6));
        await close(tester);
        expect(place(controller), 'c900');
      }
    });

    testWidgets('a scene or cue from a link comes first', (tester) async {
      final controller = await signedIn(tester, reader: {'lastCueId': 'c900'});
      await tester.pumpWidget(app(controller, sceneId: 's3'));
      expect(find.byKey(const ValueKey('scene-s3')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Bild 3'), findsOneWidget);
      await close(tester);

      await tester.pumpWidget(app(controller, cueId: 'c1200'));
      expect(cue(1200), findsOneWidget);
      await tester.pumpAndSettle();
      await close(tester);
      expect(place(controller), 'c1200');

      // A light cue is hidden in the plain view and still opens.
      await tester.pumpWidget(app(controller, cueId: 'c1012'));
      await tester.pumpAndSettle();
      expect(cue(1012), findsOneWidget);
      expect(find.textContaining('Weitere Hinweise'), findsOneWidget);
      await close(tester);
    });

    testWidgets('with large text, sideways and on a desktop', (tester) async {
      for (final (size, scale) in const [
        (Size(320, 640), 2.0),
        (Size(390, 844), 2.0),
        (Size(844, 390), 2.0),
        (Size(844, 390), 1.0),
        (Size(1280, 800), 1.0),
      ]) {
        final controller = await signedIn(
          tester,
          reader: {'lastCueId': 'c900'},
          size: size,
        );
        await tester.pumpWidget(app(controller, scale: scale));
        expect(cue(900), findsOneWidget, reason: '$size');
        await tester.pumpAndSettle();
        expect(cue(900), findsOneWidget, reason: '$size');
        expect(tester.takeException(), isNull, reason: '$size');
        await close(tester);
      }
    });
  });

  testWidgets('every sheet fits a small phone with text twice as large', (
    tester,
  ) async {
    for (final size in const [Size(320, 640), Size(640, 320)]) {
      final controller = await signedIn(
        tester,
        reader: {
          // A stage direction, which „Nur Cues“ shows.
          'lastCueId': 'c902',
          'assignedRoles': false,
          'roles': ['VIKTORIA'],
          'mode': 'cues',
          'categories': ['direction', 'lighting'],
          'bookmarks': ['c900', 'gone'],
          'notes': {
            'c900': {'text': 'Lauter sprechen', 'revision': 'old'},
          },
        },
        size: size,
      );
      await tester.pumpWidget(app(controller, scale: 2));
      await tester.pumpAndSettle();
      for (final tip in const [
        'Szenen',
        'Rolle und Ansicht',
        'Leseeinstellungen',
        'Merkzettel',
      ]) {
        await tester.tap(find.byTooltip(tip));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$tip $size');
        if (tip == 'Szenen') {
          // It opens at the scene in view.
          expect(
            tester
                .widgetList<SheetRow>(find.byType(SheetRow))
                .where((row) => row.selected)
                .single
                .title,
            'Bild 11',
          );
        }
        if (tip == 'Merkzettel') {
          await tester.tap(find.text('Private Notizen'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'notes $size');
        }
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing, reason: tip);
      }
      await close(tester);
    }
  });

  Future<void> chooseMode(WidgetTester tester, String label) async {
    await tester.tap(find.byTooltip('Rolle und Ansicht'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  group('the place in view survives', () {
    /// Reads on from c100, so that the place is not the one opened at, and
    /// returns the number of the second cue on screen.
    Future<int> readOn(WidgetTester tester, AppController controller) async {
      await tester.pumpWidget(app(controller));
      await tester.pumpAndSettle();
      for (var i = 0; i < 20; i++) {
        await tester.dragFrom(const Offset(195, 700), const Offset(0, -500));
        await tester.pumpAndSettle();
      }
      expect(cue(100), findsNothing);
      final cards = tester.widgetList<CueCard>(find.byType(CueCard));
      return int.parse(cards.elementAt(1).cue.id.substring(1));
    }

    testWidgets('a desktop window becoming narrow and wide again', (
      tester,
    ) async {
      final controller = await signedIn(
        tester,
        reader: {'lastCueId': 'c900'},
        size: const Size(1280, 800),
      );
      await tester.pumpWidget(app(controller));
      await tester.pumpAndSettle();
      for (final size in const [Size(800, 1200), Size(1280, 800)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(cue(900), findsOneWidget);
      }
      await close(tester);
    });

    testWidgets('turning the phone and a larger text', (tester) async {
      final controller = await signedIn(tester, reader: {'lastCueId': 'c100'});
      final reading = await readOn(tester, controller);
      for (final size in const [Size(844, 390), Size(390, 844)]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(cue(reading - 1), findsOneWidget, reason: '$size');
      }
      await tester.tap(find.byTooltip('Leseeinstellungen'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Slider).first, const Offset(120, 0));
      await tester.pumpAndSettle();
      expect(controller.preferences['reader.$_id.fontScale'], greaterThan(1.2));
      await tester.tapAt(const Offset(195, 20));
      await tester.pumpAndSettle();
      expect(cue(reading - 1), findsOneWidget);
      await close(tester);
    });

    testWidgets('another mode and back', (tester) async {
      final controller = await signedIn(tester, reader: {'lastCueId': 'c100'});
      final reading = await readOn(tester, controller);
      int first() => int.parse(
        tester.widget<CueCard>(find.byType(CueCard).first).cue.id.substring(1),
      );
      await chooseMode(tester, 'Nur Cues');
      expect(controller.preferences['reader.$_id.mode'], 'cues');
      expect(first(), inInclusiveRange(reading - 1, reading + 12));
      final cues = first();
      await chooseMode(tester, 'Lesen');
      expect(first(), inInclusiveRange(cues - 1, cues));
      await close(tester);
    });
  });

  testWidgets('asking for the newest version keeps the cue in view', (
    tester,
  ) async {
    final controller = await signedIn(tester, reader: {'lastCueId': 'c100'});
    await tester.pumpWidget(app(controller));
    await tester.pumpAndSettle();
    for (var i = 0; i < 8; i++) {
      await tester.dragFrom(const Offset(195, 700), const Offset(0, -500));
      await tester.pumpAndSettle();
    }
    expect(cue(100), findsNothing);
    final reading = tester
        .widgetList<CueCard>(find.byType(CueCard))
        .elementAt(1)
        .cue
        .id;
    script = longScript(revision: 'shorter', skip: 40);
    await tester.tap(find.byTooltip('Weitere Aktionen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fassung aktualisieren'));
    await tester.pumpAndSettle();
    expect(find.text('Neue Fassung geladen'), findsOneWidget);
    expect(find.byKey(ValueKey(reading)), findsOneWidget);
    await close(tester);
  });

  group('rebuilds', () {
    /// The elements and the cue cards rebuilt while [act] runs.
    Future<({int elements, Set<String> cards})> rebuilt(
      WidgetTester tester,
      Future<void> Function() act,
    ) async {
      var elements = 0;
      final cards = <String>{};
      debugOnRebuildDirtyWidget = (element, builtBefore) {
        elements++;
        if (element.widget case final CueCard card) cards.add(card.cue.id);
      };
      try {
        await act();
        await tester.pumpAndSettle();
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      return (elements: elements, cards: cards);
    }

    Future<void> live(WidgetTester tester, String switchTitle) async {
      await tester.tap(find.byTooltip('Weitere Aktionen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gemeinsamer Fokus'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(switchTitle));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Zurück zum Stück'));
      await tester.pumpAndSettle();
    }

    testWidgets('following without news touches nothing', (tester) async {
      final controller = await signedIn(tester, reader: {'lastCueId': 'c100'});
      focusCueId = 'c900';
      await tester.pumpWidget(app(controller));
      await tester.pumpAndSettle();
      await live(tester, 'Der Regie folgen');
      expect(find.text('Du folgst dem gemeinsamen Fokus'), findsOneWidget);
      expect(tester.widget<CueCard>(card(900)).active, isTrue);

      final idle = await rebuilt(
        tester,
        () => tester.pump(const Duration(seconds: 9)),
      );
      expect(idle.elements, 0);

      // The next cue: the old and the new one change, no other text.
      focusCueId = 'c901';
      sequence++;
      final moved = await rebuilt(
        tester,
        () => tester.pump(const Duration(seconds: 3)),
      );
      expect(moved.cards, containsAll(['c900', 'c901']));
      expect(moved.cards, isNot(contains('c902')));
      expect(tester.widget<CueCard>(card(900)).active, isFalse);
      expect(tester.widget<CueCard>(card(901)).active, isTrue);

      // Lost and found again: the banner says so, the text stays.
      server.override = (request) => request.url.path.endsWith('/focus/')
          ? Future.value(jsonResponse({'error': 'weg'}, 503))
          : null;
      final lost = await rebuilt(
        tester,
        () => tester.pump(const Duration(seconds: 3)),
      );
      expect(lost.cards, isEmpty);
      expect(find.textContaining('zurzeit nicht erreichbar'), findsOneWidget);
      await close(tester);
    });

    testWidgets('directing marks and shares the tapped cue', (tester) async {
      final controller = await signedIn(tester, reader: {'lastCueId': 'c900'});
      await tester.pumpWidget(app(controller));
      await tester.pumpAndSettle();
      await live(tester, 'Regie übernehmen');
      await tester.tap(cue(901));
      await tester.pumpAndSettle();
      expect(focusCueId, 'c901');
      expect(tester.widget<CueCard>(card(901)).active, isTrue);
      await close(tester);
    });

    testWidgets('a tap leaves the other cues alone', (tester) async {
      final controller = await signedIn(
        tester,
        reader: {
          'lastCueId': 'c900',
          'assignedRoles': false,
          'roles': ['VIKTORIA'],
          'mode': 'practice',
        },
      );
      await tester.pumpWidget(app(controller));
      await tester.pumpAndSettle();
      final own = tester
          .widgetList<CueCard>(find.byType(CueCard))
          .firstWhere((c) => c.hidden)
          .cue;
      final shown = await rebuilt(
        tester,
        () => tester.tap(find.byKey(ValueKey(own.id))),
      );
      expect(shown.cards, {own.id});
      expect(find.text(own.text), findsOneWidget);
      expect(place(controller), own.id);
      await close(tester);
    });

    testWidgets('comments arriving late touch only their cues', (tester) async {
      comments = [
        for (var i = 0; i < 2; i++)
          {'id': 'k$i', 'cueId': 'c901', 'text': 'Lauter', 'authorName': 'A'},
      ];
      final controller = await signedIn(tester, reader: {'lastCueId': 'c900'});
      await tester.pumpWidget(app(controller));
      final late = await rebuilt(tester, () async {});
      expect(tester.widget<CueCard>(card(901)).commentCount, 2);
      expect(late.cards, {'c901'});
      await close(tester);
    });
  });
}
