import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
// To see what is shared.
// ignore: depend_on_referenced_packages
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/script_editor/ui/planning/printing/printout_pdf_exporter.dart';
import 'package:theater_app/features/script_editor/ui/story/sharing/shared_story_screen.dart';
import 'package:theater_app/features/scripts/data/cue_list_pdf_exporter.dart';
import 'package:theater_app/features/scripts/scripts.dart';
import 'package:theater_app/features/scripts/ui/widgets/cue_card.dart';
import 'package:theater_app/features/scripts/ui/widgets/reader_list.dart';

import 'app_controller_test.dart' show signIn;
import 'page_quality.dart';
import 'story_fixture.dart' show loadStoryFonts, shoot;
import 'probentag_fixture.dart';
import 'script_server_fixture.dart' show ScriptServer;
import 'story_sharing_fixture.dart';

typedef _Line = (String scene, String kind, String role, String text);

/// An invented play as the ensemble gets it.
const _lines = <_Line>[
  ('a', 'scene', '', 'Der Aushang'),
  ('a', 'lighting', '', 'Saallicht aus, warmes Licht auf den Tresen'),
  ('a', 'direction', '', 'MARTA hängt einen Zettel an die Wand.'),
  ('a', 'audio', '', 'Hammerschläge, dreimal'),
  ('a', 'dialogue', 'PAUL', 'Und wer nicht mitfährt?'),
  ('a', 'dialogue', 'MARTA', 'Der hilft beim Umzug von Frau Kröger.'),
  ('a', 'lighting', '', 'Tresen dunkler'),
  ('a', 'audio', '', 'Vereinsglocke, zweimal'),
  ('b', 'scene', '', 'Szene 10.5'),
  ('b', 'direction', '', 'Alle steigen ein.'),
  ('b', 'dialogue', 'PAUL', 'Weiter!'),
  ('b', 'technical', '', '= Umbau; „Bus“ von "links"'),
  ('c', 'scene', '', 'An der Haltestelle'),
  ('c', 'props', '', 'Schlüsselbund unter die Bank'),
  ('c', 'dialogue', 'MARTA', '(leise)'),
  ('c', 'lighting', '', 'Blackout'),
];

JsonMap _json({
  Iterable<_Line> lines = _lines,
  int edition = 3,
  Set<String> scenes = const {'a', 'b', 'c'},
}) => {
  'productionId': 'bus',
  'revision': 'r$edition',
  'edition': edition,
  'roles': [
    {'id': 'PAUL', 'name': 'PAUL'},
    {'id': 'MARTA', 'name': 'MARTA'},
  ],
  'scenes': [
    for (final (i, (id, number, title)) in const [
      ('a', '1', 'Der Aushang'),
      ('b', '10.5', 'Szene 10.5'),
      ('c', '11', 'An der Haltestelle'),
    ].indexed)
      if (scenes.contains(id))
        {'id': id, 'number': number, 'title': title, 'ordinal': i},
  ],
  'cues': [
    for (final (i, (scene, kind, role, text)) in lines.indexed)
      if (scenes.contains(scene))
        {
          'id': 'l$i',
          'ordinal': i,
          'sceneId': scene,
          'category': kind,
          'role': role,
          'text': text,
        },
  ],
};

ScriptDocument _script({
  Iterable<_Line> lines = _lines,
  int edition = 3,
  Set<String> scenes = const {'a', 'b', 'c'},
}) => ScriptDocument.fromJson(
  _json(lines: lines, edition: edition, scenes: scenes),
);

List<String> _names(List<CueScene> scenes) => [
  for (final scene in scenes)
    for (final cue in scene.cues) cue.name,
];

CueEntry _cue(List<CueScene> scenes, String name) =>
    scenes.expand((s) => s.cues).firstWhere((cue) => cue.name == name);

Finder _row(String id) => find.byKey(ValueKey('cue-row-$id'));

/// Keeps what would go to the share sheet.
class _Shares extends SharePlatform {
  final List<ShareParams> sent = [];

  @override
  Future<ShareResult> share(ShareParams params) async {
    sent.add(params);
    return ShareResult.unavailable;
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('de'));
  setUpAll(loadStoryFonts);

