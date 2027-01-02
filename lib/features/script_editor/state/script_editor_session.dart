import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../core/app_controller.dart';
import '../../../core/json.dart';
import '../../../data/api_client.dart';
import '../data/script_backend.dart';
import '../domain/scene_numbers.dart';
import '../domain/script_checks.dart';
import '../domain/script_diff.dart';
import '../domain/script_editor.dart';
import '../domain/script_ids.dart';
import '../domain/script_model.dart';
import '../domain/script_ops.dart';
import '../domain/script_parser.dart';
import '../domain/script_source.dart';
import '../domain/story/story_access.dart';
import '../domain/story/story_book.dart';
import 'script_sync.dart';
import 'script_undo.dart';

/// A script that is being written: what the pages see of [ScriptSync], the
/// commands of the editor and undo.
class ScriptEditorSession extends ChangeNotifier
    implements
        ScriptEditor,
        ScriptEditorTexts,
        ScriptEditorProblems,
        ScriptEditorHistory,
        ScriptEditorRemarks,
        ScriptEditorStructuring,
        ScriptEditorPartial,
        ScriptEditorAi {
  ScriptEditorSession._(
    this._backend,
    this.productionId,
    this._me,
    this._clock,
    ScriptTiming timing,
    this._onPublished,
    String title,
  ) {
    _sync = ScriptSync(
      backend: _backend,
      productionId: productionId,
      userId: _me.id,
      title: title,
      timing: timing,
      clock: _clock,
      onChange: _rebuilt,
      onStatus: _tellStatus,
      onForeign: _foreign.note,
      onReload: (before, after) => _foreign.compare(before, after, _model),
    );
  }

  /// Opens the script for the signed-in member; from this device when it was
  /// open before, so also without a connection. Throws an [ApiException]
  /// when it can be had neither here nor there. Whoever asks again while it
  /// is open gets the same session; each has to [dispose] of it.
  static Future<ScriptEditorSession> open(
    AppController controller,
    String productionId,
  ) async {
    final backend = controller.scriptBackend, user = controller.user;
    if (backend == null || user == null) {
      throw const ApiException('Dafür musst du angemeldet sein.');
    }
    final key = (controller, user.id, productionId);
    while (true) {
      // The last one still stores what was open.
      while (_closing[key] != null) {
        await _closing[key];
      }
      final session = await (_open[key] ??= _start(
        key,
        connect(
          backend: backend,
          productionId: productionId,
          me: (id: '${user.personId ?? ''}', name: user.name),
          title: controller.productionById(productionId)?.title ?? '',
          onPublished: () => unawaited(controller.refresh(silent: true)),
        ),
      ));
      if (session._disposed) continue;
      session._users++;
      return session;
    }
  }

  static Future<ScriptEditorSession> _start(
    Object key,
    Future<ScriptEditorSession> opening,
  ) async {
    try {
      final session = await opening;
      session._key = key;
      session._watchVisibility();
      return session;
    } catch (_) {
      unawaited(_open.remove(key));
      rethrow;
    }
  }

  static final _open = <Object, Future<ScriptEditorSession>>{};
  static final _closing = <Object, Future<void>>{};

  /// Opens the script on [backend]; [open] does it for the app.
  static Future<ScriptEditorSession> connect({
    required ScriptBackend backend,
    required String productionId,
    required ({String id, String name}) me,
    String title = '',
    VoidCallback? onPublished,
    DateTime Function()? clock,
    ScriptTiming timing = const ScriptTiming(),
  }) async {
    final session = ScriptEditorSession._(
      backend,
      productionId,
      me,
      clock ?? DateTime.now,
      timing,
      onPublished,
      title,
    );
    await session._sync.load();
    session._ready = true;
    session._status = session._statusNow();
    unawaited(session._sync.sync());
    return session;
  }

  /// Sends what earlier sessions could not, play by play until there is no
  /// connection. A play that is open sends by itself: then nothing happens,
  /// and the answer is false.
  static Future<bool> sendWaiting(AppController controller) async {
    final user = controller.user?.id;
    // Another tab may have sent something meanwhile, or left something.
    await controller.loadUnsentScripts();
    final waiting = controller.unsettledScripts;
    if (waiting.any((id) => _open.containsKey((controller, user, id)))) {
      return false;
    }
    for (final id in waiting) {
      if (controller.user?.id != user) break;
      try {
        final session = await open(controller, id);
        await session.flush();
        final offline = session.saveState == SaveState.offline;
        session.dispose();
        await session.closed;
        if (offline) break;
      } catch (error) {
        // It stays stored for the next time.
        if (error is ApiException && error.retryable) break;
      }
    }
    return true;
  }

  final ScriptBackend _backend;
  final ({String id, String name}) _me;
  final DateTime Function() _clock;
  final VoidCallback? _onPublished;
  late final ScriptSync _sync;
  final _foreign = ForeignChanges();
  Object? _key;
  int _users = 0;
  bool _ready = false, _disposed = false;
  AppLifecycleListener? _lifecycle;

  @override
  final String productionId;

  ScriptModel get _model => _sync.working;

  void _watchVisibility() => _lifecycle = AppLifecycleListener(
    onHide: () => _sync.visible = false,
    onShow: () => _sync.visible = true,
  );

  /// Whether somebody looks at the page: only then others' changes are
  /// fetched. The app going to the background is noticed by itself.
  set visible(bool value) => _sync.visible = value;

  // ------------------------------------------------------------ Listening

  final _structure = _Signal(), _notes = _Signal(), _cards = _Signal();
  final _drafts = _Signal();
  final _lines = <String, _Line>{};
  final _pages = <String, _Page>{};
  ScriptSource? _source;

  @override
  Listenable get structure => _structure;
  @override
  Listenable get notes => _notes;
  @override
  Listenable get cards => _cards;
  @override
  StoryCard? card(String id) => _model.card(id);
  @override
  ValueListenable<StoryAccess> get access => _sync.access;
  @override
  ValueListenable<int?> get remarksVersion => _sync.remarks;
  @override
  ValueListenable<bool?> get structuring => _sync.structuring;
  @override
  ValueListenable<bool?> get storyAi => _sync.ai;
  @override
  ValueListenable<SourceBlock?> block(String id) =>
      _lines[id] ??= _Line(this, id);
  @override
  ValueListenable<String> draft(String sceneId) =>
      _pages[sceneId] ??= _Page(this, sceneId);
  @override
  Listenable get drafts => _drafts;
  @override
  ScriptSource get source => _source ??= _model.source;

  @override
  bool get isDraft => _sync.published == null;
  @override
  int? get publishedEdition => _sync.published?.edition;
  @override
  List<String>? get publishedSceneIds =>
      _sync.published?.partial == true ? _sync.published?.sceneIds : null;
  @override
  bool get hasUnpublished => _sync.hasUnpublished;
  @override
  SaveState get saveState => _sync.state;
  @override
  DateTime? get savedAt => _sync.savedAt;
  @override
  List<EditorPresence> get others => _sync.others;
  @override
  List<EditConflict> get conflicts => _sync.conflicts;
  @override
  List<TextConflict> get textConflicts => _sync.textConflicts;
  @override
  String? get problem => _sync.problem;
  @override
  void dismissProblem() => _sync.dismissNotice();

  late List<Object?> _status;
  List<Object?> _statusNow() => [
    saveState,
    savedAt,
    isDraft,
    publishedEdition,
    isPartiallyPublished,
    publishedSceneIds?.join('\u0000'),
    isDeleted,
    canDelete,
    hasUnpublished,
    canUndo,
    canRedo,
    problem,
    for (final other in others) ...[other.id, other.name, other.blockId],
    for (final conflict in conflicts) ...[
      conflict.id,
      conflict.mine.text,
      conflict.theirs?.rev,
    ],
    for (final text in textConflicts) ...[text.id, text.mine, text.theirs],
  ];

  void _tellStatus() {
    if (!_ready || _disposed) return;
    final now = _statusNow();
    if (listEquals(now, _status)) return;
    _status = now;
    notifyListeners();
  }

  /// The script was put together anew: says so only where it differs.
  void _rebuilt(ScriptModel before) {
    _source = null;
    if (!_ready || _disposed) return;
    final now = _model;
    for (final line in [..._lines.values]) {
      final was = before.block(line.id), is_ = now.block(line.id);
      if (identical(was, is_)) continue;
      if (was == null || is_ == null || !sameContent(was, is_)) line.tell();
    }
    var written = false;
    for (final id in {...before.sceneOrder, ...now.sceneOrder}) {
      if (before.scene(id)?.draft == now.scene(id)?.draft) continue;
      written = true;
      _pages[id]?.tell();
    }
    if (written) _drafts.tell();
    if (_differs(before, now)) {
      _speakers = null;
      _structure.tell();
    }
    final notes = now.noteList;
    if (!listEquals(
      [for (final n in before.noteList) _noteKey(n)],
      [for (final n in notes) _noteKey(n)],
    )) {
      _notes.tell();
    }
    final cards = now.cards.toList(), old = before.cards.toList();
    if (cards.length != old.length ||
        cards.indexed.any((e) => !e.$2.sameAs(old[e.$1]))) {
      _cards.tell();
    }
    _tellStatus();
  }

  static Object _noteKey(SourceNote n) =>
      (n.id, n.target, n.text, n.done, n.byName, n.at);

  static bool _differs(ScriptModel a, ScriptModel b) {
    if (!listEquals(a.sceneOrder, b.sceneOrder)) return true;
    for (final id in a.sceneOrder) {
      if (!sameScene(a.scene(id)!, b.scene(id)!, ofPage: true) ||
          !listEquals(a.linesOf(id), b.linesOf(id))) {
        return true;
      }
    }
    final roles = b.roles.toList();
    if (a.roles.length != roles.length) return true;
    for (final (i, role) in a.roles.indexed) {
      if (!_same(RoleInsert(role), RoleInsert(roles[i]))) return true;
    }
    for (final block in a.blocks) {
      final other = b.block(block.id)!;
      if (!identical(block, other) &&
          (block.kind != other.kind || !listEquals(block.roles, other.roles))) {
        return true;
      }
    }
    return false;
  }

  static bool _same(ScriptOp a, ScriptOp b) {
    final other = b.fields;
    return a.fields.entries.every((e) => sameField(e.value, other[e.key]));
  }

  // -------------------------------------------------------------- Editing

  static const _maxSteps = 500;
  final _undo = <UndoStep>[], _redo = <UndoStep>[];

  /// The line that was written in, added or moved here last.
  ValueListenable<String?> get lastLine => _lastLine;
  final _lastLine = ValueNotifier<String?>(null);

  /// What takes back the edits made so far in [together].
  List<ScriptOp>? _step;
  String? _stepBlock;
  bool _stepScenes = false;
  final _toldLines = <String>{}, _toldDrafts = <String>{};
  bool _toldStructure = false, _toldNotes = false, _toldCards = false;

  /// Applies [op]; only within [_edit].
  OpResult _do(ScriptOp op) {
    final result = _sync.perform(op);
    if (result.changed) {
      _source = null;
      _step!.insertAll(0, result.undo);
      _toldLines.addAll(result.blocks);
      _toldDrafts.addAll(result.drafts);
      _toldStructure |= result.structure;
      _toldNotes |= result.notes;
      _toldCards |= result.cards;
      _stepBlock ??= _blockOf(result.op!);
      _stepScenes |= switch (op) {
        SceneInsert() || SceneMove() || SceneDelete() => true,
        UpdateOp(type: EntryType.scene, :final set) => set.containsKey(
          'parked',
        ),
        _ => false,
      };
    }
    return result;
  }

  String? _blockOf(ScriptOp op) => switch (op) {
    UpdateOp(type: EntryType.block, :final id) => id,
    BlockInsert(:final block) => block.id,
    BlockMove(:final ids) => ids.first,
    _ => null,
  };

  /// Runs [edits] as one step and tells the pages once at the end.
  T _run<T>(T Function() edits, void Function(List<ScriptOp> undo) done) {
    final undo = _step = <ScriptOp>[];
    _stepBlock = null;
    _stepScenes = false;
    try {
      return edits();
    } finally {
      // A draft always counts its scenes through.
      if (_stepScenes && isDraft) draftNumbers(_model).forEach(_do);
      _step = null;
      if (undo.isNotEmpty) done(undo);
      _tell();
      if (_stepBlock case final line?) _lastLine.value = line;
    }
  }

  void _tell() {
    if (_toldStructure) _speakers = null;
    final lines = [..._toldLines], drafts = [..._toldDrafts];
    final structure = _toldStructure, notes = _toldNotes, cards = _toldCards;
    _toldLines.clear();
    _toldDrafts.clear();
    _toldStructure = _toldNotes = _toldCards = false;
    for (final id in lines) {
      _lines[id]?.tell();
    }
    for (final id in drafts) {
      _pages[id]?.tell();
    }
    if (drafts.isNotEmpty) _drafts.tell();
    if (structure) _structure.tell();
    if (notes) _notes.tell();
    if (cards) _cards.tell();
    _tellStatus();
  }

  T _edit<T>(T Function() edits) => _step != null
      ? edits()
      : _run(edits, (undo) {
          if (_onCards(undo) case (final field, final was, final now)?) {
            return _pushTyped(undo, field, was, now);
          }
          _push(_stepOf(undo, _stepBlock)..typing = _begun(undo));
        });

  UndoStep _stepOf(List<ScriptOp> undo, String? blockId) =>
      UndoStep(undo, stamp: _foreign.stamp, blockId: blockId)
        ..written = _writtenOn(undo);

  Map<String, JsonMap> _writtenOn(List<ScriptOp> undo) => {
    for (final op in undo.whereType<CardDelete>())
      op.id: ?_model.card(op.id)?.fields,
  };

  void _push(UndoStep step) {
    _undo.lastOrNull?.typing = null;
    _undo.add(step);
    if (_undo.length > _maxSteps) _undo.removeAt(0);
    _redo.clear();
  }

  @override
  T together<T>(T Function() edits) => _edit(edits);

  /// Changes fields of an entry. A single text goes on in the last step when
  /// that was the same one, a moment ago.
  void _update(EntryType type, String id, Map<String, Object?> fields) {
    final set = {
      for (final e in fields.entries)
        if (e.value != null) e.key: e.value,
    };
    if (set.isEmpty) return;
    final op = UpdateOp(type, id, set: set);
    final typed =
        set.length == 1 &&
        set.values.single is String &&
        !const {'kind', 'status'}.contains(set.keys.single) &&
        cardFields[set.keys.single] != CardFieldKind.choice;
    if (_step != null || !typed) {
      _edit(() => _do(op));
      return;
    }
    _run(() => _do(op), (undo) {
      final change = undo.single as UpdateOp;
      _pushTyped(
        undo,
        '$id/${set.keys.single}',
        change.set.values.single as String,
        change.was.values.single as String,
      );
    });
  }

  /// A step somebody typed: joins the one before while they go on in [field].
  void _pushTyped(List<ScriptOp> undo, String field, String was, String now) {
    final last = _undo.lastOrNull, typing = last?.typing, at = _clock();
    final growing = now.length == was.length ? null : now.length > was.length;
    final length = (now.length - was.length).abs();
    if (typing != null &&
        typing.field == field &&
        at.difference(typing.at) < const Duration(seconds: 2) &&
        (growing == null ||
            typing.growing == null ||
            growing == typing.growing) &&
        !(typing.length >= 25 && _startsWord(was, now))) {
      // Without the card, what is on it is gone as well.
      if (last!.ops.first is CardDelete) {
        last.written = _writtenOn(last.ops);
      } else {
        final written = {for (final op in undo.cast<UpdateOp>()) op.id: op.was};
        last.ops = [
          for (final op in last.ops.cast<UpdateOp>())
            UpdateOp(op.type, op.id, set: op.set, was: written[op.id]!),
        ];
      }
      last.typing = (
        field: field,
        at: at,
        length: typing.length + length,
        growing: growing ?? typing.growing,
      );
      _redo.clear();
      return;
    }
    _push(
      _stepOf(undo, _stepBlock)
        ..typing = (field: field, at: at, length: length, growing: growing),
    );
  }

  /// What was typed on cards, if a step is nothing else: where, and the text
  /// before and after. The same text on several is typed once, like the name
  /// of a folder.
  static (String field, String was, String now)? _onCards(List<ScriptOp> undo) {
    (String, String)? change;
    final fields = <String>[];
    for (final op in undo) {
      if (op is! UpdateOp || op.type != EntryType.card || op.set.length != 1) {
        return null;
      }
      final MapEntry(key: field, value: was) = op.set.entries.single;
      final now = op.was[field];
      if (!_isTyped(field) || was is! String || now is! String) return null;
      if ((change ??= (was, now)) != (was, now)) return null;
      fields.add('${op.id}/$field');
    }
    if (change == null) return null;
    return ((fields..sort()).join(' '), change.$1, change.$2);
  }

  /// A card that came with the first letter typed on it. What follows belongs
  /// to it, or taking it back would leave that letter.
  ({String field, DateTime at, int length, bool? growing})? _begun(
    List<ScriptOp> undo,
  ) {
    if (undo.length != 1 || undo.single is! CardDelete) return null;
    final card = _model.card((undo.single as CardDelete).id);
    final short = [
      for (final MapEntry(key: field, :value) in {...?card?.fields}.entries)
        if (_isTyped(field) &&
            value is String &&
            value.length <= 2 &&
            // The sheet of a role only repeats its name.
            !(field == 'title' && card!.role.isNotEmpty))
          field,
    ];
    return short.length != 1
        ? null
        : (
            field: '${card!.id}/${short.single}',
            at: _clock(),
            length: 1,
            growing: true,
          );
  }

  static bool _isTyped(String field) => switch (cardFields[field]) {
    CardFieldKind.text || CardFieldKind.line => true,
    _ => false,
  };

  /// Whether what was typed begins a new word.
  static bool _startsWord(String was, String now) {
    var start = 0;
    while (start < was.length &&
        start < now.length &&
        was.codeUnitAt(start) == now.codeUnitAt(start)) {
      start++;
    }
    return start > 0 && start < now.length && now[start - 1].trim().isEmpty;
  }

  @override
  bool get canUndo => _undo.isNotEmpty;
  @override
  bool get canRedo => _redo.isNotEmpty;
  @override
  String? undo() => _back(_undo, _redo);
  @override
  String? redo() => _back(_redo, _undo);

  /// Takes back the last step of [from] that others have left anything of.
  String? _back(List<UndoStep> from, List<UndoStep> to) {
    if (_step != null) return null;
    while (from.isNotEmpty) {
      final step = from.removeLast();
      String? at;
      var done = false;
      _run(
        () {
          for (final op in step.ops) {
            final allowed = _foreign.allowed(
              op,
              step.stamp,
              _model,
              step.written,
            );
            if (allowed == null) continue;
            if (allowed is BlockDelete) at ??= _beside(allowed.ids);
            _do(allowed);
          }
          at = _stepBlock ?? at ?? step.blockId;
        },
        (undo) {
          done = true;
          to.add(_stepOf(undo, at));
        },
      );
      if (!done) continue;
      _tellStatus();
      return at != null && _model.block(at!) != null ? at : null;
    }
    _tellStatus();
    return null;
  }

  /// The line that stands where [ids] go away.
  String? _beside(List<String> ids) {
    final block = _model.block(ids.first);
    if (block == null) return null;
    final lines = _model.linesOf(block.sceneId), gone = ids.toSet();
    final index = lines.indexOf(block.id);
    return [
      ...lines.take(index).toList().reversed,
      ...lines.skip(index),
    ].where((id) => !gone.contains(id)).firstOrNull;
  }

  // --------------------------------------------------------------- Blocks

  /// The speakers of a line that is no dialogue for the moment.
  final _speakersOf = <String, List<String>>{};

  @override
  String insertBlock({
    required String sceneId,
    String? after,
    required BlockKind kind,
    List<String> roles = const [],
    String text = '',
  }) {
    final id = newScriptId();
    final block = SourceBlock(
      id: id,
      sceneId: sceneId,
      kind: kind,
      roles: roles,
      text: plainText(text),
    );
    _edit(() => _do(BlockInsert(block, after)));
    return id;
  }

  @override
  void updateBlock(
    String id, {
    String? text,
    BlockKind? kind,
    List<String>? roles,
    String? microphone,
  }) {
    final block = _model.block(id);
    if (block == null) return;
    if (kind != null && kind != block.kind) {
      if (block.roles.isNotEmpty) _speakersOf[id] = block.roles;
      if (kind == BlockKind.dialogue) {
        roles ??= _speakersOf[id]
            ?.where((role) => _model.role(role) != null)
            .toList();
      }
    }
    _update(EntryType.block, id, {
      'text': text == null ? null : plainText(text),
      'kind': kind?.name,
      'roles': roles,
      'microphone': microphone == null
          ? null
          : plainText(microphone, line: true),
    });
  }

  @override
  String splitBlock(String id, int offset) => _edit(() {
    final block = _model.block(id);
    if (block == null) return id;
    final text = block.text, at = offset.clamp(0, text.length);
    final next = block.copyWith(text: text.substring(at).trimLeft());
    final newId = newScriptId();
    _do(
      UpdateOp(
        EntryType.block,
        id,
        set: {'text': text.substring(0, at).trimRight()},
      ),
    );
    _do(
      BlockInsert(
        SourceBlock(
          id: newId,
          sceneId: next.sceneId,
          kind: next.kind,
          roles: next.roles,
          text: next.text,
          microphone: next.microphone,
        ),
        id,
      ),
    );
    return newId;
  });

  @override
  ({String id, int offset})? mergeWithPrevious(String id) {
    final block = _model.block(id);
    final before = block == null ? null : _model.blockBefore(id);
    if (before == null) return null;
    final first = _model.block(before)!.text, second = block!.text;
    return _edit(() {
      if (first.isEmpty && second.isNotEmpty) {
        _do(BlockDelete([before]));
        return (id: id, offset: 0);
      }
      final joint =
          second.isEmpty || first.endsWith(' ') || first.endsWith('\n')
          ? ''
          : ' ';
      if (second.isNotEmpty) {
        _do(
          UpdateOp(
            EntryType.block,
            before,
            set: {'text': '$first$joint$second'},
          ),
        );
      }
      _do(BlockDelete([id]));
      return (id: before, offset: first.length + joint.length);
    });
  }

  @override
  void moveBlocks(List<String> ids, {required String sceneId, String? after}) {
    if (ids.isNotEmpty) _edit(() => _do(BlockMove(ids, sceneId, after)));
  }

  @override
  void deleteBlocks(List<String> ids) {
    if (ids.isNotEmpty) _edit(() => _do(BlockDelete(ids)));
  }

  // --------------------------------------------------------------- Scenes

  String _newScene() => newSceneId(_model.knowsScene);

  /// The number of a scene put behind [after]. A draft counts by itself.
  String _numberAfter(String? after, {String? except}) {
    if (isDraft) return '';
    final played = _model.playedScenes.where((id) => id != except).toList();
    final index = after == null
        ? 0
        : played.contains(after)
        ? played.indexOf(after) + 1
        : played.length;
    return sceneNumberAt([
      for (final id in played) _model.scene(id)!.number,
    ], index);
  }

  @override
  String insertScene({
    String? after,
    String title = '',
    String summary = '',
    String draft = '',
  }) {
    final id = _newScene();
    final scene = SourceScene(
      id: id,
      number: _numberAfter(after),
      title: plainText(title, line: true),
      summary: plainText(summary),
      draft: plainText(draft),
    );
    _edit(() => _do(SceneInsert(scene, after)));
    return id;
  }

  @override
  String splitScene(String firstBlockId, {String title = ''}) => _edit(() {
    final sceneId = _model.block(firstBlockId)?.sceneId;
    if (sceneId == null) return insertScene(title: title);
    final lines = [..._model.linesOf(sceneId)];
    final id = _newScene(), parked = _model.scene(sceneId)!.parked;
    _do(
      SceneInsert(
        SourceScene(
          id: id,
          number: parked ? '' : _numberAfter(sceneId),
          title: plainText(title, line: true),
          parked: parked,
        ),
        sceneId,
      ),
    );
    _do(BlockMove(lines.sublist(lines.indexOf(firstBlockId)), id, null));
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
    'number': number == null ? null : plainText(number, line: true),
    'title': title == null ? null : plainText(title, line: true),
    'summary': summary == null ? null : plainText(summary),
    'setting': setting == null ? null : plainText(setting),
    'draft': draft == null ? null : plainText(draft),
    'status': status?.toJson(),
  });

  @override
  void moveScene(String id, {String? after}) =>
      _edit(() => _do(SceneMove(id, after)));
  @override
  void deleteScene(String id) => _edit(() => _do(SceneDelete(id)));
  @override
  void renumberScenes() => _edit(() => _do(const SceneRenumber()));

  @override
  void parkScene(String id) => _edit(
    () => _do(UpdateOp(EntryType.scene, id, set: const {'parked': true})),
  );

  @override
  void unparkScene(String id, {String? after}) => _edit(() {
    if (_model.scene(id)?.parked != true) return;
    final number = _numberAfter(after, except: id);
    _do(
      UpdateOp(
        EntryType.scene,
        id,
        set: {'parked': false, if (number.isNotEmpty) 'number': number},
      ),
    );
    _do(SceneMove(id, after));
  });

  /// Where loose lines go. Two who add it at the same time get two of them;
  /// from then on the first is used.
  static const looseTitle = 'Lose Zeilen';

  @override
  String parkBlocks(List<String> ids) => _edit(() {
    final known = _model.sceneOrder.where((id) {
      final scene = _model.scene(id)!;
      return scene.parked && scene.title == looseTitle;
    }).firstOrNull;
    final id = known ?? _newScene();
    if (known == null) {
      final last = _model.sceneOrder.lastOrNull;
      _do(
        SceneInsert(
          SourceScene(id: id, number: '', title: looseTitle, parked: true),
          last,
        ),
      );
    }
    moveBlocks(ids, sceneId: id, after: _model.linesOf(id).lastOrNull);
    return id;
  });

  // ---------------------------------------------------------------- Roles

  @override
  String roleNamed(String name) {
    final known = _model.named(name);
    if (known != null) return known.id;
    final id = newScriptId();
    _edit(() => _do(RoleInsert(SourceRole(id: id, name: roleName(name)))));
    return id;
  }

  @override
  void updateRole(
    String id, {
    String? name,
    String? actor,
    String? microphone,
    String? description,
  }) {
    if (name != null) {
      final taken = _model.named(name, except: id);
      if (taken != null) {
        _sync.say('Die Rolle „${taken.name}“ gibt es schon.');
        name = null;
      } else if (roleName(name).isEmpty) {
        name = null;
      }
    }
    _update(EntryType.role, id, {
      'name': name == null ? null : roleName(name),
      'actor': actor == null ? null : plainText(actor, line: true),
      'microphone': microphone == null
          ? null
          : plainText(microphone, line: true),
      'description': description == null ? null : plainText(description),
    });
  }

  @override
  void mergeRoles({required String from, required String into}) =>
      _edit(() => _do(RoleMerge(from, into)));
  @override
  void deleteRole(String id) => _edit(() => _do(RoleDelete(id)));

  /// How many lines each role speaks, in all scenes that are played.
  Map<String, int>? _speakers;
  Map<String, int> _countSpeakers() {
    final counts = <String, int>{};
    for (final scene in _model.playedScenes) {
      for (final id in _model.linesOf(scene)) {
        for (final role in _model.block(id)!.roles) {
          counts[role] = (counts[role] ?? 0) + 1;
        }
      }
    }
    return counts;
  }

  @override
  List<SourceRole> suggestRoles({required String sceneId, String? after}) {
    final lines = _model.linesOf(sceneId);
    final index = after == null ? 0 : lines.indexOf(after) + 1;
    List<String> speakers(Iterable<String> ids) =>
        {for (final id in ids) ...?_model.block(id)?.roles}.toList();
    final before = lines.take(index).toList().reversed;
    final last =
        before
            .map((id) => _model.block(id)!.roles)
            .where((roles) => roles.isNotEmpty)
            .firstOrNull ??
        const <String>[];
    final recent = speakers(before);
    final counts = _speakers ??= _countSpeakers();
    final rest = [for (final role in _model.roles) role.id];
    final position = {for (final (i, id) in rest.indexed) id: i};
    rest.sort((a, b) {
      final more = (counts[b] ?? 0).compareTo(counts[a] ?? 0);
      return more != 0 ? more : position[a]!.compareTo(position[b]!);
    });
    final likely = {...recent, ...speakers(lines.skip(index)), ...rest};
    // Whoever spoke last hardly answers themselves.
    final other = likely.where((role) => !last.contains(role)).firstOrNull;
    return [
      for (final id in {?other, ...likely}) ?_model.role(id),
    ];
  }

  // ---------------------------------------------------------------- Notes

  @override
  String addNote({
    required NoteTarget on,
    required String target,
    required String text,
  }) {
    final note = SourceNote(
      id: newScriptId(),
      on: on,
      target: target,
      text: plainText(text),
      byId: _me.id,
      byName: _me.name,
      at: _clock(),
    );
    final result = _edit(() => _do(NoteInsert(note)));
    // Deleted while the note was being written.
    if (!result.changed) {
      _sync.keep(
        EntryType.note,
        note.id,
        'text',
        note.text,
        entry: note.toJson(),
      );
    }
    return note.id;
  }

  @override
  void updateNote(String id, {String? text, bool? done}) => _update(
    EntryType.note,
    id,
    {'text': text == null ? null : plainText(text), 'done': done},
  );
  @override
  void deleteNote(String id) => _edit(() => _do(NoteDelete(id)));

  // ---------------------------------------------------------------- Story

  /// [fields] as the server takes them: for a wrong type it refuses whatever
  /// else is on its way at that moment.
  static JsonMap _cardFields(Map<String, Object?> fields) {
    assert(
      fields.keys.every(cardFields.containsKey),
      'Not a field of a card: $fields',
    );
    return plainCardFields({
      for (final MapEntry(key: field, :value) in fields.entries)
        if (value != null && cardFields.containsKey(field))
          field: switch (cardFields[field]) {
            CardFieldKind.choice => '$value',
            CardFieldKind.flag => value == true,
            _ => value,
          },
    });
  }

  /// Nothing of a kind only newer apps know.
  bool _mayWrite(CardKind? kind) =>
      hasStory && kind != null && kind != CardKind.other;

  @override
  String addCard(
    CardKind kind, {
    String? id,
    Map<String, Object?> fields = const {},
  }) {
    final card = StoryCard.of(
      kind,
      id: id ?? newScriptId(),
      fields: _cardFields(fields),
    );
    if (_model.card(card.id) != null) {
      updateCard(card.id, fields);
    } else if (_mayWrite(kind)) {
      _edit(() => _do(CardInsert(card)));
    }
    return card.id;
  }

  @override
  void updateCard(String id, Map<String, Object?> fields) {
    if (!_mayWrite(_model.card(id)?.kind)) return;
    _update(EntryType.card, id, _cardFields(fields));
  }

  @override
  void deleteCard(String id) {
    if (!_mayWrite(_model.card(id)?.kind)) return;
    _edit(() => _do(CardDelete(id)));
  }

  // -------------------------------------------------------------- Pasting

  @override
  ParsedScript parse(String text) =>
      parseScript(text, roles: _model.roles.toList());

  @override
  List<String> insertParsed(
    ParsedScript parsed, {
    required String sceneId,
    String? after,
  }) => _edit(() {
    if (_model.scene(sceneId) == null) {
      // Deleted while the text was looked through.
      final last = _model.playedScenes.lastOrNull;
      return insertParsed(parsed, sceneId: insertScene(after: last));
    }
    final roles = <String, String>{};
    String role(String name) => roles[name] ??= roleNamed(name);
    parsed.roles.forEach(role);
    for (final given in parsed.cast) {
      if (roleName(given.name).isEmpty) continue;
      final known = _model.role(role(given.name));
      if (known == null) continue;
      final set = {
        if (known.actor.isEmpty && given.actor.isNotEmpty) 'actor': given.actor,
        if (known.microphone.isEmpty && given.microphone.isNotEmpty)
          'microphone': given.microphone,
        if (known.description.isEmpty && given.description.isNotEmpty)
          'description': given.description,
      };
      if (set.isNotEmpty) _do(UpdateOp(EntryType.role, known.id, set: set));
    }

    var anchor = after;
    final blank = after == null ? null : _model.block(after);
    if (blank != null &&
        blank.text.trim().isEmpty &&
        (parsed.blocks.isNotEmpty || parsed.scenes.isNotEmpty)) {
      anchor = _model.blockBefore(blank.id);
      _do(BlockDelete([blank.id]));
    }

    final byScene = <String, List<SourceBlock>>{};
    for (final block in parsed.blocks) {
      (byScene[block.sceneId] ??= []).add(block);
    }
    final ids = <String>[];
    void insert(String from, String to, String? after) {
      for (final block in byScene[from] ?? const <SourceBlock>[]) {
        final id = newScriptId();
        _do(
          BlockInsert(
            SourceBlock(
              id: id,
              sceneId: to,
              kind: block.kind,
              roles: [for (final name in block.roles) role(name)],
              text: plainText(block.text),
              microphone: plainText(block.microphone, line: true),
            ),
            after,
          ),
        );
        ids.add(after = id);
      }
    }

    final into = _model.scene(sceneId), starts = <String, String>{};
    var here = sceneId;
    if (into!.isFree && byScene.containsKey('')) {
      // Nobody would see lines beneath the free text.
      here = _newScene();
      _do(
        SceneInsert(
          SourceScene(
            id: here,
            number: into.parked ? '' : _numberAfter(sceneId),
            parked: into.parked,
          ),
          sceneId,
        ),
      );
      insert('', here, null);
    } else {
      insert('', sceneId, anchor);
    }
    final begun = {for (final act in StoryBook.of(source).acts) act.scene};
    for (final (i, scene) in parsed.scenes.indexed) {
      final takesOver =
          i == 0 &&
          !into.isFree &&
          (into.parked || !scene.parked) &&
          into.title.trim().isEmpty &&
          _model.linesOf(sceneId).isEmpty;
      // A draft counts for itself; only 'Prolog' or '10.5' has to be kept.
      final number =
          scene.number.isEmpty ||
              isDraft && int.tryParse(scene.number) != null ||
              _model.playedScenes.any(
                (id) => _model.scene(id)!.number == scene.number,
              )
          ? ''
          : scene.number;
      if (takesOver) {
        final set = {
          if (scene.title.isNotEmpty) 'title': scene.title,
          if (number.isNotEmpty && !into.parked) 'number': number,
          if (scene.summary.isNotEmpty && into.summary.isEmpty)
            'summary': scene.summary,
          if (scene.setting.isNotEmpty && into.setting.isEmpty)
            'setting': scene.setting,
        };
        if (set.isNotEmpty) _do(UpdateOp(EntryType.scene, sceneId, set: set));
      } else {
        final id = _newScene();
        final parked = scene.parked || into.parked;
        _do(
          SceneInsert(
            SourceScene(
              id: id,
              number: parked
                  ? ''
                  : number.isEmpty
                  ? _numberAfter(here)
                  : number,
              title: scene.title,
              summary: scene.summary,
              setting: scene.setting,
              parked: parked,
            ),
            here,
          ),
        );
        here = id;
      }
      starts[scene.id] = here;
      insert(scene.id, here, null);
    }
    // Only in one's own story: a card would begin one.
    if (access.value.isOwner) {
      for (final (:title, :sceneId) in parsed.acts) {
        final scene = starts[sceneId];
        if (scene != null &&
            !begun.contains(scene) &&
            _model.scene(scene)?.parked == false) {
          addCard(CardKind.act, fields: {'title': title, 'scene': scene});
        }
      }
    }
    return ids;
  });

  // ------------------------------------------------------------- Together

  @override
  void resolveConflict(String blockId, {required bool keepMine}) =>
      _sync.resolve(blockId, keepMine: keepMine);
  @override
  void resolveText(String id, {required bool keepMine}) =>
      _sync.resolveText(id, keepMine: keepMine);

  @override
  void writeText(
    EntryType type,
    String id,
    String field,
    String text, {
    required String from,
  }) {
    final now = _model.entry(type, id)?[field];
    bool goesOn(String from) => sameForServer(field, now, from);
    if (now != null &&
        (goesOn(from) ||
            goesOn(plainText(from)) ||
            goesOn(plainText(from, line: true)))) {
      return updateText(type, id, field, text);
    }
    _sync.keep(type, id, field, plainText(text));
  }

  @override
  void setEditing(String? blockId) {
    if (_disposed) return;
    _undo.lastOrNull?.typing = null;
    _sync.editing = blockId;
  }

  @override
  Future<void> flush() => _sync.flush();

  // ----------------------------------------------------------- Publishing

  String get _path =>
      '/productions/${Uri.encodeComponent(productionId)}/script';

  @override
  Future<ScriptDiff> unpublishedChanges() async {
    await flush();
    final published = _sync.published;
    final before = published == null
        ? ScriptSource(productionId: productionId)
        : await edition(published.edition);
    final diff = diffScripts(before, source);
    if (diff.isEmpty && published != null) _sync.nothingUnpublished();
    return diff;
  }

  /// Before the whole script is published or replaced, all of it has to be
  /// at the server.
  Future<void> _settle() async {
    await flush();
    switch (saveState) {
      case SaveState.offline:
        throw const ApiException('Dafür brauchst du eine Verbindung.');
      case SaveState.failed:
        throw ApiException(problem ?? 'Speichern fehlgeschlagen.');
      default:
    }
    if (conflicts.isNotEmpty ||
        // The ensemble does not see the story.
        textConflicts.any(
          (t) => t.theirs != null && t.type != EntryType.card,
        )) {
      throw const ApiException(
        'An einer Stelle habt ihr zu zweit geschrieben. Entscheide zuerst, '
        'welcher Text gilt.',
        code: 'conflict',
      );
    }
  }

  Future<JsonMap> _post(String what, JsonMap body) => withSeq(
    (_) => _backend.request('$_path/$what', method: 'POST', body: body),
  );

  @override
  Future<T> withSeq<T>(Future<T> Function(int seq) work) async {
    try {
      return await work(_sync.seq);
    } on ApiException catch (error) {
      // Somebody was faster: show the new state before the next attempt.
      if (error.code == 'version_conflict') await _sync.fetch();
      rethrow;
    }
  }

  @override
  Future<ScriptEdition> publish({
    String note = '',
    List<String>? sceneIds,
  }) async {
    await _settle();
    final selected = sceneIds?.toSet();
    final silent = linesWithoutRole(source, sceneIds: selected).length;
    if (silent > 0) {
      throw ApiException(
        silent == 1
            ? 'Bei einer Zeile Sprechtext fehlt die Rolle.'
            : 'Bei $silent Zeilen Sprechtext fehlt die Rolle.',
        statusCode: 409,
        code: 'missing_role',
      );
    }
    final seq = _sync.seq, played = source.played;
    final trimmed = note.trim();
    final answer = sceneIds == null
        ? await _post('publish', {'seq': seq, 'note': trimmed})
        : await _post('publishscenes', {
            'seq': seq,
            'note': trimmed,
            'sceneIds': sceneIds,
          });
    final partial = answer['partial'] == true;
    final publishedIds = partial && answer['sceneIds'] is List
        ? List<String>.unmodifiable([
            for (final id in jsonList(answer['sceneIds'])) textValue(id),
          ])
        : null;
    final publishedScenes = publishedIds == null
        ? played.scenes.length
        : {
            for (final id in publishedIds)
              if (!isPreSceneId(id)) sceneGroupKey(id),
          }.length;
    final publishedBlocks = publishedIds == null
        ? played.blocks.length
        : played.blocks
              .where((b) => publishedIds.contains(b.sceneId))
              .length;
    final edition = ScriptEdition(
      edition: intValue(answer['edition']),
      at: _clock(),
      by: _me.name,
      note: trimmed,
      scenes: publishedScenes,
      blocks: publishedBlocks,
      partial: partial,
      sceneIds: publishedIds,
    );
    final before = _sync.published;
    if (edition.edition != before?.edition ||
        partial != (before?.partial ?? false) ||
        !listEquals(publishedIds, before?.sceneIds)) {
      _sync.nowPublished((
        edition: edition.edition,
        seq: partial ? 0 : seq,
        at: edition.at,
        by: edition.by,
        note: edition.note,
        partial: partial,
        sceneIds: publishedIds,
      ));
    }
    _onPublished?.call();
    return edition;
  }

  @override
  Future<List<ScriptEdition>> editions() async {
    final answer = await _backend.request('$_path/editions');
    return [
      for (final e in jsonList(answer['editions']).map(jsonMap))
        ScriptEdition(
          edition: intValue(e['edition']),
          at: dateValue(e['at'])?.toLocal() ?? _clock(),
          by: textValue(jsonMap(e['by'])['name']),
          note: textValue(e['note']),
          scenes: intValue(e['scenes']),
          blocks: intValue(e['blocks']),
          partial: e['partial'] == true,
          sceneIds: e['sceneIds'] is List
              ? List<String>.unmodifiable([
                  for (final id in jsonList(e['sceneIds'])) textValue(id),
                ])
              : null,
        ),
    ];
  }

  @override
  Future<ScriptSource> edition(int edition) => _version('editions/$edition');

  Future<ScriptSource> _version(String what) async {
    final answer = await _backend.request('$_path/$what');
    final source = ScriptSource.fromJson(jsonMap(answer['source']));
    _sync.learnNames(source.roles);
    return source;
  }

  @override
  Future<List<ScriptBackup>> backups() async {
    final answer = await _backend.request('$_path/editions');
    return [
      for (final e in jsonList(answer['backups']).map(jsonMap))
        ScriptBackup(
          backup: intValue(e['backup']),
          at: dateValue(e['at'])?.toLocal() ?? _clock(),
          by: textValue(jsonMap(e['by'])['name']),
          scenes: intValue(e['scenes']),
          blocks: intValue(e['blocks']),
        ),
    ];
  }

  @override
  Future<ScriptSource> backup(int backup) => _version('backups/$backup');
  @override
  Map<String, Set<String>> get formerRoleNames => _sync.formerNames;
  @override
  bool get isDeleted => _sync.isGone;
  @override
  bool get canDelete => isDraft && _sync.canDelete;

  @override
  ScriptDiff compare(ScriptSource before, ScriptSource after) =>
      diffScripts(before, after);

  @override
  Future<void> restore(int edition) => _restore({'edition': edition});
  @override
  Future<void> restoreBackup(int backup) => _restore({'backup': backup});

  Future<void> _restore(JsonMap which) async {
    await _settle();
    final answer = await _post('restore', {...which, 'seq': _sync.seq});
    _undo.clear();
    _redo.clear();
    _sync.replaced(answer);
  }

  Future<void>? _closed;

  /// Completes when everything is stored after [dispose].
  @visibleForTesting
  Future<void> get closed => _closed ?? Future.value();

  @override
  void dispose() {
    if (_disposed || --_users > 0) return;
    _disposed = true;
    _lifecycle?.dispose();
    final key = _key, closed = _closed = _sync.close();
    if (key != null) {
      _open.remove(key);
      _closing[key] = closed.whenComplete(() {
        // Returned, it would wait for itself.
        unawaited(_closing.remove(key));
      });
    }
    super.dispose();
  }
}

class _Signal extends ChangeNotifier {
  void tell() => notifyListeners();
}

/// One line as its page sees it.
class _Line extends _Signal implements ValueListenable<SourceBlock?> {
  _Line(this._session, this.id);
  final ScriptEditorSession _session;
  final String id;
  @override
  SourceBlock? get value => _session._model.block(id);
}

/// The free text of a scene as its page sees it.
class _Page extends _Signal implements ValueListenable<String> {
  _Page(this._session, this.id);
  final ScriptEditorSession _session;
  final String id;
  @override
  String get value => _session._model.scene(id)?.draft ?? '';
}
