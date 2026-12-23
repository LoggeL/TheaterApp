import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/features/scripts/scripts.dart';
import 'package:theater_app/features/scripts/ui/widgets/cue_card.dart';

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

  setUp(() {
    script = longScript();
    server = TestServer();
    server.override = (request) => request.url.path.endsWith('/script/')
        ? Future.value(jsonResponse(script))
        : null;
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
          await tester.tap(find.byTooltip('Lesezeichen öffnen'));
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

    testWidgets('with large text, sideways and on a desktop', (
      tester,
    ) async {
      for (final (size, scale) in const [
        (Size(390, 844), 1.6),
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

  testWidgets('a new layout keeps the cue in view', (tester) async {
    final controller = await signedIn(
      tester,
      reader: {'lastCueId': 'c900'},
      size: const Size(1280, 800),
    );
    await tester.pumpWidget(app(controller));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(800, 1200);
    await tester.pumpAndSettle();
    expect(cue(900), findsOneWidget);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(cue(900), findsOneWidget);
    await close(tester);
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
}
