import 'package:flutter/foundation.dart';

import 'script_ops.dart' show EntryType;
import 'script_source.dart';
import 'story/story_access.dart';

export 'script_ops.dart' show EntryType;

/// Whether what was written has reached the server.
enum SaveState { saved, saving, offline, failed }

/// Somebody else in the same script, and the block they are writing in.
class EditorPresence {
  const EditorPresence({required this.id, required this.name, this.blockId});
  final String id, name;
  final String? blockId;
}

/// Two people changed the same field of a block: [mine] was not taken over.
/// The page keeps showing [mine], also while one goes on writing in it, until
/// `ScriptEditor.resolveConflict` decides.
class EditConflict {
  const EditConflict({
    required this.id,
    required this.mine,
    required this.theirs,
    this.by = '',
    this.byMe = false,
  });
  final String id;

  /// [theirs] is null when the block was deleted meanwhile.
  final SourceBlock mine;
  final SourceBlock? theirs;

  /// Who changed it, empty when that is not known; [byMe] when it was
  /// oneself, on another device or in another window.
  final String by;
  final bool byMe;
}

/// A published state of the script.
class ScriptEdition {
  const ScriptEdition({
    required this.edition,
    required this.at,
    this.by = '',
    this.note = '',
    this.scenes = 0,
    this.blocks = 0,
    this.partial = false,
    this.sceneIds,
  });
  final int edition, scenes, blocks;
  final DateTime at;
  final String by, note;

  /// Only a subset of scenes (or older states of some scenes) was published.
  final bool partial;

  /// Published scene ids for a partial edition; null for a full edition.
  final List<String>? sceneIds;
}

/// What two states of a script differ in, for publishing and the history.
class ScriptDiff {
  const ScriptDiff({
    this.added = const [],
    this.changed = const [],
    this.removed = const [],
    this.moved = const [],
    this.roleIds = const {},
    this.scenes = const [],
    this.roles = const [],
  });
  final List<SourceBlock> added, removed, moved;
  final List<({SourceBlock before, SourceBlock after})> changed;

  /// Scenes that are new, gone (no `after`), renamed or renumbered.
  final List<({SourceScene? before, SourceScene? after})> scenes;

  /// The same for the cast list.
  final List<({SourceRole? before, SourceRole? after})> roles;

  /// The roles whose spoken text differs.
  final Set<String> roleIds;
  bool get isEmpty =>
      added.isEmpty &&
      changed.isEmpty &&
      removed.isEmpty &&
      moved.isEmpty &&
      scenes.isEmpty &&
      roles.isEmpty;
}

/// Recognized from pasted text; see `ScriptEditor.insertParsed`.
class ParsedScript {
  const ParsedScript({
    this.roles = const [],
    this.scenes = const [],
    this.blocks = const [],
    this.unclear = const [],
    this.cast = const [],
    this.acts = const [],
  });

  /// Names that are no role of the script yet.
  final List<String> roles;

  /// Blocks before the first scene heading carry an empty scene id and go
  /// into the scene the text is pasted into.
  final List<SourceScene> scenes;

  /// In these, `roles` holds the names as written, not ids.
  final List<SourceBlock> blocks;

  /// Indexes of [blocks] whose kind or speaker was guessed.
  final List<int> unclear;

  /// Players, microphones and descriptions given with the roles; the names
  /// are as in [roles], the ids are empty.
  final List<SourceRole> cast;

  /// Titles of acts, each with the one of [scenes] it begins with; only from
  /// a file the app has written.
  final List<({String title, String sceneId})> acts;
}

/// A script being written: the seam between the editor's state and its
/// pages. Every edit applies at once, is undoable and saves itself.
///
/// A listener of the editor hears save state, presence, conflicts and undo.
/// Pages listen to [structure] for the order of scenes, blocks and roles and
/// to [block] for a single line, so that typing only rebuilds that line.
abstract interface class ScriptEditor implements Listenable {
  String get productionId;

  /// The script as it stands. Put together anew after a change, so a single
  /// line should read [block] instead.
  ScriptSource get source;

  /// Never published so far.
  bool get isDraft;

  /// The working copy differs from what the ensemble reads.
  bool get hasUnpublished;

  /// The order of everything, kinds and speakers, and all about scenes and
  /// roles (their titles, summaries, names…).
  Listenable get structure;

