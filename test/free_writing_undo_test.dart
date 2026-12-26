import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';
import 'package:theater_app/features/scripts/data/script_writing.dart';

import 'real_theater.dart';
import 'script_editor_session_fixture.dart' show fingerprint;

/// One device takes something back while the other one writes in the same
/// scene. What the other one wrote, and what was there before, has to be on
/// the page in the end or in a question to the author. All texts are invented.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  RealTheater? started;
  setUpAll(() async => started = await RealTheater.start());
  tearDownAll(() async => started?.stop());

  const page = 'EMMI: Komm her zu mir.\n\nTOM: Nein.';
  Future<void> pass() =>
      Future<void>.delayed(const Duration(milliseconds: 150));

  var plays = 0;

  /// [act] gets the scene, which is free or in lines, on both devices. The
  /// other one writes "Regenschirm".
  void course(
    String what,
    Future<void> Function(_Side one, _Side other) act, {
    required bool free,
    List<String> said = const ['Regenschirm'],
    String? open,
  }) => test('${free ? 'a free page' : 'a scene in lines'}: $what', () async {
    final theater = started;
    if (theater == null) return markTestSkipped('Needs Node.');
    final sam = await theater.device('sam'),
        phone = await theater.device('sam');
    addTearDown(sam.close);
    addTearDown(phone.close);
    final play = await sam.app.createScript(
      title: 'Der Regenschirm ${++plays}',
      requestId: 'undo-$plays',
    );
    final desk = await sam.write(play);
    final scene = desk.insertScene(draft: page);
    desk.insertScene(after: scene, title: 'Danach');
    if (!free) applyStructure(desk, scene, planLocally(page, desk.source));
    await desk.flush();
    final one = _Side(sam, desk, scene);
    final other = _Side(phone, await phone.write(play), scene);

    await act(one, other);

    sam.offline = phone.offline = false;
    Future<JsonMap> server() async => jsonMap(
      (await theater.ask(
        'sam',
        'GET',
        '/productions/$play/script/source',
      )).body['source'],
    );
    var now = await server();
    // Until both have sent all they have and nothing has come for a while.
    for (var quiet = 0, i = 0; quiet < 5 && i < 60; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final next = await server();
      final saved = [
        one,
        other,
      ].every((side) => side.editor.saveState == SaveState.saved);
      quiet = saved && next['seq'] == now['seq'] ? quiet + 1 : 0;
      now = next;
    }
    // Beneath a free page a line is not there: the page is what counts.
    final seen = [
      for (final entry in jsonList(now['scenes']).map(jsonMap))
        if (textValue(entry['draft']).trim().isNotEmpty)
          textValue(entry['draft'])
        else
          for (final line in jsonList(now['blocks']).map(jsonMap))
            if (line['sceneId'] == entry['id']) textValue(line['text']),
      for (final side in [one, other]) ...side.asked,
    ].join('\n');
    for (final words in ['Komm her zu mir', 'Nein', ...said]) {
      expect(seen, contains(words), reason: jsonEncode(now));
    }
  }, skip: open);

  for (final free in [true, false]) {
    course('deleted and taken back offline', free: free, (one, other) async {
      one.offline = true;
      one.deleteAndBack();
      await pass();
      other.changes();
      await pass();
    });
    course('deleted and taken back twice', free: free, (one, other) async {
      one.offline = true;
      one.deleteAndBack();
      await pass();
      one.deleteAndBack();
      await pass();
      other.changes();
      await pass();
    });
    course('and twice, once with a connection', free: free, (one, other) async {
      one.offline = true;
      one.deleteAndBack();
      await pass();
      other.changes();
      await pass();
      one.offline = false;
      one.deleteAndBack();
    });
  }
  for (final writes in [false, true]) {
    final how = writes ? 'written on and put in order' : 'put in order';
    course(
      'deleted and taken back, then $how over there',
      free: true,
      said: [if (writes) 'Regenschirm'],
      (one, other) async {
        one.offline = true;
        one.deleteAndBack();
        await pass();
        if (writes) other.changes();
        other.putInOrder();
        await pass();
      },
    );
    course(
      '$how over there, then deleted and taken back',
      free: true,
      said: [if (writes) 'Regenschirm'],
      (one, other) async {
        one.offline = true;
        if (writes) other.changes();
        other.putInOrder();
        await pass();
        one.deleteAndBack();
        await pass();
      },
    );
  }
  course('deleted and taken back, a line more over there', free: false, (
    one,
    other,
  ) async {
    one.offline = true;
    one.deleteAndBack();
    await pass();
    other.adds();
    await pass();
  });
  course(
    'deleted and taken back with a question open',
    free: true,
    open: 'The question goes with the scene, and the other version with it.',
    (one, other) async {
      one.offline = true;
      one.editor.updateScene(one.scene, draft: '$page\n\nEMMI: Doch.');
      await pass();
      other.changes();
      await pass();
      one.offline = false;
      await eventually('the question', () => one.editor.hasChoices);
      one.deleteAndBack();
    },
  );

  for (final heard in [true, false]) {
    for (final adds in [true, false]) {
      final how =
          '${adds ? 'a line more' : 'a line changed'} over there, '
          '${heard ? 'and heard of' : 'not heard of'}';
      Future<void> writes(_Side one, _Side other) async {
        await other.heard(one);
        one.offline = !heard;
        adds ? other.adds() : other.changes();
        await pass();
        if (heard) await one.heard(other);
      }

      course('put in order and taken back, $how', free: true, (
        one,
        other,
      ) async {
        one.putInOrder();
        await writes(one, other);
        one.editor.undo();
      });
      course('freed, taken back and freed again, $how', free: false, (
        one,
        other,
      ) async {
        one.frees();
        await one.editor.flush();
        one.editor.undo();
        await writes(one, other);
        one.editor.redo();
      });
      course('freed and taken back, $how', free: false, (one, other) async {
        one.frees();
        await writes(one, other);
        one.editor.undo();
      });
      course('put in order again, $how', free: true, (one, other) async {
        one.putInOrder();
        await one.editor.flush();
        one.editor.undo();
        await writes(one, other);
        one.editor.redo();
      });
    }
  }
}

