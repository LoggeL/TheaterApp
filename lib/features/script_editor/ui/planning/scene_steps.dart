import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../domain/script_editor.dart';
import '../story/kit/kit.dart';
import '../story/kit/kit_menu.dart' show KitMenuButton, KitMenuEntry;
import '../story/strands/strand_writer.dart' show isBlankStep;

/// The steps of the strands that are told in one scene: ticked off, put into
/// another strand, added and taken out again. Written like the plan itself:
/// Enter in a step makes the next one.
class SceneSteps extends StatefulWidget {
  const SceneSteps({
    super.key,
    required this.desk,
    required this.book,
    required this.sceneId,
    this.strand,
  });
  final StoryDesk desk;
  final StoryBook book;
  final String sceneId;

  /// Whose steps one is looking at; a new one goes there.
  final String? strand;

  /// From this width on the strand stands beside the step.
  static const _beside = 420.0;

  @override
  State<SceneSteps> createState() => _SceneStepsState();
}

class _SceneStepsState extends State<SceneSteps> {
  final _titles = <String, FocusNode>{};

  /// Steps whose text was there or is being written: it stays when emptied.
  final _texts = <String>{};

  /// The step a new strand is being named for.
  String? _naming;

  /// Where the last one went.
  String? _last;

  ScriptEditor get _editor => widget.desk.editor;

  @override
  void dispose() {
    for (final node in _titles.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _titleOf(String id) =>
      _titles[id] ??= FocusNode(debugLabel: 'step $id');

  /// The strand of a new step: the one just used, or the one at hand.
  String _strandFor(StoryBook book, List<StoryCard> here) {
    for (final id in [_last, widget.strand, here.lastOrNull?.strand]) {
      if (id != null && book.card(id)?.kind == CardKind.strand) return id;
    }
    return book.strands.length == 1 ? book.strands.single.id : '';
  }

  void _add({StoryCard? after}) {
    final book = _editor.story, here = book.beatsIn(widget.sceneId);
    final strand = after?.strand ?? _strandFor(book, here);
    // Among the others where it is told, so that a strand reads in order.
    final at = book.sceneIndex(widget.sceneId);
    final before =
        after ??
        here.lastOrNull ??
        book.beats
            .where((b) => b.scene.isNotEmpty && book.sceneIndex(b.scene) < at)
            .lastOrNull;
    final id = _editor.together(() {
      final id = _editor.addBeat(
        strand: strand,
        scene: widget.sceneId,
        after: before?.id,
      );
      if (before == null && book.beats.isNotEmpty) {
        _editor.moveCard(id, _editor.story.beats);
      }
      return id;
    });
    _titleOf(id).requestFocus();
  }

  /// Asked of the card as it is now: a key may come before the next frame,
  /// and what was typed just before must not count as empty.
  bool _isBlank(String id) => switch (_editor.card(id)) {
    final beat? => isBlankStep(beat),
    null => false,
  };

  /// Enter: the next step, or the end of the list on an empty one.
  void _next(String id) {
    final beat = _editor.card(id);
    if (beat == null) return;
    if (!_isBlank(id)) return _add(after: beat);
    _titleOf(id).unfocus();
    _editor.deleteCard(id);
  }

  KeyEventResult _key(List<StoryCard> here, int index, KeyEvent event) {
    final beat = here[index];
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.backspace ||
        !_titleOf(beat.id).hasFocus ||
        !_isBlank(beat.id)) {
      return KeyEventResult.ignored;
    }
    _editor.deleteCard(beat.id);
    if (index > 0) _titleOf(here[index - 1].id).requestFocus();
    return KeyEventResult.handled;
  }

  void _assign(StoryCard beat, String strand) {
    _last = strand;
    _editor.placeBeat(beat.id, strand: strand);
  }

  void _named(StoryCard beat, String? name) {
    setState(() => _naming = null);
    if (name == null) return;
    _editor.together(() => _assign(beat, _editor.addStrand(title: name)));
  }

  Future<void> _fetch(BuildContext context) async {
    final book = widget.book;
    final loose = {for (final beat in book.looseBeats) beat.id};
    final chosen = await pickRefs(
      context,
      book,
      kinds: const {RefKind.beat},
      title: 'Welche Schritte gehören hierher?',
      without: {
        for (final beat in book.beats)
          if (!loose.contains(beat.id)) cardRef(beat.id),
      },
    );
    if (chosen == null || chosen.isEmpty) return;
    _editor.together(() {
      for (final ref in chosen) {
        final id = ref.substring(ref.indexOf(':') + 1);
        if (_editor.card(id) != null) {
          _editor.placeBeat(id, scene: widget.sceneId);
        }
      }
    });
  }

  void _delete(BuildContext context, StoryCard beat) {
    _editor.deleteCard(beat.id);
    showUndo(ScaffoldMessenger.of(context), _editor, 'Schritt gelöscht');
  }

  List<DeskAction> _more(BuildContext context, StoryCard beat) => [
    DeskAction(
      Icons.timeline_rounded,
      'Bei den Strängen zeigen',
      () => openRef(context, widget.desk, cardRef(beat.id)),
    ),
    DeskAction(
      Icons.output_rounded,
      'Aus der Szene nehmen',
      () => _editor.placeBeat(beat.id, scene: ''),
    ),
    DeskAction(
      Icons.delete_outline_rounded,
      'Löschen',
      () => _delete(context, beat),
      destructive: true,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final here = widget.book.beatsIn(widget.sceneId);
    return LayoutBuilder(
      builder: (context, box) {
        final beside =
            box.maxWidth >= SceneSteps._beside && !StageText.isLarge(context);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, beat) in here.indexed)
              Focus(
                key: ValueKey(beat.id),
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: (_, event) => _key(here, i, event),
                child: _row(context, beat, beside: beside),
              ),
            Wrap(
              spacing: StageSpace.s,
              children: [
                AddChip(
                  'Schritt',
                  key: const ValueKey('scene-add-step'),
                  said: 'Schritt anlegen',
                  tooltip: 'Was hier für einen Strang geschieht',
                  onTap: _add,
                ),
                if (widget.book.looseBeats.isNotEmpty)
                  AddChip(
                    'Schritt holen',
                    tooltip: 'Schritte, die noch keine Szene haben',
                    onTap: () => _fetch(context),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _row(BuildContext context, StoryCard beat, {required bool beside}) {
    final scheme = Theme.of(context).colorScheme;
    final name = StoryBook.cardLabel(beat);
    if (beat.text.isNotEmpty) _texts.add(beat.id);
    final strand = _naming == beat.id
        ? NameField(
            label: 'Name des neuen Strangs',
            hint: 'Wie heißt der Strang?',
            onDone: (name) => _named(beat, name),
          )
        : _StrandButton(
            book: widget.book,
            value: beat.strand,
            onChanged: (id) => _assign(beat, id),
            onNew: () => setState(() => _naming = beat.id),
          );
    final written = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StoryField(
          'title',
          kind: CardKind.beat,
          caption: false,
          label: 'Schritt',
          value: beat.title,
          hint: 'Was passiert?',
          focusNode: _titleOf(beat.id),
          style: StoryField.textStyle.copyWith(
            fontSize: 15,
            color: beat.done ? scheme.onSurfaceVariant : null,
          ),
          onChanged: (text) => _editor.updateCard(beat.id, {'title': text}),
          onEnter: () => _next(beat.id),
        ),
        if (_texts.contains(beat.id))
          StoryField(
            'text',
            kind: CardKind.beat,
            caption: false,
            about: name,
            value: beat.text,
            style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            onChanged: (text) => _editor.updateCard(beat.id, {'text': text}),
          ),
        if (!beside)
          _naming == beat.id
              ? strand
              : Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: strand,
                ),
      ],
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The box itself, not the room around it, stands at the edge.
        Transform.translate(
          offset: const Offset(-13, 0),
          child: DoneBox(
            done: beat.done,
            label: 'Erzählt: $name',
            onChanged: (done) => _editor.updateCard(beat.id, {'done': done}),
          ),
        ),
        Expanded(
          child: Transform.translate(
            offset: const Offset(-9, 0),
            child: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: written,
            ),
          ),
        ),
        if (beside)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: _naming == beat.id
                ? SizedBox(width: 180, child: strand)
                : strand,
          ),
        MoreMenu(tooltip: 'Mehr zu $name', items: () => _more(context, beat)),
      ],
    );
  }
}

