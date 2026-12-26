import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';
import 'package:theater_app/features/scripts/data/script_writing.dart';

import 'real_theater.dart';
import 'script_editor_session_fixture.dart' show fingerprint;

/// Two devices and an old app write in one play by chance, with and without a
/// connection, against the real server. Every word is there only once, and at
/// the end each of them has to be on the server or in a question to the
/// author: nothing goes without a word. All texts are invented.
///
/// Real time and a real process: not on the build server, where a slow moment
/// must not stop a release.
///
/// For a thorough look, or for what happened with one seed:
/// `--dart-define=courses=100 --dart-define=from=44 --dart-define=steps=type,line,free,net`
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const courses = int.fromEnvironment('courses', defaultValue: 8);
  const from = int.fromEnvironment('from');

  test(
    'whatever two devices do, no word goes without a question',
    () async {
      final theater = await RealTheater.start();
      if (theater == null) return markTestSkipped('Needs Node.');
      addTearDown(theater.stop);
      final thrown = <String>[], report = FlutterError.onError;
      FlutterError.onError = (error) => thrown.add('$error');
      addTearDown(() => FlutterError.onError = report);
      for (var seed = from; seed < from + courses; seed++) {
        final course = _Course(theater, seed);
        final lost = await course.run();
        expect(lost, isEmpty, reason: 'seed $seed\n${course.steps.join('\n')}');
        expect(
          thrown,
          isEmpty,
          reason: 'seed $seed\n${course.steps.join('\n')}',
        );
      }
    },
    timeout: const Timeout(Duration(minutes: 9)),
    skip: Platform.environment['CI'] == 'true' ? 'Only on a desk.' : false,
  );
}

const _all =
    'type,type,type,line,line,line,structure,structure,free,free,insert,park,'
    'delete,split,join,merge,undo,move,aside,publish,net,net';

class _Course {
  _Course(this.theater, this.seed) : chance = Random(seed);

  final RealTheater theater;
  final int seed;
  final Random chance;

  /// What happened, for whoever has to find out why.
  final steps = <String>[];
  final _said = <String>{};
  final _offline = <String>{};
  late final String play;
  var _words = 0;

  T _pick<T>(List<T> of) => of[chance.nextInt(of.length)];
  Future<void> _pause(int atMost) =>
      Future<void>.delayed(Duration(milliseconds: chance.nextInt(atMost)));

  /// A word nobody has said yet.
  String _word() {
    final word = 'q${seed}z${_words++}z';
    _said.add(word);
    return word;
  }

  Future<JsonMap> _server() async => jsonMap(
    (await theater.ask(
      'sam',
      'GET',
      '/productions/$play/script/source',
    )).body['source'],
  );

  Future<List<String>> run() async {
    final phone = await theater.device('sam');
    final desk = await theater.device('sam');
    try {
      play = await phone.app.createScript(
        title: 'Der Regenschirm $seed',
        requestId: 'course-$seed',
      );
      final first = await phone.write(play);
      for (var i = 0; i < 3; i++) {
        final scene = first.insertScene(
          after: first.source.scenes.lastOrNull?.id,
          title: 'S$i',
        );
        final text =
            'EMMI: ${_word()} ist da.\n\nTOM: Nein, ${_word()} nicht.\n\n'
            '(${_word()} fällt um.)';
        first.updateScene(scene, draft: text);
        if (i > 0) {
          applyStructure(first, scene, planLocally(text, first.source));
        }
      }
      await first.flush();
      final devices = [
        ('phone', phone, first),
        ('desk', desk, await desk.write(play)),
      ];
      const chosen = String.fromEnvironment('steps', defaultValue: _all);
      for (var i = 0; i < 12; i++) {
        final (name, device, editor) = _pick(devices);
        final did = await _step(_pick(chosen.split(',')), name, device, editor);
        if (did != null) steps.add('  $name: $did');
        await _pause(90);
      }
      phone.offline = desk.offline = false;
      return await _lost([for (final (_, _, editor) in devices) editor]);
    } finally {
      await phone.close();
      await desk.close();
    }
  }

