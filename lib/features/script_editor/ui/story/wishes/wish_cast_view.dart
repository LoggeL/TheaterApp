import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../casting/ui/casting_screen.dart';
import '../kit/kit.dart';
import 'person_label.dart';
import 'wish_board.dart';
import 'wish_hints.dart';
import 'wish_rows.dart';

/// Whom the author imagines in which part, by character or by person, and
/// where that would not work out. Nobody has to be in it: what is open is
/// nothing that is missing.
class WishCastView extends StatefulWidget {
  const WishCastView({super.key, required this.story});
  final StoryDesk story;

  /// From here on the hints stand beside the list.
  static const _split = Breakpoints.editorTwoColumn;
  static const _aside = 380.0;

  @override
  State<WishCastView> createState() => _WishCastViewState();
}

class _WishCastViewState extends State<WishCastView> {
  /// Kept with the page, as another one takes the place of this view.
  static const _kept = 'wish-cast';
  bool _byPerson = false, _hints = false;

  WishBoard? _board;
  WishBoard _boardOf(WishCast cast) =>
      identical(_board?.cast, cast) ? _board! : _board = WishBoard(cast);

  @override
  void initState() {
    super.initState();
    if (PageStorage.maybeOf(context)?.readState(context, identifier: _kept)
        case (final bool byPerson, final bool hints)) {
      _byPerson = byPerson;
      _hints = hints;
    }
  }

  void _keep(VoidCallback change) {
    setState(change);
    PageStorage.maybeOf(
      context,
    )?.writeState(context, (_byPerson, _hints), identifier: _kept);
  }

  @override
  Widget build(BuildContext context) => StoryBuilder(
    editor: widget.story.editor,
    builder: (context, book) => book.figures.isEmpty
        ? StoryEmpty(
            icon: Icons.theater_comedy_outlined,
            text:
                'Sobald es Figuren gibt, kannst du hier festhalten, wen du '
                'vor Augen hast.',
            action: 'Zu den Bögen',
            onAction: () => widget.story.show(StoryArea.figures),
          )
        : WishCastBuilder(
            story: widget.story,
            book: book,
            builder: (context, cast) => LayoutBuilder(
              builder: (context, box) => _page(context, _boardOf(cast), box),
            ),
          ),
  );

  Widget _page(BuildContext context, WishBoard board, BoxConstraints box) {
    final large = StageText.isLarge(context);
    // Before anybody is named there is nothing to stand beside the list.
    final beside =
        box.maxWidth >= WishCastView._split && !large && board.named > 0;
    final least = StageSpace.pageForWidth(box.maxWidth);
    final width = math.min(
      box.maxWidth - least * 2,
      beside ? Breakpoints.wideWidth : Breakpoints.readableWidth,
    );
    final side = (box.maxWidth - width) / 2;
    // As in the programme: the characters left, the people right.
    final wide = !large && width - (beside ? WishCastView._aside : 0) >= 640;
    final list = _byPerson
        ? personRows(widget.story, board, wide: wide)
        : figureRows(widget.story, board, wide: wide);
    return CustomScrollView(
      key: const PageStorageKey('wish-cast-list'),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, StageSpace.l, side, StageSpace.m),
          sliver: SliverToBoxAdapter(child: _head(context, board)),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: side),
          sliver: beside
              ? SliverCrossAxisGroup(
                  slivers: [
                    SliverCrossAxisExpanded(
                      flex: 1,
                      sliver: _group([_choice(context), ...list]),
                    ),
                    SliverConstrainedCrossAxis(
                      maxExtent: WishCastView._aside,
                      sliver: SliverPadding(
                        padding: const EdgeInsets.only(left: StageSpace.xxl),
                        sliver: _group([
                          WishHints(story: widget.story, board: board),
                        ]),
                      ),
                    ),
                  ],
                )
              : _group([
                  if (board.hasHints)
                    SliverToBoxAdapter(
                      child: HintsRow(
                        board: board,
                        open: _hints,
                        onTap: () => _keep(() => _hints = !_hints),
                      ),
                    ),
                  if (board.hasHints && _hints)
                    WishHints(story: widget.story, board: board),
                  _choice(context),
                  ...list,
                ]),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: StageSpace.xxl * 2)),
      ],
    );
  }

  /// Tab goes through one column before the other.
  static Widget _group(List<Widget> slivers) =>
      FocusTraversalGroup(child: SliverMainAxisGroup(slivers: slivers));

  Widget _choice(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.only(bottom: StageSpace.m),
      child: FilterChips<bool>(
        options: const [
          FilterOption(false, 'Nach Figuren'),
          FilterOption(true, 'Nach Menschen'),
        ],
        selected: _byPerson,
        onSelected: (value) => _keep(() => _byPerson = value),
      ),
    ),
  );

  // ----------------------------------------------------------------- Head

  Widget _head(BuildContext context, WishBoard board) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final controller = widget.story.controller;
    final productionId = widget.story.editor.productionId;
    final canCast =
        controller != null &&
        controller.user?.isAdmin == true &&
        controller.productionRecords.any((p) => p['id'] == productionId);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Breakpoints.readableWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: WholeText(
              _state(board),
              style: StageText.section.copyWith(color: scheme.onSurface),
            ),
          ),
          const SizedBox(height: StageSpace.xs),
          if (board.named == 0)
            Padding(
              padding: const EdgeInsets.only(bottom: StageSpace.s),
              child: WholeText(
                'Dann halte hier fest, wer welche Figur spielen könnte. '
                'Du musst niemanden zuordnen, das Stück kommt auch ohne aus.',
                style: StoryField.textStyle.copyWith(color: scheme.onSurface),
              ),
            ),
          WholeText(
            'Das steht nur in der Story, und niemand wird benachrichtigt. '
            '${_settled(board.settled)}',
            style: quiet,
          ),
          if (canCast)
            // Its text begins where everything else does.
            Transform.translate(
              offset: const Offset(-StageSpace.s, 0),
              child: TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
                ),
                onPressed: () => openPage<void>(
                  context,
                  CastingScreen(
                    controller: controller,
                    productionId: productionId,
                  ),
                ),
                child: const Text('Besetzung in der App öffnen'),
              ),
            ),
        ],
      ),
    );
  }

  static String _state(WishBoard board) => switch ((board.named, board.all)) {
    (0, _) => 'Hast du beim Schreiben jemanden vor Augen?',
    (1, 1) => 'Die Figur hat jemanden',
    (final named, final all) when named == all =>
      all == 2
          ? 'Beide Figuren haben jemanden'
          : 'Alle $all Figuren haben jemanden',
    (1, final all) => '1 von $all Figuren hat jemanden',
    (final named, final all) => '$named von $all Figuren haben jemanden',
  };

  static String _settled(int count) => switch (count) {
    0 => 'Die Besetzung in der App bleibt davon unberührt.',
    1 =>
      'Eine Figur ist in der App schon besetzt, daran ändert sich hier '
          'nichts.',
    _ =>
      '$count Figuren sind in der App schon besetzt, daran ändert sich hier '
          'nichts.',
  };
}
