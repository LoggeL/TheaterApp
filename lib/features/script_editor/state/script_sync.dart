import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../core/json.dart';
import '../../../data/api_client.dart';
import '../data/script_backend.dart';
import '../domain/script_diff.dart';
import '../domain/script_editor.dart';
import '../domain/script_ids.dart';
import '../domain/script_model.dart';
import '../domain/script_ops.dart';
import '../domain/script_source.dart';
import '../domain/story/story_access.dart';
import '../domain/story/story_card.dart';
import '../domain/story/story_words.dart';
import '../domain/unsent_text.dart';

/// How long the editor waits for what.
class ScriptTiming {
  const ScriptTiming({
    this.save = const Duration(seconds: 1),
    this.saveAtLatest = const Duration(seconds: 5),
    this.store = const Duration(milliseconds: 300),
    this.poll = const Duration(seconds: 3),
    this.retryAtMost = const Duration(seconds: 30),
    this.retryRefused = const Duration(minutes: 1),
    this.takeOver = const Duration(minutes: 1),
  });

  /// After the last keystroke, and in the midst of writing.
  final Duration save, saveAtLatest;

  /// Until what was typed is stored on this device.
  final Duration store;

  /// Between two looks for the changes of others.
  final Duration poll;

  /// The longest pause without a connection, and after a refusal.
  final Duration retryAtMost, retryRefused;

  /// Between two looks for what other sessions left behind.
  final Duration takeOver;
}

/// The published edition a working copy is measured against.
typedef Published = ({
  int edition,
  int seq,
  DateTime? at,
  String by,
  String note,
  bool partial,
  List<String>? sceneIds,
});

/// Changes on their way under a fixed id: sent again after a lost answer, the
/// server only repeats what came of them.
typedef _Batch = ({String id, int base, List<ScriptOp> ops});

/// What one wrote in a block against a change of somebody else.
class _Held {
  _Held({required this.set, required this.mine, this.after});

  /// The fields that stay as they are here.
  JsonMap set;
  SourceBlock mine;

  /// Where it stood, when it was read from storage.
  String? after;
}

/// A text outside of the lines, or without a line of its own, that was not
/// taken over; see [TextConflict].
class _Text {
  _Text({
    required this.type,
    required this.entry,
    required this.field,
    required this.mine,
    this.where = '',
    this.shown = false,
    this.kind,
  });
  _Text.fromJson(JsonMap json)
    : type = EntryType.values.byName(textValue(json['type'])),
      entry = textValue(json['entry']),
      field = textValue(json['field']),
      mine = textValue(json['mine']),
      where = textValue(json['where']),
      shown = json['shown'] == true,
      kind = json['kind'] == null ? null : CardKind.parse(json['kind']);
  JsonMap toJson() => {
    'type': type.name,
    'entry': entry,
    'field': field,
    'mine': mine,
    'where': where,
    'shown': shown,
    'kind': ?kind?.name,
  };

  final String id = newScriptId();
  final EntryType type;
  final String entry, field;
  String mine;

  /// As long as the script knew it.
  String where;

  /// The page shows it in its field, where one may go on writing.
  bool shown;

  /// Of a card: what its fields are called depends on it.
  final CardKind? kind;

  bool isAt(EntryType type, String entry, String field) =>
      this.type == type && this.entry == entry && this.field == field;
}

/// An entry that was deleted here, or went into another role.
class _Removed {
  _Removed({
    required JsonMap base,
    required this.since,
    required this.known,
    this.deleted = false,
    JsonMap theirs = const {},
  }) : base = {...base},
       theirs = {...theirs};
  factory _Removed.fromJson(JsonMap json) => _Removed(
    base: jsonMap(json['base']),
    since: intValue(json['since']),
    known: intValue(json['known'] ?? json['since']),
    theirs: jsonMap(json['theirs']),
  );
  JsonMap toJson() => {
    'base': base,
    'since': since,
    'known': known,
    'theirs': theirs,
  };

  /// As the server had it then, with what was still to come from here.
  final JsonMap base;

  /// The state up to which [theirs] is complete.
  int since;

  /// How far the script was known when it was deleted.
  final int known;

  /// Whoever deleted it gave up what they wrote there.
  final bool deleted;

  /// What others have written there since, by field.
  final JsonMap theirs;

  /// It was put back as [mine] and is [now] like this, but the next own copy
  /// is still one of [mine]: what the server knew better is news to it.
  void follow(EntryType type, JsonMap mine, JsonMap now, int seq) {
    for (final field in now.keys) {
      if (!ScriptSync._isKept(type, field)) continue;
      if (!sameForServer(field, now[field], mine[field])) {
        theirs[field] = now[field];
      } else if (!sameField(theirs[field], mine[field])) {
        base[field] = mine[field];
      }
    }
    since = seq;
  }
}

