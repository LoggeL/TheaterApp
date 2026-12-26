import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/widgets/notice_bar.dart';
import '../../domain/script_editor.dart';
import '../../domain/story/story_words.dart';
import '../../domain/unsent_text.dart';

/// Says that there are texts to decide about; [onOpen] shows them.
class TextConflictsBar extends StatelessWidget {
  const TextConflictsBar({
    super.key,
    required this.texts,
    this.detail,
    required this.onOpen,
  });
  final List<TextConflict> texts;
  final String? detail;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => NoticeBar(
    texts.length == 1
        ? 'Ein Text von dir steht nicht im Drehbuch.'
        : '${texts.length} Texte von dir stehen nicht im Drehbuch.',
    detail: detail,
    icon: Icons.call_split_rounded,
    actionLabel: 'Ansehen',
    onAction: onOpen,
  );
}

/// The texts outside of the lines that were not taken over, to choose one of
/// two or, without a place left, to copy and to give up. Closes after the
/// last one.
Future<void> showTextConflicts(BuildContext context, ScriptEditor editor) =>
    showDialog<void>(
      context: context,
      builder: (_) => _TextConflictsDialog(editor: editor),
    );

class _TextConflictsDialog extends StatefulWidget {
  const _TextConflictsDialog({required this.editor});
  final ScriptEditor editor;

  @override
  State<_TextConflictsDialog> createState() => _TextConflictsDialogState();
}

class _TextConflictsDialogState extends State<_TextConflictsDialog> {
  @override
  void initState() {
    super.initState();
    widget.editor.addListener(_changed);
  }

  @override
  void dispose() {
    widget.editor.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (widget.editor.textConflicts.isEmpty &&
        (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.pop(context);
    } else {
      setState(() {});
    }
  }

  Future<void> _discard(TextConflict text) async {
    final confirmed = await confirmDestructive(
      context,
      title: 'Text verwerfen?',
      message:
          'Er steht nur noch auf diesem Gerät. Das lässt sich nicht '
          'rückgängig machen.',
      confirmLabel: 'Verwerfen',
    );
    if (confirmed) widget.editor.resolveText(text.id, keepMine: false);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nicht übernommen'),
    contentPadding: const EdgeInsets.fromLTRB(
      StageSpace.xl,
      StageSpace.m,
      StageSpace.xl,
      0,
    ),
    content: SizedBox(
      width: 560,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final text in widget.editor.textConflicts)
              Padding(
                key: ValueKey('text-conflict-${text.id}'),
                padding: const EdgeInsets.only(bottom: StageSpace.l),
                child: _TextConflictCard(
                  text: text,
                  onDecide: ({required keepMine}) =>
                      widget.editor.resolveText(text.id, keepMine: keepMine),
                  onDiscard: () => _discard(text),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Schließen'),
      ),
    ],
  );
}

class _TextConflictCard extends StatefulWidget {
  const _TextConflictCard({
    required this.text,
    required this.onDecide,
    required this.onDiscard,
  });
  final TextConflict text;
  final void Function({required bool keepMine}) onDecide;
  final VoidCallback onDiscard;

  @override
  State<_TextConflictCard> createState() => _TextConflictCardState();
}

class _TextConflictCardState extends State<_TextConflictCard> {
  /// What came of copying.
  bool? _copied;

  Future<void> _copy() async {
    bool copied;
    try {
      await Clipboard.setData(ClipboardData(text: widget.text.mine));
      copied = true;
    } catch (_) {
      copied = false;
    }
    if (mounted) setState(() => _copied = copied);
  }

  static String _what(TextConflict text) => switch (text.field) {
    final field when text.type == EntryType.card => cardFieldLabel(
      field,
      text is StoryTextConflict ? text.kind : null,
    ),
    'title' => 'Titel',
    'number' => 'Nummer',
    'summary' => 'Inhalt',
    'draft' => 'Freier Text',
    'setting' => 'Ort und Zeit',
    'name' => 'Name',
    'actor' => 'Gespielt von',
    'microphone' => 'Mikrofon',
    'description' => 'Figurennotiz',
    _ => text.type == EntryType.note ? 'Randnotiz' : 'Zeile',
  };

  static String _gone(EntryType type) => switch (type) {
    EntryType.block => 'Diese Zeile gibt es nicht mehr.',
    EntryType.scene => 'Diese Szene gibt es nicht mehr.',
    EntryType.role => 'Diese Rolle gibt es nicht mehr.',
    EntryType.note => 'Die Randnotiz oder ihre Stelle gibt es nicht mehr.',
    EntryType.card => 'Diesen Eintrag gibt es nicht mehr.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), text = widget.text, theirs = text.theirs;
    final (:fill, :foreground) = NoticeBar.colors(
      NoticeTone.accent,
      theme.brightness,
    );
    final quiet = StageText.small.copyWith(
      color: StageTheme.legible(theme.colorScheme.onSurfaceVariant, fill),
    );
    Widget version(String title, String said) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: quiet),
        const SizedBox(height: StageSpace.xs),
        if (said.trim().isEmpty)
          Text('Nichts', style: StageText.note.copyWith(color: quiet.color))
        else
          SelectableText(
            said,
            style: StageText.note.copyWith(
              fontSize: 15,
              height: 1.45,
              color: foreground,
            ),
          ),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: StageRadius.controlAll,
      ),
      child: Padding(
        padding: const EdgeInsets.all(StageSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                [if (text.where.isNotEmpty) text.where, _what(text)].join(', '),
                style: StageText.button.copyWith(color: foreground),
              ),
            ),
            if (theirs == null)
              Text(
                _gone(text.type),
                style: StageText.note.copyWith(color: foreground),
              ),
            const SizedBox(height: StageSpace.m),
            version('Dein Text', text.mine),
            if (theirs != null) ...[
              const SizedBox(height: StageSpace.m),
              version(
                text.by.isEmpty ? 'Im Drehbuch' : 'Im Drehbuch, von ${text.by}',
                theirs,
              ),
            ],
            const SizedBox(height: StageSpace.m),
            Wrap(
              spacing: StageSpace.s,
              runSpacing: StageSpace.s,
              children: theirs == null
                  ? [
                      FilledButton.icon(
                        onPressed: _copy,
                        icon: Icon(
                          _copied ?? false
                              ? Icons.check_rounded
                              : Icons.copy_outlined,
                        ),
                        label: Text(_copied ?? false ? 'Kopiert' : 'Kopieren'),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: foreground,
                        ),
                        onPressed: widget.onDiscard,
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Verwerfen'),
                      ),
                    ]
                  : [
                      FilledButton(
                        onPressed: () => widget.onDecide(keepMine: true),
                        child: const Text('Meinen Text nehmen'),
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: foreground,
                        ),
                        onPressed: () => widget.onDecide(keepMine: false),
                        child: const Text('Anderen lassen'),
                      ),
                    ],
            ),
            if (_copied == false)
              Padding(
                padding: const EdgeInsets.only(top: StageSpace.s),
                child: Text(
                  'Kopieren nicht möglich. Markiere den Text und kopiere ihn '
                  'von Hand.',
                  style: StageText.note.copyWith(color: foreground),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
