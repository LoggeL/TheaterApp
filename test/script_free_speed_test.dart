import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/free/free_lines.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/planning/page_format.dart';
import 'package:theater_app/features/script_editor/domain/planning/page_layout.dart';
import 'package:theater_app/features/script_editor/domain/script_checks.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/script_statistics.dart';

import 'script_editor_session_fixture.dart';

/// An invented play of 100 scenes with 10 lines each; of [free] the text of
/// every scene is on a free page as well.
ScriptSource wholePlay({bool free = false, String? first}) {
  final play = ScriptSource(
    productionId: 'lang',
    roles: [
      for (var i = 0; i < 20; i++) SourceRole(id: 'r$i', name: 'ROLLE $i'),
    ],
    scenes: [
      for (var i = 0; i < 100; i++)
        SourceScene(id: 's$i', number: '${i + 1}', title: 'Szene $i'),
    ],
    blocks: [
      for (var i = 0; i < 1000; i++)
        line(
          'b$i',
          's${i ~/ 10}',
          'Das ist die Zeile $i, und sie ist so lang wie eine gewöhnliche.',
          [if (i % 6 != 0) 'r${i % 20}'],
        ),
    ],
  );
  if (!free && first == null) return play;
  return ScriptSource(
    productionId: play.productionId,
    roles: play.roles,
    scenes: [
      for (final (i, s) in play.scenes.indexed)
        s.copyWith(
          draft: i == 50 && first != null
              ? first
              : free
              ? freeTextOf(play, s.id)
              : '',
        ),
    ],
    blocks: play.blocks,
  );
}

/// About as much as a free text may hold.
final longPage = [
  for (var i = 0; i < 900; i++)
    'ROLLE ${i % 20}: Das ist Satz $i, und er ist so lang wie gewöhnliche.',
].join('\n\n');

void main() {
  int time(void Function() work) {
    final watch = Stopwatch()..start();
    work();
    return watch.elapsedMicroseconds;
  }

  int median(List<int> times) => (times..sort())[times.length ~/ 2];

  /// Median time of a character typed into the free text of a scene that
  /// begins with [text].
  Future<int> typing(WidgetTester tester, ScriptSource play) async {
    final server = ScriptServer(play);
    final editor = await tester.open(Device(server, 'Leo'));
    var page = 0, structure = 0, lines = 0;
    editor.structure.addListener(() => structure++);
    editor.draft('s50').addListener(() => page++);
    for (var i = 500; i < 540; i++) {
      editor.block('b$i').addListener(() => lines++);
    }
    final times = <int>[];
    var text = editor.draft('s50').value;
    for (var i = 0; i < 200; i++) {
      text += i % 7 == 6 ? ' ' : 'a';
      times.add(time(() => editor.updateScene('s50', draft: text)));
      if (i % 10 == 0) await tester.seconds(.2);
    }
    expect((page, structure, lines), (200, 0, 0));
    await tester.pass(3);
    expect(server.model.scene('s50')!.draft, text);
    await tester.close(editor);
    return median(times);
  }

  testWidgets('Tippen auf einer langen freien Seite in einem ganzen Stück', (
    tester,
  ) async {
    await typing(tester, wholePlay(first: 'Kurz.'));
    final small = await typing(tester, wholePlay(first: 'Kurz.'));
    final large = await typing(tester, wholePlay(free: true, first: longPage));
    debugPrint('Je Zeichen: $small µs kurz, $large µs auf der langen Seite');
    expect(large, lessThan(2000));
  });

  test('Nach einer Pause wird nur die eine Szene neu gelesen', () {
    var play = wholePlay(free: true);
    void count(ScriptSource source) {
      ScriptStatistics.of(source);
      ScriptPages.of(source, const PageFormat());
      checkScript(source);
    }

    count(play);
    final first = time(() => count(wholePlay(free: true)));
    final kept = {
      for (final s in play.scenes) s.id: freeLinesOf(s, play.roles),
    };
    final times = <int>[];
    for (var i = 0; i < 21; i++) {
      play = ScriptSource(
        productionId: play.productionId,
        roles: [...play.roles],
        scenes: [
          for (final s in play.scenes)
            s.id == 's50' ? s.copyWith(draft: '${s.draft}a') : s,
        ],
        blocks: play.blocks,
      );
      times.add(time(() => count(play)));
      for (final s in play.scenes) {
        expect(
          identical(freeLinesOf(s, play.roles), kept[s.id]),
          s.id != 's50',
        );
      }
    }
    final again = median(times);
    debugPrint('Zählen: $first µs beim ersten Mal, dann $again µs');
    expect(again, lessThan(30000));
  });

  testWidgets('Eine lange Seite in Ordnung bringen', (tester) async {
    final editor = await tester.open(
      Device(ScriptServer(wholePlay(first: longPage)), 'Leo'),
    );
    late StructurePlan plan;
    final read = time(() => plan = planLocally(longPage, editor.source));
    expect(plan.lines.length, greaterThan(700));
    final apply = time(() => applyStructure(editor, 's50', plan));
    final page = freeTextOf(editor.source, 's50').replaceAll('Satz', 'Wort');
    final again = planLocally(page, editor.source);
    final change = time(() => applyStructure(editor, 's50', again));
    debugPrint(
      '${plan.lines.length} Zeilen: ${read ~/ 1000} ms lesen, '
      '${apply ~/ 1000} ms anlegen, ${change ~/ 1000} ms ändern',
    );
    expect(read + apply + change, lessThan(6000000));
    await tester.close(editor);
  });
}
