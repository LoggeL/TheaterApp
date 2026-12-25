import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/deferred_part.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/widgets.dart';
import '../../../../shared/widgets/one_line_segmented_button.dart';
import '../../../scripts/data/cue_table.dart';
import '../../../scripts/ui/widgets/reader_sheet_frame.dart';
import '../../domain/export/script_export.dart';
import '../../domain/planning/printouts.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../../domain/story/story_book.dart';
import '../../domain/story/story_dossier.dart';
import '../../state/page_format_store.dart';
import '../line_look.dart';
import 'ensemble_print_options.dart';
import 'export_options.dart';
import 'printing/export_file.dart' deferred as files;
import 'printing/print_job.dart';
import 'printing/printout_pdf_exporter.dart' deferred as pdf;

export 'ensemble_reading.dart' show ensembleReader;
export 'printing/print_job.dart' show PrintKind;

final _pdf = DeferredPart(pdf.loadLibrary);
final _files = DeferredPart(files.loadLibrary);

/// Asks what to print and sets it: the manuscript, which can be taken along as
/// a Word document as well, the booklet of a role with its cues, the cue sheet for the crew, or the story behind it all as a
/// dossier, which can be copied as text as well.
///
/// [kind] is what the sheet begins with; without it the manuscript, or the
/// dossier as long as nothing is written. [memberName] tells the names for
/// whom the author imagines in the parts; without it that is not offered for
/// members. [ensemble] reads who is what in which scene; without it that says
/// only what the script does.
Future<void> showPrintSheet(
  BuildContext context, {
  required ScriptEditor editor,
  required String title,
  String subtitle = '',
  String? Function(String id)? memberName,
  ReadEnsemble? ensemble,
  PrintKind? kind,
}) {
  _pdf.prepare();
  _files.prepare();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _PrintSheet(
      title: title,
      subtitle: subtitle,
      played: editor.source.played,
      file: FileExport(editor, title: title, subtitle: subtitle),
      // Paper cannot be called back either: asked again like for a file.
      story: StoryBook.of(visibleSource(editor.source, editor.access.value)),
      memberName: memberName,
      ensemble: ensemble ?? ensembleReader(editor, null),
      kind: kind,
      draft: editor.isDraft || editor.hasUnpublished,
    ),
  );
}

class _PrintSheet extends StatefulWidget {
  const _PrintSheet({
    required this.title,
    required this.subtitle,
    required this.played,
    required this.file,
    required this.story,
    required this.memberName,
    required this.ensemble,
    required this.kind,
    required this.draft,
  });
  final String title, subtitle;
  final ScriptSource played;
  final FileExport file;
  final StoryBook story;
  final String? Function(String id)? memberName;
  final ReadEnsemble ensemble;
  final PrintKind? kind;
  final bool draft;

  @override
  State<_PrintSheet> createState() => _PrintSheetState();
}

class _PrintSheetState extends State<_PrintSheet> {
  late var _kind =
      widget.kind ??
      (!_written && _all.sections.isNotEmpty
          ? PrintKind.dossier
          : PrintKind.manuscript);
  bool _withCues = true, _duplex = false, _apart = false, _working = false;
  FileExport get _file => widget.file;

  /// The page the author measures the play by.
  final _format = PageFormatStore();

  @override
  void dispose() {
    _format.dispose();
    super.dispose();
  }

  /// Empty for everyone who speaks.
  final _roles = <String>{};
  late final _booklets = roleParts(widget.played);
  late final _cues = () {
    final counts = <BlockKind, int>{};
    for (final scene in cueSheet(widget.played)) {
      for (final cue in scene.cues) {
        counts.update(
          BlockKind.parse(cue.kind),
          (n) => n + 1,
          ifAbsent: () => 1,
        );
      }
    }
    return {for (final kind in lineKinds) kind: ?counts[kind]};
  }();
  late final _kinds = {..._cues.keys};
  late final _written = widget.played.blocks.any(
    (b) => b.text.trim().isNotEmpty,
  );

  late final _ensemble = EnsemblePrint(widget.ensemble);

  /// Everything a dossier could hold, to offer what there is.
  late final _all = _dossierOf(DossierPart.values.toSet(), wishes: true);
  final _parts = {...DossierPart.usual};
  bool _wishes = false, _copied = false;
  String get _copyLabel => _copied ? 'Kopiert' : 'Als Text kopieren';

  StoryDossier _dossierOf(Set<DossierPart> parts, {required bool wishes}) =>
      buildDossier(
        widget.story,
        title: widget.title,
        subtitle: widget.subtitle,
        parts: parts,
        wishes: wishes,
        nameOf: widget.memberName,
      );
  late var _dossier = _dossierOf(_parts, wishes: _wishes);
  void _choose(VoidCallback change) => setState(() {
    change();
    _copied = false;
    _dossier = _dossierOf(_parts, wishes: _wishes);
  });

