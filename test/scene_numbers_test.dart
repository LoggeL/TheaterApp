import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/scripts/scripts.dart';

/// A script with the scenes [ids], in this order.
ScriptDocument _script(List<String> ids) => ScriptDocument(
  productionId: 'p',
  revision: '1',
  scenes: [
    for (final (i, id) in ids.indexed)
      ScriptScene(id: id, title: 'Titel $id', ordinal: i),
  ],
  roles: const [],
  cues: const [],
);

void main() {
  test('the numbers of the scenes, with gaps, in the order of the play', () {
    expect(scenesLabel(null, []), isNull);
    expect(scenesLabel(null, ['3']), 'Szene 3');
    expect(scenesLabel(null, ['4', '1', '3']), 'Szenen 1, 3, 4');
    expect(scenesLabel(null, ['1', '2']), 'Szenen 1, 2');
    // Ten follows nine, and only three and more are worth a dash.
    expect(scenesLabel(null, ['10', '9', '2', '1', '11']), 'Szenen 1, 2, 9–11');
    expect(scenesLabel(null, ['1', '2', '3', '4', '7']), 'Szenen 1–4, 7');
    expect(scenesInOrder(null, ['4', '1', '3']), ['1', '3', '4']);
  });

  test('a scene in between is never swallowed by a dash', () {
    final script = _script(['1', '2', '2a', '3', '4', '5']);
    expect(scenesLabel(script, ['1', '2', '3']), 'Szenen 1, 2, 3');
    expect(scenesLabel(script, ['1', '2', '2a', '3']), 'Szenen 1–3');
    expect(scenesLabel(script, ['2a', '3', '5']), 'Szenen 2a, 3, 5');
    expect(scenesLabel(null, ['2', '2a', '3']), 'Szenen 2, 2a, 3');
  });

  test('ids that are no numbers go by the script, else by their count', () {
    final script = _script(['anfang', 'mitte', 'ende', 'zugabe']);
    expect(scenesLabel(script, ['ende', 'anfang', 'zugabe']), 'Szenen 1, 3, 4');
    expect(scenesLabel(null, ['ende', 'anfang', 'zugabe']), '3 Szenen');
    expect(scenesLabel(null, ['ende']), '1 Szene');
    expect(sceneName(script, 'mitte'), 'Szene 2');
    expect(sceneName(null, 'mitte'), isNull);
  });
}
