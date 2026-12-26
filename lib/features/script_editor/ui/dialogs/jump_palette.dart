import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/feedback.dart';
import '../../domain/free/free_text.dart' show firstWords;
import '../../domain/script_source.dart';
import '../../domain/story/story_book.dart';
import '../../domain/story/story_search.dart';
import '../actions/line_actions.dart';
import '../story/kit/kit.dart' show placeIcon, placeWord;
import '../story/story_desk.dart';
import '../workspace/view_tabs.dart';
import '../workspace/workbench.dart';

/// Leads to any page, scene, character or note of the story by what is written
/// there, or does something, by a few letters. [view] is the one in front.
Future<void> showJumpPalette(
  BuildContext context,
  Workbench bench, {
  required EditorView view,
  required ValueChanged<EditorView> onView,
  required List<DeskAction> actions,
  required ValueChanged<String> onFind,
}) async {
  final run = await showDialog<VoidCallback>(
    context: context,
    barrierColor: Colors.black38,
    builder: (_) => _Palette(
      bench: bench,
      view: view,
      onView: onView,
      actions: actions,
      onFind: onFind,
      onGone: () {
        if (context.mounted) showDone(context, 'Das gibt es nicht mehr');
      },
    ),
  );
  run?.call();
}

/// One line of the palette. What it says is asked for once it is in sight.
abstract class _Entry {
  const _Entry();
  IconData get icon;
  String get title;
  List<StoryMark> get titleMarks => const [];

  /// What it is, in one word, or the keys that do the same.
  String get word => '';

  /// The second line.
  String get below => '';
  List<StoryMark> get belowMarks => const [];
  VoidCallback get run;

  /// Something else to do with it.
  ({String label, VoidCallback run})? get also => null;
}

class _Way extends _Entry {
  const _Way(
    this.icon,
    this.title,
    this.run, {
    this.word = '',
    this.query = '',
  });
  @override
  final IconData icon;
  @override
  final String title, word;
  @override
  final VoidCallback run;
  final String query;
  @override
  List<StoryMark> get titleMarks =>
      query.isEmpty ? const [] : marksOf(title, query);
}

class _SceneWay extends _Entry {
  const _SceneWay(this.scene, this.run);
  final SourceScene scene;
  @override
  final VoidCallback run;
  @override
  IconData get icon => Icons.curtains_outlined;
  @override
  String get title => StoryBook.sceneLabel(scene);
  @override
  String get word => scene.parked ? 'Ablage' : 'Szene';
  @override
  String get below {
    final summary = scene.summary.replaceAll(RegExp(r'\s+'), ' ').trim();
    return summary.isEmpty && scene.title.isEmpty
        ? firstWords(scene.draft, most: 60)
        : summary;
  }
}

class _Hit extends _Entry {
  _Hit(this.hit, this.book, this.run, this.lines);
  final StoryHit hit;
  final StoryBook book;
  @override
  final VoidCallback run;

  /// Leads to the lines of a role.
  final VoidCallback? Function(StoryHit hit) lines;

  late final _place = book.place(hit.ref);
  @override
  IconData get icon => _place == null ? Icons.link_rounded : placeIcon(_place);
  @override
  String get title => hit.title;
  @override
  List<StoryMark> get titleMarks => hit.titleMarks;
  @override
  String get word => _place == null ? '' : placeWord(_place);

  /// Where it was found, else where it belongs, else how it goes on.
  late final (String, List<StoryMark>) _second = () {
    final StoryHit(:excerpt, :marks, :label, :where) = hit;
    if (marks.isNotEmpty && !_repeats(excerpt)) {
      final lead = label.isEmpty ? '' : '$label: ';
      return (
        '$lead$excerpt',
        [
          for (final mark in marks)
            (start: mark.start + lead.length, end: mark.end + lead.length),
        ],
      );
    }
    return (
      where.isNotEmpty || _repeats(excerpt) ? where : excerpt,
      const <StoryMark>[],
    );
  }();

  /// Without a title a note goes by how it begins.
  bool _repeats(String excerpt) =>
      excerpt.startsWith(title.replaceFirst(RegExp(r'\s*…$'), ''));

  @override
  String get below => _second.$1;
  @override
  List<StoryMark> get belowMarks => _second.$2;

  @override
  late final also = switch (lines(hit)) {
    final run? => (label: 'Nächste Zeile (Umschalt+Enter)', run: run),
    null => null,
  };
}