  /// The notes in the margin ([ScriptSource.notes]).
  Listenable get notes;
  ValueListenable<SourceBlock?> block(String id);

  /// The free text of a scene ([SourceScene.draft]). Typing in it tells only
  /// here and in [drafts]; [structure] hears when the scene becomes free and
  /// when it no longer is.
  ValueListenable<String> draft(String sceneId);

  /// The free text of any scene, for pages that count or list its words.
  Listenable get drafts;

  /// The cards of the story ([ScriptSource.cards]). Pages read them through
  /// `StoryBook` and change them with `StoryEdits`.
  Listenable get cards;
  StoryCard? card(String id);

  /// Which of the story is the member's to see and write. What they have no
  /// right to is not in [source], and writing it changes nothing.
  ValueListenable<StoryAccess> get access;

  SaveState get saveState;
  DateTime? get savedAt;
  List<EditorPresence> get others;
  List<EditConflict> get conflicts;
  void resolveConflict(String blockId, {required bool keepMine});

  bool get canUndo;
  bool get canRedo;

  /// Return the block the change was in, to scroll there.
  String? undo();
  String? redo();

  /// Joins the edits made in [edits] to one step of undo.
  T together<T>(T Function() edits);

  String insertBlock({
    required String sceneId,
    String? after,
    required BlockKind kind,
    List<String> roles = const [],
    String text = '',
  });
  void updateBlock(
    String id, {
    String? text,
    BlockKind? kind,
    List<String>? roles,
    String? microphone,
  });

  /// Splits at [offset] of the text; returns the new block after it.
  String splitBlock(String id, int offset);

  /// Joins the text to the block before; returns that block and where the
  /// joined text begins, or null at the start of a scene.
  ({String id, int offset})? mergeWithPrevious(String id);
  void moveBlocks(List<String> ids, {required String sceneId, String? after});
  void deleteBlocks(List<String> ids);

  /// After [after] or, without it, at the beginning.
  String insertScene({
    String? after,
    String title = '',
    String summary = '',
    String draft = '',
  });

  /// Puts [firstBlockId] and all that follow it in its scene into a new one.
  String splitScene(String firstBlockId, {String title = ''});
  void updateScene(
    String id, {
    String? number,
    String? title,
    String? summary,
    String? setting,
    String? draft,
    SceneStatus? status,
  });
  void moveScene(String id, {String? after});
  void deleteScene(String id);
  void renumberScenes();

  /// Puts a scene aside with its lines, and back into the play after [after]
  /// (without it at the beginning).
  void parkScene(String id);
  void unparkScene(String id, {String? after});

  /// Moves lines into a parked scene for loose lines, added when there is
  /// none; returns that scene.
  String parkBlocks(List<String> ids);

  /// The role called [name], added when there is none (case-insensitive).
  String roleNamed(String name);
  void updateRole(
    String id, {
    String? name,
    String? actor,
    String? microphone,
    String? description,
  });
  void mergeRoles({required String from, required String into});

  /// Only a role without lines, parked ones included.
  void deleteRole(String id);

  /// Pins a note to a block, scene or role; returns its id.
  String addNote({
    required NoteTarget on,
    required String target,
    required String text,
  });
  void updateNote(String id, {String? text, bool? done});
  void deleteNote(String id);

  /// Adds a card with [fields] as in [cardFields]; one that has the [id]
  /// already is changed instead. Returns its id.
  String addCard(
    CardKind kind, {
    String? id,
    Map<String, Object?> fields = const {},
  });
  void updateCard(String id, Map<String, Object?> fields);
  void deleteCard(String id);

  /// The roles to offer for a new line after [blockId], likeliest first.
  List<SourceRole> suggestRoles({required String sceneId, String? after});

  ParsedScript parse(String text);

  /// Adds [parsed] as one step of undo; returns the ids of its blocks. An
  /// empty line [after] gives way to it, and so does a scene without a title
  /// and lines when [parsed] begins with a scene.
  List<String> insertParsed(
    ParsedScript parsed, {
    required String sceneId,
    String? after,
  });

  /// Tells the others where one is writing; null when nowhere.
  void setEditing(String? blockId);

  /// Sends what is waiting; completes when saved or known to be offline.
  Future<void> flush();

