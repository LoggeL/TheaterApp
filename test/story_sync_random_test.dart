import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/features/script_editor/domain/script_diff.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_book.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/domain/story/story_words.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';

import 'script_editor_session_fixture.dart';
import 'script_editor_words_test.dart' show undecided, wordsIn;

/// The server, which notes the words that go with what somebody deletes.
class _Server extends ScriptServer {
  _Server(super.source);
  final struck = <String>{};

  Map<String, Set<String>> _entries() {
    final json = model.source.toJson();
    return {
      for (final list in ['scenes', 'roles', 'blocks', 'cards'])
        for (final entry in jsonList(json[list]).map(jsonMap))
          '${entry['id']}': wordsIn(entry),
    };
  }

  @override
  JsonMap handle(String member, String method, String path, JsonMap? body) {
    final before = _entries();
    final answer = super.handle(member, method, path, body);
    final left = _entries();
    for (final MapEntry(key: id, value: words) in before.entries) {
      if (!left.containsKey(id)) struck.addAll(words);
    }
    if (method == 'POST' && path.endsWith('/ops')) {
      for (final op in jsonList(body!['ops']).map(jsonMap)) {
        if (before.containsKey(op['id']) && !left.containsKey(op['id'])) {
          struck.addAll(wordsIn(op));
        }
      }
    }
    return answer;
  }
}

class _Tab {
  _Tab(this.name, this.device);
  final String name;
  Device device;
  late ScriptEditorSession editor;
}

