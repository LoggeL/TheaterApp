import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/scripts/domain/cue_list.dart'
    show CueScene;
import 'package:theater_app/features/script_editor/domain/planning/casting_check.dart';
import 'package:theater_app/features/script_editor/domain/planning/characters.dart';
import 'package:theater_app/features/script_editor/domain/planning/note_list.dart';
import 'package:theater_app/features/script_editor/domain/planning/printouts.dart';
import 'package:theater_app/features/script_editor/domain/planning/read_through.dart';
import 'package:theater_app/features/script_editor/domain/planning/scene_plan.dart';
import 'package:theater_app/features/script_editor/domain/planning/script_timeline.dart';
import 'package:theater_app/features/script_editor/domain/planning/source_memo.dart';
import 'package:theater_app/features/script_editor/domain/planning/stage_presence.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/script_statistics.dart';

import 'script_editor_planning_fixture.dart';

Player? Function(SourceRole) cast(Map<String, String> players) =>
    (role) => switch (players[role.id]) {
      final name? => Player(key: name, name: name),
      null => null,
    };

List<String> names(Iterable<SourceRole> roles) => [for (final r in roles) r.id];
List<String> ids(Iterable<SourceScene> scenes) => [
  for (final s in scenes) s.id,
];

void main() {
  final play = readPlay(busPlay), played = play.played;

  group('the time a play takes', () {
    test('adds up to what the statistics say', () {
      final timeline = ScriptTimeline.of(played);
      final whole = ScriptStatistics.of(played).duration;
      expect(
        (timeline.total - whole).abs(),
        lessThan(const Duration(milliseconds: 40)),
      );
      expect(timeline.startOf('b1'), Duration.zero);
      expect(timeline.endOf('b2'), const Duration(seconds: 5));
      expect(timeline.startOf('b3'), const Duration(seconds: 5));
    });

    test('is told in words', () {
      expect(playingTime(const Duration(seconds: 20)), 'unter 1 Min.');
      expect(playingTime(const Duration(seconds: 95)), '2 Min.');
      expect(playingTime(const Duration(minutes: 60)), '1 Std.');
      expect(playingTime(const Duration(minutes: 72)), '1 Std. 12 Min.');
      expect(shortTime(const Duration(seconds: 45)), '45 Sek.');
      expect(shortTime(const Duration(seconds: 80)), '1:20 Min.');
      expect(clockTime(const Duration(seconds: 245)), '4:05');
      expect(clockTime(const Duration(seconds: 3729)), '1:02:09');
    });
  });

  group('who is on stage', () {
    test('a direction names whole names only, in any case', () {
      final names = RoleNames(const [
        SourceRole(id: '1', name: 'Gast 1'),
        SourceRole(id: '10', name: 'GAST 10'),
        SourceRole(id: 'M', name: 'Marta'),
        SourceRole(id: 'A', name: 'ALLE'),
        SourceRole(id: '', name: ''),
      ]);
      expect(names.idsIn('GAST 10 und Marta gehen ab.'), {'10', 'M'});
      expect(names.idsIn('Gast  1, gast 10.'), {'1', '10'});
      expect(names.idsIn('Martas Hut. Alle ab.'), isEmpty);
      expect(RoleNames(const []).idsIn('Marta'), isEmpty);
    });

    test('speaking and only being named are told apart', () {
      final presence = StagePresence.of(played);
      expect(presence.speaks('s1', 'WIRT'), isTrue);
      final silent = StagePresence.of(
        readPlay('# 1 | A\nMARTA: Da.\n(WIRT ab.)\n# 2 | B\nWIRT: So.'),
      );
      expect(silent.isSilent('s1', 'WIRT'), isTrue);
      expect(silent.isSilent('s2', 'WIRT'), isFalse);
    });
  });

  group('the scene plan', () {
    final plan = ScenePlan.of(play);

    test('has a card for every scene and keeps the parked ones apart', () {
      expect(ids(plan.played.map((c) => c.scene)), [
        's1', 's2', 's3', 's4', 's5', 's6', //
      ]);
      expect(ids(plan.parked.map((c) => c.scene)), ['s7']);
      expect(plan.withStatus(SceneStatus.done), 2);
      expect(plan.withStatus(SceneStatus.draft), 2);
      expect(plan.inSequence, isTrue);
      expect(plan.duration, ScriptTimeline.of(played).total);
    });

    test('shows who speaks most first, and who is only planned', () {
      final [first, _, _, _, fifth, sixth] = plan.played;
      expect(names(first.roles), ['PAUL', 'MARTA', 'WIRT']);
      expect(first.planned, isEmpty);
      expect(fifth.roles, isEmpty);
      expect(names(fifth.planned), ['WIRT', 'FRAU KRÖGER', 'MARTA']);
      expect(fifth.isBlank, isFalse);
      expect(sixth.isBlank, isTrue);
    });

    test('calls scenes by number and title', () {
      expect(sceneName(play.scenes.first), 'Szene 1 · Der Aushang');
      expect(sceneName(play.scenes[5]), 'Szene 6');
      expect(sceneName(play.scenes.last), 'Ablage · Der Traum vom Zug');
      final s = play.scenes;
      expect(sceneNumbers([s[0], s[1], s[2], s[4]], s), '1–3, 5');
      expect(sceneNumbers([s[1], s[0]], s), '1, 2');
    });
  });

  group('the characters', () {
    final all = {for (final c in charactersOf(played)) c.role.id: c};

    test('come with their numbers, most text first', () {
      expect(all.keys.first, 'FRAU KRÖGER');
      final paul = all['PAUL']!;
      expect(paul.lines, hasLength(6));
      expect(ids(paul.scenes), ['s1', 's2', 's3']);
      expect(paul.words, paul.lines.fold(0, (n, l) => n + wordsOf(l.block)));
    });

    test('know the line that cues them', () {
      final lines = all['MARTA']!.lines;
      expect(lines.first.cue!.text, startsWith('Fällst du'));
      // The first line of a scene has nothing before it.
      final third = lines.firstWhere((l) => l.block.sceneId == 's3');
      expect(third.cue, isNull);
      // Spoken together after somebody else.
      final together = lines.firstWhere((l) => l.block.roles.length > 1);
      expect(together.cue!.text, 'Mein Hut!');
    });

    test('share scenes with others, spoken or silent', () {
      final marta = all['MARTA']!;
      expect(marta.shared.first.role.id, 'PAUL');
      expect(ids(marta.shared.first.scenes), ['s1', 's2', 's3']);
      expect(marta.apart, isEmpty);
      expect(names(all['WIRT']!.apart), ['BUSFAHRER', 'FRAU KRÖGER', 'KIND']);
    });
  });

  group('the casting', () {
    test('finds one person in two roles of a scene', () {
      final check = checkCasting(
        played,
        cast({'PAUL': 'Kim', 'WIRT': 'Kim', 'MARTA': 'Alex'}),
      );
      final double = check.doubles.single;
      expect(double.player.name, 'Kim');
      expect(double.scene.id, 's1');
      expect(names(double.roles), ['PAUL', 'WIRT']);
      expect(double.certain, isTrue);
      expect(double.blockId, 'b9');
      expect(names(check.open.map((o) => o.role)), [
        'FRAU KRÖGER',
        'KIND',
        'BUSFAHRER',
      ]);
    });

    test('is not sure about a role that a direction only names', () {
      final check = checkCasting(
        readPlay(
          '# 1 | A\nMARTA: Da kommt er.\n(PAUL ab.)\n# 2 | B\nPAUL: So.',
        ).played,
        cast({'MARTA': 'Kim', 'PAUL': 'Kim'}),
      );
      expect(check.doubles.single.certain, isFalse);
      expect(check.doubles.single.silent, {'PAUL'});
    });

    test('measures the time for a change of costume', () {
      final check = checkCasting(
        played,
        cast({'WIRT': 'Kim', 'BUSFAHRER': 'Kim', 'KIND': 'Alex'}),
      );
      final timeline = ScriptTimeline.of(played);
      final change = check.changes.single;
      expect(change.from.id, 'WIRT');
      expect(change.to.id, 'BUSFAHRER');
      expect((change.fromScene.id, change.toScene.id), ('s1', 's2'));
      expect(change.time, timeline.startOf('b11') - timeline.endOf('b9'));
      expect(change.time, Duration.zero, reason: 'the cue takes no time');
      expect(change.tight, isTrue);
    });

    test('a change over a scene in between counts while it is short', () {
      final long = 'PAUL: ${List.filled(400, 'Wort').join(' ')}';
      List<QuickChange> changes(String between) => checkCasting(
        readPlay(
          '# 1 | A\nWIRT: Ab.\n# 2 | B\n$between\n# 3 | C\nKIND: Da.',
        ).played,
        cast({'WIRT': 'Kim', 'KIND': 'Kim'}),
      ).changes;
      expect(changes('PAUL: Kurz.').single.toScene.id, 's3');
      expect(changes(long), isEmpty);
      // The same role again is no change, whatever lies between.
      expect(changes('WIRT: Noch da.'), hasLength(1));
    });

    test('the last thing seen of a role is when it leaves', () {
      final check = checkCasting(
        readPlay(
          '# 1 | A\nWIRT: Ich gehe.\nPAUL: Bis dann.\n(WIRT ab.)\n'
          '# 2 | B\nPAUL: Endlich allein.\nKIND: Nein.',
        ).played,
        cast({'WIRT': 'Kim', 'KIND': 'Kim'}),
      );
      expect(check.changes.single.fromBlockId, 'b3');
      expect(check.changes.single.toBlockId, 'b5');
    });

    test('shares out the text', () {
      final check = checkCasting(
        played,
        cast({'PAUL': 'Kim', 'KIND': 'Kim', 'MARTA': 'Alex'}),
      );
      expect([for (final l in check.loads) l.player.name], ['Kim', 'Alex']);
      expect(check.loads.first.roles, hasLength(2));
      expect(check.loads.fold(0.0, (n, l) => n + l.share), closeTo(1, 1e-9));
      expect(checkCasting(played, (_) => null).loads, isEmpty);
    });
  });

  group('the read-through', () {
    test('goes through scenes, lines and directions', () {
      final steps = readSteps(played);
      expect(steps.first.isHeading, isTrue);
      expect(steps[1].block!.kind, BlockKind.direction);
      expect(steps.map((s) => s.scene.id).toSet(), {'s1', 's2', 's3', 's4'});
      expect(steps.where((s) => s.block?.kind == BlockKind.lighting), isEmpty);
    });

    test('without directions they stand above the next line', () {
      final steps = readSteps(played, directions: false);
      expect(steps[1].block!.id, 'b3');
      expect(steps[1].directions.single.id, 'b2');
      final last = readSteps(
        readPlay('# 1 | A\nMARTA: Da.\n(Ab.)').played,
        directions: false,
      ).last;
      expect(last.block!.kind, BlockKind.direction, reason: 'nothing is lost');
    });

    test('begins at a scene, a line or the line after a cue', () {
      final steps = readSteps(played);
      ReadStep at({String? scene, String? block}) =>
          steps[firstStep(steps, played, sceneId: scene, blockId: block)];
      expect(at().scene.id, 's1');
      expect(at(scene: 's3').isHeading, isTrue);
      expect(at(block: 'b7').block!.id, 'b7');
      expect(at(block: 'b8').block!.id, 'b9');
      expect(at(block: 'gone').scene.id, 's1');
      expect(at(scene: 's5').scene.id, 's1', reason: 'it has no lines');
    });

    test('measures without the pauses', () {
      var now = DateTime.utc(2026);
      void wait(int seconds) => now = now.add(Duration(seconds: seconds));
      final clock = ReadingClock(() => now);
      final steps = readSteps(played);
      clock.start('s1');
      wait(10);
      clock.finished(steps[1]);
      clock.pause();
      wait(100);
      clock.start('s1');
      wait(5);
      clock.enter('s2');
      wait(7);
      expect(clock.timeOf('s1'), const Duration(seconds: 15));
      expect(clock.timeOf('s2'), const Duration(seconds: 7));
      expect(clock.total, const Duration(seconds: 22));
      expect(clock.estimate, const Duration(seconds: 5));
      expect(clock.projected(const Duration(minutes: 90)), isNull);
    });

    test('projects the pace onto the whole play', () {
      var now = DateTime.utc(2026);
      final clock = ReadingClock(() => now)..start('s1');
      final steps = readSteps(longPlay(200).played);
      for (final step in steps) {
        clock.finished(step);
      }
      now = now.add(clock.estimate * 2);
      final whole = clock.projected(const Duration(minutes: 50))!;
      expect(whole.inMinutes, 100);
    });

    test('reads aloud what is spoken, and directions on demand', () {
      final line = played.blocks.firstWhere((b) => b.id == 'b4');
      expect(spokenParts(line), const [
        SpokenPart('Halt lieber den Stuhl fest. Und lies vor, was draufsteht.'),
      ]);
      expect(spokenParts(line, directions: true), const [
        SpokenPart('Halt lieber den Stuhl fest.'),
        SpokenPart('sie schwankt', aside: true),
        SpokenPart('Und lies vor, was draufsteht.'),
      ]);
      const silence = SourceBlock(
        id: 'x',
        sceneId: 's1',
        kind: BlockKind.dialogue,
        text: '(schweigt) …',
      );
      expect(spokenParts(silence), isEmpty);
    });

    test('gives every role a voice of its own', () {
      final voices = {for (var i = 0; i < 10; i++) voiceFor(i, 2)};
      expect(voices, hasLength(10));
      expect(voiceFor(0, 2), const RoleVoice(0));
      expect(voiceFor(1, 2), const RoleVoice(1));
    });
  });

  group('the booklet of a role', () {
    final roles = {for (final p in roleParts(played)) p.role.id: p};

    test('has every line with the words before it', () {
      final marta = roles['MARTA']!;
      expect(marta.lines, 6);
      final [first, second, ...] = marta.scenes.first.entries;
      expect(first, isA<PartDirection>());
      expect((second as PartCue).text, contains('noch kurz warten?'));
      expect(
        marta.scenes.first.entries.whereType<PartLine>().map((e) => e.block.id),
        ['b4', 'b6'],
      );
    });

    test('an entrance has its cue before the direction', () {
      final part = roleParts(
        readPlay(
          '# 1 | A\nWIRT: Wer klopft da?\n(Stille.)\n(MARTA tritt ein.)\n'
          'MARTA: Ich.\nWIRT: Aha.\nPAUL: So.\nMARTA: Eben.',
        ).played,
        roleIds: {'MARTA'},
      ).single;
      expect(part.scenes.single.entries.map((e) => e.block.id), [
        'b1', 'b2', 'b3', 'b4', 'b6', 'b7', //
      ]);
    });

    test('a role without lines has none, unless it is asked for', () {
      final play = readPlay('# 1 | A\nMARTA: Da.\nHUND: Wuff.\n(HUND ab.)');
      final silent = ScriptSource(
        productionId: 'x',
        roles: play.roles,
        scenes: play.scenes,
        blocks: [play.blocks.first, play.blocks.last],
      );
      expect(roleParts(silent).map((p) => p.role.id), ['MARTA']);
      final hund = roleParts(silent, roleIds: {'HUND'}).single;
      expect(hund.lines, 0);
      expect(hund.scenes.single.silent, isTrue);
    });

    test('the cue words are the end of a longer line', () {
      expect(cueWords('Kurz und gut.'), 'Kurz und gut.');
      expect(
        cueWords(
          'Das ist ein sehr langer Satz, den niemand braucht. '
          'Komm jetzt endlich mit nach draußen!',
        ),
        '… Komm jetzt endlich mit nach draußen!',
      );
      expect(
        cueWords(
          'eins zwei drei vier fünf sechs sieben acht neun zehn elf '
          'zwölf dreizehn (ab)',
        ),
        '… vier fünf sechs sieben acht neun zehn elf zwölf dreizehn',
      );
    });
  });

  group('the cue list', () {
    List<String> names(List<CueScene> scenes) => [
      for (final scene in scenes)
        for (final cue in scene.cues) cue.name,
    ];

    test('goes by scenes and counts each kind on its own', () {
      final all = cueSheet(played);
      expect(all.map((s) => s.id), ['s1', 's2', 's3']);
      expect(names(all), [
        'Licht 1',
        'Ton 1',
        'Technik 1',
        'Ton 2',
        'Licht 2',
        'Requisite 1',
      ]);
      expect(all.last.setting, 'Landstraße, später Abend');
      final sound = cueSheet(played, kinds: {BlockKind.audio});
      expect(names(sound), ['Ton 1', 'Ton 2']);
      final signal = sound.first.cues.single.after!;
      expect((signal.speaker, signal.words), ('PAUL', 'Dann fahre ich mit.'));
    });

    test('names both speakers, and what somebody only does', () {
      final after = cueSheet(played)[1].cues.last.after!;
      expect((after.speaker, after.words), ('MARTA & PAUL', 'Anhalten!'));
      expect(cueWords('(nickt)'), '(nickt)');
    });
  });

  group('the notes', () {
    SourceNote note(
      String id,
      NoteTarget on,
      String target, {
      bool done = false,
    }) => SourceNote(id: id, on: on, target: target, text: id, done: done);
    final source = readPlay(
      busPlay,
      notes: [
        note('role', NoteTarget.role, 'WIRT'),
        note('line3', NoteTarget.block, 'b22'),
        note('lost', NoteTarget.block, 'gone'),
        note('line1', NoteTarget.block, 'b4'),
        note('scene1', NoteTarget.scene, 's1'),
        note('done', NoteTarget.scene, 's1', done: true),
      ],
    );

    test('stand in the order of the play, lost ones last', () {
      final groups = arrangeNotes(source);
      expect(
        [
          for (final g in groups)
            (g.title, g.notes.map((n) => n.note.id).toList()),
        ].toString(),
        [
          ('Szene 1 · Der Aushang', ['scene1', 'line1']),
          ('Szene 3 · An der Haltestelle', ['line3']),
          ('Figuren', ['role']),
          ('Ohne Stelle', ['lost']),
        ].toString(),
      );
      expect(groups.last.lost, isTrue);
      expect(arrangeNotes(source, done: true).single.notes, hasLength(1));
    });
  });

  test('a memo only works again after a change it reads', () {
    var made = 0;
    final memo = SourceMemo((source) => made++);
    final editor = MemoryScriptEditor(play);
    memo.of(editor.source);
    memo.of(editor.source);
    editor.addNote(on: NoteTarget.scene, target: 's1', text: 'Neu');
    memo.of(editor.source);
    expect(made, 1);
    editor.updateBlock('b3', text: 'Anders');
    memo.of(editor.source);
    expect(made, 2);
  });

  test('a long play is worked out quickly', () {
    final long = longPlay(2000).played;
    final watch = Stopwatch()..start();
    ScenePlan.of(long);
    charactersOf(long);
    checkCasting(long, cast({'PAUL': 'Kim', 'WIRT': 'Kim'}));
    readSteps(long);
    roleParts(long);
    cueSheet(long);
    // Far from what it takes, but enough to notice a quadratic loop.
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });
}
