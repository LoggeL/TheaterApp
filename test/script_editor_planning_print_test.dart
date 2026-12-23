import 'dart:convert';
import 'dart:io' show ZLibDecoder;

import 'package:flutter/material.dart' hide Column;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/planning/planning.dart';
import 'package:theater_app/features/script_editor/ui/planning/printing/print_job.dart';
import 'package:theater_app/features/script_editor/ui/planning/printing/printout_pdf_exporter.dart';
import 'package:theater_app/features/script_editor/ui/planning/printing/typesetter.dart';

import 'probentag_fixture.dart';
import 'script_editor_planning_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de'));
  setUpAll(loadRoboto);

  Future<int> pages(PrintJob job) async {
    final file = latin1.decode(await buildPrintout(job));
    expect(file, startsWith('%PDF'));
    return RegExp(r'/Type\s*/Page\b').allMatches(file).length;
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
      expect(await pages(job(PrintKind.manuscript)), 3);
    });

    test('has the subtitle below the title', () async {
      /// How much is set on the first page.
      Future<int> set(String subtitle) async {
        final file = await buildPrintout(
          job(PrintKind.manuscript, subtitle: subtitle),
        );
        final plain = latin1.decode(file);
        final streams = RegExp(r'/Filter\s*/FlateDecode[^>]*>>\s*stream\r?\n');
        for (final match in streams.allMatches(plain)) {
          final end = plain.indexOf('endstream', match.end);
          final bytes = file.sublist(match.end, end);
          final String text;
          try {
            text = latin1.decode(ZLibDecoder().convert(bytes));
          } on FormatException {
            continue;
          }
          if (text.contains('TJ')) return 'TJ'.allMatches(text).length;
        }
        throw StateError('Nothing is set');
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
}
