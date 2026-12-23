import 'package:flutter/material.dart';

import '../../../../app/deferred_part.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/widgets.dart';
import '../../../../shared/widgets/one_line_segmented_button.dart';
import '../../../scripts/ui/widgets/reader_sheet_frame.dart';
import '../../domain/planning/printouts.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../line_look.dart';
import 'printing/print_job.dart';
import 'printing/printout_pdf_exporter.dart' deferred as pdf;

final _pdf = DeferredPart(pdf.loadLibrary);

/// Asks what to print and sets it: the manuscript, the booklet of a role with
/// its cues, or the cue sheet for the crew.
Future<void> showPrintSheet(
  BuildContext context, {
  required ScriptEditor editor,
  required String title,
  String subtitle = '',
}) {
  _pdf.prepare();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _PrintSheet(
      title: title,
      subtitle: subtitle,
      played: editor.source.played,
      draft: editor.isDraft || editor.hasUnpublished,
    ),
  );
}

class _PrintSheet extends StatefulWidget {
  const _PrintSheet({
    required this.title,
    required this.subtitle,
    required this.played,
    required this.draft,
  });
  final String title, subtitle;
  final ScriptSource played;
  final bool draft;

  @override
  State<_PrintSheet> createState() => _PrintSheetState();
}

class _PrintSheetState extends State<_PrintSheet> {
  var _kind = PrintKind.manuscript;
  bool _withCues = true, _duplex = false, _apart = false, _working = false;

  /// Empty for everyone who speaks.
  final _roles = <String>{};
  late final _parts = roleParts(widget.played);
  late final _cues = () {
    final counts = <BlockKind, int>{};
    for (final scene in cueSheet(widget.played)) {
      for (final cue in scene.cues) {
        counts.update(cue.block.kind, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    return {for (final kind in lineKinds) kind: ?counts[kind]};
  }();
  late final _kinds = {..._cues.keys};

  bool get _ready => switch (_kind) {
    PrintKind.manuscript => widget.played.blocks.any(
      (b) => b.text.trim().isNotEmpty,
    ),
    PrintKind.parts => _parts.isNotEmpty,
    PrintKind.cues => _kinds.isNotEmpty,
  };

  Future<void> _run(Future<void> Function(PrintJob job) send) async {
    if (!await _pdf.ensure(context) || !mounted) return;
    setState(() => _working = true);
    // The sheet says so before the page is busy setting type.
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    try {
      await send(
        PrintJob(
          kind: _kind,
          title: widget.title,
          subtitle: widget.subtitle,
          played: widget.played,
          draft: widget.draft ? DateTime.now() : null,
          withCues: _withCues,
          roleIds: _roles.isEmpty ? null : _roles,
          duplex: _duplex,
          kinds: _kinds.length == _cues.length ? null : _kinds,
          apart: _apart && _kinds.length > 1,
        ),
      );
    } catch (_) {
      if (mounted) {
        showProblem(context, 'Das PDF ließ sich nicht erstellen.');
      }
    }
    if (mounted) setState(() => _working = false);
  }

  @override
  Widget build(BuildContext context) => ReaderSheetFrame(
    title: 'Drucken',
    subtitle: widget.draft
        ? 'Als Entwurf mit dem Datum von heute, bis alles veröffentlicht ist.'
        : '',
    tall: true,
    header: OneLineSegmentedButton<PrintKind>(
      segments: [
        for (final kind in PrintKind.values)
          ButtonSegment(value: kind, label: Text(kind.label)),
      ],
      selected: {_kind},
      showSelectedIcon: false,
      onSelectionChanged: (value) => setState(() => _kind = value.single),
    ),
    footer: _working
        ? Semantics(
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
                  Text('Wird gesetzt …'),
                ],
              ),
            ),
          )
        : Wrap(
            spacing: StageSpace.m,
            runSpacing: StageSpace.s,
            alignment: WrapAlignment.end,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('print-save'),
                onPressed: _ready ? () => _run((j) => pdf.saveJob(j)) : null,
                icon: const Icon(Icons.download_rounded),
                label: const Text('Als PDF'),
              ),
              FilledButton.icon(
                key: const ValueKey('print-run'),
                onPressed: _ready ? () => _run((j) => pdf.printJob(j)) : null,
                icon: const Icon(Icons.print_outlined),
                label: const Text('Drucken'),
              ),
            ],
          ),
    child: ListView(
      padding: ReaderSheetFrame.padding,
      children: switch (_kind) {
        PrintKind.manuscript => _manuscript(),
        PrintKind.parts => _booklets(),
        PrintKind.cues => _cueSheet(),
      },
    ),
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
      'Das ganze Stück mit Personen und Szenen vorneweg. Notizen und '
      'Inhaltsangaben bleiben bei euch.',
    ),
    if (_cues.isNotEmpty)
      RowSheet(
        leading: false,
        children: [
          SwitchRow(
            title: 'Cues mitdrucken',
            subtitle: 'Licht, Ton und alles andere für die Technik',
            value: _withCues,
            first: true,
            last: true,
            onChanged: (value) => setState(() => _withCues = value),
          ),
        ],
      ),
  ];

  List<Widget> _booklets() => [
    if (_parts.isEmpty)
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
          for (final part in _parts)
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
      if (_roles.length != 1 && _parts.length > 1) ...[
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
      _hint('Szene für Szene mit dem Stichwort, auf das die Technik wartet.'),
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
      if (_kinds.length > 1) ...[
        const SizedBox(height: StageSpace.l),
        RowSheet(
          leading: false,
          children: [
            SwitchRow(
              title: 'Eigene Liste je Kategorie',
              subtitle: 'Die Nummern bleiben dieselben',
              value: _apart,
              first: true,
              last: true,
              onChanged: (value) => setState(() => _apart = value),
            ),
          ],
        ),
      ],
    ],
  ];
}
