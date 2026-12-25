import 'dart:convert';
import 'dart:io' show File, Platform, ZLibDecoder;

import 'package:flutter/material.dart' hide Column;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pdf/widgets.dart' as pw;
// To see what is shared.
// ignore: depend_on_referenced_packages
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/features/script_editor/domain/planning/page_format.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_book.dart';
import 'package:theater_app/features/script_editor/domain/story/story_dossier.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/state/page_format_store.dart';
import 'package:theater_app/features/script_editor/ui/planning/planning.dart';
import 'package:theater_app/features/script_editor/ui/planning/printing/print_job.dart';
import 'package:theater_app/features/script_editor/ui/planning/printing/printout_pdf_exporter.dart';
import 'package:theater_app/features/script_editor/ui/planning/printing/typesetter.dart';

import 'page_quality.dart';
import 'probentag_fixture.dart';
import 'script_editor_planning_fixture.dart';
import 'story_fixture.dart' show loadStoryFonts, shoot, storyEditor;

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
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de'));
  setUpAll(loadStoryFonts);

  /// With `$STORY_SHOTS` the file is kept there as [name], to look at it.
  Future<int> pages(PrintJob job, {String? name}) async {
    final bytes = await buildPrintout(job);
    final dir = Platform.environment['STORY_SHOTS'] ?? '';
    if (name != null && dir.isNotEmpty) {
      File('$dir/$name.pdf')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes);
    }
    final file = latin1.decode(bytes);
    expect(file, startsWith('%PDF'));
    return RegExp(r'/Type\s*/Page\b').allMatches(file).length;
  }

  /// What is set on each page, in the words of a PDF.
  List<String> typeOn(Uint8List file) {
    final plain = latin1.decode(file);
    final streams = RegExp(r'/Filter\s*/FlateDecode[^>]*>>\s*stream\r?\n');
    final found = <String>[];
    for (final match in streams.allMatches(plain)) {
      final end = plain.indexOf('endstream', match.end);
      final String text;
      try {
        text = latin1.decode(
          ZLibDecoder().convert(file.sublist(match.end, end)),
        );
      } on FormatException {
        continue;
      }
      if (text.contains(']TJ ET')) found.add(text);
    }
    return found;
  }

  PrintJob job(
    PrintKind kind, {
    ScriptSource? source,
    Set<String>? roleIds,
    Set<BlockKind>? kinds,
    bool duplex = false,
    bool apart = false,
    DateTime? draft,
    String subtitle = '',
    StoryDossier? dossier,
  }) => PrintJob(
    kind: kind,
    title: 'Der letzte Bus',
    subtitle: subtitle,
    played: (source ?? readPlay(busPlay)).played,
    roleIds: roleIds,
    kinds: kinds,
    duplex: duplex,
    apart: apart,
    draft: draft,
    dossier: dossier,
  );
  StoryDossier dossier(ScriptSource source, {bool notebook = false}) =>
      buildDossier(
        StoryBook.of(source),
        title: 'Der letzte Bus',
        subtitle: 'Ein Ausflug in sechs Szenen',
        day: DateTime(2026, 12, 23),
        parts: {...DossierPart.usual, if (notebook) DossierPart.notebook},
      );

  group('the type', () {
    late Typesetter set;
    setUp(() async {
      set = Typesetter(await PrintFonts.forText(['a']), pw.Document());
    });
    String plain(Line line) => line.map((r) => r.text).join();

    test('breaks between words and never beyond the width', () {
      const text =
          'Seit einer Stunde ist hier niemand vorbeigekommen, und der '
          'Bus-Fahrer telefoniert noch immer.';
      final lines = set.lay(const [Run(text)], 120);
      expect(lines.length, greaterThan(3));
      for (final line in lines) {
        final width = line.fold<double>(
          0,
          (sum, r) => sum + set.widthOf(r.text, r.face, r.size),
        );
        expect(width, lessThanOrEqualTo(121));
        expect(plain(line), plain(line).trim());
      }
      expect(lines.map(plain).join(' ').replaceAll('- ', '-'), text);
    });

    test('keeps a word in two styles together and breaks one too long', () {
      final lines = set.lay(const [
        Run('Ja'),
        Run('(leise)', face: Face.italic),
        Run('! Nein'),
      ], 60);
      expect(plain(lines.first), startsWith('Ja(leise)!'));
      final long = set.lay([Run('Donau' * 20)], 100);
      expect(long.length, greaterThan(3));
      expect(long.map(plain).join(), 'Donau' * 20);
    });

    test('puts umlauts from a Mac together and drops what nobody sees', () {
      expect(printable('U\u0308ber den Mu\u0308ll\u200b'), 'Über den Müll');
      expect(printable('Kaf\u00adfee'), 'Kaffee');
    });

    test('a page never ends after the name or a first line', () {
      Column column(int lines) => Column([
        for (var i = 0; i < lines; i++) [Run('$i')],
      ], width: 100);
      // The pieces a page can end between: name and two lines, lines on their
      // own, the last two.
      expect(set.rows([column(1), column(1)]), hasLength(1));
      expect(set.rows([column(1), column(3)]), hasLength(1));
      expect(set.rows([column(1), column(4)]), hasLength(2));
      expect(set.rows([column(1), column(9)]), hasLength(7));
      // Three lines of names stay beside three lines of text.
      expect(set.rows([column(3), column(9)]), hasLength(6));
    });
  });

  group('the file', () {
    test('has the manuscript, and only what is played', () async {
      // The title, persons and scenes, and two pages of text.
      expect(await pages(job(PrintKind.manuscript), name: 'manuskript'), 4);
      final alone = readPlay('# 1 | Anfang\n(Es ist dunkel.)');
      expect(await pages(job(PrintKind.manuscript, source: alone)), 2);
    });

    test('has the subtitle below the title', () async {
      /// How much is set on the first page.
      Future<int> set(String subtitle) async {
        final file = await buildPrintout(
          job(PrintKind.manuscript, subtitle: subtitle),
        );
        return 'TJ'.allMatches(typeOn(file).first).length;
      }

      final without = await set('');
      expect(await set('  '), without);
      expect(await set('Nachtstück'), greaterThan(without));
    });

    test('begins every booklet on a page, or on a sheet', () async {
      expect(await pages(job(PrintKind.parts)), 6);
      expect(await pages(job(PrintKind.parts, duplex: true)), 12);
      expect(await pages(job(PrintKind.parts, roleIds: {'KIND'})), 1);
    });

    test('has one cue list or one per category', () async {
      expect(await pages(job(PrintKind.cues)), 1);
      expect(await pages(job(PrintKind.cues, apart: true)), 4);
      expect(
        await pages(
          job(
            PrintKind.cues,
            apart: true,
            kinds: {BlockKind.audio, BlockKind.lighting},
          ),
        ),
        2,
      );
    });

    test('copes with text over pages, odd signs and empty scenes', () async {
      final long = 'Und so weiter, bis das Blatt zu Ende ist. ' * 200;
      final source = readPlay(
        '# 1 | Lang | | | \n'
        'EIN SEHR LANGER NAME MIT VIELEN TEILEN & MARTA: $long\n'
        '($long)\nLICHT: $long\nMARTA: 😀 \u2192 中 Łódź\n# 2 | | | | ',
      );
      for (final kind in PrintKind.values) {
        // These bring more than the script and have tests of their own.
        if (kind case PrintKind.dossier || PrintKind.ensemble) continue;
        expect(await pages(job(kind, source: source)), greaterThan(1));
      }
    });

    test('is named so that every system takes it', () {
      final day = DateTime(2026, 12, 23);
      expect(
        PrintJob(
          kind: PrintKind.cues,
          title: 'Wer? Wie: "Was"/Warum',
          played: readPlay(busPlay),
        ).fileName,
        'Wer Wie Was Warum – Cue-Liste.pdf',
      );
      expect(
        job(PrintKind.parts, roleIds: {'KIND'}, draft: day).fileName,
        'Der letzte Bus – Rollenheft KIND (Entwurf).pdf',
      );
    });

    test('of a long play is there quickly', () async {
      final watch = Stopwatch()..start();
      await buildPrintout(job(PrintKind.manuscript, source: longPlay(2000)));
      // Two seconds on their own; a busy machine takes longer.
      expect(watch.elapsed, lessThan(const Duration(seconds: 30)));
    });
  });

  group('the dossier', () {
    test('of the bus play', () async {
      final source = storyEditor().source;
      expect(
        await pages(
          job(PrintKind.dossier, dossier: dossier(source, notebook: true)),
          name: 'mappe',
        ),
        inInclusiveRange(3, 6),
      );
    });

    test('is there before the first scene', () async {
      final editor = MemoryScriptEditor(const ScriptSource(productionId: 'x'))
        ..writeConcept({'logline': 'Ein Bus fährt ab.'});
      expect(
        await pages(
          job(
            PrintKind.dossier,
            source: editor.source,
            dossier: dossier(editor.source),
          ),
          name: 'mappe-anfang',
        ),
        1,
      );
    });

    /// A long play planned to the last detail, each text of another length.
    MemoryScriptEditor bigStory() {
      const words =
          'Der Abend zieht sich, und keiner will der Erste sein, der es '
          'ausspricht. Draußen fährt ein Wagen vorbei. ';
      String some(int i) => (words * (1 + i * 7 % 5)).trim();
      final editor = MemoryScriptEditor(longPlay(700));
      editor.writeConcept({
        'logline': some(1),
        'text': [for (var i = 0; i < 9; i++) some(i)].join('\n\n'),
      });
      for (final role in editor.source.roles) {
        editor.writeFigure('role:${role.id}', {
          'weight': 'main',
          'text': some(role.name.length),
          for (final (i, field) in ['want', 'fear', 'voice', 'arc'].indexed)
            if ((role.name.length + i).isEven) field: some(i),
        });
      }
      for (var i = 0; i < 24; i++) {
        editor.addFigure('Einfall $i', fields: {'past': some(i), 'age': '$i'});
      }
      final scenes = editor.source.scenes;
      for (final (i, scene) in scenes.indexed) {
        if (i % 6 == 0) editor.addAct(scene: scene.id, title: 'Teil ${i ~/ 6}');
        editor.writeSceneSheet(scene.id, {
          'goal': some(i),
          if (i.isOdd) 'turn': some(i + 2),
        });
      }
      for (var i = 0; i < 8; i++) {
        final strand = editor.addStrand(title: 'Strang $i');
        for (final (n, scene) in scenes.indexed) {
          if (n % 8 == i) {
            editor.addBeat(
              strand: strand,
              scene: scene.id,
              title: 'Schritt $n',
              text: n.isEven ? some(n) : '',
            );
          }
        }
      }
      return editor;
    }

    test('of a long play never leaves a heading behind', () async {
      final source = bigStory().source;
      final big = job(
        PrintKind.dossier,
        source: source,
        dossier: dossier(source),
      );
      expect(await pages(big, name: 'mappe-gross'), greaterThan(15));
      final size = RegExp(r' ([\d.]+) Tf');
      for (final (i, page) in typeOn(await buildPrintout(big)).indexed) {
        // The foot of a page is drawn first, so the last type is that of the
        // last line: neither a heading (19, 15 and 12) with what it says
        // below (10), nor the foot itself on an empty page.
        final last = size.allMatches(page).last[1];
        expect(
          ['19', '15', '12', '10', '8.5'],
          isNot(contains(last)),
          reason: 'page ${i + 1}',
        );
      }
    });

    test('copes with bare titles, long names and odd signs', () async {
      final long = 'Und so weiter, bis das Blatt zu Ende ist. ' * 120;
      final title = long.substring(0, 300);
      final editor = MemoryScriptEditor(
        ScriptSource(
          productionId: 'x',
          scenes: [
            for (var i = 0; i < 90; i++)
              SourceScene(id: 's$i', number: '$i', title: 'Szene nur im Kopf'),
            SourceScene(
              id: 'lang',
              number: '91',
              title: title,
              setting: 'Hof\n' * 120,
              summary: long * 4,
            ),
          ],
        ),
      );
      editor
        ..addAct(scene: 'lang', title: title)
        ..addFigure(title, fields: {'age': title, 'job': title, 'want': long})
        ..addFigure('Łódź 中 😀', fields: {'text': '\u2192 zurück'})
        ..addBeat(title: title, text: long)
        ..addEvent(title: title, when: title);
      expect(
        await pages(
          job(
            PrintKind.dossier,
            source: editor.source,
            dossier: dossier(editor.source),
          ),
          name: 'mappe-rand',
        ),
        greaterThan(8),
      );
    });
  });

  testWidgets('the sheet offers roles and categories', (tester) async {
    setDevice(tester, const Size(700, 1400));
    final editor = MemoryScriptEditor(readPlay(busPlay));
    await tester.pumpWidget(
      stageApp(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showPrintSheet(context, editor: editor, title: 'Der Bus'),
              child: const Text('Los'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Los'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Als Entwurf'), findsOneWidget);
    await tester.tap(find.text('Rollenheft'));
    await tester.pumpAndSettle();
    final ticked = find.byIcon(Icons.check_box_rounded);
    expect(ticked, findsOneWidget);
    await tester.tap(find.text('KIND'));
    await tester.pumpAndSettle();
    // One role alone needs no sheet of its own.
    expect(ticked, findsOneWidget);
    expect(find.text('Für beidseitigen Druck'), findsNothing);
    await tester.tap(find.text('Cue-Liste'));
    await tester.pumpAndSettle();
    expect(ticked, findsNWidgets(4));
    for (final kind in ['Licht', 'Ton', 'Technik', 'Requisite']) {
      await tester.tap(find.text(kind));
    }
    await tester.pumpAndSettle();
    final print = tester.widget<FilledButton>(
      find.byKey(const ValueKey('print-run')),
    );
    expect(print.onPressed, isNull);
  });

  testWidgets('the chosen cues go out as a table as well', (tester) async {
    setDevice(tester, const Size(390, 1100));
    final before = SharePlatform.instance, shares = _Shares();
    SharePlatform.instance = shares;
    addTearDown(() => SharePlatform.instance = before);
    final editor = MemoryScriptEditor(readPlay(busPlay));
    await tester.pumpWidget(
      stageApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showPrintSheet(
              context,
              editor: editor,
              title: 'Der Bus',
              kind: PrintKind.cues,
            ),
            child: const Text('Los'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Los'));
    await tester.pumpAndSettle();
    await shoot(tester, 'druckblatt-cues');
    for (final kind in ['Licht', 'Technik', 'Requisite']) {
      await tester.tap(find.text(kind));
    }
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('print-cue-table')));
    await tester.pumpAndSettle();
    final sent = shares.sent.single;
    expect(sent.fileNameOverrides, ['Der Bus – Cue-Liste (Entwurf).csv']);
    final bytes = await tester.runAsync(sent.files!.single.readAsBytes);
    final rows = utf8.decode(bytes!).trim().split('\r\n');
    expect(rows.skip(1), [
      'Ton;1;Szene 1;Der Aushang;PAUL;Dann fahre ich mit.;'
          'Vereinsglocke, zweimal',
      'Ton;2;Szene 2;Fahrt ins Blaue;MARTA & PAUL;Anhalten!;'
          'Bremsen, dann Stille',
    ]);
  });

  testWidgets('what is published prints without the mark of a draft', (
    tester,
  ) async {
    setDevice(tester, const Size(700, 1400));
    final editor = MemoryScriptEditor(readPlay(busPlay), isDraft: false)
      ..hasUnpublished = false;
    await tester.pumpWidget(
      stageApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showPrintSheet(context, editor: editor, title: 'Der Bus'),
            child: const Text('Los'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Los'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Als Entwurf'), findsNothing);
  });

  testWidgets('the manuscript comes on the pages this person counts', (
    tester,
  ) async {
    setDevice(tester, const Size(700, 1400));
    SharedPreferences.setMockInitialValues({
      PageFormatStore.key: jsonEncode(
        const PageFormat(font: PageFont.mono, size: 12).toJson(),
      ),
    });
    const printer = MethodChannel('net.nfet.printing');
    final sent = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(printer, (
      call,
    ) async {
      sent.add(call);
      return 1;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        printer,
        null,
      ),
    );
    final editor = MemoryScriptEditor(readPlay(busPlay));
    await tester.pumpWidget(
      stageApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showPrintSheet(context, editor: editor, title: 'Der Bus'),
            child: const Text('Los'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Los'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('print-save')));
    for (var i = 0; i < 100 && sent.isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 60));
    }
    final file = latin1.decode(
      (sent.single.arguments as Map)['doc'] as Uint8List,
    );
    expect(file, contains('/Courier'));
    expect(file, isNot(contains('/Helvetica')));
    await tester.pumpAndSettle();
  });

  group('the sheet with the dossier', () {
    /// Opens the sheet over an empty page.
    Future<void> open(
      WidgetTester tester,
      ScriptEditor editor, {
      Brightness brightness = Brightness.light,
      PrintKind? kind,
      String? Function(String id)? memberName,
    }) async {
      await tester.pumpWidget(
        stageApp(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPrintSheet(
                  context,
                  editor: editor,
                  title: 'Der letzte Bus',
                  kind: kind,
                  memberName: memberName,
                ),
                child: const Text('Los'),
              ),
            ),
          ),
          brightness: brightness,
        ),
      );
      await tester.tap(find.text('Los'));
      await settlePage(tester);
    }

    String? memberName(String id) => id == '7' ? 'Greta Vogel' : null;

    for (final kind in [PrintKind.dossier, PrintKind.manuscript]) {
      testPage('Printing (${kind.label})', (tester, brightness) async {
        await open(
          tester,
          storyEditor(),
          brightness: brightness,
          kind: kind,
          memberName: memberName,
        );
        return () {};
      });
    }

    for (final (name, size, scale, brightness) in const [
      ('gross-hell', Size(1440, 900), 1.0, Brightness.light),
      ('gross-dunkel', Size(1440, 900), 1.0, Brightness.dark),
      ('telefon', Size(390, 844), 1.0, Brightness.light),
      ('telefon-dunkel', Size(390, 844), 1.0, Brightness.dark),
      ('klein', Size(320, 640), 2.0, Brightness.light),
    ]) {
      testWidgets('fits $name', (tester) async {
        setDevice(tester, size, textScale: scale);
        await open(
          tester,
          storyEditor(),
          brightness: brightness,
          kind: PrintKind.dossier,
          memberName: memberName,
        );
        expect(tester.takeException(), isNull);
        expect(brokenWords(tester), isEmpty);
        await shoot(tester, 'blatt-$name');
        await tester.drag(find.byType(ListView), const Offset(0, -900));
        await settlePage(tester);
        expect(tester.takeException(), isNull);
        await shoot(tester, 'blatt-$name-unten');
      });
    }

    testWidgets('copies the parts that are ticked', (tester) async {
      setDevice(tester, const Size(700, 1400));
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      await open(
        tester,
        storyEditor(),
        kind: PrintKind.dossier,
        memberName: memberName,
      );
      expect(find.textContaining('Als Entwurf'), findsNothing);
      expect(find.text('7 Figuren, 2 Beziehungen'), findsOneWidget);
      final copy = find.byKey(const ValueKey('print-copy'));
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(find.text('Kopiert'), findsOneWidget);
      expect(copied.last, contains('STOFF\n'));
      expect(copied.last, isNot(contains('NOTIZBUCH')));
      expect(copied.last, isNot(contains('Wunschbesetzung')));

      await tester.tap(find.text('Notizbuch'));
      await tester.tap(find.text('Stoff'));
      await tester.tap(find.text('Wunschbesetzung mitdrucken'));
      await tester.pumpAndSettle();
      // What was copied is no longer what is chosen.
      expect(find.text('Kopiert'), findsNothing);
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(copied.last, isNot(contains('STOFF\n')));
      expect(copied.last, contains('NOTIZBUCH\n'));
      expect(copied.last, contains('Wunschbesetzung: Greta Vogel\n'));

      // Without the characters there is nobody to imagine in a part.
      await tester.tap(find.text('Figuren und Beziehungen'));
      await tester.pumpAndSettle();
      expect(find.text('Wunschbesetzung mitdrucken'), findsNothing);
      for (final part in [
        'Stränge',
        'Aufbau und Szenen',
        'Zeitleiste',
        'Notizbuch',
      ]) {
        await tester.tap(find.text(part));
      }
      await tester.pumpAndSettle();
      expect(tester.widget<ButtonStyleButton>(copy).onPressed, isNull);
      expect(
        tester
            .widget<ButtonStyleButton>(find.byKey(const ValueKey('print-run')))
            .onPressed,
        isNull,
      );
    });

    testWidgets('begins with it before anything is written', (tester) async {
      setDevice(tester, const Size(700, 1400));
      final editor = MemoryScriptEditor(const ScriptSource(productionId: 'x'));
      await open(tester, editor);
      expect(find.text('Personen'), findsNothing);
      await tester.tap(find.text('Stoffmappe'));
      await settlePage(tester);
      expect(find.textContaining('Noch ist nichts geplant'), findsOneWidget);

      editor.writeConcept({'logline': 'Ein Bus fährt ab.'});
      await tester.pumpWidget(const SizedBox());
      await open(tester, editor);
      expect(find.text('Ein Satz'), findsOneWidget);
      final run = find.byKey(const ValueKey('print-run'));
      expect(tester.widget<ButtonStyleButton>(run).onPressed, isNotNull);
    });
  });
}
