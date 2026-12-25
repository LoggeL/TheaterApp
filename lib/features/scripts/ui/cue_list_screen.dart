import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/deferred_part.dart';
import '../../../app/theme/stage_theme.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/widgets.dart';
import '../data/cue_list_pdf_exporter.dart' deferred as pdf;
import '../data/cue_table.dart';
import '../domain/cue_category.dart';
import '../domain/cue_list.dart';
import '../domain/script_document.dart';
import 'widgets/reader_list.dart';

/// What somebody may do with the written cues of the list. A change and a new
/// cue return the id of the line once it is saved, a new one goes beside the
/// cue given. [ready] says whether it can be done right now.
typedef CueEditing = ({
  ValueGetter<bool> ready,
  Future<String?> Function(ScriptCue cue) change,
  Future<String?> Function(ScriptCue beside) add,
  Future<void> Function(ScriptCue cue) delete,
});

/// The PDF tools load on first use.
final _pdf = DeferredPart(pdf.loadLibrary);

/// The cues of a script in playing order, for the crew: what each is called,
/// the words to wait for and what then happens. Pops with the id of the cue
/// to show in the script.
class CueListScreen extends StatefulWidget {
  const CueListScreen({
    super.key,
    required this.title,
    required this.document,
    this.changes,
    this.nearCueId,
    this.kind,
    this.onKind,
    this.selection = false,
    this.editing,
  });

  /// Of the play.
  final String title;

  /// The script as this device has it; asked again when [changes] tells of
  /// something new.
  final ScriptDocument? Function() document;
  final Listenable? changes;

  /// The line in view in the script: the list opens there.
  final String? nearCueId;

  /// The category to begin with, null for all; [onKind] remembers another.
  final String? kind;
  final ValueChanged<String?>? onKind;

  /// Only some scenes of the play. Their cues are counted among themselves,
  /// and they stay in the app.
  final bool selection;

  /// Null for all who only read.
  final CueEditing? editing;

  @override
  State<CueListScreen> createState() => _CueListScreenState();
}

/// A scene or one of its cues.
typedef _Row = ({CueScene scene, CueEntry? cue});

class _CueListScreenState extends State<CueListScreen> {
  final _list = ReaderListController();
  ScriptDocument? _document;

  /// All cues, and where each line of the script stands.
  List<CueScene> _all = const [];
  Map<String, int> _places = const {};
  List<String> _kinds = const [];
  late String? _kind = widget.kind;
  List<CueScene> _scenes = const [];
  List<_Row> _rows = const [];

  /// Where the list begins; another list when it has to begin elsewhere.
  int _start = 0;
  Key _listKey = UniqueKey();
  bool _working = false;

  @override
  void initState() {
    super.initState();
    _read();
    _beginAt(_places[widget.nearCueId]);
    widget.changes?.addListener(_changed);
  }