/// Keeps a script in step with the server.
///
/// What is shown is always: the state the server confirmed, then the batches
/// on their way, then what has not been sent, then what is held back because
/// of a conflict. Changes of others go beneath one's own by putting the whole
/// thing together again; one's own typing only touches its line.
class ScriptSync {
  ScriptSync({
    required this.backend,
    required this.productionId,
    this.userId = '',
    this.title = '',
    required this.onChange,
    required this.onStatus,
    required this.onForeign,
    required this.onReload,
    this.timing = const ScriptTiming(),
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;

  final ScriptBackend backend;
  final String productionId;

  /// Whose changes these are.
  final String userId;

  /// What the play is called, for when it is gone.
  String title;
  final ScriptTiming timing;
  final DateTime Function() clock;

  /// The script was put together anew; [ScriptModel] is what it was before.
  final void Function(ScriptModel before) onChange;
  final void Function() onStatus;

  /// An op of somebody else, before [onChange].
  final void Function(ScriptOp op) onForeign;

  /// The confirmed state was loaded anew, before [onChange]; what others did
  /// meanwhile has to be read from the difference.
  final void Function(ScriptModel before, ScriptModel after) onReload;

  late ScriptModel _confirmed;
  late ScriptModel working;

  /// Goes out one after the other. More than one only after taking over from
  /// a session that did not know whether its own had arrived.
  final _batches = <_Batch>[];
  List<ScriptOp> _pending = [];
  final _held = <String, _Held>{};
  final _texts = <_Text>[];

  final _removed = <(EntryType, String), _Removed>{};

  /// By scene, the lines that went when it was deleted here, although nobody
  /// here had seen them: somebody else had just written them. They come back
  /// with it.
  final _swept = <String, List<BlockInsert>>{};

  /// How far the script was known here when a scene was made free, until the
  /// server has its text: what others did to the lines since then, only the
  /// server can put into it. Goes on as long as they did nothing there.
  final _freed = <String, int>{};

  /// The same of the free texts that were put into lines here, or away, by
  /// scene and text. When undo or redo brings one back, it is as old as that.
  final _pages = <(String, String), int>{};

  /// Who else changed or deleted an entry last, as far as this session saw.
  final _by = <(EntryType, String), ({String id, String name})>{};

  /// Own roles somebody else had added first, and theirs.
  final _aliases = <String, String>{};
  final _refused = <String, int>{};

  /// What roles were called before, by their ids.
  final _formerNames = <String, Set<String>>{};

  /// The confirmed batches since the source was stored.
  List<JsonMap> _log = [];
  int _logged = 0;

  /// Which of [_log] says the free text of a scene.
  final _drafted = <String, int>{};
  Published? published;
  int _relevantSeq = 0;
  List<EditorPresence> others = const [];
  DateTime? savedAt;
  String? _failure, _notice;

  /// The copy on this device was given up; the next one is a whole one.
  bool _forgotten = false;
  bool _stale = false, _offline = false, _failed = false;

  /// The script was deleted at the server: there is nothing to try again.
  bool isGone = false;
  bool canDelete = false;

  /// What the server lets the member see of the story.
  final access = ValueNotifier(StoryAccess.none);

  /// See [ScriptEditorRemarks.remarksVersion].
  final remarks = ValueNotifier<int?>(null);

  /// See [ScriptEditorStructuring.structuring].
  final structuring = ValueNotifier<bool?>(null);

  /// See [ScriptEditorAi.storyAi].
  final ai = ValueNotifier<bool?>(null);
  bool _due = false, _pollDue = false, _visible = true, _closed = false;
  int _attempts = 0, _limit = _maxOps;
  bool _limitReached = false;
  DateTime? _firstUnsent;
  Duration? _retryAfter;
  Timer? _saveTimer, _storeTimer, _pollTimer;
  Future<void>? _running;
  Future<void> _storing = Future.value();

  /// The server takes more; this much still gets through a poor connection.
  static const _maxOps = 1500, _maxCharacters = 1024 * 1024;

  String get _path =>
      '/productions/${Uri.encodeComponent(productionId)}/script';
  String get _sourceKey => scriptCopyKey(productionId);
  String get _logKey => scriptLogKey(productionId);

  final _session = newScriptId();
  late final _openKey = UnsentKind.open.key(productionId, _session);
  late final _lostKey = UnsentKind.lost.key(productionId, _session);

  /// Ends the sign that this session is alive.
  void Function()? _release;

  /// Records of others that are part of this session now, as they were read,
  /// and what lets go of each once this one's own is stored.
  final _taken = <String, ({String record, void Function() release})>{};
  DateTime? _lastLook;

  /// An empty play opens with a first scene and a line to write in. As long
  /// as nothing is in them they are only here: nobody has written anything
  /// yet, and the server is not to say that somebody did.
  bool _onlyRoom = false;

  bool get _isOnlyRoom =>
      _batches.isEmpty &&
      _confirmed.sceneOrder.isEmpty &&
      _saysNothing(_confirmed) &&
      _saysNothing(working);

  static bool _saysNothing(ScriptModel play) =>
      play.sceneOrder.length <= 1 &&
      play.roles.isEmpty &&
      play.cards.isEmpty &&
      play.noteList.isEmpty &&
      play.sceneOrder
          .map((id) => play.scene(id)!)
          .every(
            (scene) =>
                '${scene.title}${scene.summary}${scene.setting}${scene.draft}'
                    .trim()
                    .isEmpty &&
                scene.status == SceneStatus.none &&
                !scene.parked,
          ) &&
      play.blocks.every(
        (block) => '${block.text}${block.microphone}'.trim().isEmpty,
      );

  bool get _hasPending => _pending.isNotEmpty && !_onlyRoom;
  bool get hasUnsent => _batches.isNotEmpty || _hasPending;
  SaveState get state => _failed
      ? SaveState.failed
      : _offline
      ? SaveState.offline
      : hasUnsent
      ? SaveState.saving
      : SaveState.saved;
  bool get hasUnpublished {
    final edition = published;
    return edition == null ||
        edition.partial ||
        _relevantSeq > edition.seq ||
        _batches.any((b) => b.ops.any(_isPublished)) ||
        _pending.any(_isPublished);
  }

  String? get problem => _failed ? _failure : _notice;
  void dismissNotice() {
    if (_notice == null) return;
    _notice = null;
    onStatus();
  }

  void say(String notice) {
    _notice = notice;
    onStatus();
  }

  int get seq => _confirmed.seq;

  /// The working copy turned out to be what is published.
  void nothingUnpublished() {
    if (hasUnsent || published?.partial == true) return;
    _relevantSeq = published?.seq ?? _relevantSeq;
    onStatus();
  }

  List<EditConflict> get conflicts => [
    for (final id in _held.keys)
      if (working.block(id) case final mine?)
        EditConflict(
          id: id,
          mine: mine,
          theirs: _confirmed.block(id),
          by: _by[(EntryType.block, id)]?.name ?? '',
          byMe: _isMe(EntryType.block, id),
        ),
  ];

  bool _isMe(EntryType type, String id) =>
      userId.isNotEmpty && _by[(type, id)]?.id == userId;

  List<TextConflict> get textConflicts => [
    for (final text in _texts)
      StoryTextConflict(
        id: text.id,
        type: text.type,
        field: text.field,
        mine: text.mine,
        theirs: _textIn(_confirmed, text.type, text.entry, text.field),
        where: text.where,
        by: _isMe(text.type, text.entry)
            ? ''
            : _by[(text.type, text.entry)]?.name ?? '',
        entry: text.entry,
        kind: text.kind,
      ),
    // In a script without a scene a line has no place.
    for (final MapEntry(key: id, value: held) in _held.entries)
      if (working.block(id) == null)
        TextConflict(
          id: id,
          type: EntryType.block,
          field: 'text',
          mine: held.mine.text,
          entry: id,
        ),
  ];

  // ------------------------------------------------------------- Loading

  /// Opens the copy on this device, or else the server's. Throws when there
  /// is neither.
  Future<void> load() async {
    try {
      _release = await _claim(_openKey);
      await _takeOver();
      await _load();
      _lookAtRemoved();
    } catch (_) {
      await _storing;
      _letGo();
      rethrow;
    }
    working = _confirmed.copy();
    _shows = true;
    if (_hasOpen) _rebuild();
    _pollDue = true;
    _due = true;
  }

  /// Whether [working] is what a page shows.
  bool _shows = false;

  Future<void> _load() async {
    final stored = await _read(_sourceKey);
    if (stored == null) {
      try {
        return await _loadSource();
      } on ApiException catch (error) {
        if (_saysGone(error) && _hasOpen) {
          isGone = true;
          _storeOpen();
        }
        rethrow;
      }
    }
    _confirmed = ScriptModel.of(
      ScriptSource.fromJson(jsonMap(stored['source'])),
    );
    _loaded = true;
    published = _readPublished(stored['published']);
    _relevantSeq = intValue(stored['relevant'], _confirmed.seq);
    canDelete = stored['canDelete'] == true;
    // Stored by an app that knew nothing of the story, or not whose it is.
    _stale = stored['story'] is! Map;
    access.value = StoryAccess.fromJson(jsonMap(stored['story']));
    for (final e in jsonMap(stored['names']).entries) {
      for (final name in jsonList(e.value)) {
        _wasCalled(e.key, '$name');
      }
    }
    // Only a copy, and another tab may have written half of it. What does not
    // fit makes it stale: the server has it right.
    final log = await _read(_logKey);
    _advance(jsonList(log?['batches']).map(jsonMap).toList());
  }

  Future<JsonMap?> _read(String key, {bool unsent = false}) async {
    try {
      return await backend.read(key, unsent: unsent);
    } catch (_) {
      return null;
    }
  }

  /// Makes what sessions that are gone have not sent or decided a part of
  /// this one. Whether there was any.
  Future<bool> _takeOver() async {
    _lastLook = clock();
    final List<String> keys;
    try {
      keys = await backend.unsentKeys();
    } catch (_) {
      return false;
    }
    // Somebody took this session for dead.
    if (_hasOpen && !keys.contains(_openKey)) _storeSoon();
    var found = false;
    for (final key in keys) {
      if (UnsentKind.open.playOf(key) != productionId ||
          key == _openKey ||
          _taken.containsKey(key)) {
        continue;
      }
      final release = await _claim(key);
      if (release == null) continue;
      final json = await _read(key, unsent: true);
      if (json == null) {
        release();
        continue;
      }
      _taken[key] = (record: jsonEncode(json), release: release);
      _readOpen(json);
      found = true;
    }
    if (found && _loaded) _lookAtRemoved();
    return found;
  }

  Future<void Function()?> _claim(String key) async {
    try {
      return await backend.claim(key);
    } catch (_) {
      return null;
    }
  }

  /// Ends every sign of life. What is still stored is for the next session.
  void _letGo() {
    for (final taken in _taken.values) {
      taken.release();
    }
    _taken.clear();
    _release?.call();
    _release = null;
  }

  void _readOpen(JsonMap json) {
    List<ScriptOp> ops(Object? list) => [
      for (final op in jsonList(list)) ScriptOp.fromJson(jsonMap(op)),
    ];
    if (title.isEmpty) title = textValue(json['title']);
    for (final batch in jsonList(json['sending']).map(jsonMap)) {
      final id = textValue(batch['id']);
      if (_batches.any((b) => b.id == id)) continue;
      _batches.add((
        id: id,
        base: intValue(batch['base']),
        ops: ops(batch['ops']),
      ));
    }
    for (final entry in jsonList(json['held']).map(jsonMap)) {
      final mine = SourceBlock.fromJson(jsonMap(entry['block']));
      if (_held.containsKey(mine.id) || _isWritten(mine.id)) {
        // The line already shows something else.
        _texts.add(
          _Text(
            type: EntryType.block,
            entry: mine.id,
            field: 'text',
            mine: mine.text,
          ),
        );
        continue;
      }
      _held[mine.id] = _Held(
        set: jsonMap(entry['set']),
        mine: mine,
        after: entry['after']?.toString(),
      );
    }
    _pending = [..._pending, ...ops(json['pending'])];
    for (final MapEntry(key: id, :value) in jsonMap(json['freed']).entries) {
      _freed[id] = min(intValue(value), _freed[id] ?? intValue(value));
    }
    _onlyRoom = false;
    for (final entry in jsonList(json['removed']).map(jsonMap)) {
      final type = EntryType.values.byName(textValue(entry['type']));
      _removed[(type, textValue(entry['id']))] ??= _Removed.fromJson(entry);
    }
    for (final entry in jsonList(json['texts']).map(jsonMap)) {
      final text = _Text.fromJson(entry);
      final same = _texts.where(
        (t) => t.isAt(text.type, text.entry, text.field),
      );
      if (same.any((t) => t.mine == text.mine)) continue;
      if (_shows || same.any((t) => t.shown)) text.shown = false;
      _texts.add(text);
    }
  }

  /// Whether one is writing in the block, or has just done so.
  bool _isWritten(String id) =>
      _pending.any((op) => op is UpdateOp && op.id == id) ||
      _pending.any((op) => op is BlockInsert && op.block.id == id);

  Published? _readPublished(Object? value) {
    if (value is! Map) return null;
    final by = value['by'];
    final partial = value['partial'] == true;
    final sceneIds = partial && value['sceneIds'] is List
        ? List<String>.unmodifiable([
            for (final id in jsonList(value['sceneIds'])) textValue(id),
          ])
        : null;
    return (
      edition: intValue(value['edition']),
      seq: intValue(value['seq']),
      at: dateValue(value['at'])?.toLocal(),
      by: textValue(by is Map ? by['name'] : by),
      note: textValue(value['note']),
      partial: partial,
      sceneIds: sceneIds,
    );
  }

  bool _loaded = false;
  Future<void> _loadSource() async =>
      _adoptSource(await backend.request('$_path/source'));

  void _adoptSource(JsonMap answer) {
    final before = _loaded ? _confirmed : null;
    _confirmed = ScriptModel.of(
      ScriptSource.fromJson(jsonMap(answer['source'])),
    );
    _aliases.forEach(_confirmed.alias);
    _loaded = true;
    canDelete = answer['canDelete'] == true;
    if (before != null) {
      learnNames(before.roles);
      onReload(before, _confirmed);
    }
    _lookAtRemoved();
    _readAnswer(answer);
    // Notes and the story change without the ensemble having anything new. An
    // edition since then may have come from a state in between.
    if (before == null ||
        (published?.seq ?? 0) > before.seq ||
        !diffScripts(before.source, _confirmed.source).isEmpty) {
      _relevantSeq = _confirmed.seq;
    }
    _stale = false;
    _storeSource();
  }

  /// The confirmed state did not come step by step: finds what others have
  /// written meanwhile in what was deleted here.
  void _lookAtRemoved() {
    for (final MapEntry(key: (type, id), value: removed) in _removed.entries) {
      if (_confirmed.seq <= removed.since) continue;
      removed.since = _confirmed.seq;
      final now = _confirmed.entry(type, id);
      if (now == null) continue;
      final own = <String, dynamic>{};
      for (final op in _batches.expand((batch) => batch.ops)) {
        if (op is UpdateOp && op.type == type && op.id == id) {
          own.addAll(op.set);
        } else if (_inserted(op) case (
          _,
          final entry,
        ) when textValue(entry['id']) == id) {
          own.addAll(entry);
        }
      }
      for (final MapEntry(key: field, :value) in now.entries) {
        if (!_isKept(type, field)) continue;
        if (own.containsKey(field) && sameField(value, own[field])) {
          removed.base[field] = value;
        } else if (!sameField(
          value,
          removed.theirs[field] ?? removed.base[field],
        )) {
          removed.theirs[field] = value;
        }
      }
    }
  }

  /// What every answer tells besides: who else is here, and what the
  /// ensemble reads.
  void _readAnswer(JsonMap answer) {
    if (answer.containsKey('published')) {
      published = _readPublished(answer['published']);
    }
    // A server that says nothing about it keeps it from nobody.
    access.value = answer['story'] is Map
        ? StoryAccess.fromJson(jsonMap(answer['story']))
        : StoryAccess.all;
    // Not every answer says it to the owner, and nobody else is told.
    if (answer['remarks'] case final num version) {
      remarks.value = version.toInt();
    } else if (!access.value.isOwner) {
      remarks.value = null;
    }
    // Neither does this.
    if (answer['structure'] case final bool works) {
      structuring.value = works;
    } else if (!access.value.isOwner) {
      structuring.value = null;
    }
    if (answer['ai'] case final bool works) {
      ai.value = works;
    } else if (!access.value.isOwner) {
      ai.value = null;
    }
    final value = answer['editors'];
    if (value is! List) return;
    others = List.unmodifiable([
      for (final e in value.map(jsonMap))
        EditorPresence(
          id: textValue(e['id']),
          name: textValue(e['name']),
          blockId: e['blockId']?.toString(),
        ),
    ]);
  }

  /// The server put an older edition in place of the script.
  void replaced(JsonMap answer) {
    _adoptSource(answer);
    _rebuild();
    onStatus();
  }

  /// The script was published as [edition].
  void nowPublished(Published edition) {
    published = edition;
    if (!edition.partial && _relevantSeq > edition.seq) {
      _relevantSeq = edition.seq;
    }
    _storeSource();
    onStatus();
  }

  // ------------------------------------------------------------- Storing

  Map<String, Set<String>> get formerNames => {
    for (final role in working.roles)
      role.id: {
        ...?_formerNames[role.id],
        if (_confirmed.role(role.id)?.name case final name?
            when name != role.name)
          name,
      },
  };

  /// Remembers the names in [roles] that are different now.
  void learnNames(Iterable<SourceRole> roles) {
    for (final role in roles) {
      final now = _confirmed.role(role.id)?.name;
      if (now != null && now != role.name) _wasCalled(role.id, role.name);
    }
  }

  void _wasCalled(String id, String name) =>
      (_formerNames[id] ??= {}).add(name);

  void _learnFrom(ScriptOp op) {
    switch (op) {
      case UpdateOp(type: EntryType.role, :final id, :final set)
          when set.containsKey('name'):
        final name = _confirmed.role(id)?.name;
        if (name != null && name != set['name']) _wasCalled(id, name);
      case RoleMerge(:final from, :final into):
        final name = _confirmed.role(from)?.name;
        for (final old in {?name, ...?_formerNames[from]}) {
          _wasCalled(into, old);
        }
      default:
    }
  }

  void _write(Future<void> Function() work) {
    _storing = _storing.then((_) => work()).catchError((Object _) {
      // A full storage must not stop the writing; the server has the rest.
    });
  }

  void _storeSource() {
    if (_stale) return;
    _forgotten = false;
    final source = _confirmed.source, edition = published;
    final relevant = _relevantSeq, mayDelete = canDelete;
    final story = access.value.toJson();
    final names = {
      for (final e in _formerNames.entries) e.key: e.value.toList(),
    };
    _log = [];
    _logged = 0;
    _drafted.clear();
    _write(() async {
      await backend.write(_sourceKey, {
        'source': source.toJson(),
        'published': edition == null
            ? null
            : {
                'edition': edition.edition,
                'seq': edition.seq,
                'at': edition.at?.toUtc().toIso8601String(),
                'by': edition.by,
                'note': edition.note,
                if (edition.partial) 'partial': true,
                if (edition.partial && edition.sceneIds != null)
                  'sceneIds': edition.sceneIds,
              },
        'relevant': relevant,
        'canDelete': mayDelete,
        'story': story,
        'names': names,
      });
      await backend.remove(_logKey);
    });
  }

  /// The free text of a scene comes whole with every pause of its author. Of
  /// what is stored only the last batch has to say it, or a long page would be
  /// written there a hundred times over.
  void _addToLog(JsonMap batch) {
    // The server may add to a text in the batch that brought it.
    final drafted = {
      for (final op in jsonList(batch['ops']).map(jsonMap))
        if (_saysDraft(op, textValue(op['id']))) textValue(op['id']),
    };
    for (final id in drafted) {
      if (_drafted[id] case final at?) {
        final old = _log[at];
        _log[at] = {
          ...old,
          'ops': [
            for (final op in jsonList(old['ops']).map(jsonMap))
              _saysDraft(op, id)
                  ? {...op, 'set': jsonMap(op['set'])..remove('draft')}
                  : op,
          ],
        };
      }
      _drafted[id] = _log.length;
    }
    _log.add(batch);
  }

  static bool _saysDraft(JsonMap op, String scene) =>
      op['op'] == 'scene.update' &&
      textValue(op['id']) == scene &&
      jsonMap(op['set']).containsKey('draft');

  /// Stores what the server confirmed: the few new batches, and only now
  /// and then the whole script.
  void _storeConfirmed() {
    if (_stale || _log.isEmpty && !_forgotten) return;
    // The whole script is written while nobody types, if possible.
    final limit = hasUnsent ? 300 : 60;
    if (_forgotten ||
        _log.length > limit ||
        _log.fold(0, (n, b) => n + jsonList(b['ops']).length) > limit * 5) {
      return _storeSource();
    }
    if (_logged == _log.length) return;
    _logged = _log.length;
    final batches = [..._log];
    _write(() => backend.write(_logKey, {'batches': batches}));
  }

  /// Whoever may not write the script, or no longer can, keeps no copy of it,
  /// only what they wrote themselves.
  void _forgetSource() {
    _forgotten = true;
    _log = [];
    _logged = 0;
    _drafted.clear();
    _write(() async {
      await backend.remove(_sourceKey);
      await backend.remove(_logKey);
    });
  }

  /// Whether there is anything the server does not have.
  bool get _hasOpen => hasUnsent || _texts.isNotEmpty || _held.isNotEmpty;

  void _storeSoon() {
    if (!_closed) _storeTimer ??= Timer(timing.store, _storeOpen);
  }

  /// Stores what the server does not have yet.
  void _storeOpen() {
    _storeTimer?.cancel();
    _storeTimer = null;
    final held = _held.values.toList();
    final taken = {..._taken};
    // Only now, that all of it is stored here, the others' records go.
    Future<void> letGo() async {
      for (final MapEntry(:key, value: (:record, :release)) in taken.entries) {
        if (!_taken.containsKey(key)) continue;
        // Written meanwhile, its session is alive after all.
        if (jsonEncode(await _read(key, unsent: true)) == record) {
          await backend.remove(key, unsent: true);
        }
        _taken.remove(key);
        release();
      }
    }

    if (!_hasOpen) {
      _write(() async {
        await backend.remove(_openKey, unsent: true);
        await letGo();
      });
      return;
    }
    if (isGone) return _storeLost(held, letGo);
    final value = {
      if (title.isNotEmpty) 'title': title,
      'sending': [
        for (final batch in _batches)
          {
            'id': batch.id,
            'base': batch.base,
            'ops': [for (final op in batch.ops) op.toStored()],
          },
      ],
      'pending': [for (final op in _pending) op.toStored()],
      if (_freed.isNotEmpty) 'freed': _freed,
      'removed': [
        for (final key in {
          for (final batch in _batches) ...batch.ops.map(_comesBack),
          ..._pending.map(_comesBack),
        }.nonNulls)
          {'type': key.$1.name, 'id': key.$2, ..._removed[key]!.toJson()},
      ],
      'held': [
        for (final h in held)
          {
            'block': (working.block(h.mine.id) ?? h.mine).toJson(),
            'set': h.set,
            'after': working.block(h.mine.id) == null
                ? h.after
                : working.blockBefore(h.mine.id),
          },
      ],
      'texts': [for (final text in _texts) text.toJson()],
    };
    _write(() async {
      await backend.write(_openKey, value, unsent: true);
      await letGo();
    });
  }

  /// The script was deleted: only the text is still of use. Kept apart, so
  /// that it never gets into another script of the same play.
  void _storeLost(List<_Held> held, Future<void> Function() letGo) {
    final text = unsentText(
      [for (final batch in _batches) ...batch.ops, ..._pending],
      held: held.map((h) => h.mine),
      texts: [
        for (final t in _texts)
          (
            where: [
              if (t.where.isNotEmpty) t.where,
              if (t.type == EntryType.card) cardFieldLabel(t.field, t.kind),
            ].join(', '),
            text: t.mine,
          ),
      ],
      script: _shows ? working : null,
    );
    _write(() async {
      if (text.isNotEmpty) {
        await backend.write(_lostKey, {
          'title': title,
          'text': text,
        }, unsent: true);
      }
      await backend.remove(_openKey, unsent: true);
      await letGo();
    });
  }

  // ------------------------------------------------------ Own changes

  /// Applies a change made here and puts it on its way.
  OpResult perform(ScriptOp change) {
    final op = mapped(change), result = working.apply(op);
    if (op is CardInsert && result.reason == 'exists') {
      // It was to come back, but somebody has begun it anew meanwhile.
      final id = op.card.id, card = op.card.toFullJson();
      final rest = _putInto(EntryType.card, id, card, working);
      _storeSoon();
      return rest.isEmpty ? result : perform(rest.single);
    }
    if (result.op case final done?) {
      if (_takesOut(done)) {
        for (final (type, entry) in result.undo.map(_inserted).nonNulls) {
          final key = (type, textValue(entry['id'])), last = _removed[key];
          // Put back a moment ago, and still without what others wrote.
          final open =
              last != null &&
              last.theirs.isNotEmpty &&
              _insertsIn([
                for (final batch in _batches) ...batch.ops,
                ..._pending,
              ], key);
          final there = _confirmed.entry(type, key.$2);
          _removed[key] = _Removed(
            base: open ? last.base : there ?? const {},
            since: open ? last.since : _confirmed.seq,
            known: open ? last.known : _confirmed.seq,
            theirs: {
              if (open) ...last.theirs,
              // Still to be decided: that is asked again when it comes back.
              for (final field in _asked(key)) field: ?there?[field],
            },
            deleted: done is! RoleMerge,
          );
        }
      }
      _enqueue(done);
      _onlyRoom = _isOnlyRoom;
      _changed();
    }
    return result;
  }

  static bool _takesOut(ScriptOp op) =>
      op is RoleMerge ||
      op is BlockDelete ||
      op is SceneDelete ||
      op is RoleDelete ||
      op is NoteDelete ||
      op is CardDelete;

  /// What was deleted here and comes back with [op], unless there is nothing
  /// to look after.
  (EntryType, String)? _comesBack(ScriptOp op) {
    if (_removed.isEmpty) return null;
    final inserted = _inserted(op);
    if (inserted == null) return null;
    final key = (inserted.$1, textValue(inserted.$2['id']));
    return _removed.containsKey(key) ? key : null;
  }

  /// The fields of an entry that show the own version while somebody else's
  /// is there as well.
  Set<String> _asked((EntryType, String) key) => {
    if (key.$1 == EntryType.block)
      for (final field in _held[key.$2]?.set.keys ?? const <String>[])
        if (_isKept(key.$1, field)) field,
    for (final text in _texts)
      if (text.shown && text.isAt(key.$1, key.$2, text.field)) text.field,
  };

  static bool _insertsIn(Iterable<ScriptOp> ops, (EntryType, String) key) =>
      ops.any(
        (op) => switch (op) {
          BlockInsert(:final block) => key == (EntryType.block, block.id),
          SceneInsert(:final scene) => key == (EntryType.scene, scene.id),
          RoleInsert(:final role) => key == (EntryType.role, role.id),
          NoteInsert(:final note) => key == (EntryType.note, note.id),
          CardInsert(:final card) => key == (EntryType.card, card.id),
          _ => false,
        },
      );

  /// Whether what was deleted here comes back once more after this, with
  /// [later] or when somebody takes that back as well. Until then what others
  /// wrote there has to be remembered: the own copy does not know it.
  bool _comesAgain((EntryType, String) key, Iterable<ScriptOp> later) =>
      _shows && working.entry(key.$1, key.$2) == null || _insertsIn(later, key);

  /// What others wrote in an entry since it was deleted here, when [op]
  /// brings it back, before [later]. Where the own text was a new one too,
  /// that is kept to choose.
  JsonMap _writtenSince(ScriptOp op, [Iterable<ScriptOp> later = const []]) {
    final key = _comesBack(op);
    if (key == null || _removed[key]!.theirs.isEmpty) return const {};
    final (type, id) = key;
    final mine = _inserted(op)!.$2;
    final _Removed(:base, :theirs) = _removed[key]!;
    final newer = {
      for (final e in theirs.entries)
        if (!sameField(e.value, mine[e.key])) e.key: e.value,
    };
    final again = _comesAgain(key, later);
    if (!again) theirs.clear();
    for (final field in newer.keys) {
      final own = mine[field];
      if (sameField(own, base[field]) || _isEmptied(newer, field)) continue;
      if (type == EntryType.block) {
        _hold(id, {field: own}, SourceBlock.fromJson(mine));
      } else {
        _keep(type, id, field, own, _confirmed, entry: mine);
      }
    }
    if (!again) base.addAll(newer);
    return newer;
  }

  /// Whether somebody put the free text into lines, or away. That takes
  /// nothing from the own one, which was there when the scene was deleted.
  static bool _isEmptied(JsonMap newer, String field) =>
      field == 'draft' && '${newer[field] ?? 'nothing'}'.trim().isEmpty;

  /// Notes the lines that [op] took with its scene unseen; [result] says how
  /// they were.
  void _sweep(ScriptOp op, OpResult result) {
    if (op is! SceneDelete) return;
    _swept[op.id] = [
      for (final back in result.undo)
        if (back is BlockInsert &&
            !_removed.containsKey((EntryType.block, back.block.id)))
          back,
    ];
  }

  static ScriptOp _insertWith(ScriptOp op, JsonMap set) {
    if (set.isEmpty) return op;
    final entry = {..._inserted(op)!.$2, ...set};
    return switch (op) {
      BlockInsert(:final after) => BlockInsert(
        SourceBlock.fromJson(entry),
        after,
      ),
      SceneInsert(:final after) => SceneInsert(
        SourceScene.fromJson(entry),
        after,
      ),
      RoleInsert() => RoleInsert(SourceRole.fromJson(entry)),
      NoteInsert() => NoteInsert(SourceNote.fromJson(entry)),
      CardInsert() => CardInsert(StoryCard.fromJson(entry)),
      _ => op,
    };
  }

  void _changed() {
    if (_closed) return;
    _storeSoon();
    // Without a connection the next try is already on the clock.
    if (_failed || _offline || !hasUnsent) return;
    final now = clock(), first = _firstUnsent ??= now;
    final left = timing.saveAtLatest - now.difference(first);
    _saveTimer?.cancel();
    _saveTimer = Timer(
      left < timing.save
          ? (left.isNegative ? Duration.zero : left)
          : timing.save,
      () {
        _due = true;
        unawaited(sync());
      },
    );
  }

  /// The own role [id] is the one somebody else had added first.
  void _alias(String id, String theirs) {
    _aliases[id] = theirs;
    _confirmed.alias(id, theirs);
  }

  /// [op] with the roles that took the place of own ones, as [on], which it
  /// is meant for, does not know those. Cards and speakers the model follows
  /// by itself.
  ScriptOp mapped(ScriptOp op, [ScriptModel? on]) {
    if (_aliases.isEmpty) return op;
    final model = on ?? working;
    String role(String id) {
      var now = id;
      for (var i = 0; i < 9 && model.role(now) == null; i++) {
        final next = _aliases[now];
        if (next == null) break;
        now = next;
      }
      return now;
    }

    JsonMap fields(JsonMap map) => map['roles'] is List
        ? {
            ...map,
            'roles': [for (final id in jsonList(map['roles'])) role('$id')],
          }
        : map;
    return switch (op) {
      BlockInsert(:final block, :final after) => BlockInsert(
        block.copyWith(roles: {...block.roles.map(role)}.toList()),
        after,
      ),
      UpdateOp(type: EntryType.role) => UpdateOp(
        op.type,
        role(op.id),
        rev: op.rev,
        set: op.set,
        was: op.was,
      ),
      UpdateOp(type: EntryType.block) => UpdateOp(
        op.type,
        op.id,
        rev: op.rev,
        set: fields(op.set),
        was: fields(op.was),
      ),
      RoleMerge(:final from, :final into) => RoleMerge(role(from), role(into)),
      RoleDelete(:final id) => RoleDelete(role(id)),
      _ => op,
    };
  }

  void _enqueue(ScriptOp change) {
    final op = _held.isEmpty && _texts.isEmpty ? change : _besidesHeld(change);
    if (op == null) return;
    if (_draftOf(op) case final String draft) {
      final id = (op as UpdateOp).id, was = '${op.was['draft'] ?? ''}';
      if (draft.trim().isEmpty) {
        final since = _freed.remove(id) ?? _confirmed.seq;
        if (was.trim().isNotEmpty) _pages[(id, was)] = since;
      } else if (was.trim().isEmpty) {
        _freed.putIfAbsent(id, () => _pages[(id, draft)] ?? _confirmed.seq);
      }
    }
    if (op is CardDelete) {
      // One that never left this device just goes: what others may have begun
      // under the same id is not meant.
      final at = _pending.lastIndexWhere(
        (p) => p is CardInsert && p.card.id == op.id,
      );
      if (at >= 0) {
        _pending = [
          for (final (i, p) in _pending.indexed)
            if (i < at || _cardOf(p) != op.id) p,
        ];
        return;
      }
    }
    if (op is UpdateOp) {
      // Typing goes on in the change that waits already.
      for (var i = _pending.length - 1; i >= 0; i--) {
        final joined = _joined(_pending[i], op);
        if (joined != null) {
          if (joined is UpdateOp && _isIdle(joined)) {
            _pending.removeAt(i);
          } else {
            _pending[i] = joined;
          }
          return;
        }
        if (_between(_pending[i], op)) break;
      }
    }
    _pending.add(op);
  }

  /// The free text [op] gives a scene.
  static String? _draftOf(ScriptOp op) => switch (op) {
    UpdateOp(type: EntryType.scene, :final set) => set['draft'] as String?,
    _ => null,
  };

  /// The card [op] is about.
  static String? _cardOf(ScriptOp op) => switch (op) {
    CardInsert(:final card) => card.id,
    CardDelete(:final id) || UpdateOp(type: EntryType.card, :final id) => id,
    _ => null,
  };

  /// Everything is back as it was.
  static bool _isIdle(UpdateOp op) => op.set.entries.every(
    (e) => op.was.containsKey(e.key) && sameField(e.value, op.was[e.key]),
  );

  /// Whether [op] must stay behind [earlier] because it needs what that did.
  static bool _between(ScriptOp earlier, UpdateOp op) => switch (earlier) {
    // Merging roles changes the cards about them.
    RoleMerge() when op.type == EntryType.card => true,
    // Sent before the role, a card would go on naming one that somebody else
    // had added first.
    RoleInsert(:final role) when op.type == EntryType.card =>
      op.set['role'] == role.id ||
          jsonList(op.set['links']).contains('role:${role.id}'),
    RoleInsert() || RoleMerge() || RoleDelete() =>
      op.type == EntryType.role ||
          op.set.containsKey('roles') ||
          op.set.containsKey('kind'),
    SceneRenumber() ||
    SceneMove() ||
    SceneInsert() => op.type == EntryType.scene,
    UpdateOp(:final type, :final id) => type == op.type && id == op.id,
    _ => false,
  };

  static ScriptOp? _joined(ScriptOp earlier, UpdateOp op) => switch (earlier) {
    UpdateOp(:final type, :final id)
        when type == op.type &&
            id == op.id &&
            // Parking moves a scene at that very moment.
            !op.set.containsKey('parked') &&
            !earlier.set.containsKey('parked') =>
      earlier.then(op),
    BlockInsert(:final block, :final after)
        when op.type == EntryType.block && block.id == op.id =>
      BlockInsert(SourceBlock.fromJson({...block.toJson(), ...op.set}), after),
    SceneInsert(:final scene, :final after)
        when op.type == EntryType.scene &&
            scene.id == op.id &&
            !op.set.containsKey('parked') =>
      SceneInsert(SourceScene.fromJson({...scene.toJson(), ...op.set}), after),
    RoleInsert(:final role)
        when op.type == EntryType.role && role.id == op.id =>
      RoleInsert(SourceRole.fromJson({...role.toJson(), ...op.set})),
    NoteInsert(:final note)
        when op.type == EntryType.note && note.id == op.id =>
      NoteInsert(SourceNote.fromJson({...note.toJson(), ...op.set})),
    CardInsert(:final card)
        when op.type == EntryType.card && card.id == op.id =>
      CardInsert(StoryCard.fromJson({...card.toJson(), ...op.set})),
    _ => null,
  };

  // ---------------------------------------------------------- Conflicts

  /// The block is only here: it was deleted, or its scene.
  bool _onlyHere(String id) =>
      _held.containsKey(id) && _confirmed.block(id) == null;

  String? _anchor(String? after) {
    var anchor = after;
    while (anchor != null && _onlyHere(anchor)) {
      anchor = working.block(anchor) == null
          ? null
          : working.blockBefore(anchor);
    }
    return anchor;
  }

  /// The part of [op] that does not concern what is held back; that part
  /// goes on being written there.
  ScriptOp? _besidesHeld(ScriptOp op) {
    switch (op) {
      case UpdateOp(type: EntryType.block, :final id)
          when _held.containsKey(id):
        final held = _held[id]!..mine = working.block(id)!;
        if (_onlyHere(id)) {
          held.set = _content(held.mine);
          return null;
        }
        final fields = {
          ...held.set.keys,
          if (held.set.containsKey('kind') ||
              held.set.containsKey('roles')) ...{
            'kind',
            'roles',
          },
        };
        held.set = {
          ...held.set,
          for (final e in op.set.entries)
            if (fields.contains(e.key)) e.key: e.value,
        };
        final rest = {
          for (final e in op.set.entries)
            if (!fields.contains(e.key)) e.key: e.value,
        };
        return rest.isEmpty
            ? null
            : UpdateOp(op.type, id, rev: op.rev, set: rest, was: op.was);
      case BlockDelete(:final ids):
        final left = [
          for (final id in ids)
            if (!_onlyHere(id)) id,
        ];
        ids.forEach(_held.remove);
        return left.isEmpty ? null : BlockDelete(left);
      case BlockMove(:final ids, :final sceneId, :final after):
        final left = [
          for (final id in ids)
            if (!_onlyHere(id)) id,
        ];
        return left.isEmpty ? null : BlockMove(left, sceneId, _anchor(after));
      case BlockInsert(:final block, :final after):
        return BlockInsert(block, _anchor(after));
      case SceneDelete(:final id):
        _held.removeWhere((id, _) => working.block(id) == null);
        _dropShown(EntryType.scene, id);
        return op;
      case RoleDelete(:final id):
        _dropShown(EntryType.role, id);
        return op;
      case NoteDelete(:final id):
        _dropShown(EntryType.note, id);
        return op;
      case CardDelete(:final id):
        _dropShown(EntryType.card, id);
        return op;
      case UpdateOp(:final type, :final id):
        final rest = {...op.set};
        for (final text in _texts) {
          if (text.shown && text.isAt(type, id, text.field)) {
            if (rest.remove(text.field) case final String now) text.mine = now;
          }
        }
        return rest.length == op.set.length
            ? op
            : rest.isEmpty
            ? null
            : UpdateOp(type, id, rev: op.rev, set: rest, was: op.was);
      default:
        return op;
    }
  }

  /// Whoever deletes something gives up what they wrote and saw there.
  void _dropShown(EntryType type, String id) =>
      _texts.removeWhere((t) => t.shown && t.type == type && t.entry == id);

  static JsonMap _content(SourceBlock block) => {
    'kind': block.kind.name,
    'roles': block.roles,
    'text': block.text,
    'microphone': block.microphone,
  };

  static SourceBlock _with(SourceBlock block, JsonMap set) =>
      SourceBlock.fromJson({...block.toJson(), ...set});

  void _hold(String id, JsonMap set, SourceBlock mine) {
    final before = _held[id], all = {...?before?.set, ...set};
    // Two sessions wrote different things in the line: one stands in it, the
    // other is listed.
    if ((before?.set['text'], set['text']) case (
      final String kept,
      final String text,
    ) when !text.contains(kept)) {
      if (!kept.contains(text)) {
        _keep(EntryType.block, id, 'text', text, _confirmed);
      }
      all['text'] = kept;
    }
    _held[id] = _Held(set: all, mine: _with(mine, all), after: before?.after);
  }

  void resolve(String id, {required bool keepMine}) {
    final held = _held[id];
    if (held == null) return;
    if (keepMine) {
      final theirs = _confirmed.block(id),
          mine = working.block(id) ?? held.mine;
      if (theirs != null) {
        final json = theirs.toJson();
        _held.remove(id);
        _enqueue(
          UpdateOp(
            EntryType.block,
            id,
            set: held.set,
            was: {for (final field in held.set.keys) field: json[field]},
          ),
        );
      } else {
        var sceneId = mine.sceneId;
        final after = working.block(id) == null
            ? null
            : _anchor(working.blockBefore(id));
        _held.remove(id);
        if (working.scene(sceneId) == null) {
          sceneId = newSceneId(working.knowsScene);
          _enqueue(SceneInsert(SourceScene(id: sceneId, number: ''), null));
        }
        _enqueue(BlockInsert(mine.copyWith(sceneId: sceneId), after));
      }
    } else {
      _held.remove(id);
    }
    _rebuild();
    _changed();
    _storeOpen();
    onStatus();
  }

  void resolveText(String id, {required bool keepMine}) {
    if (_held.containsKey(id)) return resolve(id, keepMine: false);
    final text = _texts.where((t) => t.id == id).firstOrNull;
    if (text == null) return;
    final _Text(:type, :entry, :field, :mine) = text;
    final theirs = _textIn(_confirmed, type, entry, field);
    if (keepMine) {
      if (theirs == null) return;
      for (final other in _texts) {
        if (other.isAt(type, entry, field)) other.shown = false;
      }
    }
    _texts.remove(text);
    if (keepMine) {
      _enqueue(UpdateOp(type, entry, set: {field: mine}, was: {field: theirs}));
    }
    _rebuild();
    _changed();
    _storeOpen();
    onStatus();
  }

  /// Where one is writing, for the others to see.
  String? editing;

  // ----------------------------------------------------- Putting together

  /// Puts together what is shown.
  void _rebuild() {
    final before = working, model = _confirmed.copy();
    if (_onlyRoom && model.sceneOrder.isNotEmpty) {
      // The play was begun elsewhere: there is a place to write in now.
      _onlyRoom = false;
      _pending = [];
    }
    for (final batch in _batches) {
      for (final op in batch.ops) {
        model.apply(mapped(op, model));
      }
    }
    final pending = <ScriptOp>[];
    // The scene whose lines are just coming back, and its free text, if
    // somebody has put that into lines meanwhile.
    String? back, page;
    void finish() {
      final id = back;
      if (id == null) return;
      final more = <ScriptOp>[
        for (final line in _swept.remove(id) ?? const <BlockInsert>[])
          if (model.block(line.block.id) == null) line,
        // After all of its lines, and as old as it is: what is new in them
        // the server puts into it.
        if (page case final text?)
          UpdateOp(
            EntryType.scene,
            id,
            set: {'draft': text},
            was: {'draft': ''},
          ),
      ];
      back = page = null;
      for (final op in more) {
        final done = model.apply(mapped(op, model)).op;
        if (done != null) pending.add(done);
        _storeSoon();
      }
    }

    // Begun and deleted again, while somebody else had begun the same.
    final theirs = <String>{};
    for (final (index, original) in _pending.indexed) {
      if (!switch (original) {
        BlockInsert(:final block) => block.sceneId == back,
        SceneMove(:final id) => id == back,
        _ => false,
      }) {
        finish();
      }
      if (_cardOf(original) case final id? when theirs.contains(id)) {
        if (original is CardDelete) theirs.remove(id);
        continue;
      }
      if (original case CardInsert(
        card: StoryCard(:final id),
      ) when model.card(id) != null && _deletedAfter(index, id)) {
        theirs.add(id);
        continue;
      }
      final later = _pending.skip(index + 1);
      final newer = _writtenSince(original, later);
      final op = mapped(_insertWith(original, newer), model);
      final result = model.apply(op);
      if (result.op != null) pending.add(result.op!);
      if (result.op case SceneInsert(scene: SourceScene(:final id))) {
        back = id;
        final key = (EntryType.scene, id);
        if (_isEmptied(newer, 'draft') && !_comesAgain(key, later)) {
          page = (original as SceneInsert).scene.draft;
          final known = _removed[key]!.known;
          _freed[id] = min(known, _freed[id] ?? known);
        }
      }
      if (result.reason == null) {
        _sweep(op, result);
        continue;
      }
      for (final other in _refuse(
        result.conflict ?? op,
        result.reason!,
        model,
      )) {
        final done = model.apply(other).op;
        if (done != null) pending.add(done);
      }
      _storeSoon();
    }
    finish();
    _pending = pending;

    for (final MapEntry(key: id, value: held) in [..._held.entries]) {
      final block = model.block(id);
      if (block == null) {
        _place(held, before, model);
        continue;
      }
      final json = block.toJson();
      held.set = <String, dynamic>{
        for (final e in held.set.entries)
          if (!sameForServer(e.key, json[e.key], e.value)) e.key: e.value,
      };
      if (held.set.isEmpty) {
        // Others came to the same, so there is nothing left to decide.
        _held.remove(id);
        _storeSoon();
      } else {
        model.apply(UpdateOp(EntryType.block, id, set: held.set));
      }
    }
    for (final text in [..._texts]) {
      final _Text(:type, :entry, :field, :mine) = text;
      final now = _textIn(model, type, entry, field);
      if (now == null) {
        text.shown = false;
      } else if (sameForServer(field, now, mine)) {
        _texts.remove(text);
        _storeSoon();
      } else {
        text.where = _whereIs(model, type, model.entry(type, entry)!);
        if (text.shown) model.apply(UpdateOp(type, entry, set: {field: mine}));
      }
    }
    working = model;
    onChange(before);
  }

  /// Puts a block that is only here back where it stood, or into the scene
  /// before when its own is gone.
  void _place(_Held held, ScriptModel before, ScriptModel model) {
    final id = held.mine.id, shown = before.block(id);
    held.mine = _with(shown ?? held.mine, held.set);
    var sceneId = held.mine.sceneId;
    var after = shown == null ? held.after : before.blockBefore(id);
    while (shown != null &&
        after != null &&
        model.block(after)?.sceneId != sceneId) {
      after = before.blockBefore(after);
    }
    if (model.scene(sceneId) == null) {
      final order = before.sceneOrder, index = order.indexOf(sceneId);
      final near = [
        for (var i = index - 1; i >= 0; i--) order[i],
        ...model.sceneOrder,
      ].where((s) => model.scene(s) != null).firstOrNull;
      if (near == null) return;
      sceneId = near;
      after = model.linesOf(near).lastOrNull;
    }
    held.mine = held.mine.copyWith(sceneId: sceneId);
    model.apply(BlockInsert(held.mine, after));
  }

  /// What people write; the rest of an entry is order and state.
  static final _written = {
    'title',
    'number',
    'summary',
    'setting',
    'draft',
    'name',
    'actor',
    'microphone',
    'description',
    'text',
    // Of the cards.
    for (final e in cardFields.entries)
      if (e.value == CardFieldKind.text || e.value == CardFieldKind.line) e.key,
  };

  /// Whether what others make of [field] outlasts that the entry was deleted
  /// and comes back: what they write, and all there is to a card.
  static bool _isKept(EntryType type, String field) =>
      _written.contains(field) ||
      type == EntryType.card && cardFields.containsKey(field);

  static String? _textIn(
    ScriptModel model,
    EntryType type,
    String id,
    String field,
  ) => switch (model.entry(type, id)?[field]) {
    final String text => text,
    _ => null,
  };

  /// The entry of an insert, as in JSON.
  static (EntryType, JsonMap)? _inserted(ScriptOp op) => switch (op) {
    BlockInsert(:final block) => (EntryType.block, block.toJson()),
    SceneInsert(:final scene) => (EntryType.scene, scene.toJson()),
    RoleInsert(:final role) => (EntryType.role, role.toJson()),
    NoteInsert(:final note) => (EntryType.note, note.toJson()),
    CardInsert(:final card) => (EntryType.card, card.toFullJson()),
    _ => null,
  };

  /// The scene or role [entry] is, or belongs to, in words.
  String _whereIs(ScriptModel model, EntryType type, JsonMap entry) {
    String of(EntryType type, Object? id) =>
        switch (model.entry(type, '$id') ?? working.entry(type, '$id')) {
          final found? => _whereIs(model, type, found),
          _ => '',
        };
    return switch (type) {
      EntryType.scene => sceneInWords(entry),
      EntryType.role => textValue(entry['name']),
      EntryType.block => of(EntryType.scene, entry['sceneId']),
      EntryType.note => of(
        EntryType.values.byName(textValue(entry['on'])),
        entry['target'],
      ),
      EntryType.card => cardInWords(
        StoryCard.fromJson(entry),
        scene: (id) => of(EntryType.scene, id),
        role: (id) => of(EntryType.role, id),
        other: (id) => model.card(id) ?? working.card(id),
      ),
    };
  }

  /// An own change cannot be taken over: nothing written gets lost with it.
  /// Returns what goes out in its place.
  List<ScriptOp> _refuse(ScriptOp op, String reason, ScriptModel model) {
    if (reason == 'invalid') {
      _notice =
          'Eine Änderung hat der Server nicht angenommen, zum Beispiel weil '
          'ein Text zu lang ist.';
      final id = _cardOf(op);
      if (id != null && !_givenUp(EntryType.card, id)) {
        if (_shortened(op, id, model) case final rest?) return rest;
      }
    }
    if (op is UpdateOp) {
      final UpdateOp(:type, :id) = op;
      if (_givenUp(type, id)) {
        return const [];
      }
      final set = {
        for (final e in op.set.entries)
          if (_goesOn(type, id, e.key, e.value) < 0) e.key: e.value,
      };
      if (type == EntryType.block) {
        _refuseLine(id, set, reason, model);
        return const [];
      }
      if (reason == 'duplicate') {
        _notice = 'Die Rolle „${set['name']}“ gibt es schon.';
        _keep(type, id, 'name', set.remove('name'), model);
        return [if (set.isNotEmpty) UpdateOp(type, id, set: set, was: op.was)];
      }
      for (final e in set.entries) {
        _keep(type, id, e.key, e.value, model);
      }
      return const [];
    }
    final inserted = _inserted(op);
    if (inserted == null) return const [];
    final (type, mine) = inserted;
    final id = textValue(mine['id']);
    if (_givenUp(type, id)) {
      return const [];
    }
    if (reason == 'duplicate') {
      final theirs = model.named(textValue(mine['name']));
      if (theirs != null) {
        _alias(id, theirs.id);
        return _putInto(type, theirs.id, {...mine}..remove('name'), model);
      }
    }
    if (reason == 'exists' && model.entry(type, id) != null) {
      return _putInto(type, id, mine, model);
    }
    if (op is BlockInsert) {
      final block = working.block(id) ?? op.block;
      if (block.text.trim().isNotEmpty) _hold(id, _content(block), block);
    } else {
      for (final e in mine.entries) {
        _keep(type, id, e.key, e.value, model, entry: mine);
      }
    }
    return const [];
  }

  /// What is left of [op], a change of the card [id], without what is too long
  /// for the server; null when that was not the reason. The texts are kept.
  List<ScriptOp>? _shortened(ScriptOp op, String id, ScriptModel model) {
    final fields = switch (op) {
      CardInsert(:final card) => card.toJson(),
      UpdateOp(:final set) => set,
      _ => const <String, dynamic>{},
    };
    final long = {
      for (final MapEntry(key: field, :value) in fields.entries)
        if (switch (value) {
          _ when !cardFields.containsKey(field) => false,
          final String text => text.length > cardFieldLimit(field),
          final List<Object?> ids => ids.length > cardFieldLimit(field),
          _ => false,
        })
          field,
    };
    if (long.isEmpty) return null;
    final before = {
      ...const StoryCard(id: '', type: '').toFullJson(),
      if (op is UpdateOp) ...op.was,
    };
    for (final field in long) {
      final at = _goesOn(EntryType.card, id, field, fields[field]);
      if (at >= 0) {
        // Written further, it may fit: the server knows only what was before.
        final later = _pending[at] as UpdateOp;
        _pending = [..._pending]
          ..[at] = UpdateOp(
            later.type,
            id,
            rev: later.rev,
            set: later.set,
            was: {...later.was, field: before[field]},
          );
        continue;
      }
      _keep(
        EntryType.card,
        id,
        field,
        fields[field],
        model,
        entry: {...?working.entry(EntryType.card, id), ...fields},
        stays: true,
      );
    }
    final rest = {
      for (final e in fields.entries)
        if (!long.contains(e.key)) e.key: e.value,
    };
    return [
      if (op is UpdateOp) ...[
        if (rest.isNotEmpty) UpdateOp(op.type, id, set: rest, was: op.was),
      ] else
        CardInsert(StoryCard.fromJson(rest)),
    ];
  }

  /// Whether the card [id], which waits at [index] to be new, was deleted here
  /// again, also when it came back after that.
  bool _deletedAfter(int index, String id) =>
      _pending.skip(index + 1).any((op) => op is CardDelete && op.id == id);

  bool _givenUp(EntryType type, String id) =>
      (_removed[(type, id)]?.deleted ?? false) &&
      working.entry(type, id) == null;

  /// The change that waits and starts from [value] in [field]; -1 if none.
  int _goesOn(EntryType type, String id, String field, Object? value) =>
      _pending.indexWhere(
        (later) =>
            later is UpdateOp &&
            later.type == type &&
            later.id == id &&
            later.was.containsKey(field) &&
            sameField(later.was[field], value),
      );

  /// [mine] was to be new, but the entry [id] is there already: what it lacks
  /// is added, and where both say something it is a conflict.
  List<ScriptOp> _putInto(
    EntryType type,
    String id,
    JsonMap mine,
    ScriptModel model,
  ) {
    final theirs = model.entry(type, id)!, isLine = type == EntryType.block;
    final set = {
      for (final MapEntry(key: field, :value) in mine.entries)
        if (_written.contains(field) ||
            isLine && (field == 'kind' || field == 'roles') ||
            // Two people began the same sheet: what one of them left open.
            type == EntryType.card &&
                cardFields.containsKey(field) &&
                (_isEmpty(theirs[field]) || theirs[field] == false))
          if (!_isEmpty(value) && !sameForServer(field, theirs[field], value))
            field: value,
    };
    bool adds(String field) => switch ((theirs[field], set[field])) {
      (final String old, final String now) => now.contains(old),
      (final List<Object?> old, _) => old.isEmpty,
      (final bool old, _) => !old,
      _ => false,
    };
    if (isLine) {
      if (!set.keys.every(adds)) {
        _hold(id, set, working.block(id) ?? SourceBlock.fromJson(mine));
        return const [];
      }
    } else {
      for (final field in [...set.keys.where((f) => !adds(f))]) {
        final value = set.remove(field);
        // Written further, that is the version to choose.
        if (_goesOn(type, id, field, value) < 0) {
          _keep(type, id, field, value, model);
        }
      }
    }
    if (set.isEmpty) return const [];
    return [
      UpdateOp(
        type,
        id,
        set: set,
        was: {for (final field in set.keys) field: theirs[field]},
      ),
    ];
  }

  static bool _isEmpty(Object? value) =>
      value is String && value.trim().isEmpty || value is List && value.isEmpty;

  void _refuseLine(String id, JsonMap set, String reason, ScriptModel model) {
    final there = model.block(id), shown = working.block(id);
    final text = set['text'];
    if (there != null) {
      // Only the chosen roles are gone.
      if (reason == 'missing') return;
      // From another session, and the line shows an own text already.
      final own =
          _held.containsKey(id) ||
          there.text == shown?.text && there.text != _confirmed.block(id)?.text;
      if (text != null && text != shown?.text && own) {
        _keep(EntryType.block, id, 'text', set.remove('text'), model);
      }
      if (set.isNotEmpty) _hold(id, set, shown ?? there);
    } else if (text != null && text == shown?.text) {
      if (shown!.text.trim().isNotEmpty) _hold(id, _content(shown), shown);
    } else {
      for (final e in set.entries) {
        _keep(EntryType.block, id, e.key, e.value, model);
      }
    }
  }

  /// Keeps [text] for somebody to decide, in its line or in the list; [entry]
  /// is what it was to be part of when the script does not know that.
  void keep(
    EntryType type,
    String id,
    String field,
    String text, {
    JsonMap? entry,
  }) {
    final line = type == EntryType.block ? working.block(id) : null;
    if (line != null) {
      _hold(id, {field: text}, line);
      _rebuild();
    } else {
      _keep(type, id, field, text, working, entry: entry);
    }
    _storeOpen();
    onStatus();
  }

  /// Keeps a text that has no place in the script, or one that is taken. An
  /// entry that [stays] is only missing in [model] for the moment.
  void _keep(
    EntryType type,
    String id,
    String field,
    Object? value,
    ScriptModel model, {
    JsonMap? entry,
    bool stays = false,
  }) {
    if (value is! String || value.trim().isEmpty || !_written.contains(field)) {
      return;
    }
    final now = _textIn(model, type, id, field);
    // The number of a scene that is gone says nothing.
    if (now == null ? field == 'number' : sameForServer(field, now, value)) {
      return;
    }
    var shown =
        (now != null || stays) &&
        type != EntryType.block &&
        _textIn(working, type, id, field) == value;
    for (final text in [..._texts.where((t) => t.isAt(type, id, field))]) {
      if (text.mine.contains(value)) return;
      if (value.contains(text.mine)) {
        shown |= text.shown;
        _texts.remove(text);
      } else if (text.shown) {
        shown = false;
      }
    }
    final known = model.entry(type, id) ?? working.entry(type, id) ?? entry;
    _texts.add(
      _Text(
        type: type,
        entry: id,
        field: field,
        mine: value,
        where: known == null ? '' : _whereIs(model, type, known),
        shown: shown,
        kind: type == EntryType.card && known != null
            ? CardKind.parse(known['kind'])
            : null,
      ),
    );
  }

  // ------------------------------------------------------------- Network

  /// Sends what is due and fetches what others wrote. One at a time.
  Future<void> sync() => _running ??= _run().whenComplete(() {
    _running = null;
    if (_closed) return;
    _planPoll();
    onStatus();
    if (_due && _hasPending && !_offline && !_failed) unawaited(sync());
  });

  void _planPoll() {
    if (_pollTimer?.isActive ?? false) return;
    if (!backend.active || isGone) return;
    if (!_visible && !(hasUnsent && _offline)) return;
    final seconds = min(
      timing.poll.inMilliseconds * pow(2, min(_attempts, 6)).toInt(),
      max(timing.retryAtMost.inMilliseconds, timing.poll.inMilliseconds),
    );
    var wait = _failed
        ? timing.retryRefused
        : _offline
        ? Duration(milliseconds: seconds)
        : timing.poll;
    if (_retryAfter != null && _retryAfter! > wait) wait = _retryAfter!;
    _pollTimer = Timer(wait, () {
      _pollDue = true;
      if (_offline || _failed) _due = true;
      unawaited(sync());
    });
  }

  /// Polling pauses while nobody sees the page; what is written still goes
  /// out at once.
  set visible(bool value) {
    if (_visible == value || _closed) return;
    _visible = value;
    _pollTimer?.cancel();
    if (value) {
      _pollDue = true;
      _lastLook = null;
    }
    if (!isGone && (value || hasUnsent)) {
      _due = true;
      unawaited(sync());
    }
    if (!value) _storeOpen();
  }

  /// Fetches what others wrote right away.
  Future<void> fetch() {
    _pollDue = true;
    return sync();
  }

  /// Sends everything, also the empty line of a play nobody has written in;
  /// completes when it is saved, refused or there is no connection.
  Future<void> flush() async {
    _onlyRoom = false;
    _saveTimer?.cancel();
    _storeOpen();
    do {
      _due = true;
      if (_offline || _failed) _pollDue = true;
      await sync();
    } while (hasUnsent && !_offline && !_failed && !_closed);
  }

  Future<void> _run() async {
    try {
      while (true) {
        final looked = _lastLook;
        if (!_closed &&
            (looked == null || clock().difference(looked) >= timing.takeOver) &&
            await _takeOver()) {
          _rebuild();
          _storeOpen();
          _due = true;
        }
        if (_stale) {
          await _loadSource();
          _rebuild();
        }
        if (_batches.isEmpty && _due) {
          if (_pending.any((op) => _comesBack(op) != null)) {
            await _poll();
            _rebuild();
          }
          _due = false;
          _pack();
        }
        if (_batches.isNotEmpty) {
          await _send();
          // Not everything fitted into one batch.
          if (_pending.isNotEmpty && _limitReached) _due = true;
          continue;
        }
        if (!_pollDue || _closed) break;
        _pollDue = false;
        await _poll();
      }
      _attempts = 0;
      _retryAfter = null;
      _offline = _failed = isGone = false;
      // What was written while the connection came back set no timer.
      if (_hasPending && !_due && !(_saveTimer?.isActive ?? false)) {
        _changed();
      }
    } on ApiException catch (error) {
      _fail(error);
    } catch (error, stack) {
      // Not the server's fault. With the script loaded anew it may work.
      _stale = true;
      _fail(error);
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'script editor',
        ),
      );
    }
  }

