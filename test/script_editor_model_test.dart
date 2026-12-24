import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/features/script_editor/domain/scene_numbers.dart';
import 'package:theater_app/features/script_editor/domain/script_ids.dart';
import 'package:theater_app/features/script_editor/domain/script_model.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';

import 'script_editor_session_fixture.dart';

const _note = SourceNote(id: 'n1', on: NoteTarget.block, target: 'b2');

/// One of each kind, all of which do something to [teaPlay].
final oneOfEach = <ScriptOp>[
  BlockInsert(line('neu', 's1', 'Neu.', ['otto']), 'b2'),
  const UpdateOp(
    EntryType.block,
    'b2',
    set: {'text': 'Anders', 'kind': 'direction'},
  ),
  const BlockMove(['b4', 'b1', 'b6'], 's2', 'b5'),
  const BlockDelete(['b2', 'b3', 'b6']),
  const SceneInsert(SourceScene(id: 'neu', number: '1.5', title: 'Neu'), 's1'),
  const UpdateOp(
    EntryType.scene,
    's2',
    set: {'title': 'Besuch', 'summary': 'Es kommt wer.', 'status': 'idea'},
  ),
  const UpdateOp(EntryType.scene, 's1', set: {'parked': true}),
  const SceneMove('s3', null),
  const SceneDelete('s1'),
  const SceneRenumber(),
  const RoleInsert(SourceRole(id: 'neu', name: 'KATZE', actor: 'Mia')),
  const UpdateOp(EntryType.role, 'ida', set: {'name': 'IDUNA'}),
  const RoleMerge('ida', 'otto'),
  const RoleDelete('stumm'),
  const NoteInsert(
    SourceNote(id: 'n2', on: NoteTarget.role, target: 'ida', text: 'Laut!'),
  ),
  const UpdateOp(EntryType.note, 'n1', set: {'text': 'Kürzer', 'done': true}),
  const NoteDelete('n1'),
  CardInsert(
    StoryCard.of(CardKind.scene, id: 'scene:s1', fields: {'scene': 's1'}),
  ),
  const UpdateOp(
    EntryType.card,
    'paar',
    set: {
      'text': 'Vertraut',
      'done': true,
      'links': ['role:otto'],
    },
  ),
  const CardDelete('figure:ida'),
];

/// Sheets for two roles, one of which nobody plays, and what connects them.
final _cards = [
  StoryCard.of(
    CardKind.figure,
    id: 'figure:ida',
    fields: {'title': 'IDA', 'role': 'ida', 'want': 'Ruhe'},
  ),
  StoryCard.of(
    CardKind.figure,
    id: 'figure:gast',
    fields: {'role': 'gast', 'fear': 'Regen'},
  ),
  StoryCard.of(
    CardKind.relation,
    id: 'paar',
    fields: {
      'title': 'Fremd',
      'links': ['role:ida', 'role:gast', 'scene:s1'],
    },
  ),
];

ScriptSource start() {
  final play = teaPlay(notes: const [_note]);
  return ScriptSource(
    productionId: play.productionId,
    roles: [
      ...play.roles,
      const SourceRole(id: 'stumm', name: 'STUMM'),
    ],
    scenes: [
      play.scenes[0],
      play.scenes[1].copyWith(number: '7'),
      play.scenes[2],
    ],
    blocks: play.blocks,
    notes: play.notes,
    cards: _cards,
  );
}

