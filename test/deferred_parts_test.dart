import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/deferred_part.dart';

/// Everything the start loads: all libraries `lib/main.dart` reaches without
/// a deferred import, packages by their name.
Set<String> _startLibraries() {
  final directive = RegExp(
    r"^(?:import|export|part) '([^']+)'([^;]*);",
    multiLine: true,
  );
  final seen = <String>{}, open = ['lib/main.dart'];
  while (open.isNotEmpty) {
    final file = open.removeLast();
    if (!seen.add(file) || file.startsWith('package:')) continue;
    for (final match in directive.allMatches(File(file).readAsStringSync())) {
      if (match[2]!.contains('deferred as')) continue;
      final targets = [
        match[1]!,
        for (final option in RegExp(r"\) '([^']+)'").allMatches(match[2]!))
          option[1]!,
      ];
      for (final target in targets) {
        if (target.startsWith('dart:')) continue;
        final own = target.startsWith('package:theater_app/');
        open.add(
          own
              ? target.replaceFirst('package:theater_app/', 'lib/')
              : target.startsWith('package:')
              ? target
              : Uri.parse(file).resolve(target).path,
        );
      }
    }
  }
  return seen;
}

void main() {
  test('the start loads neither the game nor the editor nor the PDF tools', () {
    final start = _startLibraries();
    expect(
      start,
      contains('lib/features/scripts/ui/script_reader_screen.dart'),
    );
    expect(start, contains('lib/features/games/ui/open_games.dart'));
    expect(start, contains('lib/features/scripts/ui/open_editor.dart'));
    expect(
      start.where(
        (file) =>
            file.startsWith('package:pdf/') ||
            file.startsWith('package:printing/') ||
            file.endsWith('pdf_exporter.dart') ||
            file.startsWith('lib/features/script_editor/ui/') ||
            file.endsWith('script_editor_session.dart') ||
            file.endsWith('script_sync.dart') ||
            // Of the game only the ways in, and the news after a week.
            file.startsWith('lib/features/games/ui/') &&
                !const {
                  'game_entry.dart',
                  'header_logo.dart',
                  'open_games.dart',
                  'secret_tap.dart',
                  'weekly_result_popup.dart',
                }.contains(file.split('/').last),
      ),
      isEmpty,
    );
  });

  group('a deferred part', () {
    late List<Completer<void>> loads;
    late DeferredPart part;
    late List<bool> results;
    var readied = 0;

    setUp(() {
      loads = [];
      results = [];
      readied = 0;
      part = DeferredPart(() {
        loads.add(Completer());
        return loads.last.future;
      }, onReady: () => readied++);
    });

    Future<void> pumpButton(WidgetTester tester) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => results.add(await part.ensure(context)),
              child: const Text('Öffnen'),
            ),
          ),
        ),
      ),
    );

    testWidgets('opens without a word when it is quick, and only once', (
      tester,
    ) async {
      await pumpButton(tester);
      await tester.tap(find.text('Öffnen'));
      await tester.tap(find.text('Öffnen'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(results, [false], reason: 'the second tap waits for nothing');
      loads.single.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(results, [false, true]);
      expect(readied, 1);
      await tester.tap(find.text('Öffnen'));
      await tester.pump();
      expect(results, [false, true, true]);
      expect(loads, hasLength(1));
      expect(readied, 1);
    });

    testWidgets('a slow one says that it loads and can be left', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpButton(tester);
      await tester.tap(find.text('Öffnen'));
      await tester.pump(const Duration(milliseconds: 251));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Wird geladen …'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Wird geladen …')),
        isSemantics(isLiveRegion: true),
      );
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(results, [false]);
      // It keeps loading, so the next try has it.
      loads.single.complete();
      await tester.tap(find.text('Öffnen'));
      await tester.pumpAndSettle();
      expect(results, [false, true]);
      // Slow, but in the end there: the dialog goes by itself.
      part = DeferredPart(() => (loads..add(Completer())).last.future);
      await tester.tap(find.text('Öffnen'));
      await tester.pump(const Duration(milliseconds: 251));
      await tester.pump(const Duration(milliseconds: 300));
      loads.last.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(results, [false, true, true]);
      semantics.dispose();
    });

    testWidgets('a failure is explained without names and can be tried again', (
      tester,
    ) async {
      await pumpButton(tester);
      await tester.tap(find.text('Öffnen'));
      loads.single.completeError('main.dart.js_3.part.js');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Dieser Bereich konnte nicht geladen werden.'),
        findsOneWidget,
      );
      expect(find.textContaining('main'), findsNothing);
      await tester.tap(find.text('Erneut versuchen'));
      await tester.pump();
      expect(find.text('Wird geladen …'), findsOneWidget);
      loads.last.completeError('still offline');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Erneut versuchen'));
      await tester.pump();
      loads.last.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(results, [true]);
      expect(loads, hasLength(3));
      expect(readied, 1);
    });

    testWidgets('loading ahead stays silent, also when it fails', (
      tester,
    ) async {
      await pumpButton(tester);
      part.prepare();
      part.prepare();
      expect(loads, hasLength(1));
      loads.single.completeError('offline');
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.text('Öffnen'));
      expect(loads, hasLength(2));
      loads.last.complete();
      await tester.pumpAndSettle();
      expect(results, [true]);
    });
  });
}