  /// Fixes the next batch.
  void _pack() {
    _saveTimer?.cancel();
    _firstUnsent = null;
    if (!_hasPending) return;
    final seen = <String>{}, inserted = <(EntryType, String)>{};
    final ops = <ScriptOp>[];
    var size = 0, merged = false, renumbered = false;
    for (final op in _pending) {
      if (ops.length >= _limit || size > _maxCharacters) break;
      if (op is UpdateOp) {
        // The same field twice in one batch would stand against itself.
        final fields = [for (final f in op.set.keys) '${op.id}/$f'];
        if (fields.any(seen.contains)) break;
        seen.addAll(fields);
        // Only the server knows the revision of what was deleted before.
        if (inserted.contains((op.type, op.id))) break;
        // These change such fields too, and within one batch the server would
        // not notice that somebody else had changed them before.
        if (merged &&
                (op.type == EntryType.role ||
                    op.type == EntryType.card ||
                    op.set.containsKey('roles')) ||
            renumbered && op.set.containsKey('number')) {
          break;
        }
      }
      merged |= op is RoleMerge;
      renumbered |= op is SceneRenumber;
      if (op case BlockInsert(block: SourceBlock(:final id))) {
        inserted.add((EntryType.block, id));
      } else if (op case SceneInsert(scene: SourceScene(:final id))) {
        inserted.add((EntryType.scene, id));
      } else if (op case RoleInsert(role: SourceRole(:final id))) {
        inserted.add((EntryType.role, id));
      } else if (op case NoteInsert(note: SourceNote(:final id))) {
        inserted.add((EntryType.note, id));
      } else if (op case CardInsert(card: StoryCard(:final id))) {
        inserted.add((EntryType.card, id));
      }
      size += switch (op) {
        BlockInsert(:final block) => block.text.length + 200,
        BlockDelete(:final ids) || BlockMove(:final ids) => ids.length * 40,
        UpdateOp(:final set) => jsonEncode(set).length + 100,
        CardInsert(:final card) => jsonEncode(card.toJson()).length + 100,
        SceneInsert(:final scene) =>
          scene.draft.length + scene.summary.length + 300,
        _ => 200,
      };
      ops.add(op is UpdateOp ? op.withRev(_revOf(op)) : op);
    }
    _pending = _pending.sublist(ops.length);
    _limitReached = _pending.isNotEmpty;
    var base = _confirmed.seq;
    for (final op in ops) {
      final since = _draftOf(op) == null ? null : _freed[(op as UpdateOp).id];
      if (since != null) base = min(base, since);
    }
    _batches.add((id: newScriptId(), base: base, ops: ops));
  }