class _Side {
  _Side(this.device, this.editor, this.scene);
  final RealDevice device;
  final ScriptEditorSession editor;
  final String scene;

  set offline(bool value) => device.offline = value;
  bool get _free => editor.source.scenes.any((s) => s.id == scene && s.isFree);
  Iterable<SourceBlock> get _lines =>
      editor.source.blocks.where((line) => line.sceneId == scene);

  /// Both versions of all that the author is asked about here.
  List<String> get asked => [
    for (final open in editor.textConflicts) ...[open.mine, ?open.theirs],
    for (final open in editor.conflicts) ...[
      open.mine.text,
      ?open.theirs?.text,
    ],
  ];

  void deleteAndBack() {
    editor.deleteScene(scene);
    editor.undo();
  }

  void putInOrder() => expect(
    applyStructure(
      editor,
      scene,
      planLocally(editor.draft(scene).value, editor.source),
    ),
    isTrue,
  );

  void frees() =>
      editor.updateScene(scene, draft: freeTextOf(editor.source, scene));

  void changes() {
    if (_free) {
      final text = editor.draft(scene).value;
      editor.updateScene(scene, draft: '$text\n\nTOM: Mein Regenschirm.');
    } else {
      editor.updateBlock(_lines.last.id, text: 'Nein. Mein Regenschirm.');
    }
  }

  void adds() => _free
      ? changes()
      : editor.insertBlock(
          sceneId: scene,
          after: _lines.last.id,
          kind: BlockKind.direction,
          text: 'Ein Regenschirm fällt um.',
        );

  /// All that [other] shows is here as well.
  Future<void> heard(_Side other) async {
    await other.editor.flush();
    await eventually(
      'the news is there',
      () => fingerprint(editor.source) == fingerprint(other.editor.source),
    );
  }
}