/// Two people, one of them in two tabs, write the story and the script it is
/// about: whatever happens on the way, all end with the same, and no word is
/// gone that nobody gave up.
void main() {
  /// With [onlyStory], nobody touches what the ensemble reads.
  Future<void> run(
    WidgetTester tester,
    int seed, {
    required bool onlyStory,
  }) async {
    final random = Random(seed);
    final server = _Server(teaPlay());
    final leo = Device(server, 'Leo'), ida = Device(server, 'Ida');
    final tabs = [
      _Tab('Leo 1', leo),
      if (seed.isOdd) _Tab('Leo 2', leo.tab()),
      _Tab('Ida', ida),
    ];
    final written = <String>{}, dropped = <String>{};
    final trail = <String>['Lauf $seed'];
    String story() => trail.join('\n');
    String word() {
      final next = 'w${'${written.length}'.padLeft(4, '0')}';
      written.add(next);
      return next;
    }

    T? pick<T>(Iterable<T> list) =>
        list.isEmpty ? null : list.elementAt(random.nextInt(list.length));

    /// Does [action]; what is not to be seen any more afterwards was given up.
    void act(_Tab tab, String what, void Function(ScriptEditorSession) action) {
      final editor = tab.editor;
      Set<String> shown() => wordsIn(editor.source.toJson());
      final before = shown(), asked = undecided(editor);
      final first = written.length;
      action(editor);
      final after = shown(), left = undecided(editor);
      final mine = wordsIn([
        for (final c in editor.conflicts) c.mine.toJson(),
        for (final c in editor.textConflicts) c.mine,
      ]);
      dropped
        ..addAll(before.difference(after).difference(mine))
        ..addAll(asked.difference(after).difference(left));
      trail.add('${tab.name}: $what ${written.skip(first).join(' ')}');
    }

    void scribble(_Tab tab) {
      final editor = tab.editor, source = editor.source;
      final card = pick(source.cards), other = pick(source.cards);
      final scene = pick(source.scenes), role = pick(source.roles);
      final figure = pick(editor.story.figures)?.ref;
      final refs = [
        if (role != null) roleRef(role.id),
        if (scene != null) sceneRef(scene.id),
        if (other != null) cardRef(other.id),
      ];
      final field = pick(const [
        'title',
        'text',
        'want',
        'theme',
        'goal',
        'guest',
        'folder',
        'when',
      ])!;
      switch (random.nextInt(onlyStory ? 26 : 38)) {
        case < 5 when card != null:
          act(
            tab,
            'schreibt in ${card.id}/$field',
            (e) => e.updateCard(card.id, {
              field: '${card[field]} ${word()}'.trim(),
            }),
          );
        case 5 when card != null:
          act(
            tab,
            'ersetzt ${card.id}/$field',
            (e) => e.updateCard(card.id, {field: word(), 'past': word()}),
          );
        case 6 || 7:
          final theme = editor.card(conceptId)?['theme'] ?? '';
          act(
            tab,
            'Stoff',
            (e) => e.writeConcept({
              pick(['theme', 'logline'])!: '$theme ${word()}'.trim(),
              if (random.nextInt(3) == 0) 'structure': pick(['three', 'five']),
            }),
          );
        case 8 || 9 when scene != null:
          act(
            tab,
            'Bogen von ${scene.id}',
            (e) => e.writeSceneSheet(scene.id, {
              'goal': word(),
              if (random.nextBool()) 'level': '${random.nextInt(5)}',
            }),
          );
        case 10 || 11 || 12 when figure != null:
          act(
            tab,
            'Figur $figure',
            (e) => e.writeFigure(figure, {
              'want': word(),
              if (random.nextInt(3) == 0) 'people': ['${random.nextInt(3)}'],
              if (random.nextInt(3) == 0) 'weight': pick(weights.keys),
            }),
          );
        case 13:
          act(
            tab,
            'neue Figur',
            (e) => e.addFigure('IDEE ${random.nextInt(3)} ${word()}'),
          );
        case 14:
          act(
            tab,
            'neue Seite',
            (e) => e.addPage(title: word(), links: refs, state: 'task'),
          );
        case 15:
          final strand = pick(editor.story.strands)?.id;
          act(tab, 'Strang oder Schritt', (e) {
            strand == null || random.nextInt(4) == 0
                ? e.addStrand(title: word())
                : e.addBeat(
                    strand: strand,
                    scene: scene?.id ?? '',
                    title: word(),
                  );
          });
        case 16 when refs.length > 1:
          act(
            tab,
            'Beziehung',
            (e) => e.addRelation(refs.first, refs.last, title: word()),
          );
        case 17 || 18 when card != null:
          act(
            tab,
            'stellt ${card.id} um',
            (e) => e.updateCard(card.id, {
              pick(['scene', 'strand', 'color', 'order', 'step'])!:
                  '${random.nextInt(4)}',
              'done': random.nextBool(),
            }),
          );
        case 19 || 20 when card != null && refs.isNotEmpty:
          final ref = pick(refs)!;
          act(
            tab,
            '${card.id} mit $ref',
            (e) => random.nextInt(3) == 0
                ? e.unlink(card.id, ref)
                : e.link(card.id, ref),
          );
        case 21 when card != null:
          act(tab, 'löscht ${card.id}', (e) => e.deleteCard(card.id));
        case 22 when editor.story.strands.isNotEmpty:
          final strand = pick(editor.story.strands)!.id;
          act(tab, 'löscht Strang $strand', (e) => e.deleteStrand(strand));
        case 23 || 24:
          act(tab, 'nimmt zurück', (e) => e.undo());
        case 25:
          act(tab, 'wiederholt', (e) => e.redo());
        case 26 || 27 || 28:
          act(tab, 'neue Rolle', (e) {
            // Everybody has the same few names in mind, and a sheet at once.
            final id = e.roleNamed('ROLLE ${random.nextInt(4)}');
            e.writeFigure(roleRef(id), {'fear': word()});
          });
        case 29 || 30 when figure != null:
          act(tab, 'nimmt $figure ins Stück', (e) => e.takeIntoPlay(figure));
        case 31 || 32 when role != null:
          final into = pick(source.roles)!.id;
          act(
            tab,
            'legt ${role.id} zu $into',
            (e) => e.mergeRoles(from: role.id, into: into),
          );
        case 33 when role != null:
          act(tab, 'löscht ${role.id}', (e) {
            for (final b in source.blocks) {
              if (b.roles.contains(role.id)) e.updateBlock(b.id, roles: []);
            }
            e.deleteRole(role.id);
          });
        case 34 when scene != null && source.scenes.length > 2:
          act(tab, 'löscht ${scene.id}', (e) => e.deleteScene(scene.id));
        case 35 when card != null && card.kind == CardKind.beat:
          act(tab, 'Szene aus ${card.id}', (e) => e.sceneFromBeat(card.id));
        case 36 when scene != null:
          act(
            tab,
            'neue Zeile in ${scene.id}',
            (e) => e.insertBlock(
              sceneId: scene.id,
              kind: BlockKind.dialogue,
              roles: [?role?.id],
              text: word(),
            ),
          );
        case 37 when role != null:
          act(
            tab,
            'Name ${role.id}',
            (e) => e.updateRole(role.id, name: 'Rolle ${word()}'),
          );
      }
    }

    void decide(_Tab tab) {
      final conflict = pick(tab.editor.conflicts);
      final text = pick(tab.editor.textConflicts);
      if (conflict != null) {
        final keep = random.nextBool();
        act(
          tab,
          'entscheidet ${conflict.id} $keep',
          (e) => e.resolveConflict(conflict.id, keepMine: keep),
        );
      } else if (text != null) {
        final keep = text.theirs != null && random.nextBool();
        act(
          tab,
          'entscheidet ${text.field} „${text.mine}“ $keep',
          (e) => e.resolveText(text.id, keepMine: keep),
        );
      }
    }

    void check(_Tab tab) {
      final editor = tab.editor;
      for (final conflict in editor.textConflicts) {
        // Of what is gone, nobody may know any more what it was.
        if (conflict.theirs == null) continue;
        expect(conflict.where, isNotEmpty, reason: story());
      }
      if (onlyStory) expect(editor.hasUnpublished, isFalse, reason: story());
    }

    for (final tab in tabs) {
      tab.editor = await tester.open(tab.device);
    }
    for (var step = 0; step < 70; step++) {
      final tab = pick(tabs)!;
      switch (random.nextInt(20)) {
        case 0:
          tab.device.trouble = Trouble.values[random.nextInt(3)];
          trail.add('${tab.name}: ${tab.device.trouble.name}');
        case 1 || 2:
          tab.device.trouble = Trouble.none;
        case 3 when random.nextBool():
          // Closed or gone with a crash; what was open is on the disk.
          await tester.seconds(.5);
          final crash = random.nextBool(), old = tab.editor;
          final next = tab.device.tab()..trouble = tab.device.trouble;
          if (crash) {
            tab.device.crash();
            tab.device = next;
          }
          await tester.close(old);
          tab.editor = await tester.open(tab.device);
          trail.add('${tab.name}: ${crash ? 'stürzt ab' : 'öffnet neu'}');
        case 4:
          server.resetSeq = server.model.seq;
          trail.add('Der Server vergisst, was war');
        case 5 || 6 || 7:
          await tester.pass(random.nextInt(60) / 10);
        case 8:
          decide(tab);
        default:
          scribble(tab);
      }
      check(tab);
      if (random.nextInt(3) == 0) {
        await tester.pump(Duration(milliseconds: random.nextInt(900)));
      }
    }

    for (final tab in tabs) {
      tab.device.trouble = Trouble.none;
    }
    await tester.pass(100);
    final open = {for (final tab in tabs) ...undecided(tab.editor)};
    expect(
      written
          .difference(wordsIn(server.model.source.toJson()))
          .difference(open)
          .difference(dropped)
          .difference(server.struck),
      isEmpty,
      reason: 'verloren in ${story()}',
    );
    for (var quiet = 0, round = 0; quiet < 10; quiet++, round++) {
      expect(round, lessThan(200), reason: 'kein Ende: ${story()}');
      if (tabs.any((tab) => tab.editor.hasChoices)) quiet = 0;
      tabs.forEach(decide);
      await tester.pass(2);
    }
    await tester.pass(40);
    final edition = ScriptSource.fromJson(
      jsonMap(server.editions.single['source']),
    );
    final changed = !diffScripts(edition, server.model.source).isEmpty;
    for (final tab in tabs) {
      final editor = tab.editor;
      check(tab);
      if (changed) expect(editor.hasUnpublished, isTrue, reason: story());
      expect(editor.saveState, SaveState.saved, reason: story());
      expect(editor.hasChoices, isFalse, reason: story());
      expect(
        fingerprintInAnyOrder(editor.source),
        fingerprintInAnyOrder(server.model.source),
        reason: '${tab.name}: ${story()}',
      );
      await tester.close(editor);
    }
    expect('${leo.unsent}${ida.unsent}', isEmpty, reason: story());
  }

  const only = int.fromEnvironment('only', defaultValue: -1);
  if (only >= 0) {
    testWidgets(
      'Lauf $only',
      (tester) => run(tester, only, onlyStory: only % 3 == 0),
    );
    return;
  }
  const count = int.fromEnvironment('runs', defaultValue: 40);
  const start = int.fromEnvironment('from');
  for (var from = start; from < start + count; from += 10) {
    testWidgets('Alle enden gleich, kein Wort fehlt, Läufe ab $from', (
      tester,
    ) async {
      for (var seed = from; seed < from + 10; seed++) {
        await run(tester, seed, onlyStory: seed % 3 == 0);
      }
    });
  }
}