  int _revOf(UpdateOp op) =>
      switch (op.type) {
        EntryType.block => _confirmed.block(op.id)?.rev,
        EntryType.scene => _confirmed.scene(op.id)?.rev,
        EntryType.role => _confirmed.role(op.id)?.rev,
        EntryType.note => _confirmed.note(op.id)?.rev,
        EntryType.card => _confirmed.card(op.id)?.rev,
      } ??
      0;

  Future<void> _send() async {
    final sent = _batches.first;
    // Stored first: if the answer gets lost, the same batch goes out again.
    _storeOpen();
    await _storing;
    final JsonMap answer;
    try {
      answer = await backend.request(
        '$_path/ops',
        method: 'POST',
        body: {
          'batchId': sent.id,
          'base': sent.base,
          'ops': [for (final op in sent.ops) op.toJson()],
          'live': false,
        },
      );
    } on ApiException catch (error) {
      final taken = error.code == 'request_reused';
      if (!taken && !const {400, 413, 422}.contains(error.statusCode)) rethrow;
      // Refused as a whole. In smaller parts the others get through.
      _batches.remove(sent);
      _pending = [...sent.ops, ..._pending];
      if (taken) {
        _stale = _due = true;
        return;
      }
      if (sent.ops.length < 2) rethrow;
      _limit = sent.ops.length ~/ 2;
      _due = true;
      return;
    }
    _readAnswer(answer);
    final batches = jsonList(answer['batches']).map(jsonMap).toList();
    final rejected = jsonList(answer['rejected']).map(jsonMap).toList();
    final expected =
        rejected.isEmpty &&
        batches.length == 1 &&
        _isEcho(batches.single, sent);
    final complete = answer['reset'] != true && _advance(batches);
    if (!complete || intValue(answer['seq']) > _confirmed.seq) {
      _stale = true;
      await _loadSource();
    }
    _batches.remove(sent);
    final foreign = _notBegunHere(sent, batches, rejected);
    if (foreign.isNotEmpty) _pending = [...foreign, ..._pending];
    _limit = min(_maxOps, _limit * 2);
    final refused = {for (final r in rejected) intValue(r['index'], -1)};
    for (final (index, op) in sent.ops.indexed) {
      if (_draftOf(op) != null && !refused.contains(index)) {
        _freed.remove((op as UpdateOp).id);
      }
    }
    if (rejected.isEmpty) {
      _refused.clear();
    } else {
      _takeBack(sent, rejected);
    }
    savedAt = clock();
    // Usually nothing else happened, and what is shown is already right.
    if (!expected || !complete) _rebuild();
    _storeConfirmed();
    _storeOpen();
    onStatus();
  }

