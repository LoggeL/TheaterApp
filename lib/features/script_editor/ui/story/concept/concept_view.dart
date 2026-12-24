import 'package:flutter/material.dart';

import '../kit/kit.dart';
import 'concept_sheet.dart';
import 'stand.dart';
import 'stand_column.dart';

/// What the play is about, how far it is and what is still open: like the
/// cover of a folder that holds everything about it. The text is written
/// right on it; how the play stands is beside it, and below it where there is
/// no room.
class ConceptView extends StatefulWidget {
  const ConceptView({super.key, required this.story});
  final StoryDesk story;

  /// Of the column beside the text.
  static const sideWidth = 360.0;

  /// Lines one can read, also where there is room for longer ones.
  static const textWidth = 640.0;

  /// The text keeps at least this much beside the column.
  static const _least = 560.0;

  @override
  State<ConceptView> createState() => _ConceptViewState();
}

class _ConceptViewState extends State<ConceptView> {
  // Both keep what they hold when the window gets narrower.
  final _sheet = GlobalKey<ConceptSheetState>();
  final _column = GlobalKey();
  final _pageScroll = ScrollController(), _sideScroll = ScrollController();
  final _memo = StandMemo();

  /// Writing about the play does not build the column again.
  final _kept = KeptPart();

  @override
  void dispose() {
    _pageScroll.dispose();
    _sideScroll.dispose();
    super.dispose();
  }

  void _ask(String field) => _sheet.currentState?.ask(field);

  void _showStand() {
    final column = _column.currentContext;
    if (column == null) return;
    Scrollable.ensureVisible(
      column,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.story, editor = story.editor;
    return Actions(
      // One undo for everything, whichever field it was in.
      actions: {
        UndoTextIntent: CallbackAction<UndoTextIntent>(
          onInvoke: (_) => editor.undo(),
        ),
        RedoTextIntent: CallbackAction<RedoTextIntent>(
          onInvoke: (_) => editor.redo(),
        ),
      },
      child: StoryBuilder(
        editor: editor,
        builder: (context, book) {
          final stand = _memo.of(book);
          final column = _kept(
            [story, stand],
            () => StandColumn(
              key: _column,
              story: story,
              stand: stand,
              onAsk: _ask,
            ),
          );
          return LayoutBuilder(
            builder: (context, box) {
              final side = MediaQuery.textScalerOf(
                context,
              ).scale(ConceptView.sideWidth);
              final wide = box.maxWidth - side >= ConceptView._least;
              final sheet = ConceptSheet(
                key: _sheet,
                story: story,
                book: book,
                stand: stand,
                onStand: wide ? null : _showStand,
              );
              final page = StoryScroll(
                controller: _pageScroll,
                maxWidth: ConceptView.textWidth,
                children: [
                  // In one piece: what was opened stays open, and the way
                  // down to the column is known.
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (wide) const SizedBox(height: StageSpace.xxl),
                      sheet,
                      if (!wide) ...[
                        const Divider(height: StageSpace.xxl * 2),
                        column,
                      ],
                    ],
                  ),
                ],
              );
              if (!wide) return page;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: FocusTraversalGroup(child: page)),
                  VerticalDivider(
                    width: 1,
                    color: Theme.of(context).dividerTheme.color,
                  ),
                  SizedBox(
                    width: side,
                    child: FocusTraversalGroup(
                      child: StoryScroll(
                        controller: _sideScroll,
                        children: [column],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
