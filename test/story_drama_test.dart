import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/figure_questions.dart';
import 'package:theater_app/features/script_editor/domain/story/story_book.dart';
import 'package:theater_app/features/script_editor/domain/story/story_checks.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/domain/story/story_progress.dart';
import 'package:theater_app/features/script_editor/domain/story/structures.dart';

import 'script_editor_session_fixture.dart'
    show Device, ScriptServer, SessionTester;
import 'script_editor_ui_memory.dart';
import 'story_fixture.dart';

/// An invented play of [scenes] scenes, `s0` and so on, called 1, 2, 3. The
/// roles of [cast] speak [lines] times in each of their scenes; everywhere
/// else a direction says something.
ScriptSource play(
  int scenes, {
  Map<String, Iterable<int>> cast = const {},
  int lines = 6,
  int words = 9,
  Set<int> unwritten = const {},
  SceneStatus status = SceneStatus.none,
  Map<int, String> summaries = const {},
}) => ScriptSource(
  productionId: 'stück',
  roles: [for (final name in cast.keys) SourceRole(id: name, name: name)],
  scenes: [
    for (var i = 0; i < scenes; i++)
      SourceScene(
        id: 's$i',
        number: '${i + 1}',
        title: 'Bild $i',
        summary: summaries[i] ?? '',
        status: unwritten.contains(i) ? SceneStatus.idea : status,
      ),
  ],
  blocks: [
    for (var i = 0; i < scenes; i++)
      if (!unwritten.contains(i)) ...[
        SourceBlock(
          id: 'd$i',
          sceneId: 's$i',
          kind: BlockKind.direction,
          text: 'Eine Tür geht auf.',
        ),
        for (final MapEntry(key: name, value: places) in cast.entries)
          if (places.contains(i))
            for (var n = 0; n < lines; n++)
              SourceBlock(
                id: '$name-$i-$n',
                sceneId: 's$i',
                kind: BlockKind.dialogue,
                roles: [name],
                text: 'Wort ' * words,
              ),
      ],
  ],
);

final Iterable<int> everywhere = List.generate(100, (i) => i);

