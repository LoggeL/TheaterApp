import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theater_app.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/productions/productions.dart';
import 'package:theater_app/features/script_editor/ui/desk/writing_desk.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/script_editor_screen.dart';
import 'package:theater_app/features/script_editor/ui/workspace/start_page.dart';
import 'package:theater_app/features/scripts/scripts.dart';

import 'app_controller_test.dart' show fixedNow, jsonResponse, signIn;
import 'page_quality.dart';
import 'script_editor_ui_keyboard.dart';
import 'script_server_fixture.dart';
import 'story_fixture.dart';
import 'story_sharing_fixture.dart';

const _phone = Size(390, 844), _wide = Size(1440, 900);

/// A script of the app in the snapshot of whoever may write it.
JsonMap _play(
  String id,
  String title, {
  bool? mine = true,
  int? hoursAgo,
  int? edition,
  bool secret = false,
}) => {
  'id': id,
  'title': title,
  'version': 1,
  'scriptSource': 'app',
  'scriptEdition': ?edition,
  if (edition == null) 'scriptDraft': true,
  if (secret) 'scriptSecret': true,
  'scriptMine': ?mine,
  if (hoursAgo != null)
    'scriptEditedAt': fixedNow
        .subtract(Duration(hours: hoursAgo))
        .toUtc()
        .toIso8601String(),
};

/// The accounts that come to „Drehbücher“, each with what the server tells it.
SharingServer _author({bool admin = false, List<JsonMap> own = const []}) =>
    _with(
      SharingServer(
        role: admin ? 'admin' : 'member',
        permissions: const ['author'],
      ),
      own,
    );

/// An author with two drafts and a published play.
List<JsonMap> _shelf() => [
  _play('schnee', 'Winter ohne Schnee', hoursAgo: 24 * 40, secret: true),
  _play('bus', 'Der letzte Bus', hoursAgo: 2, secret: true),
  _play('garten', 'Der Garten hinter dem Haus', hoursAgo: 30, edition: 3),
];

T _with<T extends ScriptServer>(T server, List<JsonMap> plays) {
  server
    ..canDelete = false
    ..data['productions'] = [...jsonList(server.data['productions']), ...plays];
  return server;
}