  @override
  void dispose() {
    widget.changes?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted || identical(widget.document(), _document)) return;
    final place = _placeInView;
    setState(() {
      _read();
      _beginAt(place);
    });
  }

  void _read() {
    final document = _document = widget.document();
    _all = document == null
        ? const []
        : documentCues(document, automatic: !widget.selection);
    _places = {
      for (final (i, cue) in (document?.cues ?? const <ScriptCue>[]).indexed)
        cue.id: i,
    };
    final found = {
      for (final scene in _all)
        for (final cue in scene.cues) cue.kind,
    };
    _kinds = [
      for (final kind in cueKinds)
        if (found.contains(kind)) kind,
    ];
    _arrange();
  }

  void _arrange() {
    // The category may be gone from this version.
    final kind = _kinds.contains(_kind) ? _kind : null;
    _scenes = cuesOfKinds(_all, kind == null ? null : {kind});
    _rows = [
      for (final scene in _scenes) ...[
        (scene: scene, cue: null),
        for (final cue in scene.cues) (scene: scene, cue: cue),
      ],
    ];
  }

  int _placeOf(_Row row) => _places[(row.cue ?? row.scene.cues.first).id] ?? 0;

  /// The place in the script of the first cue in view.
  int? get _placeInView {
    int? first;
    for (final position in _list.positions) {
      final index = math.max(0, position.index - 1);
      if (position.itemTrailingEdge <= 0 || index >= _rows.length) continue;
      if (first == null || index < first) first = index;
    }
    // At the very top it stays there.
    return first == null || first == 0 ? null : _placeOf(_rows[first]);
  }

  /// Lets the list begin with the first cue from [place] in the script on.
  void _beginAt(int? place) {
    _listKey = UniqueKey();
    var at = place == null
        ? 0
        : _rows.indexWhere((row) => row.cue != null && _placeOf(row) >= place);
    if (at < 0) at = _rows.length - 1;
    // The first cue of a scene comes with its heading; above all of them is
    // the note.
    if (at > 0 && _rows[at - 1].cue == null) at--;
    _start = at <= 0 ? 0 : at + 1;
  }

  void _choose(String? kind) {
    final place = _placeInView;
    setState(() {
      _kind = kind;
      _arrange();
      _beginAt(place);
    });
    widget.onKind?.call(kind);
  }

  Future<void> _edit(
    Future<String?> Function(ScriptCue) write,
    String id,
  ) async {
    final cue = _document?.cues.where((c) => c.id == id).firstOrNull;
    if (cue == null) return;
    final saved = await write(cue);
    if (saved == null || !mounted || _kind == null) return;
    // What was just written has to be there to see.
    if (_scenes.every((s) => s.cues.every((c) => c.id != saved))) _choose(null);
  }

  /// Changing the cue of a row; there is nothing to change about those the
  /// app works out itself.
  Widget? _editButton(CueEntry cue) {
    final editing = widget.editing;
    if (editing == null) return null;
    // The columns stay in line.
    if (cue.kind == 'autoMicrophone') {
      return const SizedBox(width: kMinInteractiveDimension);
    }
    return ListenableBuilder(
      listenable: widget.changes ?? const AlwaysStoppedAnimation(null),
      builder: (context, _) {
        final ready = editing.ready();
        return PopupMenuButton<VoidCallback>(
          key: ValueKey('cue-edit-${cue.id}'),
          enabled: ready,
          tooltip: ready ? '${cue.name} ändern' : 'Nur mit Verbindung',
          iconColor: Theme.of(context).colorScheme.onSurfaceVariant,
          icon: const Icon(Icons.edit_outlined, size: 20),
          onSelected: (action) => editing.ready() ? action() : null,
          itemBuilder: (_) => [
            PopupMenuItem(
              value: () => _edit(editing.change, cue.id),
              child: const Text('Cue ändern'),
            ),
            PopupMenuItem(
              value: () => _edit(editing.add, cue.id),
              child: const Text('Cue ergänzen'),
            ),
            PopupMenuItem(
              value: () => _edit((cue) async {
                await editing.delete(cue);
                return null;
              }, cue.id),
              child: const Text('Cue löschen'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _print() async {
    if (!await _pdf.ensure(context) || !mounted) return;
    setState(() => _working = true);
    try {
      await pdf.printCueList(
        _scenes,
        title: widget.title,
        edition: _document?.edition,
      );
    } catch (_) {
      if (mounted) showProblem(context, 'Das PDF ließ sich nicht erstellen.');
    }
    if (mounted) setState(() => _working = false);
  }

  Future<void> _save(BuildContext button) async {
    final edition = _document?.edition;
    try {
      await saveCueTable(
        _scenes,
        name: cueTableName(
          widget.title,
          version: edition == null ? '' : 'Ausgabe $edition',
        ),
        origin: shareOrigin(button),
      );
    } catch (_) {
      if (mounted) {
        showProblem(context, 'Die Tabelle ließ sich nicht speichern.');
      }
    }
  }

  String get _note => widget.selection
      ? 'Gezählt sind die Cues in den Szenen, die du liest. Die Nummern '
            'können sich noch ändern.'
      : switch (_document?.edition) {
          final edition? =>
            'Die Nummern gelten für Ausgabe $edition. Kommt ein Cue dazu oder '
                'fällt einer weg, verschieben sie sich.',
          null =>
            'Mit einer neuen Fassung können sich die Nummern verschieben.',
        };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      titleSpacing: 0,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Cue-Liste',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          Text(
            [
              if (_document?.edition case final edition? when !widget.selection)
                'Ausgabe $edition',
              widget.title,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      actions: [
        if (!widget.selection && _rows.isNotEmpty)
          Builder(
            builder: (button) => PopupMenuButton<VoidCallback>(
              key: const ValueKey('cue-list-take'),
              tooltip: 'Drucken oder speichern',
              icon: const Icon(Icons.print_outlined),
              enabled: !_working,
              onOpened: _pdf.prepare,
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _print,
                  child: const Text('Drucken / PDF'),
                ),
                PopupMenuItem(
                  value: () => _save(button),
                  child: const Text('Als Tabelle speichern (CSV)'),
                ),
              ],
            ),
          ),
      ],
    ),
    body: LayoutBuilder(
      builder: (context, constraints) {
        final side = pageSide(constraints.maxWidth, maxWidth: _maxWidth);
        // Beside each other as long as each has room for a few words.
        final wide =
            constraints.maxWidth >= Breakpoints.compact &&
            !StageText.isLarge(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_working) const LinearProgressIndicator(minHeight: 2),
            if (_kinds.length > 1)
              FilterChips<String?>(
                scroll: true,
                padding: EdgeInsets.fromLTRB(
                  side,
                  StageSpace.xs,
                  side,
                  StageSpace.xs,
                ),
                options: [
                  const FilterOption(null, 'Alle', key: ValueKey('cues-all')),
                  for (final kind in _kinds)
                    FilterOption(
                      kind,
                      cueKindLabel(kind),
                      key: ValueKey('cues-$kind'),
                    ),
                ],
                selected: _kinds.contains(_kind) ? _kind : null,
                onSelected: _choose,
              ),
            Expanded(
              child: _rows.isEmpty
                  ? const SingleChildScrollView(
                      child: EmptyState(
                        icon: Icons.tune_rounded,
                        title: 'Hier stehen noch keine Cues.',
                      ),
                    )
                  : _buildList(side, wide: wide),
            ),
          ],
        );
      },
    ),
  );

  static const double _maxWidth = 920;

  Widget _buildList(double side, {required bool wide}) => ReaderList(
    key: _listKey,
    controller: _list,
    initialIndex: _start,
    itemCount: _rows.length + 1,
    padding: EdgeInsets.only(
      bottom: StageSpace.xxl + MediaQuery.paddingOf(context).bottom,
    ),
    itemBuilder: (context, i) => i == 0
        ? Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: PageNote(_note),
          )
        : switch (_rows[i - 1]) {
            (:final scene, cue: null) => Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: SectionHead(scene.name),
            ),
            (scene: _, cue: final cue?) => _CueRow(
              key: ValueKey('cue-row-${cue.id}'),
              cue: cue,
              side: side,
              wide: wide,
              onTap: () => Navigator.pop(context, cue.id),
              action: _editButton(cue),
            ),
          },
  );
}