void main() {
  test('Jede Op übersteht JSON, beim Speichern auch mit dem alten Wert', () {
    for (final op in oneOfEach) {
      final wire = jsonMap(jsonDecode(jsonEncode(op.toJson())));
      expect(wire['op'], op.name);
      expect(wire, isNot(contains('was')));
      expect(ScriptOp.fromJson(wire).toJson(), op.toJson());
      final stored = jsonMap(jsonDecode(jsonEncode(op.toStored())));
      expect(ScriptOp.fromJson(stored).toStored(), op.toStored());
    }
    expect(ScriptOp.fromJson({'op': 'block.dance'}), isA<UnknownOp>());
  });

  test('Unbekannte Felder des Servers gehen unverändert durch', () {
    final json = {
      'productionId': 'tee',
      'seq': 3,
      'roles': [
        {'id': 'a', 'name': 'A', 'rev': 1, 'hat': true},
      ],
      'scenes': [
        {'id': 's', 'number': '1', 'rev': 1, 'von': 'Tabelle'},
      ],
      'blocks': [
        {
          'id': 'b',
          'sceneId': 's',
          'kind': 'dialogue',
          'roles': ['a'],
          'text': 'Hallo',
          'rev': 1,
          'zeile': 7,
        },
      ],
    };
    final model = ScriptModel.of(ScriptSource.fromJson(json));
    model.apply(const UpdateOp(EntryType.block, 'b', set: {'text': 'Na?'}));
    final back = model.source.toJson();
    expect(back['blocks'][0]['zeile'], 7);
    expect(back['roles'][0]['hat'], true);
    expect(back['scenes'][0]['von'], 'Tabelle');
  });

  test('Jede Op hat eine genaue Umkehrung', () {
    for (final op in oneOfEach) {
      final model = ScriptModel.of(start());
      final before = fingerprintInAnyOrder(model.source);
      final result = model.apply(op);
      expect(result.changed, isTrue, reason: op.name);
      expect(
        fingerprintInAnyOrder(model.source),
        isNot(before),
        reason: op.name,
      );
      final after = fingerprintInAnyOrder(model.source);
      final redo = <ScriptOp>[];
      for (final undo in result.undo) {
        redo.insertAll(0, model.apply(undo).undo);
      }
      expect(
        fingerprintInAnyOrder(model.source),
        before,
        reason: '${op.name} zurück',
      );
      redo.forEach(model.apply);
      expect(
        fingerprintInAnyOrder(model.source),
        after,
        reason: '${op.name} noch einmal',
      );
    }
  });

  test('Umkehren stimmt auch nach langem Durcheinander', () {
    for (var seed = 0; seed < 300; seed++) {
      final random = Random(seed);
      final model = ScriptModel.of(start());
      final states = <String>[], undo = <List<ScriptOp>>[];
      for (var i = 0; i < 25; i++) {
        final before = fingerprintInAnyOrder(model.source);
        final op = randomOp(random, model);
        // The server takes no note on something that is gone, so deleting one
        // that was left behind is final.
        if (op is NoteDelete) {
          final note = model.note(op.id);
          if (note != null && !model.hasTarget(note)) continue;
        }
        final result = model.apply(op);
        if (!result.changed) {
          expect(fingerprintInAnyOrder(model.source), before);
          continue;
        }
        states.add(before);
        undo.add(result.undo);
      }
      while (undo.isNotEmpty) {
        undo.removeLast().forEach(model.apply);
        expect(
          fingerprintInAnyOrder(model.source),
          states.removeLast(),
          reason: '$seed',
        );
      }
    }
  });

  test('Was der Server meldet, führt überall zum selben Stand', () {
    for (var seed = 0; seed < 300; seed++) {
      final random = Random(seed);
      final server = ScriptModel.of(start()), other = ScriptModel.of(start());
      for (var i = 0; i < 12; i++) {
        final (:applied, rejected: _) = applyAll(server, [
          for (var k = 0; k <= random.nextInt(4); k++) randomOp(random, server),
        ]);
        for (final op in applied) {
          final sent = ScriptOp.fromJson(
            jsonMap(jsonDecode(jsonEncode(op.toStored()))),
          );
          expect(other.apply(sent, check: OpCheck.accepted).reason, isNull);
        }
        expect(fingerprint(other.source), fingerprint(server.source));
      }
    }
  });

  group('Karten', () {
    test('gehen mit der Rolle, auch wenn sie später kommen', () {
      final model = ScriptModel.of(start())
        ..apply(const RoleMerge('gast', 'otto'));
      expect(model.card('figure:gast')!.role, 'otto');
      expect(model.card('paar')!.links, ['role:ida', 'role:otto', 'scene:s1']);
      final late = model.apply(
        const UpdateOp(
          EntryType.card,
          'paar',
          set: {
            'links': ['role:gast', 'role:otto', 'role:weg'],
          },
          was: {
            'links': ['role:ida', 'role:gast', 'scene:s1'],
          },
        ),
      );
      expect(late.reason, isNull);
      expect(model.card('paar')!.links, ['role:otto', 'role:weg']);
      // Otto has a sheet by now; the late one becomes an idea.
      model.apply(
        CardInsert(
          StoryCard.of(
            CardKind.figure,
            id: 'spät',
            fields: {'title': 'Gast', 'role': 'gast'},
          ),
        ),
      );
      expect(model.card('spät')!.role, '');
      // Its own sheet may say again whose it is.
      expect(
        model
            .apply(
              const UpdateOp(
                EntryType.card,
                'figure:gast',
                set: {'role': 'gast', 'fear': 'Schnee'},
                was: {'role': 'gast', 'fear': 'Regen'},
              ),
            )
            .op!
            .fields['set'],
        {'fear': 'Schnee'},
      );
    });

    test('Beim Server zählt die Fassung, hier der alte Wert', () {
      final model = ScriptModel.of(start());
      applyAll(model, [
        const UpdateOp(EntryType.card, 'paar', rev: 1, set: {'title': 'Nah'}),
      ]);
      final (:applied, :rejected) = applyAll(model, [
        const UpdateOp(EntryType.card, 'paar', rev: 1, set: {'back': 'Na ja'}),
        const UpdateOp(EntryType.card, 'paar', rev: 1, set: {'title': 'Fern'}),
        CardInsert(
          StoryCard.of(CardKind.relation, id: 'paar', fields: {'title': 'Eh'}),
        ),
        const CardDelete('nirgends'),
        // Says nothing that is not there already.
        CardInsert(
          StoryCard.of(CardKind.relation, id: 'paar', fields: {'title': 'Nah'}),
        ),
      ]);
      expect(applied, hasLength(1));
      expect(
        [for (final r in rejected) (r.index, r.reason)],
        [(1, 'conflict'), (2, 'exists'), (3, 'missing')],
      );
      expect(rejected.first.current!['title'], 'Nah');
      final refused = model.apply(
        const UpdateOp(
          EntryType.card,
          'paar',
          set: {'title': 'Fern', 'color': 'red'},
          was: {'title': 'Fremd', 'color': ''},
        ),
      );
      expect(refused.reason, 'conflict');
      expect(model.card('paar')!.color, 'red');
      expect(model.card('paar')!.title, 'Nah');
    });
  });

  group('Regeln des Servers', () {
    ({ScriptSource source, List<ScriptOp> applied, List<RejectedOp> rejected})
    apply(List<ScriptOp> ops) => applyOps(start(), ops);
    UpdateOp set(String id, Map<String, Object?> set, {int rev = 1}) =>
        UpdateOp(EntryType.block, id, rev: rev, set: set);

    test('Ein Konflikt ist nur dasselbe Feld', () {
      final model = ScriptModel.of(start());
      applyAll(model, [
        set('b2', {'text': 'Zuerst'}),
      ]);
      expect(model.block('b2')!.rev, 2);
      final (applied: _, :rejected) = applyAll(model, [
        set('b2', {'microphone': '4'}),
        set('b2', {'text': 'Zuerst'}),
        set('b2', {'text': 'Zu spät', 'microphone': '5'}),
        set('b2', {'text': 'Danach'}, rev: 2),
      ]);
      expect(
        [for (final r in rejected) (r.index, r.reason)],
        [(2, 'conflict')],
      );
      expect(rejected.single.current!['text'], 'Zuerst');
      expect(model.block('b2')!.text, 'Danach');
      expect(model.block('b2')!.microphone, '4');
    });

    test('Eine abgelehnte Op hält die anderen nicht auf', () {
      final result = apply([
        const BlockDelete(['b2']),
        set('b2', {'text': 'Weg'}),
        set('b3', {'text': 'Da'}),
        const RoleDelete('otto'),
        const RoleInsert(SourceRole(id: 'x', name: 'otto')),
        const RoleInsert(SourceRole(id: 'gast', name: 'WIRT')),
        const SceneDelete('nirgends'),
      ]);
      expect(
        [for (final r in result.rejected) (r.index, r.reason)],
        [
          (1, 'missing'),
          (3, 'used'),
          (4, 'duplicate'),
          (5, 'exists'),
          (6, 'missing'),
        ],
      );
      expect(result.source.blocks[1].text, 'Da');
    });

    test('Fehlt der Anker, gilt der nächste Platz davor', () {
      final result = apply([
        const BlockDelete(['b2', 'b3']),
        BlockInsert(line('neu', 's1', 'Hier'), 'b3'),
        BlockInsert(line('ende', 's1', 'Dort'), 'unbekannt'),
      ]);
      expect(
        [
          for (final b in result.source.blocks)
            if (b.sceneId == 's1') b.id,
        ],
        ['b1', 'neu', 'b4', 'ende'],
      );
      expect((result.applied[1] as BlockInsert).after, 'b1');
    });

    test('Geparkte Szenen stehen ohne Nummer am Ende', () {
      final model = ScriptModel.of(start());
      final parked = model.apply(
        const UpdateOp(EntryType.scene, 's1', set: {'parked': true}),
      );
      expect(model.sceneOrder, ['s2', 's3', 's1']);
      expect(model.scene('s1')!.number, '');
      expect(parked.also.single, isA<SceneMove>());
      model.apply(const SceneMove('s1', 's2'));
      expect(model.sceneOrder, ['s2', 's3', 's1']);
      model.apply(const SceneRenumber());
      expect(model.scene('s1')!.number, '');
      expect(model.scene('s2')!.number, '1');
      expect(model.source.played.scenes, hasLength(2));
      expect(model.source.played.notes, isEmpty);
    });

    test('Nur Sprechtext hat Rollen; zusammengelegte werden gefunden', () {
      final result = apply([
        const RoleMerge('ida', 'otto'),
        set('b1', {
          'kind': 'dialogue',
          'roles': ['ida', 'weg'],
        }),
        set('b3', {'kind': 'audio'}),
      ]);
      expect(result.rejected, isEmpty);
      final blocks = {for (final b in result.source.blocks) b.id: b};
      expect(blocks['b1']!.roles, ['otto']);
      expect(blocks['b2']!.roles, ['otto']);
      expect(blocks['b3']!.roles, isEmpty);
      expect(result.source.roles.first.microphone, '1');
    });
  });

  test('Nummern neuer Szenen', () {
    String at(List<String> numbers, int index) => sceneNumberAt(numbers, index);
    expect(at(['10', '11'], 1), '10.5');
    expect(at(['10', '10.5', '11'], 2), '10.6');
    expect(at(['10', '10.5', '11'], 1), '10.3');
    expect(at(['10', '10.5', '10.6'], 2), '10.55');
    expect(at(['1', '2'], 0), '0.5');
    expect(at(['1', '2'], 2), '3');
    expect(at([], 0), '1');
    expect(at(['Prolog', '1'], 1), '0.5');
    expect(at(['3', '5'], 1), '4');
    // However often one goes in between, each is new.
    final numbers = ['1', '2'];
    for (var i = 0; i < 40; i++) {
      final index = Random(i).nextInt(numbers.length + 1);
      final number = sceneNumberAt(numbers, index);
      expect(numbers, isNot(contains(number)));
      numbers.insert(index, number);
    }
  });

  test('Ein Entwurf zählt durch und lässt Prolog und 2.5 stehen', () {
    ScriptModel draft(List<String> numbers) => ScriptModel.of(
      ScriptSource(
        productionId: 'x',
        scenes: [
          for (final (i, n) in numbers.indexed)
            SourceScene(id: '$i', number: n),
        ],
      ),
    );
    List<String> counted(List<String> numbers) {
      final model = draft(numbers);
      draftNumbers(model).forEach(model.apply);
      return [for (final s in model.source.scenes) s.number];
    }

    expect(counted(['1', '', '2']), ['1', '2', '3']);
    expect(counted(['Prolog', '', '4', '2.5']), ['Prolog', '1', '2', '2.5']);
    expect(draftNumbers(draft(['1', '2'])), isEmpty);
    expect(draftNumbers(draft(['2', '1'])).single, isA<SceneRenumber>());
  });

  test('Szenen-IDs sind kurz und ohne Vokale', () {
    final seen = <String>{};
    for (var i = 0; i < 500; i++) {
      final id = newSceneId(seen.contains);
      expect(
        id,
        matches(RegExp(r'^[B-DF-HJ-NP-TV-XZ][B-DF-HJ-NP-TV-XZ2-9]{4}$')),
      );
      expect(id, isNot(contains('L')));
      expect(seen.add(id), isTrue);
    }
    var draws = 0;
    newSceneId((_) => draws++ < 3);
    expect(draws, 4);
    expect(
      newScriptId(),
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
    );
  });
}

