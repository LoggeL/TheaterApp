import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theater_app.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/productions/productions.dart';
import 'package:theater_app/features/script_editor/domain/last_place.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/desk/writing_desk.dart';
import 'package:theater_app/features/script_editor/ui/line_look.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/panels/scene_rail.dart';
import 'package:theater_app/features/script_editor/ui/panels/side_column.dart';
import 'package:theater_app/features/script_editor/ui/script_editor_screen.dart';
import 'package:theater_app/features/script_editor/ui/workspace/start_page.dart';
import 'package:theater_app/features/script_editor/ui/workspace/view_tabs.dart';
import 'package:theater_app/features/scripts/scripts.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show fixedNow, jsonResponse, signIn;
import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_session_fixture.dart' as written;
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
  bool draft = true,
}) => {
  'id': id,
  'title': title,
  'version': 1,
  'scriptSource': 'app',
  'scriptEdition': ?edition,
  if (edition == null && draft) 'scriptDraft': true,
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
  MemoryLocalStore? store,
}) async {
  setDevice(tester, size, textScale: textScale);
  if (dark) {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  }
  store ??= MemoryLocalStore();
  final credentials = MemoryCredentialStore();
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

/// The first words of a play that was just begun, on a blank page and without
/// a tap before them.
Future<void> _write(WidgetTester tester) async {
  // In the text and nowhere else: no page asks how to begin.
  expect(find.byType(StartPage), findsNothing);
  final desk = _desk(tester), scene = desk.scenes.single.id;
  expect(desk.place, WritingPlace(scene, LinePart.sheet));
  expect(tester.testTextInput.isVisible, isTrue);
  await Typist(tester).type('Fährt hier noch was?');
  await tester.pumpAndSettle();
  expect(desk.editor.draft(scene).value.trim(), 'Fährt hier noch was?');
}

/// The first line of one that is written in lines.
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

Finder _button(Finder tooltip) =>
    find.ancestor(of: tooltip, matching: find.byType(IconButton));

/// A line of the manuscript.
Finder _line(String text) => find.textContaining(text, findRichText: true);

/// Out of the editor or a page, as with the arrow.
Future<void> _leave(WidgetTester tester) async {
  tester.state<NavigatorState>(find.byType(Navigator).last).pop();
  // What is left goes to the server.
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
}

/// A moment without a key, after which the editor counts.
Future<void> _pause(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
}

/// A draft of its author with three scenes of forty lines, `a0` to `c39`.
written.ScriptServer _long(SharingServer server) =>
    server.plays['bus'] = written.ScriptServer(
      ScriptSource(
        productionId: 'bus',
        scenes: const [
          SourceScene(id: 'a', number: '1', title: 'An der Haltestelle'),
          SourceScene(id: 'b', number: '2', title: 'Im Bus'),
          SourceScene(id: 'c', number: '3', title: 'Endstation'),
        ],
        blocks: [
          for (final scene in ['a', 'b', 'c'])
            for (var i = 0; i < 40; i++)
              written.line('$scene$i', scene, 'Zeile $i der Szene $scene.'),
        ],
      ),
      draft: true,
    );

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
      ])..begin('bus');
      final controller = await _open(tester, server);
      await _tap(tester, find.byKey(const ValueKey('draft.bus')));
      expect(find.byType(StartPage), findsOneWidget);
      await _close(tester, controller);
      expect(server.packages, isEmpty);
    });

    testWidgets('a play one has not written in here opens without a caret', (
      tester,
    ) async {
      final controller = await _open(tester, _author(own: _shelf()));
      await tester.tap(_goOn);
      await tester.pumpAndSettle();
      expect(_desk(tester).place, isNull);
      await _close(tester, controller);
    });
  });

  group('An empty play', () {
    final publish = find.widgetWithText(FilledButton, 'Veröffentlichen');
    final search = find.byTooltip('Suchen und ersetzen (Strg+F)');
    final undo = find.byTooltip('Rückgängig (Strg+Z)');
    final redo = find.byTooltip('Wiederholen (Strg+Umschalt+Z)');

    /// A new play on its way into the editor.
    Future<(SharingServer, AppController)> begun(
      WidgetTester tester, {
      Size size = _wide,
      bool freely = true,
    }) async {
      final server = _author(own: [_play('bus', 'Der letzte Bus')])
        ..begin('bus');
      if (freely) server.allowFreeText();
      final controller = await _open(tester, server, size: size);
      await tester.tap(_goOn);
      await tester.pumpAndSettle();
      return (server, controller);
    }

    testWidgets('that is only looked at stays untouched', (tester) async {
      final (server, controller) = await begun(tester);
      expect(_desk(tester).place, isNotNull);
      expect(find.text('Gespeichert · Entwurf'), findsOneWidget);
      // Also after a while, and with an empty line more.
      await Typist(tester).press(LogicalKeyboardKey.enter);
      await _pause(tester);
      await tester.pump(const Duration(seconds: 10));
      await _leave(tester);
      expect(server.packages, isEmpty);
      expect(server.plays['bus']!.model.seq, 0);
      expect(controller.unsentScripts.value.waiting, isEmpty);
      // The next time it is the same again.
      await tester.tap(_goOn);
      await tester.pumpAndSettle();
      expect(_desk(tester).scenes, hasLength(1));
      await _write(tester);
      await _pause(tester);
      final model = server.plays['bus']!.model;
      final scene = model.scene(model.sceneOrder.single)!;
      expect((scene.title, scene.draft), ('', 'Fährt hier noch was?'));
      expect(model.blocks, isEmpty);
      await _close(tester, controller);
    });

    testWidgets('begins with a line where nothing can be written freely', (
      tester,
    ) async {
      final (server, controller) = await begun(tester, freely: false);
      await _writeLine(tester);
      await _pause(tester);
      final model = server.plays['bus']!.model;
      expect(model.sceneOrder, hasLength(1));
      expect(model.blocks.map((b) => b.text), ['Fährt hier noch was?']);
      expect(
        jsonList(server.packages.first['ops']).map((op) => op['op']),
        containsAll(['scene.insert', 'block.insert']),
      );
      await _close(tester, controller);
    });

    testWidgets(
      'goes on at the place on the page, and in the way chosen',
      (tester) async {
        final (server, controller) = await begun(tester);
        await _write(tester);
        final typist = Typist(tester), scene = _desk(tester).scenes.single.id;
        await typist.press(LogicalKeyboardKey.enter);
        await typist.type('Nein.');
        for (var i = 0; i < 8; i++) {
          await typist.press(LogicalKeyboardKey.arrowLeft);
        }
        await _leave(tester);
        expect(
          server.plays['bus']!.model.scene(scene)!.draft,
          'Fährt hier noch was?\nNein.',
        );
        await tester.tap(_goOn);
        await tester.pumpAndSettle();
        expect(_desk(tester).place, WritingPlace(scene, LinePart.sheet));
        expect(_desk(tester).text.extent, 'Fährt hier noch was'.length - 1);
        // Everything given up, in lines from now on.
        final desk = _desk(tester)..select(0, 99);
        await tester.pump();
        await typist.press(LogicalKeyboardKey.backspace);
        await typist.erase();
        desk.writeInLines(tester.element(find.byType(ManuscriptView)), scene);
        await _pause(tester);
        await _leave(tester);
        await tester.tap(_goOn);
        await tester.pumpAndSettle();
        expect(_desk(tester).beginsFreely, isFalse);
        await _close(tester, controller);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets('begun on another device has no second first scene', (
      tester,
    ) async {
      final (server, controller) = await begun(tester);
      final mine = _desk(tester).scenes.single.id;
      server.plays['bus']!.change(const [
        SceneInsert(SourceScene(id: 's', number: '1', title: 'Abfahrt'), null),
        BlockInsert(
          SourceBlock(
            id: 'l',
            sceneId: 's',
            kind: BlockKind.direction,
            text: 'Es regnet.',
          ),
          null,
        ),
      ]);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(mine, isNot('s'));
      expect(_desk(tester).scenes.map((s) => s.id), ['s']);
      expect(_line('Es regnet.'), findsOneWidget);
      await _close(tester, controller);
      expect(server.packages, isEmpty);
    });

    testWidgets(
      'shows little more than the page, until there is text',
      (tester) async {
        final (_, controller) = await begun(tester);
        expect(find.byType(SceneRail), findsNothing);
        expect(find.byType(SideColumn), findsNothing);
        for (final later in [publish, search, undo, redo]) {
          expect(later.hitTestable(), findsNothing);
        }
        // Some begin with the characters or their notes.
        for (final view in ['Schreiben', 'Figuren', 'Notizbuch']) {
          expect(
            find.descendant(
              of: find.byType(ViewTabs),
              matching: find.text(view),
            ),
            findsOneWidget,
          );
        }
        await shoot(tester, 'ruhig-leer');
        final tabs = tester.getRect(find.byType(ViewTabs));
        await _write(tester);
        final line = tester.getRect(_line('Fährt hier noch was?'));
        await _pause(tester);
        for (final later in [publish, search, undo, redo]) {
          expect(later.hitTestable(), findsOneWidget);
        }
        // Nothing has moved, and nothing opened by itself.
        expect(find.byType(SceneRail), findsNothing);
        expect(find.byType(SideColumn), findsNothing);
        expect(tester.getRect(_line('Fährt hier noch was?')), line);
        expect(tester.getRect(find.byType(ViewTabs)), tabs);
        await shoot(tester, 'ruhig-mit-text');
        // Everything deleted again can still be had back.
        final desk = _desk(tester), only = desk.place!.id;
        desk.editor.updateScene(only, draft: '');
        await _pause(tester);
        await tester.tap(undo);
        await _pause(tester);
        expect(desk.editor.draft(only).value, 'Fährt hier noch was?');
        expect(tester.widget<IconButton>(_button(redo)).onPressed, isNotNull);
        // From the next time on it looks like every play.
        await _leave(tester);
        await tester.tap(_goOn);
        await tester.pumpAndSettle();
        expect(find.byType(SceneRail), findsOneWidget);
        expect(find.byType(SideColumn), findsOneWidget);
        expect(publish.hitTestable(), findsOneWidget);
        await shoot(tester, 'ruhig-danach');
        await _close(tester, controller);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );

    testWidgets('keeps the columns somebody opens', (tester) async {
      final (_, controller) = await begun(tester);
      await tester.tap(find.byTooltip('Szenen'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byTooltip('Story, Rollen, Prüfung, Notizen, Verlauf'),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SceneRail), findsOneWidget);
      expect(find.byType(SideColumn), findsOneWidget);
      _desk(
        tester,
      ).editor.updateScene(_desk(tester).scenes.single.id, draft: 'Es regnet.');
      await _pause(tester);
      expect(find.byType(SceneRail), findsOneWidget);
      expect(find.byType(SideColumn), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('is calm as well after a look at another view', (tester) async {
      final (_, controller) = await begun(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(ViewTabs),
          matching: find.text('Figuren'),
        ),
      );
      await tester.pumpAndSettle();
      await _leave(tester);
      await tester.tap(_goOn);
      await tester.pumpAndSettle();
      expect(find.byType(SceneRail), findsNothing);
      expect(find.byType(SideColumn), findsNothing);
      expect(publish.hitTestable(), findsNothing);
      await _close(tester, controller);
    });

    testWidgets(
      'has a shorter menu on a phone',
      (tester) async {
        final (_, controller) = await begun(tester, size: _phone);
        Future<List<bool>> offered() async {
          await tester.tap(find.byTooltip('Mehr'));
          await tester.pumpAndSettle();
          final found = [
            for (final action in [
              'Veröffentlichen …',
              'Wiederholen',
              'Suchen und ersetzen',
            ])
              find.text(action).evaluate().isNotEmpty,
          ];
          expect(find.text('Text einfügen …'), findsOneWidget);
          tester.state<NavigatorState>(find.byType(Navigator).last).pop();
          await tester.pumpAndSettle();
          return found;
        }

        expect(await offered(), [false, false, false]);
        await _write(tester);
        expect(await offered(), [true, true, true]);
        await _close(tester, controller);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets('with a card in it looks like every other', (tester) async {
      final server = _author(own: [_play('bus', 'Der letzte Bus')]);
      server.begin('bus').change([
        CardInsert(
          StoryCard.of(CardKind.page, id: 'k', fields: {'title': 'Idee'}),
        ),
      ]);
      final controller = await _open(tester, server, size: _wide);
      await tester.tap(_goOn);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(ViewTabs),
          matching: find.text('Schreiben'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SceneRail), findsOneWidget);
      expect(find.byType(SideColumn), findsOneWidget);
      expect(publish.hitTestable(), findsOneWidget);
      await _close(tester, controller);
    });
  });

  group('Going on', () {
    const word = 'Hier ging es weiter.';

    /// Writes in the line [id] of the long play and leaves it again.
    Future<(SharingServer, AppController)> wrote(
      WidgetTester tester,
      String id, {
      Size size = _wide,
    }) async {
      final server = _author(own: [_play('bus', 'Der letzte Bus')]);
      _long(server);
      final controller = await _open(tester, server, size: size);
      await tester.tap(_goOn);
      await tester.pumpAndSettle();
      // Nothing is known of a last time.
      expect(_desk(tester).place, isNull);
      expect(_line('Zeile 0 der Szene a.'), findsOneWidget);
      _desk(tester).editor.updateBlock(id, text: word);
      await _leave(tester);
      expect(server.plays['bus']!.model.block(id)!.text, word);
      return (server, controller);
    }

    Future<void> again(WidgetTester tester) async {
      await tester.tap(_goOn);
      await tester.pumpAndSettle();
    }

    for (final (device, size, platform) in [
      ('phone', _phone, TargetPlatform.android),
      ('desk', _wide, TargetPlatform.linux),
    ]) {
      testWidgets(
        'is where one wrote last: on a $device',
        (tester) async {
          final (_, controller) = await wrote(tester, 'b20', size: size);
          await again(tester);
          expect(_line(word).hitTestable(), findsOneWidget);
          // At a desk one can type at once; the keyboard of a phone would
          // cover what one wants to read first.
          final phone = device == 'phone';
          expect(_desk(tester).place?.id, phone ? isNull : 'b20');
          expect(tester.testTextInput.isVisible, !phone);
          await shoot(tester, 'weiter-$device');
          await _close(tester, controller);
        },
        variant: TargetPlatformVariant.only(platform),
      );
    }

    testWidgets('finds the place when the line is gone', (tester) async {
      final (server, controller) = await wrote(tester, 'b20');
      final play = server.plays['bus']!
        ..change([
          BlockDelete(['b19', 'b20']),
        ]);
      await again(tester);
      // The copy on the device may be older than what the server says.
      await _pause(tester);
      await _leave(tester);
      await again(tester);
      expect(play.model.block('b20'), isNull);
      expect(_line('Zeile 22 der Szene b.').hitTestable(), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('is somewhere else when a line is asked for', (tester) async {
      final (_, controller) = await wrote(tester, 'b20');
      unawaited(
        openScriptEditor(
          tester.element(find.byType(ProductionsScreen)),
          controller,
          'bus',
          blockId: 'c30',
        ),
      );
      await tester.pumpAndSettle();
      expect(_line('Zeile 30 der Szene c.').hitTestable(), findsOneWidget);
      await _close(tester, controller);
    });

    test('knows the nearest line', () {
      final play = _long(_author()).model;
      final place = LastPlace.of(play.source, 'b20')!;
      String? found() => LastPlace.fromJson(place.toJson()).findIn(play.source);
      void delete(Iterable<String> ids) => play.apply(BlockDelete([...ids]));

      expect(LastPlace.of(play.source, 'nie'), isNull);
      expect(found(), 'b20');
      play.apply(BlockMove(const ['b20'], 'a', null));
      expect(found(), 'b20', reason: 'it went to another scene');
      delete(['b20']);
      expect(found(), 'b21');
      delete([for (var i = 5; i < 40; i++) 'b$i']);
      expect(found(), 'b4', reason: 'the last one left of the scene');
      play.apply(SceneDelete('b'));
      expect(found(), 'c20', reason: 'as far into the play');
      play.apply(SceneDelete('a'));
      delete([for (var i = 1; i < 40; i++) 'c$i']);
      expect(found(), 'c0');
      play.apply(SceneDelete('c'));
      expect(found(), isNull);
    });
  });

  group('The title', () {
    Finder menu(String id) => find.byKey(ValueKey('draft-menu.$id'));
    final field = find.byKey(const ValueKey('script-title'));

    Future<void> ask(WidgetTester tester, String id) async {
      await _tap(tester, menu(id));
      await tester.tap(find.text('Titel ändern'));
      await tester.pumpAndSettle();
    }

    SharingServer bus() =>
        _author(own: [_play('bus', 'Der letzte Bus', secret: true)])
          ..canDelete = true;

    testWidgets('of an own draft is changed in its menu', (tester) async {
      final server = bus(), controller = await _open(tester, bus());
      await _close(tester, controller);
      final app = await _open(tester, server);
      await ask(tester, 'bus');
      // The old one is chosen: typing takes its place.
      final text = tester.widget<TextField>(field).controller!;
      expect(text.selection.textInside(text.text), 'Der letzte Bus');
      await tester.enterText(field, ' ');
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, 'Speichern');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(field, ' Der erste Bus ');
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(server.renames, [
        {'title': 'Der erste Bus', 'version': 1, 'id': 'bus', 'method': 'PUT'},
      ]);
      expect(field, findsNothing);
      expect(find.text('Der erste Bus'), findsOneWidget);
      // The same title again is nothing to ask for.
      await ask(tester, 'bus');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(server.renames, hasLength(1));
      await _close(tester, app);
    });

    testWidgets('changed elsewhere is not written over by accident', (
      tester,
    ) async {
      final server = bus(), controller = await _open(tester, server);
      await ask(tester, 'bus');
      server.describe('bus', {'title': 'Der Nachtbus', 'version': 2});
      await tester.enterText(field, 'Der erste Bus');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(server.production('bus')['title'], 'Der Nachtbus');
      expect(find.textContaining('heißt inzwischen „Der Nachtbus“'), findsOne);
      expect(tester.widget<TextField>(field).controller!.text, 'Der erste Bus');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(server.production('bus')['title'], 'Der erste Bus');
      // Another change of the play is no reason to ask.
      await ask(tester, 'bus');
      server.describe('bus', {'version': 9});
      await tester.enterText(field, 'Der Bus');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(server.production('bus')['title'], 'Der Bus');
      await _close(tester, controller);
    });

    testWidgets('stays in the field when the server cannot be reached', (
      tester,
    ) async {
      final server = bus(), controller = await _open(tester, server);
      await ask(tester, 'bus');
      server.offline = true;
      await tester.enterText(field, 'Der erste Bus');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(NoticeBar), findsWidgets);
      expect(tester.widget<TextField>(field).controller!.text, 'Der erste Bus');
      server.offline = false;
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(server.production('bus')['title'], 'Der erste Bus');
      await _close(tester, controller);
    });

    testWidgets('is up to the owner, and only before it is published', (
      tester,
    ) async {
      final server = _with(SharingServer(role: 'admin', permissions: []), [
        _play('eigen', 'Der letzte Bus', hoursAgo: 1),
        _play('zum-termin', 'Winterstück', hoursAgo: 2, draft: false),
        _play('garten', 'Der Garten', hoursAgo: 3, edition: 1),
        _play('offen', 'Der Umzug', mine: false),
      ])..canDelete = true;
      final controller = await _open(
        tester,
        server,
        size: const Size(390, 1800),
      );
      for (final (id, renames) in [
        ('eigen', true),
        // Everybody knows the production by its name.
        ('zum-termin', false),
        ('offen', false),
      ]) {
        await _tap(tester, menu(id));
        expect(find.text('Entwurf löschen'), findsOneWidget, reason: id);
        expect(
          find.text('Titel ändern'),
          renames ? findsOneWidget : findsNothing,
          reason: id,
        );
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
      }
      expect(menu('garten'), findsNothing);
      await _close(tester, controller);
    });

    for (final (name, size, scale, dark) in [
      ('phone', _phone, 1.0, true),
      ('small-large', const Size(320, 640), 2.0, false),
      ('desk', _wide, 1.0, false),
    ]) {
      testWidgets(
        'can be read and pressed: $name',
        (tester) async {
          final server = bus();
          final controller = await _open(
            tester,
            server,
            size: size,
            textScale: scale,
            dark: dark,
          );
          await ask(tester, 'bus');
          server.describe('bus', {'title': 'Der Nachtbus', 'version': 2});
          await tester.enterText(field, 'Der Bus, der nie abfährt');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Speichern'));
          await tester.pumpAndSettle();
          expect(find.text('Speichern').hitTestable(), findsOneWidget);
          expect(brokenWords(tester), isEmpty);
          await shoot(tester, 'titel-$name');
          await _close(tester, controller);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.android),
      );
    }
  });

  testWidgets('an admin gets to a script from the admin page on a phone', (
    tester,
  ) async {
    final server = SharingServer(role: 'admin', permissions: []);
    final controller = await _open(tester, server);
    await tester.tap(find.byTooltip('Admin'));
    await tester.pumpAndSettle();
    final productions = find.text('Produktionen & Besetzung');
    await tester.scrollUntilVisible(productions, 200);
    await _tap(tester, productions);
    await _tap(tester, find.byKey(const ValueKey('production-$playId')));
    await _tap(tester, find.byKey(const ValueKey('production-editor-script')));
    expect(_written(tester), playId);
    await _close(tester, controller);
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
        () => _author(own: _shelf())..stories = [sharedScenesJson()],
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
        () => SharingServer(permissions: [])..stories = [sharedScenesJson()],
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

    testWidgets('scenes of others stand there without a connection, too', (
      tester,
    ) async {
      final server = SharingServer(permissions: const ['script'])
        ..stories = [sharedScenesJson()];
      final store = MemoryLocalStore();
      for (final offline in [false, true]) {
        if (offline) {
          server.refuseStories = jsonResponse({'error': 'Gerade nicht.'}, 503);
        }
        final controller = await _open(tester, server, store: store);
        expect(find.text('Für dich freigegeben'), findsOneWidget);
        expect(find.text('Von Hannes Vogel · 2 Szenen'), findsOneWidget);
        await _close(tester, controller);
      }
    });

    testWidgets('without a play to rehearse nothing is said to be missing', (
      tester,
    ) async {
      const missing = 'Noch kein Drehbuch freigegeben.';
      for (final (server, says) in [
        (SharingServer(permissions: []), true),
        (SharingServer(permissions: [])..stories = [sharedScenesJson()], false),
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
