import 'package:flutter/foundation.dart';
import 'package:theater_app/features/script_editor/domain/script_diff.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_model.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_parser.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/domain/story/story_card.dart';

import 'script_editor_planning_fixture.dart' show readPlay;

/// Three short scenes for the tests of the writing page. Ids: `s1` …, `b1` …
/// from top to bottom, roles by their name.
const lakePlay = '''
# 1 | Der Steg | Am See, früher Morgen
LICHT: Morgendämmerung, kaltes Blau von links
(ANNA sitzt am Ende des Stegs und wirft Steine ins Wasser.)
ANNA: Einer noch.
BENNO: Das hast du vor zehn Steinen auch gesagt.
ANNA: Da wusste ich noch nicht, wie gut der nächste wird.
BENNO: Komm rein, der Kaffee wird kalt.
# 2 | Kaffee | Küche
TON: Radio, leise
CLARA: Wer hat die ganze Milch getrunken?
BENNO: Der Hund.
CLARA: Wir haben keinen Hund.
# 3 | Abschied | Am Bahnhof
ANNA: Schreib mir.
''';

ScriptSource lakeSource({List<SourceNote> notes = const []}) =>
    readPlay(lakePlay, notes: notes);

ScriptSource emptySource() =>
    const ScriptSource(productionId: 'leer', roles: [], scenes: [], blocks: []);

class _Signal extends ChangeNotifier {
  void call() => notifyListeners();
}

typedef _Step = ({List<ScriptOp> ops, String? typedIn});