class _Palette extends StatefulWidget {
  const _Palette({
    required this.bench,
    required this.view,
    required this.onView,
    required this.actions,
    required this.onFind,
    required this.onGone,
  });
  final Workbench bench;
  final EditorView view;
  final ValueChanged<EditorView> onView;
  final List<DeskAction> actions;
  final ValueChanged<String> onFind;
  final VoidCallback onGone;

  @override
  State<_Palette> createState() => _PaletteState();
}

class _PaletteState extends State<_Palette> {
  final _text = TextEditingController(), _scroll = ScrollController();
  static const _height = 56.0;

  /// As the script is now; every search asks the same one, which keeps what it
  /// has read.
  late final _book = StoryBook.of(widget.bench.editor.source);
  int _marked = 0;
  late List<_Entry> _entries = _first();

  /// Looks in the text of the play; always in sight, below the others.
  _Entry? _inText;

  int get _count => _entries.length + (_inText == null ? 0 : 1);
  _Entry _at(int index) => index < _entries.length ? _entries[index] : _inText!;

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Without a word: the other views and all scenes.
  List<_Entry> _first() => [
    for (final view in EditorView.openFor(_access))
      if (view != widget.view) _view(view),
    for (final scene in widget.bench.desk.scenes)
      _SceneWay(scene, () => widget.bench.openScene(scene.id)),
  ];

  StoryAccess get _access => widget.bench.editor.access.value;

  _Way _view(EditorView view, [String query = '']) => _Way(
    view.icon,
    view.label,
    () => widget.onView(view),
    word: viewKeys(view) ?? 'Ansicht',
    query: query,
  );

  /// The pages that share a view with others.
  static const _areas = {
    StoryArea.relations: 'Beziehungen',
    StoryArea.wishes: 'Wunschbesetzung',
    StoryArea.structure: 'Aufbau',
    StoryArea.timeline: 'Zeitleiste',
  };

  List<_Entry> _find(String query) {
    final wanted = query.trim().toLowerCase();
    if (wanted.isEmpty) return _first();
    // What begins with it comes first, then what has it in its name, then what
    // only speaks of it.
    final begins = <_Entry>[], has = <_Entry>[], texts = <_Entry>[];
    final hits = [
      for (final hit in searchStory(_book, query))
        // The page of that name is among the views.
        if (hit.kind != CardKind.concept || hit.titleMarks.isEmpty) hit,
    ];
    var at = 0;
    while (at < hits.length && _beginsWith(hits[at])) {
      begins.add(_hit(hits[at++]));
    }
    while (at < hits.length && hits[at].titleMarks.isNotEmpty) {
      has.add(_hit(hits[at++]));
    }
    while (at < hits.length) {
      texts.add(_hit(hits[at++]));
    }
    void way(String label, _Way Function() make) {
      final name = label.toLowerCase();
      if (name.startsWith(wanted)) {
        begins.add(make());
      } else if (name.contains(wanted)) {
        has.add(make());
      }
    }

    for (final view in EditorView.openFor(_access)) {
      way(view.label, () => _view(view, query));
    }
    for (final MapEntry(key: area, value: label) in _areas.entries) {
      // One that is all there is on its view has the name of the view already.
      if (!_access.hasPage(area) || EditorView.of(area).label == label) {
        continue;
      }
      way(
        label,
        () => _Way(
          EditorView.of(area).icon,
          label,
          () => widget.bench.story.show(area),
          word: 'Ansicht',
          query: query,
        ),
      );
    }
    for (final action in widget.actions) {
      if (action.run case final run?) {
        way(
          action.label,
          () => _Way(
            action.icon,
            action.label,
            run,
            word: action.keys ?? '',
            query: query,
          ),
        );
      }
    }
    return [...begins, ...has, ...texts];
  }

  static final _number = RegExp(r'^Szene \S+ – $');

  /// Whether nothing but the number of a scene stands before the first place.
  static bool _beginsWith(StoryHit hit) => switch (hit.titleMarks) {
    [final first, ...] =>
      first.start == 0 ||
          hit.kind == CardKind.scene &&
              _number.hasMatch(hit.title.substring(0, first.start)),
    _ => false,
  };

  _Hit _hit(StoryHit hit) => _Hit(hit, _book, () {
    if (!widget.bench.story.open(hit.ref)) widget.onGone();
  }, _lines);

  VoidCallback? _lines(StoryHit hit) {
    final role = _book.figure(hit.ref)?.role;
    if (role == null || (widget.bench.insight.role(role.id)?.lines ?? 0) == 0) {
      return null;
    }
    return () => widget.bench.openRole(role.id);
  }

