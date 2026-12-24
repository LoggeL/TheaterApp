import 'package:flutter/material.dart';

import '../../../domain/planning/source_memo.dart';
import '../kit/kit.dart';
import 'step_sheet.dart';
import 'strand_grid.dart';
import 'strand_list.dart';
import 'strand_map.dart';
import 'strand_sheet.dart';
import 'strand_writer.dart';

/// The strands of the plot across the scenes: wide as a grid with what is
/// chosen beside it, narrow as lists with a page for the rest.
class StrandsView extends StatefulWidget {
  const StrandsView({super.key, required this.story});
  final StoryDesk story;

  @override
  State<StrandsView> createState() => _StrandsViewState();
}

/// Where one was, for coming back from another page of the plot.
class _Memory {
  final grid = GridMemory();
  final list = ListMemory();
  String? beat, strand;
}

class _StrandsViewState extends State<StrandsView> {
  static final _memories = Expando<_Memory>();

  late StrandWriter _writer;

  /// What stands beside the grid or on its page: `desk.beat` or
  /// `desk.strand`, whichever was chosen last.
  final _opened = ValueNotifier<String?>(null);
  final _map = SourceMemo(
    (source) => StrandMap.of(StoryBook.of(source)),
    cards: true,
  );

  StoryDesk get _desk => widget.story;
  _Memory get _memory => _memories[_desk] ??= _Memory();
  StrandMap _mapNow() => _map.of(_desk.editor.source);

  @override
  void initState() {
    super.initState();
    _opened.addListener(_openedChanged);
    _begin();
  }

  void _begin() {
    _writer = StrandWriter(_desk.editor);
    _writer.addListener(_changed);
    _desk.beat.addListener(_beatChosen);
    _desk.strand.addListener(_strandChosen);
    _desk.editor.cards.addListener(_lookForOpened);
    // Another page may have chosen one of them while this one was away: the
    // one that is new counts.
    final beat = _desk.beat.value, strand = _desk.strand.value;
    _opened.value = strand != null && (beat == null || beat == _memory.beat)
        ? strand
        : beat;
    _lookForOpened();
  }

  void _end(StoryDesk desk) {
    _writer
      ..removeListener(_changed)
      ..dispose();
    desk.beat.removeListener(_beatChosen);
    desk.strand.removeListener(_strandChosen);
    desk.editor.cards.removeListener(_lookForOpened);
    _memories[desk]
      ?..beat = desk.beat.value
      ..strand = desk.strand.value;
  }

  @override
  void didUpdateWidget(StrandsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.story == widget.story) return;
    _end(oldWidget.story);
    _begin();
  }

  @override
  void dispose() {
    _end(_desk);
    _opened.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  void _beatChosen() => _chosen(_desk.beat, _desk.strand);
  void _strandChosen() => _chosen(_desk.strand, _desk.beat);

  /// There is one place for both: what is chosen last takes it.
  void _chosen(ValueNotifier<String?> now, ValueNotifier<String?> other) {
    if (now.value case final id?) {
      _opened.value = id;
      other.value = null;
    } else if (other.value == null) {
      _opened.value = null;
    }
  }

  void _openedChanged() {
    // Going back on a narrow screen clears it here.
    if (_opened.value == null) _desk.beat.value = _desk.strand.value = null;
    if (mounted) setState(() {});
  }

  /// What was opened may be deleted by anybody.
  void _lookForOpened() {
    final id = _opened.value;
    if (id != null && _desk.editor.card(id) == null) _opened.value = null;
  }

  static const _least = 760.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final large = MediaQuery.textScalerOf(context).scale(10) / 10;
      final splitAt = large > 1 ? _least * large : _least;
      final wide = box.maxWidth >= splitAt;
      final beside = _opened.value == null
          ? 0.0
          : (box.maxWidth * .36).clamp(320.0, 420.0);
      return StorySplit(
        desk: _desk,
        selected: _opened,
        // Whatever it is, its own page says so.
        pageTitle: 'Stränge',
        splitAt: splitAt,
        // The sheet stands at the right; without one the grid has all.
        listWidth: !wide ? 300 : box.maxWidth - (beside == 0 ? 0 : beside + 1),
        list: (context, book, _) => Actions(
          actions: {
            UndoTextIntent: CallbackAction<UndoTextIntent>(
              onInvoke: (_) {
                _writer.settle();
                _desk.undo();
                return null;
              },
            ),
          },
          child: _overview(context, wide),
        ),
        detail: (context, book, id) {
          final map = _mapNow(), card = map.book.card(id);
          return switch (card?.kind) {
            CardKind.beat => StepSheet(desk: _desk, map: map, beat: card!),
            CardKind.strand => StrandSheet(
              desk: _desk,
              map: map,
              strand: card!,
            ),
            _ => const SizedBox.shrink(),
          };
        },
      );
    },
  );

  Widget _overview(BuildContext context, bool wide) {
    final map = _mapNow();
    if (map.isEmpty && _writer.now == null) {
      return _Empty(
        onAdd: _writer.strand,
        onStructures: _desk.has(StoryArea.structure)
            ? () => _desk.show(StoryArea.structure)
            : null,
      );
    }
    if (!wide) {
      return StrandList(
        desk: _desk,
        map: map,
        mapNow: _mapNow,
        writer: _writer,
        memory: _memory.list,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GridFacts(map: map),
        const Divider(height: 1),
        Expanded(
          child: StrandGrid(
            desk: _desk,
            map: map,
            mapNow: _mapNow,
            writer: _writer,
            opened: _opened.value,
            memory: _memory.grid,
          ),
        ),
      ],
    );
  }
}

/// Invites to begin, freely or with a pattern.
class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd, required this.onStructures});
  final VoidCallback onAdd;

  /// Null without a page that has them.
  final VoidCallback? onStructures;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: StageSpace.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StoryEmpty(
            icon: Icons.timeline_rounded,
            text:
                'Ein Strang ist eine Frage, die das Stück offen hält: '
                'Was passiert, Schritt für Schritt, bis sie beantwortet ist?',
            action: 'Ersten Strang anlegen',
            onAction: onAdd,
          ),
          if (onStructures != null)
            Transform.translate(
              offset: const Offset(0, -StageSpace.l),
              child: TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                onPressed: onStructures,
                child: const Text(
                  'Lieber mit einer Vorlage beginnen',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// How much there is, and the keys that help to sketch.
class _GridFacts extends StatelessWidget {
  const _GridFacts({required this.map});
  final StrandMap map;

  @override
  Widget build(BuildContext context) {
    final book = map.book, scheme = Theme.of(context).colorScheme;
    final told = book.beats.where((beat) => beat.done).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.l,
        StageSpace.s,
        StageSpace.l,
        StageSpace.m,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              [
                Fmt.count(book.strands.length, 'Strang', 'Stränge'),
                Fmt.count(book.beats.length, 'Schritt', 'Schritte'),
                if (told > 0) '$told erzählt',
              ].join(' · '),
              style: StageText.section.copyWith(color: scheme.onSurface),
            ),
          ),
          if (book.scenes.isEmpty && book.beats.isNotEmpty)
            Text(
              'Noch keine Szenen: Aus jedem Schritt kann eine werden.',
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
          const KeyHint(
            'Tippen: neuer Schritt · Enter: umschreiben · Alt+Pfeil: '
            'verschieben · Entf: löschen',
          ),
        ],
      ),
    );
  }
}