  group('the cues of a script', () {
    final all = documentCues(_script());

    test('stand in playing order, each kind counted on its own', () {
      expect(all.map((s) => s.name), [
        'Szene 1 · Der Aushang',
        'Szene 10.5',
        'Szene 11 · An der Haltestelle',
      ]);
      expect(_names(all), [
        'Licht 1',
        'Ton 1',
        'Licht 2',
        'Ton 2',
        'Technik 1',
        'Requisite 1',
        'Licht 3',
      ]);
    });

    test('wait for the last words, a direction or the beginning', () {
      expect(_cue(all, 'Licht 1').after, isNull);
      // A new scene begins anew.
      expect(_cue(all, 'Requisite 1').after, isNull);
      final direction = _cue(all, 'Ton 1').after!;
      expect(direction.isDirection, isTrue);
      expect(direction.speaker, '');
      expect(direction.words, 'MARTA hängt einen Zettel an die Wand.');
      // Several cues at one place wait for the same.
      for (final name in ['Licht 2', 'Ton 2']) {
        final spoken = _cue(all, name).after!;
        expect(spoken.speaker, 'MARTA');
        expect(spoken.words, 'Der hilft beim Umzug von Frau Kröger.');
      }
      expect(_cue(all, 'Licht 3').after!.words, '(leise)');
    });

    test('keep their numbers when only some are shown', () {
      expect(_names(cuesOfKinds(all, {'lighting'})), [
        'Licht 1',
        'Licht 2',
        'Licht 3',
      ]);
      final technical = cuesOfKinds(all, {'technical', 'props'});
      expect(technical.map((s) => s.id), ['b', 'c']);
      expect(cuesOfKinds(all, {'microphone'}), isEmpty);
      expect(cuesOfKinds(all, null), same(all));
    });

    test('of some scenes say nothing about the others', () {
      final some = documentCues(_script(scenes: {'c'}));
      expect(some.single.id, 'c');
      expect(_names(some), ['Requisite 1', 'Licht 1']);
    });

    test('for microphones the app works out itself count apart', () {
      final json = _json();
      (json['cues']! as List).insertAll(1, <Map<String, Object>>[
        {
          'id': 'auto',
          'ordinal': 1,
          'sceneId': 'a',
          'category': 'microphone',
          'text': 'PAUL (2), MARTA',
          'isAutoMic': true,
          'micCueType': 'EIN',
        },
        {
          'id': 'mine',
          'ordinal': 1,
          'sceneId': 'a',
          'category': 'microphone',
          'text': 'Ersatz bereit',
          'microphone': '4',
        },
      ]);
      final document = ScriptDocument.fromJson(json);
      final scenes = documentCues(document);
      expect(_cue(scenes, 'Auto-Mikro 1').text, 'EIN: PAUL (2), MARTA');
      expect(_cue(scenes, 'Mikrofon 1').text, 'Ersatz bereit · Mikro 4');
      expect(
        _names(documentCues(document, automatic: false)),
        isNot(contains('Auto-Mikro 1')),
      );
    });

    test('are none without a text, and none in an empty play', () {
      final empty = _script(
        lines: const [
          ('a', 'scene', '', 'Der Aushang'),
          ('a', 'lighting', '', '  '),
        ],
      );
      expect(documentCues(empty), isEmpty);
      const nothing = ScriptDocument(
        productionId: 'x',
        revision: '1',
        scenes: [],
        roles: [],
        cues: [],
      );
      expect(documentCues(nothing), isEmpty);
      expect(hasWrittenCues(nothing), isFalse);
      expect(hasWrittenCues(_script()), isTrue);
    });

    test('of a long play are there at once', () {
      final long = _script(
        lines: [
          for (var i = 0; i < 4000; i++)
            i.isEven
                ? ('a', 'dialogue', 'PAUL', 'Noch ein Satz mit Worten. ' * 8)
                : ('a', 'lighting', '', 'Stimmung $i'),
        ],
      );
      final watch = Stopwatch()..start();
      expect(_names(documentCues(long)).last, 'Licht 2000');
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    });
  });