  /// The working copy against what the ensemble reads.
  Future<ScriptDiff> unpublishedChanges();
  Future<ScriptEdition> publish({String note = '', List<String>? sceneIds});
  Future<List<ScriptEdition>> editions();
  Future<ScriptSource> edition(int edition);
  ScriptDiff compare(ScriptSource before, ScriptSource after);
  Future<void> restore(int edition);
  void dispose();
}

/// A working copy that was replaced by an older edition; kept by the server
/// for a while.
class ScriptBackup {
  const ScriptBackup({
    required this.backup,
    required this.at,
    this.by = '',
    this.scenes = 0,
    this.blocks = 0,
  });
  final int backup, scenes, blocks;
  final DateTime at;
  final String by;
}

/// An editor that knows more about its script than what is written now.
abstract interface class ScriptEditorHistory {
  /// Somebody deleted the draft at the server. Nothing is saved any more;
  /// what is written stays readable and on this device, to be copied.
  bool get isDeleted;

  /// Whether this account may delete the draft, as far as known.
  bool get canDelete;

  /// The newest first.
  Future<List<ScriptBackup>> backups();
  Future<ScriptSource> backup(int backup);
  Future<void> restoreBackup(int backup);

  /// What roles were called before, by their ids, as far as known.
  Map<String, Set<String>> get formerRoleNames;
}

extension ScriptEditorAccess on ScriptEditor {
  /// Whether the member has the story behind the script.
  bool get hasStory => access.value.hasStory;
}

extension ScriptEditorBackups on ScriptEditor {
  /// Null when there are none to be had from this editor.
  ScriptEditorHistory? get history => switch (this) {
    final ScriptEditorHistory editor => editor,
    _ => null,
  };
}

/// An editor whose server can put free scenes in order.
abstract interface class ScriptEditorStructuring {
  /// Whether that works at the moment; null as long as the member may not have
  /// it done, or the server has not said so yet.
  ValueListenable<bool?> get structuring;
}

extension ScriptEditorStructures on ScriptEditor {
  /// See [ScriptEditorStructuring.structuring]; null for other editors.
  ValueListenable<bool?>? get structuring => switch (this) {
    ScriptEditorStructuring(:final structuring) => structuring,
    _ => null,
  };
}

/// An editor that tracks which scenes are currently published.
abstract interface class ScriptEditorPartial {
  /// The latest published edition number; null while the script is a draft.
  int? get publishedEdition;

  /// The published scene ids while the latest edition is partial; null when
  /// the script is a draft or fully published.
  List<String>? get publishedSceneIds;
}

extension ScriptEditorPublishing on ScriptEditor {
  /// See [ScriptEditorPartial.publishedEdition].
  int? get publishedEdition => switch (this) {
    ScriptEditorPartial(:final publishedEdition) => publishedEdition,
    _ => null,
  };

  /// See [ScriptEditorPartial.publishedSceneIds].
  List<String>? get publishedSceneIds => switch (this) {
    ScriptEditorPartial(:final publishedSceneIds) => publishedSceneIds,
    _ => null,
  };

  /// Whether the latest edition only covers part of the working copy.
  bool get isPartiallyPublished => !isDraft && publishedSceneIds != null;

  /// Distinct playable scenes in the latest partial edition (excluding `~0`).
  int get publishedSceneCount => {
    for (final id in publishedSceneIds ?? const <String>[])
      if (!isPreSceneId(id)) sceneGroupKey(id),
  }.length;

  /// Distinct playable scenes in the working copy (excluding `~0`).
  int get playableSceneCount => {
    for (final s in source.played.scenes)
      if (!isPreSceneId(s.id)) sceneGroupKey(s.id),
  }.length;
}

/// An editor whose server offers on-demand AI assistance for the story owner.
abstract interface class ScriptEditorAi {
  /// Whether AI assistance is currently available; null for non-owners or
  /// before the server has reported it.
  ValueListenable<bool?> get storyAi;
}

extension ScriptEditorStoryAi on ScriptEditor {
  /// See [ScriptEditorAi.storyAi]; null for other editors.
  ValueListenable<bool?>? get storyAi => switch (this) {
    ScriptEditorAi(:final storyAi) => storyAi,
    _ => null,
  };
}

/// An editor whose script others read scene by scene, and remark on.
abstract interface class ScriptEditorRemarks {
  /// Another number after every change of their remarks; null as long as the
  /// member has none to see.
  ValueListenable<int?> get remarksVersion;

