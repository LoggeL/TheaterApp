import 'package:flutter/foundation.dart';

import '../../../core/json.dart';
import '../../script_editor/domain/story/story_access.dart';
import 'script_document.dart';

/// As whom somebody gets to see a play that is being written. The names are
/// the server's `mode`.
enum ShareMode {
  /// Writes along: the whole script in the editor, and areas of the story.
  write('Co-Autor', 'Co-Autoren'),

  /// Reads chosen scenes and areas, and remarks on the scenes.
  review('Reviewer', 'Reviewer'),

  /// Reads chosen scenes, nothing else.
  cast('Schauspieler', 'Schauspieler');

  const ShareMode(this.label, this.plural);
  final String label, plural;

  /// Of a share or story; a server up to 0.21.1 only says whether they write.
  static ShareMode of(JsonMap json) =>
      values.asNameMap()[json['mode']] ??
      (json['writes'] == true ? write : review);

  /// Whether single scenes are chosen: who writes along has them all.
  bool get hasScenes => this != write;
  bool get hasAreas => this != cast;
}

/// What the owner of a story shares with one person.
@immutable
class StoryShare {
  const StoryShare({
    this.mode = ShareMode.review,
    this.areas = const {},
    this.scenes = const {},
  });
  static const none = StoryShare();

  factory StoryShare.fromJson(JsonMap json) => StoryShare(
    mode: ShareMode.of(json),
    areas: StoryAccess.fromJson(json).areas,
    scenes: {for (final id in jsonList(json['scenes'])) textValue(id)},
  );

  final ShareMode mode;
  final Set<StoryArea> areas;

  /// Their ids; empty for who writes along.
  final Set<String> scenes;

  bool get writes => mode == ShareMode.write;
  bool get isEmpty => areas.isEmpty && scenes.isEmpty;

  /// Without what the [mode] does not have.
  StoryShare get fitting => StoryShare(
    mode: mode,
    areas: mode.hasAreas ? areas : const {},
    scenes: mode.hasScenes ? scenes : const {},
  );

  StoryShare copyWith({
    ShareMode? mode,
    Set<StoryArea>? areas,
    Set<String>? scenes,
  }) => StoryShare(
    mode: mode ?? this.mode,
    areas: areas ?? this.areas,
    scenes: scenes ?? this.scenes,
  );

  JsonMap toJson() => {
    'mode': mode.name,
    'areas': [
      for (final area in StoryArea.values)
        if (areas.contains(area)) area.name,
    ],
    'scenes': scenes.toList(),
  };

  @override
  bool operator ==(Object other) =>
      other is StoryShare &&
      other.mode == mode &&
      setEquals(other.areas, areas) &&
      setEquals(other.scenes, scenes);
  @override
  int get hashCode => Object.hash(
    mode,
    Object.hashAllUnordered(areas),
    Object.hashAllUnordered(scenes),
  );
}

/// The text of a scene as its readers see it, held on to when it was shared.
/// [changed]: it reads differently by now.
typedef SceneStand = ({DateTime? at, bool changed});

/// What a reviewer remarked on a line, or without a [blockId] on the scene.
@immutable
class StoryRemark {
  const StoryRemark({
    required this.id,
    required this.sceneId,
    this.blockId,
    this.quote = '',
    this.text = '',
    this.at,
    this.done = false,
    this.by = '',
  });

  factory StoryRemark.fromJson(JsonMap json) => StoryRemark(
    id: textValue(json['id']),
    sceneId: textValue(json['sceneId']),
    blockId: switch (textValue(json['blockId'])) {
      '' => null,
      final id => id,
    },
    quote: textValue(json['quote']),
    text: textValue(json['text']),
    at: dateValue(json['at']),
    done: json['done'] == true,
    by: textValue(jsonMap(json['by'])['name']),
  );

  static const maxLength = 2000;

  final String id, sceneId;
  final String? blockId;

  /// What the line said when it was remarked on.
  final String quote;
  final String text;
  final DateTime? at;

  /// The author has ticked it off.
  final bool done;

  /// Who wrote it; the author's side alone is told.
  final String by;

  StoryRemark copyWith({bool? done}) => StoryRemark(
    id: id,
    sceneId: sceneId,
    blockId: blockId,
    quote: quote,
    text: text,
    at: at,
    done: done ?? this.done,
    by: by,
  );

  JsonMap toJson() => {
    'id': id,
    'sceneId': sceneId,
    'blockId': blockId,
    'quote': quote,
    'text': text,
    'at': at?.toUtc().toIso8601String(),
    'done': done,
    if (by.isNotEmpty) 'by': {'name': by},
  };
}

/// The scenes shared with the member, as the text they were shared with.
class SharedScenes {
  SharedScenes.fromJson(JsonMap json)
    : document = ScriptDocument.fromJson({
        ...json,
        // Lines name their roles by id, and nothing in them counts as new.
        'edition': 1,
      }),
      _releasedAt = {
        for (final scene in jsonList(json['scenes']).map(jsonMap))
          textValue(scene['id']): dateValue(scene['releasedAt']),
      };
  final ScriptDocument document;
  final Map<String, DateTime?> _releasedAt;

  /// Since when the scene reads like this; null when it reads as published.
  DateTime? releasedAt(String sceneId) => _releasedAt[sceneId];

  /// The newest state of all.
  DateTime? get newest => _releasedAt.values.nonNulls.fold(
    null,
    (last, at) => last == null || at.isAfter(last) ? at : last,
  );
}
