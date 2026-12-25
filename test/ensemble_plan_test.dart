import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/ensemble/domain/theater_member.dart';
import 'package:theater_app/features/script_editor/domain/planning/ensemble_names.dart';
import 'package:theater_app/features/script_editor/domain/planning/ensemble_plan.dart';
import 'package:theater_app/features/script_editor/domain/planning/ensemble_words.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_book.dart';

import 'ensemble_fixture.dart';
import 'script_editor_planning_fixture.dart';

/// 'WIRTIN 2: fegt den Hof', one for each part.
List<String> _parts(Iterable<ScenePart> parts) => [
  for (final p in parts)
    '${p.role.name} ${p.lines}${p.together > 0 ? '+${p.together}' : ''}'
        '${p.actions.isEmpty ? '' : ': ${p.actions.map((a) => a.text).join(' / ')}'}',
];

List<String> _row(PlanRow row) => [
  for (final stay in row.stays)
    for (final text in _parts(stay.parts)) '${stay.scene.number} $text',
];

PlanRow _person(EnsemblePlan plan, String name) =>
    plan.people.singleWhere((p) => p.name == name);

String _said(CastSuggestion s) =>
    '${s.role?.name ?? s.choices.map((r) => r.name).join('|')} = '
    '${s.people.map((p) => p.name).join('|')}';

/// Who a single direction means, with the numbered parts there are.
String _read(String text, {List<String> roles = const ['ENSEMBLE 1']}) {
  final reader = DirectionReader([
    for (final name in roles) SourceRole(id: name, name: name),
  ], PeopleNames(_players));
  final reading = reader.read(text);
  return [
    for (final p in reading.parts)
      p.called == null
          ? p.role.name
          : '${p.role.name}=${p.called!.people.map((c) => c.name).join('|')}',
    for (final g in reading.groups) '*${g.name}',
    for (final p in reading.people) '~${p.people.map((c) => c.name).join('|')}',
  ].join(', ');
}

final _players = [
  for (final m in innMembers)
    EnsembleCast(
      members: innMembers,
    ).of(SourceRole(id: 'x', name: 'X', actor: m.name))!.player,
];

