import '../../../core/json.dart';
import '../../scripts/domain/cue_category.dart';
import 'script_editor.dart';
import 'script_model.dart';
import 'script_ops.dart';
import 'script_source.dart';
import 'story/story_card.dart';
import 'story/story_words.dart';

/// A [TextConflict] that also knows which [kind] of card it is about, if it
/// is one: the fields are called after it.
class StoryTextConflict extends TextConflict {
  const StoryTextConflict({
    required super.id,
    required super.type,
    required super.field,
    required super.mine,
    super.theirs,
    super.where,
    super.by,
    super.entry,
    this.kind,
  });
  final CardKind? kind;
}

/// What a scene is called: `Szene 2 – Der Gast`.
String sceneInWords(JsonMap? scene) => [
  for (final number in _words(scene, const ['number'])) 'Szene $number',
  ..._words(scene, const ['title']),
].join(' – ');

/// Which card it is, to somebody who does not see it: `Strang – Der kalte
/// Tee`. [scene] and [role] say what those are called, empty when they are
/// gone.
String cardInWords(
  StoryCard card, {
  required String Function(String id) scene,
  required String Function(String id) role,
  required StoryCard? Function(String id) other,
}) {
  final title = card.title.trim();
  String named(String what) => title.isEmpty ? what : '$what – $title';
  String figure(StoryCard card) {
    final name = card.role.isEmpty ? '' : role(card.role);
    return name.isEmpty ? card.title.trim() : name;
  }

  final place = card.scene.isEmpty ? '' : scene(card.scene);
  switch (card.kind) {
    case CardKind.concept:
      return 'Stoff';
    case CardKind.page:
      return named('Notizbuch');
    case CardKind.figure:
      final name = figure(card);
      return name.isEmpty ? 'Figur ohne Namen' : name;
    case CardKind.scene:
      return place.isEmpty ? 'Szenenbogen' : place;
    case CardKind.strand:
      return named('Strang');
    case CardKind.beat:
      return named('Schritt');
    case CardKind.act:
      return title.isEmpty && place.isNotEmpty ? 'Akt ab $place' : named('Akt');
    case CardKind.event:
      return named('Zeitleiste');
    case CardKind.relation:
      final both = [
        for (final link in card.links.take(2))
          if (link.startsWith('role:'))
            role(link.substring(5))
          else if (link.startsWith('card:'))
            switch (other(link.substring(5))) {
              final found? => figure(found),
              _ => '',
            },
      ];
      return both.length == 2 && both.every((name) => name.isNotEmpty)
          ? both.join(' und ')
          : named('Beziehung');
    case CardKind.other:
      return title;
  }
}

