import '../../../core/json.dart';
import 'story/story_card.dart';

export 'story/story_card.dart' show CardKind, StoryCard;

/// What a block of a script is. The names are the server's `kind`.
enum BlockKind {
  dialogue,
  direction,
  technical,
  lighting,
  audio,
  props,
  microphone;

  /// Light, sound and the like: a narrow coloured line.
  bool get isCue => this != dialogue && this != direction;

  static BlockKind parse(Object? value) =>
      values.asNameMap()[value?.toString()] ?? direction;
}

/// How a role is written, in capitals as in all plays so far; two names that
/// come out the same are one role.
String roleName(String name) => name
    .replaceAll('ß', 'SS')
    .toUpperCase()
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// How far a scene is.
enum SceneStatus {
  /// Not said; '' at the server.
  none,
  idea,
  draft,
  done;

  static SceneStatus parse(Object? value) =>
      values.asNameMap()[value?.toString()] ?? none;
  String toJson() => this == none ? '' : name;
}

/// One entry of a play's cast list. [id] stays when [name] changes.
class SourceRole {
  const SourceRole({
    required this.id,
    required this.name,
    this.actor = '',
    this.microphone = '',
    this.description = '',
    this.rev = 1,
    this.extra = const {},
  });
  final String id, name, actor, microphone;

  /// Notes on the character, only for those who write.
  final String description;
  final int rev;

  /// Fields of the server this app does not know; passed on unchanged.
  final JsonMap extra;

  factory SourceRole.fromJson(JsonMap json) => SourceRole(
    id: textValue(json['id']),
    name: textValue(json['name']),
    actor: textValue(json['actor']),
    microphone: textValue(json['microphone']),
    description: textValue(json['description']),
    rev: intValue(json['rev']),
    extra: _extra(json, const {
      'id',
      'name',
      'actor',
      'microphone',
      'description',
      'rev',
    }),
  );
  JsonMap toJson() => {
    ...extra,
    'id': id,
    'name': name,
    'actor': actor,
    'microphone': microphone,
    'description': description,
    'rev': rev,
  };
  SourceRole copyWith({
    String? name,
    String? actor,
    String? microphone,
    String? description,
    int? rev,
  }) => SourceRole(
    id: id,
    name: name ?? this.name,
    actor: actor ?? this.actor,
    microphone: microphone ?? this.microphone,
    description: description ?? this.description,
    rev: rev ?? this.rev,
    extra: extra,
  );
}

/// One scene. [number] is what people call it by ('3', '10.5').
class SourceScene {
  const SourceScene({
    required this.id,
    required this.number,
    this.title = '',
    this.summary = '',
    this.setting = '',
    this.draft = '',
    this.status = SceneStatus.none,
    this.parked = false,
    this.rev = 1,
    this.extra = const {},
  });
  final String id, number, title;

  /// What happens, and where and when; only for those who write.
  final String summary, setting;

  /// The scene as it is written freely, on a blank page. As long as there is
  /// any, it stands for the scene, and its lines are what they were when it
  /// was last put in order. Only for those who write.
  final String draft;

  /// Whether the scene is written freely at the moment. A page with nothing
  /// but blanks on it says nothing.
  bool get isFree => draft.isNotEmpty && draft.trim().isNotEmpty;
  final SceneStatus status;

  /// Put aside: at the end, without a number, not counted, not published.
  final bool parked;
  final int rev;
  final JsonMap extra;

  factory SourceScene.fromJson(JsonMap json) => SourceScene(
    id: textValue(json['id']),
    number: textValue(json['number']),
    title: textValue(json['title']),
    summary: textValue(json['summary']),
    setting: textValue(json['setting']),
    draft: textValue(json['draft']),
    status: SceneStatus.parse(json['status']),
    parked: json['parked'] == true,
    rev: intValue(json['rev']),
    extra: _extra(json, const {
      'id',
      'number',
      'title',
      'summary',
      'setting',
      'draft',
      'status',
      'parked',
      'rev',
    }),
  );
  JsonMap toJson() => {
    ...extra,
    'id': id,
    'number': number,
    'title': title,
    'summary': summary,
    'setting': setting,
    'draft': draft,
    'status': status.toJson(),
    'parked': parked,
    'rev': rev,
  };
  SourceScene copyWith({
    String? number,
    String? title,
    String? summary,
    String? setting,
    String? draft,
    SceneStatus? status,
    bool? parked,
    int? rev,
  }) => SourceScene(
    id: id,
    number: number ?? this.number,
    title: title ?? this.title,
    summary: summary ?? this.summary,
    setting: setting ?? this.setting,
    draft: draft ?? this.draft,
    status: status ?? this.status,
    parked: parked ?? this.parked,
    rev: rev ?? this.rev,
    extra: extra,
  );
}

