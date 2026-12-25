import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/theater_app.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/casting/ui/production_overview_screen.dart';
import 'package:theater_app/features/productions/productions.dart';
import 'package:theater_app/features/scripts/domain/current_production.dart';
import 'package:theater_app/features/script_editor/ui/script_editor_screen.dart';
import 'package:theater_app/features/scripts/scripts.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show jsonResponse, signIn, tapTwice;
import 'script_server_fixture.dart';
import 'story_sharing_fixture.dart';

Future<AppController> _pump(
  WidgetTester tester,
  ScriptServer server,
  Widget Function(AppController) page, {
  double width = 500,
}) async {
  tester.view.physicalSize = Size(width, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = server.controller();
  await signIn(controller);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: page(controller),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _close(WidgetTester tester, AppController controller) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  controller.dispose();
}

Widget _scripts(AppController c) =>
    Scaffold(body: ProductionsScreen(controller: c));

Widget _admin(AppController c) => ProductionsAdminScreen(controller: c);

final _add = find.byKey(const ValueKey('new-script'));
final _save = find.byKey(const ValueKey('editor-save'));
final _takeover = find.byKey(const ValueKey('production-editor-takeover'));

Finder _edit(String id) => find.byKey(ValueKey('production-edit.$id'));

/// The play that is open in the editor.
String _written(WidgetTester tester) => tester
    .widget<ScriptEditorScreen>(find.byType(ScriptEditorScreen))
    .productionId;

Future<void> _back(WidgetTester tester) async {
  tester.state<NavigatorState>(find.byType(Navigator)).pop();
  await tester.pumpAndSettle();
}

Future<void> _editor(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('production-$playId')));
  await tester.pumpAndSettle();
  expect(find.byType(ProductionEditorScreen), findsOneWidget);
}

