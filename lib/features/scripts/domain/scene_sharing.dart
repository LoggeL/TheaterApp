import 'package:flutter/foundation.dart';

import '../../../core/json.dart';
import 'script_document.dart';

/// Who reads a scene of a play that is being written. The names of all but
/// [author] are the server's `readers`.
enum SceneReaders {
  author('Nur du'),

  /// Those named as reviewers of the play; they can remark on it, too.
  review('Reviewer'),

  /// Everybody with access to the app, the reviewers among them.
  all('Ensemble');

  const SceneReaders(this.label);
  final String label;
}

/// A scene others read besides its author. They see the text held on to at
/// [at]; [changed]: it reads differently by now. Without [at] it reads as it
/// was published when [published] is not false.
typedef SharedScene = ({
  SceneReaders readers,
  DateTime? at,
  bool changed,
  bool? published,
});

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
}