  /// Does [step] in a scene by chance, and says what it was; null if it does
  /// not go there.
  Future<String?> _step(
    String step,
    String name,
    RealDevice device,
    ScriptEditorSession editor,
  ) async {
    if (step == 'net') {
      final back = _offline.remove(name);
      if (!back) _offline.add(name);
      device.offline = !back;
      return back ? 'is back' : 'loses the net';
    }
    if (step == 'undo') {
      final before = fingerprint(editor.source);
      editor.undo();
      // With nothing left to take back, redo would do something older again.
      if (fingerprint(editor.source) == before) return null;
      editor.redo();
      return 'undo and redo';
    }
    if (step == 'publish') {
      if (_offline.isNotEmpty) return null;
      try {
        await editor.publish();
        return 'publishes';
      } catch (_) {
        return 'cannot publish';
      }
    }
    if (step == 'merge') {
      final roles = editor.source.roles;
      if (roles.length < 2) return null;
      editor.mergeRoles(from: roles.last.id, into: roles.first.id);
      return 'merges ${roles.last.name} into ${roles.first.name}';
    }
    final scenes = editor.source.scenes.toList();
    if (scenes.isEmpty) return null;
    final scene = _pick(scenes), id = scene.id, free = scene.isFree;
    final what = '${scene.title}${free ? ' (free)' : ''}';
    final lines = [
      for (final line in editor.source.blocks)
        if (line.sceneId == id) line,
    ];
    final paragraphs = scene.draft.split('\n\n');
    final behind = scene.parked ? null : id;
    switch (step) {
      case 'type' when free:
        final word = _word();
        paragraphs.insert(
          chance.nextInt(paragraphs.length + 1),
          _pick(['EMMI: $word kommt.', '($word steht.)', 'Und $word sitzt.']),
        );
        editor.updateScene(id, draft: paragraphs.join('\n\n'));
        return 'types $word in $what';
      case 'line' when free:
        return _oldApp(id, what);
      case 'line':
        final word = _word();
        if (lines.isEmpty || chance.nextInt(3) == 0) {
          editor.insertBlock(
            sceneId: id,
            after: lines.isEmpty ? null : _pick(lines).id,
            kind: BlockKind.direction,
            text: 'Neu $word.',
          );
          return 'adds the line $word to $what';
        }
        final line = _pick(lines);
        editor.updateBlock(line.id, text: '${line.text} $word');
        return 'writes $word behind "${line.text}" in $what';
      case 'structure' when free:
        final done = applyStructure(
          editor,
          id,
          planLocally(scene.draft, editor.source),
        );
        return 'puts $what in order: $done';
      case 'free' when !free:
        final word = _word(), text = freeTextOf(editor.source, id);
        editor.updateScene(id, draft: '$text\n\nEMMI: $word noch.');
        return 'frees $what and writes $word';
      case 'insert':
        final word = _word();
        editor.insertScene(
          after: behind,
          title: 'N$_words',
          draft: 'TOM: $word neu.',
        );
        return 'adds the scene N$_words with $word';
      case 'park':
        scene.parked ? editor.unparkScene(id) : editor.parkScene(id);
        return '${scene.parked ? 'takes back' : 'puts aside'} $what';
      case 'delete':
        editor.deleteScene(id);
        await _pause(200);
        if (editor.canUndo) editor.undo();
        return 'deletes $what and takes it back';
      case 'split' when free && paragraphs.length > 1:
        final at = 1 + chance.nextInt(paragraphs.length - 1);
        editor.together(() {
          editor.updateScene(id, draft: paragraphs.take(at).join('\n\n'));
          editor.insertScene(
            after: behind,
            title: '${scene.title}b',
            draft: paragraphs.skip(at).join('\n\n'),
          );
        });
        return 'splits $what';
      case 'split' when !free && lines.length > 1 && !scene.parked:
        final at = lines[1 + chance.nextInt(lines.length - 1)];
        editor.splitScene(at.id, title: '${scene.title}b');
        return 'splits $what at "${at.text}"';
      case 'join' when free && scene != scenes.first:
        final before = scenes[scenes.indexOf(scene) - 1];
        if (!before.isFree || before.parked != scene.parked) return null;
        editor.together(() {
          if (lines.isNotEmpty) {
            editor.moveBlocks(
              [for (final line in lines) line.id],
              sceneId: before.id,
              after: editor.source.blocks
                  .where((line) => line.sceneId == before.id)
                  .lastOrNull
                  ?.id,
            );
          }
          editor.updateScene(
            before.id,
            draft: '${before.draft}\n${scene.draft}',
          );
          editor.deleteScene(id);
        });
        return 'joins $what to ${before.title}';
      case 'move' when !free && lines.isNotEmpty:
        final to = _pick(scenes);
        if (to.id == id || to.isFree) return null;
        final line = _pick(lines);
        editor.moveBlocks([line.id], sceneId: to.id);
        return 'moves "${line.text}" from $what to ${to.title}';
      case 'aside' when !free && lines.isNotEmpty:
        final line = _pick(lines);
        editor.parkBlocks([line.id]);
        return 'puts "${line.text}" from $what aside';
    }
    return null;
  }

  /// An app of 0.23 changes a line. It does not know that the scene is free.
  Future<String?> _oldApp(String scene, String what) async {
    final source = await _server();
    final lines = [
      for (final line in jsonList(source['blocks']).map(jsonMap))
        if (line['sceneId'] == scene) line,
    ];
    if (!jsonList(source['scenes']).any((s) => jsonMap(s)['id'] == scene)) {
      return null;
    }
    final line = lines.isEmpty ? null : _pick(lines), word = _word();
    final answer = await theater.ask(
      'sam',
      'POST',
      '/productions/$play/script/ops',
      {
        'batchId': 'old-app-$seed-$word',
        'base': source['seq'],
        'ops': [
          line == null || chance.nextInt(3) == 0
              ? {
                  'op': 'block.insert',
                  'id': 'old-$seed-$word',
                  'sceneId': scene,
                  'after': line?['id'],
                  'kind': 'direction',
                  'text': 'Neu $word.',
                }
              : {
                  'op': 'block.update',
                  'id': line['id'],
                  'rev': line['rev'],
                  'set': {'text': '${line['text']} $word'},
                },
        ],
      },
    );
    final taken =
        answer.status == 200 && jsonList(answer.body['rejected']).isEmpty;
    // Then the old app says so itself.
    if (!taken) _said.remove(word);
    return 'the old app writes $word in $what: $taken';
  }

  /// The words that are neither on the server nor in a question, once all
  /// has arrived.
  Future<List<String>> _lost(List<ScriptEditorSession> editors) async {
    var server = await _server();
    for (var quiet = 0, i = 0; quiet < 5 && i < 60; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final next = await _server();
      final saved = editors.every((e) => e.saveState == SaveState.saved);
      quiet = saved && next['seq'] == server['seq'] ? quiet + 1 : 0;
      server = next;
    }
    final kept = [
      jsonEncode(server),
      for (final editor in editors) ...[
        for (final open in editor.textConflicts) ...[open.mine, open.theirs],
        for (final open in editor.conflicts) ...[
          open.mine.text,
          open.theirs?.text,
        ],
      ],
    ].join('\n');
    steps.add('  at the end: ${jsonEncode(server['scenes'])}');
    return [
      for (final word in _said)
        if (!kept.contains(word)) word,
    ];
  }
}