  /// The cards of [sent] that are deleted here again, but were there already
  /// with all they said, so that the server had nothing to refuse: with their
  /// insert, putting the script together sees that the delete is not meant.
  List<ScriptOp> _notBegunHere(
    _Batch sent,
    List<JsonMap> batches,
    List<JsonMap> rejected,
  ) {
    final own = batches.where((b) => b['id'] == sent.id).firstOrNull;
    bool isMine(StoryCard card) => own == null
        ? _confirmed.card(card.id)?.sameAs(card) ?? true
        : jsonList(own['ops'])
              .map(jsonMap)
              .any((op) => op['op'] == 'card.insert' && op['id'] == card.id);
    final refused = {for (final r in rejected) intValue(r['index'], -1)};
    return [
      for (final (index, op) in sent.ops.indexed)
        if (op is CardInsert &&
            !refused.contains(index) &&
            _pending.any((p) => p is CardDelete && p.id == op.card.id) &&
            !isMine(op.card))
          op,
    ];
  }

  /// Whether the server applied [sent] exactly as it was meant.
  static bool _isEcho(JsonMap batch, _Batch sent) {
    if (batch['id'] != sent.id) return false;
    final ops = jsonList(batch['ops']);
    if (ops.length != sent.ops.length) return false;
    for (final (i, op) in sent.ops.indexed) {
      final echo = ScriptOp.fromJson(jsonMap(ops[i]));
      // Who wrote a note, and when, comes from the server.
      if (op is NoteInsert || echo.name != op.name) return false;
      final a = echo.fields, b = op.fields;
      for (final key in b.keys) {
        if (key == 'rev') continue;
        if (key == 'set') {
          final x = jsonMap(a[key]), y = jsonMap(b[key]);
          if (x.length != y.length ||
              y.keys.any((f) => !sameForServer(f, x[f], y[f]))) {
            return false;
          }
        } else if (!sameForServer(key, a[key], b[key])) {
          return false;
        }
      }
    }
    return true;
  }