/// A script held in memory, by the same rules as the one that is saved: for
/// looking at the editor and testing its pages without a server.
class MemoryEditor extends ChangeNotifier
    implements
        ScriptEditor,
        ScriptEditorProblems,
        ScriptEditorHistory,
        ScriptEditorPartial {
  MemoryEditor(ScriptSource source, {this.isDraft = false})
    : _model = ScriptModel.of(source) {
    if (!isDraft) {
      _editions.add((
        edition: ScriptEdition(
          edition: 1,
          at: DateTime(2026, 12, 20, 19, 30),
          by: 'Sebastian',
          note: 'Erste Fassung',
          scenes: source.scenes.length,
          blocks: source.blocks.length,
        ),
        source: source,
      ));
    }
  }

  ScriptModel _model;
  final _structure = _Signal(), _notes = _Signal(), _cards = _Signal();
  final _drafts = _Signal();
  final _pages = <String, ValueNotifier<String>>{};
  final _undo = <_Step>[], _redo = <_Step>[];
  final _lines = <String, ValueNotifier<SourceBlock?>>{};
  final _editions = <({ScriptEdition edition, ScriptSource source})>[];
  int _ids = 0;
  List<ScriptOp>? _together;

  /// How often the script was changed, and where the caret was reported.
  int changes = 0;
  String? editing;

  /// The sceneIds passed to the last [publish] call (null for full publish).
  List<String>? lastPublishedSceneIds;

  @override
  bool isDraft;
  @override
  int? get publishedEdition =>
      isDraft || _editions.isEmpty ? null : _editions.last.edition.edition;
  @override
  List<String>? get publishedSceneIds =>
      isDraft || _editions.isEmpty || !_editions.last.edition.partial
      ? null
      : _editions.last.edition.sceneIds;
  @override
  bool hasUnpublished = false;
  @override
  String get productionId => _model.productionId;
  @override
  ScriptSource get source => _model.source;
  @override
  Listenable get structure => _structure;
  @override
  Listenable get notes => _notes;
  @override
  Listenable get cards => _cards;
  @override
  StoryCard? card(String id) => _model.card(id);
  @override
  final ValueNotifier<StoryAccess> access = ValueNotifier(StoryAccess.all);
  @override
  ValueListenable<SourceBlock?> block(String id) =>
      _lines[id] ??= ValueNotifier(_model.block(id));
  @override
  ValueListenable<String> draft(String sceneId) =>
      _pages[sceneId] ??= ValueNotifier(_model.scene(sceneId)?.draft ?? '');
  @override
  Listenable get drafts => _drafts;

  SaveState _saveState = SaveState.saved;
  @override
  SaveState get saveState => _saveState;
  set saveState(SaveState value) {
    _saveState = value;
    notifyListeners();
  }

  @override
  DateTime? savedAt;
  @override
  String? problem;
  @override
  void dismissProblem() {
    problem = null;
    notifyListeners();
  }

  List<EditorPresence> _others = const [];
  @override
  List<EditorPresence> get others => _others;
  set others(List<EditorPresence> value) {
    _others = value;
    notifyListeners();
  }

  @override
  final List<EditConflict> conflicts = [];

  /// Somebody else writes [text] in the block at the same time.
  void clash(String id, String text) {
    final mine = _model.block(id)!;
    conflicts.add(
      EditConflict(
        id: id,
        mine: mine,
        theirs: SourceBlock.fromJson({...mine.toJson(), 'text': text}),
      ),
    );
    notifyListeners();
  }

  @override
  void resolveConflict(String blockId, {required bool keepMine}) {
    final conflict = conflicts.firstWhere((c) => c.id == blockId);
    conflicts.remove(conflict);
    if (!keepMine) {
      final theirs = conflict.theirs;
      if (theirs == null) {
        deleteBlocks([blockId]);
      } else {
        updateBlock(blockId, text: theirs.text);
      }
    }
    notifyListeners();
  }

  /// Applied as if it came from somebody else: not undoable here.
  void remote(ScriptOp op) => _run([op]);

  List<ScriptOp> _run(List<ScriptOp> ops) {
    final back = <ScriptOp>[];
    var structure = false, notes = false, cards = false, changed = false;
    final lines = <String>{}, drafts = <String>{};
    for (final op in ops) {
      final result = _model.apply(op);
      drafts.addAll(result.drafts);
      back.insertAll(0, result.undo);
      structure |= result.structure;
      notes |= result.notes;
      cards |= result.cards;
      changed |= result.changed;
      lines.addAll(result.blocks);
    }
    if (!changed) return back;
    changes++;
    if (structure && isDraft) _model.apply(const SceneRenumber());
    for (final id in lines) {
      _lines[id]?.value = _model.block(id);
    }
    for (final id in drafts) {
      _pages[id]?.value = _model.scene(id)?.draft ?? '';
    }
    if (drafts.isNotEmpty) _drafts();
    if (structure) _structure();
    if (notes) _notes();
    if (cards) _cards();
    // The story never gets to the ensemble.
    if (structure || notes || !cards) hasUnpublished = true;
    return back;
  }

  void _apply(List<ScriptOp> ops, {String? typedIn}) {
    final back = _run(ops);
    if (back.isEmpty) return;
    if (_together case final step?) {
      step.insertAll(0, back);
    } else if (typedIn != null &&
        _redo.isEmpty &&
        _undo.lastOrNull?.typedIn == typedIn) {
      // Typing on in the same line is one step.
      final first = _undo.removeLast().ops.single as UpdateOp;
      final last = back.single as UpdateOp;
      _undo.add((
        ops: [UpdateOp(first.type, first.id, set: first.set, was: last.was)],
        typedIn: typedIn,
      ));
    } else {
      _undo.add((ops: back, typedIn: typedIn));
    }
    _redo.clear();
    notifyListeners();
  }

  @override
  T together<T>(T Function() edits) {
    if (_together != null) return edits();
    final step = _together = [];
    try {
      return edits();
    } finally {
      _together = null;
      if (step.isNotEmpty) _undo.add((ops: step, typedIn: null));
      notifyListeners();
    }
  }

  @override
  bool get canUndo => _undo.isNotEmpty;
  @override
  bool get canRedo => _redo.isNotEmpty;

  String? _step(List<_Step> from, List<_Step> to) {
    if (from.isEmpty) return null;
    final step = from.removeLast();
    to.add((ops: _run(step.ops), typedIn: null));
    notifyListeners();
    for (final op in step.ops) {
      final id = switch (op) {
        BlockInsert(:final block) => block.id,
        UpdateOp(type: EntryType.block, :final id) => id,
        BlockMove(:final ids) => ids.first,
        _ => null,
      };
      if (id != null && _model.block(id) != null) return id;
    }
    return null;
  }

  @override
  String? undo() => _step(_undo, _redo);
  @override
  String? redo() => _step(_redo, _undo);

  @override
  String insertBlock({
    required String sceneId,
    String? after,
    required BlockKind kind,
    List<String> roles = const [],
    String text = '',
  }) {
    final id = 'n${++_ids}';
    _apply([
      BlockInsert(
        SourceBlock(
          id: id,
          sceneId: sceneId,
          kind: kind,
          roles: roles,
          text: text,
        ),
        after,
      ),
    ]);
    return id;
  }

  void _update(
    EntryType type,
    String id,
    Map<String, Object?> fields, {
    bool typed = false,
  }) {
    final set = {
      for (final e in fields.entries)
        if (e.value != null) e.key: e.value,
    };
    _apply(
      [UpdateOp(type, id, set: set)],
      // The title of a scene and its free text are two texts.
      typedIn: typed ? '$id/${set.keys.join('/')}' : null,
    );
  }

  @override
  void updateBlock(
    String id, {
    String? text,
    BlockKind? kind,
    List<String>? roles,
    String? microphone,
  }) => _update(EntryType.block, id, {
    'text': text,
    'kind': kind?.name,
    'roles': roles,
    'microphone': microphone,
  }, typed: text != null && kind == null && roles == null);

  @override
  String splitBlock(String id, int offset) => together(() {
    final now = _model.block(id)!;
    updateBlock(id, text: now.text.substring(0, offset).trimRight());
    return insertBlock(
      sceneId: now.sceneId,
      after: id,
      kind: now.kind,
      roles: now.roles,
      text: now.text.substring(offset).trimLeft(),
    );
  });

  @override
  ({String id, int offset})? mergeWithPrevious(String id) {
    final before = _model.blockBefore(id);
    if (before == null) return null;
    final first = _model.block(before)!.text, second = _model.block(id)!.text;
    final joint = first.isEmpty || second.isEmpty ? '' : ' ';
    together(() {
      updateBlock(before, text: '$first$joint$second');
      deleteBlocks([id]);
    });
    return (id: before, offset: first.length + joint.length);
  }

  @override
  void moveBlocks(List<String> ids, {required String sceneId, String? after}) =>
      _apply([BlockMove(ids, sceneId, after)]);
  @override
  void deleteBlocks(List<String> ids) => _apply([BlockDelete(ids)]);

  @override
  String insertScene({
    String? after,
    String title = '',
    String summary = '',
    String draft = '',
  }) {
    final id = 'sn${++_ids}';
    _apply([
      SceneInsert(
        SourceScene(
          id: id,
          number: '${_model.playedScenes.length + 1}',
          title: title,
          summary: summary,
          draft: draft,
        ),
        after,
      ),
    ]);
    return id;
  }

  @override
  String splitScene(String firstBlockId, {String title = ''}) => together(() {
    final scene = _model.block(firstBlockId)!.sceneId;
    final lines = [..._model.linesOf(scene)];
    final id = insertScene(after: scene, title: title);
    moveBlocks(lines.sublist(lines.indexOf(firstBlockId)), sceneId: id);
    return id;
  });

  @override
  void updateScene(
    String id, {
    String? number,
    String? title,
    String? summary,
    String? setting,
    String? draft,
    SceneStatus? status,
  }) => _update(EntryType.scene, id, {
    'number': number,
    'title': title,
    'summary': summary,
    'setting': setting,
    'draft': draft,
    'status': status?.toJson(),
  }, typed: title != null || draft != null);

  @override
  void moveScene(String id, {String? after}) => _apply([SceneMove(id, after)]);
  @override
  void deleteScene(String id) => _apply([SceneDelete(id)]);
  @override
  void renumberScenes() => _apply([const SceneRenumber()]);

  @override
  void parkScene(String id) => _apply([
    UpdateOp(EntryType.scene, id, set: const {'parked': true, 'number': ''}),
  ]);
  @override
  void unparkScene(String id, {String? after}) => _apply([
    UpdateOp(
      EntryType.scene,
      id,
      set: {'parked': false, 'number': '${_model.playedScenes.length + 1}'},
    ),
    SceneMove(id, after),
  ]);
  @override
  String parkBlocks(List<String> ids) => together(() {
    final shelf = _model.source.scenes
        .where((s) => s.parked && s.title == 'Lose Zeilen')
        .firstOrNull;
    final id = shelf?.id ?? insertScene(title: 'Lose Zeilen');
    if (shelf == null) parkScene(id);
    moveBlocks(ids, sceneId: id, after: _model.linesOf(id).lastOrNull);
    return id;
  });

  @override
  String roleNamed(String name) {
    if (_model.named(name) case final role?) return role.id;
    final id = 'r${++_ids}';
    _apply([RoleInsert(SourceRole(id: id, name: roleName(name)))]);
    return id;
  }

  @override
  void updateRole(
    String id, {
    String? name,
    String? actor,
    String? microphone,
    String? description,
  }) => _update(EntryType.role, id, {
    'name': name == null ? null : roleName(name),
    'actor': actor,
    'microphone': microphone,
    'description': description,
  });
  @override
  void mergeRoles({required String from, required String into}) =>
      _apply([RoleMerge(from, into)]);
  @override
  void deleteRole(String id) => _apply([RoleDelete(id)]);

  @override
  String addNote({
    required NoteTarget on,
    required String target,
    required String text,
  }) {
    final id = 'note${++_ids}';
    _apply([
      NoteInsert(
        SourceNote(
          id: id,
          on: on,
          target: target,
          text: text,
          byName: 'Sebastian',
          at: DateTime(2026, 12, 23, 18),
        ),
      ),
    ]);
    return id;
  }

  @override
  void updateNote(String id, {String? text, bool? done}) =>
      _update(EntryType.note, id, {'text': text, 'done': done});
  @override
  void deleteNote(String id) => _apply([NoteDelete(id)]);

  @override
  String addCard(
    CardKind kind, {
    String? id,
    Map<String, Object?> fields = const {},
  }) {
    _mayWrite(kind);
    final card = StoryCard.of(
      kind,
      id: id ?? 'card${++_ids}',
      fields: plainCardFields(fields),
    );
    _model.card(card.id) == null
        ? _apply([CardInsert(card)])
        : updateCard(card.id, fields);
    return card.id;
  }

  @override
  void updateCard(String id, Map<String, Object?> fields) {
    _mayWrite(_model.card(id)?.kind);
    _update(EntryType.card, id, plainCardFields(fields));
  }

  @override
  void deleteCard(String id) {
    _mayWrite(_model.card(id)?.kind);
    _apply([CardDelete(id)]);
  }

  /// The session drops such a change without a word, so no page may offer it.
  void _mayWrite(CardKind? kind) {
    if (kind != null && !access.value.hasStory) {
      throw StateError('Gehört jemand anderem: $kind');
    }
  }

  @override
  List<SourceRole> suggestRoles({required String sceneId, String? after}) {
    final lines = _model.linesOf(sceneId);
    final found = <String>{};
    for (var i = after == null ? -1 : lines.indexOf(after); i >= 0; i--) {
      found.addAll(_model.block(lines[i])!.roles);
    }
    // Who spoke last seldom goes on.
    final order = [...found];
    if (order.length > 1) order.insert(1, order.removeAt(0));
    return [
      for (final id in order) ?_model.role(id),
      for (final role in _model.roles)
        if (!found.contains(role.id)) role,
    ];
  }

  @override
  ParsedScript parse(String text) => parseScript(text, roles: _model.roles);

  @override
  List<String> insertParsed(
    ParsedScript parsed, {
    required String sceneId,
    String? after,
  }) => together(() {
    final ids = <String>[], scenes = <String, String>{'': sceneId};
    final hole = after != null && _model.block(after)!.text.isEmpty;
    var last = after, scene = sceneId;
    for (final SourceRole(:name, :actor, :microphone) in parsed.cast) {
      updateRole(roleNamed(name), actor: actor, microphone: microphone);
    }
    for (final next in parsed.scenes) {
      scenes[next.id] = '';
    }
    for (final block in parsed.blocks) {
      if (block.sceneId.isNotEmpty && scenes[block.sceneId]!.isEmpty) {
        final heading = parsed.scenes.firstWhere((s) => s.id == block.sceneId);
        scene = insertScene(after: scene, title: heading.title);
        scenes[block.sceneId] = scene;
        last = null;
      }
      last = insertBlock(
        sceneId: scenes[block.sceneId]!,
        after: last,
        kind: block.kind,
        roles: [for (final name in block.roles) roleNamed(name)],
        text: block.text,
      );
      ids.add(last);
    }
    if (hole) deleteBlocks([after]);
    return ids;
  });

  @override
  void setEditing(String? blockId) => editing = blockId;
  @override
  Future<void> flush() async {}

  @override
  Future<ScriptDiff> unpublishedChanges() async => compare(
    _editions.isEmpty ? emptySource() : _editions.last.source,
    source,
  );
  @override
  Future<ScriptEdition> publish({
    String note = '',
    List<String>? sceneIds,
  }) async {
    lastPublishedSceneIds = sceneIds == null ? null : [...sceneIds];
    final previous = isDraft || _editions.isEmpty ? null : _editions.last.source;
    final publishedSource = sceneIds == null
        ? source.played
        : source.mixedForPublish(previous, sceneIds.toSet());
    final isPartial =
        sceneIds != null && !compare(publishedSource, source.played).isEmpty;
    final ids = isPartial
        ? List<String>.unmodifiable([for (final s in publishedSource.scenes) s.id])
        : null;
    final edition = ScriptEdition(
      edition: _editions.length + 1,
      at: DateTime(2026, 12, 23, 20),
      by: 'Sebastian',
      note: note,
      scenes: {
        for (final s in publishedSource.scenes)
          if (!isPreSceneId(s.id)) sceneGroupKey(s.id),
      }.length,
      blocks: publishedSource.blocks.length,
      partial: isPartial,
      sceneIds: ids,
    );
    _editions.add((edition: edition, source: publishedSource));
    isDraft = false;
    hasUnpublished = isPartial;
    notifyListeners();
    return edition;
  }

  @override
  Future<List<ScriptEdition>> editions() async => [
    for (final e in _editions.reversed) e.edition,
  ];
  @override
  Future<ScriptSource> edition(int edition) async =>
      _editions.firstWhere((e) => e.edition.edition == edition).source;
  @override
  ScriptDiff compare(ScriptSource before, ScriptSource after) =>
      diffScripts(before, after);
  @override
  Future<void> restore(int edition) async =>
      _restore(await this.edition(edition));

  final _backups = <({ScriptBackup backup, ScriptSource source})>[];
  @override
  Future<List<ScriptBackup>> backups() async => [
    for (final b in _backups.reversed) b.backup,
  ];
  @override
  Future<ScriptSource> backup(int backup) async =>
      _backups.firstWhere((b) => b.backup.backup == backup).source;
  @override
  Future<void> restoreBackup(int backup) async =>
      _restore(await this.backup(backup));
  @override
  Map<String, Set<String>> formerRoleNames = {};
  @override
  bool isDeleted = false, canDelete = false;

  void _restore(ScriptSource source) {
    final before = _model.source;
    _backups.add((
      backup: ScriptBackup(
        backup: _backups.length + 1,
        at: DateTime(2026, 12, 23, 21, _backups.length),
        by: 'Sebastian',
        scenes: before.scenes.length,
        blocks: before.blocks.length,
      ),
      source: before,
    ));
    _model = ScriptModel.of(source);
    hasUnpublished = true;
    for (final id in {
      for (final b in before.blocks) b.id,
      for (final b in _model.blocks) b.id,
    }) {
      _lines[id]?.value = _model.block(id);
    }
    _undo.clear();
    _redo.clear();
    _structure();
    notifyListeners();
  }
}