/// What [ops], the lines [held] back and other [texts] say, to be read and
/// copied when their script is gone. [script] is the script with all of it,
/// if this device still has it: it knows the order, the scenes and who speaks.
String unsentText(
  Iterable<ScriptOp> ops, {
  Iterable<SourceBlock> held = const [],
  Iterable<({String where, String text})> texts = const [],
  ScriptModel? script,
}) {
  final written = {
    for (final type in EntryType.values) type: <String, JsonMap>{},
  };
  final blocks = written[EntryType.block]!;
  final scenes = written[EntryType.scene]!;
  final roles = written[EntryType.role]!;
  final notes = written[EntryType.note]!;
  final cards = written[EntryType.card]!;
  final order = <String>[];
  for (final op in ops) {
    switch (op) {
      case BlockInsert(:final block, :final after):
        blocks[block.id] = block.toJson();
        order.remove(block.id);
        final place = after == null ? -1 : order.indexOf(after);
        order.insert(place < 0 ? order.length : place + 1, block.id);
      case SceneInsert(:final scene):
        scenes[scene.id] = scene.toJson();
      case RoleInsert(:final role):
        roles[role.id] = role.toJson();
      case NoteInsert(:final note):
        notes[note.id] = note.toJson();
      case CardInsert(:final card):
        cards[card.id] = card.toJson();
      case UpdateOp(:final type, :final id, :final set):
        (written[type]![id] ??= {}).addAll(set);
        if (type == EntryType.block && !order.contains(id)) order.add(id);
      case BlockMove(:final ids, :final sceneId):
        for (final id in ids) {
          blocks[id]?['sceneId'] = sceneId;
        }
      case BlockDelete(:final ids):
        ids.forEach(blocks.remove);
      case SceneDelete(:final id):
        scenes.remove(id);
      case RoleDelete(:final id):
        roles.remove(id);
      case NoteDelete(:final id):
        notes.remove(id);
      case CardDelete(:final id):
        cards.remove(id);
      case SceneMove() || SceneRenumber() || RoleMerge() || UnknownOp():
    }
  }
  for (final block in held) {
    blocks[block.id] = block.toJson();
    if (!order.contains(block.id)) order.add(block.id);
  }

  String name(Object? id) =>
      script?.role('$id')?.name ?? textValue(roles['$id']?['name']);

  // By scene, as in the script and what it does not know after that.
  final lines = <String, List<String>>{
    for (final id in script?.sceneOrder ?? const <String>[]) id: [],
    for (final id in scenes.keys) id: [],
  };
  for (final id in _sorted(order, script)) {
    final fields = blocks[id];
    if (fields == null || !fields.containsKey('text')) continue;
    final line = script?.block(id)?.toJson() ?? fields;
    final text = textValue(line['text']).trim();
    if (text.isEmpty) continue;
    final speakers = jsonList(
      line['roles'],
    ).map(name).where((n) => n.isNotEmpty).join(', ');
    final kind = textValue(line['kind']);
    (lines[textValue(line['sceneId'])] ??= []).add(switch (kind) {
      '' => text,
      'dialogue' => speakers.isEmpty ? text : '$speakers: $text',
      'direction' => '($text)',
      _ => '${cueCategories[kind]?.label.toUpperCase() ?? kind}: $text',
    });
  }

  final parts = <String>[];
  for (final MapEntry(key: id, value: said) in lines.entries) {
    final about = _words(scenes[id], const ['summary', 'setting', 'draft']);
    if (said.isEmpty &&
        about.isEmpty &&
        _words(scenes[id], const ['title']).isEmpty) {
      continue;
    }
    final heading = sceneInWords(script?.scene(id)?.toJson() ?? scenes[id]);
    parts.add([if (heading.isNotEmpty) heading, ...about, ...said].join('\n'));
  }
  StoryCard? card(String id) =>
      script?.card(id) ??
      switch (cards[id]) {
        final fields? when fields.containsKey('kind') => StoryCard.fromJson(
          fields,
        ),
        _ => null,
      };
  String story(String id, JsonMap fields) {
    final found = card(id);
    final heading = found == null
        ? ''
        : cardInWords(
            found,
            scene: (id) =>
                sceneInWords(script?.scene(id)?.toJson() ?? scenes[id]),
            role: name,
            other: card,
          );
    final title = textValue(fields['title']).trim();
    final said = [
      for (final MapEntry(key: field, value: kind) in cardFields.entries)
        if (kind == CardFieldKind.text || kind == CardFieldKind.line)
          if (field != 'title' || !heading.contains(title))
            for (final text in _words(fields, [field]))
              // The page itself needs no name.
              found?.kind == CardKind.page && field == 'text'
                  ? text
                  : '${cardFieldLabel(field, found?.kind)}: $text',
    ];
    // The sheet of a role takes its name by itself.
    if (said.isEmpty && (title.isEmpty || (found?.role ?? '').isNotEmpty)) {
      return '';
    }
    return [if (heading.isNotEmpty) heading, ...said].join('\n');
  }

  parts
    ..add(
      [
        for (final MapEntry(key: id, value: fields) in roles.entries)
          if (_words(fields, const ['name', 'actor', 'description']).isNotEmpty)
            [
              'Rolle ${name(id)}'.trim(),
              ..._words(fields, const ['actor', 'description']),
            ].join(': '),
      ].join('\n'),
    )
    ..add(
      [
        for (final fields in notes.values)
          for (final text in _words(fields, const ['text'])) 'Notiz: $text',
      ].join('\n'),
    )
    ..addAll([
      for (final MapEntry(key: id, value: fields) in cards.entries)
        story(id, fields),
    ])
    ..add(
      [
        for (final (:where, :text) in texts)
          if (text.trim().isNotEmpty)
            [if (where.isNotEmpty) where, text.trim()].join(': '),
      ].join('\n'),
    );
  return parts.where((part) => part.isNotEmpty).join('\n\n');
}

/// What is written in the fields [names].
List<String> _words(JsonMap? fields, List<String> names) => [
  for (final name in names)
    if (textValue(fields?[name]).trim() case final text when text.isNotEmpty)
      text,
];

/// [ids] in the order of [script]; what it does not have comes last.
List<String> _sorted(List<String> ids, ScriptModel? script) {
  if (script == null) return ids;
  final wanted = ids.toSet();
  final known = [
    for (final scene in script.sceneOrder)
      ...script.linesOf(scene).where(wanted.contains),
  ];
  return [...known, ...wanted.difference(known.toSet())];
}