void main() {
  group('who a direction means', () {
    test('numbered parts, alone, listed and in a range', () {
      expect(_read('Ensemble 1 geht ab.'), 'ENSEMBLE 1');
      expect(
        _read('ENSEMBLE 1, 2 und 4 tragen den Tisch.'),
        'ENSEMBLE 1, ENSEMBLE 2, ENSEMBLE 4',
      );
      expect(_read('Ensemble 1-3 ab'), 'ENSEMBLE 1, ENSEMBLE 2, ENSEMBLE 3');
      expect(
        _read('Ensemble 2 bis 4 ab'),
        'ENSEMBLE 2, ENSEMBLE 3, ENSEMBLE 4',
      );
      expect(_read('Ensemble 1/Ensemble 2 ab'), 'ENSEMBLE 1, ENSEMBLE 2');
      expect(_read('Ensemble 1 und 3 Stühle'), 'ENSEMBLE 1');
      expect(_read('Ensemble 10 geht ab.'), 'ENSEMBLE 10');
    });

    test('other numbered roles only where they exist', () {
      const roles = ['WACHE 1', 'WACHE 2', 'WIRTIN'];
      expect(
        _read('Wache 1 und 2 schlafen.', roles: roles),
        'WACHE 1, WACHE 2',
      );
      expect(_read('Wache 1 und 3 schlafen.', roles: roles), 'WACHE 1');
      expect(
        _read('Die Wirtin weckt Wache 2.', roles: roles),
        'WIRTIN, WACHE 2',
      );
    });

    test('the whole ensemble is not one of its parts', () {
      expect(_read('Das Ensemble tanzt.'), '*ENSEMBLE');
      expect(_read('ALLE ab.'), '*ALLE');
      // A word like any other.
      expect(_read('Alle Lichter gehen aus.'), '');
      expect(_read('Das Ensemblemitglied ruft.'), '');
    });

    test('a name beside a part', () {
      for (final text in [
        'Ensemble 1 (Kim) fegt.',
        'Ensemble 1 (Kim Beispiel) fegt.',
        'Ensemble 1 (KIM) fegt.',
        'Ensemble 1 (Beispiel) fegt.',
        'Ensemble 1: Kim',
        'Ensemble 1 = Kim, fegt',
        'Kim (Ensemble 1) fegt.',
        'Kim als Ensemble 1 fegt.',
      ]) {
        expect(_read(text), 'ENSEMBLE 1=Kim Beispiel', reason: text);
      }
      expect(
        _read('Ensemble 1 (Kim), 2 (Robin) und 3 (Alex) singen.'),
        'ENSEMBLE 1=Kim Beispiel, ENSEMBLE 2=Robin Muster, '
        'ENSEMBLE 3=Alex Fern',
      );
      expect(
        _read('Ensemble 1 und 2 (Kim und Robin) singen.'),
        'ENSEMBLE 1=Kim Beispiel, ENSEMBLE 2=Robin Muster',
      );
      expect(
        _read('Die Wirtin (Kim) lacht.', roles: ['WIRTIN']),
        'WIRTIN=Kim Beispiel',
      );
      expect(
        _read('Ensemble (Kim, Robin) singt.'),
        '~Kim Beispiel, ~Robin Muster',
      );
    });

    test('what only looks like a name', () {
      expect(_read('Ensemble 1 (leise) fegt.'), 'ENSEMBLE 1');
      expect(_read('Ensemble 1 (Dieb) flieht.'), 'ENSEMBLE 1');
      expect(_read('Kims Jacke fällt.'), '');
      expect(_read('Kim Schulze winkt.'), '');
      expect(_read('Eine Kim gibt es nicht.'), '');
      expect(_read('Kimono an der Wand.'), '');
      // Somebody in the play has that name.
      expect(_read('Kim lacht.', roles: ['KIM']), 'KIM');
      expect(_read('Kim lacht.', roles: ['KIM KLEIN']), '');
    });

    test('a first name two people have is nobody of them', () {
      expect(
        _read('Ensemble 1 (Toni) fegt.'),
        'ENSEMBLE 1=Toni Wald|Toni Berg',
      );
      expect(_read('Ensemble 1 (Toni B.) fegt.'), 'ENSEMBLE 1=Toni Berg');
      expect(_read('Toni W. fegt.'), '~Toni Wald');
      expect(_read('Toni fegt.'), '~Toni Wald|Toni Berg');
    });
  });

  group('the plan', () {
    test('who does what in which scene, also without a line', () {
      final plan = planOf(
        innPlay,
        casting: {'WIRTIN': 2, 'BOTE': 3, 'KOCH': 6},
        actors: {'ENSEMBLE 1': 'Kim Beispiel', 'ENSEMBLE 2': 'Toni Berg'},
      );
      expect(plan.people.map((p) => p.name), [
        'Alex Fern',
        'Kim Beispiel',
        'Robin Muster',
        'Sascha Klein',
        'Toni Berg',
      ]);
      expect(_row(_person(plan, 'Robin Muster')), [
        '1 WIRTIN 1: fegt den Hof',
        '2 WIRTIN 1',
      ]);
      expect(_row(_person(plan, 'Alex Fern')), [
        '1 BOTE 1',
        '3 BOTE 0: geht ab',
      ]);
      // By number, by name and as one of all.
      expect(_row(_person(plan, 'Kim Beispiel')), [
        '1 ENSEMBLE 1 1: Ensemble 1 und 3 tragen einen Tisch herein',
        '2 ENSEMBLE 1 0: lacht hinter der Tür',
        '3 ENSEMBLE 1 0+1: tanzt',
      ]);
      final silent = _person(plan, 'Kim Beispiel').stays[1].parts.single;
      expect(silent.silent, isTrue);
      expect(silent.actions.single.blockId, silent.blockId);
    });

    test('a part only a direction knows is there too, and open', () {
      final plan = planOf(innPlay, actors: {'ENSEMBLE 1': 'Kim Beispiel'});
      final three = plan.open.singleWhere((r) => r.name == 'ENSEMBLE 3');
      expect(_row(three), [
        '1 ENSEMBLE 3 0: Ensemble 1 und 3 tragen einen Tisch herein',
        '2 ENSEMBLE 3 0: trägt das Tablett herein. Dann stolpert es über die '
            'Katze',
        '3 ENSEMBLE 3 0+1: tanzt',
      ]);
      expect(plan.open.map((r) => r.name), contains('WIRTIN'));
      expect(plan.open.map((r) => r.name), isNot(contains('ENSEMBLE')));
    });

    test('by scene the whole ensemble is one entry', () {
      final plan = planOf(innPlay);
      final feast = plan.scenes[2];
      expect(_parts(feast.parts), ['KOCH 1', 'BOTE 0: geht ab']);
      final all = feast.groups.single;
      expect(all.name, 'ENSEMBLE');
      expect(all.lines, 1);
      expect(all.actions.single.text, 'tanzt');
      expect(all.parts.map((p) => p.role.name), [
        'ENSEMBLE 1',
        'ENSEMBLE 2',
        'ENSEMBLE 3',
      ]);
    });

    test('ALLE are those who are on stage anyway', () {
      final plan = planOf('''
# 1 | Fest
WIRTIN: Auf den Markt!
(ENSEMBLE 1 fegt.)
ALLE: Auf den Markt!
(ALLE gehen ab.)
# 2 | Danach
KOCH: Und das Essen?
''');
      final [fest, after] = plan.scenes;
      expect(
        [for (final p in fest.parts) '${p.role.name}: ${doingWords(p)}'],
        [
          'WIRTIN: 1 Zeile, 1 gemeinsam: gehen ab',
          'ENSEMBLE 1: 1 gemeinsam: fegt; gehen ab',
        ],
      );
      expect(groupMembers(fest.groups.single), 'Alle');
      expect(after.parts.single.role.name, 'KOCH');
    });

    test('whoever is on stage as somebody else is not in the ensemble', () {
      final plan = planOf(innPlay, casting: {'KOCH': 1, 'ENSEMBLE 1': 1});
      expect(_row(_person(plan, 'Kim Beispiel')), [
        '1 ENSEMBLE 1 1: Ensemble 1 und 3 tragen einen Tisch herein',
        '2 KOCH 1',
        '2 ENSEMBLE 1 0: lacht hinter der Tür',
        '3 KOCH 1',
      ]);
      // In the second scene the author has named both.
      expect(plan.doubles.map((d) => '${d.player.name} ${d.scene.number}'), [
        'Kim Beispiel 2',
      ]);
      expect(plan.doubles.single.certain, isFalse);
    });

    test('two roles at once, changes from scene to scene', () {
      final plan = planOf(
        innPlay,
        casting: {'WIRTIN': 1, 'BOTE': 1, 'KOCH': 1},
      );
      expect(plan.doubles.map((d) => d.scene.number), ['1', '2', '3']);
      expect(plan.doubles.first.certain, isTrue);
      final change = planOf(innPlay, casting: {'WIRTIN': 2, 'ENSEMBLE 2': 2});
      expect(change.changes.map((c) => '${c.from.name}>${c.to.name}'), [
        'ENSEMBLE 2>WIRTIN',
        // With all the others, on to the feast.
        'WIRTIN>ENSEMBLE 2',
      ]);
    });

    test('nobody cast and no members', () {
      final plan = planOf(innPlay, members: const []);
      expect(plan.people, isEmpty);
      expect(plan.suggestions, isEmpty);
      expect(plan.open.map((r) => r.name), [
        'WIRTIN',
        'ENSEMBLE 1',
        'ENSEMBLE 2',
        'ENSEMBLE 3',
        'BOTE',
        'KOCH',
      ]);
      expect(planOf('').isEmpty, isTrue);
    });

    test('wishes count last and say so', () {
      final source = readPlay(innPlay).played;
      Figure figure(String id, List<String> people) => Figure(
        role: source.roles.singleWhere((r) => r.id == id),
        card: StoryCard.of(
          CardKind.figure,
          id: 'figure:$id',
          fields: {'role': id, 'people': people},
        ),
      );
      final plan = EnsemblePlan.of(
        source,
        EnsembleCast(
          members: innMembers,
          casting: const {'WIRTIN': 2},
          figures: [
            figure('WIRTIN', ['1']),
            figure('KOCH', ['99', '1']),
          ],
        ),
      );
      expect(
        _person(plan, 'Robin Muster').roles.single.origin,
        PartOrigin.cast,
      );
      final kim = _person(plan, 'Kim Beispiel');
      expect(kim.roles.single.role.name, 'KOCH');
      expect(kim.roles.single.origin, PartOrigin.wish);
      expect(kim.stays.first.parts.first.isWish, isTrue);
    });
  });

  group('suggestions', () {
    test('a name beside a part, and one that has none', () {
      final plan = planOf(innPlay);
      expect(plan.suggestions.map(_said), [
        'ENSEMBLE 2 = Robin Muster',
        'ENSEMBLE 1|ENSEMBLE 3|ENSEMBLE 4 = Kim Beispiel',
      ]);
      expect(plan.suggestions.first.isClear, isTrue);
      expect(plan.suggestions.last.isClear, isFalse);
      // Nothing is taken for granted.
      expect(plan.people, isEmpty);
    });

    test('nothing for a part somebody has', () {
      final plan = planOf(
        innPlay,
        actors: {'ENSEMBLE 2': 'Alex Fern', 'ENSEMBLE 1': 'Kim Beispiel'},
      );
      expect(plan.suggestions, isEmpty);
    });

    test('two people of that name, or two names for one part: a choice', () {
      final toni = planOf('# 1\n(Ensemble 1 (Toni) fegt.)');
      expect(
        _said(toni.suggestions.single),
        'ENSEMBLE 1 = Toni Wald|Toni Berg',
      );
      expect(toni.suggestions.single.isClear, isFalse);
      final told = planOf(
        '# 1\n(Ensemble 1 (Toni) fegt.)\n(Ensemble 1 (Toni Berg) winkt.)',
      );
      expect(_said(told.suggestions.single), 'ENSEMBLE 1 = Toni Berg');
      final two = planOf(
        '# 1\n(Ensemble 1 (Kim) fegt.)\n(Ensemble 1 (Robin) winkt.)',
      );
      expect(
        _said(two.suggestions.single),
        'ENSEMBLE 1 = Kim Beispiel|Robin Muster',
      );
    });

    test('out of the name of a role and the beginning of a line', () {
      final plan = planOf('''
# 1
ENSEMBLE 1 (KIM): Hallo.
ENSEMBLE ROBIN: Hallo.
ENSEMBLE 3: (Alex) Hallo.
WIRTIN: (Sascha) Hallo.
''');
      expect(plan.suggestions.map(_said), [
        'ENSEMBLE 1 (KIM) = Kim Beispiel',
        'ENSEMBLE ROBIN = Robin Muster',
        'ENSEMBLE 3 = Alex Fern',
      ]);
    });

    test('taken over they are in the cast list, in one step of undo', () {
      final editor = MemoryScriptEditor(readPlay(innPlay));
      EnsemblePlan plan() => EnsemblePlan.of(
        editor.source.played,
        EnsembleCast(members: innMembers),
      );
      final roles = editor.source.roles.length;
      final robin = plan().suggestions.first;
      castPart(editor, robin.role!, robin.people.single);
      expect(plan().people.single.name, 'Robin Muster');

      final kim = plan().suggestions.single;
      castPart(editor, kim.choices.last, kim.people.single);
      expect(plan().suggestions, isEmpty);
      final row = _person(plan(), 'Kim Beispiel');
      expect(row.roles.single.role.name, 'ENSEMBLE 4');
      expect(_row(row).first, '2 ENSEMBLE 4 0: lacht hinter der Tür');
      editor.undo();
      expect(editor.source.roles.length, roles);
      expect(plan().suggestions.length, 1);
    });
  });

  test('a long play is read in no time', () {
    final members = [
      for (var i = 0; i < 80; i++)
        TheaterMember(id: i, name: 'Vorname${'abcdefgh'[i % 8]}$i Name$i'),
    ];
    final play = StringBuffer();
    for (var s = 1; s <= 50; s++) {
      play.writeln('# $s | Szene');
      for (var i = 0; i < 60; i++) {
        play.writeln(switch (i % 4) {
          0 =>
            '(Ensemble ${i % 9 + 1} und ${i % 7 + 1} tragen etwas herein. '
                'Die Rolle ${i % 40} winkt.)',
          1 => 'ENSEMBLE: Alle zusammen.',
          _ => 'ROLLE ${(s + i) % 40}: Ein Satz mit ein paar Worten.',
        });
      }
    }
    final source = readPlay('$play').played;
    expect(source.blocks.length, 3000);
    final cast = EnsembleCast(
      members: members,
      casting: {for (final (i, r) in source.roles.indexed) r.id: i % 30},
    );
    EnsemblePlan.of(source, cast);
    final watch = Stopwatch()..start();
    final plan = EnsemblePlan.of(source, cast);
    watch.stop();
    expect(plan.people, isNotEmpty);
    expect(watch.elapsedMilliseconds, lessThan(400));
    // ignore: avoid_print
    print('3000 lines: ${watch.elapsedMilliseconds} ms');
  });
}