/// The whole app of whoever [server] knows, on the page „Drehbücher“.
Future<AppController> _open(
  WidgetTester tester,
  ScriptServer server, {
  Size size = _phone,
  double textScale = 1,
  bool dark = false,
}) async {
  setDevice(tester, size, textScale: textScale);
  if (dark) {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  }
  final store = MemoryLocalStore(), credentials = MemoryCredentialStore();
  final before = server.controller(store: store, credentials: credentials);
  await signIn(before);
  before.dispose();
  final controller = server.controller(store: store, credentials: credentials);
  await tester.pumpWidget(
    TheaterApp(controller: controller, enableDeviceServices: false),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Drehbuch').first);
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _close(WidgetTester tester, AppController controller) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  // The editor sends what is left.
  await tester.pump(const Duration(seconds: 5));
  controller.dispose();
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

final _add = find.byKey(const ValueKey('new-script'));
final _goOn = find.byKey(const ValueKey('go-on-writing'));

Finder _row(String id) => find.byKey(ValueKey('own-play.$id'));

String _written(WidgetTester tester) => tester
    .widget<ScriptEditorScreen>(find.byType(ScriptEditorScreen))
    .productionId;

Widget _scripts(AppController c) =>
    Scaffold(body: ProductionsScreen(controller: c));

WritingDesk _desk(WidgetTester tester) =>
    tester.widget<ManuscriptView>(find.byType(ManuscriptView)).desk;

/// The first line of a play that was just begun, without a tap before it.
Future<void> _writeLine(WidgetTester tester) async {
  // In the text and nowhere else: no page asks how to begin.
  expect(find.byType(StartPage), findsNothing);
  final desk = _desk(tester), typist = Typist(tester);
  expect(desk.place, isNotNull);
  expect(tester.testTextInput.isVisible, isTrue);
  await typist.type('Marta');
  await typist.press(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
  await typist.type('Fährt hier noch was?');
  await tester.pumpAndSettle();
  final line = desk.block(desk.place!.id)!;
  expect(line.text, 'Fährt hier noch was?');
  expect(desk.speakers(line).toUpperCase(), 'MARTA');
}

double _top(WidgetTester tester, Finder what) => tester.getTopLeft(what).dy;

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadStoryFonts();
  });

  group('Meine Stücke', () {
    testWidgets('stand first for an author, the last one written in on top', (
      tester,
    ) async {
      final server = _author(own: _shelf());
      final controller = await _open(tester, server);
      await shoot(tester, 'autor-handy');
      final rows = tester.widgetList<OwnPlayRow>(find.byType(OwnPlayRow));
      expect(rows.map((r) => r.production.id), ['bus', 'garten', 'schnee']);
      expect(find.text('Entwurf · heute bearbeitet'), findsOneWidget);
      expect(find.textContaining('Veröffentlicht · '), findsOneWidget);
      // The play being rehearsed comes below, and none of the own twice.
      expect(
        _top(tester, find.byType(ProductionCard)),
        greaterThan(_top(tester, _row('schnee'))),
      );
      expect(find.text('Der Garten hinter dem Haus'), findsOneWidget);
      // Going on is one tap.
      expect(find.descendant(of: _row('bus'), matching: _goOn), findsOneWidget);
      await tester.tap(_goOn);
      await tester.pumpAndSettle();
      expect(_written(tester), 'bus');
      await _close(tester, controller);
    });

    testWidgets('are in the order of the last visit on the way back', (
      tester,
    ) async {
      final server = _author(own: _shelf());
      final controller = await _open(tester, server);
      await _tap(tester, find.text('Winter ohne Schnee'));
      expect(_written(tester), 'schnee');
      server.describe('schnee', {
        'scriptEditedAt': fixedNow.toUtc().toIso8601String(),
      });
      tester.state<NavigatorState>(find.byType(Navigator).last).pop();
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<OwnPlayRow>(find.byType(OwnPlayRow))
            .map((r) => r.production.id),
        ['schnee', 'bus', 'garten'],
      );
      await _close(tester, controller);
    });

    testWidgets('a published one can still be read', (tester) async {
      final controller = await _open(tester, _author(own: _shelf()));
      await _tap(tester, find.byTooltip('„Der Garten hinter dem Haus“ lesen'));
      expect(find.byType(ScriptReaderScreen), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('an older server names them by who may delete them', (
      tester,
    ) async {
      final server = _with(SharingServer(permissions: const ['author']), [
        _play('bus', 'Der letzte Bus', mine: null, secret: true),
      ])..canDelete = true;
      final controller = await _open(tester, server);
      expect(_row('bus'), findsOneWidget);
      expect(find.text('Entwurf'), findsOneWidget);
      await _close(tester, controller);
    });
  });

  group('The first time', () {
    for (final (who, server, first) in [
      ('an author', () => _author(), true),
      (
        'a member who may edit scripts',
        () => SharingServer(permissions: const ['script']),
        false,
      ),
      ('an admin', () => SharingServer(role: 'admin', permissions: []), false),
    ]) {
      testWidgets('$who hears in two sentences what to do', (tester) async {
        final controller = await _open(tester, server());
        expect(find.text('Meine Stücke'), findsOneWidget);
        final said = tester.widget<Text>(
          find.textContaining('Hier schreibst du dein eigenes Stück.'),
        );
        expect('.'.allMatches(said.data!), hasLength(2));
        expect(said.data, contains(first ? 'Nur du siehst es' : 'nur alle'));
        expect(_add, findsOneWidget);
        // Whoever does not come to write finds the play first.
        final card = _top(tester, find.byType(ProductionCard));
        expect(_top(tester, _add) < card, first);
        await _close(tester, controller);
      });
    }

    for (final (device, size, platform) in [
      ('phone', _phone, TargetPlatform.android),
      ('desk', _wide, TargetPlatform.linux),
    ]) {
      testWidgets(
        'title, Enter, writing: on a $device',
        (tester) async {
          final server = _author();
          final controller = await _open(tester, server, size: size);
          await shoot(tester, 'erstes-mal-$device');
          await tester.tap(_add);
          await tester.pumpAndSettle();
          // One question, and one can answer right away.
          expect(find.byType(TextField), findsOneWidget);
          tester.testTextInput.enterText('Der letzte Bus');
          await tester.pumpAndSettle();
          await shoot(tester, 'neues-stueck-$device');
          await tester.testTextInput.receiveAction(TextInputAction.go);
          await tester.pumpAndSettle();
          await shoot(tester, 'leeres-stueck-$device');
          expect(_written(tester), 'neues-stueck');
          await _writeLine(tester);
          await shoot(tester, 'erste-zeile-$device');
          // The next day it is one tap.
          tester.state<NavigatorState>(find.byType(Navigator).last).pop();
          await tester.pumpAndSettle();
          await tester.tap(_goOn);
          await tester.pumpAndSettle();
          expect(_written(tester), 'neues-stueck');
          await _close(tester, controller);
        },
        variant: TargetPlatformVariant.only(platform),
      );
    }

    testWidgets('an empty play goes on in its empty line, without another', (
      tester,
    ) async {
      final server = _author(own: [_play('bus', 'Der letzte Bus')])
        ..scenes = [
          {'id': 's', 'number': '1', 'title': '', 'ordinal': 0},
        ]
        ..roles = []
        ..blocks = [
          {
            'id': 'l',
            'sceneId': 's',
            'kind': 'dialogue',
            'roles': <Object>[],
            'text': '',
            'microphone': '',
            'rev': 1,
          },
        ];
      final controller = await _open(tester, server);
      await tester.tap(_goOn);
      await tester.pumpAndSettle();
      expect(_desk(tester).linesOf('s'), ['l']);
      expect(_desk(tester).place?.id, 'l');
      expect(tester.testTextInput.isVisible, isTrue);
      await _close(tester, controller);
    });

    testWidgets('looking into an empty draft of others writes nothing', (
      tester,
    ) async {
      final server = _with(SharingServer(permissions: const ['script']), [
        _play('bus', 'Der letzte Bus', mine: false),
      ])..begun.add('bus');
      final controller = await _open(tester, server);
      await _tap(tester, find.byKey(const ValueKey('draft.bus')));
      expect(find.byType(StartPage), findsOneWidget);
      await _close(tester, controller);
      expect(server.packages, isEmpty);
    });

    testWidgets('a play with text opens as before, without a caret', (
      tester,
    ) async {
      final controller = await _open(tester, _author(own: _shelf()));
      await tester.tap(_goOn);
      await tester.pumpAndSettle();
      expect(_desk(tester).place, isNull);
      await _close(tester, controller);
    });
  });

  group('Whose a play is', () {
    /// The headings of the page, from top to bottom.
    List<String> headings(WidgetTester tester) {
      final found = [
        for (final title in [
          'Meine Stücke',
          'Für dich freigegeben',
          'Gemeinsame Entwürfe',
          'Weitere Stücke',
          'Nicht gespeicherter Text',
        ])
          if (find.text(title).evaluate().isNotEmpty) title,
      ];
      return found..sort(
        (a, b) =>
            _top(tester, find.text(a)).compareTo(_top(tester, find.text(b))),
      );
    }

    for (final (who, server, expected) in [
      (
        'an author sees the own, then what others share',
        () =>
            _author(own: _shelf())
              ..stories = [sharedStoryJson(id: 'sommer-idee')],
        ['Meine Stücke', 'Für dich freigegeben', 'Weitere Stücke'],
      ),
      (
        'an author who is an admin as well',
        () => _author(admin: true, own: _shelf()),
        ['Meine Stücke', 'Weitere Stücke'],
      ),
      (
        'an admin and the drafts all editors share',
        () => _with(SharingServer(role: 'admin', permissions: []), [
          _play('offen', 'Der Umzug', mine: false),
        ]),
        ['Meine Stücke', 'Gemeinsame Entwürfe', 'Weitere Stücke'],
      ),
      (
        'a member who may edit scripts',
        () => _with(SharingServer(permissions: const ['script']), [
          _play('offen', 'Der Umzug', mine: false),
        ]),
        ['Meine Stücke', 'Gemeinsame Entwürfe', 'Weitere Stücke'],
      ),
      (
        'a reviewer',
        () =>
            SharingServer(permissions: [], sceneShares: true)
              ..stories = [sharedScenesJson()],
        ['Für dich freigegeben', 'Weitere Stücke'],
      ),
      ('an actor', () => SharingServer(permissions: []), ['Weitere Stücke']),
    ]) {
      testWidgets(who, (tester) async {
        final controller = await _open(
          tester,
          server(),
          size: const Size(390, 1800),
        );
        expect(headings(tester), expected);
        final writes = expected.contains('Meine Stücke');
        expect(_add, writes ? findsOneWidget : findsNothing);
        expect(
          find.textContaining('schreib'),
          writes ? anything : findsNothing,
        );
        expect(find.byType(ProductionCard), findsOneWidget);
        await _close(tester, controller);
      });
    }

    testWidgets('an actor sees on every size what was there before', (
      tester,
    ) async {
      for (final size in [_phone, _wide]) {
        final server = SharingServer(permissions: []);
        final controller = await _open(tester, server, size: size);
        await shoot(tester, 'schauspieler-${size.width.round()}');
        expect(find.textContaining('Stück'), findsWidgets);
        expect(find.textContaining('Entwurf'), findsNothing);
        expect(find.textContaining('Entwürfe'), findsNothing);
        expect(find.text('Neues Stück'), findsNothing);
        await _close(tester, controller);
      }
    });

    testWidgets('one written along in stands once, also without a connection', (
      tester,
    ) async {
      final server = _with(SharingServer(permissions: const ['script']), [
        _play('bus', 'Der letzte Bus', mine: false, secret: true),
      ])..stories = [sharedStoryJson(id: 'bus', writes: true)];
      final controller = await _open(tester, server);
      expect(find.text('Der letzte Bus'), findsOneWidget);
      expect(find.text('Von Hannes Vogel · du schreibst mit'), findsOneWidget);
      expect(find.text('Gemeinsame Entwürfe'), findsNothing);
      await _close(tester, controller);

      server.refuseStories = jsonResponse({'error': 'Gerade nicht.'}, 503);
      final again = await _open(tester, server);
      expect(find.text('Für dich freigegeben'), findsOneWidget);
      expect(find.text('Der letzte Bus'), findsOneWidget);
      expect(find.text('Du schreibst mit'), findsOneWidget);
      await _close(tester, again);
    });

    testWidgets('without a play to rehearse nothing is said to be missing', (
      tester,
    ) async {
      const missing = 'Noch kein Drehbuch freigegeben.';
      for (final (server, says) in [
        (SharingServer(permissions: []), true),
        (
          SharingServer(permissions: [], sceneShares: true)
            ..stories = [sharedScenesJson()],
          false,
        ),
        (_author(), false),
      ]) {
        server.data['productions'] = <Object>[];
        final controller = await _open(tester, server);
        expect(find.text(missing), says ? findsOneWidget : findsNothing);
        await _close(tester, controller);
      }
    });
  });

  group('Produktion bearbeiten', () {
    Future<AppController> admin(
      WidgetTester tester,
      ScriptServer server,
      Size size,
    ) async {
      setDevice(tester, size);
      final controller = server.controller();
      await signIn(controller);
      await tester.pumpWidget(
        stageApp(ProductionsAdminScreen(controller: controller)),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    for (final (device, size) in [('phone', _phone), ('desk', _wide)]) {
      for (final (what, server, label) in [
        ('a script', () => _author(admin: true), 'Drehbuch öffnen'),
        (
          'none',
          () => _author(admin: true)..clear(playId),
          'Drehbuch schreiben',
        ),
      ]) {
        testWidgets('leads to the script with $what, on a $device', (
          tester,
        ) async {
          final controller = await admin(tester, server(), size);
          await _tap(tester, find.byKey(const ValueKey('production-$playId')));
          await shoot(tester, 'produktion-${label.split(' ').last}-$device');
          // In sight without scrolling, and above everything else.
          final button = find.widgetWithText(FilledButton, label);
          expect(tester.getBottomLeft(button).dy, lessThan(size.height / 2));
          expect(
            _top(tester, button),
            lessThan(_top(tester, find.text('Besetzung & Team'))),
          );
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(_written(tester), playId);
          await _close(tester, controller);
        });
      }
    }

    testWidgets('who only wants to write gets a play of their own', (
      tester,
    ) async {
      final server = _author(admin: true);
      final controller = await admin(tester, server, _phone);
      await tester.tap(find.text('Produktion anlegen').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Der letzte Bus');
      await tester.pumpAndSettle();
      await shoot(tester, 'produktion-anlegen');
      await _tap(tester, find.byKey(const ValueKey('production-editor-write')));
      expect(find.widgetWithText(TextField, 'Der letzte Bus'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('editor-save')));
      await tester.pumpAndSettle();
      expect(server.created.single['title'], 'Der letzte Bus');
      expect(_written(tester), 'neues-stueck');
      tester.state<NavigatorState>(find.byType(Navigator).last).pop();
      await tester.pumpAndSettle();
      // Not back in the form, which would create a production besides.
      expect(find.byType(ProductionEditorScreen), findsNothing);
      await _close(tester, controller);
    });

    testWidgets('without the editor there is no such way', (tester) async {
      final server = ScriptServer(role: 'admin', feature: false);
      final controller = await admin(tester, server, _phone);
      await tester.tap(find.text('Produktion anlegen').first);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('production-editor-write')),
        findsNothing,
      );
      await _close(tester, controller);
    });
  });

  group('Looks', () {
    for (final (name, server, page) in [
      ('own plays', () => _author(own: _shelf()), _scripts),
      ('the first time', () => _author(), _scripts),
      (
        'a new play',
        () => _author(),
        (AppController c) => NewScriptScreen(controller: c),
      ),
      (
        'the page of a production',
        () => _author(admin: true),
        (AppController c) => ProductionEditorScreen(
          controller: c,
          production: c.productionRecords.firstWhere((p) => p['id'] == playId),
        ),
      ),
      (
        'a new production',
        () => _author(admin: true),
        (AppController c) => ProductionEditorScreen(controller: c),
      ),
    ]) {
      testPage(name, (tester, brightness) async {
        final controller = server().controller();
        await signIn(controller);
        await tester.pumpWidget(
          stageApp(page(controller), brightness: brightness),
        );
        await settlePage(tester);
        final size = tester.view.physicalSize.width.round();
        await shoot(tester, 'seite-$name-$size-${brightness.name}');
        return controller.dispose;
      });
    }

    for (final dark in [false, true]) {
      testWidgets('on a desk, dark: $dark', (tester) async {
        final controller = await _open(
          tester,
          _author(own: _shelf()),
          size: _wide,
          dark: dark,
        );
        await shoot(tester, 'autor-rechner${dark ? '-dunkel' : ''}');
        expect(_add, findsOneWidget);
        expect(_goOn, findsOneWidget);
        expect(await pageProblems(tester, targets: false), isEmpty);
        await _close(tester, controller);
      });
    }
  });

  test('a production keeps whose script it has', () {
    final play = Production.fromJson(
      _play('bus', 'Der letzte Bus', hoursAgo: 2),
    );
    for (final p in [play, Production.fromJson(jsonMap(play.toJson()))]) {
      expect(p.isOwnScript, isTrue);
      expect(p.scriptEditedAt, play.scriptEditedAt);
      expect(p.scriptEditedAt, isNotNull);
    }
    final others = Production.fromJson({
      ..._play('bus', 'Der letzte Bus', mine: false),
      'canDelete': true,
    });
    expect(others.isOwnScript, isFalse, reason: 'admins may delete any draft');
    final old = Production.fromJson(const {'id': 'p', 'title': 'Stück'});
    expect(old.isOwnScript, isFalse);
    expect(old.toJson().keys.where((k) => k.startsWith('script')), isEmpty);
  });
}
