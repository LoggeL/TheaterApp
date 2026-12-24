import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../shared/layout/breakpoints.dart';
import '../../../../../shared/widgets.dart';
import '../../../../casting/domain/casting.dart' show normalizeName;
import '../../../domain/story/story_book.dart';
import '../../../domain/story/story_words.dart';
import '../../planning/planning_parts.dart' show commandKey, hasKeyboard;
import 'story_refs.dart';

/// What [pickRefs] offers, in the order of its groups.
enum RefKind {
  figure('Figuren'),
  scene('Szenen'),
  strand('Stränge'),
  beat('Schritte'),
  event('Ereignisse'),
  page('Notizen');

  const RefKind(this.label);
  final String label;

  Iterable<String> _refs(StoryBook book) => switch (this) {
    figure => book.figures.map((f) => f.ref),
    // Of the parked ones only those that are linked already.
    scene => book.source.scenes.map((s) => sceneRef(s.id)),
    strand => book.strands.map((c) => cardRef(c.id)),
    beat => book.beats.map((c) => cardRef(c.id)),
    event => book.events.map((c) => cardRef(c.id)),
    page => book.pages.map((c) => cardRef(c.id)),
  };
}

/// Asks what to link to. Returns [selected] with the changes, in the order it
/// had and the new ones behind it, or null when nothing was decided. Links it
/// does not show stay in: those of other kinds, and those that lead nowhere
/// right now.
Future<List<String>?> pickRefs(
  BuildContext context,
  StoryBook book, {
  List<String> selected = const [],
  Set<RefKind> kinds = const {
    RefKind.figure,
    RefKind.scene,
    RefKind.strand,
    RefKind.page,
  },
  String title = 'Verknüpfen',
  Set<String> without = const {},
}) {
  final entries = _entriesOf(book, kinds, without, selected);
  final offered = {for (final entry in entries) entry.place.ref};
  final now = {for (final ref in selected) ?book.place(ref)?.ref};
  return _open<List<String>>(
    context,
    _Picker(
      entries: entries,
      title: title,
      chosen: now,
      onDone: (chosen) => [
        for (final ref in selected)
          if (book.place(ref)?.ref case final place
              when place == null ||
                  chosen.contains(place) ||
                  !offered.contains(place))
            ref,
        for (final ref in chosen)
          if (!now.contains(ref)) ref,
      ],
    ),
  );
}

/// The links [now] with what [picked] has changed about [was], the ones a
/// picker began with: what others linked while it was open stays.
List<String> withPicked(
  List<String> now, {
  required List<String> was,
  required List<String> picked,
}) => [
  for (final ref in now)
    if (picked.contains(ref) || !was.contains(ref)) ref,
  for (final ref in picked)
    if (!was.contains(ref) && !now.contains(ref)) ref,
];

/// The same for a single one, chosen with one tap: the scene of a step, the
/// other half of a relation. Returns '' for [none], which is offered on top,
/// e.g. „Noch keiner Szene zugeordnet“, and null when nothing was decided.
Future<String?> pickRef(
  BuildContext context,
  StoryBook book, {
  String? selected,
  required Set<RefKind> kinds,
  required String title,
  String? none,
  Set<String> without = const {},
}) => _open<String>(
  context,
  _Picker(
    entries: _entriesOf(book, kinds, without, [?selected]),
    title: title,
    none: none,
    chosen: {
      if (selected != null && selected.isNotEmpty)
        ?book.place(selected)?.ref
      else if (none != null)
        '',
    },
  ),
);

Future<T?> _open<T>(BuildContext context, Widget picker) {
  final size = MediaQuery.sizeOf(context);
  if (size.width < Breakpoints.compact) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(height: size.height * .85, child: picker),
      ),
    );
  }
  return showDialog<T>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 520,
        height: math.min(size.height * .8, 720),
        child: Padding(
          padding: const EdgeInsets.only(top: StageSpace.l),
          child: picker,
        ),
      ),
    ),
  );
}

class _Entry {
  _Entry(this.kind, this.place, this.note);
  final RefKind kind;
  final StoryPlace place;

