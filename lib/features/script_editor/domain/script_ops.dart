import 'package:flutter/foundation.dart';

import '../../../core/json.dart';
import 'script_source.dart';
import 'story/story_card.dart';

/// What an update changes: the entry it belongs to.
enum EntryType { block, scene, role, note, card }

/// One change of a script, as the server takes it (see `docs/script-editor.md`).
sealed class ScriptOp {
  const ScriptOp();
  String get name;

  /// The fields for the server, without the name. New entries go without
  /// `rev` and fields this app does not know: those are the server's.
  JsonMap get fields;
  JsonMap toJson() => {'op': name, ...fields};

  /// [toJson] with all there is to know, for storing it on this device.
  JsonMap toStored() => toJson();

  factory ScriptOp.fromJson(JsonMap json) {
    final id = textValue(json['id']);
    final after = json['after']?.toString();
    List<String> ids() => [for (final e in jsonList(json['ids'])) '$e'];
    UpdateOp update(EntryType type) => UpdateOp(
      type,
      id,
      rev: intValue(json['rev']),
      set: jsonMap(json['set']),
      was: jsonMap(json['was']),
    );
    JsonMap entry() => {
      for (final e in json.entries)
        if (e.key != 'op' && e.key != 'after') e.key: e.value,
    };
    return switch (json['op']) {
      'block.insert' => BlockInsert(SourceBlock.fromJson(entry()), after),
      'block.update' => update(EntryType.block),
      'block.move' => BlockMove(ids(), textValue(json['sceneId']), after),
      'block.delete' => BlockDelete(ids()),
      'scene.insert' => SceneInsert(SourceScene.fromJson(entry()), after),
      'scene.update' => update(EntryType.scene),
      'scene.move' => SceneMove(id, after),
      'scene.delete' => SceneDelete(id),
      'scene.renumber' => const SceneRenumber(),
      'role.insert' => RoleInsert(SourceRole.fromJson(entry())),
      'role.update' => update(EntryType.role),
      'role.merge' => RoleMerge(
        textValue(json['from']),
        textValue(json['into']),
      ),
      'role.delete' => RoleDelete(id),
      'note.insert' => NoteInsert(SourceNote.fromJson(entry())),
      'note.update' => update(EntryType.note),
      'note.delete' => NoteDelete(id),
      'card.insert' => CardInsert(StoryCard.fromJson(entry())),
      'card.update' => update(EntryType.card),
      'card.delete' => CardDelete(id),
      _ => UnknownOp(json),
    };
  }
}

class BlockInsert extends ScriptOp {
  const BlockInsert(this.block, this.after);
  final SourceBlock block;
  final String? after;
  @override
  String get name => 'block.insert';
  @override
  JsonMap get fields => {
    'id': block.id,
    'sceneId': block.sceneId,
    'after': after,
    'kind': block.kind.name,
    'roles': block.roles,
    'text': block.text,
    'microphone': block.microphone,
  };
  @override
  JsonMap toStored() => {...block.toJson(), ...toJson()};
}

/// `block.update`, `scene.update`, `role.update`, `note.update` and
/// `card.update`.
class UpdateOp extends ScriptOp {
  const UpdateOp(
    this.type,
    this.id, {
    this.rev = 0,
    required this.set,
    this.was = const {},
  });
  final EntryType type;
  final String id;

  /// The state of the entry this was written against; in the server's
  /// batches the state it led to.
  final int rev;

  /// The changed fields as in JSON.
  final JsonMap set;

  /// What these fields held before, for undo and for finding out whether
  /// somebody else changed them. Stays on this device.
  final JsonMap was;
  @override
  String get name => '${type.name}.update';
  @override
  JsonMap get fields => {'id': id, 'rev': rev, 'set': set};
  @override
  JsonMap toStored() => {...toJson(), 'was': was};
  UpdateOp withRev(int rev) => UpdateOp(type, id, rev: rev, set: set, was: was);

  /// This and [next], an update of the same entry right after it.
  UpdateOp then(UpdateOp next) => UpdateOp(
    type,
    id,
    rev: rev,
    set: {...set, ...next.set},
    was: {...next.was, ...was},
  );
}

class BlockMove extends ScriptOp {
  const BlockMove(this.ids, this.sceneId, this.after);
  final List<String> ids;
  final String sceneId;
  final String? after;
  @override
  String get name => 'block.move';
  @override
  JsonMap get fields => {'ids': ids, 'sceneId': sceneId, 'after': after};
}

class BlockDelete extends ScriptOp {
  const BlockDelete(this.ids);
  final List<String> ids;
  @override
  String get name => 'block.delete';
  @override
  JsonMap get fields => {'ids': ids};
}

