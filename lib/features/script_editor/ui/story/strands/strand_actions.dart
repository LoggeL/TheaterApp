import 'package:flutter/material.dart';

import '../../../domain/script_source.dart';
import '../kit/kit.dart';
import 'strand_map.dart';

/// What can be done with a step or a strand: the same on a card, in a row and
/// on its page. Every one is a single step of undo.
class StrandActions {
  const StrandActions(this.context, this.desk);

  /// Of the view, not of the card: that may be gone when a list closes.
  final BuildContext context;
  final StoryDesk desk;

  StrandMap get _map => StrandMap.of(desk.editor.story);

  void _undoable(String message) =>
      showUndo(ScaffoldMessenger.of(context), desk.editor, message);

  /// The entries of a menu. [onPlaced] gets the step after it has moved.
  List<DeskAction> ofStep(
    StrandMap map,
    StoryCard beat, {
    VoidCallback? onOpen,
    VoidCallback? onAdd,
    VoidCallback? onUp,
    VoidCallback? onDown,
    VoidCallback? onPlaced,
    VoidCallback? onDelete,
  }) {
    final keys = hasKeyboard;
    return [
      if (onOpen != null)
        DeskAction(
          Icons.open_in_new_rounded,
          'Öffnen',
          onOpen,
          keys: keys ? 'Leertaste' : null,
        ),
      if (onAdd != null)
        DeskAction(Icons.add_rounded, 'Neuer Schritt darunter', onAdd),
      DeskAction(
        Icons.curtains_outlined,
        'In Szene …',
        map.book.scenes.isEmpty ? null : () => pickScene(beat.id, onPlaced),
      ),
      DeskAction(
        Icons.timeline_rounded,
        'Zu Strang …',
        map.book.strands.isEmpty ? null : () => pickStrand(beat.id, onPlaced),
      ),
      if (onUp != null || onDown != null) ...[
        DeskAction(
          Icons.arrow_upward_rounded,
          'Nach oben',
          onUp,
          keys: keys ? 'Alt+Pfeil hoch' : null,
        ),
        DeskAction(
          Icons.arrow_downward_rounded,
          'Nach unten',
          onDown,
          keys: keys ? 'Alt+Pfeil runter' : null,
        ),
      ],
      DeskAction(
        Icons.add_to_photos_outlined,
        'Szene daraus machen',
        () => makeScene(beat.id, onPlaced),
      ),
      DeskAction(
        Icons.check_circle_outline_rounded,
        'Erzählt',
        () => tell(beat.id),
        checked: beat.done,
        keys: keys ? '$commandKey+Enter' : null,
      ),
      DeskAction(
        Icons.delete_outline_rounded,
        'Löschen',
        onDelete ?? () => deleteStep(beat.id),
        keys: keys ? 'Entf' : null,
        destructive: true,
      ),
    ];
  }

  List<DeskAction> ofStrand(
    StrandMap map,
    StoryCard strand, {
    VoidCallback? onOpen,
    VoidCallback? onRename,
    VoidCallback? onAdd,
    VoidCallback? onDelete,
  }) {
    final strands = map.book.strands, editor = desk.editor;
    final at = strands.indexWhere((s) => s.id == strand.id);
    final count = map.stepsOf(strand.id).length;
    return [
      if (onOpen != null)
        DeskAction(Icons.open_in_new_rounded, 'Öffnen', onOpen),
      if (onRename != null)
        DeskAction(Icons.edit_outlined, 'Umbenennen', onRename),
      if (onAdd != null) DeskAction(Icons.add_rounded, 'Neuer Schritt', onAdd),
      DeskAction(
        Icons.arrow_upward_rounded,
        'Nach oben',
        at <= 0 ? null : () => editor.placeStrand(strand.id, at - 1),
      ),
      DeskAction(
        Icons.arrow_downward_rounded,
        'Nach unten',
        at >= strands.length - 1
            ? null
            : () => editor.placeStrand(strand.id, at + 1),
      ),
      DeskAction(
        Icons.delete_outline_rounded,
        // Says beforehand what goes with it.
        switch (count) {
          0 => 'Strang löschen',
          1 => 'Strang mit seinem Schritt löschen',
          _ => 'Strang mit $count Schritten löschen',
        },
        onDelete ?? () => deleteStrand(strand.id),
        destructive: true,
      ),
    ];
  }