  /// The second line.
  final String note;
  late final _text = normalizeName('${place.label} $note');

  bool matches(List<String> words) => words.every(_text.contains);
}

List<_Entry> _entriesOf(
  StoryBook book,
  Set<RefKind> kinds,
  Set<String> without,
  List<String> selected,
) {
  final hidden = {for (final ref in without) ?book.place(ref)?.ref};
  final chosen = {for (final ref in selected) ?book.place(ref)?.ref};
  return [
    for (final kind in RefKind.values)
      if (kinds.contains(kind))
        for (final ref in kind._refs(book))
          if (book.place(ref) case final place?
              when !hidden.contains(place.ref) &&
                  (!(place.scene?.parked ?? false) ||
                      chosen.contains(place.ref)))
            _Entry(kind, place, _noteOf(book, place)),
  ];
}

String _noteOf(StoryBook book, StoryPlace place) {
  if (place.figure case final figure?) {
    return figure.inPlay ? '' : 'Noch keine Rolle';
  }
  if (place.scene case final scene?) {
    return scene.parked ? 'In der Ablage' : scene.setting;
  }
  final card = place.card!;
  return switch (card.kind) {
    CardKind.beat => book.card(card.strand)?.title ?? '',
    CardKind.event => card['when'],
    CardKind.page => [
      ?pageStates[card.state],
      if (card.folder.isNotEmpty) card.folder,
    ].join(' · '),
    _ => '',
  };
}

class _Picker extends StatefulWidget {
  const _Picker({
    required this.entries,
    required this.title,
    required this.chosen,
    this.onDone,
    this.none,
  });
  final List<_Entry> entries;
  final String title;
  final Set<String> chosen;

  /// What to return for several; without it the first tap decides.
  final List<String> Function(Set<String> chosen)? onDone;
  final String? none;

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late final _chosen = {...widget.chosen};
  late List<_Entry> _found = widget.entries;

  /// What Enter would take, as an index into [_found]; -1 before the first
  /// arrow key.
  int _at = -1;
  final _atKey = GlobalKey();

  bool get _several => widget.onDone != null;

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _find(String text) {
    final words = normalizeName(
      text,
    ).split(' ').where((w) => w.isNotEmpty).toList();
    setState(() {
      _found = [
        for (final entry in widget.entries)
          if (entry.matches(words)) entry,
      ];
      // The first hit is a key away.
      _at = words.isEmpty || _found.isEmpty ? -1 : 0;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _move(int by) {
    if (_found.isEmpty) return;
    setState(() => _at = (_at + by).clamp(0, _found.length - 1));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_atKey.currentContext case final row?) {
        Scrollable.ensureVisible(
          row,
          alignmentPolicy: by > 0
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        );
      }
    });
  }

  void _take(String ref) {
    if (!_several) return Navigator.pop(context, ref);
    setState(() => _chosen.remove(ref) || _chosen.add(ref));
  }

