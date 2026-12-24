import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/script_source.dart';
import '../../../domain/story/story_search.dart';
import '../kit/kit.dart';
import 'figures_memory.dart';
import 'played_cast.dart';

/// What a row shows; the same again is not built again.
typedef _Look = ({
  String ref,
  String name,
  String facts,
  String color,
  bool shown,
  bool opens,
});

/// All characters: first the roles, then those who are only an idea, and on
/// top a place for a new name.
class FigureList extends StatefulWidget {
  const FigureList({
    super.key,
    required this.story,
    required this.book,
    required this.cast,
    required this.shown,
  });
  final StoryDesk story;
  final StoryBook book;
  final PlayedCast cast;

  /// Whose sheet stands beside the list; null where a row opens a page.
  final String? shown;

  @override
  State<FigureList> createState() => _FigureListState();
}

class _FigureListState extends State<FigureList> {
  late final _memory = FiguresMemory.of(widget.story);
  final _new = TextEditingController();
  late final _query = TextEditingController(text: _memory.query);
  final _find = FocusNode(debugLabel: 'find a character');
  final _rows = <String, (_Look, Widget)>{};

  @override
  void dispose() {
    _new.dispose();
    _query.dispose();
    _find.dispose();
    super.dispose();
  }

  /// A new character is a sheet of the story; the roles come by writing.
  bool get _adds => widget.story.editor.opens(StoryArea.figures);

  /// Opens the sheet of [name], begun when nobody is called like that.
  void _add(String name) {
    final plain = plainText(name, line: true).trim();
    if (plain.isEmpty) return;
    _new.clear();
    final editor = widget.story.editor;
    final known = editor.story.figures
        .where((f) => roleName(f.name) == roleName(plain))
        .firstOrNull;
    final ref = known?.ref ?? editor.addFigure(plain);
    if (known == null) _memory.fresh = ref;
    _close();
    widget.story.figure.value = ref;
  }

  void _open(String ref) => widget.story.figure.value = ref;

