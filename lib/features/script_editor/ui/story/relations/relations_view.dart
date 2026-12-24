import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../domain/script_source.dart';
import '../../planning/planning_parts.dart' show SourceBuilder;
import '../kit/kit.dart';
import 'figure_panel.dart';
import 'relation_actions.dart';
import 'relation_list.dart';
import 'relation_net.dart';
import 'relation_sheet.dart';

/// What the characters are to each other: a net of them, or the same as a
/// list, and beside it whoever or whatever is chosen.
class RelationsView extends StatefulWidget {
  const RelationsView({super.key, required this.story});
  final StoryDesk story;

  @override
  State<RelationsView> createState() => _RelationsViewState();
}

/// How much there is to show.
enum _Stage { alone, strangers, connected }

class _RelationsViewState extends State<RelationsView> {
  final _net = GlobalKey<RelationNetState>();

  StoryDesk get _desk => widget.story;
  RelationsMemory get _memory => RelationsMemory.of(_desk);

  static _Stage _stageOf(ScriptSource source) {
    final roles = {for (final role in source.roles) role.id};
    // Everybody, by each link that leads to them.
    final who = {for (final id in roles) roleRef(id): roleRef(id)};
    for (final card in source.cards) {
      if (card.type != CardKind.figure.name) continue;
      who[cardRef(card.id)] = roles.contains(card.role)
          ? roleRef(card.role)
          : cardRef(card.id);
    }
    if (who.values.toSet().length < 2) return _Stage.alone;
    return source.cards.any(
          (card) =>
              card.type == CardKind.relation.name &&
              {for (final link in card.links) ?who[link]}.length > 1,
        )
        ? _Stage.connected
        : _Stage.strangers;
  }

  @override
  Widget build(BuildContext context) => SourceBuilder(
    editor: _desk.editor,
    make: _stageOf,
    cards: true,
    builder: (context, stage) => switch (stage) {
      _Stage.alone => StoryEmpty(
        icon: Icons.group_outlined,
        text: 'Beziehungen brauchen mindestens zwei. Wer kommt noch vor?',
        action: 'Neue Figur',
        onAction: () => _desk.open(_desk.editor.addFigure('')),
      ),
      _Stage.strangers => StoryEmpty(
        icon: Icons.sync_alt_rounded,
        text: 'Wer liebt hier wen, wer schuldet wem etwas?',
        action: 'Zwei Figuren verbinden',
        onAction: () => askToConnect(context, _desk),
      ),
      _Stage.connected => ListenableBuilder(
        listenable: Listenable.merge([
          _desk.figure,
          _memory.figure,
          _memory.asList,
          _memory.hints,
        ]),
        builder: (context, _) => LayoutBuilder(builder: _split),
      ),
    },
  );

  Widget _split(BuildContext context, BoxConstraints box) {
    final large = StageText.isLarge(context);
    final aside = large
        ? 420.0
        : box.maxWidth >= 1100
        ? 372.0
        : 324.0;
    final asList =
        _memory.asList.value ??
        (large || MediaQuery.accessibleNavigationOf(context));
    return StorySplit(
      desk: _desk,
      selected: _desk.relation,
      pageTitle: 'Beziehungen',
      splitAt: large ? 1000 : 760,
      listWidth: math.max(300, box.maxWidth - aside - 1),
      find: (book, id) => bondOf(book, book.card(id)) == null ? null : id,
      // Beside the net stands whoever is chosen, or how it works.
      first: (book) => _chosen(book, wide: true)?.ref ?? '',
      list: (context, book, shown) =>
          _board(context, book, asList: asList, wide: shown != null),
      detail: (context, book, id) => _detail(context, book, id, asList: asList),
    );
  }

  Figure? _chosen(StoryBook book, {required bool wide}) {
    final ref =
        (wide ? _desk.figure.value : null) ?? _memory.figure.value ?? '';
    return book.figure(ref);
  }

  void _choose(Figure? figure, {required bool wide}) {
    _desk.relation.value = null;
    _memory.figure.value = figure?.ref;
    if (wide) _desk.figure.value = figure?.ref;
  }

  SharedStage? _shared(StoryBook book) =>
      _memory.hints.value ? _memory.sharedIn(book) : null;

  // ---------------------------------------------------------- Net and list

