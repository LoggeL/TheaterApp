import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/format.dart';
import '../../domain/script_checks.dart' show sceneName;
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../actions/written_guard.dart';
import 'plain_line.dart';

/// What to do with pasted text.
sealed class PasteChoice {
  const PasteChoice();
}

/// Taken over as recognized.
class PasteParsed extends PasteChoice {
  const PasteParsed(this.parsed);
  final ParsedScript parsed;
}

/// Taken into the line as it is.
class PasteAsLine extends PasteChoice {
  const PasteAsLine(this.text);
  final String text;
}

/// Shows what the editor makes of [text] before it goes into the script.
/// Without a text there is a field to paste it into.
Future<PasteChoice?> showPastePreview(
  BuildContext context,
  ScriptEditor editor, {
  String text = '',
  bool intoLine = false,
}) => showDialog<PasteChoice>(
  context: context,
  builder: (_) => _PasteDialog(editor: editor, text: text, intoLine: intoLine),
);

class _PasteDialog extends StatefulWidget {
  const _PasteDialog({
    required this.editor,
    required this.text,
    required this.intoLine,
  });
  final ScriptEditor editor;
  final String text;

  /// Whether the text could go into the line being written.
  final bool intoLine;

  @override
  State<_PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<_PasteDialog> {
  late final _text = TextEditingController(text: widget.text);
  late final bool _given = widget.text.trim().isNotEmpty;
  ParsedScript _parsed = const ParsedScript();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (_given) _parsed = widget.editor.parse(widget.text);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _changed(String text) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _parsed = widget.editor.parse(text));
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final ParsedScript(:roles, :scenes, :blocks, :unclear) = _parsed;
    final empty = blocks.isEmpty && scenes.isEmpty;
    final guessed = unclear.toSet();
    final rows = <Object>[];
    String? scene;
    for (final (i, block) in blocks.indexed) {
      if (block.sceneId != scene) {
        scene = block.sceneId;
        final heading = scenes.where((s) => s.id == scene).firstOrNull;
        if (heading != null) rows.add(heading);
      }
      rows.add((block, guessed.contains(i)));
    }
    for (final heading in scenes) {
      if (!blocks.any((b) => b.sceneId == heading.id)) rows.add(heading);
    }
    final summary = [
      if (scenes.isNotEmpty) Fmt.count(scenes.length, 'Szene', 'Szenen'),
      Fmt.count(blocks.length, 'Zeile', 'Zeilen'),
    ].join(', ');
    final height = MediaQuery.sizeOf(context).height;
    return WrittenGuard(
      fields: [_text],
      child: AlertDialog(
        title: Text(_given ? 'So kommt es ins Stück' : 'Text einfügen'),
        contentPadding: const EdgeInsets.fromLTRB(
          StageSpace.xl,
          StageSpace.m,
          StageSpace.xl,
          0,
        ),
        content: SizedBox(
          width: 640,
          height: height * .62,
          child: CustomScrollView(
            slivers: [
              SliverList.list(
                children: [
                  if (!_given) ...[
                    TextField(
                      controller: _text,
                      autofocus: true,
                      minLines: 4,
                      maxLines: 8,
                      onChanged: _changed,
                      decoration: const InputDecoration(
                        hintText:
                            'Hier hineinkopieren: aus Word, einer Mail, einem '
                            'PDF oder aus der Tabelle',
                      ),
                    ),
                    const SizedBox(height: StageSpace.m),
                  ],
                  if (empty)
                    Text(
                      'Erkannt werden „ANNA: Text“, Namen in Großbuchstaben über '
                      'dem Text, (Regieanweisungen), „Szene 3 – Titel“ und Cues '
                      'wie „LICHT: Blackout“.',
                      style: quiet,
                    )
                  else
                    Text(summary, style: StageText.button),
                  if (roles.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.xs),
                      child: Text(
                        '${roles.length == 1 ? 'Neue Rolle' : 'Neue Rollen'}: '
                        '${roles.join(', ')}',
                        style: StageText.note,
                      ),
                    ),
                  if (guessed.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.xs),
                      child: Text(
                        '${guessed.length == 1 ? 'Eine Zeile war' : '${guessed.length} Zeilen waren'} '
                        'nicht eindeutig und ${guessed.length == 1 ? 'ist' : 'sind'} '
                        'unten markiert.',
                        style: StageText.note.copyWith(
                          color: StageTheme.amberTone.of(theme.brightness),
                        ),
                      ),
                    ),
                  const SizedBox(height: StageSpace.s),
                ],
              ),
              SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) => switch (rows[i]) {
                  final SourceScene heading => Padding(
                    padding: const EdgeInsets.only(top: 18, bottom: 6),
                    child: Text(
                      [
                        sceneName(heading),
                        if (heading.title.isNotEmpty &&
                            heading.number.isNotEmpty)
                          heading.title,
                      ].join(' · '),
                      style: StageText.section,
                    ),
                  ),
                  (final SourceBlock block, final bool guessed) => _PreviewLine(
                    block: block,
                    guessed: guessed,
                  ),
                  _ => const SizedBox.shrink(),
                },
              ),
            ],
          ),
        ),
        actionsOverflowButtonSpacing: StageSpace.xs,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Abbrechen'),
          ),
          if (_given && widget.intoLine)
            TextButton(
              onPressed: () => Navigator.pop(context, PasteAsLine(widget.text)),
              child: const Text('Als eine Zeile'),
            ),
          FilledButton(
            autofocus: _given,
            onPressed: empty
                ? null
                : () => Navigator.pop(context, PasteParsed(_parsed)),
            child: const Text('Einfügen'),
          ),
        ],
      ),
    );
  }
}

class _PreviewLine extends StatelessWidget {
  const _PreviewLine({required this.block, required this.guessed});
  final SourceBlock block;
  final bool guessed;

  @override
  Widget build(BuildContext context) {
    final line = PlainLine(
      kind: block.kind,
      // Not taken over yet: these are the names themselves.
      speakers: block.roles.join(', '),
      text: block.text,
    );
    if (!guessed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: line,
      );
    }
    final amber = StageTheme.amberTone.of(Theme.of(context).brightness);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: line),
          const SizedBox(width: StageSpace.s),
          Tooltip(
            message: 'Nicht eindeutig, bitte prüfen',
            child: Icon(
              Icons.help_outline_rounded,
              size: 18,
              color: amber,
              semanticLabel: 'Nicht eindeutig',
            ),
          ),
        ],
      ),
    );
  }
}