/// One line of the script: spoken text, a direction or a cue.
class SourceBlock {
  const SourceBlock({
    required this.id,
    required this.sceneId,
    required this.kind,
    this.roles = const [],
    this.text = '',
    this.microphone = '',
    this.rev = 1,
    this.extra = const {},
  });
  final String id, sceneId, text, microphone;
  final BlockKind kind;

  /// The ids of the speaking roles; only [BlockKind.dialogue] has any.
  final List<String> roles;
  final int rev;
  final JsonMap extra;

  factory SourceBlock.fromJson(JsonMap json) => SourceBlock(
    id: textValue(json['id']),
    sceneId: textValue(json['sceneId']),
    kind: BlockKind.parse(json['kind']),
    roles: jsonList(json['roles']).map((e) => e.toString()).toList(),
    text: textValue(json['text']),
    microphone: textValue(json['microphone']),
    rev: intValue(json['rev']),
    extra: _extra(json, const {
      'id',
      'sceneId',
      'kind',
      'roles',
      'text',
      'microphone',
      'rev',
    }),
  );
  JsonMap toJson() => {
    ...extra,
    'id': id,
    'sceneId': sceneId,
    'kind': kind.name,
    'roles': roles,
    'text': text,
    'microphone': microphone,
    'rev': rev,
  };
  SourceBlock copyWith({
    String? sceneId,
    BlockKind? kind,
    List<String>? roles,
    String? text,
    String? microphone,
    int? rev,
  }) => SourceBlock(
    id: id,
    sceneId: sceneId ?? this.sceneId,
    kind: kind ?? this.kind,
    roles: roles ?? this.roles,
    text: text ?? this.text,
    microphone: microphone ?? this.microphone,
    rev: rev ?? this.rev,
    extra: extra,
  );
}

/// What a note is pinned to.
enum NoteTarget { block, scene, role }

/// A note in the margin, only for those who write.
class SourceNote {
  const SourceNote({
    required this.id,
    required this.on,
    required this.target,
    this.text = '',
    this.done = false,
    this.byId = '',
    this.byName = '',
    this.at,
    this.rev = 1,
    this.extra = const {},
  });
  final String id;
  final NoteTarget on;

  /// The id of the block, scene or role; it may be gone meanwhile.
  final String target;
  final String text, byId, byName;
  final bool done;
  final DateTime? at;
  final int rev;
  final JsonMap extra;

  factory SourceNote.fromJson(JsonMap json) {
    final by = readJsonMap(json['by']);
    return SourceNote(
      id: textValue(json['id']),
      on: NoteTarget.values.asNameMap()[json['on']] ?? NoteTarget.block,
      target: textValue(json['target']),
      text: textValue(json['text']),
      done: json['done'] == true,
      byId: textValue(by['id']),
      byName: textValue(by['name']),
      at: dateValue(json['at']),
      rev: intValue(json['rev']),
      extra: _extra(json, const {
        'id',
        'on',
        'target',
        'text',
        'done',
        'by',
        'at',
        'rev',
      }),
    );
  }
  JsonMap toJson() => {
    ...extra,
    'id': id,
    'on': on.name,
    'target': target,
    'text': text,
    'done': done,
    'by': {'id': byId, 'name': byName},
    'at': at?.toIso8601String(),
    'rev': rev,
  };
  SourceNote copyWith({String? target, String? text, bool? done, int? rev}) =>
      SourceNote(
        id: id,
        on: on,
        target: target ?? this.target,
        text: text ?? this.text,
        done: done ?? this.done,
        byId: byId,
        byName: byName,
        at: at,
        rev: rev ?? this.rev,
        extra: extra,
      );
}

/// The whole script as it is written; scenes and blocks in playing order.
class ScriptSource {
  const ScriptSource({
    required this.productionId,
    this.seq = 0,
    this.roles = const [],
    this.scenes = const [],
    this.blocks = const [],
    this.notes = const [],
    this.cards = const [],
  });
  final String productionId;
  final int seq;
  final List<SourceRole> roles;

  /// Parked scenes come last.
  final List<SourceScene> scenes;
  final List<SourceBlock> blocks;
  final List<SourceNote> notes;

  /// The story behind the script, in the order it was written; read it
  /// through `StoryBook`.
  final List<StoryCard> cards;

  /// The script without what is parked, the notes and the story: what counts
  /// and is published.
  ScriptSource get played {
    final parked = {
      for (final s in scenes)
        if (s.parked) s.id,
    };
    if (parked.isEmpty && notes.isEmpty && cards.isEmpty) return this;
    return ScriptSource(
      productionId: productionId,
      seq: seq,
      roles: roles,
      scenes: [
        for (final s in scenes)
          if (!s.parked) s,
      ],
      blocks: parked.isEmpty
          ? blocks
          : [
              for (final b in blocks)
                if (!parked.contains(b.sceneId)) b,
            ],
    );
  }

