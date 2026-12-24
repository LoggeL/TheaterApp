import 'package:flutter/foundation.dart';

import '../../../../core/app_controller.dart';
import '../../domain/script_editor.dart';
import '../../domain/story/story_access.dart';
import '../../domain/story/story_book.dart';

export '../../domain/script_editor.dart' show ScriptEditorAccess;
export '../../domain/story/story_access.dart';

/// What the pages of the story share: the script, and the ways from one page
/// to the other.
class StoryDesk {
  StoryDesk({
    required this.editor,
    this.title = '',
    this.controller,
    this._openBlock,
    this._openScene,
    this._show,
    this._capture,
    this._jump,
    this._undo,
    this._redo,
  });

  final ScriptEditor editor;

  /// The name of the play.
  final String title;

  /// Knows the members; missing in tests of a single page.
  final AppController? controller;
  final ValueChanged<String>? _openBlock, _openScene;
  final void Function(StoryArea area)? _show;
  final VoidCallback? _capture, _jump, _undo, _redo;

  /// Which of the pages that share a place is shown there.
  final figuresArea = ValueNotifier(StoryArea.figures);
  final plotArea = ValueNotifier(StoryArea.strands);

  /// What is chosen on its page, or to be shown there next: the link to a
  /// character, and the ids of cards.
  final figure = ValueNotifier<String?>(null);
  final page = ValueNotifier<String?>(null);
  final strand = ValueNotifier<String?>(null);
  final beat = ValueNotifier<String?>(null);
  final event = ValueNotifier<String?>(null);
  final act = ValueNotifier<String?>(null);
  final relation = ValueNotifier<String?>(null);

  /// The id of the scene to be shown next on the scene plan.
  final scene = ValueNotifier<String?>(null);

  /// Whether there is a page for [area]: not all of the story may be shared
  /// with the member.
  bool has(StoryArea area) => editor.access.value.hasPage(area);

  /// Shows a page of the story, if there is one.
  void show(StoryArea area) {
    if (!has(area)) return;
    // First, while it can still be told which one was in front.
    _show?.call(area);
    choose(area);
  }

  /// Makes [area] the one that is shown in its place, without going there.
  void choose(StoryArea area) {
    switch (area) {
      case StoryArea.figures || StoryArea.relations || StoryArea.wishes:
        figuresArea.value = area;
      case StoryArea.strands || StoryArea.structure || StoryArea.timeline:
        plotArea.value = area;
      case StoryArea.scenes || StoryArea.notebook || StoryArea.concept:
    }
  }

  /// Takes back the last step, and shows what that changed.
  void undo() => _undo == null ? editor.undo() : _undo();
  void redo() => _redo == null ? editor.redo() : _redo();

  /// Takes down a thought, above whatever page is in front.
  void capture() => _capture?.call();

  /// Leads anywhere by a few letters, also from above whatever is in front.
  void jump() => _jump?.call();

  /// Shows the manuscript at a line or scene.
  void openBlock(String id) => _openBlock?.call(id);
  void openScene(String id) => _openScene?.call(id);

  /// Goes to where a link leads, on the page it belongs to. Returns false
  /// when that is gone.
  bool open(String ref) {
    final place = StoryBook.of(editor.source).place(ref);
    if (place == null) return false;
    if (place.scene case final scene?) {
      openScene(scene.id);
      return true;
    }
    if (place.figure != null) {
      figure.value = place.ref;
      show(StoryArea.figures);
      return true;
    }
    final card = place.card!;
    if (StoryArea.of(card.kind) case final area? when !has(area)) return false;
    switch (card.kind) {
      case CardKind.page:
        page.value = card.id;
        show(StoryArea.notebook);
      case CardKind.strand:
        strand.value = card.id;
        show(StoryArea.strands);
      case CardKind.beat:
        beat.value = card.id;
        show(StoryArea.strands);
      case CardKind.act:
        act.value = card.id;
        show(StoryArea.structure);
      case CardKind.event:
        event.value = card.id;
        show(StoryArea.timeline);
      case CardKind.relation:
        relation.value = card.id;
        show(StoryArea.relations);
      case CardKind.concept:
        show(StoryArea.concept);
      case CardKind.scene:
        openScene(card.scene);
      case CardKind.figure || CardKind.other:
        return false;
    }
    return true;
  }

  void dispose() {
    for (final notifier in [
      figuresArea,
      plotArea,
      figure,
      page,
      strand,
      beat,
      event,
      act,
      relation,
      scene,
    ]) {
      notifier.dispose();
    }
  }
}
