import 'package:flutter/foundation.dart';

import '../../../../core/json.dart';

/// What a card of the story is. The names are the server's `kind`.
enum CardKind {
  /// What the play is about; there is one, called [conceptId].
  concept,

  /// A page of the notebook.
  page,

  /// The sheet of a character: of a role (`role`), or of somebody who is only
  /// an idea so far.
  figure,

  /// What drives a scene, beside its text; called [sceneSheetId].
  scene,

  /// A thread of the plot.
  strand,

  /// A step of a strand, in a scene or not placed yet.
  beat,

  /// A part of the play, from the scene it begins with.
  act,

  /// What two characters are to each other; `links` holds both.
  relation,

  /// Something that happens in the world of the play, on stage or before.
  event,

  /// Of a newer app: kept, but not shown.
  other;

  static CardKind parse(Object? value) =>
      values.asNameMap()[value?.toString()] ?? other;
}

/// The one card of [CardKind.concept].
const conceptId = 'concept';

/// The card of a role, unless another one has taken its place.
String figureCardId(String roleId) => 'figure:$roleId';

/// The card of a scene.
String sceneSheetId(String sceneId) => 'scene:$sceneId';

/// Whether a card is called the same whoever begins it.
bool isSharedSheet(String id) =>
    id == conceptId || id.startsWith('figure:') || id.startsWith('scene:');

/// How a field of a card is written and what happens when two people change
/// it at once.
enum CardFieldKind {
  /// Any text; two versions of it are kept to choose.
  text,

  /// The same on one line.
  line,

  /// One of a few values, a place or an id: the first to arrive stands.
  choice,

  /// On or off.
  flag,

  /// Ids in the order they were added.
  ids,
}

/// All fields of cards. The server knows the same (`script-ops.mjs`), with
/// the lengths of [cardFieldLimit].
const cardFields = <String, CardFieldKind>{
  // Any card.
  'title': CardFieldKind.line,
  'text': CardFieldKind.text,
  'order': CardFieldKind.choice,
  'color': CardFieldKind.choice,
  'state': CardFieldKind.choice,
  'done': CardFieldKind.flag,
  'links': CardFieldKind.ids,
  // Concept.
  'logline': CardFieldKind.text,
  'premise': CardFieldKind.text,
  'theme': CardFieldKind.text,
  'tone': CardFieldKind.text,
  'world': CardFieldKind.text,
  'genre': CardFieldKind.line,
  'audience': CardFieldKind.line,
  'minutes': CardFieldKind.line,
  'structure': CardFieldKind.choice,
  // Page.
  'folder': CardFieldKind.line,
  'pinned': CardFieldKind.flag,
  // Figure.
  'role': CardFieldKind.choice,
  'people': CardFieldKind.ids,
  'guest': CardFieldKind.line,
  'weight': CardFieldKind.choice,
  'age': CardFieldKind.line,
  'job': CardFieldKind.line,
  'look': CardFieldKind.text,
  'traits': CardFieldKind.text,
  'want': CardFieldKind.text,
  'need': CardFieldKind.text,
  'fear': CardFieldKind.text,
  'secret': CardFieldKind.text,
  'past': CardFieldKind.text,
  'voice': CardFieldKind.text,
  'arc': CardFieldKind.text,
  // Scene sheet; `conflict` and `outcome` also of a strand.
  'goal': CardFieldKind.text,
  'conflict': CardFieldKind.text,
  'turn': CardFieldKind.text,
  'outcome': CardFieldKind.text,
  'level': CardFieldKind.choice,
  // Strand.
  'question': CardFieldKind.text,
  'stakes': CardFieldKind.text,
  // Beat; `scene` also of an act and an event.
  'strand': CardFieldKind.choice,
  'scene': CardFieldKind.choice,
  'step': CardFieldKind.choice,
  // Relation: how the second sees the first; `text` is the other way round.
  'back': CardFieldKind.text,
  // Event: when, in the words of the play.
  'when': CardFieldKind.line,
};

/// How long a field may be; of [CardFieldKind.ids], how many.
int cardFieldLimit(String field) => switch (cardFields[field]) {
  CardFieldKind.text => field == 'text' ? 20000 : 5000,
  CardFieldKind.line => 300,
  CardFieldKind.choice => 200,
  CardFieldKind.ids => 200,
  _ => 0,
};