  factory ScriptSource.fromJson(JsonMap json) => ScriptSource(
    productionId: textValue(json['productionId']),
    seq: intValue(json['seq']),
    roles: jsonList(
      json['roles'],
    ).map((e) => SourceRole.fromJson(jsonMap(e))).toList(),
    scenes: jsonList(
      json['scenes'],
    ).map((e) => SourceScene.fromJson(jsonMap(e))).toList(),
    blocks: jsonList(
      json['blocks'],
    ).map((e) => SourceBlock.fromJson(jsonMap(e))).toList(),
    notes: jsonList(
      json['notes'],
    ).map((e) => SourceNote.fromJson(jsonMap(e))).toList(),
    cards: jsonList(
      json['cards'],
    ).map((e) => StoryCard.fromJson(jsonMap(e))).toList(),
  );
  JsonMap toJson() => {
    'productionId': productionId,
    'seq': seq,
    'roles': [for (final r in roles) r.toJson()],
    'scenes': [for (final s in scenes) s.toJson()],
    'blocks': [for (final b in blocks) b.toJson()],
    'notes': [for (final n in notes) n.toJson()],
    'cards': [for (final c in cards) c.toJson()],
  };
}

JsonMap _extra(JsonMap json, Set<String> known) => {
  for (final e in json.entries)
    if (!known.contains(e.key)) e.key: e.value,
};

/// Whether [id] is the synthetic pre-scene from a legacy table (`~0`), which
/// travels with the first played scene when publishing.
bool isPreSceneId(String id) => id == '~0';

/// Groups legacy split scenes (`2`, `2~2`, `2~3`) under their shared key (`2`).
String sceneGroupKey(String id) => id.contains('~') ? id.split('~').first : id;

/// What the ensemble would read when only [updateSceneIds] are updated from
/// this working copy and other already-published scenes are carried over
/// from [previous] (unless parked or deleted here). Mirrors `publishScenes`.
extension ScriptSourcePublishing on ScriptSource {
  ScriptSource mixedForPublish(
    ScriptSource? previous,
    Set<String> updateSceneIds,
  ) {
    final now = played;
    final selected = {...updateSceneIds};
    final firstReal = now.scenes.where((s) => !isPreSceneId(s.id)).firstOrNull;
    if (firstReal != null && selected.contains(firstReal.id)) {
      for (final s in now.scenes) {
        if (isPreSceneId(s.id)) selected.add(s.id);
      }
    }
    final prev = previous?.played;
    final prevScenes = {
      for (final s in prev?.scenes ?? const <SourceScene>[]) s.id: s,
    };
    final prevBlocks = <String, List<SourceBlock>>{};
    for (final b in prev?.blocks ?? const <SourceBlock>[]) {
      (prevBlocks[b.sceneId] ??= []).add(b);
    }
    final nowBlocks = <String, List<SourceBlock>>{};
    for (final b in now.blocks) {
      (nowBlocks[b.sceneId] ??= []).add(b);
    }
    // Blocks moved or split into a selected scene must not remain duplicated
    // in a carried-over scene.
    final taken = {
      for (final b in now.blocks)
        if (selected.contains(b.sceneId)) b.id,
    };
    final nextScenes = <SourceScene>[];
    final nextBlocks = <SourceBlock>[];
    var allFromNow = true;
    for (final s in now.scenes) {
      if (selected.contains(s.id)) {
        nextScenes.add(s);
        nextBlocks.addAll(nowBlocks[s.id] ?? const []);
      } else if (prevScenes[s.id] case final carried?) {
        nextScenes.add(carried);
        nextBlocks.addAll(
          (prevBlocks[s.id] ?? const []).where((b) => !taken.contains(b.id)),
        );
        allFromNow = false;
      } else {
        allFromNow = false;
      }
    }
    if (allFromNow) {
      return ScriptSource(
        productionId: productionId,
        seq: seq,
        roles: now.roles,
        scenes: nextScenes,
        blocks: nextBlocks,
      );
    }
    final spoken = {for (final b in nextBlocks) ...b.roles};
    final workingSpoken = {for (final b in blocks) ...b.roles};
    final prevRoleIds = {
      for (final r in prev?.roles ?? const <SourceRole>[]) r.id,
    };
    final nextRoles = <SourceRole>[];
    final seen = <String>{};
    for (final r in now.roles) {
      if (spoken.contains(r.id) ||
          (prevRoleIds.contains(r.id) && !workingSpoken.contains(r.id))) {
        nextRoles.add(r);
        seen.add(r.id);
      }
    }
    for (final r in prev?.roles ?? const <SourceRole>[]) {
      if (spoken.contains(r.id) && seen.add(r.id)) nextRoles.add(r);
    }
    return ScriptSource(
      productionId: productionId,
      seq: seq,
      roles: nextRoles,
      scenes: nextScenes,
      blocks: nextBlocks,
    );
  }
}
