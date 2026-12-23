import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';

import 'script_editor_session_fixture.dart';

/// Every word is written once and can be told from all others.
Set<String> wordsIn(Object? json) => {
  for (final match in RegExp(
    r'w\d{4}',
    caseSensitive: false,
  ).allMatches(json is String ? json : jsonEncode(json)))
    match[0]!.toLowerCase(),
};

/// The words of what is still to be decided on the page of [editor].
Set<String> undecided(ScriptEditorSession editor) => wordsIn([
  for (final c in editor.conflicts) [c.mine.text, c.theirs?.text],
  for (final c in editor.textConflicts) [c.mine, c.theirs],
]);

/// The server, which notes what goes with an entry somebody deletes.
class _Server extends ScriptServer {
  _Server(super.source);
  final struck = <String>{};

  Map<String, Set<String>> _entries() {
    final source = model.source;
    return {
      for (final list in [
        [for (final s in source.scenes) s.toJson()],
        [for (final r in source.roles) r.toJson()],
        [for (final b in source.blocks) b.toJson()],
        [for (final n in source.notes) n.toJson()],
      ])
        for (final entry in list) '${entry['id']}': wordsIn(entry),
    };
  }

  /// Deleting wins, also over what somebody else has just written there.
  @override
  JsonMap handle(String member, String method, String path, JsonMap? body) {
    final entries = _entries();
    final answer = super.handle(member, method, path, body);
    final left = _entries();
    for (final MapEntry(key: id, value: words) in entries.entries) {
      if (!left.containsKey(id)) struck.addAll(words);
    }
    // Written and deleted in one go, as when the line has got into a scene
    // that goes.
    if (method == 'POST' && path.endsWith('/ops')) {
      for (final op in jsonList(body!['ops']).map(jsonMap)) {
        if (op['id'] case final id? when !left.containsKey(id)) {
          if (entries.containsKey(id)) struck.addAll(wordsIn(op));
        }
      }
    }
    return answer;
  }
}

/// A tab with the editor in it, or without.
class _Tab {
  _Tab(this.name, this.device);
  final String name;
  Device device;
  ScriptEditorSession? editor;
}