void main() {
  group('structures', () {
    test('run from a beginning over one climax to an end', () {
      expect(
        [for (final s in storyStructures) s.id],
        ['three', 'five', 'hero', 'four'],
      );
      for (final structure in storyStructures) {
        final StoryStructure(:steps, :acts, :name) = structure;
        expect(steps.first.at, 0, reason: name);
        expect(steps.first.step, 'setup', reason: name);
        expect(steps.last.at, 1, reason: name);
        expect(steps.last.step, 'end', reason: name);
        expect(steps.where((s) => s.step == 'climax'), hasLength(1));
        expect({for (final s in steps) s.title}, hasLength(steps.length));
        final most = steps.reduce((a, b) => b.tension > a.tension ? b : a);
        expect(most.step, 'climax', reason: name);
        for (var i = 1; i < steps.length; i++) {
          expect(steps[i].at, greaterThan(steps[i - 1].at), reason: name);
        }
        expect(acts.first.at, 0);
        for (final text in [
          structure.about,
          for (final step in steps) step.hint,
          for (final act in acts) act.hint,
        ]) {
          expect(text, matches(RegExp(r'^[A-ZÄÖÜ].*[.?]$')), reason: text);
        }
        for (final step in steps) {
          expect(step.tension, inInclusiveRange(1, 5));
          expect(structure.tensionAt(step.at), step.tension);
        }
      }
    });

    test('are laid out over the play as one step of undo', () {
      final editor = MemoryEditor(play(12));
      final strand = applyStructure(editor, structureNamed('three')!);
      final book = editor.story;
      expect(book.concept!['structure'], 'three');
      expect(structureOf(book)!.name, 'Dreiakter');
      expect(book.strands.single.id, strand);
      expect(book.strands.single['weight'], 'main');
      final beats = book.beatsOf(strand), steps = structureOf(book)!.steps;
      expect(
        [for (final b in beats) b.title],
        [for (final s in steps) s.title],
      );
      expect(
        [for (final b in beats) b['step']],
        [for (final s in steps) s.step],
      );
      // Only the ends are certain.
      expect(
        [for (final b in beats) b.scene],
        ['s0', for (var i = 0; i < steps.length - 2; i++) '', 's11'],
      );
      expect([for (final act in book.acts) act.scene], ['s0', 's3', 's9']);
      editor.undo();
      expect(editor.source.cards, isEmpty);
      expect(editor.canUndo, isFalse);
      editor.redo();
      expect(editor.story.beats, hasLength(steps.length));
    });

    test('add nothing twice, whatever became of their steps', () {
      final editor = MemoryEditor(play(12)), hero = structureNamed('hero')!;
      final strand = applyStructure(editor, hero);
      final changes = editor.changes;
      expect(applyStructure(editor, hero), strand);
      expect(editor.changes, changes);

      final other = editor.addStrand(title: 'Der Nachbar');
      final beats = editor.story.beatsOf(strand);
      editor
        ..updateCard(beats[1].id, {'title': 'Ein Brief', 'text': 'Aus Rom'})
        ..placeBeat(beats[3].id, strand: other, scene: 's4')
        ..updateCard(strand, {'weight': '', 'title': 'Lena'})
        ..deleteCard(beats[5].id);
      expect(applyStructure(editor, hero), strand);
      final now = editor.story;
      expect(now.strands, hasLength(2));
      expect(now.acts, hasLength(3));
      expect(now.beats, hasLength(hero.steps.length));
      expect(now.card(beats[1].id)!.title, 'Ein Brief');
      expect(now.card(beats[1].id)!.text, 'Aus Rom');
      expect(now.beatsOf(other).single.scene, 's4');
      // The one that was missing is back where it belongs.
      expect(
        [for (final b in now.beatsOf(strand)) b.id],
        [
          for (final (i, b) in beats.indexed)
            if (i != 3) b.id,
        ],
      );
    });

    test('leave alone what the author has', () {
      final editor = storyEditor();
      final before = {for (final c in editor.source.cards) c.id: c};
      final strand = applyStructure(editor, structureNamed('four')!);
      expect(strand, 'bus', reason: 'the main strand');
      final book = editor.story;
      for (final MapEntry(:key, :value) in before.entries) {
        if (key == conceptId) continue;
        expect(book.card(key)!.sameAs(value), isTrue, reason: key);
      }
      expect(book.concept!['logline'], isNotEmpty);
      expect(book.acts, hasLength(2));
      expect(
        [for (final b in book.beatsOf('bus').take(3)) b.id],
        ['aushang', 'panne', 'finale'],
      );
      applyStructure(editor, structureNamed('four')!, strand: 'paar');
      expect(editor.story.beatsOf('paar'), hasLength(2 + 7));
      expect(editor.story.beatsOf('bus'), hasLength(3 + 7));
    });

    test('take a step with the same title as their own', () {
      final editor = MemoryEditor(play(3));
      final strand = editor.addStrand(title: 'Die Wette');
      editor
        ..addBeat(strand: strand, title: 'Vorher')
        ..addBeat(strand: strand, title: 'kein zurück', text: 'Sie wettet.');
      applyStructure(editor, structureNamed('three')!, strand: strand);
      final titles = [for (final b in editor.story.beatsOf(strand)) b.title];
      expect(titles, [
        'Vorher',
        'So war es immer',
        'Etwas kommt dazwischen',
        'kein zurück',
        'Es scheint zu gelingen',
        ...structureNamed('three')!.steps.skip(4).map((s) => s.title),
      ]);
    });

    test('get their acts once there are scenes for them', () {
      final editor = MemoryEditor(play(3)), five = structureNamed('five')!;
      final strand = applyStructure(editor, five);
      expect(editor.story.acts, isEmpty);
      expect(editor.story.beatsOf(strand).last.scene, '');
      var last = 's2';
      for (var i = 0; i < 7; i++) {
        last = editor.insertScene(after: last);
      }
      applyStructure(editor, five);
      expect(
        [
          for (final act in editor.story.acts)
            editor.story.sceneIndex(act.scene),
        ],
        [0, 2, 4, 6, 8],
      );
      expect(editor.story.beats, hasLength(five.steps.length));
      final empty = MemoryEditor(emptySource());
      applyStructure(empty, five);
      expect(empty.story.beats, hasLength(five.steps.length));
      expect(empty.story.acts, isEmpty);
    });

    test('say how tense every scene would be', () {
      final book = StoryBook.of(play(20));
      expect(expectedTension(book), isEmpty);
      for (final structure in storyStructures) {
        final curve = expectedTension(book, structure);
        expect(curve.keys, [for (final s in book.scenes) s.id]);
        expect(curve.values, everyElement(inInclusiveRange(1, 5)));
        final top = curve.entries.reduce((a, b) => b.value > a.value ? b : a);
        expect(
          book.sceneIndex(top.key) / 20,
          closeTo(structure.climaxAt, .06),
          reason: structure.name,
        );
        // Few scenes still have the climax.
        final short = expectedTension(StoryBook.of(play(4)), structure);
        expect(
          short.values,
          contains(
            structure.steps.firstWhere((s) => s.step == 'climax').tension,
          ),
        );
        expect(expectedTension(StoryBook.of(play(1)), structure), hasLength(1));
      }
      expect(
        expectedTension(StoryBook.of(emptySource()), storyStructures.first),
        isEmpty,
      );
    });

    testWidgets('are saved, and seen by the next one who writes', (
      tester,
    ) async {
      final server = ScriptServer(play(12)), four = structureNamed('four')!;
      final ada = await tester.open(Device(server, 'Ada'));
      final strand = applyStructure(ada, four);
      await tester.pass(3);
      expect(ada.saveState, SaveState.saved);
      final leo = await tester.open(Device(server, 'Leo'));
      expect(leo.story.beatsOf(strand), hasLength(four.steps.length));
      expect(leo.story.acts, hasLength(4));
      // He finds nothing to add.
      final seq = server.model.seq;
      expect(applyStructure(leo, four), strand);
      await tester.pass(3);
      expect(server.model.seq, seq);
      expect(leo.canUndo, isFalse);
      ada.undo();
      await tester.pass(3);
      expect(server.model.source.cards, isEmpty);
      expect(ada.canUndo, isFalse);
      await tester.close(leo);
      await tester.close(ada);
    });

    test('follow the acts of the author', () {
      final editor = MemoryEditor(play(20));
      editor.writeConcept({'structure': 'three'});
      final even = expectedTension(editor.story);
      expect(even['s4']!, greaterThan(2));
      // A long beginning: the first act takes half of the play.
      for (final scene in ['s0', 's10', 's16']) {
        editor.addAct(scene: scene);
      }
      final own = expectedTension(editor.story);
      expect(own['s3']!, lessThan(even['s3']!));
      expect(own['s9'], own['s10']);
      expect(own['s18'], 5);
      // Another number of acts says nothing about where they belong.
      editor.addAct(scene: 's18');
      expect(expectedTension(editor.story), even);
    });
  });

  group('hints', () {
    List<StoryHint> hints(MemoryEditor editor) => checkStory(editor.story);
    StoryHint? hint(MemoryEditor editor, StoryHintKind kind) =>
        hints(editor).where((h) => h.kind == kind).firstOrNull;

    test('stay away from a play that has just been begun', () {
      expect(checkStory(StoryBook.of(emptySource())), isEmpty);
      expect(hints(MemoryEditor(lakeSource())), isEmpty);
      final editor = MemoryEditor(
        play(
          5,
          cast: {
            'ANNA': [0],
            'BENNO': everywhere,
          },
        ),
      );
      final strand = editor.addStrand(title: 'Der Brief');
      editor
        ..updateCard(strand, {'question': 'Kommt er an?'})
        ..writeFigure('role:ANNA', {'weight': 'main'})
        ..addPage(state: 'question', title: 'Wer schreibt?');
      expect(hints(editor), isEmpty);
      // A sound play with nothing planned beside it.
      expect(
        hints(MemoryEditor(play(20, cast: {'ANNA': everywhere}))),
        isEmpty,
      );
    });

    test('lead to their place, once each, in their order', () {
      final editor = storyEditor(), found = hints(editor);
      expect(found.map((h) => (h.kind, h.text, h.ref)), [
        (
          StoryHintKind.strandWithoutEnd,
          '„Kommt der Bus noch?“ hat noch keine Auflösung.',
          'card:bus',
        ),
      ]);
      for (final hint in found) {
        expect(editor.story.place(hint.ref), isNotNull);
      }
    });

    test('a strand without an end', () {
      final editor = MemoryEditor(play(12));
      final brief = editor.addStrand(title: 'Der Brief');
      final beats = [
        for (final scene in ['s0', 's3', 's6'])
          editor.addBeat(strand: brief, scene: scene, title: 'In $scene'),
      ];
      expect(hint(editor, StoryHintKind.strandWithoutEnd), isNull);
      editor.updateCard(beats.first, {'step': 'setup'});
      expect(
        hint(editor, StoryHintKind.strandWithoutEnd)!.text,
        '„Der Brief“ hat noch keine Auflösung.',
      );
      final wette = editor.addStrand(title: 'Die Wette');
      for (final step in ['setup', 'turn', 'turn']) {
        editor.updateCard(editor.addBeat(strand: wette), {'step': step});
      }
      final both = hint(editor, StoryHintKind.strandWithoutEnd)!;
      expect(
        both.text,
        '„Der Brief“ und ein weiterer Strang haben noch keine Auflösung.',
      );
      expect(both.refs, ['card:$brief', 'card:$wette']);
      editor
        ..updateCard(brief, {'outcome': 'Er kommt nie an.'})
        ..updateCard(wette, {'weight': 'small'});
      expect(hint(editor, StoryHintKind.strandWithoutEnd), isNull);
    });

    test('a strand that rests too long', () {
      final editor = MemoryEditor(play(12));
      final strand = editor.addStrand(title: 'Der Brief');
      editor
        ..addBeat(strand: strand, scene: 's0')
        ..addBeat(strand: strand, scene: 's1')
        ..addBeat(strand: strand, scene: 's11');
      final gap = hint(editor, StoryHintKind.strandGap)!;
      expect(
        gap.text,
        'Zwischen Szene 2 und Szene 12 ist von „Der Brief“ nichts zu sehen.',
      );
      expect(gap.ref, 'card:$strand');
      // Something is meant to happen there, only the scene is not clear.
      final between = editor.addBeat(
        strand: strand,
        after: editor.story.beats[1].id,
      );
      expect(hint(editor, StoryHintKind.strandGap), isNull);
      editor.placeBeat(between, scene: 's6');
      expect(hint(editor, StoryHintKind.strandGap), isNull);
    });

    test('a question nobody follows', () {
      final editor = MemoryEditor(play(8));
      final strand = editor.addStrand(title: 'Der Brief');
      expect(hints(editor), isEmpty);
      editor.updateCard(strand, {'question': 'Kommt er an?'});
      expect(
        hint(editor, StoryHintKind.strandWithoutBeats)!.text,
        '„Der Brief“ stellt eine Frage, hat aber noch keinen Schritt.',
      );
    });

    test('leading characters who are not there', () {
      final cast = {'ANNA': everywhere, 'BENNO': <int>[]};
      final editor = MemoryEditor(play(9, cast: cast))
        ..writeFigure('role:BENNO', {'weight': 'main', 'want': 'Ruhe'});
      final missing = hint(editor, StoryHintKind.figureMissing)!;
      expect(
        missing.text,
        'BENNO ist eine Hauptfigur, kommt aber noch nicht vor.',
      );
      expect(missing.ref, 'role:BENNO');
      final idea = editor.addFigure('Der Fährmann', fields: {'weight': 'main'});
      expect(
        hint(editor, StoryHintKind.figureMissing)!.text,
        'BENNO und eine weitere Hauptfigur kommen noch nicht vor.',
      );
      // Seen without a word, or meant to come.
      editor
        ..updateBlock('d3', text: 'Benno geht wortlos vorbei.')
        ..updateScene('s8', summary: 'Der Fährmann holt sie ab.');
      expect(hint(editor, StoryHintKind.figureMissing), isNull);
      expect(editor.story.figure(idea), isNotNull);
      // With little written so far nobody is missed.
      expect(
        hint(
          MemoryEditor(play(9, cast: cast, unwritten: {5, 6, 7, 8}))
            ..writeFigure('role:BENNO', {'weight': 'main', 'want': 'Ruhe'}),
          StoryHintKind.figureMissing,
        ),
        isNotNull,
      );
      expect(
        hint(
          MemoryEditor(play(9, cast: cast, unwritten: {4, 5, 6, 7, 8}))
            ..writeFigure('role:BENNO', {'weight': 'main', 'want': 'Ruhe'}),
          StoryHintKind.figureMissing,
        ),
        isNull,
      );
    });

    test('characters who vanish or come late', () {
      final cast = {
        'ALLE': [0, 1],
        'ANNA': [0, 1, 2],
        'BENNO': everywhere,
        'CLARA': [5, 6, 7, 8, 9, 10, 11],
        'BOTE': [1],
      };
      final editor = MemoryEditor(play(12, cast: cast));
      final gone = hint(editor, StoryHintKind.figureVanishes)!;
      expect(gone.text, 'ANNA kommt nach Szene 3 nicht mehr vor.');
      expect(gone.refs, ['role:ANNA'], reason: 'the others may go');
      expect(hint(editor, StoryHintKind.figureLate), isNull);
      editor.writeFigure('role:CLARA', {'weight': 'main', 'want': 'Alles'});
      final late = hint(editor, StoryHintKind.figureLate)!;
      expect(
        late.text,
        'CLARA ist eine Hauptfigur und tritt erst in Szene 6 auf.',
      );
      expect(late.ref, 'role:CLARA');
      editor
        ..updateBlock('d0', text: 'CLARA steht am Fenster.')
        ..updateBlock('d9', text: 'ANNA kommt noch einmal zurück.');
      expect(hints(editor), isEmpty);
      // What is not written yet cannot be missed.
      expect(
        hints(
          MemoryEditor(
            play(12, cast: cast, unwritten: {for (var i = 5; i < 12; i++) i}),
          ),
        ),
        isEmpty,
      );
    });

    test('an early climax, measured by the structure', () {
      final editor = MemoryEditor(play(13));
      final strand = editor.addStrand(title: 'Der Brief');
      final climax = editor.addBeat(strand: strand, scene: 's5');
      editor.updateCard(climax, {'step': 'climax'});
      final early = hint(editor, StoryHintKind.climaxEarly)!;
      expect(
        early.text,
        'Nach dem Höhepunkt von „Der Brief“ in Szene 6 folgen noch 7 Szenen.',
      );
      expect(early.ref, 'card:$climax');
      editor.writeConcept({'structure': 'five'});
      expect(hint(editor, StoryHintKind.climaxEarly), isNull);
      editor
        ..writeConcept({'structure': ''})
        ..placeBeat(climax, scene: 's10');
      expect(hint(editor, StoryHintKind.climaxEarly), isNull);
    });

    test('the tension of the scenes', () {
      final editor = MemoryEditor(play(12));
      void rate(List<int> levels) {
        for (final (i, level) in levels.indexed) {
          editor.writeSceneSheet('s$i', {'level': '$level'});
        }
      }

      rate([1, 2, 5, 3, 2, 3, 2, 3, 2, 3, 2, 1]);
      final early = hint(editor, StoryHintKind.climaxEarly)!;
      expect(
        early.text,
        'Am spannendsten ist Szene 3, danach folgen noch 9 Szenen.',
      );
      expect(early.ref, 'scene:s2');
      rate([1, 2, 3, 3, 3, 3, 3, 4, 5, 3, 2, 1]);
      final same = hints(editor).single;
      expect(same.kind, StoryHintKind.sameTension);
      expect(same.text, 'Von Szene 3 bis Szene 7 bleibt die Spannung gleich.');
      expect(same.refs, [
        'scene:s2',
        'scene:s3',
        'scene:s4',
        'scene:s5',
        'scene:s6',
      ]);
      rate([1, 2, 3, 3, 3, 3, 2, 4, 5, 3, 2, 1]);
      expect(hints(editor), isEmpty);
    });

    test('what is left over when the play is nearly done', () {
      MemoryEditor nearly(SceneStatus status) {
        final editor = MemoryEditor(play(10, status: status));
        editor
          ..addBeat(title: 'Der Hund bellt')
          ..addPage(state: 'question', title: 'Wer füttert ihn?');
        return editor;
      }

      expect(hints(nearly(SceneStatus.draft)), isEmpty);
      final editor = nearly(SceneStatus.done);
      expect(
        [for (final h in hints(editor)) h.text],
        [
          'Der Schritt „Der Hund bellt“ hat noch keine Szene.',
          'Im Notizbuch ist noch eine Frage offen: „Wer füttert ihn?“.',
        ],
      );
      editor
        ..addBeat(title: 'Die Katze kommt')
        ..addBeat(title: 'Der Vogel fliegt')
        ..addPage(state: 'question', text: 'Wer zahlt?');
      expect(
        [for (final h in hints(editor)) h.text],
        [
          'Der Schritt „Der Hund bellt“ und zwei weitere haben noch keine '
              'Szene.',
          'Im Notizbuch sind noch zwei Fragen offen.',
        ],
      );
      for (final beat in editor.story.beats) {
        editor.updateCard(beat.id, {'done': true});
      }
      for (final page in editor.story.pages) {
        editor.updateCard(page.id, {'done': true});
      }
      expect(hints(editor), isEmpty);
    });

    test('longer than planned', () {
      // 130 words a minute: about ten minutes a scene.
      final editor = MemoryEditor(
        play(10, cast: {'ANNA': everywhere}, lines: 100, words: 12),
      )..writeConcept({'minutes': '90 Minuten'});
      final long = hints(editor).single;
      expect(long.kind, StoryHintKind.tooLong);
      expect(
        long.text,
        'Das Stück dauert inzwischen etwa 1 Std. 50 Min., geplant waren '
        '1 Std. 30 Min.',
      );
      expect(editor.story.place(long.ref), isNotNull);
      editor.writeConcept({'minutes': '100'});
      expect(hints(editor), isEmpty);
    });

    test('goals only where goals are written', () {
      final editor = MemoryEditor(
        play(8, cast: {'ANNA': everywhere, 'BENNO': everywhere}),
      )..writeFigure('role:ANNA', {'weight': 'main'});
      expect(
        hints(editor).single.text,
        'Was ANNA will, steht noch nicht im Bogen.',
      );
      editor.writeFigure('role:ANNA', {'need': 'Ruhe'});
      for (var i = 0; i < 3; i++) {
        editor.writeSceneSheet('s$i', {'goal': 'Anna will weg.'});
        expect(hints(editor), isEmpty);
      }
      for (var i = 3; i < 6; i++) {
        editor.writeSceneSheet('s$i', {'goal': 'Anna will weg.'});
      }
      final goal = hints(editor).single;
      expect(
        goal.text,
        'Für Szene 7 und eine weitere Szene steht noch kein Ziel fest.',
      );
      expect(goal.refs, ['scene:s6', 'scene:s7']);
    });
  });

  group('questions to a character', () {
    final fields = {for (final q in figureQuestions) q.field};

    test('belong to a field and are asked once', () {
      expect(figureQuestions.length, greaterThanOrEqualTo(30));
      expect({for (final q in figureQuestions) q.id}, hasLength(33));
      expect({for (final q in figureQuestions) q.text}, hasLength(33));
      expect(
        fields,
        'want need fear secret past voice look traits arc'.split(' ').toSet(),
      );
      for (final question in figureQuestions) {
        expect(question.text, endsWith('?'));
        expect(cardFields, contains(question.field));
      }
    });

    test('stay the same until answered or skipped', () {
      final editor = MemoryEditor(lakeSource());
      Figure anna() => editor.story.figure('role:ANNA')!;
      final first = questionFor(anna())!;
      expect(first.field, 'want');
      expect(questionFor(anna()), same(first));
      // Writing something else on the sheet does not change it.
      editor.writeFigure('role:ANNA', {'age': '30', 'text': 'Trotzig'});
      expect(questionFor(anna()), same(first));
      editor.writeFigure('role:ANNA', {'want': 'Weg'});
      expect(questionFor(anna())!.field, isNot('want'));
    });

    test('ask for every open field before asking twice', () {
      final figure = StoryBook.of(lakeSource()).figure('role:BENNO')!;
      final skip = <String>{}, asked = <FigureQuestion>[];
      for (
        var question = questionFor(figure);
        question != null;
        question = questionFor(figure, skip: skip)
      ) {
        asked.add(question);
        skip.add(question.id);
      }
      expect(asked, hasLength(figureQuestions.length));
      expect({for (final q in asked.take(fields.length)) q.field}, fields);
    });

    test('leave answered fields for the end', () {
      final editor = MemoryEditor(lakeSource())
        ..writeFigure('role:ANNA', {
          for (final field in fields)
            if (field != 'past') field: 'Steht schon da',
        });
      final anna = editor.story.figure('role:ANNA')!;
      final skip = <String>{};
      for (var i = 0; i < 3; i++) {
        final question = questionFor(anna, skip: skip)!;
        expect(question.field, 'past');
        skip.add(question.id);
      }
      expect(questionFor(anna, skip: skip)!.field, 'want');
    });

    test('begin with the voice of a small part', () {
      final editor = MemoryEditor(lakeSource())
        ..writeFigure('role:CLARA', {'weight': 'small'});
      expect(questionFor(editor.story.figure('role:CLARA')!)!.field, 'voice');
    });
  });

  group('progress', () {
    test('counts scenes, time, steps and people', () {
      final progress = StoryProgress.of(storyEditor().story);
      expect(progress.scenes.map((s) => s.name), [
        for (var i = 1; i <= 6; i++) 'Szene $i',
      ]);
      expect(progress.written, 4);
      expect(
        [for (final status in SceneStatus.values) progress.withStatus(status)],
        [1, 1, 2, 2],
      );
      expect(progress.planned, const Duration(minutes: 90));
      expect(progress.duration.inMinutes, inInclusiveRange(1, 5));
      expect(
        progress.scenes.fold(Duration.zero, (sum, s) => sum + s.duration),
        progress.duration,
      );
      expect((progress.beatsTold, progress.beatsOpen), (1, 4));
      expect(progress.looseBeats.single.id, 'finale');
      expect(progress.silent, isEmpty);
      expect([for (final f in progress.ideas) f.name], ['Der letzte Fahrgast']);
      expect([for (final p in progress.questions) p.id], ['frage']);
      expect(progress.tasks, isEmpty);
      expect(progress.isNearlyDone, isFalse);
      expect(progress.next.kind, NextKind.write);
      expect(progress.next.ref, 'scene:s5');
    });

    test('reads the planned time as people write it', () {
      for (final (text, minutes) in [
        ('90', 90),
        ('ca. 90 Minuten', 90),
        ('80–100 min', 100),
        ('80 bis 100', 100),
        ('1:30', 90),
        ('1,5 Stunden', 90),
        ('2 Std. 15 Min.', 135),
        ('1 h 20', 80),
        ('1–2 Stunden', 120),
        ('eine Stunde', null),
        ('', null),
        ('0', null),
        ('9' * 300, null),
        ('${'9' * 300} Stunden', null),
      ]) {
        expect(plannedTime(text)?.inMinutes, minutes, reason: text);
      }
    });

    test('suggests what fits the state of the play', () {
      final editor = MemoryEditor(emptySource());
      final seen = <NextKind>[];
      StoryNext next(NextKind kind) {
        final next = StoryProgress.of(editor.story).next;
        expect(next.kind, kind, reason: next.text);
        expect(next.text, matches(RegExp(r'^[A-ZÄÖÜ].*[.?]$')));
        if (next.ref case final ref?) {
          expect(editor.story.place(ref), isNotNull, reason: ref);
        }
        seen.add(kind);
        return next;
      }

      expect(next(NextKind.concept).ref, isNull);
      editor.writeConcept({'logline': 'Zwei warten auf den See.'});
      next(NextKind.figure);
      editor.addFigure('Anna');
      next(NextKind.strand);
      final strand = editor.addStrand(title: 'Das Eis');
      expect(next(NextKind.strand).ref, 'card:$strand');
      final beat = editor.addBeat(strand: strand, title: 'Es knackt');
      expect(
        next(NextKind.beat).text,
        'Mach aus „Es knackt“ deine erste Szene.',
      );
      final scene = editor.sceneFromBeat(beat);
      expect(
        next(NextKind.write).text,
        'Schreib die ersten Zeilen von Szene 1.',
      );
      final second = editor.insertScene(after: scene);
      editor.insertBlock(
        sceneId: scene,
        kind: BlockKind.direction,
        text: 'Stille.',
      );
      expect(next(NextKind.write).ref, 'scene:$second');
      editor.insertBlock(
        sceneId: second,
        kind: BlockKind.direction,
        text: 'Es taut.',
      );
      final loose = editor.addBeat(strand: strand, title: 'Der Sprung');
      expect(next(NextKind.beat).ref, 'card:$loose');
      editor
        ..placeBeat(loose, scene: second)
        ..writeConcept({'minutes': '20'});
      next(NextKind.scene);
      editor
        ..writeConcept({'minutes': ''})
        ..updateScene(scene, status: SceneStatus.done);
      expect(next(NextKind.write).ref, 'scene:$second');
      editor.updateScene(second, status: SceneStatus.done);
      final question = editor.addPage(title: 'Wie dick?', state: 'question');
      next(NextKind.question);
      editor
        ..updateCard(question, {'done': true})
        ..addPage(title: 'Eisrettung nachlesen', state: 'task');
      next(NextKind.task);
      editor.deleteCard(editor.story.pages.first.id);
      next(NextKind.read);
      editor.writeConcept({'logline': ''});
      next(NextKind.concept);
      expect(seen.toSet(), NextKind.values.toSet());
    });
  });

  test('a large play is looked at in one go', () {
    ScriptSource large(int scale) {
      final editor = MemoryEditor(
        play(
          60 * scale,
          cast: {
            for (var i = 0; i < 40; i++)
              'ROLLE $i': [for (var s = i % 8; s < 60 * scale; s += 8) s],
          },
          lines: 6,
        ),
      );
      editor.together(() {
        for (var i = 0; i < 40; i++) {
          editor.writeFigure('role:ROLLE $i', {'weight': 'main'});
        }
      });
      final cards = [
        ...editor.source.cards,
        for (var i = 0; i < 12 * scale; i++)
          StoryCard.of(
            CardKind.strand,
            id: 'strang$i',
            fields: {'title': 'Strang $i', 'order': 'i$i'},
          ),
        for (var i = 0; i < 300 * scale; i++)
          StoryCard.of(
            CardKind.beat,
            id: 'schritt$i',
            fields: {
              'strand': 'strang${i % (12 * scale)}',
              'scene': i % 5 == 0 ? '' : 's${i * 7 % (60 * scale)}',
              'step': i % 9 == 0 ? 'turn' : '',
              'order': 'a${'$i'.padLeft(5, '0')}1',
            },
          ),
      ];
      return ScriptSource.fromJson({
        ...editor.source.toJson(),
        'cards': [for (final card in cards) card.toJson()],
      });
    }

    int median(ScriptSource source) {
      final times = <int>[];
      for (var i = 0; i < 15; i++) {
        final watch = Stopwatch()..start();
        final book = StoryBook.of(source), progress = StoryProgress.of(book);
        checkStory(book, progress: progress);
        expect(progress.next.text, isNotEmpty);
        expectedTension(book, storyStructures.first);
        times.add(watch.elapsedMicroseconds);
      }
      return (times..sort())[7];
    }

    final source = large(1);
    expect(source.scenes, hasLength(60));
    expect(source.blocks.length, greaterThan(1800));
    expect(checkStory(StoryBook.of(source)), isNotEmpty);
    median(source); // Warm up.
    final once = median(source), fourfold = median(large(4));
    debugPrint('Ganzes Stück: $once µs, viermal so lang: $fourfold µs');
    expect(once, lessThan(300000));
    // Squares would take sixteen times as long.
    expect(fourfold, lessThan(once * 12 + 20000));
  });
}
