import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/script_editor/ui/script_editor_screen.dart';
import 'package:theater_app/features/scripts/scripts.dart';
import 'package:theater_app/features/scripts/ui/widgets/cue_card.dart';

import 'app_controller_test.dart' show jsonResponse, signIn, tapTwice;
import 'script_server_fixture.dart';

const _lena = 'Wo ist der Schlüssel?';
const _light = 'Warmes Licht, 40 %.';

Future<AppController> _open(
  WidgetTester tester,
  ScriptServer server, {
  Map<String, Object?> prefs = const {},
}) async {
  tester.view.physicalSize = const Size(500, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = server.controller();
  await signIn(controller);
  await controller.loadScript(playId);
  await controller.setPreference(ReaderPreferences.hintCueActionsKey, true);
  final shown = prefs['categories'] ?? const ['direction', 'lighting'];
  for (final MapEntry(:key, :value) in {
    ...prefs,
    'categories': shown,
    'showTechnical': (shown as List).any((c) => c != 'direction'),
  }.entries) {
    await controller.setPreference('reader.$playId.$key', value);
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: ScriptReaderScreen(controller: controller, productionId: playId),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

/// Leaves nothing behind that still polls.
Future<void> _close(WidgetTester tester, AppController controller) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
  controller.dispose();
}

Future<void> _sheet(WidgetTester tester, String text) async {
  await tester.longPress(find.text(text).first);
  await tester.pumpAndSettle();
}

Finder _card(String id) =>
    find.byWidgetPredicate((w) => w is CueCard && w.cue.id == id);

Future<void> _choose(WidgetTester tester, String row) async {
  await tester.ensureVisible(find.text(row));
  await tester.tap(find.text(row));
  await tester.pumpAndSettle();
}

/// The text field of the page to write a line.
final _field = find.descendant(
  of: find.byType(LiveLineScreen),
  matching: find.byType(TextField),
);
final _save = find.byKey(const ValueKey('editor-save'));

const _rows = [
  'Zeile bearbeiten',
  'Cue ändern',
  'Cue eintragen',
  'Cue löschen',
  'Im Editor öffnen',
];

void main() {
  for (final (what, server, notice) in [
    ('without the right', () => ScriptServer(permissions: const []), false),
    ('without the feature', () => ScriptServer(feature: false), false),
    (
      'in what an author keeps to themselves',
      () => ScriptServer()..describe(playId, {'scriptClosed': true}),
      false,
    ),
    (
      'by the crew with a server that does not know their right',
      () => ScriptServer(permissions: const ['cues']),
      false,
    ),
    (
      'by the crew in the archive',
      () =>
          ScriptServer(permissions: const ['cues'], cueEditing: true)
            ..describe(playId, {'archived': true}),
      false,
    ),
    (
      'by the crew in a script of the old service',
      () => ScriptServer(
        permissions: const ['cues'],
        cueEditing: true,
        scriptSource: 'legacy',
      ),
      false,
    ),
    (
      'for a script of the old service',
      () => ScriptServer(scriptSource: 'legacy'),
      true,
    ),
    (
      'of the old service without the right',
      () => ScriptServer(scriptSource: 'legacy', permissions: const []),
      false,
    ),
  ]) {
    testWidgets('nothing can be written $what', (tester) async {
      final controller = await _open(tester, server());
      expect(find.byTooltip('Drehbuch bearbeiten'), findsNothing);
      await _sheet(tester, _light);
      expect(find.text('Lesezeichen setzen'), findsOneWidget);
      for (final row in _rows) {
        expect(find.text(row), findsNothing, reason: row);
      }
      expect(
        find.textContaining('erst in die App übernommen werden'),
        notice ? findsOneWidget : findsNothing,
      );
      if (notice) {
        expect(find.text('Das macht die Theaterleitung.'), findsOneWidget);
      }
      await _close(tester, controller);
    });
  }

  testWidgets('a line is changed for everybody at once, sent once', (
    tester,
  ) async {
    final server = ScriptServer();
    final controller = await _open(tester, server);
    await _sheet(tester, _lena);
    expect(find.text('Cue löschen'), findsNothing, reason: 'spoken text');
    await _choose(tester, 'Zeile bearbeiten');
    expect(find.widgetWithText(TextField, _lena), findsOneWidget);
    // Readers that are open catch up within a minute, not at once.
    expect(find.textContaining('ohne Veröffentlichen'), findsOneWidget);
    expect(find.textContaining('sofort'), findsNothing);
    expect(tester.widget<FilledButton>(_save).onPressed, isNull);
    await tester.enterText(_field, 'Wo ist der alte Schlüssel?');
    await tester.pump();
    await tapTwice(tester, _save);
    await tester.pumpAndSettle();
    expect(find.byType(LiveLineScreen), findsNothing);
    expect(find.text('Wo ist der alte Schlüssel?'), findsOneWidget);
    expect(find.text('Zeile geändert.'), findsOneWidget);
    final package = server.packages.single;
    expect(package['live'], isTrue);
    expect(package['base'], 1);
    expect('${package['batchId']}'.length, 36);
    expect(package['ops'], [
      {
        'op': 'block.update',
        'id': 'lena-1',
        'rev': 1,
        'set': {'text': 'Wo ist der alte Schlüssel?'},
      },
    ]);
    // Marked as changed in this edition, also in words.
    expect(
      tester
          .widgetList<CueCard>(find.byType(CueCard))
          .where((card) => card.changed)
          .map((card) => card.cue.id),
      ['lena-1'],
    );
    await _close(tester, controller);
  });

  testWidgets('who speaks can be changed, by name and stored by id', (
    tester,
  ) async {
    final server = ScriptServer();
    final controller = await _open(tester, server);
    await _sheet(tester, _lena);
    await _choose(tester, 'Zeile bearbeiten');
    await _choose(tester, 'Sprecher');
    await tester.ensureVisible(find.widgetWithText(FilterChip, 'LENA'));
    await tester.tap(find.widgetWithText(FilterChip, 'LENA'));
    await tester.pumpAndSettle();
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(server.packages, isEmpty, reason: 'nobody would speak');
    await tester.ensureVisible(find.widgetWithText(FilterChip, 'OSKAR'));
    await tester.tap(find.widgetWithText(FilterChip, 'OSKAR'));
    await tester.pumpAndSettle();
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(jsonMap(jsonList(server.packages.single['ops']).single)['set'], {
      'roles': ['r-2'],
    });
    expect(server.line('lena-1')['roles'], ['r-2']);
    await _close(tester, controller);
  });

  testWidgets('a cue goes before or after a line, with its category', (
    tester,
  ) async {
    final server = ScriptServer();
    final controller = await _open(
      tester,
      server,
      prefs: {
        'categories': ['direction', 'lighting', 'audio'],
      },
    );
    await _sheet(tester, _lena);
    await _choose(tester, 'Cue eintragen');
    expect(find.textContaining(_lena), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('live-category-audio')));
    await tester.enterText(_field, 'Schritte auf Kies.');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Davor'));
    await tester.pumpAndSettle();
    await tester.tap(_save);
    await tester.pumpAndSettle();
    final op = jsonMap(jsonList(server.packages.single['ops']).single);
    expect(op['op'], 'block.insert');
    expect(op['kind'], 'audio');
    expect(op['sceneId'], '1');
    // The server finds the place in both versions of the script.
    expect((op['before'], op['after']), ('lena-1', null));
    expect(find.text('Cue eingetragen.'), findsOneWidget);
    expect(find.text('Schritte auf Kies.'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Schritte auf Kies.')).dy,
      lessThan(tester.getTopLeft(find.text(_lena)).dy),
    );
    await _close(tester, controller);
  });

  testWidgets('a cue the own view hides says so and can be shown', (
    tester,
  ) async {
    final server = ScriptServer();
    final controller = await _open(
      tester,
      server,
      prefs: {
        'categories': ['direction'],
      },
    );
    await _sheet(tester, _lena);
    await _choose(tester, 'Cue eintragen');
    await tester.enterText(_field, 'Blackout.');
    await tester.pumpAndSettle();
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(find.text('Blackout.'), findsNothing);
    expect(
      find.text('Cue eingetragen. „Licht“ ist in deiner Ansicht ausgeblendet.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Einblenden'));
    await tester.pumpAndSettle();
    expect(find.text('Blackout.'), findsOneWidget);
    expect(controller.preferences['reader.$playId.categories'], [
      'direction',
      'lighting',
    ]);
    await _close(tester, controller);
  });

  testWidgets('a cue is deleted and comes back under its id', (tester) async {
    final server = ScriptServer();
    final controller = await _open(
      tester,
      server,
      prefs: {
        'categories': ['direction', 'lighting'],
        'notes': {
          'light': {'text': 'Heller', 'revision': 'alt', 'sceneId': '1'},
        },
      },
    );
    await _sheet(tester, _light);
    await _choose(tester, 'Cue löschen');
    expect(find.text(_light), findsNothing);
    expect(find.text('Cue gelöscht'), findsOneWidget);
    expect(server.blocks.any((b) => b['id'] == 'light'), isFalse);
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(find.text(_light), findsOneWidget);
    expect(server.lines.map((l) => l['id']), [
      'direction',
      'lena-1',
      'light',
      'oskar-1',
      'cue-a-1',
      'lena-2',
    ]);
    expect(find.byTooltip('Notiz zur Textstelle'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('undoing a deletion never sends or shows the unpublished text', (
    tester,
  ) async {
    final server = ScriptServer();
    server.block('light')['text'] = 'Blackout zum großen Verrat.';
    final controller = await _open(tester, server);
    await _sheet(tester, _light);
    await _choose(tester, 'Cue löschen');
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(find.text(_light), findsOneWidget);
    expect(server.line('light')['text'], _light);
    expect(server.block('light')['text'], 'Blackout zum großen Verrat.');
    expect('${server.packages}', isNot(contains('Verrat')));
    await _close(tester, controller);
  });

  testWidgets('a deletion can be undone after closing the reader', (
    tester,
  ) async {
    final server = ScriptServer();
    final controller = await _open(tester, server);
    await _sheet(tester, _light);
    await _choose(tester, 'Cue löschen');
    expect(server.lines.any((l) => l['id'] == 'light'), isFalse);
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const Scaffold()),
        );
    await tester.pumpAndSettle();
    expect(find.byType(ScriptReaderScreen), findsNothing);
    await tester.tap(find.text('Rückgängig'));
    await tester.pumpAndSettle();
    expect(server.line('light')['text'], _light);
    expect(
      controller.scripts[playId]!.cues.any((c) => c.id == 'light'),
      isTrue,
    );
    await _close(tester, controller);
  });

  for (final gone in ['missing', 'missing_role']) {
    testWidgets('a deletion that cannot be undone says so ($gone)', (
      tester,
    ) async {
      final server = ScriptServer();
      final controller = await _open(tester, server);
      await _sheet(tester, _light);
      await _choose(tester, 'Cue löschen');
      server.refuse = jsonResponse({
        'seq': 2,
        'batches': <Object>[],
        'rejected': [
          {'index': 0, 'reason': gone, 'current': null},
        ],
      });
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(find.text(_light), findsNothing);
      expect(
        find.text(
          'Die Stelle bleibt gelöscht. Ihre Szene oder Rolle gibt es nicht '
          'mehr.',
        ),
        findsOneWidget,
      );
      expect(find.text('Erneut versuchen'), findsNothing);
      await _close(tester, controller);
    });
  }

  testWidgets('automatic microphone cues cannot be changed here', (
    tester,
  ) async {
    final controller = await _open(
      tester,
      ScriptServer(),
      prefs: {
        'categories': ['autoMicrophone'],
      },
    );
    await tester.longPress(_card('cue-a-1'));
    await tester.pumpAndSettle();
    expect(find.text('Automatischer Cue'), findsOneWidget);
    expect(find.text('Zeile bearbeiten'), findsNothing);
    expect(find.text('Cue löschen'), findsNothing);
    expect(find.text('Im Editor öffnen'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('a conflict shows both texts and one of them goes on', (
    tester,
  ) async {
    final server = ScriptServer();
    final controller = await _open(tester, server);
    await _sheet(tester, _lena);
    await _choose(tester, 'Zeile bearbeiten');
    await tester.enterText(_field, 'Mein Text.');
    await tester.pumpAndSettle();
    final block = server.block('lena-1');
    block['text'] = 'Der Text der anderen.';
    block['rev'] = 5;
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(
      find.text('Diese Zeile hat gerade noch jemand geändert.'),
      findsOneWidget,
    );
    expect(find.text('LENA: Mein Text.'), findsOneWidget);
    expect(find.text('LENA: Der Text der anderen.'), findsOneWidget);
    expect(server.block('lena-1')['text'], 'Der Text der anderen.');
    await tester.tap(find.text('Meinen Text nehmen'));
    await tester.pumpAndSettle();
    expect(find.byType(LiveLineScreen), findsNothing);
    expect(server.block('lena-1')['text'], 'Mein Text.');
    expect(find.text('Mein Text.'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('a text that waits for the next edition is shown first', (
    tester,
  ) async {
    final server = ScriptServer();
    final block = server.block('lena-1');
    block['text'] = 'Noch im Entwurf.';
    block['rev'] = 3;
    final controller = await _open(tester, server);
    await _sheet(tester, _lena);
    await _choose(tester, 'Zeile bearbeiten');
    expect(
      find.text('In der Arbeitsfassung steht hier schon etwas anderes.'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Den anderen Text nehmen'));
    await tester.tap(find.text('Den anderen Text nehmen'));
    await tester.pumpAndSettle();
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(find.text('Noch im Entwurf.'), findsOneWidget);
    expect(server.line('lena-1')['text'], 'Noch im Entwurf.');
    await _close(tester, controller);
  });

  for (final mine in [true, false]) {
    testWidgets('a line that became something else is taken as a whole, '
        '${mine ? 'the own' : 'the other'} one', (tester) async {
      final server = ScriptServer();
      server.block('lena-1')
        ..['kind'] = 'direction'
        ..['roles'] = <String>[]
        ..['text'] = 'Lena sucht den Schlüssel.'
        ..['rev'] = 3;
      final controller = await _open(tester, server);
      await _sheet(tester, _lena);
      await _choose(tester, 'Zeile bearbeiten');
      expect(find.text('LENA: $_lena'), findsOneWidget);
      expect(find.text('Regie: Lena sucht den Schlüssel.'), findsOneWidget);
      final choice = find.text(
        mine ? 'Meinen Text nehmen' : 'Den anderen Text nehmen',
      );
      await tester.ensureVisible(choice);
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(
        find.text('Sprecher'),
        mine ? findsOneWidget : findsNothing,
        reason: 'only spoken lines have somebody to speak them',
      );
      await tester.tap(_save);
      await tester.pumpAndSettle();
      expect(find.byType(LiveLineScreen), findsNothing);
      final expected = mine
          ? ('dialogue', 'LENA', _lena)
          : ('direction', '', 'Lena sucht den Schlüssel.');
      for (final (line, kind) in [
        (server.line('lena-1'), 'category'),
        (server.block('lena-1'), 'kind'),
      ]) {
        expect((
          line[kind],
          jsonList(line['roles']).join(),
          line['text'],
        ), expected);
      }
      await _close(tester, controller);
    });
  }

  testWidgets('a role only the draft has is named, not by its id', (
    tester,
  ) async {
    final server = ScriptServer();
    server.sourceRoles = [
      ...server.roles,
      {'id': '7c1e', 'name': 'DORA'},
    ];
    server.block('lena-1')
      ..['roles'] = ['7c1e']
      ..['rev'] = 3;
    final controller = await _open(tester, server);
    await _sheet(tester, _lena);
    await _choose(tester, 'Zeile bearbeiten');
    expect(find.text('DORA: $_lena'), findsOneWidget);
    await tester.ensureVisible(find.text('Den anderen Text nehmen'));
    await tester.tap(find.text('Den anderen Text nehmen'));
    await tester.pumpAndSettle();
    expect(find.text('DORA'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('a line that is gone keeps what was typed', (tester) async {
    final server = ScriptServer();
    server.blocks.removeWhere((b) => b['id'] == 'lena-1');
    final controller = await _open(tester, server);
    await _sheet(tester, _lena);
    await _choose(tester, 'Zeile bearbeiten');
    await tester.enterText(_field, 'Mein Text.');
    await tester.pumpAndSettle();
    expect(
      find.text('Diese Zeile steht nicht mehr in der Arbeitsfassung.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextField, 'Mein Text.'), findsOneWidget);
    expect(server.packages, isEmpty);
    await _close(tester, controller);
  });

  testWidgets('a lost answer keeps the text and counts once', (tester) async {
    final server = ScriptServer();
    final controller = await _open(tester, server);
    await _sheet(tester, _light);
    await _choose(tester, 'Cue eintragen');
    await tester.enterText(_field, 'Nebel.');
    await tester.pumpAndSettle();
    server.loseAnswer = true;
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(find.byType(LiveLineScreen), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Nebel.'), findsOneWidget);
    expect(server.packages, hasLength(1));
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(find.byType(LiveLineScreen), findsNothing);
    expect(server.packages, hasLength(2));
    expect(server.packages.first['batchId'], server.packages.last['batchId']);
    expect(server.lines.where((l) => l['text'] == 'Nebel.'), hasLength(1));
    await _close(tester, controller);
  });

  testWidgets('written on after a lost answer, nothing is doubled', (
    tester,
  ) async {
    final server = ScriptServer();
    final controller = await _open(tester, server);
    await _sheet(tester, _light);
    await _choose(tester, 'Cue eintragen');
    await tester.enterText(_field, 'Nebel.');
    await tester.pumpAndSettle();
    server.loseAnswer = true;
    await tester.tap(_save);
    await tester.pumpAndSettle();
    await tester.enterText(_field, 'Nebel, viel davon.');
    await tester.pumpAndSettle();
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(find.byType(LiveLineScreen), findsNothing);
    expect(
      [
        for (final line in server.lines)
          if ('${line['text']}'.startsWith('Nebel')) line['text'],
      ],
      ['Nebel, viel davon.'],
    );
    await _close(tester, controller);
  });

  testWidgets('a refusal is said and keeps the text', (tester) async {
    final server = ScriptServer();
    final controller = await _open(tester, server);
    await _sheet(tester, _lena);
    await _choose(tester, 'Zeile bearbeiten');
    await tester.enterText(_field, 'Mein Text.');
    await tester.pumpAndSettle();
    server.refuse = jsonResponse({'error': 'Hierfür fehlt das Recht.'}, 403);
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(find.text('Hierfür fehlt das Recht.'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Mein Text.'), findsOneWidget);
    await _close(tester, controller);
  });

  testWidgets('without a connection the rows say so', (tester) async {
    final server = ScriptServer();
    final controller = await _open(tester, server);
    server.offline = true;
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(controller.isOffline, isTrue);
    await _sheet(tester, _light);
    expect(find.text('Nur mit Verbindung'), findsNWidgets(3));
    await tester.tap(find.text('Zeile bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.byType(LiveLineScreen), findsNothing);
    await _close(tester, controller);
  });

  testWidgets('the editor opens at the line, or where one is reading', (
    tester,
  ) async {
    final controller = await _open(tester, ScriptServer());
    await _sheet(tester, _light);
    await _choose(tester, 'Im Editor öffnen');
    ScriptEditorScreen editor() =>
        tester.widget(find.byType(ScriptEditorScreen));
    expect(editor().productionId, playId);
    expect(editor().blockId, 'light');
    Navigator.pop(tester.element(find.byType(ScriptEditorScreen)));
    await tester.pumpAndSettle();
    expect(find.text(_light), findsOneWidget);

    await tester.tap(find.byTooltip('Weitere Aktionen'));
    await tester.pumpAndSettle();
    await _choose(tester, 'Drehbuch bearbeiten');
    expect(editor().blockId, 'direction');
    Navigator.pop(tester.element(find.byType(ScriptEditorScreen)));
    await tester.pumpAndSettle();
    await _close(tester, controller);
  });

  testWidgets('unsaved text is not left without a question', (tester) async {
    final controller = await _open(tester, ScriptServer());
    await _sheet(tester, _lena);
    await _choose(tester, 'Zeile bearbeiten');
    await tester.enterText(_field, 'Mein Text.');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    await _close(tester, controller);
  });

  group('the crew', () {
    ScriptServer crew() =>
        ScriptServer(permissions: const ['cues'], cueEditing: true);
    JsonMap sent(ScriptServer server) =>
        jsonMap(jsonList(server.packages.last['ops']).single);

    for (final (who, start) in [
      ('with their right', crew),
      (
        'and whoever edits scripts in what others keep to themselves',
        () =>
            ScriptServer(cueEditing: true)
              ..describe(playId, {'scriptClosed': true}),
      ),
    ]) {
      testWidgets('$who gets at cues, not at the text', (tester) async {
        final server = start();
        final controller = await _open(tester, server);
        for (final (text, rows) in [
          (_light, ['Cue ändern', 'Cue eintragen', 'Cue löschen']),
          (_lena, ['Cue eintragen']),
          ('Die Bühne ist leer.', ['Cue eintragen']),
        ]) {
          await _sheet(tester, text);
          for (final row in [..._rows, 'Regieanweisung löschen']) {
            expect(
              find.text(row),
              rows.contains(row) ? findsOneWidget : findsNothing,
              reason: '$text: $row',
            );
          }
          Navigator.pop(tester.element(find.text('Cue eintragen')));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byTooltip('Weitere Aktionen'));
        await tester.pumpAndSettle();
        expect(find.text('Cue-Liste'), findsOneWidget);
        expect(find.text('Drehbuch bearbeiten'), findsNothing);
        expect(server.fetches, 0);
        await _close(tester, controller);
      });
    }

    testWidgets('changes, adds and removes cues for everybody at once', (
      tester,
    ) async {
      final server = crew();
      // What only the author knows of.
      server.block('light')['text'] = 'Blackout zum großen Verrat.';
      final controller = await _open(tester, server);
      await _sheet(tester, _light);
      await _choose(tester, 'Cue ändern');
      expect(find.widgetWithText(TextField, _light), findsOneWidget);
      expect(
        find.byKey(const ValueKey('live-category-direction')),
        findsNothing,
      );
      expect(find.textContaining('Arbeitsfassung'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('live-category-audio')));
      await tester.enterText(_field, 'Kaltes Licht.');
      await tester.pumpAndSettle();
      await tester.tap(_save);
      await tester.pumpAndSettle();
      expect(sent(server), {
        'op': 'block.update',
        'id': 'light',
        'rev': 0,
        'set': {'text': 'Kaltes Licht.', 'kind': 'audio'},
        'was': {'text': _light, 'kind': 'lighting'},
      });
      expect(server.packages.last['base'], 0);
      expect(server.line('light')['text'], 'Kaltes Licht.');
      expect(
        find.text(
          'Cue geändert. „Ton / Einspieler“ ist in deiner Ansicht '
          'ausgeblendet.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Einblenden'));
      await tester.pumpAndSettle();

      await _sheet(tester, _lena);
      await _choose(tester, 'Cue eintragen');
      expect(
        find.byKey(const ValueKey('live-category-direction')),
        findsNothing,
      );
      await tester.enterText(_field, 'Spot auf Lena.');
      await tester.pumpAndSettle();
      await tester.tap(_save);
      await tester.pumpAndSettle();
      expect(find.text('Cue eingetragen.'), findsOneWidget);
      expect(find.text('Spot auf Lena.'), findsOneWidget);

      await _sheet(tester, 'Kaltes Licht.');
      await _choose(tester, 'Cue löschen');
      expect(find.text('Kaltes Licht.'), findsNothing);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(find.text('Kaltes Licht.'), findsOneWidget);
      expect(server.fetches, 0);
      await _close(tester, controller);
    });

    testWidgets('decides when somebody else was faster', (tester) async {
      final server = crew();
      final controller = await _open(tester, server);
      await _sheet(tester, _light);
      await _choose(tester, 'Cue ändern');
      await tester.enterText(_field, 'Kaltes Licht.');
      await tester.pumpAndSettle();
      server.line('light')['text'] = 'Gelbes Licht.';
      await tester.tap(_save);
      await tester.pumpAndSettle();
      expect(
        find.text('Diesen Cue hat gerade noch jemand geändert.'),
        findsOneWidget,
      );
      expect(find.text('Gelbes Licht.'), findsOneWidget);
      await tester.ensureVisible(find.text('Meinen Text nehmen'));
      await tester.tap(find.text('Meinen Text nehmen'));
      await tester.pumpAndSettle();
      expect(find.byType(LiveLineScreen), findsNothing);
      expect(server.line('light')['text'], 'Kaltes Licht.');
      expect(find.text('Cue geändert.'), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('keeps what was typed for a cue that is gone', (tester) async {
      final server = crew();
      final controller = await _open(tester, server);
      await _sheet(tester, _light);
      await _choose(tester, 'Cue ändern');
      await tester.enterText(_field, 'Kaltes Licht.');
      await tester.pumpAndSettle();
      server.lines.removeWhere((l) => l['id'] == 'light');
      await tester.tap(_save);
      await tester.pumpAndSettle();
      expect(find.text('Diesen Cue gibt es nicht mehr.'), findsOneWidget);
      expect(find.textContaining('Arbeitsfassung'), findsNothing);
      expect(find.widgetWithText(TextField, 'Kaltes Licht.'), findsOneWidget);
      await _close(tester, controller);
    });

    testWidgets('may go on writing after a lost answer', (tester) async {
      final server = crew();
      final controller = await _open(tester, server);
      for (final (row, first, then) in [
        ('Cue ändern', 'Kaltes Licht.', 'Kaltes Licht, 20 %.'),
        ('Cue eintragen', 'Nebel.', 'Nebel, viel davon.'),
      ]) {
        await _sheet(
          tester,
          row == 'Cue ändern' ? _light : 'Kaltes Licht, 20 %.',
        );
        await _choose(tester, row);
        await tester.enterText(_field, first);
        await tester.pumpAndSettle();
        server.loseAnswer = true;
        await tester.tap(_save);
        await tester.pumpAndSettle();
        expect(find.byType(LiveLineScreen), findsOneWidget);
        await tester.enterText(_field, then);
        await tester.pumpAndSettle();
        await tester.tap(_save);
        await tester.pumpAndSettle();
        expect(find.byType(LiveLineScreen), findsNothing, reason: row);
        expect(server.lines.where((l) => l['text'] == then), hasLength(1));
        expect(server.lines.where((l) => l['text'] == first), isEmpty);
      }
      expect(server.lines, hasLength(7));
      await _close(tester, controller);
    });
  });

  group('lines changed in the newest edition', () {
    testWidgets('are marked, those of older ones not', (tester) async {
      final server = ScriptServer()..edition = 3;
      server.line('lena-1')['changedIn'] = 3;
      server.line('oskar-1')['changedIn'] = 2;
      final semantics = tester.ensureSemantics();
      final controller = await _open(tester, server);
      final marked = [
        for (final card in tester.widgetList<CueCard>(find.byType(CueCard)))
          if (card.changed) card.cue.id,
      ];
      expect(marked, ['lena-1']);
      expect(
        find.bySemanticsLabel(RegExp('In der neuesten Ausgabe geändert')),
        findsOneWidget,
      );
      await _sheet(tester, _lena);
      expect(find.text('In Ausgabe 3 geändert'), findsOneWidget);
      semantics.dispose();
      await _close(tester, controller);
    });

    testWidgets('are not marked in the first edition', (tester) async {
      final server = ScriptServer()..edition = 1;
      server.line('lena-1')['changedIn'] = 1;
      final controller = await _open(tester, server);
      expect(
        tester
            .widgetList<CueCard>(find.byType(CueCard))
            .where((card) => card.changed),
        isEmpty,
      );
      await _close(tester, controller);
    });

    testWidgets('say so while learning without giving the text away', (
      tester,
    ) async {
      final server = ScriptServer(permissions: const []);
      server.line('lena-1')['changedIn'] = 2;
      final semantics = tester.ensureSemantics();
      final controller = await _open(
        tester,
        server,
        prefs: {
          'mode': 'practice',
          'roles': ['LENA'],
        },
      );
      expect(find.textContaining(_lena), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('In der neuesten Ausgabe geändert')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('Schlüssel\\?')), findsNothing);
      await tester.longPress(_card('lena-1'));
      await tester.pumpAndSettle();
      expect(find.text('In Ausgabe 2 geändert'), findsOneWidget);
      expect(find.textContaining(_lena), findsNothing);
      semantics.dispose();
      await _close(tester, controller);
    });
  });
}