  Widget _board(
    BuildContext context,
    StoryBook book, {
    required bool asList,
    required bool wide,
  }) {
    final bonds = bondsOf(book), shared = _shared(book);
    final figure = _chosen(book, wide: wide);
    final bond = bondOf(book, book.card(_desk.relation.value ?? ''));
    return Column(
      children: [
        _tools(context, asList: asList, wide: wide),
        Expanded(
          child: asList
              ? RelationList(
                  desk: _desk,
                  book: book,
                  bonds: bonds,
                  shared: shared,
                  figure: figure,
                  inPlace: !wide,
                  onFigure: (figure) => _choose(figure, wide: wide),
                )
              : LayoutBuilder(
                  builder: (context, box) {
                    final sheet = wide || figure == null
                        ? 0.0
                        : math.min(
                            math.max(box.maxHeight * .46, 220.0),
                            math.max(box.maxHeight - 160, box.maxHeight * .5),
                          );
                    return Stack(
                      children: [
                        Positioned.fill(
                          child: RelationNet(
                            key: _net,
                            book: book,
                            bonds: bonds,
                            shared: shared,
                            figure: figure,
                            bond: bond,
                            memory: _memory,
                            covered: sheet,
                            onFigure: (next) => _tapped(
                              next,
                              again: identical(next, figure) && bond == null,
                              wide: wide,
                            ),
                            onBond: (bond) =>
                                _desk.relation.value = bond.card.id,
                            onNothing: () => _choose(
                              // Back from a relation to who was chosen.
                              bond == null ? null : figure,
                              wide: wide,
                            ),
                            onConnect: (a, b) => connect(_desk, a.ref, b.ref),
                            onDelete: (bond) =>
                                deleteBond(context, _desk, bond),
                          ),
                        ),
                        if (figure != null && !wide)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: sheet,
                            child: _FigureSheet(
                              desk: _desk,
                              book: book,
                              figure: figure,
                              bonds: bonds,
                              shared: shared,
                              onClose: () => _choose(null, wide: wide),
                            ),
                          ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// The second tap leads to the sheet.
  void _tapped(Figure figure, {required bool again, required bool wide}) =>
      again ? _desk.open(figure.ref) : _choose(figure, wide: wide);

  Widget _tools(
    BuildContext context, {
    required bool asList,
    required bool wide,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.l,
        StageSpace.s,
        StageSpace.s,
        StageSpace.s,
      ),
      child: Row(
        children: [
          Expanded(
            child: FilterChips<bool>(
              options: const [
                FilterOption(false, 'Netz'),
                FilterOption(true, 'Liste'),
              ],
              selected: asList,
              onSelected: (asList) => _memory.asList.value = asList,
            ),
          ),
          const SizedBox(width: StageSpace.s),
          if (!wide)
            IconButton(
              tooltip: 'Zwei Figuren verbinden',
              onPressed: () => askToConnect(
                context,
                _desk,
                from: _chosen(_desk.editor.story, wide: false)?.ref,
              ),
              icon: const Icon(Icons.add_rounded),
            ),
          MoreMenu(
            tooltip: 'Ansicht',
            items: () => [
              if (!asList && !wide) ...[
                DeskAction(
                  Icons.fit_screen_outlined,
                  'Alles zeigen',
                  () => _net.currentState?.showAll(),
                ),
                DeskAction(
                  Icons.add_rounded,
                  'Größer',
                  () => _net.currentState?.zoomIn(),
                ),
                DeskAction(
                  Icons.remove_rounded,
                  'Kleiner',
                  () => _net.currentState?.zoomOut(),
                ),
              ],
              DeskAction(
                Icons.curtains_outlined,
                'Gemeinsame Szenen andeuten',
                () => _memory.hints.value = !_memory.hints.value,
                checked: _memory.hints.value,
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------- What stands beside

  Widget _detail(
    BuildContext context,
    StoryBook book,
    String id, {
    required bool asList,
  }) {
    final shared = _shared(book);
    if (bondOf(book, book.card(id)) case final bond?) {
      final figure = _chosen(book, wide: true);
      final from = figure != null && bond.has(figure) ? figure : null;
      final wide = id == _desk.relation.value && _isBeside(context);
      return RelationSheet(
        desk: _desk,
        book: book,
        bond: bond,
        shared: _memory.sharedIn(book),
        back: !wide
            ? null
            : from == null
            ? 'Übersicht'
            : 'Alles zu ${nameOf(from)}',
        onBack: () => _choose(from, wide: true),
      );
    }
    final bonds = bondsOf(book);
    if (book.figure(id) case final figure?) {
      return StoryScroll(
        children: [
          StoryPageHead(
            title: nameOf(figure),
            actions: [SheetLink(desk: _desk, figure: figure)],
          ),
          FigureBonds(
            desk: _desk,
            book: book,
            figure: figure,
            bonds: bonds,
            shared: shared,
          ),
        ],
      );
    }
    return RelationsOverview(
      desk: _desk,
      book: book,
      bonds: bonds,
      shared: shared,
      net: !asList,
    );
  }

  /// Whether [context] is still in this view, not on a page above it.
  bool _isBeside(BuildContext context) =>
      identical(context.findAncestorStateOfType<_RelationsViewState>(), this);
}

/// Who is chosen, below the net of a phone.
class _FigureSheet extends StatelessWidget {
  const _FigureSheet({
    required this.desk,
    required this.book,
    required this.figure,
    required this.bonds,
    required this.shared,
    required this.onClose,
  });
  final StoryDesk desk;
  final StoryBook book;
  final Figure figure;
  final List<Bond> bonds;
  final SharedStage? shared;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    // Large text needs the line for the name.
    final large = StageText.isLarge(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.cardTheme.color,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(StageRadius.sheet),
        ),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                StageSpace.l,
                StageSpace.xs,
                StageSpace.xs,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        nameOf(figure),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: StageText.section.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                  if (!large) SheetLink(desk: desk, figure: figure),
                  IconButton(
                    tooltip: 'Schließen',
                    onPressed: onClose,
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                key: ValueKey(figure.ref),
                padding: const EdgeInsets.fromLTRB(
                  StageSpace.l,
                  0,
                  StageSpace.l,
                  StageSpace.xl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FigureBonds(
                      desk: desk,
                      book: book,
                      figure: figure,
                      bonds: bonds,
                      shared: shared,
                    ),
                    if (large)
                      SheetLink(desk: desk, figure: figure, flush: true),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
