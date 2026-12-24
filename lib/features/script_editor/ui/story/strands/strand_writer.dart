import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../domain/script_editor.dart';
import '../../../domain/script_ids.dart';
import '../../../domain/story/story_rank.dart';
import '../kit/kit.dart';
import 'strand_map.dart';

/// What is being written right on the page: the text of a step or the name of
/// a strand, there already or just begun.
class Writing {
  Writing._({
    required this.id,
    required this.kind,
    this.strand = '',
    this.scene = '',
    this.after,
    required this.text,
    required this.isNew,
  }) : focus = FocusNode(debugLabel: 'strands $id');
  final String id;

  /// [CardKind.beat] or [CardKind.strand].
  final CardKind kind;

  /// Where a new step goes: behind [after] in this cell, else as the last.
  final String strand, scene;
  final String? after;
  String text;

  /// Not in the story yet.
  bool isNew;
  final FocusNode focus;

  /// Keeps the caret when the card moves to another place meanwhile.
  final field = GlobalKey(debugLabel: 'strands field');

  bool get isBlank => text.trim().isEmpty;
}

/// A step as it is shown; [card] is null while it is only being written.
typedef StepItem = ({String id, StoryCard? card, String text});

/// Writes steps and names one after the other. What is new becomes a card as
/// soon as one pauses, goes on or leaves, so that undo takes it back as a
/// whole; without a letter it never becomes one.
class StrandWriter extends ChangeNotifier {
  StrandWriter(this._editor);
  final ScriptEditor _editor;

  static const _pause = Duration(seconds: 1);

  Writing? _now;
  Writing? get now => _now;

  /// Whether letters of the field before have gone to what is written now.
  bool _handedOn = false;
  Timer? _timer;

  bool isWriting(String id) => _now?.id == id;

  /// The steps of a cell as they are shown: with the text that is being
  /// written, and the new one that is no card yet.
  List<StepItem> itemsIn(StrandMap map, String strand, String scene) {
    final cards = map.cell(strand, scene), now = _now;
    final fresh =
        now != null &&
        now.kind == CardKind.beat &&
        now.isNew &&
        now.strand == strand &&
        now.scene == scene;
    if (cards.isEmpty && !fresh) return const [];
    final items = <StepItem>[
      for (final card in cards)
        (
          id: card.id,
          card: card,
          text: now?.id == card.id ? now!.text : StoryBook.cardLabel(card),
        ),
    ];
    if (fresh && cards.every((card) => card.id != now.id)) {
      final after = cards.indexWhere((card) => card.id == now.after);
      items.insert(after < 0 ? items.length : after + 1, (
        id: now.id,
        card: null,
        text: now.text,
      ));
    }
    return items;
  }

  Writing? get newStrand => switch (_now) {
    final now? when now.kind == CardKind.strand && now.isNew => now,
    _ => null,
  };

  /// Begins a step behind [after] or as the last of its cell.
  Writing step({
    required String strand,
    required String scene,
    String? after,
    String text = '',
  }) => _begin(
    Writing._(
      id: newScriptId(),
      kind: CardKind.beat,
      strand: strand,
      scene: scene,
      after: after,
      text: text,
      isNew: true,
    ),
  );

  Writing strand({String text = ''}) => _begin(
    Writing._(
      id: newScriptId(),
      kind: CardKind.strand,
      text: text,
      isNew: true,
    ),
  );

  Writing edit(StoryCard card) => _begin(
    Writing._(id: card.id, kind: card.kind, text: card.title, isNew: false),
  );

  Writing _begin(Writing writing) {
    final before = _now;
    _now = writing;
    _handedOn = false;
    if (before != null) _leave(before);
    if (!writing.isBlank && writing.isNew) _saveSoon();
    writing.focus.addListener(() {
      if (!writing.focus.hasFocus && _now == writing) end();
    });
    notifyListeners();
    // The field is there with the next frame, or once it is scrolled to.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (_now == writing) writing.focus.requestFocus();
      })
      ..scheduleFrame();
    return writing;
  }

  /// The field of [of] says [text]. Who types fast is heard there once more
  /// after Enter: what came since then belongs to what is written now.
  void change(Writing of, String text) {
    final now = _now;
    if (now == null) return;
    if (of != now) {
      if (!text.startsWith(of.text)) return;
      final more = text.substring(of.text.length);
      of.text = text;
      text = '${now.text}$more';
      _handedOn = true;
    }
    now.text = text;
    if (now.isNew) {
      _saveSoon();
    } else {
      _editor.updateCard(now.id, {'title': text});
    }
    notifyListeners();
  }

  /// What an Enter in the field of [of] ends. Some keyboards tell of it twice,
  /// as a key and through the field: the second time there is nothing, unless
  /// more was typed in between.
  Writing? enteredIn(Writing? of) =>
      of == null || of == _now || _handedOn ? _now : null;

  void _saveSoon() {
    _timer?.cancel();
    _timer = Timer(_pause, () {
      if (_now case final now?) _save(now);
    });
  }

  /// Makes a card of what is new.
  void _save(Writing writing) {
    if (!writing.isNew || writing.isBlank) return;
    writing.isNew = false;
    final title = writing.text.trim();
    if (writing.kind == CardKind.beat) {
      _editor.addStep(
        writing.id,
        strand: writing.strand,
        scene: writing.scene,
        title: title,
        after: writing.after,
      );
      return;
    }
    final strands = _editor.story.strands;
    _editor.addCard(
      CardKind.strand,
      id: writing.id,
      fields: {
        'title': title,
        'color': nextColor([for (final strand in strands) strand.color]),
        'order': rankAfter(strands, strands.lastOrNull?.id),
      },
    );
  }

  /// Makes what is being written part of the story, so that undo takes back
  /// this and not what was done before it.
  void settle() {
    _timer?.cancel();
    if (_now case final now?) _save(now);
  }

  /// Somebody took away what is being written, or undo did.
  bool get isGone => switch (_now) {
    final now? => !now.isNew && _editor.card(now.id) == null,
    _ => false,
  };

  /// Saves what is still open; a step without a word goes.
  void _leave(Writing writing) {
    _timer?.cancel();
    if (writing.isNew) {
      _save(writing);
    } else if (_editor.card(writing.id) case final card?
        when card.kind == CardKind.beat && isBlankStep(card)) {
      _editor.deleteCard(card.id);
    }
    // Its field goes with the next frame.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => writing.focus.dispose(),
    );
  }

  /// Ends writing and tells what was written last, null when nothing is left
  /// of it.
  String? end() {
    final now = _now;
    if (now == null) return null;
    _now = null;
    _leave(now);
    notifyListeners();
    return _editor.card(now.id)?.id;
  }

  /// Ends without keeping what is new.
  void drop() {
    if (_now case final now?) {
      if (now.isNew) now.text = '';
      end();
    }
  }

  @override
  void dispose() {
    final now = _now;
    _now = null;
    _timer?.cancel();
    // The page is being taken down; others that show the story are not, and
    // cannot be told before that is done.
    if (now != null) scheduleMicrotask(() => _leave(now));
    super.dispose();
  }
}

/// Nothing at all is written about it.
bool isBlankStep(StoryCard card) =>
    card.title.trim().isEmpty &&
    card.text.trim().isEmpty &&
    card['step'].isEmpty &&
    card.links.isEmpty;
