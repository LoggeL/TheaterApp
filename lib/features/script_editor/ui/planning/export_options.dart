import 'package:flutter/material.dart';

import '../../../../shared/widgets.dart';
import '../../domain/export/script_export.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../../domain/story/story_book.dart';
import '../../domain/story/story_dossier.dart';

/// The play as a file its author can go on with elsewhere. What is only for
/// those who write stays out of it unless it is asked for.
class FileExport {
  FileExport(this._editor, {required this.title, required this.subtitle});
  final ScriptEditor _editor;
  final String title, subtitle;

  var format = ExportFormat.word;
  bool aside = false, dossier = false, open = false;

  /// Asked for anew each time: what is shared may change in the meantime.
  ScriptSource get _source =>
      visibleSource(_editor.source, _editor.access.value);

  StoryDossier _dossierOf(ScriptSource source) => buildDossier(
    StoryBook.of(source),
    title: title,
    subtitle: subtitle,
    parts: DossierPart.values.toSet(),
  );

  late final bool ready =
      _editor.source.roles.isNotEmpty || _editor.source.scenes.isNotEmpty;
  late final bool hasAside =
      _editor.source.notes.isNotEmpty ||
      _editor.source.scenes.any((scene) => scene.parked);

  /// Who speaks in which scene is no story yet.
  late final bool hasDossier =
      _source.cards.isNotEmpty ||
      _editor.source.scenes.any((scene) => scene.summary.trim().isNotEmpty);

  ScriptExport build({required bool cues}) {
    final source = _source;
    return exportScript(
      source,
      format: format,
      title: title,
      subtitle: subtitle,
      cues: cues,
      aside: aside,
      dossier: dossier ? _dossierOf(source) : null,
    );
  }
}

/// What hardly anybody needs to change about the file, behind 'Mehr'.
class FileExportOptions extends StatelessWidget {
  const FileExportOptions(this.file, {super.key, required this.onChanged});
  final FileExport file;
  final VoidCallback onChanged;

  void _change(VoidCallback change) {
    change();
    onChanged();
  }

  @override
  Widget build(BuildContext context) => RowSheet(
    leading: false,
    children: [
      SheetRow(
        key: const ValueKey('export-more'),
        title: 'Mehr',
        subtitle: file.open ? null : _summary,
        expanded: file.open,
        trailing: Icon(
          file.open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
        ),
        onTap: () => _change(() => file.open = !file.open),
      ),
      if (file.open) ...[
        Padding(
          padding: const EdgeInsets.all(StageSpace.m),
          child: FilterChips<ExportFormat>(
            options: [
              for (final format in ExportFormat.values)
                FilterOption(format, format.label),
            ],
            selected: file.format,
            onSelected: (format) => _change(() => file.format = format),
          ),
        ),
        if (file.hasAside)
          SwitchRow(
            title: 'Randnotizen und Ablage',
            subtitle: 'Nur in der ${file.format.fileLabel}',
            value: file.aside,
            last: !file.hasDossier,
            onChanged: (on) => _change(() => file.aside = on),
          ),
        if (file.hasDossier)
          SwitchRow(
            title: StoryDossier.name,
            subtitle: 'Nur in der ${file.format.fileLabel}',
            value: file.dossier,
            last: true,
            onChanged: (on) => _change(() => file.dossier = on),
          ),
      ],
    ],
  );

  /// What is behind it; and that private things go along, should it be
  /// closed again.
  String get _summary {
    final along = [
      if (file.aside) 'Randnotizen, Ablage',
      if (file.dossier) StoryDossier.name,
    ];
    return along.isNotEmpty
        ? 'Mit ${along.join(', ')}'
        : [
            'Dateiformat',
            if (file.hasAside) 'Randnotizen',
            if (file.hasDossier) StoryDossier.name,
          ].join(', ');
  }
}