  group('the table', () {
    test('has a row for each cue and text where Excel would guess', () {
      final rows = cueTable(documentCues(_script())).split('\r\n');
      expect(rows.first, 'Art;Nr.;Szene;Titel;Stichwort von;Stichwort;Cue');
      expect(
        rows[1],
        'Licht;1;Szene 1;Der Aushang;;Am Anfang der Szene;'
        'Saallicht aus, warmes Licht auf den Tresen',
      );
      expect(
        rows[2],
        'Ton;1;Szene 1;Der Aushang;Regie;'
        'MARTA hängt einen Zettel an die Wand.;Hammerschläge, dreimal',
      );
      expect(
        rows[5],
        'Technik;1;Szene 10.5;;PAUL;Weiter!;'
        '"\'= Umbau; „Bus“ von ""links"""',
      );
      expect(rows, hasLength(9));
      expect(rows.last, '');
    });

    test('never runs as a formula and keeps odd texts whole', () {
      for (final sign in ['=', '+', '-', '@', '＝', '＋', '－', '＠']) {
        expect(csvField('${sign}1+1'), "'${sign}1+1");
        expect(csvField(' \t${sign}1+1'), "'${sign}1+1");
      }
      expect(csvField('=HYPERLINK("x";"y")'), '"\'=HYPERLINK(""x"";""y"")"');
      expect(csvField('eins\r\nzwei\rdrei'), '"eins\nzwei\ndrei"');
      expect(csvField('a\tb'), 'a b');
      expect(csvField('„Los!“ – 3-mal'), '„Los!“ – 3-mal');
      expect(csvField('… und dann'), '… und dann');
      expect(csvField(''), '');
    });

    test('is a file a German Excel reads', () {
      final file = cueTableFile('Tür;ß\r\n');
      expect(file.take(3), [0xef, 0xbb, 0xbf]);
      expect(utf8.decode(file.sublist(3)), 'Tür;ß\r\n');
      expect(
        cueTableName('Wer? Wie: "Was"/Warum', version: 'Ausgabe 3'),
        'Wer Wie Was Warum – Cue-Liste (Ausgabe 3)',
      );
      expect(cueTableName('Der Bus'), 'Der Bus – Cue-Liste');
    });
  });

  test('prints what the reader shows, with the edition', () async {
    final scenes = documentCues(_script());
    final job = cueListJob(scenes, title: 'Der letzte Bus', edition: 3);
    expect(job.fileName, 'Der letzte Bus – Cue-Liste (Ausgabe 3).pdf');
    final file = await buildPrintout(job);
    expect(latin1.decode(file), startsWith('%PDF'));
    final dir = Platform.environment['STORY_SHOTS'] ?? '';
    if (dir.isNotEmpty) File('$dir/cue-liste.pdf').writeAsBytesSync(file);
  });

  group('the page', () {
    late ScriptDocument document;
    late ValueNotifier<int> changes;
    String? kind, popped;

    setUp(() {
      document = _script();
      changes = ValueNotifier(0);
      kind = popped = null;
    });

    Widget page({bool selection = false, String? near, CueEditing? editing}) =>
        CueListScreen(
          editing: editing,
          title: 'Der letzte Bus',
          document: () => document,
          changes: changes,
          nearCueId: near,
          kind: kind,
          onKind: (value) => kind = value,
          selection: selection,
        );

    Future<void> open(
      WidgetTester tester,
      Widget page, {
      Brightness brightness = Brightness.light,
    }) async {
      await tester.pumpWidget(
        stageApp(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => popped = await Navigator.push<String>(
                context,
                MaterialPageRoute(builder: (_) => page),
              ),
              child: const Text('Los'),
            ),
          ),
          brightness: brightness,
        ),
      );
      await tester.tap(find.text('Los'));
      await tester.pumpAndSettle();
    }

