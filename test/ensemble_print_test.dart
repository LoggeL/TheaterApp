import 'dart:convert';
import 'dart:io' show File, Platform;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/features/script_editor/domain/planning/ensemble_plan.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/ui/planning/ensemble_print_options.dart';
import 'package:theater_app/features/script_editor/ui/planning/print_sheet.dart';
import 'package:theater_app/features/script_editor/ui/planning/printing/print_job.dart';
import 'package:theater_app/features/script_editor/ui/planning/printing/printout_pdf_exporter.dart';

import 'ensemble_fixture.dart';
import 'page_quality.dart' show pageProblems;
import 'probentag_fixture.dart';
import 'story_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de'));
  setUpAll(loadStoryFonts);

  const casting = {
    'WIRTIN': 6,
    'BÜRGERMEISTER': 3,
    'KUNDE': 3,
    'ENSEMBLE 1': 1,
  };

  /// With `$STORY_SHOTS` the file is kept there as [name], to look at it.
  Future<int> pages(
    EnsemblePlan plan,
    String name, {
    bool byScene = false,
    String play = fairPlay,
  }) async {
    final bytes = await buildPrintout(
      PrintJob(
        kind: PrintKind.ensemble,
        title: 'Die Glocke',
        played: innSource(play),
        draft: DateTime(2026, 12, 23),
        ensemble: (plan: plan, byScene: byScene),
      ),
    );
    final dir = Platform.environment['STORY_SHOTS'] ?? '';
    if (dir.isNotEmpty) File('$dir/$name.pdf').writeAsBytesSync(bytes);
    final file = latin1.decode(bytes);
    expect(file, startsWith('%PDF'));
    return RegExp(r'/Type\s*/Page\b').allMatches(file).length;
  }

  test('prints by person and by scene', () async {
    final plan = planOf(fairPlay, casting: casting);
    expect(await pages(plan, 'ensemble-personen'), inInclusiveRange(2, 3));
    expect(
      await pages(plan, 'ensemble-szenen', byScene: true),
      inInclusiveRange(1, 3),
    );
  });

  test('a long play with a long direction still fits its pages', () async {
    final play = StringBuffer();
    for (var s = 1; s <= 30; s++) {
      play.writeln('# $s | Eine Szene mit einem recht langen Namen $s');
      for (var i = 0; i < 40; i++) {
        play.writeln(
          i % 8 == 0
              ? '(Ensemble ${i % 7 + 1} ${'trägt etwas herein, ' * 12}geht ab.)'
              : 'ROLLE ${(s * 3 + i) % 25}: Ein Satz.',
        );
      }
    }
    final plan = planOf('$play');
    expect(await pages(plan, 'ensemble-lang', play: '$play'), greaterThan(10));
    await pages(plan, 'ensemble-lang-szenen', byScene: true, play: '$play');
  });

  test('copes with odd signs, long names and empty scenes', () async {
    final long = 'und so weiter, bis das Blatt zu Ende ist, ' * 200;
    final play =
        '# 1 | Lang | | | \n'
        'EIN SEHR LANGER NAME MIT VIELEN TEILEN & MARTA: Hallo.\n'
        '(MARTA geht $long)\nMARTA: 😀 \u2192 中 Łódź\n# 2 | | | | \n'
        '# 3 | Nur einer | | | \n(ENSEMBLE 2 winkt 😀 \u2192 中.)';
    final plan = planOf(play, actors: {'MARTA': 'Łucja 中 Ohneende'});
    expect(plan.people.single.name, 'Łucja 中 Ohneende');
    for (final byScene in [false, true]) {
      expect(
        await pages(
          plan,
          'ensemble-odd-$byScene',
          byScene: byScene,
          play: play,
        ),
        greaterThan(1),
      );
    }
  });

  Future<MemoryEditor> open(
    WidgetTester tester, {
    bool wish = false,
    Brightness brightness = Brightness.light,
  }) async {
    final editor = MemoryEditor(innSource(fairPlay));
    addTearDown(editor.dispose);
    if (wish) editor.wishFor('role:KUNDE', const [], guest: 'Ada Gast');
    await tester.pumpWidget(
      stageApp(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPrintSheet(
                context,
                editor: editor,
                title: 'Die Glocke',
                kind: PrintKind.ensemble,
              ),
              child: const Text('Los'),
            ),
          ),
        ),
        brightness: brightness,
      ),
    );
    await tester.tap(find.text('Los'));
    await tester.pumpAndSettle();
    return editor;
  }

  testWidgets('wishes are printed only when asked for', (tester) async {
    setDevice(tester, const Size(390, 844));
    await open(tester);
    expect(find.text('Nach Person'), findsOne);
    expect(find.text('Wunschbesetzung mitdrucken'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    final editor = await open(tester, wish: true);
    expect(find.text('Wunschbesetzung mitdrucken'), findsOne);
    final print = tester
        .widget<EnsemblePrintOptions>(find.byType(EnsemblePrintOptions))
        .print;
    expect(print.sheet.plan.names, isEmpty);
    await tester.tap(find.text('Wunschbesetzung mitdrucken'));
    await tester.pumpAndSettle();
    expect(print.sheet.plan.names, ['Ada Gast']);
    await tester.tap(find.text('Nach Szene'));
    await tester.pumpAndSettle();
    expect(print.sheet.byScene, isTrue);
    expect(editor.changes, greaterThan(0));
  });

  for (final (name, size, scale, brightness) in const [
    ('phone', Size(390, 844), 1.0, Brightness.light),
    ('phone-dark', Size(390, 844), 1.0, Brightness.dark),
    ('wide', Size(1440, 900), 1.0, Brightness.light),
    ('tiny', Size(320, 640), 2.0, Brightness.light),
  ]) {
    testWidgets('the sheet fits $name', (tester) async {
      setDevice(tester, size, textScale: scale);
      await open(tester, wish: true, brightness: brightness);
      await shoot(tester, 'ensemble-print-$name');
      expect(tester.takeException(), isNull);
      expect(brokenWords(tester), isEmpty);
      if (scale == 1) expect(await pageProblems(tester), isEmpty);
    });
  }
}