  void _look() {
    setState(() => _memory.query ??= '');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _find.requestFocus();
    });
  }

  void _close() {
    if (_memory.query == null) return;
    _query.clear();
    setState(() => _memory.query = null);
  }

  String _factsOf(Figure figure, StoryHit? hit) {
    // Found by something on the sheet: say by what.
    if (hit != null && hit.titleMarks.isEmpty && hit.marks.isNotEmpty) {
      return '${hit.label}: ${hit.excerpt}';
    }
    final character = widget.cast.of(figure);
    final about = figure.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    return [
      if (figure.weight.isNotEmpty)
        ?choicesOf('weight', CardKind.figure)[figure.weight],
      if (character != null && character.lines.isNotEmpty) ...[
        Fmt.count(character.lines.length, 'Zeile', 'Zeilen'),
        Fmt.count(character.scenes.length, 'Szene', 'Szenen'),
      ] else if (character != null && character.silent.isNotEmpty)
        'Ohne Text'
      else if (!figure.inPlay && about.isNotEmpty)
        about
      else
        'Noch ohne Text',
    ].join(' · ');
  }

  Widget _row(BuildContext context, _Look look) {
    final had = _rows[look.ref];
    if (had != null && had.$1 == look) return had.$2;
    final scheme = Theme.of(context).colorScheme;
    final large = StageText.isLarge(context);
    final dot = look.color.isEmpty ? null : StoryDot(look.color);
    final row = SheetRow(
      key: ValueKey('figure-${look.ref}'),
      title: look.name.isEmpty ? 'Figur ohne Namen' : look.name,
      titleStyle: look.name.isEmpty
          ? TextStyle(color: scheme.onSurfaceVariant)
          : null,
      subtitle: look.facts,
      subtitleWidget: Text(
        look.facts,
        maxLines: large ? null : 1,
        overflow: large ? null : TextOverflow.ellipsis,
        style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
      ),
      selected: look.shown,
      // Beside the sheet nothing opens, the choice only moves.
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ?dot,
          if (look.opens && !large)
            Padding(
              padding: EdgeInsets.only(left: dot == null ? 0 : StageSpace.s),
              child: Icon(
                Icons.chevron_right,
                size: 22,
                color: scheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
      onTap: () => _open(look.ref),
    );
    _rows[look.ref] = (look, row);
    return row;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rows.clear();
  }

  // ---------------------------------------------------------------- On top

  static const _padding = EdgeInsets.symmetric(
    horizontal: StageSpace.m,
    vertical: StageSpace.m,
  );

  Widget _top(BuildContext context) {
    final field = TextField(
      key: const ValueKey('figure-new'),
      controller: _new,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.done,
      maxLength: roleNameLimit,
      buildCounter: nearLimitCounter,
      onEditingComplete: () => _add(_new.text),
      decoration: InputDecoration(
        hintText: 'Neue Figur',
        contentPadding: _padding,
        suffixIcon: IconButton(
          tooltip: 'Figur anlegen',
          icon: const Icon(Icons.add_rounded),
          onPressed: () => _add(_new.text),
        ),
      ),
    );
    final tools = [
      IconButton(
        tooltip: _memory.query == null ? 'Figur suchen' : 'Suche schließen',
        isSelected: _memory.query != null,
        icon: Icon(
          _memory.query == null ? Icons.search_rounded : Icons.close_rounded,
          size: 22,
        ),
        onPressed: _memory.query == null ? _look : _close,
      ),
      MoreMenu(
        tooltip: 'Sortieren: ${_memory.sort.label}',
        icon: Icons.sort_rounded,
        items: () => [
          for (final sort in FigureSort.values)
            DeskAction(
              switch (sort) {
                FigureSort.play => Icons.theater_comedy_outlined,
                FigureSort.text => Icons.notes_rounded,
                FigureSort.name => Icons.sort_by_alpha_rounded,
              },
              sort.label,
              () => setState(() => _memory.sort = sort),
              checked: sort == _memory.sort,
            ),
        ],
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (StageText.isLarge(context)) ...[
          if (_adds) field,
          Row(mainAxisAlignment: MainAxisAlignment.end, children: tools),
        ] else
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (_adds) Expanded(child: field),
              const SizedBox(width: StageSpace.xs),
              ...tools,
            ],
          ),
        if (_memory.query != null)
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.s),
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): _close,
              },
              child: TextField(
                key: const ValueKey('figure-find'),
                controller: _query,
                focusNode: _find,
                textInputAction: TextInputAction.search,
                onChanged: (text) => setState(() => _memory.query = text),
                onEditingComplete: () {
                  if (_memory.order.firstOrNull case final ref?) _open(ref);
                },
                decoration: const InputDecoration(
                  hintText: 'Name oder etwas aus dem Bogen',
                  hintMaxLines: 2,
                  contentPadding: _padding,
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book, query = _memory.query?.trim() ?? '';
    final hits = query.isEmpty
        ? null
        : {
            for (final hit in searchStory(
              book,
              query,
              kinds: const {CardKind.figure},
            ))
              hit.ref: hit,
          };
    final figures = [
      for (final figure in book.figures)
        if (hits == null || hits.containsKey(figure.ref)) figure,
    ];
    final roles = _memory.sort.apply(
      figures.where((f) => f.inPlay),
      widget.cast,
    );
    final ideas = _memory.sort.apply(
      figures.where((f) => !f.inPlay),
      widget.cast,
    );
    _memory.order = [
      for (final figure in [...roles, ...ideas]) figure.ref,
    ];
    if (_rows.length > book.figures.length * 2) _rows.clear();

    List<Widget> group(String title, List<Figure> figures) => [
      if (figures.isNotEmpty) ...[
        SliverPadding(
          // Above the text of the rows.
          padding: const EdgeInsets.symmetric(horizontal: StageSpace.xl),
          sliver: SliverToBoxAdapter(
            child: SectionHead(title, count: figures.length, top: StageSpace.l),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
          sliver: SliverList.builder(
            itemCount: figures.length,
            itemBuilder: (context, i) {
              final figure = figures[i];
              return ClipRRect(
                borderRadius: StageRadius.controlAll,
                child: Material(
                  type: MaterialType.transparency,
                  child: _row(context, (
                    ref: figure.ref,
                    name: figure.name,
                    facts: _factsOf(figure, hits?[figure.ref]),
                    color: figure['color'],
                    shown: figure.ref == widget.shown,
                    opens: widget.shown == null,
                  )),
                ),
              );
            },
          ),
        ),
      ],
    ];

    return CustomScrollView(
      key: const PageStorageKey('figures'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            StageSpace.l,
            StageSpace.s,
            StageSpace.l,
            0,
          ),
          sliver: SliverToBoxAdapter(child: _top(context)),
        ),
        ...group('Rollen', roles),
        ...group('Einfälle', ideas),
        if (figures.isEmpty)
          SliverToBoxAdapter(
            child: hits == null
                ? const StoryEmpty(
                    icon: Icons.theater_comedy_outlined,
                    text:
                        'Wer kommt in deinem Stück vor? Schreib oben den '
                        'ersten Namen hin.',
                  )
                : StoryEmpty(
                    icon: Icons.search_off_rounded,
                    text: 'Zu „$query“ gibt es noch keine Figur.',
                    action: '„$query“ anlegen',
                    onAction: () => _add(query),
                  ),
          ),
        const SliverPadding(padding: EdgeInsets.only(bottom: StageSpace.xl)),
      ],
    );
  }
}
