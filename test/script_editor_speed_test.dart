import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';

import 'script_editor_session_fixture.dart';

/// An invented play of [count] lines in scenes of forty.
ScriptSource longPlay(int count) => ScriptSource(
  productionId: 'lang',
  roles: [for (var i = 0; i < 20; i++) SourceRole(id: 'r$i', name: 'ROLLE $i')],
  scenes: [
    for (var i = 0; i < count / 40; i++)
      SourceScene(id: 's$i', number: '${i + 1}', title: 'Szene $i'),
  ],
  blocks: [
    for (var i = 0; i < count; i++)
      line(
        'b$i',
        's${i ~/ 40}',
        'Das ist die Zeile $i, und sie ist so lang wie eine gewöhnliche.',
        [if (i % 6 != 0) 'r${i % 20}'],
      ),
  ],
);

void main() {
  /// Types 300 characters into the middle of a play with [count] lines, as
  /// its page does: with a listener on every line in sight. Gives the median
  /// time a character took in microseconds.
  Future<int> typing(WidgetTester tester, int count) async {
    final server = ScriptServer(longPlay(count));
    final editor = await tester.open(Device(server, 'Leo'));
    final id = 'b${count ~/ 2}';
    var told = 0, structure = 0, others = 0;
    void tell() => told++;
    void tellOthers() => others++;
    editor.structure.addListener(() => structure++);
    editor.block(id).addListener(tell);
    for (var i = 0; i < 40; i++) {
      final other = 'b${count ~/ 2 + 1 + i}';
      editor.block(other).addListener(tellOthers);
    }
    final times = <int>[];
    final watch = Stopwatch();
    var text = editor.block(id).value!.text;
    for (var i = 0; i < 300; i++) {
      text += i % 7 == 6 ? ' ' : 'a';
      watch
        ..reset()
        ..start();
      editor.updateBlock(id, text: text);
      watch.stop();
      times.add(watch.elapsedMicroseconds);
      expect(editor.block(id).value!.text, text);
      if (i % 10 == 0) await tester.seconds(.2);
    }
    expect((told, structure, others), (300, 0, 0));
    await tester.pass(3);
    expect(server.model.block(id)!.text, text);
    await tester.close(editor);
    times.sort();
    return times[times.length ~/ 2];
  }

  testWidgets('Tippen kostet bei 2.000 Zeilen so viel wie bei 100', (
    tester,
  ) async {
    await typing(tester, 100); // Warm up.
    final small = await typing(tester, 100), large = await typing(tester, 2000);
    debugPrint('Je Zeichen: $small µs bei 100, $large µs bei 2.000 Zeilen');
    // Twenty times the lines; far less than twenty times the time.
    expect(large, lessThan(small * 5 + 50));
    expect(large, lessThan(2000));
  });
}