/// One cue: its name, what to wait for and what happens, on wide pages beside
/// each other.
class _CueRow extends StatelessWidget {
  const _CueRow({
    super.key,
    required this.cue,
    required this.side,
    required this.wide,
    required this.onTap,
    this.action,
  });
  final CueEntry cue;
  final double side;
  final bool wide;
  final VoidCallback onTap;

  /// At the end of the row, with large text at the end of the name.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final large = StageText.isLarge(context);
    final info = cueCategoryInfo(cue.kind);
    final ink = StageTheme.tintedLabel(info.color, theme.brightness).foreground;
    final quiet = StageText.note.copyWith(
      fontSize: 14,
      color: scheme.onSurfaceVariant,
    );
    final name = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!large) ...[
          Icon(info.icon, size: 18, color: ink),
          const SizedBox(width: StageSpace.s),
        ],
        Expanded(
          child: Text(cue.name, style: StageText.button.copyWith(color: ink)),
        ),
      ],
    );
    final signal = Text.rich(switch (cue.after) {
      null => const TextSpan(text: CueSignal.none),
      final after => TextSpan(
        children: [
          if (after.speaker.isNotEmpty)
            TextSpan(
              text: '${after.speaker}: ',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          TextSpan(
            text: after.words,
            style: after.isDirection
                ? const TextStyle(fontStyle: FontStyle.italic)
                : null,
          ),
        ],
      ),
    }, style: quiet);
    final text = Text(
      cue.text,
      style: StageText.row.copyWith(color: scheme.onSurface),
    );
    Widget withAction(Widget child) => switch (action) {
      null => child,
      final action => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: child),
          action,
        ],
      ),
    };
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: StageSpace.m),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 148, child: name),
                const SizedBox(width: StageSpace.l),
                Expanded(child: signal),
                const SizedBox(width: StageSpace.l),
                Expanded(child: text),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                large ? withAction(name) : name,
                const SizedBox(height: StageSpace.xs),
                signal,
                const SizedBox(height: StageSpace.xs),
                text,
              ],
            ),
    );
    return Semantics(
      container: true,
      button: true,
      onTapHint: 'Im Drehbuch zeigen',
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: side),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: .6),
                ),
              ),
            ),
            child: large ? content : withAction(content),
          ),
        ),
      ),
    );
  }
}