/// Any change, whether it makes sense or not.
ScriptOp randomOp(Random random, ScriptModel model) {
  T pick<T>(List<T> list) => list[random.nextInt(list.length)];
  final blocks = ['b1', 'b2', 'b3', 'b4', 'b5', 'b6', 'x1', 'x2', 'x3'];
  final scenes = ['s1', 's2', 's3', 'x4'];
  final roles = ['ida', 'otto', 'gast', 'stumm', 'x5'];
  final notes = ['n1', 'n2'];
  String? after(List<String> list) =>
      random.nextInt(4) == 0 ? null : pick(list);
  int rev(int? now) => max(0, (now ?? 1) - random.nextInt(3));
  final word = pick(['Tee', 'Kanne', 'Tasse', '']);
  final moved = {pick(blocks), pick(blocks)}.toList();
  final cards = ['figure:ida', 'figure:gast', 'paar', 'x6'];
  return switch (random.nextInt(21)) {
    0 || 1 || 2 => BlockInsert(
      line(pick(blocks), pick(scenes), word, [
        if (random.nextBool()) pick(roles),
      ]),
      after(blocks),
    ),
    3 || 4 || 5 => _update(
      EntryType.block,
      pick(blocks),
      rev,
      model,
      switch (random.nextInt(4)) {
        0 => {'text': word, 'microphone': '3'},
        1 => {'text': word},
        2 => {'kind': pick(BlockKind.values).name},
        _ => {
          'roles': [pick(roles)],
        },
      },
    ),
    6 || 7 => BlockMove(moved, pick(scenes), after(blocks)),
    8 => BlockDelete(moved),
    9 => SceneInsert(
      SourceScene(id: pick(scenes), number: '9', parked: random.nextBool()),
      after(scenes),
    ),
    10 => _update(EntryType.scene, pick(scenes), rev, model, {'title': word}),
    11 => _update(EntryType.scene, pick(scenes), rev, model, {
      'parked': random.nextBool(),
    }),
    12 => SceneMove(pick(scenes), after(scenes)),
    13 =>
      random.nextInt(3) == 0
          ? SceneDelete(pick(scenes))
          : const SceneRenumber(),
    14 => RoleInsert(
      SourceRole(id: pick(roles), name: pick(['KOCH', 'IDA', 'WIRT'])),
    ),
    15 => _update(EntryType.role, pick(roles), rev, model, {
      'name': pick(['KOCH', 'IDA', 'WIRT']),
    }),
    16 =>
      random.nextBool()
          ? RoleMerge(pick(roles), pick(roles))
          : RoleDelete(pick(roles)),
    17 => CardInsert(
      StoryCard.of(
        CardKind.figure,
        id: pick(cards),
        fields: {
          'title': word,
          'role': pick(roles),
          'links': ['role:${pick(roles)}', 'card:paar'],
        },
      ),
    ),
    18 => _update(EntryType.card, pick(cards), rev, model, switch (random
        .nextInt(3)) {
      0 => {'title': word, 'done': random.nextBool()},
      1 => {
        'links': ['role:${pick(roles)}', 'role:${pick(roles)}'],
      },
      _ => {'role': pick(roles), 'want': word},
    }),
    19 => CardDelete(pick(cards)),
    _ => switch (random.nextInt(3)) {
      0 => NoteInsert(
        SourceNote(
          id: pick(notes),
          on: NoteTarget.scene,
          target: pick(scenes),
          text: word,
        ),
      ),
      1 => _update(EntryType.note, pick(notes), rev, model, {'text': word}),
      _ => NoteDelete(pick(notes)),
    },
  };
}

UpdateOp _update(
  EntryType type,
  String id,
  int Function(int?) rev,
  ScriptModel model,
  Map<String, Object?> set,
) => UpdateOp(
  type,
  id,
  rev: rev(switch (type) {
    EntryType.block => model.block(id)?.rev,
    EntryType.scene => model.scene(id)?.rev,
    EntryType.role => model.role(id)?.rev,
    EntryType.note => model.note(id)?.rev,
    EntryType.card => model.card(id)?.rev,
  }),
  set: set,
);