  JsonMap? _entryOf(ScriptOp op) => switch (_inserted(op)) {
    (final type, final entry) => _confirmed.entry(type, '${entry['id']}'),
    _ => const {},
  };

  void _takeBack(_Batch sent, List<JsonMap> rejected) {
    final back = <ScriptOp>[];
    for (final json in rejected) {
      final index = intValue(json['index'], -1);
      if (index < 0 || index >= sent.ops.length) continue;
      final op = sent.ops[index], reason = textValue(json['reason']);
      final id = op is UpdateOp ? op.id : _inserted(op)?.$2['id'];
      if (id != null &&
          const {'conflict', 'missing', 'exists'}.contains(reason)) {
        // It is there, but not here: this copy is not what it claims to be.
        if (reason == 'exists' && _entryOf(op) == null) _stale = true;
        // Putting the script together shows whether it is a real conflict or
        // only an older `rev`. Refused over and over, it is one.
        final key = '${op.name}/$id';
        final times = _refused[key] = (_refused[key] ?? 0) + 1;
        if (times <= 3) {
          back.add(op);
          continue;
        }
      }
      if (op is RoleInsert && reason == 'duplicate') {
        final theirs = jsonMap(json['current'])['id'];
        if (theirs != null) _alias(op.role.id, textValue(theirs));
      }
      back.addAll(_refuse(op, reason, _confirmed));
    }
    if (back.isEmpty) return;
    _pending = [...back, ..._pending];
    _due = true;
  }

