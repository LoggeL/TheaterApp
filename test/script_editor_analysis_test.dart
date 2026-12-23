import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_checks.dart';
import 'package:theater_app/features/script_editor/domain/script_diff.dart';
import 'package:theater_app/features/script_editor/domain/script_mentions.dart';
import 'package:theater_app/features/script_editor/domain/script_search.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/script_statistics.dart';

import 'script_editor_session_fixture.dart';

/// [teaPlay] with changes; a parked scene `weg` with one line of ida's.
ScriptSource play({
  List<SourceRole>? roles,
  List<SourceScene>? scenes,
  List<SourceBlock> Function(List<SourceBlock>)? blocks,
}) {
  final tea = teaPlay();
  return ScriptSource(
    productionId: 'tee',
    roles: roles ?? tea.roles,
    scenes: [
      ...scenes ?? tea.scenes,
      const SourceScene(id: 'weg', number: '', title: 'Weg', parked: true),
    ],
    blocks: [
      ...blocks?.call(tea.blocks) ?? tea.blocks,
      line('w1', 'weg', 'Der alte Tee.', ['ida']),
    ],
  );
}

void main() {
  group('Statistik', () {
    test('Zeilen, Wörter, Szenen und Matrix ohne die Ablage', () {
      final s = ScriptStatistics.of(play());
      expect((s.lines, s.words), (4, 4 + 4 + 5 + 2));
      expect(
        [for (final r in s.roles) (r.roleId, r.lines, r.words)],
        [('ida', 2, 9), ('otto', 1, 4), ('gast', 1, 2)],
      );
      expect(s.roles.first.sceneIds, ['s1']);
      expect(s.linesIn('s1', 'ida'), 2);
      expect(s.linesIn('s2', 'ida'), 0);
      expect(s.linesIn('weg', 'ida'), 0);
      expect([for (final scene in s.scenes) scene.sceneId], ['s1', 's2', 's3']);
    });

    test('Dauer: Wörter, Pausen und Regie; Klammern zählen nicht', () {
      expect(spokenWords("(seufzt) Wie geht's dir, Oma-Ida? [lacht]"), 4);
      final s = ScriptStatistics.of(play());
      final spoken = Duration(milliseconds: (15 / 130 * 60000).round());
      final expected =
          spoken + const Duration(seconds: 4) + const Duration(seconds: 10);
      expect(
        (s.duration - expected).inMilliseconds.abs(),
        lessThan(10),
        reason: '${s.duration}',
      );
      var sum = Duration.zero;
      for (final scene in s.scenes) {
        sum += scene.duration;
      }
      expect((s.duration - sum).inMilliseconds.abs(), lessThan(10));
      expect(s.scenes.last.duration, Duration.zero);
    });

    test('Zwei Rollen in einer Zeile zählen beide, die Zeile einmal', () {
      final s = ScriptStatistics.of(
        play(
          blocks: (b) => [
            ...b,
            line('b7', 's3', 'Auf Wiedersehen!', ['ida', 'otto']),
          ],
        ),
      );
      expect(s.lines, 5);
      expect(s.linesIn('s3', 'ida'), 1);
      expect(s.linesIn('s3', 'otto'), 1);
    });
  });

  group('Prüfungen', () {
    List<ScriptIssueKind> kinds(ScriptSource source) => [
      for (final issue in checkScript(source)) issue.kind,
    ];

    test('Ein fertiges Stück ist still', () {
      expect(
        kinds(play(blocks: (b) => [...b, line('b7', 's3', 'Ab.')])),
        isEmpty,
      );
    });

    test('Rolle ohne Text, auch wenn sie in der Ablage spricht', () {
      final issues = checkScript(
        play(
          roles: [
            ...teaPlay().roles,
            const SourceRole(id: 'x', name: 'WIRTIN'),
          ],
          blocks: (b) => [
            for (final block in b)
              if (!block.roles.contains('ida')) block,
            line('b7', 's3', 'Ab.'),
          ],
        ),
      );
      expect(
        [for (final i in issues) i.message],
        ['IDA hat nur Text in der Ablage.', 'WIRTIN hat keinen Text.'],
      );
    });

    test('Rolle fehlt: verhindert das Veröffentlichen', () {
      final source = play(
        blocks: (b) => [
          ...b,
          const SourceBlock(
            id: 'b7',
            sceneId: 's3',
            kind: BlockKind.dialogue,
            text: 'Wer spricht?',
          ),
        ],
      );
      final issue = checkScript(source).single;
      expect(issue.kind, ScriptIssueKind.lineWithoutRole);
      expect((issue.sceneId, issue.blockId), ('s3', 'b7'));
      expect(issue.blocksPublishing, isTrue);
      expect(linesWithoutRole(source), ['b7']);
    });

    test('Leeres, doppelte Nummern, Mikrofone, ähnliche Namen', () {
      final found = checkScript(
        play(
          roles: const [
            SourceRole(id: 'ida', name: 'IDA', microphone: '1'),
            SourceRole(id: 'otto', name: 'MARLENE', microphone: '1'),
            SourceRole(id: 'gast', name: 'MARLEEN', microphone: 'links?'),
          ],
          scenes: const [
            SourceScene(id: 's1', number: '1'),
            SourceScene(id: 's2', number: '1'),
            SourceScene(id: 's3', number: '3'),
          ],
          blocks: (b) => [...b, line('b7', 's2', ' ')],
        ),
      );
      expect(
        {for (final i in found) i.kind},
        {
          ScriptIssueKind.similarRoles,
          ScriptIssueKind.sameSceneNumber,
          ScriptIssueKind.emptyScene,
          ScriptIssueKind.emptyLine,
          ScriptIssueKind.unusualMicrophone,
          ScriptIssueKind.sharedMicrophone,
        },
      );
      final shared = found.firstWhere(
        (i) => i.kind == ScriptIssueKind.sharedMicrophone,
      );
      expect(shared.sceneId, 's1');
      expect(shared.roleIds, ['ida', 'otto']);
    });

    test('Zwei, die beide viel sprechen, heißen absichtlich ähnlich', () {
      expect(
        kinds(
          play(
            roles: const [
              SourceRole(id: 'ida', name: 'ARIANE'),
              SourceRole(id: 'otto', name: 'MARIANE'),
              SourceRole(id: 'gast', name: 'GAST'),
            ],
            blocks: (b) => [
              ...b,
              for (var i = 0; i < 5; i++) ...[
                line('x$i', 's3', 'Ja.', ['ida']),
                line('y$i', 's3', 'Nein.', ['otto']),
              ],
            ],
          ),
        ),
        isEmpty,
      );
    });
  });

  group('Vergleich', () {
    test('Gleiches ist leer, auch bei anderen Entwurfsfeldern', () {
      final after = play(
        scenes: [
          for (final s in teaPlay().scenes) s.copyWith(summary: 'Neu gedacht'),
        ],
      );
      expect(diffScripts(play(), after).isEmpty, isTrue);
    });

    test('Neu, geändert, gestrichen, verschoben, betroffene Rollen', () {
      final after = play(
        roles: const [
          SourceRole(id: 'ida', name: 'IDUNA', microphone: '1'),
          SourceRole(id: 'otto', name: 'OTTO'),
          SourceRole(id: 'gast', name: 'GAST'),
        ],
        blocks: (b) => [
          b[0],
          b[2],
          b[1],
          b[3].copyWith(text: 'Kalter Tee bleibt kalt.'),
          b[4],
          line('neu', 's2', 'Ja bitte?', ['otto']),
        ],
      );
      final diff = diffScripts(play(), after);
      expect([for (final b in diff.added) b.id], ['neu']);
      expect([for (final b in diff.removed) b.id], ['b6']);
      expect([for (final c in diff.changed) c.after.id], ['b4']);
      // Two changed places, but only one had to move.
      expect(diff.moved, hasLength(1));
      expect(diff.roleIds, containsAll(['ida', 'otto', 'gast']));
      expect(diff.roles.single.after!.name, 'IDUNA');
      expect(diff.scenes, isEmpty);
    });

    test('Ablegen zählt als gestrichen', () {
      final after = play(
        scenes: [
          for (final s in teaPlay().scenes)
            s.id == 's2' ? s.copyWith(parked: true, number: '') : s,
        ],
      );
      final diff = diffScripts(play(), after);
      expect([for (final b in diff.removed) b.id], ['b5', 'b6']);
      expect(diff.scenes.single.before!.id, 's2');
      expect(diff.scenes.single.after, isNull);
      expect(diffScripts(after, play()).added, hasLength(2));
    });
  });

  group('Suche', () {
    List<String> found(ScriptSearch search) => [
      for (final hit in findInScript(play(), search))
        '${hit.blockId}@${hit.start}${hit.parked ? ' abgelegt' : ''}',
    ];

    test('Schreibung, ganze Wörter, nur Sprechtext, Ablage gekennzeichnet', () {
      expect(found(const ScriptSearch('tee')), [
        'b2@4',
        'b4@7',
        'w1@9 abgelegt',
      ]);
      expect(found(const ScriptSearch('tee', caseSensitive: true)), isEmpty);
      expect(found(const ScriptSearch('alt')), hasLength(3));
      expect(found(const ScriptSearch('kalt', wholeWords: true)), ['b2@12']);
      expect(found(const ScriptSearch('tisch')), ['b1@14']);
      expect(found(const ScriptSearch('tisch', spokenOnly: true)), isEmpty);
      expect(found(const ScriptSearch('  ')), isEmpty);
    });

    test('Zeichen sind wörtlich gemeint, Anführungen egal', () {
      const search = ScriptSearch('"Na..." (ab)');
      expect(search.matchesIn('Er: „Na…“ (ab)'), hasLength(1));
      expect(
        const ScriptSearch("geht's").matchesIn('Wie geht’s?'),
        hasLength(1),
      );
      expect(const ScriptSearch('.').matchesIn('ab'), isEmpty);
    });
  });

  group('Rollennamen in Regieanweisungen', () {
    ScriptSource named(List<String> names, List<String> directions) => play(
      roles: [
        for (final (i, name) in names.indexed)
          SourceRole(id: 'r$i', name: name),
      ],
      scenes: teaPlay().scenes,
      blocks: (_) => [
        for (final (i, text) in directions.indexed) line('d$i', 's1', text),
        line('t', 's1', 'KRABBE sagt der Text.', ['r0']),
      ],
    );
    List<(String, String)> stale(
      ScriptSource source, [
      Map<String, Set<String>> former = const {},
    ]) => [
      for (final s in staleMentions(source, formerNames: former))
        (s.found, s.roleId),
    ];

    test('Ganze Wörter, der längste Name gilt, kein Sprechtext', () {
      final source = named(
        ['KRABBE', 'FRAU KRABBE'],
        [
          'KRABBE geht. Frau  Krabbe bleibt.',
          'Krabbes Hut, krabbeln, (Krabbe)',
        ],
      );
      String at(SearchHit h) => source.blocks
          .firstWhere((b) => b.id == h.blockId)
          .text
          .substring(h.start, h.end);
      expect(roleMentions(source, 'r0').map(at), [
        'KRABBE',
        'Krabbe',
        'Krabbe',
      ]);
      expect(roleMentions(source, 'r0').map((m) => m.ending), [0, 1, 0]);
      expect(roleMentions(source, 'r1').map(at), ['Frau  Krabbe']);
      expect(roleMentions(source, 'fehlt'), isEmpty);
    });

    test('Frühere Namen werden gefunden, solange sie niemand trägt', () {
      final source = named(['KRABBE', 'LISA'], ['QUALLE ab. Eine Qualle.']);
      expect(stale(source), isEmpty);
      expect(
        stale(source, {
          'r0': {'QUALLE'},
        }),
        [('QUALLE', 'r0')],
      );
      expect(
        stale(named(['KRABBE', 'QUALLE'], ['QUALLE ab.']), {
          'r0': {'QUALLE'},
        }),
        isEmpty,
      );
    });

    test('Vertippt ja; Gruppen, Mehrzahl und Geschrei nein', () {
      expect(stale(named(['KRABBE', 'WACHE', 'BRUDER'], ['KRABE geht ab.'])), [
        ('KRABE', 'r0'),
      ]);
      expect(
        stale(
          named(
            ['KRABBE', 'WACHE', 'BRUDER'],
            [
              'WACHEN und BRÜDER kommen, die KINDER folgen.',
              'ACHTUNG, KRABE!',
              'STURM.',
              'Die LEUTE gehen.',
            ],
          ),
        ),
        isEmpty,
      );
    });
  });
}
