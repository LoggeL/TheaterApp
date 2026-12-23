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

  test('without the script the server names scenes by their number', () {
    const numbers = {'x': '10.5', 'z': '2', 'a': '2a', '3': '4', 'leer': ''};
    String? label(List<String> ids) => scenesLabel(null, ids, numbers: numbers);
    expect(label(['z']), 'Szene 2');
    expect(label(['3']), 'Szene 4', reason: 'the id is an older number');
    expect(label(['x', '1', 'a', 'z']), 'Szenen 1, 2, 2a, 10.5');
    expect(label(['1', '3', 'z']), 'Szenen 1, 2, 4');
    expect(scenesInOrder(null, ['x', 'a', '9', 'z'], numbers: numbers), [
      'z',
      'a',
      '9',
      'x',
    ]);
    // Cut, or left without a number.
    expect(label(['weg']), '1 Szene');
    expect(label(['leer', 'z']), '2 Szenen');
    // With the script its order counts, and the newer number.
    final script = _script(['z', 'x', '3']);
    expect(
      scenesLabel(script, ['3', 'x', 'z'], numbers: numbers),
      'Szenen 2–4',
    );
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