Object _empty(CardFieldKind kind) => switch (kind) {
  CardFieldKind.flag => false,
  CardFieldKind.ids => const <String>[],
  _ => '',
};

bool _isEmpty(Object? value) =>
    value == null ||
    value == false ||
    value is String && value.isEmpty ||
    value is List && value.isEmpty;

/// One card of the story: only for those who write, never published.
///
/// Reads like an entry with all fields of [cardFields]; what is empty is not
/// stored. Unknown fields of a newer server are passed on unchanged.
class StoryCard {
  const StoryCard({
    required this.id,
    required this.type,
    this.fields = const {},
    this.rev = 1,
  });
  StoryCard.of(
    CardKind kind, {
    required String id,
    JsonMap fields = const {},
    int rev = 1,
  }) : this(id: id, type: kind.name, fields: _filled(fields), rev: rev);

  final String id;

  /// [kind] in the words of the server; a card keeps it for good.
  final String type;

  /// Everything that is not empty.
  final JsonMap fields;
  final int rev;

  CardKind get kind => CardKind.parse(type);

  static JsonMap _filled(JsonMap json) => {
    for (final e in json.entries)
      if (!const {'id', 'kind', 'rev'}.contains(e.key) && !_isEmpty(e.value))
        e.key: cardFields[e.key] == CardFieldKind.ids
            ? [for (final id in jsonList(e.value)) '$id']
            : e.value,
  };

  factory StoryCard.fromJson(JsonMap json) => StoryCard(
    id: textValue(json['id']),
    type: textValue(json['kind']),
    fields: _filled(json),
    rev: intValue(json['rev']),
  );

  /// Without what is empty.
  JsonMap toJson() => {...fields, 'id': id, 'kind': type, 'rev': rev};

  /// With every field, also the empty ones, for comparing.
  JsonMap toFullJson() => {
    for (final e in cardFields.entries) e.key: _empty(e.value),
    ...toJson(),
  };

  /// A text, line or choice; empty when there is none.
  String operator [](String field) => textValue(fields[field]);
  bool flag(String field) => fields[field] == true;
  List<String> ids(String field) => switch (fields[field]) {
    final List<String> ids => ids,
    _ => const [],
  };

  String get title => this['title'];
  String get text => this['text'];
  String get order => this['order'];
  String get color => this['color'];
  String get state => this['state'];
  bool get done => flag('done');
  bool get pinned => flag('pinned');
  List<String> get links => ids('links');
  String get role => this['role'];
  String get scene => this['scene'];
  String get strand => this['strand'];
  String get folder => this['folder'];
  List<String> get people => ids('people');

  /// Whether both say the same.
  bool sameAs(StoryCard other) =>
      identical(this, other) ||
      id == other.id &&
          type == other.type &&
          fields.length == other.fields.length &&
          fields.entries.every((e) {
            final value = other.fields[e.key];
            return e.value is List && value is List
                ? listEquals(e.value as List, value)
                : e.value == value;
          });
}

/// [fields] as they are stored: without control characters, on one line where
/// it is one, and no id twice. Fields that are null stay out.
JsonMap plainCardFields(Map<String, Object?> fields) => {
  for (final MapEntry(:key, :value) in fields.entries)
    if (value != null)
      key: switch (cardFields[key]) {
        CardFieldKind.text => plainText('$value'),
        CardFieldKind.line => plainText('$value', line: true),
        CardFieldKind.ids => {for (final id in jsonList(value)) '$id'}.toList(),
        _ => value,
      },
};

/// Cleans what goes into a field: no control characters, one form of line
/// break, and none at all where a field holds a single line.
String plainText(String text, {bool line = false}) {
  // Hardly ever there, and asked with every key on a long page.
  final plain = !_hasControl(text)
      ? text
      : text.replaceAll(RegExp('\r\n?'), '\n').replaceAll(_control, '');
  return line ? plain.replaceAll(RegExp(r'\s*\n\s*'), ' ') : plain;
}

/// Many times quicker than a pattern.
bool _hasControl(String text) {
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit < 0x20 ? unit != 0x09 && unit != 0x0a : unit == 0x7f) return true;
  }
  return false;
}

final _control = RegExp('[\u0000-\u0008\u000b-\u001f\u007f]');