void main() {
  group('Drehbücher', () {
    for (final (what, server) in [
      ('without the right', () => ScriptServer(permissions: const [])),
      ('without the feature', () => ScriptServer(feature: false)),
    ]) {
      testWidgets('offers no writing $what', (tester) async {
        final controller = await _pump(tester, server(), _scripts);
        expect(find.byType(ProductionCard), findsOneWidget);
        expect(_add, findsNothing);
        expect(find.textContaining('Bearbeiten'), findsNothing);
        await _close(tester, controller);
      });
    }

    testWidgets('only plays of the app can be edited', (tester) async {
      // The other demo play still comes from the old service.
      final server = ScriptServer()
        ..describe(DemoData.secondProductionId, {'scriptSource': 'legacy'});
      final controller = await _pump(tester, server, _scripts);
      expect(_edit(playId), findsOneWidget);
      expect(_edit(DemoData.secondProductionId), findsNothing);
      await tester.tap(_edit(playId));
      await tester.pumpAndSettle();
      expect(_written(tester), playId);
      await _close(tester, controller);
    });

    testWidgets('a story shared for writing along opens in the editor', (
      tester,
    ) async {
      final server = SharingServer()
        ..stories = [sharedStoryJson(id: playId, writes: true)];
      final controller = await _pump(tester, server, _scripts);
      expect(find.text('Von Hannes Vogel · du schreibst mit'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('shared-story.$playId')));
      await tester.pumpAndSettle();
      expect(_written(tester), playId);
      await _close(tester, controller);
    });

    testWidgets('a new play is created once, also after a lost answer', (
      tester,
    ) async {
      final server = ScriptServer();
      final controller = await _pump(tester, server, _scripts);
      await tester.tap(_add);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Neues Stück'), findsOneWidget);
      await tester.tap(_save);
      await tester.pumpAndSettle();
      expect(server.created, isEmpty, reason: 'it needs a title');
      await tester.enterText(
        find.widgetWithText(TextField, 'Titel'),
        ' Der letzte Bus ',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Untertitel'),
        'Eine Komödie',
      );
      await tester.pumpAndSettle();
      server.loseAnswer = true;
      await tapTwice(tester, _save);
      await tester.pumpAndSettle();
      expect(server.created, hasLength(1));
      expect(find.byType(NewScriptScreen), findsOneWidget);
      expect(
        find.widgetWithText(TextField, ' Der letzte Bus '),
        findsOneWidget,
      );
      await tester.tap(_save);
      await tester.pumpAndSettle();
      expect(find.byType(NewScriptScreen), findsNothing);
      expect(_written(tester), 'neues-stueck');
      expect(server.created, hasLength(2));
      expect(server.created.first, server.created.last);
      expect(server.created.last['title'], 'Der letzte Bus');
      expect(server.created.last['subtitle'], 'Eine Komödie');
      expect('${server.created.last['requestId']}'.length, 36);
      expect(controller.productionById('neues-stueck')!.scriptDraft, isTrue);
      expect(
        controller.activeProductions.where((p) => p.id == 'neues-stueck'),
        hasLength(1),
      );
      await _close(tester, controller);
    });

    testWidgets('offline the list does not say that nothing works', (
      tester,
    ) async {
      final server = ScriptServer();
      final controller = await _pump(tester, server, _scripts);
      server.offline = true;
      await controller.refresh();
      await tester.pumpAndSettle();
      // The editor has a copy of its own of what it had open; the other play
      // is of the old service and has no editor.
      expect(find.textContaining('Lesen nur online möglich'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('production.$playId')),
          matching: find.textContaining('Lesen nur online möglich'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('nur online verfügbar'), findsOneWidget);
      await _close(tester, controller);
    });

    for (final width in [390.0, 1440.0]) {
      testWidgets('the button for a new play has a name at $width', (
        tester,
      ) async {
        final controller = await _pump(
          tester,
          ScriptServer(),
          _scripts,
          width: width,
        );
        expect(
          find.descendant(of: _add, matching: find.textContaining('Neues')),
          findsOneWidget,
        );
        await _close(tester, controller);
      });
    }

    testWidgets(
      'a new play is made with the keyboard alone',
      (tester) async {
        tester.view
          ..physicalSize = const Size(1440, 900)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final server = ScriptServer(), store = MemoryLocalStore();
        final credentials = MemoryCredentialStore();
        AppController device() =>
            server.controller(store: store, credentials: credentials);
        final before = device();
        await signIn(before);
        before.dispose();
        final controller = device();
        // With the rail beside the page.
        await tester.pumpWidget(
          TheaterApp(controller: controller, enableDeviceServices: false),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Drehbuch').first);
        await tester.pumpAndSettle();
        await tester.tap(_add);
        await tester.pumpAndSettle();
        final [title, subtitle] = [
          for (final label in ['Titel', 'Untertitel'])
            find.widgetWithText(TextField, label),
        ];
        bool focused(Finder field) => tester
            .widget<EditableText>(
              find.descendant(of: field, matching: find.byType(EditableText)),
            )
            .focusNode
            .hasFocus;
        expect(focused(title), isTrue);
        // Without a title Enter leaves you where you are.
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await tester.pumpAndSettle();
        expect(server.created, isEmpty);
        expect(focused(title), isTrue);
        await tester.enterText(title, 'Der letzte Bus');
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(focused(subtitle), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(
          Focus.of(
            tester.element(find.text('Anlegen und schreiben')),
          ).hasPrimaryFocus,
          isTrue,
        );
        await tester.showKeyboard(title);
        await tester.testTextInput.receiveAction(TextInputAction.go);
        await tester.pumpAndSettle();
        expect(server.created.single['title'], 'Der letzte Bus');
        expect(_written(tester), 'neues-stueck');
        await _close(tester, controller);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    testWidgets('on a phone Enter goes from field to field', (tester) async {
      final server = ScriptServer();
      final controller = await _pump(tester, server, _scripts);
      await tester.ensureVisible(_add);
      await tester.tap(_add);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Titel'), 'Bus');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(server.created, isEmpty);
      tester.testTextInput.enterText('Komödie');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pumpAndSettle();
      expect(server.created.single['title'], 'Bus');
      expect(server.created.single['subtitle'], 'Komödie');
      await _close(tester, controller);
    });

    testWidgets('a refused new play keeps what was typed', (tester) async {
      final server = ScriptServer()
        ..refuse = jsonResponse({'error': 'Hierfür fehlt das Recht.'}, 403);
      final controller = await _pump(tester, server, _scripts);
      await tester.tap(_add);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Titel'), 'Bus');
      await tester.pumpAndSettle();
      await tester.tap(_save);
      await tester.pumpAndSettle();
      expect(find.text('Hierfür fehlt das Recht.'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Bus'), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('a draft is marked and never the current play', (tester) async {
      final server = ScriptServer();
      server.data['productions'] = [
        {
          'id': 'winter2099',
          'title': 'Der letzte Bus',
          'scriptSource': 'app',
          'scriptDraft': true,
          'ensemble': [7],
        },
        ...server.data['productions'] as List,
      ];
      final controller = await _pump(tester, server, _scripts);
      expect(currentProduction(controller)!.id, isNot('winter2099'));
      expect(
        tester
            .widget<ProductionCard>(find.byType(ProductionCard))
            .production
            .id,
        isNot('winter2099'),
      );
      expect(find.text('Entwürfe'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('draft.winter2099')),
          matching: find.widgetWithText(StatePill, 'Entwurf'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Der letzte Bus'));
      await tester.pumpAndSettle();
      expect(_written(tester), 'winter2099');
      await _close(tester, controller);
    });

    testWidgets('a play without a script gets one', (tester) async {
      final server = ScriptServer()..clear(playId);
      final controller = await _pump(tester, server, _scripts);
      Finder card(String text) => find.descendant(
        of: find.byType(ProductionCard),
        matching: find.textContaining(text),
      );
      expect(card('Noch kein Drehbuch'), findsOneWidget);
      expect(card('Drehbuch schreiben'), findsOneWidget);
      expect(card('Lesen'), findsNothing);
      expect(find.byType(DraftRow), findsNothing);
      await tapTwice(tester, _edit(playId));
      await tester.pumpAndSettle();
      expect(server.starts, 1);
      expect(_written(tester), playId);
      await _back(tester);
      // Still the current play, and clearly not published.
      expect(card('Drehbuch noch nicht veröffentlicht'), findsOneWidget);
      expect(card('Bearbeiten'), findsOneWidget);
      expect(find.byKey(const ValueKey('draft.$playId')), findsOneWidget);
      await tester.tap(_edit(playId));
      await tester.pumpAndSettle();
      expect(server.starts, 1);
      expect(_written(tester), playId);
      await _close(tester, controller);
    });

    testWidgets('a row without a script opens the editor and is a draft', (
      tester,
    ) async {
      const id = DemoData.secondProductionId;
      final server = ScriptServer()..clear(id);
      final controller = await _pump(tester, server, _scripts);
      expect(find.text('Noch kein Drehbuch'), findsOneWidget);
      server.refuse = jsonResponse({'error': 'Gerade nicht.'}, 503);
      await tester.tap(_edit(id));
      await tester.pumpAndSettle();
      expect(find.text('Gerade nicht.'), findsOneWidget);
      expect(find.byType(ScriptEditorScreen), findsNothing);
      server.refuse = null;
      await tester.tap(_edit(id));
      await tester.pumpAndSettle();
      expect(_written(tester), id);
      await _back(tester);
      expect(find.byKey(const ValueKey('draft.$id')), findsOneWidget);
      expect(find.byKey(const ValueKey('production.$id')), findsNothing);
      await _close(tester, controller);
    });

    for (final (who, server, says) in [
      ('an author', () => SharingServer(permissions: const ['author']), true),
      ('an editor', () => SharingServer(permissions: const ['script']), false),
      ('an admin', () => SharingServer(role: 'admin'), false),
      (
        'an author on an older server',
        () => SharingServer(permissions: const ['author'], sharing: false),
        false,
      ),
    ]) {
      testWidgets('$who is told who sees what they begin', (tester) async {
        final mine = find.textContaining(
          'Nur du siehst es, bis du es veröffentlichst oder etwas davon '
          'freigibst.',
        );
        final all = find.textContaining('sehen es nur alle, die Drehbücher');
        void check() {
          expect(mine, says ? findsOneWidget : findsNothing);
          expect(all, says ? findsNothing : findsOneWidget);
        }

        final controller = await _pump(
          tester,
          server()..clear(playId),
          (c) => ScriptReaderScreen(controller: c, productionId: playId),
        );
        check();
        Future<void> show(Widget page) async {
          final theme = StageTheme.build(Brightness.light);
          await tester.pumpWidget(MaterialApp(theme: theme, home: page));
          await tester.pumpAndSettle();
        }

        await show(NewScriptScreen(controller: controller));
        check();
        if (controller.user!.isAdmin) {
          await show(_admin(controller));
          await _editor(tester);
          check();
        }
        await _close(tester, controller);
      });
    }

    testWidgets('a secret nobody told of is refused in plain words', (
      tester,
    ) async {
      const refusal = 'Für dieses Stück schreibt schon jemand ein Drehbuch.';
      final server = ScriptServer()
        ..clear(playId)
        ..refuse = jsonResponse({
          'error': refusal,
          'code': 'secret_script',
        }, 409);
      final controller = await _pump(tester, server, _scripts);
      await tester.tap(_edit(playId));
      await tester.pumpAndSettle();
      expect(find.text(refusal), findsOneWidget);
      expect(find.byType(ScriptEditorScreen), findsNothing);
      await _close(tester, controller);
    });

    testWidgets('without the right a missing script is as before', (
      tester,
    ) async {
      final server = ScriptServer(permissions: const [])..clear(playId);
      final controller = await _pump(tester, server, _scripts);
      expect(find.textContaining('Noch kein Drehbuch'), findsNothing);
      expect(_edit(playId), findsNothing);
      await _close(tester, controller);
    });

    testWidgets('the reader says so and offers to write', (tester) async {
      final server = ScriptServer()..clear(playId);
      final controller = await _pump(
        tester,
        server,
        (c) => ScriptReaderScreen(controller: c, productionId: playId),
      );
      expect(find.text('Dieses Stück hat noch kein Drehbuch.'), findsOneWidget);
      await tester.tap(find.text('Drehbuch schreiben'));
      await tester.pumpAndSettle();
      expect(_written(tester), playId);
      await _back(tester);
      expect(
        find.text('Dieses Drehbuch ist noch ein Entwurf.'),
        findsOneWidget,
      );
      // Published there, it can be read on the way back.
      await tester.tap(find.text('Im Editor öffnen'));
      await tester.pumpAndSettle();
      server.describe(playId, {'scriptEdition': 1, 'revision': 'r'});
      await _back(tester);
      expect(find.text('Wo ist der Schlüssel?'), findsOneWidget);
      await _close(tester, controller);
    });

    group('deleting a draft', () {
      const id = 'winter2099';
      final menu = find.byKey(const ValueKey('draft-menu.$id'));
      final row = find.byKey(const ValueKey('draft.$id'));
      ScriptServer drafts() {
        final server = ScriptServer();
        server.data['productions'] = [
          ...server.data['productions'] as List,
          {
            'id': id,
            'title': 'Der letzte Bus',
            'scriptSource': 'app',
            'scriptDraft': true,
          },
        ];
        return server;
      }

      Future<void> ask(WidgetTester tester) async {
        await tester.tap(menu);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Entwurf löschen'));
        await tester.pumpAndSettle();
      }

      testWidgets('asks first and says what goes', (tester) async {
        final server = drafts()
          ..seq = 7
          ..editors = [
            {'id': 3, 'name': 'Sam', 'blockId': null},
          ];
        final controller = await _pump(tester, server, _scripts);
        await ask(tester);
        expect(find.text('Entwurf löschen?'), findsOneWidget);
        expect(find.textContaining('2 Szenen mit 6 Zeilen'), findsOneWidget);
        expect(find.textContaining('Gerade daran: Sam.'), findsOneWidget);
        expect(find.textContaining('nicht rückgängig machen'), findsOneWidget);
        await tester.tap(find.text('Abbrechen'));
        await tester.pumpAndSettle();
        expect(server.deletions, isEmpty);
        expect(row, findsOneWidget);

        await ask(tester);
        await tester.tap(find.text('Löschen'));
        await tester.pumpAndSettle();
        expect(server.deletions, [
          {'seq': 7, 'id': id, 'method': 'DELETE'},
        ]);
        expect(row, findsNothing);
        expect(controller.productionById(id), isNull);
        expect(find.text('Entwurf gelöscht.'), findsOneWidget);
        await _close(tester, controller);
      });

      testWidgets('is offered only to those who may', (tester) async {
        final server = drafts()..canDelete = false;
        final controller = await _pump(tester, server, _scripts);
        expect(row, findsOneWidget);
        expect(menu, findsNothing);
        expect(server.fetches, 0, reason: 'the snapshot says so');
        await _close(tester, controller);
      });

      testWidgets('is done when only the answer got lost', (tester) async {
        final server = drafts();
        final controller = await _pump(tester, server, _scripts);
        await ask(tester);
        server.loseAnswer = true;
        await tester.tap(find.text('Löschen'));
        await tester.pumpAndSettle();
        expect(row, findsNothing);
        expect(find.text('Entwurf gelöscht.'), findsOneWidget);
        await _close(tester, controller);
      });

      testWidgets('stops when somebody wrote on meanwhile', (tester) async {
        final server = drafts();
        final controller = await _pump(tester, server, _scripts);
        await ask(tester);
        server.seq++;
        await tester.tap(find.text('Löschen'));
        await tester.pumpAndSettle();
        expect(find.text('Inzwischen geändert.'), findsOneWidget);
        expect(row, findsOneWidget);
        await _close(tester, controller);
      });

      testWidgets('leaves a play that was there before', (tester) async {
        final server = ScriptServer()
          ..clear(playId)
          ..describe(playId, {'scriptSource': 'app'});
        final controller = await _pump(tester, server, _scripts);
        await tester.tap(find.byKey(const ValueKey('draft-menu.$playId')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Entwurf löschen'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Das Stück selbst bleibt'), findsOneWidget);
        await tester.tap(find.text('Löschen'));
        await tester.pumpAndSettle();
        expect(find.byType(DraftRow), findsNothing);
        expect(find.byType(ProductionCard), findsOneWidget);
        expect(find.textContaining('Noch kein Drehbuch'), findsOneWidget);
        await _close(tester, controller);
      });
    });

    testWidgets('a play that is only a draft is no current play', (
      tester,
    ) async {
      final server = ScriptServer(draft: true);
      server.data['productions'] = [
        jsonMap(
          jsonList(
            server.data['productions'],
          ).firstWhere((p) => jsonMap(p)['id'] == playId),
        ),
      ];
      final controller = await _pump(tester, server, _scripts);
      expect(currentProduction(controller), isNull);
      expect(find.byType(ProductionCard), findsNothing);
      expect(find.text('Entwürfe'), findsOneWidget);
      await _close(tester, controller);
    });
  });

  test('a production keeps where its script comes from', () {
    final production = Production.fromJson(const {
      'id': 'p',
      'title': 'Stück',
      'scriptSource': 'app',
      'scriptEdition': 4,
      'scriptDraft': true,
    });
    final again = Production.fromJson(jsonMap(production.toJson()));
    for (final p in [production, again]) {
      expect(p.isAppScript, isTrue);
      expect(p.isLegacyScript, isFalse);
      expect(p.scriptEdition, 4);
      expect(p.scriptDraft, isTrue);
    }
    final old = Production.fromJson(const {'id': 'p', 'title': 'Stück'});
    expect(old.isAppScript || old.isLegacyScript || old.scriptDraft, isFalse);
    expect(old.toJson().keys.where((k) => k.startsWith('script')), isEmpty);
  });

  group('Admin', () {
    ScriptServer admin({String source = 'legacy', bool feature = true}) =>
        ScriptServer(scriptSource: source, role: 'admin', feature: feature);

    testWidgets('a script is taken over after a question, with its notes', (
      tester,
    ) async {
      final server = admin()
        ..takeoverNotes = [
          {
            'code': 'no_category',
            'text': '2 Zeilen ohne Kategorie.',
            'count': 2,
            'rows': [12, 40],
            'blocks': ['a', 'b'],
          },
          {
            'code': 'scene_order',
            'text': 'Die Szenen stehen anders.',
            'count': 1,
            'rows': <int>[],
            'blocks': <String>[],
          },
        ];
      final controller = await _pump(tester, server, _admin);
      await _editor(tester);
      await tester.tap(_takeover);
      await tester.pumpAndSettle();
      expect(find.text('Drehbuch in die App übernehmen?'), findsOneWidget);
      expect(find.textContaining('erneuter Import ist nicht'), findsOneWidget);
      expect(find.textContaining('Notizen, Lesezeichen'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(server.takeovers, 0);

      await tester.tap(_takeover);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Übernehmen'));
      await tester.pumpAndSettle();
      expect(server.takeovers, 1);
      expect(find.text('Drehbuch übernommen'), findsOneWidget);
      expect(find.text('2 Zeilen ohne Kategorie.'), findsOneWidget);
      expect(find.text('Tabellenzeilen 12, 40'), findsOneWidget);
      expect(find.text('Die Szenen stehen anders.'), findsOneWidget);
      await tester.tap(find.text('Fertig'));
      await tester.pumpAndSettle();
      expect(_takeover, findsNothing);
      expect(
        find.byKey(const ValueKey('production-editor-script')),
        findsOneWidget,
      );
      expect(find.text('Ausgabe 1'), findsOneWidget);
      expect(controller.scripts[playId]?.hasFixedIds, isTrue);
      await tester.tap(find.byKey(const ValueKey('production-editor-script')));
      await tester.pumpAndSettle();
      expect(_written(tester), playId);
      await _close(tester, controller);
    });

    testWidgets('a refused takeover changes nothing', (tester) async {
      final server = admin()
        ..refuse = jsonResponse({'error': 'Der Skriptdienst fehlt.'}, 502);
      final controller = await _pump(tester, server, _admin);
      await _editor(tester);
      await tester.tap(_takeover);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Übernehmen'));
      await tester.pumpAndSettle();
      expect(find.text('Der Skriptdienst fehlt.'), findsOneWidget);
      expect(_takeover, findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('a takeover whose answer got lost shows as done', (
      tester,
    ) async {
      final server = admin()..loseAnswer = true;
      final controller = await _pump(tester, server, _admin);
      await _editor(tester);
      await tester.tap(_takeover);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Übernehmen'));
      await tester.pumpAndSettle();
      expect(server.takeovers, 1);
      expect(_takeover, findsNothing);
      expect(
        find.byKey(const ValueKey('production-editor-script')),
        findsOneWidget,
      );
      await _close(tester, controller);
    });

    testWidgets('a closed script is not opened, and goes on without its '
        'author', (tester) async {
      final server = admin(source: 'app')
        ..describe(playId, {'scriptClosed': true});
      var controller = await _pump(tester, server, _admin);
      await _editor(tester);
      expect(
        find.byKey(const ValueKey('production-editor-script')),
        findsNothing,
      );
      expect(find.text('Ausgabe 2 · daran schreibt der Autor'), findsOneWidget);
      final reopen = find.byKey(const ValueKey('production-editor-reopen'));
      expect(reopen, findsNothing);
      await _close(tester, controller);

      server.describe(playId, {'scriptLeft': true});
      controller = await _pump(tester, server, _admin);
      await _editor(tester);
      await tester.tap(reopen);
      await tester.pumpAndSettle();
      expect(find.textContaining('bleibt verschlossen'), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(server.reopened, 0);
      await tester.tap(reopen);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Weiterführen'));
      await tester.pumpAndSettle();
      expect(server.reopened, 1);
      expect(reopen, findsNothing);
      expect(
        find.byKey(const ValueKey('production-editor-script')),
        findsOneWidget,
      );
      await _close(tester, controller);
    });

    testWidgets('a script is begun for a play and deleted again', (
      tester,
    ) async {
      final server = admin()..clear(playId);
      final controller = await _pump(tester, server, _admin);
      final start = find.byKey(const ValueKey('production-editor-start'));
      final delete = find.byKey(
        const ValueKey('production-editor-delete-draft'),
      );
      await _editor(tester);
      expect(_takeover, findsNothing);
      expect(delete, findsNothing);
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(_written(tester), playId);
      await _back(tester);
      expect(start, findsNothing);
      expect(find.text('Entwurf, noch nicht veröffentlicht'), findsOneWidget);
      expect(find.textContaining('nach der ersten Ausgabe'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('production-editor-casting')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Rollen lassen sich besetzen, sobald'),
        findsOneWidget,
      );
      await _back(tester);

      await tester.tap(delete);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(server.deletions, hasLength(1));
      expect(find.byType(ProductionEditorScreen), findsOneWidget);
      expect(start, findsOneWidget);
      expect(delete, findsNothing);
      await _close(tester, controller);
    });

    testWidgets('the page of a new play closes when it is deleted', (
      tester,
    ) async {
      final server = ScriptServer(role: 'admin', draft: true);
      final controller = await _pump(tester, server, _admin);
      await _editor(tester);
      await tester.tap(
        find.byKey(const ValueKey('production-editor-delete-draft')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(find.byType(ProductionEditorScreen), findsNothing);
      expect(find.byKey(const ValueKey('production-$playId')), findsNothing);
      expect(find.text('Entwurf gelöscht.'), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('the overview of a begun play says why it has no roles', (
      tester,
    ) async {
      final server = admin()
        ..clear(playId)
        ..describe(playId, {'scriptSource': 'app'});
      final controller = await _pump(
        tester,
        server,
        (c) => ProductionOverviewScreen(controller: c, productionId: playId),
      );
      expect(
        find.textContaining('Das Drehbuch wird gerade geschrieben.'),
        findsOneWidget,
      );
      await _close(tester, controller);
    });

    testWidgets('without the feature nothing is offered', (tester) async {
      final controller = await _pump(tester, admin(feature: false), _admin);
      await _editor(tester);
      expect(_takeover, findsNothing);
      expect(
        find.byKey(const ValueKey('production-editor-script')),
        findsNothing,
      );
      await _close(tester, controller);
    });

    testWidgets('a play of the app cannot be imported again', (tester) async {
      final server = admin(source: 'app');
      server.override = (request) =>
          request.url.path.contains('/admin/script-source')
          ? Future.value(
              jsonResponse({
                'productions': [
                  {'id': playId, 'title': 'Licht'},
                  {'id': DemoData.secondProductionId, 'title': 'Foyer'},
                ],
              }),
            )
          : null;
      final controller = await _pump(tester, server, _admin);
      await tester.tap(find.text('Drehbuch importieren'));
      // The busy indicator goes on behind the dialog.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.text('Wird in der App geschrieben'), findsOneWidget);
      expect(find.text('Bereits importiert'), findsOneWidget);
      SimpleDialogOption option(String title) => tester.widget(
        find.ancestor(
          of: find.text(title),
          matching: find.byType(SimpleDialogOption),
        ),
      );
      expect(option('Licht').onPressed, isNull);
      expect(option('Foyer').onPressed, isNotNull);
      await _close(tester, controller);
    });

    testWidgets('a draft is not the newest play', (tester) async {
      final server = admin(source: 'app');
      server.data['productions'] = [
        {
          'id': 'winter2099',
          'title': 'Der letzte Bus',
          'scriptSource': 'app',
          'scriptDraft': true,
        },
        ...server.data['productions'] as List,
      ];
      final controller = await _pump(tester, server, _admin);
      Finder inRow(String id, String text) => find.descendant(
        of: find.byKey(ValueKey('production-$id')),
        matching: find.textContaining(text),
      );
      expect(inRow('winter2099', 'Entwurf'), findsOneWidget);
      expect(inRow('winter2099', 'Neuestes Stück'), findsNothing);
      expect(find.textContaining('Neuestes Stück'), findsOneWidget);
      await _close(tester, controller);
    });
  });
}