  void _done() => Navigator.pop(context, widget.onDone!(_chosen));

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
      const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
      if (_several) ...{
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _done,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _done,
      },
    },
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(context),
        if (widget.entries.isNotEmpty) _field(context),
        Expanded(child: _list(context)),
      ],
    ),
  );

  Widget _head(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      StageSpace.xl,
      0,
      StageSpace.m,
      StageSpace.m,
    ),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.34,
              child: Text(widget.title, style: StageText.section),
            ),
          ),
        ),
        const SizedBox(width: StageSpace.s),
        if (_several)
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.5,
            child: Tooltip(
              message: hasKeyboard ? '$commandKey+Enter' : '',
              child: FilledButton(
                onPressed: _done,
                child: const Text('Fertig'),
              ),
            ),
          )
        else
          IconButton(
            tooltip: 'Schließen',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded),
          ),
      ],
    ),
  );

  Widget _field(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      StageSpace.l,
      0,
      StageSpace.l,
      StageSpace.s,
    ),
    child: TextField(
      controller: _search,
      // On a phone the keyboard would cover what there is to choose from.
      autofocus: hasKeyboard,
      textInputAction: TextInputAction.search,
      onChanged: _find,
      // Keeps the caret, for the next search.
      onEditingComplete: () {
        if (_at >= 0) _take(_found[_at].place.ref);
      },
      decoration: InputDecoration(
        hintText: 'Suchen',
        contentPadding: const EdgeInsets.all(StageSpace.m),
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: ValueListenableBuilder(
          valueListenable: _search,
          builder: (context, text, _) => text.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'Suche löschen',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    _search.clear();
                    _find('');
                  },
                ),
        ),
      ),
    ),
  );

  Widget _list(BuildContext context) {
    final none = _search.text.isEmpty ? widget.none : null;
    if (_found.isEmpty && none == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: StageSpace.xl),
        child: Align(
          alignment: Alignment.topLeft,
          child: EmptyRow(
            widget.entries.isEmpty
                ? 'Hier gibt es noch nichts zum Auswählen.'
                : 'Nichts gefunden.',
          ),
        ),
      );
    }
    final grouped = widget.entries.any(
      (entry) => entry.kind != widget.entries.first.kind,
    );
    // A heading before the first of its kind.
    final rows = <Object>[?none];
    for (final (i, entry) in _found.indexed) {
      if (grouped && (i == 0 || _found[i - 1].kind != entry.kind)) {
        rows.add(entry.kind);
      }
      rows.add(i);
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(
        StageSpace.s,
        0,
        StageSpace.s,
        StageSpace.l,
      ),
      itemCount: rows.length,
      itemBuilder: (context, i) => switch (rows[i]) {
        final RefKind kind => _GroupTitle(kind.label),
        final int at => _PickRow(
          key: at == _at ? _atKey : ValueKey(_found[at].place.ref),
          title: _found[at].place.label,
          note: _found[at].note,
          mark: PlaceMark(_found[at].place, size: 20),
          chosen: _chosen.contains(_found[at].place.ref),
          several: _several,
          current: at == _at,
          onTap: () => _take(_found[at].place.ref),
        ),
        final Object none => _PickRow(
          title: '$none',
          chosen: _chosen.contains(''),
          several: false,
          onTap: () => _take(''),
        ),
      },
    );
  }
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      StageSpace.l,
      StageSpace.l,
      StageSpace.l,
      StageSpace.xs,
    ),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: StageText.small.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );
}

class _PickRow extends StatelessWidget {
  const _PickRow({
    super.key,
    required this.title,
    this.note = '',
    this.mark,
    required this.chosen,
    required this.several,
    this.current = false,
    required this.onTap,
  });
  final String title, note;
  final Widget? mark;
  final bool chosen, several, current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final large = StageText.isLarge(context);
    return Semantics(
      container: true,
      button: !several,
      checked: several ? chosen : null,
      selected: several ? null : chosen,
      child: Material(
        color: current
            ? scheme.onSurface.withValues(alpha: .08)
            : Colors.transparent,
        borderRadius: StageRadius.controlAll,
        child: InkWell(
          borderRadius: StageRadius.controlAll,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: StageSpace.l,
                vertical: StageSpace.s,
              ),
              child: Row(
                children: [
                  if (mark != null) ...[
                    mark!,
                    const SizedBox(width: StageSpace.m),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: large ? null : 2,
                          overflow: large ? null : TextOverflow.ellipsis,
                          style: StageText.row.copyWith(
                            color: scheme.onSurface,
                            fontWeight: chosen ? FontWeight.w700 : null,
                          ),
                        ),
                        if (note.isNotEmpty)
                          Text(
                            note,
                            maxLines: large ? null : 1,
                            overflow: large ? null : TextOverflow.ellipsis,
                            style: StageText.note.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: StageSpace.s),
                  if (several)
                    Icon(
                      chosen
                          ? Icons.check_circle_rounded
                          : Icons.circle_outlined,
                      size: 22,
                      color: chosen ? scheme.primary : scheme.outline,
                    )
                  else if (chosen)
                    Icon(Icons.check_rounded, color: scheme.primary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