class SceneInsert extends ScriptOp {
  const SceneInsert(this.scene, this.after);
  final SourceScene scene;
  final String? after;
  @override
  String get name => 'scene.insert';
  @override
  JsonMap get fields => {
    'id': scene.id,
    'after': after,
    'number': scene.number,
    'title': scene.title,
    'summary': scene.summary,
    'setting': scene.setting,
    // An older server does not know it.
    if (scene.draft.isNotEmpty) 'draft': scene.draft,
    'status': scene.status.toJson(),
    'parked': scene.parked,
  };
  @override
  JsonMap toStored() => {...scene.toJson(), ...toJson()};
}

class SceneMove extends ScriptOp {
  const SceneMove(this.id, this.after);
  final String id;
  final String? after;
  @override
  String get name => 'scene.move';
  @override
  JsonMap get fields => {'id': id, 'after': after};
}

class SceneDelete extends ScriptOp {
  const SceneDelete(this.id);
  final String id;
  @override
  String get name => 'scene.delete';
  @override
  JsonMap get fields => {'id': id};
}

class SceneRenumber extends ScriptOp {
  const SceneRenumber();
  @override
  String get name => 'scene.renumber';
  @override
  JsonMap get fields => const {};
}

class RoleInsert extends ScriptOp {
  const RoleInsert(this.role);
  final SourceRole role;
  @override
  String get name => 'role.insert';
  @override
  JsonMap get fields => {
    'id': role.id,
    'name': role.name,
    'actor': role.actor,
    'microphone': role.microphone,
    'description': role.description,
  };
  @override
  JsonMap toStored() => {...role.toJson(), ...toJson()};
}

class RoleMerge extends ScriptOp {
  const RoleMerge(this.from, this.into);
  final String from, into;
  @override
  String get name => 'role.merge';
  @override
  JsonMap get fields => {'from': from, 'into': into};
}

class RoleDelete extends ScriptOp {
  const RoleDelete(this.id);
  final String id;
  @override
  String get name => 'role.delete';
  @override
  JsonMap get fields => {'id': id};
}

class NoteInsert extends ScriptOp {
  const NoteInsert(this.note);
  final SourceNote note;
  @override
  String get name => 'note.insert';

  /// Who and when is the server's to say.
  @override
  JsonMap get fields => {
    'id': note.id,
    'on': note.on.name,
    'target': note.target,
    'text': note.text,
    if (note.done) 'done': true,
  };
  @override
  JsonMap toStored() => {...note.toJson(), 'op': name};
}

class NoteDelete extends ScriptOp {
  const NoteDelete(this.id);
  final String id;
  @override
  String get name => 'note.delete';
  @override
  JsonMap get fields => {'id': id};
}

class CardInsert extends ScriptOp {
  const CardInsert(this.card);
  final StoryCard card;
  @override
  String get name => 'card.insert';

  /// Fields that are empty go without saying.
  @override
  JsonMap get fields => card.toJson()..remove('rev');
  @override
  JsonMap toStored() => {...card.toJson(), 'op': name};
}

class CardDelete extends ScriptOp {
  const CardDelete(this.id);
  final String id;
  @override
  String get name => 'card.delete';
  @override
  JsonMap get fields => {'id': id};
}

/// A change a newer server knows and this app does not: the script has to be
/// loaded anew.
class UnknownOp extends ScriptOp {
  const UnknownOp(this.json);
  final JsonMap json;
  @override
  String get name => textValue(json['op']);
  @override
  JsonMap get fields => json;
}

/// Whether two JSON field values are the same.
bool sameField(Object? a, Object? b) =>
    a is List && b is List ? listEquals(a, b) : a == b;

/// Whether two blocks say the same, wherever they stand.
bool sameContent(SourceBlock a, SourceBlock b) =>
    identical(a, b) ||
    a.kind == b.kind &&
        a.text == b.text &&
        a.microphone == b.microphone &&
        listEquals(a.roles, b.roles);

/// Whether two scenes say the same about themselves, wherever they stand;
/// with [ofPage] being free is all that counts of their free text.
bool sameScene(SourceScene a, SourceScene b, {bool ofPage = false}) =>
    identical(a, b) ||
    a.number == b.number &&
        a.title == b.title &&
        a.summary == b.summary &&
        a.setting == b.setting &&
        a.status == b.status &&
        a.parked == b.parked &&
        (ofPage ? a.isFree == b.isFree : a.draft == b.draft);

/// Fields that hold one line: the server trims them.
final _lineFields = {
  'number',
  'title',
  'name',
  'actor',
  'microphone',
  for (final e in cardFields.entries)
    if (e.value == CardFieldKind.line) e.key,
};

/// Whether the server takes [a] and [b] for the same: it drops control
/// characters, which a paste may bring along.
bool sameForServer(String field, Object? a, Object? b) {
  if (sameField(a, b)) return true;
  if (a is! String || b is! String) return false;
  String clean(String text) {
    final plain = text
        .replaceAll(RegExp('\r\n?'), '\n')
        .replaceAll(RegExp('[\u0000-\u0008\u000b-\u001f\u007f]'), '');
    return _lineFields.contains(field)
        ? plain.replaceAll(RegExp(r'\s*\n\s*'), ' ').trim()
        : plain;
  }

  return clean(a) == clean(b);
}
