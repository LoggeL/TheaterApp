import 'package:flutter/foundation.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_model.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/domain/story/story_card.dart';

/// An invented play. Lines read `ROLE: text`, `(direction)` or
/// `LICHT: text`; `#` begins a scene with number, title, place, status and
/// content, `#-` a parked one.
const busPlay = '''
# 1 | Der Aushang | Vereinsheim, Dienstagabend | done | MARTA hängt den Zettel auf. PAUL liest ihn und will nicht mit.
LICHT: Saallicht aus, warmes Licht auf den Tresen
(MARTA steht auf einem Stuhl und hängt einen Zettel an die Wand.)
PAUL: Fällst du da gleich runter oder soll ich noch kurz warten?
MARTA: Halt lieber den Stuhl fest. (sie schwankt) Und lies vor, was draufsteht.
PAUL: „Samstag, 18 Uhr: Fahrt ins Blaue. Der letzte Bus fährt um Mitternacht.“ Und wer nicht mitfährt?
MARTA: Der hilft beim Umzug von Frau Kröger.
PAUL: Dann fahre ich mit.
TON: Vereinsglocke, zweimal
WIRT: Letzte Runde! Wer noch Durst hat, meldet sich jetzt oder schweigt bis Donnerstag.
# 2 | Fahrt ins Blaue | Im Bus, Samstag | done | Der BUSFAHRER hat sich verfahren und gibt es nicht zu.
TECHNIK: Umbau: Tresen ab, vier Stuhlreihen als Bus
BUSFAHRER: Meine Damen und Herren, links sehen Sie ein Feld.
FRAU KRÖGER: Das haben wir vor zwanzig Minuten schon einmal gesehen.
BUSFAHRER: Rechts ebenfalls. Heute ist sozusagen Feldwoche.
MARTA: Paul, frag ihn, ob er weiß, wo wir sind.
PAUL: Er weiß, wo wir sind. Er weiß nur nicht, wo das ist.
(Der Bus ruckelt. FRAU KRÖGER verliert ihren Hut.)
FRAU KRÖGER: Mein Hut!
MARTA & PAUL: Anhalten!
TON: Bremsen, dann Stille
# 3 | An der Haltestelle | Landstraße, später Abend | draft | Alle warten. Der BUSFAHRER verschwindet mit dem Schlüssel.
LICHT: Eine einzelne Laterne, sonst Nacht
MARTA: Seit einer Stunde ist hier niemand vorbeigekommen.
FRAU KRÖGER: Doch. Eine Katze. Sie hat uns angesehen und ist weitergegangen, und das kann ich ihr nicht verdenken: Wir sitzen auf einer Bank, die für drei gedacht ist, warten auf einen Bus, der vor uns steht, und keiner von uns traut sich, den Fahrer zu fragen, warum er seit einer Stunde mit dem Schlüssel in der Hand dort drüben im Feld steht und mit jemandem telefoniert, der ihm offenbar kein Wort glaubt.
PAUL: Er kommt zurück.
(Er kommt nicht zurück.)
KIND: Ich weiß, wo der Schlüssel ist.
MARTA: Seit wann bist du denn hier?
KIND: Schon immer.
REQUISITE: Schlüsselbund, liegt unter der Bank
# 4 | Der Schlüssel | Haltestelle, kurz vor Mitternacht | draft | KIND und BUSFAHRER.
KIND: Suchen Sie den hier?
BUSFAHRER: Wo hast du den her?
KIND: Von Ihnen. Sie haben ihn mir gegeben, als Sie klein waren.
# 5 | Mitternacht | | idea | WIRT und FRAU KRÖGER warten im Vereinsheim. MARTA ruft an, aber keiner geht ans Telefon.
# 6 | | | | 
#- 7 | Der Traum vom Zug | Bahnhof | idea | Gestrichen, vielleicht für das nächste Stück.
WIRT: Einmal hatte ich ein Bahnhofslokal. Da fuhr nie ein Zug.
''';

const _kinds = {
  'LICHT': BlockKind.lighting,
  'TON': BlockKind.audio,
  'TECHNIK': BlockKind.technical,
  'REQUISITE': BlockKind.props,
  'MIKROFON': BlockKind.microphone,
};

/// Reads the notation of [busPlay]. Ids are speaking: `s1`, `b1`, and the
/// role's name.
ScriptSource readPlay(String text, {List<SourceNote> notes = const []}) {
  final scenes = <SourceScene>[], blocks = <SourceBlock>[];
  final roles = <String, SourceRole>{};
  for (final line in text.split('\n')) {
    if (line.trim().isEmpty) continue;
    if (line.startsWith('#')) {
      final parked = line.startsWith('#-');
      final parts = line.substring(parked ? 2 : 1).split('|');
      String part(int i) => i < parts.length ? parts[i].trim() : '';
      scenes.add(
        SourceScene(
          id: 's${part(0)}',
          number: parked ? '' : part(0),
          title: part(1),
          setting: part(2),
          status: SceneStatus.parse(part(3)),
          summary: part(4),
          parked: parked,
        ),
      );
      continue;
    }
    final id = 'b${blocks.length + 1}', sceneId = scenes.last.id;
    if (line.startsWith('(')) {
      blocks.add(
        SourceBlock(
          id: id,
          sceneId: sceneId,
          kind: BlockKind.direction,
          text: line.substring(1, line.length - 1),
        ),
      );
      continue;
    }
    final colon = line.indexOf(':');
    final head = line.substring(0, colon);
    final kind = _kinds[head];
    final names = kind == null ? head.split(' & ') : const <String>[];
    for (final name in names) {
      roles.putIfAbsent(name, () => SourceRole(id: name, name: name));
    }
    blocks.add(
      SourceBlock(
        id: id,
        sceneId: sceneId,
        kind: kind ?? BlockKind.dialogue,
        roles: names,
        text: line.substring(colon + 1).trim(),
      ),
    );
  }
  return ScriptSource(
    productionId: 'bus',
    roles: roles.values.toList(),
    scenes: scenes,
    blocks: blocks,
    notes: notes,
  );
}