  void tell(String beat) {
    final card = desk.editor.card(beat);
    if (card != null) desk.editor.updateCard(beat, {'done': !card.done});
  }

  void deleteStep(String beat) {
    desk.editor.deleteCard(beat);
    _undoable('Schritt gelöscht');
  }

  /// Its steps belong to it and go as well; undo brings all of them back.
  void deleteStrand(String strand) {
    final count = _map.stepsOf(strand).length;
    desk.editor.deleteStrand(strand);
    _undoable(switch (count) {
      0 => 'Strang gelöscht',
      1 => 'Strang mit einem Schritt gelöscht',
      _ => 'Strang mit $count Schritten gelöscht',
    });
  }

  /// Puts the step at the end of [strand] in [scene].
  void place(String beat, {String? strand, String? scene}) {
    final now = _map.placeOf(beat);
    if (now == null) return;
    final to = (strand: strand ?? now.strand, scene: scene ?? now.scene);
    if (to.strand == now.strand && to.scene == now.scene) return;
    desk.editor.placeStep(
      beat,
      strand: to.strand,
      scene: to.scene,
      index: _map.cell(to.strand, to.scene).length,
    );
  }

  Future<void> pickScene(String beat, [VoidCallback? onPlaced]) async {
    final map = _map, place = map.placeOf(beat);
    if (place == null) return;
    final ref = await pickRef(
      context,
      map.book,
      selected: place.scene.isEmpty ? '' : sceneRef(place.scene),
      kinds: const {RefKind.scene},
      title: 'In welche Szene?',
      none: 'Noch ohne Szene',
    );
    if (ref == null || !context.mounted) return;
    this.place(beat, scene: _idOf(ref));
    onPlaced?.call();
  }

  Future<void> pickStrand(String beat, [VoidCallback? onPlaced]) async {
    final map = _map, place = map.placeOf(beat);
    if (place == null) return;
    final strand = await askStrand(
      title: 'Zu welchem Strang?',
      selected: place.strand,
    );
    if (strand == null || !context.mounted) return;
    this.place(beat, strand: strand);
    onPlaced?.call();
  }

  /// The id of a strand, '' for none, null when nothing was decided.
  Future<String?> askStrand({required String title, String? selected}) async {
    final ref = await pickRef(
      context,
      _map.book,
      selected: selected == null || selected.isEmpty
          ? selected
          : cardRef(selected),
      kinds: const {RefKind.strand},
      title: title,
      none: 'Ohne Strang',
    );
    return ref == null ? null : _idOf(ref);
  }

  static String _idOf(String ref) => ref.substring(ref.indexOf(':') + 1);

  void makeScene(String beat, [VoidCallback? onPlaced]) {
    final editor = desk.editor, map = _map;
    final card = map.book.card(beat);
    if (card == null) return;
    final id = editor.sceneFromBeat(beat, after: map.sceneBefore(card));
    final scene = editor.source.scenes
        .where((SourceScene scene) => scene.id == id)
        .firstOrNull;
    onPlaced?.call();
    _undoable(
      scene == null ? 'Szene angelegt' : '${shortScene(scene)} angelegt',
    );
  }
}

/// What there is to say about a strand in one line: „5 Schritte · Szene 1
/// bis 3, dann offen“, where it breaks off.
String strandFacts(StrandMap map, String strand) {
  final count = map.stepsOf(strand).length, reach = map.reachOf(strand);
  if (count == 0) return 'Noch kein Schritt';
  final steps = Fmt.count(count, 'Schritt', 'Schritte');
  if (reach == null || strand.isEmpty) return steps;
  final first = map.book.scenes[reach.first - 1].number;
  final last = map.book.scenes[reach.last - 1].number;
  if (first.isEmpty || last.isEmpty) return steps;
  final open = map.breaksOff(strand) ? ', dann\u00a0offen' : '';
  return first == last
      ? '$steps · Szene $first$open'
      : '$steps · Szene $first bis $last$open';
}

/// The name of a strand; '' is for the steps without one.
String strandName(StrandMap map, String strand) =>
    switch (map.book.card(strand)) {
      final card? => StoryBook.cardLabel(card),
      _ => 'Ohne Strang',
    };

/// What a step is besides its text: „Wendepunkt, erzählt“.
String stepFacts(StoryCard? card) =>
    [?beatSteps[card?['step']], if (card?.done ?? false) 'erzählt'].join(', ');