  void _search(String text) => setState(() {
    _entries = _find(text);
    final query = text.trim();
    _inText = query.length < 2
        ? null
        : _Way(
            Icons.search_rounded,
            'Im Text nach „$query“ suchen',
            () => widget.onFind(query),
          );
    _marked = 0;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  });

  void _mark(int index) {
    if (_count == 0) return;
    setState(() => _marked = index % _count);
    if (!_scroll.hasClients || _marked >= _entries.length) return;
    final position = _scroll.position, top = _marked * _rowHeight;
    if (top < position.pixels) {
      _scroll.jumpTo(top);
    } else if (top + _rowHeight >
        position.pixels + position.viewportDimension) {
      _scroll.jumpTo(top + _rowHeight - position.viewportDimension);
    }
  }

  double get _rowHeight {
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    return _height * math.max(1, scale);
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _mark(_marked + 1);
      case LogicalKeyboardKey.arrowUp:
        _mark(_marked - 1);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        _go(_marked, also: HardwareKeyboard.instance.isShiftPressed);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _go(int index, {bool also = false}) {
    if (index >= _count) return;
    final entry = _at(index);
    Navigator.pop(context, (also ? entry.also?.run : null) ?? entry.run);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget row(int i) => SizedBox(
      height: _rowHeight,
      child: _Row(
        entry: _at(i),
        marked: i == _marked,
        onGo: () => _go(i),
        onAlso: () => _go(i, also: true),
      ),
    );
    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(16, 72, 16, 24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(StageSpace.m),
              child: Focus(
                onKeyEvent: _key,
                child: TextField(
                  controller: _text,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'Szene, Figur, Notiz oder Aktion',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                  // The keyboard on a screen sends no key.
                  onSubmitted: (_) => _go(_marked),
                  onChanged: _search,
                ),
              ),
            ),
            if (_entries.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, StageSpace.l),
                child: Text(
                  'Nichts gefunden.',
                  style: StageText.note.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  controller: _scroll,
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemExtent: _rowHeight,
                  itemCount: _entries.length,
                  itemBuilder: (context, i) => row(i),
                ),
              ),
            if (_inText != null) ...[
              Divider(
                height: 1,
                color: scheme.outlineVariant.withValues(alpha: .6),
              ),
              row(_entries.length),
            ],
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.entry,
    required this.marked,
    required this.onGo,
    required this.onAlso,
  });
  final _Entry entry;
  final bool marked;
  final VoidCallback onGo, onAlso;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final large = StageText.isLarge(context);
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final word = entry.word;
    final lead = large && word.isNotEmpty
        ? entry.below.isEmpty
              ? word
              : '$word · '
        : '';
    return ColoredBox(
      color: marked
          ? StageTheme.selectedTint(theme.brightness)
          : Colors.transparent,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Semantics(
              container: true,
              button: true,
              selected: marked,
              child: InkWell(
                onTap: onGo,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Icon(
                        entry.icon,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: StageSpace.m),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _marks(
                              entry.title,
                              entry.titleMarks,
                              StageText.button.copyWith(
                                fontWeight: FontWeight.w500,
                                color: scheme.onSurface,
                              ),
                            ),
                            if (entry.below.isNotEmpty || lead.isNotEmpty)
                              _marks(
                                '$lead${entry.below}',
                                [
                                  for (final mark in entry.belowMarks)
                                    (
                                      start: mark.start + lead.length,
                                      end: mark.end + lead.length,
                                    ),
                                ],
                                quiet,
                                found: scheme.onSurface,
                              ),
                          ],
                        ),
                      ),
                      if (!large && word.isNotEmpty) ...[
                        const SizedBox(width: StageSpace.m),
                        Text(word, style: quiet),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (entry.also case (:final label, run: _)?)
            Center(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: StageSpace.s),
                child: IconButton(
                  tooltip: label,
                  onPressed: onAlso,
                  icon: const Icon(Icons.subdirectory_arrow_right_rounded),
                  iconSize: 20,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// [text] on one line with what was looked for in it underlined.
  static Widget _marks(
    String text,
    List<StoryMark> marks,
    TextStyle style, {
    Color? found,
  }) {
    if (marks.isEmpty) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final strong = TextStyle(
      fontWeight: FontWeight.w700,
      color: found,
      decoration: TextDecoration.underline,
    );
    var from = 0;
    final spans = <TextSpan>[];
    for (final (:start, :end) in marks) {
      spans
        ..add(TextSpan(text: text.substring(from, start)))
        ..add(TextSpan(text: text.substring(start, end), style: strong));
      from = end;
    }
    spans.add(TextSpan(text: text.substring(from)));
    return Text.rich(
      TextSpan(children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}