/// [busPlay] over and over, for the length of a real evening.
ScriptSource longPlay(int blocks) {
  final play = readPlay(busPlay);
  final scenes = <SourceScene>[], lines = <SourceBlock>[];
  for (var round = 0; lines.length < blocks; round++) {
    for (final scene in play.scenes.take(4)) {
      final number = '${scenes.length + 1}', id = 'x$number';
      scenes.add(
        SourceScene(
          id: id,
          number: number,
          title: scene.title,
          setting: scene.setting,
          summary: scene.summary,
          status: scene.status,
        ),
      );
      for (final b in play.blocks) {
        if (b.sceneId != scene.id) continue;
        lines.add(
          SourceBlock(
            id: '${b.id}-$round',
            sceneId: id,
            kind: b.kind,
            roles: b.roles,
            text: b.text,
          ),
        );
      }
    }
  }
  return ScriptSource(
    productionId: 'long',
    roles: play.roles,
    scenes: scenes,
    blocks: lines,
  );
}

class _Signal extends ChangeNotifier {
  void call() => notifyListeners();
}

/// Keeps a script in memory, with the rules of the server and undo. What the
/// planning pages do not use is left out.
class MemoryScriptEditor extends ChangeNotifier implements ScriptEditor {
  MemoryScriptEditor(ScriptSource source, {this.isDraft = true})
    : _model = ScriptModel.of(source);
  final ScriptModel _model;
  final _structure = _Signal(), _notes = _Signal(), _cards = _Signal();
  final _drafts = _Signal();
  final _pages = <String, ValueNotifier<String>>{};
  final _undo = <List<ScriptOp>>[], _redo = <List<ScriptOp>>[];
  final _lines = <String, ValueNotifier<SourceBlock?>>{};
  int _ids = 0;
  List<ScriptOp>? _step;

  @override
  bool isDraft;
  @override
  bool hasUnpublished = true;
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
  @override
  SaveState get saveState => SaveState.saved;
  @override
  bool get canUndo => _undo.isNotEmpty;
  @override
  bool get canRedo => _redo.isNotEmpty;

  void _apply(List<ScriptOp> ops, {List<List<ScriptOp>>? into}) {
    final back = <ScriptOp>[];
    final drafts = <String>{};
    var structure = false, notes = false, cards = false;
    for (final op in ops) {
      final result = _model.apply(op);
      drafts.addAll(result.drafts);
      back.insertAll(0, result.undo);
      structure |= result.structure;
      notes |= result.notes;
      cards |= result.cards;
      for (final id in result.blocks) {
        _lines[id]?.value = _model.block(id);
      }
    }
    if (back.isNotEmpty) {
      if (_step case final step? when into == null) {
        step.insertAll(0, back);
      } else {
        (into ?? _undo).add(back);
      }
      if (into == null) _redo.clear();
    }
    if (isDraft && structure) _model.apply(const SceneRenumber());
    for (final id in drafts) {
      _pages[id]?.value = _model.scene(id)?.draft ?? '';
    }
    if (drafts.isNotEmpty) _drafts();
    if (structure) _structure();
    if (notes) _notes();
    if (cards) _cards();
    notifyListeners();
  }

  @override
  T together<T>(T Function() edits) {
    if (_step != null) return edits();
    final step = _step = [];
    final result = edits();
    _step = null;
    if (step.isNotEmpty) _undo.add(step);
    return result;
  }

  @override
  String? undo() {
    if (_undo.isEmpty) return null;
    _apply(_undo.removeLast(), into: _redo);
    return null;
  }

  @override
  String? redo() {
    if (_redo.isEmpty) return null;
    _apply(_redo.removeLast(), into: _undo);
    return null;
  }

  @override
  String insertBlock({
    required String sceneId,
    String? after,
    required BlockKind kind,
    List<String> roles = const [],
    String text = '',
  }) {
    final id = 'new${++_ids}';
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

  void _update(EntryType type, String id, Map<String, Object?> set) => _apply([
    UpdateOp(
      type,
      id,
      set: {
        for (final e in set.entries)
          if (e.value != null) e.key: e.value,
      },
    ),
  ]);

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
  });

  @override
  void deleteBlocks(List<String> ids) => _apply([BlockDelete(ids)]);

  @override
  String insertScene({
    String? after,
    String title = '',
    String summary = '',
    String draft = '',
  }) {
    final id = 'scene${++_ids}';
    _apply([
      SceneInsert(
        SourceScene(
          id: id,
          number: '0',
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
  });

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
    UpdateOp(EntryType.scene, id, set: const {'parked': false, 'number': '?'}),
    SceneMove(id, after),
  ]);

  @override
  String roleNamed(String name) {
    for (final role in _model.roles) {
      if (role.name.toUpperCase() == name.trim().toUpperCase()) return role.id;
    }
    final id = 'role${++_ids}';
    _apply([RoleInsert(SourceRole(id: id, name: name.trim()))]);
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
    'name': name,
    'actor': actor,
    'microphone': microphone,
    'description': description,
  });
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
          byName: 'Sebastian Feder',
          at: DateTime.utc(2026, 12, 23, 18),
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
  void updateCard(String id, Map<String, Object?> fields) =>
      _update(EntryType.card, id, plainCardFields(fields));
  @override
  void deleteCard(String id) => _apply([CardDelete(id)]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