void main() {
  Future<void> run(WidgetTester tester, int seed) async {
    final random = Random(seed);
    final server = _Server(teaPlay());
    final leo = Device(server, 'Leo'), ida = Device(server, 'Ida');
    final tabs = [
      _Tab('Leo 1', leo),
      _Tab('Leo 2', leo.tab()),
      _Tab('Ida', ida),
    ];
    // Written so far, and given up by somebody who saw it.
    final written = <String>{}, dropped = <String>{};
    final trail = <String>[];
    String word() {
      final next = 'w${'${written.length}'.padLeft(4, '0')}';
      written.add(next);
      return next;
    }

    T? pick<T>(List<T> list) =>
        list.isEmpty ? null : list[random.nextInt(list.length)];

    /// Does [action]; what is not to be seen any more afterwards was given up.
    void act(_Tab tab, String what, void Function(ScriptEditorSession) action) {
      final editor = tab.editor!;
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
      final now = [...written.skip(first)];
      trail.add('${tab.name}: $what ${now.join(' ')}');
    }

    Future<void> open(_Tab tab) async {
      try {
        tab.editor = await tester.open(tab.device);
        trail.add('${tab.name}: öffnet');
      } on ApiException {
        trail.add('${tab.name}: öffnet nicht');
      }
    }

    void scribble(_Tab tab) {
      final source = tab.editor!.source;
      final block = pick(source.blocks), scene = pick(source.scenes);
      final role = pick(source.roles), note = pick(source.notes);
      final lines = [
        for (final b in source.blocks)
          if (b.sceneId == scene?.id) b.id,
      ];
      switch (random.nextInt(30)) {
        case < 5 when block != null:
          act(
            tab,
            'schreibt in ${block.id}',
            (e) => e.updateBlock(block.id, text: '${block.text} ${word()}'),
          );
        case 5 when block != null:
          act(
            tab,
            'ersetzt ${block.id}',
            (e) => e.updateBlock(block.id, text: word()),
          );
        case 6 || 7 when scene != null:
          act(
            tab,
            'neue Zeile in ${scene.id}',
            (e) => e.insertBlock(
              sceneId: scene.id,
              after: pick(lines),
              kind: BlockKind.dialogue,
              roles: [?role?.id],
              text: word(),
            ),
          );
        case 8 when scene != null:
          act(
            tab,
            'Titel ${scene.id}',
            (e) => e.updateScene(scene.id, title: '${scene.title} ${word()}'),
          );
        case 9 || 10 when scene != null:
          act(
            tab,
            'Inhalt ${scene.id}',
            (e) =>
                e.updateScene(scene.id, summary: '${scene.summary} ${word()}'),
          );
        case 11 when scene != null:
          act(
            tab,
            'Ort und Inhalt ${scene.id}',
            (e) => e.updateScene(scene.id, setting: word(), summary: word()),
          );
        case 12:
          act(
            tab,
            'neue Szene',
            (e) =>
                e.insertScene(after: scene?.id, title: word(), summary: word()),
          );
        case 13 || 14 when role != null:
          act(
            tab,
            'Figur ${role.id}',
            (e) => e.updateRole(
              role.id,
              description: '${role.description} ${word()}',
              actor: random.nextInt(3) == 0 ? word() : null,
            ),
          );
        case 15 when role != null:
          act(
            tab,
            'Name ${role.id}',
            (e) => e.updateRole(role.id, name: 'Rolle ${word()}'),
          );
        case 16:
          act(tab, 'neue Rolle', (e) {
            // Everybody has the same few names in mind.
            final id = e.roleNamed('ROLLE ${random.nextInt(4)}');
            final about = e.source.roles.firstWhere((r) => r.id == id);
            e.updateRole(id, description: '${about.description} ${word()}');
          });
        case 17 || 18:
          final (on, target) = switch (random.nextInt(3)) {
            0 => (NoteTarget.block, block?.id),
            1 => (NoteTarget.scene, scene?.id),
            _ => (NoteTarget.role, role?.id),
          };
          if (target == null) break;
          act(
            tab,
            'Notiz an $target',
            (e) => e.addNote(on: on, target: target, text: word()),
          );
        case 19 when note != null:
          act(
            tab,
            'ändert Notiz ${note.id}',
            (e) => e.updateNote(note.id, text: '${note.text} ${word()}'),
          );
        case 20 when note != null:
          act(tab, 'löscht ${note.id}', (e) => e.deleteNote(note.id));
        case 21 when block != null:
          act(tab, 'löscht ${block.id}', (e) => e.deleteBlocks([block.id]));
        case 22 when scene != null && source.scenes.length > 2:
          act(tab, 'löscht ${scene.id}', (e) => e.deleteScene(scene.id));
        case 23 when role != null:
          act(tab, 'löscht ${role.id}', (e) {
            for (final b in source.blocks) {
              if (b.roles.contains(role.id)) e.updateBlock(b.id, roles: []);
            }
            e.deleteRole(role.id);
          });
        case 24 when role != null:
          final into = pick(source.roles)!.id;
          act(
            tab,
            'legt ${role.id} zu $into',
            (e) => e.mergeRoles(from: role.id, into: into),
          );
        case 25 when block != null:
          final places = [
            0,
            block.text.length,
            for (final m in ' '.allMatches(block.text)) m.start,
          ];
          act(
            tab,
            'teilt ${block.id}',
            (e) => e.splitBlock(block.id, pick(places)!),
          );
        case 26 when block != null:
          act(tab, 'verbindet ${block.id}', (e) {
            e.mergeWithPrevious(block.id);
          });
        case 27 when block != null && scene != null:
          act(
            tab,
            'schiebt ${block.id} nach ${scene.id}',
            (e) =>
                e.moveBlocks([block.id], sceneId: scene.id, after: pick(lines)),
          );
        case 28:
          act(tab, 'ist in ${block?.id}', (e) => e.setEditing(block?.id));
        case 29:
          act(tab, 'nimmt zurück', (e) => e.undo());
      }
    }

    void decide(_Tab tab) {
      final conflict = pick(tab.editor!.conflicts);
      final text = pick(tab.editor!.textConflicts);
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

    for (final tab in tabs) {
      await open(tab);
    }
    for (var step = 0; step < 90; step++) {
      final tab = pick(tabs)!, editor = tab.editor;
      switch (random.nextInt(24)) {
        case 0:
          tab.device.trouble = Trouble.values[random.nextInt(3)];
          trail.add('${tab.name}: ${tab.device.trouble.name}');
        case 1 || 2:
          tab.device.trouble = Trouble.none;
        case 3 when editor != null:
          // Stored a moment after the last letter, then the tab is gone.
          await tester.seconds(.5);
          final next = tab.device.tab()..trouble = tab.device.trouble;
          tab.device.crash();
          tab
            ..editor = null
            ..device = next;
          trail.add('${tab.name}: stürzt ab');
          await tester.close(editor);
        case 4 when editor != null:
          tab.editor = null;
          await tester.close(editor);
          trail.add('${tab.name}: schließt');
        case 5 when editor == null:
          // Sent without anybody looking.
          await open(tab);
          final unseen = tab.editor;
          tab.editor = null;
          if (unseen == null) break;
          await tester.during(unseen.flush());
          await tester.close(unseen);
          trail.add('${tab.name}: im Hintergrund, zu');
        case 6 when tabs.every((t) => t.name == 'Ida' || t.editor == null):
          leo.stored.removeWhere((key, _) => !key.startsWith('unsent/'));
          trail.add('Leo: abgemeldet');
        case 7 when random.nextInt(3) == 0:
          leo.claims.clear();
          trail.add('Leo: alle Tabs gelten als tot');
        case 8 || 9:
          await tester.pass(random.nextInt(80) / 10);
        case 10 when editor != null:
          decide(tab);
        default:
          editor == null ? await open(tab) : scribble(tab);
      }
      if (random.nextInt(3) == 0) {
        await tester.pump(Duration(milliseconds: random.nextInt(900)));
      }
    }

    for (final tab in tabs) {
      tab.device.trouble = Trouble.none;
      if (tab.editor == null) await open(tab);
      tab.editor!.setEditing(null);
    }
    // Nobody does anything any more, and nobody asks for anything.
    await tester.pass(150);
    final open_ = {for (final tab in tabs) ...undecided(tab.editor!)};
    final kept = wordsIn(server.model.source.toJson()).union(open_);
    final lost = written
        .difference(kept)
        .difference(dropped)
        .difference(server.struck);
    String story() => 'Lauf $seed\n${trail.join('\n')}';
    expect(lost, isEmpty, reason: 'verloren: $lost in ${story()}');
    // What is still open would also survive the next start.
    expect(
      open_
          .difference(wordsIn(server.model.source.toJson()))
          .difference(wordsIn('${leo.unsent}\n${ida.unsent}')),
      isEmpty,
      reason: story(),
    );

    // One decision may bring up the next question in another tab.
    for (var quiet = 0; quiet < 20; quiet++) {
      if (tabs.any((tab) => tab.editor!.hasChoices)) quiet = 0;
      tabs.forEach(decide);
      await tester.pass(2);
    }
    await tester.pass(40);
    for (final tab in tabs) {
      final editor = tab.editor!;
      expect(editor.saveState, SaveState.saved, reason: story());
      expect(undecided(editor), isEmpty, reason: story());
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
    testWidgets('Lauf $only', (tester) => run(tester, only));
    return;
  }
  const count = int.fromEnvironment('runs', defaultValue: 80);
  for (var from = 0; from < count; from += 10) {
    testWidgets('Kein Wort geht verloren, Läufe ab $from', (tester) async {
      for (var seed = from; seed < from + 10; seed++) {
        await run(tester, seed);
      }
    });
  }
}