/// The strand of a step: a dot, its name, and all others when pressed.
class _StrandButton extends StatelessWidget {
  const _StrandButton({
    required this.book,
    required this.value,
    required this.onChanged,
    required this.onNew,
  });
  final StoryBook book;
  final String value;
  final ValueChanged<String> onChanged;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final strand = switch (book.card(value)) {
      final card? when card.kind == CardKind.strand => card,
      _ => null,
    };
    final name = strand == null ? 'Ohne Strang' : StoryBook.cardLabel(strand);
    final large = StageText.isLarge(context);
    return KitMenuButton(
      label: 'Strang',
      value: name,
      tooltip: 'Strang',
      entries: () => [
        for (final other in book.strands)
          KitMenuEntry(
            StoryBook.cardLabel(other),
            () {
              if (other.id != value) onChanged(other.id);
            },
            mark: StoryDot(other.color, size: 14),
            chosen: other.id == strand?.id,
          ),
        KitMenuEntry(
          'Ohne Strang',
          () {
            if (value.isNotEmpty) onChanged('');
          },
          mark: const Icon(Icons.circle_outlined, size: 14),
          chosen: strand == null,
        ),
        KitMenuEntry(
          'Neuer Strang …',
          onNew,
          mark: const Icon(Icons.add_rounded),
        ),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (strand == null)
            Icon(
              Icons.circle_outlined,
              size: 10,
              color: scheme.onSurfaceVariant,
            )
          else
            StoryDot(strand.color, size: 8),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              name,
              maxLines: large ? null : 1,
              overflow: large ? null : TextOverflow.ellipsis,
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          Icon(
            Icons.arrow_drop_down_rounded,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

/// Asks for the name of something new right where it will stand. Takes the
/// caret, and is done with Enter or when the caret leaves; [onDone] gets null
/// when nothing was written.
class NameField extends StatefulWidget {
  const NameField({
    super.key,
    required this.label,
    required this.hint,
    required this.onDone,
  });
  final String label, hint;
  final ValueChanged<String?> onDone;

  @override
  State<NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<NameField> {
  final _focus = FocusNode(debugLabel: 'name');
  String _text = '';
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _focus
      ..requestFocus()
      ..addListener(_moved);
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _moved() {
    if (!_focus.hasFocus) _finish();
  }

  void _finish() {
    if (_done) return;
    _done = true;
    final text = _text.trim();
    widget.onDone(text.isEmpty ? null : text);
  }

  @override
  Widget build(BuildContext context) => StoryField(
    'title',
    caption: false,
    label: widget.label,
    hint: widget.hint,
    value: _text,
    focusNode: _focus,
    style: StoryField.textStyle.copyWith(fontSize: 15),
    onChanged: (text) => setState(() => _text = text),
    onEnter: _finish,
  );
}