    testWidgets('filters, keeps the numbers and leads to the line', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 1600));
      await open(tester, page());
      expect(find.text('Ausgabe 3 · Der letzte Bus'), findsOneWidget);
      expect(find.textContaining('gelten für Ausgabe 3'), findsOneWidget);
      expect(find.text('Licht 1'), findsOneWidget);
      expect(find.text('Technik 1'), findsOneWidget);
      // There are none of these.
      expect(find.text('Mikrofon'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('cues-audio')));
      await tester.pumpAndSettle();
      expect(kind, 'audio');
      expect(find.text('Licht 1'), findsNothing);
      expect(find.text('Ton 2'), findsOneWidget);
      expect(find.text('Szene 10.5'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('cues-all')));
      await tester.pumpAndSettle();
      expect(kind, isNull);
      await tester.tap(_row('l11'));
      await tester.pumpAndSettle();
      expect(popped, 'l11');
    });

    testWidgets('hands over what it shows as a table', (tester) async {
      setDevice(tester, const Size(390, 844));
      final before = SharePlatform.instance, shares = _Shares();
      SharePlatform.instance = shares;
      addTearDown(() => SharePlatform.instance = before);
      kind = 'audio';
      await open(tester, page());
      await tester.tap(find.byKey(const ValueKey('cue-list-take')));
      await tester.pumpAndSettle();
      expect(find.text('Drucken / PDF'), findsOneWidget);
      await tester.tap(find.text('Als Tabelle speichern (CSV)'));
      await tester.pumpAndSettle();
      final sent = shares.sent.single;
      expect(sent.fileNameOverrides, [
        'Der letzte Bus – Cue-Liste (Ausgabe 3).csv',
      ]);
      expect(sent.sharePositionOrigin, isNotNull);
      final bytes = await tester.runAsync(sent.files!.single.readAsBytes);
      final rows = utf8.decode(bytes!).trim().split('\r\n');
      expect(rows, hasLength(3));
      expect(rows.last, startsWith('Ton;2;Szene 1;'));
    });

    testWidgets('begins at the place in view and takes a new version', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 420));
      await open(tester, page(near: 'l13'));
      expect(_row('l13').hitTestable(), findsOneWidget);
      expect(find.text('Szene 11 · An der Haltestelle'), findsOneWidget);
      document = _script(
        edition: 4,
        lines: [
          ..._lines.take(13),
          ('c', 'props', '', 'Fahrplan an die Haltestelle'),
          ..._lines.skip(13),
        ],
      );
      changes.value++;
      await tester.pumpAndSettle();
      expect(find.text('Ausgabe 4 · Der letzte Bus'), findsOneWidget);
      expect(find.text('Requisite 2'), findsOneWidget);
    });

    testWidgets('without cues says so', (tester) async {
      setDevice(tester, const Size(390, 844));
      document = _script(lines: const [('a', 'dialogue', 'PAUL', 'Ja.')]);
      await open(tester, page());
      expect(find.text('Hier stehen noch keine Cues.'), findsOneWidget);
      expect(find.byKey(const ValueKey('cue-list-take')), findsNothing);
    });

    testWidgets('of some scenes stays in the app', (tester) async {
      setDevice(tester, const Size(390, 844));
      document = _script(scenes: {'c'});
      await open(tester, page(selection: true));
      expect(find.textContaining('die du liest'), findsOneWidget);
      expect(find.byKey(const ValueKey('cue-list-take')), findsNothing);
      expect(find.text('Licht 1'), findsOneWidget);
    });

    testWidgets('looks right', (tester) async {
      setDevice(tester, const Size(390, 844));
      for (final (name, size, brightness, scale) in const [
        ('cue-liste-handy', Size(390, 844), Brightness.light, 1.0),
        ('cue-liste-handy-dunkel', Size(390, 844), Brightness.dark, 1.0),
        ('cue-liste-handy-gross', Size(390, 844), Brightness.light, 2.0),
        ('cue-liste-rechner', Size(1280, 800), Brightness.light, 1.0),
      ]) {
        setDevice(tester, size, textScale: scale);
        await tester.pumpWidget(const SizedBox());
        await open(tester, page(), brightness: brightness);
        expect(tester.takeException(), isNull);
        await shoot(tester, name);
      }
    });

    testPage('the cue list', (tester, brightness) async {
      await tester.pumpWidget(stageApp(page(), brightness: brightness));
      return () {};
    });

    final writing = (
      ready: () => true,
      change: (ScriptCue cue) async => cue.id,
      add: (ScriptCue beside) async => null,
      delete: (ScriptCue cue) async {},
    );

    testPage('the cue list of the crew', (tester, brightness) async {
      await tester.pumpWidget(
        stageApp(page(editing: writing), brightness: brightness),
      );
      return () {};
    });

    testWidgets('looks right for the crew', (tester) async {
      for (final (name, size, brightness, scale) in const [
        ('technik-liste-handy', Size(390, 844), Brightness.light, 1.0),
        ('technik-liste-handy-dunkel', Size(390, 844), Brightness.dark, 1.0),
        ('technik-liste-handy-gross', Size(390, 844), Brightness.light, 2.0),
        ('technik-liste-rechner', Size(1280, 800), Brightness.light, 1.0),
      ]) {
        setDevice(tester, size, textScale: scale);
        await tester.pumpWidget(const SizedBox());
        await open(tester, page(editing: writing), brightness: brightness);
        await tester.tap(find.byKey(const ValueKey('cue-edit-l1')));
        await tester.pumpAndSettle();
        expect(find.text('Cue ergänzen'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await shoot(tester, name);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
      }
    });
  });

  group('in the reader', () {
    const id = DemoData.mainProductionId;

    Future<AppController> reader(WidgetTester tester) async {
      setDevice(tester, const Size(390, 844));
      final controller = AppController(
        localStore: MemoryLocalStore(),
        credentialStore: MemoryCredentialStore(),
      );
      await controller.init();
      await controller.startDemo();
      return controller;
    }

    Future<void> show(WidgetTester tester, AppController controller) async {
      await tester.pumpWidget(
        stageApp(ScriptReaderScreen(controller: controller, productionId: id)),
      );
      await tester.pumpAndSettle();
    }

    Future<void> menu(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Weitere Aktionen').first);
      await tester.pumpAndSettle();
    }

    testWidgets('one tap leads to the line, even where cues are hidden', (
      tester,
    ) async {
      final controller = await reader(tester);
      await show(tester, controller);
      await menu(tester);
      await tester.tap(find.text('Cue-Liste'));
      await tester.pumpAndSettle();
      expect(find.byType(CueListScreen), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cues-technical')));
      await tester.pumpAndSettle();
      expect(controller.preferences['reader.$id.cueKind'], 'technical');
      final cue = controller.scripts[id]!.cues.lastWhere(
        (c) => c.kind == 'technical',
      );
      await tester.ensureVisible(_row(cue.id));
      await tester.pumpAndSettle();
      await tester.tap(_row(cue.id));
      await tester.pumpAndSettle();
      expect(find.byType(CueListScreen), findsNothing);
      expect(find.text(cue.text).hitTestable(), findsOneWidget);
      // Back in the list it begins there, with the same filter.
      await menu(tester);
      await tester.tap(find.text('Cue-Liste'));
      await tester.pumpAndSettle();
      expect(_row(cue.id).hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('cues-technical')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });

    /// The list as the crew sees it, with a cue of its own from [server].
    Future<AppController> crew(WidgetTester tester, ScriptServer server) async {
      setDevice(tester, const Size(390, 844));
      final controller = server.controller();
      await signIn(controller);
      await controller.loadScript(id);
      await show(tester, controller);
      await menu(tester);
      await tester.tap(find.text('Cue-Liste'));
      await tester.pumpAndSettle();
      return controller;
    }

    Future<void> choose(WidgetTester tester, String cueId, String what) async {
      await tester.tap(find.byKey(ValueKey('cue-edit-$cueId')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(what));
      await tester.pumpAndSettle();
    }

    Future<void> write(WidgetTester tester, String text) async {
      await tester.enterText(
        find.descendant(
          of: find.byType(LiveLineScreen),
          matching: find.byType(TextField),
        ),
        text,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('editor-save')));
      await tester.pumpAndSettle();
      expect(find.byType(LiveLineScreen), findsNothing);
    }

    for (final (who, server) in [
      ('the crew', ScriptServer(permissions: const ['cues'], cueEditing: true)),
      ('whoever edits scripts', ScriptServer()),
    ]) {
      testWidgets('$who changes, adds and removes cues in the list', (
        tester,
      ) async {
        final controller = await crew(tester, server);
        // Nothing to change about what the app works out itself.
        expect(find.text('Auto-Mikro 1'), findsOneWidget);
        expect(find.byKey(const ValueKey('cue-edit-cue-a-1')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('cues-lighting')));
        await tester.pumpAndSettle();
        await choose(tester, 'light', 'Cue ändern');
        await write(tester, 'Kaltes Licht.');
        expect(find.byType(CueListScreen), findsOneWidget);
        expect(find.text('Kaltes Licht.'), findsOneWidget);
        expect(find.text('Cue geändert.'), findsOneWidget);

        await choose(tester, 'light', 'Cue ergänzen');
        await tester.tap(find.text('Davor'));
        await tester.tap(find.byKey(const ValueKey('live-category-audio')));
        await write(tester, 'Donner.');
        // The list showed lights only.
        expect(find.text('Donner.'), findsOneWidget);
        expect(find.text('Ton 1'), findsOneWidget);
        expect(find.text('Cue eingetragen.'), findsOneWidget);
        expect(server.lines.map((l) => l['text']).skip(2).take(2), [
          'Donner.',
          'Kaltes Licht.',
        ]);

        await choose(tester, 'light', 'Cue löschen');
        expect(find.text('Kaltes Licht.'), findsNothing);
        await tester.tap(find.text('Rückgängig'));
        await tester.pumpAndSettle();
        expect(find.text('Kaltes Licht.'), findsOneWidget);

        // Without a connection there is nothing to begin.
        server.offline = true;
        await controller.refresh();
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<PopupMenuButton<VoidCallback>>(
                find.byKey(const ValueKey('cue-edit-light')),
              )
              .enabled,
          isFalse,
        );
        expect(find.byTooltip('Nur mit Verbindung'), findsWidgets);
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      });
    }

    testWidgets('without the right the list is only for reading', (
      tester,
    ) async {
      for (final server in [
        ScriptServer(permissions: const [], cueEditing: true),
        ScriptServer(permissions: const ['cues']),
        ScriptServer(permissions: const ['cues'], cueEditing: true)
          ..describe(id, {'archived': true}),
      ]) {
        final controller = await crew(tester, server);
        expect(_row('light'), findsOneWidget);
        expect(find.byKey(const ValueKey('cue-edit-light')), findsNothing);
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      }
    });

    testWidgets('changing a cue looks right', (tester) async {
      final server = ScriptServer(
        permissions: const ['cues'],
        cueEditing: true,
      );
      for (final (name, size, brightness, scale) in const [
        ('technik-aendern-handy', Size(390, 844), Brightness.light, 1.0),
        ('technik-aendern-dunkel', Size(390, 844), Brightness.dark, 1.0),
        ('technik-aendern-gross', Size(390, 844), Brightness.light, 2.0),
        ('technik-aendern-rechner', Size(1280, 800), Brightness.light, 1.0),
      ]) {
        setDevice(tester, size, textScale: scale);
        final controller = server.controller();
        await signIn(controller);
        await controller.loadScript(id);
        await tester.pumpWidget(
          stageApp(
            ScriptReaderScreen(controller: controller, productionId: id),
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();
        await controller.setPreference('reader.$id.categories', ['lighting']);
        await tester.longPress(find.text('Wo ist der Schlüssel?').first);
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Cue eintragen'));
        await tester.pumpAndSettle();
        await shoot(tester, '$name-blatt');
        await tester.tap(find.text('Cue eintragen'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await shoot(tester, name);
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      }
    });

    testWidgets('is there for every member once the play has cues', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 844));
      for (final written in [true, false]) {
        final server = ScriptServer(permissions: const []);
        // Those the app works out itself are in every play.
        if (!written) server.lines.removeWhere((l) => l['id'] == 'light');
        final controller = server.controller();
        await signIn(controller);
        await controller.loadScript(id);
        await show(tester, controller);
        await menu(tester);
        expect(find.text('Text lernen'), findsOneWidget);
        expect(find.text('Cue-Liste'), written ? findsOneWidget : findsNothing);
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      }
    });
  });

  group('for shared scenes', () {
    Future<AppController> shared(
      WidgetTester tester, {
      required bool cues,
    }) async {
      final story = sharedScenesJson(mode: 'cast');
      final script = jsonMap(story['script']);
      if (cues) {
        story['script'] = {
          ...script,
          'cues': [
            ...jsonList(script['cues']),
            {
              'id': 'c-light',
              'ordinal': 20,
              'sceneId': 's-5',
              'category': 'lighting',
              'text': 'Laterne aus',
            },
          ],
        };
      }
      setDevice(tester, const Size(390, 500));
      final server = SharingServer(permissions: const [], sceneShares: true)
        ..stories = [story];
      final controller = server.controller();
      await signIn(controller);
      await tester.pumpWidget(
        stageApp(
          SharedStoryScreen(
            controller: controller,
            story: SharedStory.fromJson(story),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return controller;
    }

    testWidgets('lists their cues only and leads there', (tester) async {
      final controller = await shared(tester, cues: true);
      await tester.tap(find.byTooltip('Weitere Aktionen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cue-Liste'));
      await tester.pumpAndSettle();
      expect(find.text('Licht 1'), findsOneWidget);
      // The automatic one shows nowhere in shared scenes.
      expect(find.textContaining('Auto-Mikro'), findsNothing);
      expect(find.byKey(const ValueKey('cue-list-take')), findsNothing);
      await tester.tap(_row('c-light'));
      await tester.pumpAndSettle();
      expect(find.byType(CueListScreen), findsNothing);
      final line = find.byKey(const ValueKey('line-c-light'));
      expect(tester.widget<CueCard>(line).cue.text, 'Laterne aus');
      expect(tester.getTopLeft(line).dy, lessThan(500));
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });

    testWidgets('without cues there is nothing to open', (tester) async {
      final controller = await shared(tester, cues: false);
      expect(find.byType(ReaderList), findsOneWidget);
      expect(find.byTooltip('Weitere Aktionen'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });
  });
}