  /// Does [work] with the state of the script as it is here. If the server has
  /// a newer one and refuses, that is here before the failure is passed on.
  Future<T> withSeq<T>(Future<T> Function(int seq) work);
}

extension ScriptEditorReview on ScriptEditor {
  /// Null when this editor knows nothing of remarks.
  ValueListenable<int?>? get remarksVersion => switch (this) {
    ScriptEditorRemarks(:final remarksVersion) => remarksVersion,
    _ => null,
  };

  /// See [ScriptEditorRemarks.withSeq]; other editors know no state.
  Future<T> withSeq<T>(Future<T> Function(int? seq) work) => switch (this) {
    final ScriptEditorRemarks editor => editor.withSeq(work),
    _ => work(null),
  };
}

/// A written text outside of the lines that is not in the script: somebody
/// else changed the same field, or what it belonged to is gone. It stays on
/// this device until `ScriptEditorTexts.resolveText` decides.
class TextConflict {
  const TextConflict({
    required this.id,
    required this.type,
    required this.field,
    required this.mine,
    this.theirs,
    this.where = '',
    this.by = '',
    this.entry = '',
  });
  final String id;
  final EntryType type;

  /// The scene, role or card it is about.
  final String entry;

  /// As in the source: `title`, `summary`, `description`…
  final String field;

  /// [theirs] is what the script says now, null when there is no place left
  /// for [mine]: then it can only be read, copied and given up.
  final String mine;
  final String? theirs;

  /// The scene, role or line in words; empty when nobody knows any more.
  final String where;

  /// Who else wrote [theirs]; empty when that is not known.
  final String by;
}

/// An editor that keeps such texts.
abstract interface class ScriptEditorTexts {
  /// While there is a choice, the page goes on showing one's own text in its
  /// field, and what is written there stays part of it.
  List<TextConflict> get textConflicts;

  /// Puts one's own text into the script, or gives it up.
  void resolveText(String id, {required bool keepMine});

  /// Puts [text] into a field that a dialog began with as [from]. If the
  /// script says something else by now, both are kept to choose.
  void writeText(
    EntryType type,
    String id,
    String field,
    String text, {
    required String from,
  });
}

extension ScriptEditorTextConflicts on ScriptEditor {
  /// Whether somebody has to say which of two texts stays, or what becomes
  /// of one without a place.
  bool get hasChoices => conflicts.isNotEmpty || textConflicts.isNotEmpty;

  List<TextConflict> get textConflicts => switch (this) {
    ScriptEditorTexts(:final textConflicts) => textConflicts,
    _ => const [],
  };
  void resolveText(String id, {required bool keepMine}) {
    if (this case final ScriptEditorTexts editor) {
      editor.resolveText(id, keepMine: keepMine);
    }
  }

  /// See [ScriptEditorTexts.writeText].
  void writeText(
    EntryType type,
    String id,
    String field,
    String text, {
    required String from,
  }) {
    if (text == from) return;
    if (this case final ScriptEditorTexts editor) {
      return editor.writeText(type, id, field, text, from: from);
    }
    updateText(type, id, field, text);
  }

  /// The update that belongs to [field].
  void updateText(EntryType type, String id, String field, String text) {
    String? only(String name) => field == name ? text : null;
    switch (type) {
      case EntryType.block:
        updateBlock(id, text: only('text'), microphone: only('microphone'));
      case EntryType.scene:
        updateScene(
          id,
          number: only('number'),
          title: only('title'),
          summary: only('summary'),
          setting: only('setting'),
          draft: only('draft'),
        );
      case EntryType.role:
        updateRole(
          id,
          name: only('name'),
          actor: only('actor'),
          microphone: only('microphone'),
          description: only('description'),
        );
      case EntryType.note:
        updateNote(id, text: only('text'));
      case EntryType.card:
        updateCard(id, {field: text});
    }
  }
}

/// An editor that can say why something did not work.
abstract interface class ScriptEditorProblems {
  String? get problem;
  void dismissProblem();
}

extension ScriptEditorProblem on ScriptEditor {
  /// Why [saveState] is [SaveState.failed], or what else did not work; in
  /// words for the user.
  String? get problem => switch (this) {
    ScriptEditorProblems(:final problem) => problem,
    _ => null,
  };

  /// Clears a [problem] that did not stop saving.
  void dismissProblem() {
    if (this case final ScriptEditorProblems editor) editor.dismissProblem();
  }
}