  Future<void> _poll() async {
    final since = _confirmed.seq, editing = this.editing;
    final answer = await backend.request(
      '$_path/changes?since=$since'
      '${editing == null ? '' : '&editing=${Uri.encodeQueryComponent(editing)}'}',
    );
    _readAnswer(answer);
    final batches = jsonList(answer['batches']).map(jsonMap).toList();
    final seq = intValue(answer['seq'], since);
    if (answer['reset'] == true ||
        seq < since ||
        !_advance(batches) ||
        seq > _confirmed.seq) {
      _stale = true;
      await _loadSource();
      _rebuild();
    } else if (batches.isNotEmpty) {
      _rebuild();
    }
    _storeConfirmed();
    onStatus();
  }

  /// Applies [batches] to the confirmed state; false when they do not fit
  /// it, so that the script has to be loaded anew.
  bool _advance(List<JsonMap> batches) {
    for (final batch in batches) {
      final seq = intValue(batch['seq']);
      if (seq <= _confirmed.seq) continue;
      if (seq != _confirmed.seq + 1) {
        _stale = true;
        return false;
      }
      final sent = _batches.where((b) => b.id == batch['id']).firstOrNull;
      final foreign = sent == null;
      final again = foreign
          ? const <(EntryType, String), List<JsonMap>>{}
          : _deletedAgain(sent);
      late final changed = foreign ? _withNewLines(batch) : const <String>{};
      int still(String scene, int since) =>
          since == _confirmed.seq && !changed.contains(scene) ? seq : since;
      _freed.updateAll(still);
      _pages.updateAll((page, since) => still(page.$1, since));
      final who = jsonMap(batch['by']);
      final by = (id: textValue(who['id']), name: textValue(who['name']));
      for (final raw in jsonList(batch['ops'])) {
        final op = ScriptOp.fromJson(jsonMap(raw));
        _learnFrom(op);
        final mine = again[_comesBack(op)];
        if (!foreign && mine == null) _giveBack(op);
        final result = _confirmed.apply(op, check: OpCheck.accepted);
        if (result.reason != null || !_landed(op, result.op)) {
          _stale = true;
          return false;
        }
        if (!foreign) _sweep(op, result);
        final entries = [
          if (op case UpdateOp(:final type, :final id)) (type, id),
          if (_inserted(op) case (final type, final entry))
            (type, textValue(entry['id'])),
        ];
        if (_takesOut(op)) {
          for (final (type, entry) in result.undo.map(_inserted).nonNulls) {
            final key = (type, textValue(entry['id']));
            entries.add(key);
          }
        }
        if (!foreign) {
          final key = _comesBack(op);
          if (mine != null) {
            _removed[key]!.follow(
              key!.$1,
              mine.length > 1 ? mine.removeAt(0) : mine.first,
              _inserted(op)!.$2,
              seq,
            );
            // It may also be the one that made it, long since deleted again.
          } else if (_removed[key] case final removed?
              when removed.base.isEmpty) {
            removed.base.addAll(_inserted(op)!.$2);
            removed.since = seq;
          } else {
            _removed.remove(key);
          }
        }
        if (op case UpdateOp(:final type, :final id, :final set)) {
          final removed = _removed[(type, id)];
          if (removed != null) {
            // What follows in the batch that put it back, the server added.
            final theirs = foreign || seq == removed.since;
            (theirs ? removed.theirs : removed.base).addAll({
              for (final e in set.entries)
                if (_isKept(type, e.key)) e.key: e.value,
            });
          }
        }
        if (foreign) {
          _by.addAll({for (final key in entries) key: by});
          onForeign(op);
        }
        if (_isPublished(op)) _relevantSeq = seq;
      }
      _confirmed.seq = seq;
      if (!foreign) {
        final unseen = [
          for (final id in [..._swept.keys])
            if (_confirmed.scene(id) != null)
              for (final line in _swept.remove(id)!)
                if (_confirmed.block(line.block.id) == null) line,
        ];
        _pending.insertAll(0, unseen);
        _due |= unseen.isNotEmpty;
      }
      _addToLog(batch);
    }
    return true;
  }