  bool get _ready => switch (_kind) {
    PrintKind.manuscript => _written,
    PrintKind.parts => _booklets.isNotEmpty,
    PrintKind.cues => _kinds.isNotEmpty,
    PrintKind.ensemble => !_ensemble.plan.isEmpty,
    PrintKind.dossier => _dossier.sections.isNotEmpty,
  };

  Future<void> _run(Future<void> Function(PrintJob job) send) async {
    if (!await _pdf.ensure(context) || !mounted) return;
    await _format.loaded;
    if (!mounted) return;
    await _work(
      () => send(
        PrintJob(
          kind: _kind,
          title: widget.title,
          subtitle: widget.subtitle,
          played: widget.played,
          draft: _draft ? DateTime.now() : null,
          withCues: _withCues,
          format: _format.value,
          roleIds: _roles.isEmpty ? null : _roles,
          duplex: _duplex,
          kinds: _kinds.length == _cues.length ? null : _kinds,
          apart: _apart && _kinds.length > 1,
          dossier: _kind == PrintKind.dossier ? _dossier : null,
          ensemble: _kind == PrintKind.ensemble ? _ensemble.sheet : null,
        ),
      ),
      problem: 'Das PDF ließ sich nicht erstellen.',
    );
  }

  Future<void> _work(
    Future<void> Function() work, {
    required String problem,
  }) async {
    setState(() => _working = true);
    // The sheet says so before the page is busy setting type.
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      await work();
    } catch (_) {
      if (mounted) showProblem(context, problem);
    }
    if (mounted) setState(() => _working = false);
  }

  /// Hands the play over as a file; [button] is what was tapped.
  Future<void> _export(BuildContext button) async {
    final box = button.findRenderObject()! as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    if (!await _files.ensure(context)) return;
    await _format.loaded;
    if (!mounted) return;
    await _work(
      () => files.saveExport(
        _file.build(cues: _withCues),
        _file.format,
        _format.value,
        origin: origin,
      ),
      problem: 'Die Datei ließ sich nicht erstellen.',
    );
  }

  /// A dossier is of the day, whatever the ensemble reads.
  bool get _draft => widget.draft && _kind != PrintKind.dossier;

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: dossierText(_dossier)));
      if (mounted) setState(() => _copied = true);
    } catch (_) {
      if (mounted) showProblem(context, 'Der Text ließ sich nicht kopieren.');
    }
  }

  /// The chosen cues for a spreadsheet; [row] is what was tapped.
  Future<void> _saveTable(BuildContext row) async {
    try {
      await saveCueTable(
        cueSheet(widget.played, kinds: _kinds),
        name: cueTableName(widget.title, version: _draft ? 'Entwurf' : ''),
        origin: shareOrigin(row),
      );
    } catch (_) {
      if (mounted) {
        showProblem(context, 'Die Tabelle ließ sich nicht speichern.');
      }
    }
  }

  void _show(PrintKind kind) => setState(() {
    _kind = kind;
    _copied = false;
  });

  /// Room for all choices or three buttons side by side.
  static const _wide = 460.0;

  /// All of them beside each other, on a phone in two rows. In large type a
  /// third one keeps the names at one size.
  Widget _choice() => LayoutBuilder(
    builder: (context, constraints) {
      final large = StageText.isLarge(context);
      final narrow = constraints.maxWidth < _wide || large;
      const kinds = PrintKind.values;
      final rows = large
          ? [kinds.sublist(0, 2), kinds.sublist(2, 4), kinds.sublist(4)]
          : narrow
          ? [kinds.sublist(0, 2), kinds.sublist(2)]
          : [kinds];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in rows)
            OneLineSegmentedButton<PrintKind>(
              segments: [
                for (final kind in row)
                  ButtonSegment(value: kind, label: Text(kind.label)),
              ],
              selected: {if (row.contains(_kind)) _kind},
              showSelectedIcon: false,
              // The choice may stand in the other row.
              emptySelectionAllowed: narrow,
              onSelectionChanged: (value) {
                if (value.isNotEmpty) _show(value.single);
              },
            ),
        ],
      );
    },
  );

  String get _remark => _kind == PrintKind.dossier
      ? 'Was ihr geplant habt, nur für euch, die schreiben.'
      : _draft
      ? 'Als Entwurf mit dem Datum von heute, bis alles veröffentlicht ist.'
      : '';

  @override
  Widget build(BuildContext context) {
    // In large type everything around the list takes the room of the list:
    // the remark then scrolls with it.
    final large = StageText.isLarge(context);
    return ReaderSheetFrame(
      title: 'Drucken & Exportieren',
      subtitle: large ? '' : _remark,
      tall: true,
      header: _choice(),
      footer: _working
          ? _progress()
          : _kind == PrintKind.manuscript
          ? _manuscriptButtons()
          : _buttons(),
      child: ListView(
        padding: ReaderSheetFrame.padding,
        children: [
          if (large && _remark.isNotEmpty) _hint(_remark),
          ...switch (_kind) {
            PrintKind.manuscript => _manuscript(),
            PrintKind.parts => _bookletList(),
            PrintKind.cues => _cueSheet(),
            PrintKind.ensemble => [EnsemblePrintOptions(_ensemble)],
            PrintKind.dossier => _dossierParts(),
          },
        ],
      ),
    );
  }

  Widget _progress() => Semantics(
    liveRegion: true,
    child: const SizedBox(
      height: 48,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
          SizedBox(width: StageSpace.m),
          Text('Wird erstellt …'),
        ],
      ),
    ),
  );

  Widget _buttons() => LayoutBuilder(
    builder: (context, constraints) {
      final save = OutlinedButton.icon(
        key: const ValueKey('print-save'),
        onPressed: _save,
        icon: const Icon(Icons.download_rounded),
        label: const Text('Als PDF'),
      );
      final print = FilledButton.icon(
        key: const ValueKey('print-run'),
        onPressed: _print,
        icon: const Icon(Icons.print_outlined),
        label: const Text('Drucken'),
      );
      if (_kind != PrintKind.dossier || StageText.isLarge(context)) {
        return Wrap(
          spacing: StageSpace.m,
          runSpacing: StageSpace.s,
          alignment: WrapAlignment.end,
          children: [save, print],
        );
      }
      final copy = TextButton.icon(
        key: const ValueKey('print-copy'),
        onPressed: _ready ? _copy : null,
        icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded),
        label: Semantics(liveRegion: _copied, child: Text(_copyLabel)),
      );
      if (constraints.maxWidth >= _wide) {
        return Row(
          children: [
            copy,
            const Spacer(),
            save,
            const SizedBox(width: StageSpace.m),
            print,
          ],
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          copy,
          const SizedBox(height: StageSpace.xs),
          Row(
            children: [
              Expanded(child: save),
              const SizedBox(width: StageSpace.m),
              Expanded(child: print),
            ],
          ),
        ],
      );
    },
  );

  void Function()? get _save =>
      _ready ? () => _run((j) => pdf.saveJob(j)) : null;
  void Function()? get _print =>
      _ready ? () => _run((j) => pdf.printJob(j)) : null;

  /// To go on with it in Word is what most want of the manuscript.
  Widget _manuscriptButtons() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: StageSpace.s,
    children: [
      Builder(
        builder: (button) => FilledButton.icon(
          key: const ValueKey('export-run'),
          onPressed: _file.ready ? () => _export(button) : null,
          icon: const Icon(Icons.download_rounded),
          label: Text('Als ${_file.format.fileLabel}'),
        ),
      ),
      if (!StageText.isLarge(context))
        Row(
          spacing: StageSpace.m,
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('print-save'),
                onPressed: _save,
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('Als PDF'),
              ),
            ),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('print-run'),
                onPressed: _print,
                icon: const Icon(Icons.print_outlined),
                label: const Text('Drucken'),
              ),
            ),
          ],
        ),
    ],
  );

  Widget _tick(bool checked) => Icon(
    checked ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
    color: checked
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.onSurfaceVariant,
  );

  Widget _hint(String text) => Padding(
    padding: const EdgeInsets.only(bottom: StageSpace.m),
    child: Text(
      text,
      style: StageText.note.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  List<Widget> _manuscript() => [
    _hint(
      'Das ganze Stück mit Personen vorneweg, als Datei zum Weiterschreiben.',
    ),
    if (_cues.isNotEmpty)
      RowSheet(
        leading: false,
        children: [
          SwitchRow(
            title: 'Mit Cues',
            subtitle: 'Licht, Ton und alles andere für die Technik',
            value: _withCues,
            first: true,
            last: true,
            onChanged: (value) => setState(() => _withCues = value),
          ),
        ],
      ),
    if (_file.ready) ...[
      const SizedBox(height: StageSpace.l),
      FileExportOptions(_file, onChanged: () => setState(() {})),
    ],
    // Three buttons in large type would leave no room for the list.
    if (StageText.isLarge(context)) ...[
      const SizedBox(height: StageSpace.l),
      RowSheet(
        leading: false,
        children: [
          SheetRow(
            key: const ValueKey('print-save'),
            title: 'Als PDF',
            trailing: const Icon(Icons.picture_as_pdf_outlined),
            onTap: _save,
          ),
          SheetRow(
            key: const ValueKey('print-run'),
            title: 'Drucken',
            trailing: const Icon(Icons.print_outlined),
            onTap: _print,
          ),
        ],
      ),
    ],
  ];

  List<Widget> _bookletList() => [
    if (_booklets.isEmpty)
      const EmptyRow('Noch spricht keine Rolle.')
    else ...[
      _hint('Die eigenen Zeilen und vor jeder das Stichwort.'),
      RowSheet(
        leading: false,
        children: [
          SheetRow(
            title: 'Alle Rollen',
            subtitle: 'Jede beginnt auf einer neuen Seite',
            checked: _roles.isEmpty,
            trailing: _tick(_roles.isEmpty),
            onTap: () => setState(_roles.clear),
          ),
          for (final part in _booklets)
            SheetRow(
              title: part.role.name,
              subtitle: Fmt.count(part.lines, 'Zeile', 'Zeilen'),
              checked: _roles.contains(part.role.id),
              trailing: _tick(_roles.contains(part.role.id)),
              onTap: () => setState(() {
                if (!_roles.remove(part.role.id)) _roles.add(part.role.id);
              }),
            ),
        ],
      ),
      if (_roles.length != 1 && _booklets.length > 1) ...[
        const SizedBox(height: StageSpace.l),
        RowSheet(
          leading: false,
          children: [
            SwitchRow(
              title: 'Für beidseitigen Druck',
              subtitle: 'Jede Rolle beginnt auf einem neuen Blatt',
              value: _duplex,
              first: true,
              last: true,
              onChanged: (value) => setState(() => _duplex = value),
            ),
          ],
        ),
      ],
    ],
  ];

  List<Widget> _cueSheet() => [
    if (_cues.isEmpty)
      const EmptyRow('Das Stück hat noch keine Cues.')
    else ...[
      _hint(
        'Szene für Szene mit dem Stichwort, auf das die Technik wartet. '
        'Mit einer neuen Ausgabe können sich die Nummern verschieben.',
      ),
      RowSheet(
        children: [
          for (final MapEntry(key: kind, value: count) in _cues.entries)
            SheetRow(
              icon: kind.icon,
              iconColor: kind.color,
              title: kind.label,
              subtitle: Fmt.count(count, 'Cue', 'Cues'),
              checked: _kinds.contains(kind),
              trailing: _tick(_kinds.contains(kind)),
              onTap: () => setState(() {
                if (!_kinds.remove(kind)) _kinds.add(kind);
              }),
            ),
        ],
      ),
      if (_kinds.isNotEmpty) ...[
        const SizedBox(height: StageSpace.l),
        RowSheet(
          leading: false,
          children: [
            if (_kinds.length > 1)
              SwitchRow(
                title: 'Eigene Liste je Kategorie',
                subtitle: 'Die Nummern bleiben dieselben',
                value: _apart,
                first: true,
                onChanged: (value) => setState(() => _apart = value),
              ),
            Builder(
              builder: (context) => SheetRow(
                key: const ValueKey('print-cue-table'),
                title: 'Als Tabelle speichern (CSV)',
                trailing: const Icon(Icons.download_rounded),
                onTap: () => _saveTable(context),
              ),
            ),
          ],
        ),
      ],
    ],
  ];

  List<Widget> _dossierParts() => [
    if (_all.sections.isEmpty)
      const EmptyRow(
        'Noch ist nichts geplant. Was du zu Stoff, Figuren, Strängen und '
        'Szenen festhältst, kommt hier hinein.',
      )
    else ...[
      RowSheet(
        leading: false,
        children: [
          for (final part in DossierPart.values)
            if (_all.summaryOf(part) case final summary?)
              SheetRow(
                title: part.label,
                subtitle: summary,
                checked: _parts.contains(part),
                trailing: _tick(_parts.contains(part)),
                onTap: () => _choose(() {
                  if (!_parts.remove(part)) _parts.add(part);
                }),
              ),
        ],
      ),
      if (_all.hasWishes && _parts.contains(DossierPart.figures)) ...[
        const SizedBox(height: StageSpace.l),
        RowSheet(
          leading: false,
          children: [
            SwitchRow(
              title: 'Wunschbesetzung mitdrucken',
              subtitle:
                  'Wen du dir in den Rollen vorstellst. Gefragt hat sie '
                  'noch niemand.',
              value: _wishes,
              first: true,
              last: true,
              onChanged: (value) => _choose(() => _wishes = value),
            ),
          ],
        ),
      ],
      // Three buttons in large type would leave no room for the list.
      if (StageText.isLarge(context) && _ready) ...[
        const SizedBox(height: StageSpace.l),
        RowSheet(
          leading: false,
          children: [
            SheetRow(
              key: const ValueKey('print-copy'),
              title: _copyLabel,
              trailing: Icon(
                _copied ? Icons.check_rounded : Icons.copy_rounded,
              ),
              onTap: _copy,
            ),
          ],
        ),
      ],
    ],
  ];
}
