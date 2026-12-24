import 'package:flutter/foundation.dart';

import '../../../domain/planning/scene_plan.dart' show sceneName;
import '../../../domain/script_editor.dart';
import '../../../domain/script_source.dart';
import '../../../domain/story/story_access.dart';
import '../../../domain/story/story_book.dart';
import '../../../domain/story/story_edits.dart';
import '../../../domain/story/story_text.dart';
import '../../../domain/story/story_words.dart';
import '../../line_look.dart';
import 'strand_choice.dart';

/// What can become of a thought.
enum ThoughtKind {
  note('Notiz'),
  question('Offene Frage'),
  task('Aufgabe'),
  figure('Figur'),
  step('Schritt'),
  scene('Szene');

  const ThoughtKind(this.label);
  final String label;

  /// Those that have a place in what the member sees of the story.
  static List<ThoughtKind> of(StoryAccess access) => [
    for (final kind in values)
      if (switch (kind) {
        note || question || task => access.opens(StoryArea.notebook),
        figure => access.opens(StoryArea.figures),
        step => access.opens(StoryArea.strands),
        scene => true,
      })
        kind,
  ];
}

/// Something that came to mind, as far as it is written down.
class Thought {
  Thought({this.text = '', this.sceneId, this.linked = true});
  String text;
  ThoughtKind kind = ThoughtKind.note;

  /// The scene it is about; [linked] says whether that is to be kept.
  String? sceneId;
  bool linked;

  /// Of a step; null until somebody has chosen.
  StrandPick? strand;

  bool get isBlank => text.trim().isEmpty;
}

/// Thoughts that were left without being kept, the latest last. They outlive
/// the editor, for it is easily closed in between, but are only for the account
/// [of] that wrote them: another one may sign in on the same device.
class ThoughtDrafts {
  ThoughtDrafts._();
  static final _of = <(String?, String), List<Thought>>{};

  static void leave(ScriptEditor editor, Thought thought, {String? of}) =>
      (_of[(of, editor.productionId)] ??= []).add(thought);

  /// The latest one, which is no draft from now on.
  static Thought? take(ScriptEditor editor, {String? of}) {
    final left = _of[(of, editor.productionId)];
    return left == null || left.isEmpty ? null : left.removeLast();
  }

  @visibleForTesting
  static void clear() => _of.clear();
}

/// Puts a thought where it belongs, as one step of undo. Returns the link to
/// it and what to tell about it.
({String ref, String message}) keepThought(
  ScriptEditor editor,
  Thought thought,
) => editor.together(() {
  final book = editor.story;
  final text = plainText(thought.text).trim();
  final scene = thought.linked ? book.scene(thought.sceneId ?? '') : null;
  final links = [if (scene != null) sceneRef(scene.id)];

  /// What is too long for a field goes on in the notebook.
  String within(int most, String text, String Function(String text) add) {
    final [first, ...rest] = _pieces(text, most);
    final ref = add(first);
    if (rest.isNotEmpty) {
      addPages(editor, text: rest.join('\n'), links: [...links, ref]);
    }
    return ref;
  }

  switch (thought.kind) {
    case ThoughtKind.note || ThoughtKind.question || ThoughtKind.task:
      final (title, rest) = _isLine(book, text) ? ('', text) : _headed(text);
      final id = addPages(
        editor,
        title: title,
        text: rest,
        state: thought.kind == ThoughtKind.note ? '' : thought.kind.name,
        links: links,
      );
      return (
        ref: cardRef(id),
        message: switch (thought.kind) {
          ThoughtKind.question => 'Als offene Frage festgehalten',
          ThoughtKind.task => 'Als Aufgabe festgehalten',
          _ => 'Im Notizbuch festgehalten',
        },
      );
    case ThoughtKind.figure:
      final (name, rest) = figureIn(text);
      return (
        ref: within(
          cardFieldLimit('text'),
          rest,
          (text) =>
              editor.addFigure(name, fields: {'text': text, 'links': links}),
        ),
        message: 'Figur „${shortened(name, 40)}“ angelegt',
      );
    case ThoughtKind.step:
      final (title, rest) = _headed(text);
      final strand = (thought.strand ?? const StrandPick()).take(editor);
      final name = editor.card(strand)?.title.trim() ?? '';
      return (
        ref: within(
          cardFieldLimit('text'),
          rest,
          (text) => cardRef(
            editor.addBeat(
              strand: strand,
              scene: scene?.id ?? '',
              title: title,
              text: text,
            ),
          ),
        ),
        message: name.isEmpty
            ? 'Schritt angelegt'
            : 'Schritt in „${shortened(name, 40)}“ angelegt',
      );
    case ThoughtKind.scene:
      final (title, rest) = _headed(text);
      return (
        ref: within(
          5000,
          rest,
          (text) => sceneRef(
            editor.insertScene(
              after: scene == null || scene.parked
                  ? book.scenes.lastOrNull?.id
                  : scene.id,
              title: title,
              summary: text,
            ),
          ),
        ),
        message: 'Szene angelegt',
      );
  }
});