  /// What [sent] puts back although it was deleted here once more since, as
  /// it was sent.
  Map<(EntryType, String), List<JsonMap>> _deletedAgain(_Batch sent) {
    final all = <(EntryType, String), List<JsonMap>>{};
    if (_removed.isEmpty) return all;
    final later = [
      for (final batch in _batches.skip(_batches.indexOf(sent) + 1))
        ...batch.ops,
      ..._pending,
    ];
    for (final op in sent.ops) {
      final key = _comesBack(op);
      if (key == null || !all.containsKey(key) && !_comesAgain(key, later)) {
        continue;
      }
      (all[key] ??= []).add(_inserted(op)!.$2);
    }
    return all;
  }

  /// The scenes in which [batch] adds lines or changes some.
  Set<String> _withNewLines(JsonMap batch) => {
    for (final json in jsonList(batch['ops']))
      ?switch (ScriptOp.fromJson(jsonMap(json))) {
        BlockInsert(:final block) => block.sceneId,
        BlockMove(:final sceneId) => sceneId,
        UpdateOp(type: EntryType.block, :final id) =>
          _confirmed.block(id)?.sceneId,
        _ => null,
      },
  };

  /// Somebody wrote in the entry just before the own [op] put it back as it
  /// was: that text follows.
  void _giveBack(ScriptOp op) {
    final newer = _writtenSince(op);
    if (_isEmptied(newer, 'draft')) newer.remove('draft');
    if (newer.isEmpty) return;
    final (type, mine) = _inserted(op)!;
    _pending.insert(
      0,
      UpdateOp(
        type,
        textValue(mine['id']),
        set: newer,
        was: {for (final field in newer.keys) field: mine[field]},
      ),
    );
    _due = true;
  }

  static bool _landed(ScriptOp op, ScriptOp? done) => switch ((op, done)) {
    (BlockInsert(:final after), BlockInsert(after: final place)) ||
    (BlockMove(:final after), BlockMove(after: final place)) ||
    (SceneInsert(:final after), SceneInsert(after: final place)) ||
    (SceneMove(:final after), SceneMove(after: final place)) => after == place,
    _ => true,
  };

  /// Whether the ensemble gets to see [op] with the next edition.
  static bool _isPublished(ScriptOp op) => switch (op) {
    NoteInsert() || NoteDelete() || UpdateOp(type: EntryType.note) => false,
    CardInsert() || CardDelete() || UpdateOp(type: EntryType.card) => false,
    UpdateOp(type: EntryType.block) => true,
    UpdateOp(:final set) => set.keys.any(
      const {
        'number',
        'title',
        'parked',
        'name',
        'actor',
        'microphone',
      }.contains,
    ),
    _ => true,
  };

  /// The server's own answers carry a code. Without one it comes from in
  /// between, for instance while the server is being replaced.
  static bool _saysGone(ApiException error) =>
      error.statusCode == 404 && error.code != null;

  void _fail(Object error) {
    _pollTimer?.cancel();
    _attempts++;
    final api = error is ApiException ? error : null;
    _retryAfter = api?.retryAfter;
    final gone = api != null && _saysGone(api);
    final elsewhere = api?.statusCode == 404 && !gone;
    if (backend.active && (elsewhere || (api?.retryable ?? false))) {
      _offline = true;
      _failed = false;
      return;
    }
    _failed = true;
    _offline = false;
    isGone = gone;
    if (isGone) _storeOpen();
    if (api?.statusCode == 403 || isGone) _forgetSource();
    const kept = 'Deine Eingaben bleiben auf diesem Gerät gespeichert.';
    _failure = switch (api?.statusCode) {
      _ when !backend.active =>
        'Du bist mit diesem Konto nicht mehr angemeldet. $kept',
      401 => 'Deine Anmeldung ist abgelaufen. $kept',
      403 => 'Du darfst dieses Drehbuch nicht mehr bearbeiten. $kept',
      404 =>
        'Dieses Drehbuch wurde gelöscht oder ist jetzt privat. Es wird nichts '
            'mehr gespeichert, aber du kannst den Text noch lesen und '
            'kopieren.',
      null => 'Beim Abgleich ist etwas schiefgegangen. $kept',
      _ => 'Der Server hat die Änderungen abgelehnt: ${api?.message} $kept',
    };
  }

  /// Stores everything and stops; what is still open goes out if it can.
  Future<void> close() async {
    _closed = true;
    _saveTimer?.cancel();
    _pollTimer?.cancel();
    _storeOpen();
    await _running;
    if (hasUnsent && backend.active && !_offline && !_failed) {
      _due = true;
      await (_running ??= _run());
    }
    if (_log.isNotEmpty && backend.active && !_forgotten) _storeSource();
    _storeOpen();
    await _storing;
    _letGo();
  }
}
