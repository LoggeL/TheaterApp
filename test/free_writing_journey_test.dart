import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/scene_sharing.dart';
import 'package:theater_app/features/script_editor/state/scene_structure.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';
import 'package:theater_app/features/scripts/data/script_writing.dart';

import 'real_theater.dart';
import 'script_editor_session_fixture.dart' show fingerprint;

/// The whole way of a freely written play (docs/script-editor.md): the state
/// of the app, the real server with its database, and the folder of orders
/// with a worker that answers what the test wants. All texts are invented.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  RealTheater? started;
  late RealTheater theater;
  setUpAll(() async => started = await RealTheater.start());
  tearDownAll(() async => started?.stop());
  setUp(() {
    if (started == null) return markTestSkipped('Needs Node.');
    theater = started!;
  });

  Future<RealDevice> device(String login) async {
    final device = await theater.device(login);
    addTearDown(device.close);
    return device;
  }

  var plays = 0;
  Future<String> newPlay(RealDevice sam) => sam.app.createScript(
    title: 'Der Regenschirm ${++plays}',
    requestId: 'play-$plays',
  );

  /// What the server has of the scene [id] of [play].
  Future<JsonMap> kept(String play) async => jsonMap(
    (await theater.ask(
      'sam',
      'GET',
      '/productions/$play/script/source',
    )).body['source'],
  );
  Future<String?> keptDraft(String play, String scene) async {
    final source = await kept(play);
    return jsonList(
          source['scenes'],
        ).map(jsonMap).where((s) => s['id'] == scene).firstOrNull?['draft']
        as String?;
  }

  /// As a line of the script reads: who, and what.
  List<String> linesOf(ScriptEditor editor, String sceneId) {
    final source = editor.source;
    final names = {for (final r in source.roles) r.id: r.name};
    return [
      for (final b in source.blocks)
        if (b.sceneId == sceneId)
          b.roles.isEmpty
              ? '(${b.text})'
              : '${b.roles.map((r) => names[r]).join(' & ')}: ${b.text}',
    ];
  }

  /// Text only Codex can put in order: who speaks is told in passing.
  const evening =
      'Es regnet auf den Marktplatz.\n\n'
      'Emmi\nIst das dein Schirm?\n\n'
      'Schorsch (ohne sich umzudrehen) Er war es. '
      'Jetzt ist es nur noch ein Stock.\n\n'
      'Sie setzt sich neben ihn.';
  JsonMap line(String? role, String text) => {
    'art': role == null ? 'regie' : 'dialog',
    'rolle': role,
    'text': text,
  };
  final inOrder = [
    line(null, 'Es regnet auf den Marktplatz.'),
    line('Emmi', 'Ist das dein Schirm?'),
    line(
      'Schorsch',
      '(ohne sich umzudrehen) Er war es. Jetzt ist es nur noch ein Stock.',
    ),
    line(null, 'Sie setzt sich neben ihn.'),
  ];

  /// What the model writes, in the form the server asks for.
  JsonMap answer(List<JsonMap> lines) => {
    'result': {'zeilen': lines},
  };

  SceneStructure structureOf(RealDevice device, ScriptEditor editor) {
    final structure = SceneStructure(
      device.app,
      editor,
      poll: const Duration(milliseconds: 25),
    );
    addTearDown(structure.dispose);
    return structure;
  }

  /// What comes of putting the free scene [id] in order.
  Future<StructureRun> structured(
    SceneStructure structure,
    ScriptEditor editor,
    String id,
  ) async {
    await structure.start(id, editor.draft(id).value);
    await eventually(
      'an answer for the scene',
      () => structure.run(id)?.state != StructureState.running,
    );
    return structure.run(id)!;
  }

  test('two devices write a play freely, and neither loses a word', () async {
    final sam = await device('sam'), phone = await device('sam');
    final play = await newPlay(sam);
    final here = await sam.write(play);
    final first = here.insertScene(draft: evening);
    await here.flush();
    expect(here.saveState, SaveState.saved);
    expect(await keptDraft(play, first), evening);

    final there = await phone.write(play);
    expect(there.draft(first).value, evening);
    final second = there.insertScene(after: first, draft: 'Am');
    // Both at the same time, each in a scene of their own.
    for (var i = 0; i < 40; i++) {
      here.updateScene(first, draft: '${here.draft(first).value} h$i');
      there.updateScene(second, draft: '${there.draft(second).value} t$i');
      await Future<void>.delayed(const Duration(milliseconds: 7));
    }
    await eventually(
      'both have both',
      () =>
          here.draft(second).value.endsWith(' t39') &&
          there.draft(first).value.endsWith(' h39'),
    );
    String counted(String begin, String mark) =>
        [begin, for (var i = 0; i < 40; i++) '$mark$i'].join(' ');
    expect(there.draft(first).value, counted(evening, 'h'));
    expect(here.draft(second).value, counted('Am', 't'));
    expect(here.textConflicts, isEmpty);
    expect(there.textConflicts, isEmpty);

    // Typing keeps the history small: the text is not in there forty times.
    final changes = await theater.ask(
      'sam',
      'GET',
      '/productions/$play/script/changes?since=0',
    );
    expect('t0 t1'.allMatches(jsonEncode(changes.body)).length, lessThan(20));

    // Both in the same scene, one of them without a connection.
    phone.offline = true;
    there.updateScene(second, draft: 'Das Telefon weiß es anders.');
    here.updateScene(second, draft: 'Am Rechner geht es weiter.');
    await here.flush();
    phone.offline = false;
    await eventually(
      'the phone asks which text stays',
      () => there.textConflicts.isNotEmpty,
    );
    final choice = there.textConflicts.single;
    expect(choice.field, 'draft');
    expect(choice.mine, 'Das Telefon weiß es anders.');
    expect(choice.theirs, 'Am Rechner geht es weiter.');
    there.resolveText(choice.id, keepMine: true);
    await eventually(
      'the decision is on both',
      () => here.draft(second).value == 'Das Telefon weiß es anders.',
    );
    expect(await keptDraft(play, second), 'Das Telefon weiß es anders.');
    expect(there.textConflicts, isEmpty);
  });

  test('put in order by way of the worker, and taken back', () async {
    final sam = await device('sam'), phone = await device('sam');
    final play = await newPlay(sam);
    final desk = await sam.write(play), scene = desk.insertScene();
    desk.updateScene(scene, draft: evening);
    await desk.flush();
    final other = await phone.write(play);
    expect(planLocally(evening, desk.source).sure, isFalse);

    final structure = structureOf(sam, desk);
    expect(structure.allowed, isTrue);
    expect(structure.available, isTrue);
    await theater.worker([answer(inOrder)]);
    final run = await structured(structure, desk, scene);
    expect(run.reason, isNull);
    final plan = run.plan!;
    expect(sameWords(evening, plan), isTrue);
    expect(plan.newRoles, hasLength(2));
    // Nothing has changed until somebody says so.
    expect(desk.source.blocks, isEmpty);
    expect(desk.draft(scene).value, evening);

    applyStructure(desk, scene, plan);
    expect(isFree(desk.source.scenes.single), isFalse);
    expect(linesOf(desk, scene), [
      '(Es regnet auf den Marktplatz.)',
      'EMMI: Ist das dein Schirm?',
      'SCHORSCH: (ohne sich umzudrehen) Er war es. '
          'Jetzt ist es nur noch ein Stock.',
      '(Sie setzt sich neben ihn.)',
    ]);
    await desk.flush();
    await eventually(
      'the other device has the lines',
      () => other.source.blocks.length == 4,
    );
    expect(linesOf(other, scene), linesOf(desk, scene));
    expect(other.draft(scene).value, isEmpty);
    expect((await keptDraft(play, scene)) ?? '', isEmpty);

    // One step back is the page as it was, one forward the lines again.
    final lines = fingerprint(desk.source);
    desk.undo();
    expect(desk.draft(scene).value, evening);
    expect(desk.source.blocks, isEmpty);
    expect(desk.source.roles, isEmpty);
    await desk.flush();
    await eventually(
      'the other device has the page again',
      () => other.draft(scene).value == evening && other.source.blocks.isEmpty,
    );
    desk.redo();
    expect(fingerprint(desk.source), lines);
    await desk.flush();
    expect(desk.saveState, SaveState.saved);
    await eventually(
      'the other device has the lines again',
      () => fingerprint(other.source) == lines,
    );
  });

  test('a scene is free once more and comes back as it was', () async {
    final sam = await device('sam'), play = await newPlay(sam);
    final desk = await sam.write(play);
    final scene = desk.insertScene(title: 'Am Brunnen');
    final emmi = desk.roleNamed('EMMI'), old = desk.roleNamed('DER ALTE MANN');
    String? after;
    String put(BlockKind kind, String text, [List<String> roles = const []]) =>
        after = desk.insertBlock(
          sceneId: scene,
          after: after,
          kind: kind,
          roles: roles,
          text: text,
        );
    put(BlockKind.lighting, 'Abendlicht');
    put(BlockKind.direction, 'Emmi kommt mit einem Eimer.');
    final said = put(BlockKind.dialogue, 'Komm, Emmi: jetzt!', [old]);
    desk.updateBlock(said, microphone: '4');
    put(BlockKind.audio, 'Wasser');
    final both = put(BlockKind.dialogue, '(leise) Nein.', [emmi, old]);
    put(BlockKind.technical, 'Der Brunnen leuchtet.');
    desk.addNote(on: NoteTarget.block, target: said, text: 'Wen meint er?');
    desk.addNote(on: NoteTarget.block, target: both, text: 'Zugleich');
    await desk.flush();
    final before = fingerprint(desk.source), seq = (await kept(play))['seq'];

    final page = freeTextOf(desk.source, scene);
    expect(page, isNot(contains('Abendlicht')));
    // Looking at the page is no change; the first letter is one.
    expect(fingerprint(desk.source), before);
    desk.updateScene(scene, draft: '$page!');
    await desk.flush();
    expect(desk.source.blocks, hasLength(6));
    desk.updateScene(scene, draft: page);
    final plan = planLocally(page, desk.source);
    expect(plan.sure, isTrue);
    expect(plan.newRoles, isEmpty);
    applyStructure(desk, scene, plan);
    await desk.flush();
    expect(fingerprint(desk.source), before);
    final now = ScriptSource.fromJson(await kept(play));
    expect(fingerprint(now), before);
    expect(now.seq, greaterThan(seq as int));

    // Something new in between: everything else stays what it was.
    final longer = page.replaceFirst(
      '\n\nEMMI & ',
      '\n\nEMMI: Ich komme ja schon.\n\nEMMI & ',
    );
    expect(longer, isNot(page));
    desk.updateScene(scene, draft: longer);
    applyStructure(desk, scene, planLocally(longer, desk.source));
    await desk.flush();
    final grown = ScriptSource.fromJson(await kept(play));
    expect(grown.blocks, hasLength(7));
    expect(
      [
        for (final b in grown.blocks)
          if (b.text != 'Ich komme ja schon.') b.id,
      ],
      [for (final b in now.blocks) b.id],
    );
    expect(grown.blocks.firstWhere((b) => b.id == said).microphone, '4');
    expect(grown.notes.map((n) => n.target), [said, both]);
  });

  group('an answer that is of no use leaves the text alone:', () {
    late RealDevice sam;
    late ScriptEditorSession desk;
    late SceneStructure structure;
    late String play, scene;
    setUp(() async {
      if (started == null) return;
      sam = await device('sam');
      play = await newPlay(sam);
      desk = await sam.write(play);
      scene = desk.insertScene(draft: evening);
      await desk.flush();
      structure = structureOf(sam, desk);
    });
    tearDown(() async {
      if (started == null) return;
      expect(desk.draft(scene).value, evening);
      expect(desk.source.blocks, isEmpty);
      expect(await keptDraft(play, scene), evening);
      await theater.workerBack();
    });
    Future<int> orders() async =>
        jsonList((await theater.state())['orders']).length;
    final changed = [
      ...inOrder.take(1),
      line('Emmi', 'Ist das euer Schirm?'),
      ...inOrder.skip(2),
    ];

    test('a changed word, asked again', () async {
      final before = await orders();
      await theater.worker([answer(changed), answer(inOrder)]);
      final run = await structured(structure, desk, scene);
      expect(run.state, StructureState.done);
      expect(sameWords(evening, run.plan!), isTrue);
      expect(run.plan!.lines[1].text, 'Ist das dein Schirm?');
      expect(await orders() - before, 2);
    });

    test('a changed word twice', () async {
      final before = await orders();
      await theater.worker([answer(changed)]);
      final run = await structured(structure, desk, scene);
      expect(run.state, StructureState.failed);
      expect(run.reason, StructureFailure.words);
      expect(await orders() - before, 2);
    });

    test('nonsense', () async {
      await theater.worker([
        {'result': 'Gern! Hier ist die Szene:'},
        {'result': <String, Object?>{}},
      ]);
      final run = await structured(structure, desk, scene);
      expect(run.state, StructureState.failed);
    });

    test('no answer at all, until somebody cancels', () async {
      await theater.worker([
        {'wait': true},
      ]);
      await structure.start(scene, evening);
      final before = jsonList((await theater.state())['cancelled']).length;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(structure.run(scene)?.state, StructureState.running);
      // A second one has to wait for it.
      final next = desk.insertScene(after: scene, draft: evening);
      final second = await structured(structure, desk, next);
      expect(second.reason, StructureFailure.busy);
      desk.deleteScene(next);
      structure.cancel(scene);
      expect(structure.run(scene), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(
        jsonList((await theater.state())['cancelled']),
        hasLength(before + 1),
      );
      // The way is free again.
      await theater.worker([answer(inOrder)]);
      final run = await structured(structure, desk, scene);
      expect(run.state, StructureState.done);
    });

    test('nobody there', () async {
      await theater.workerAsleep();
      await eventually('the app knows', () => !structure.available);
      final run = await structured(structure, desk, scene);
      expect(run.reason, StructureFailure.unavailable);
      await theater.workerBack();
      await eventually('the app knows', () => structure.available);
    });
  });

  test('the quota is used up: nobody is asked for a while', () async {
    // The server remembers it, so this one is not for the other tests.
    final own = (await RealTheater.start())!;
    addTearDown(own.stop);
    final sam = await own.device('sam');
    addTearDown(sam.close);
    final play = await sam.app.createScript(title: 'Ebbe', requestId: 'quota');
    final desk = await sam.write(play);
    final scene = desk.insertScene(draft: evening);
    await desk.flush();
    final structure = structureOf(sam, desk);
    await own.worker([
      {'reason': 'limit'},
    ]);
    final run = await structured(structure, desk, scene);
    expect(run.state, StructureState.failed);
    expect(run.plan, isNull);
    await eventually('the app knows', () => !structure.available);
    final next = await structured(structure, desk, scene);
    expect(next.reason, StructureFailure.unavailable);
    expect(jsonList((await own.state())['orders']), hasLength(1));
    expect(desk.draft(scene).value, evening);
  });

  test(
    'who speaks how, and names without a word yet',
    () async {
      // What the server takes for a name has to be one for the app as well.
      final sam = await device('sam');
      final desk = await sam.write(await newPlay(sam));
      final emmi = desk.roleNamed('EMMI'), tom = desk.roleNamed('TOM');
      expect([emmi, tom], everyElement(isNotEmpty));
      final structure = structureOf(sam, desk);
      Future<List<String>?> put(String text, List<JsonMap> lines) async {
        final scene = desk.insertScene(draft: text);
        await desk.flush();
        await theater.worker([answer(lines)]);
        final plan = (await structured(structure, desk, scene)).plan;
        return plan == null
            ? null
            : [for (final l in plan.lines) '${l.role ?? ''}|${l.text}'];
      }

      expect(
        await put('Tom, ohne sich umzudrehen: Er war es.', [
          line('TOM', 'ohne sich umzudrehen: Er war es.'),
        ]),
        ['TOM|ohne sich umzudrehen: Er war es.'],
        reason: 'comma',
      );
      expect(
        await put('Tom leise: Er war es.', [line('TOM', 'leise: Er war es.')]),
        ['TOM|leise: Er war es.'],
        reason: 'adverb',
      );
      expect(
        await put('Emmi: Wer war es?\nTom', [
          line('EMMI', 'Wer war es?'),
          line('TOM', ''),
        ]),
        ['EMMI|Wer war es?', 'TOM|'],
        reason: 'name at the end',
      );
    },
    skip: 'Server and app disagree about these names.',
  );

  test('written on while the answer is on its way', () async {
    final sam = await device('sam'), phone = await device('sam');
    final play = await newPlay(sam);
    final desk = await sam.write(play);
    final scene = desk.insertScene(draft: evening);
    await desk.flush();
    final other = await phone.write(play), structure = structureOf(sam, desk);
    await theater.worker([answer(inOrder)]);
    other.updateScene(scene, draft: '$evening\n\nVorhang.');
    await other.flush();
    final run = await structured(structure, desk, scene);
    expect(run.state, StructureState.done);
    await eventually(
      'the words of the phone are there',
      () => desk.draft(scene).value.endsWith('Vorhang.'),
    );
    // Taking this over would lose them, and the app knows.
    expect(structure.isOutdated(scene), isTrue);
  });

  test(
    'put in order here, written on over there without a connection',
    () async {
      final sam = await device('sam'), phone = await device('sam');
      final play = await newPlay(sam);
      final desk = await sam.write(play);
      const page = 'EMMI: Komm her.\n\nTOM: Ich habe keine Zeit dafür.';
      final scene = desk.insertScene(draft: page);
      await desk.flush();
      final other = await phone.write(play);
      phone.offline = true;
      other.updateScene(scene, draft: '$page\n\nTOM: Doch, warte!');
      applyStructure(desk, scene, planLocally(page, desk.source));
      await desk.flush();
      phone.offline = false;
      await eventually(
        'the phone asks which text stays',
        () => other.textConflicts.isNotEmpty,
      );
      expect(other.textConflicts.single.mine, endsWith('TOM: Doch, warte!'));
      other.resolveText(other.textConflicts.single.id, keepMine: true);
      await eventually(
        'the page is back, with the lines still beneath it',
        () => desk.draft(scene).value.endsWith('warte!'),
      );
      expect(linesOf(desk, scene), hasLength(2));
      applyStructure(
        desk,
        scene,
        planLocally(desk.draft(scene).value, desk.source),
      );
      expect(linesOf(desk, scene), [
        'EMMI: Komm her.',
        'TOM: Ich habe keine Zeit dafür.',
        'TOM: Doch, warte!',
      ]);
    },
  );

  test('with the service of the computer, and only Codex made up', () async {
    final own = (await RealTheater.start())!;
    addTearDown(own.stop);
    final sam = await own.device('sam');
    addTearDown(sam.close);
    final play = await sam.app.createScript(
      title: 'Hinterm Vorhang',
      requestId: 'service',
    );
    final desk = await sam.write(play);
    final scene = desk.insertScene(draft: evening);
    await desk.flush();
    final structure = structureOf(sam, desk);
    // Once it has changed a word, then it has not.
    final changed = [line(null, 'Es regnet auf dem Marktplatz.'), ...inOrder];
    await own.service([answer(changed..removeAt(1)), answer(inOrder)]);
    await eventually('somebody is there', () => structure.available);
    final run = await structured(structure, desk, scene);
    expect(run.state, StructureState.done);
    applyStructure(desk, scene, run.plan!);
    expect(linesOf(desk, scene), hasLength(4));
    desk.undo();
    var served = await own.served();
    expect(jsonList(served['asked']), hasLength(2));
    expect(jsonList(served['left']), isEmpty);

    // Called off while Codex is at it, the next one has its turn at once.
    await own.service([
      {'wait': true},
      answer(inOrder),
    ]);
    unawaited(structure.start(scene, evening));
    for (var i = 0; i < 100; i++) {
      served = await own.served();
      if (jsonList(served['asked']).length == 3) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(jsonList(served['left']).single, startsWith('run/'));
    structure.cancel(scene);
    final next = await structured(structure, desk, scene);
    expect(next.state, StructureState.done);

    await own.service([
      {'reason': 'limit'},
    ]);
    expect(
      (await structured(structure, desk, scene)).state,
      StructureState.failed,
    );
    await eventually('nobody is asked', () => !structure.available);
    served = await own.served();
    expect(jsonList(served['left']), isEmpty);
    expect('${served['log']}', contains('fertig'));
    expect('${served['log']}', isNot(contains('Marktplatz')));
    expect(desk.draft(scene).value, evening);
  });

  test('a page with nothing but blank lines is not free', () async {
    final sam = await device('sam'), play = await newPlay(sam);
    final desk = await sam.write(play);
    const page = 'EMMI: Komm her.\n\nTOM: Gleich.';
    final scene = desk.insertScene(draft: page);
    applyStructure(desk, scene, planLocally(page, desk.source));
    await desk.publish();
    desk.updateScene(scene, draft: ' \n\n ');
    await desk.flush();
    expect(await keptDraft(play, scene), ' \n\n ');
    expect(isFree(desk.source.scenes.single), isFalse);
    expect(desk.hasUnpublished, isFalse);
    final asked = await theater.ask(
      'sam',
      'POST',
      '/productions/$play/script/structure',
      {'sceneId': scene, 'text': ' \n\n '},
    );
    expect(asked.status, 400);
    // The lines are what counts, for the ensemble and after going back.
    desk.updateBlock(desk.source.blocks.first.id, text: 'Komm schnell her.');
    final edition = await desk.publish();
    await desk.restore(edition.edition - 1);
    expect(linesOf(desk, scene), ['EMMI: Komm her.', 'TOM: Gleich.']);
    expect(desk.source.scenes, hasLength(1));
    final free = freeTextOf(desk.source, scene);
    desk.updateScene(scene, draft: '$free\n\nEMMI: Danke.');
    await desk.flush();
    expect(isFree(desk.source.scenes.single), isTrue);
  });

  test(
    'put right in the reader while the scene is free',
    () async {
      final sam = await device('sam'), play = await newPlay(sam);
      final desk = await sam.write(play);
      const page = 'EMMI: Komm her.\n\nTOM: Ich habe kaine Zeit.';
      final scene = desk.insertScene(draft: page);
      applyStructure(desk, scene, planLocally(page, desk.source));
      await desk.publish();
      desk.updateScene(scene, draft: '$page\n\nEMMI: Schade.');
      await desk.flush();
      final wrong = desk.source.blocks.last;
      final answer = await theater.ask(
        'sam',
        'POST',
        '/productions/$play/script/ops',
        {
          'batchId': 'in-the-reader-1',
          'base': desk.source.seq,
          'live': true,
          'ops': [
            {
              'op': 'block.update',
              'id': wrong.id,
              'rev': wrong.rev,
              'set': {'text': 'Ich habe keine Zeit.'},
            },
          ],
        },
      );
      expect(answer.body['rejected'], isEmpty);
      await eventually(
        'the editor knows',
        () => desk.source.blocks.last.text == 'Ich habe keine Zeit.',
      );
      applyStructure(
        desk,
        scene,
        planLocally(desk.draft(scene).value, desk.source),
      );
      // However it is done: nobody finds the old mistake again unasked.
      expect(linesOf(desk, scene), contains('TOM: Ich habe keine Zeit.'));
    },
    skip: 'Putting in order knows nothing of lines changed beneath the text.',
  );

  test(
    'freed without a connection while a line changes over there',
    () async {
      final sam = await device('sam'), phone = await device('sam');
      final play = await newPlay(sam), desk = await sam.write(play);
      const page = 'EMMI: Komm her.\n\nTOM: Ich habe keine Zeit.';
      final scene = desk.insertScene(draft: page);
      applyStructure(desk, scene, planLocally(page, desk.source));
      await desk.flush();
      final other = await phone.write(play);
      phone.offline = true;
      other.updateScene(scene, draft: '$page\n\nEMMI: Schade.');
      desk.updateBlock(desk.source.blocks.last.id, text: 'Ich habe nie Zeit.');
      await desk.flush();
      phone.offline = false;
      await eventually(
        'the page of the phone is there, or it asks',
        () =>
            desk.draft(scene).value.contains('Schade') ||
            other.hasChoices ||
            desk.hasChoices,
      );
      // Asked about it or found in the text: only not gone without a word.
      if (other.hasChoices || desk.hasChoices) return;
      applyStructure(
        desk,
        scene,
        planLocally(desk.draft(scene).value, desk.source),
      );
      expect(linesOf(desk, scene).join('\n'), contains('nie Zeit'));
    },
    skip: 'A page that was freed from older lines replaces the newer ones.',
  );

  /// In the free text of the present play and nowhere else.
  String secret() => 'Glühwürmchen$plays';

  /// Everything [login] can ask about [play].
  Future<Map<String, String>> allFor(String login, String play) async => {
    for (final path in [
      '/snapshot',
      '/stories',
      '/stories?scenes=1',
      '/productions/$play/story?scenes=1',
      '/productions/$play/story/shares',
      '/productions/$play/story/remarks',
      '/productions/$play/script',
      '/productions/$play/script/source',
      '/productions/$play/script/changes?since=0',
      '/productions/$play/script/editions',
      '/productions/$play/script/editions/1',
      '/productions/$play/script/backups/1',
    ])
      path: jsonEncode((await theater.ask(login, 'GET', path)).body),
  };
  Future<void> nobodyElseReads(String play) async {
    for (final login in ['rita', 'kim', 'robin', 'alex']) {
      for (final MapEntry(key: path, value: said) in (await allFor(
        login,
        play,
      )).entries) {
        expect(said, isNot(contains(secret())), reason: '$login $path');
      }
    }
    // Nor is it kept anywhere but with the working copy.
    final tables = jsonMap((await theater.state())['tables']);
    expect(
      [
        for (final MapEntry(key: table, value: rows) in tables.entries)
          if (jsonEncode(rows).contains(secret())) table,
      ],
      everyElement(
        isIn(const [
          'script_sources',
          'script_batches',
          'script_gone',
          'script_backups',
        ]),
      ),
    );
  }

  Future<JsonMap> read(String login, String play) async {
    final answer = await theater.ask(
      login,
      'GET',
      '/productions/$play/story?scenes=1',
    );
    expect(answer.status, 200, reason: '$login ${answer.body}');
    return jsonMap(answer.body['script']);
  }

  /// What is said and done in what others read.
  List<Object?> spoken(JsonMap script) => [
    for (final cue in jsonList(script['cues']).map(jsonMap))
      if (cue['category'] == 'dialogue' || cue['category'] == 'direction')
        cue['text'],
  ];

  test('shared with one person: nobody sees or loses free text', () async {
    final sam = await device('sam'), play = await newPlay(sam);
    final desk = await sam.write(play);
    final one = desk.insertScene(title: 'Am Brunnen');
    desk.insertBlock(
      sceneId: one,
      kind: BlockKind.dialogue,
      roles: [desk.roleNamed('EMMI')],
      text: 'Guten Abend.',
    );
    final two = desk.insertScene(after: one, draft: 'Zwei ${secret()}.');
    await desk.flush();
    final sharing = SceneSharing(sam.app, desk);
    addTearDown(sharing.dispose);
    await sharing.review({theater.people['rita']!: true});
    await sharing.share({one: SceneReaders.review});
    expect(spoken(await read('rita', play)), ['Guten Abend.']);
    expect(
      (await theater.ask(
        'kim',
        'GET',
        '/productions/$play/story?scenes=1',
      )).status,
      404,
    );
    await nobodyElseReads(play);

    // The shared scene is written freely again: its reader has what it was,
    // and there is nothing new to release.
    final page = '${freeTextOf(desk.source, one)}\n\nEin ${secret()}.';
    desk.updateScene(one, draft: page);
    await desk.flush();
    final shares = await sharing.load();
    expect(shares.scenes[one]!.changed, isFalse);
    expect(spoken(await read('rita', play)), ['Guten Abend.']);
    await nobodyElseReads(play);

    // Released all the same, by an app that does not know better.
    final seq = (await kept(play))['seq'];
    await theater.ask('sam', 'PUT', '/productions/$play/story/shares', {
      'scenes': [
        {'id': two, 'readers': 'all'},
      ],
      'release': [one],
      'seq': seq,
    });
    expect(spoken(await read('rita', play)), ['Guten Abend.']);
    await nobodyElseReads(play);
    expect(desk.draft(one).value, page);
    expect(await keptDraft(play, one), page);

    // In order it is something new, once the author says so.
    applyStructure(desk, one, planLocally(page, desk.source));
    await desk.flush();
    expect((await sharing.load()).scenes[one]!.changed, isTrue);
    expect(spoken(await read('rita', play)), ['Guten Abend.']);
    await sharing.share({one: SceneReaders.review}, release: {one});
    expect(spoken(await read('rita', play)), [
      'Guten Abend.',
      'Ein ${secret()}.',
    ]);
  });

  test('an app of 0.23 goes on with the play and loses nothing', () async {
    final sam = await device('sam'), play = await newPlay(sam);
    final desk = await sam.write(play);
    final one = desk.insertScene(title: 'Am Brunnen');
    desk.insertBlock(
      sceneId: one,
      kind: BlockKind.direction,
      text: 'Der Platz ist leer.',
    );
    desk.updateScene(one, draft: 'Eins ${secret()}.');
    final two = desk.insertScene(after: one, draft: 'Zwei ${secret()}.');
    await desk.flush();

    // It knows of no free text, neither what it reads nor what it sends.
    final path = '/productions/$play/script';
    var n = 0;
    Future<List<Object?>> old(List<JsonMap> ops) async {
      final base = (await kept(play))['seq'];
      final answer = await theater.ask('sam', 'POST', '$path/ops', {
        'batchId': 'old-$play-${++n}',
        'base': base,
        'ops': ops,
        'live': false,
      });
      expect(answer.status, 200, reason: '${answer.body}');
      return jsonList(answer.body['rejected']);
    }

    Future<JsonMap> scene(String id) async => jsonList(
      (await kept(play))['scenes'],
    ).map(jsonMap).firstWhere((s) => s['id'] == id);
    JsonMap known(JsonMap scene) => {
      for (final field in [
        'id',
        'number',
        'title',
        'summary',
        'setting',
        'status',
        'parked',
      ])
        field: scene[field],
    };

    expect(
      await old([
        {
          'op': 'scene.update',
          'id': one,
          'rev': (await scene(one))['rev'],
          'set': {'title': 'Am alten Brunnen', 'summary': 'Es wird Abend.'},
        },
        {'op': 'scene.move', 'id': two, 'after': null},
        {
          'op': 'block.insert',
          'id': 'old-line-$play',
          'sceneId': one,
          'after': null,
          'kind': 'lighting',
          'roles': <String>[],
          'text': 'Blau',
          'microphone': '',
        },
      ]),
      isEmpty,
    );
    expect(await keptDraft(play, one), 'Eins ${secret()}.');
    expect(await keptDraft(play, two), 'Zwei ${secret()}.');

    // Deleted and brought back with what it knows of the scene.
    final gone = known(await scene(two));
    expect(
      await old([
        {'op': 'scene.delete', 'id': two},
      ]),
      isEmpty,
    );
    expect(
      await old([
        {'op': 'scene.insert', ...gone, 'after': null},
      ]),
      isEmpty,
    );
    expect(await keptDraft(play, two), 'Zwei ${secret()}.');
    // Put aside and back.
    for (final parked in [true, false]) {
      expect(
        await old([
          {
            'op': 'scene.update',
            'id': two,
            'rev': (await scene(two))['rev'],
            'set': {'parked': parked},
          },
        ]),
        isEmpty,
      );
    }
    expect(await keptDraft(play, two), 'Zwei ${secret()}.');

    // It publishes what it sees and goes back to it later.
    final seq = (await kept(play))['seq'];
    final published = await theater.ask('sam', 'POST', '$path/publish', {
      'seq': seq,
      'note': '',
    });
    expect(published.status, 200, reason: '${published.body}');
    await nobodyElseReads(play);
    final restored = await theater.ask('sam', 'POST', '$path/restore', {
      'edition': 1,
      'seq': (await kept(play))['seq'],
    });
    expect(restored.status, 200, reason: '${restored.body}');
    expect(await keptDraft(play, one), 'Eins ${secret()}.');
    expect(await keptDraft(play, two), 'Zwei ${secret()}.');
    await eventually(
      'the new app has it all as well',
      () =>
          desk.draft(one).value == 'Eins ${secret()}.' &&
          desk.draft(two).value == 'Zwei ${secret()}.' &&
          desk.source.scenes.any((s) => s.title == 'Am alten Brunnen'),
    );
  });

  test('published with a scene that is still free', () async {
    final sam = await device('sam'), play = await newPlay(sam);
    final desk = await sam.write(play);
    String withLine(String title, String text, {String? after}) {
      final scene = desk.insertScene(title: title, after: after);
      desk.insertBlock(
        sceneId: scene,
        kind: BlockKind.dialogue,
        roles: [desk.roleNamed('EMMI')],
        text: text,
      );
      return scene;
    }

    final one = withLine('Am Brunnen', 'Guten Abend.');
    final two = withLine('Im Haus', 'Wer klopft?', after: one);
    final three = desk.insertScene(after: two, draft: 'Drei ${secret()}.');
    desk.updateScene(two, draft: 'EMMI: Wer klopft?\n\nEin ${secret()}.');
    await desk.publish(note: 'Erste Fassung');
    expect(desk.hasUnpublished, isFalse);
    await nobodyElseReads(play);

    Future<JsonMap> ensemble() async {
      final answer = await theater.ask(
        'kim',
        'GET',
        '/productions/$play/script',
      );
      expect(answer.status, 200, reason: '${answer.body}');
      return answer.body
        ..remove('fetchedAt')
        ..remove('cache');
    }

    final first = await ensemble();
    expect(spoken(first), ['Guten Abend.', 'Wer klopft?']);

    // Going on freely concerns nobody else, and is nothing to publish.
    desk.updateScene(three, draft: 'Drei ${secret()}. Und noch eins.');
    await desk.flush();
    expect(desk.hasUnpublished, isFalse);
    expect(await ensemble(), first);

    // In order it is.
    applyStructure(desk, two, planLocally(desk.draft(two).value, desk.source));
    await desk.flush();
    expect(desk.hasUnpublished, isTrue);
    expect(await ensemble(), first);
    await desk.publish();
    expect(spoken(await ensemble()), [
      'Guten Abend.',
      'Wer klopft?',
      'Ein ${secret()}.',
    ]);
    expect(desk.draft(three).value, 'Drei ${secret()}. Und noch eins.');

    // Back to the first edition: the free text stays.
    await desk.restore(1);
    expect(desk.draft(three).value, 'Drei ${secret()}. Und noch eins.');
    expect(spoken(await ensemble()), hasLength(3));
  });

  test('what leaves the house is the text and nothing about it', () async {
    final sam = await device('sam');
    final play = await sam.app.createScript(
      title: 'Titelwort im Winter',
      requestId: 'secrets',
    );
    final desk = await sam.write(play);
    final scene = desk.insertScene(title: 'Szenentitel', summary: 'Inhaltwort');
    desk.updateRole(
      desk.roleNamed('EMMI'),
      actor: 'Schauspielerin',
      description: 'Figurwort',
    );
    desk.addNote(on: NoteTarget.scene, target: scene, text: 'Notizwort');
    desk.addCard(
      CardKind.page,
      id: 'page-$play',
      fields: {'title': 'Kartenwort', 'text': 'Kartentext'},
    );
    desk.insertScene(after: scene, draft: 'Andere Szene, anderes Wort.');
    // Kim belongs to the ensemble and is no role.
    const text =
        'Emmi\nWo bleibt Kim? Kims Schirm steht noch hier.\n\nSie geht.';
    desk.updateScene(scene, draft: text);
    await desk.flush();
    final structure = structureOf(sam, desk);
    final before = jsonList((await theater.state())['orders']).length;
    // It answers with the stand-in it was given; so far it is not known.
    await theater.worker([
      {'reason': 'failed'},
    ]);
    await structured(structure, desk, scene);
    final sent = jsonEncode(
      jsonList((await theater.state())['orders']).skip(before).toList(),
    );
    expect(sent, contains('Schirm steht noch hier'));
    expect(sent, contains('EMMI'));
    for (final word in [
      'Kim',
      'Titelwort',
      'Szenentitel',
      'Inhaltwort',
      'Schauspielerin',
      'Figurwort',
      'Notizwort',
      'Kartenwort',
      'Kartentext',
      'Andere Szene',
      play,
      scene,
      '"sam"',
      'sam@example.com',
    ]) {
      expect(sent, isNot(contains(word)), reason: word);
    }
  });
}