/// Takes lines out of the play and keeps their [text] in the notebook, as
/// one step of undo. Returns the page.
String cutToNotebook(
  ScriptEditor editor,
  List<String> ids,
  String text, {
  SourceScene? from,
}) => editor.together(() {
  final played = from != null && !from.parked;
  final page = addPages(
    editor,
    title: played ? 'Gestrichen aus ${sceneName(from)}' : 'Gestrichen',
    text: text,
    folder: pageFolders.last,
    links: [if (played) sceneRef(from.id)],
  );
  editor.deleteBlocks(ids);
  return page;
});

/// A page with [text]; what one cannot hold goes on on the next. Returns the
/// first.
String addPages(
  ScriptEditor editor, {
  String title = '',
  required String text,
  String folder = '',
  String state = '',
  List<String> links = const [],
}) {
  final pieces = _pieces(text, cardFieldLimit('text'));
  var first = '';
  // Every new page goes on top of the others.
  for (var i = pieces.length - 1; i >= 0; i--) {
    first = editor.addPage(
      title: i == 0 ? title : '${title.isEmpty ? 'Notiz' : title} (${i + 1})',
      text: pieces[i],
      folder: folder,
      state: i == 0 ? state : '',
      links: links,
    );
  }
  return first;
}

/// Name and description of somebody: the name is what stands on the first
/// line, up to a comma, colon, dash or bracket.
(String name, String text) figureIn(String text) {
  final match = RegExp(
    r'^([^\n]*?)(?:\s*[,:;]\s+|\s+[–-]\s+|\s+(?=\()|\s*\n|$)',
  ).firstMatch(text)!;
  final name = match[1]!.trim();
  // A sentence is no name.
  if (name.isEmpty || name.length > 60) return (shortened(text, 40), text);
  return (name, text.substring(match.end).trim());
}

/// The first line as a title. One that is too long for that only lends its
/// beginning and stays in the text.
(String title, String text) _headed(String text) {
  final end = text.indexOf('\n');
  final first = (end < 0 ? text : text.substring(0, end)).trim();
  if (first.length > 100) return (shortened(first, 60), text);
  return (first, end < 0 ? '' : text.substring(end).trim());
}

/// Whether [text] begins like a line of the script: „PAUL: Ja.“ or
/// „(Pause)“. That is no title.
bool _isLine(StoryBook book, String text) {
  final first = text.split('\n').first;
  if (first.startsWith('(')) return true;
  final colon = first.indexOf(':');
  if (colon < 0) return false;
  final names = {
    for (final role in book.source.roles) role.name.toLowerCase(),
    for (final kind in BlockKind.values) kind.label.toLowerCase(),
  };
  return first
      .substring(0, colon)
      .split(',')
      .every((name) => names.contains(name.trim().toLowerCase()));
}

/// [text] in parts of [most] letters, parted between lines where possible.
List<String> _pieces(String text, int most) {
  final pieces = <String>[];
  var rest = text;
  while (rest.length > most) {
    final line = rest.lastIndexOf('\n', most);
    final at = line > 0 ? line : cutBefore(rest, most);
    pieces.add(rest.substring(0, at).trimRight());
    rest = rest.substring(at).trimLeft();
  }
  return [...pieces, rest];
}
