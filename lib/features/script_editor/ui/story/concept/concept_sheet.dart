import 'package:flutter/material.dart';

import '../../planning/print_sheet.dart';
import '../kit/kit.dart';
import 'stand.dart';

/// The page to write on: the play in one sentence, what it is about, and its
/// story from beginning to end.
class ConceptSheet extends StatefulWidget {
  const ConceptSheet({
    super.key,
    required this.story,
    required this.book,
    required this.stand,
    this.onStand,
  });
  final StoryDesk story;
  final StoryBook book;
  final Stand stand;

  /// Leads down to how the play stands, where that is not beside the page.
  final VoidCallback? onStand;

  static const _hints = {
    'premise': 'Was zeigt die Geschichte am Ende?',
    'theme': 'Worüber sollen alle auf dem Heimweg reden?',
    'tone': 'Wie soll es klingen: trocken, zart, schrill?',
    'world': 'Wo und wann spielt es, und was gilt dort?',
    'genre': 'Komödie, Krimi, Märchen?',
    'audience': 'Wer soll im Saal sitzen?',
    'minutes': 'Zum Beispiel 90',
  };

  /// The sentence everything else follows from stands out from it.
  static final _leading = StageText.spotlight.copyWith(
    height: 1.35,
    letterSpacing: -.2,
    fontWeight: FontWeight.w500,
  );
  static final _prose = StoryField.textStyle.copyWith(height: 1.6);

  /// No higher than the title: nothing moves when it appears.
  static final _tool = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size.square(44)),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );

  @override
  State<ConceptSheet> createState() => ConceptSheetState();
}

class ConceptSheetState extends State<ConceptSheet> {
  final _logline = FocusNode(debugLabel: 'logline');
  final _fields = GlobalKey();

  /// Fields somebody asked for although nothing is written in them.
  final _asked = <String>{};

  StoryDesk get _story => widget.story;

  @override
  void dispose() {
    _logline.dispose();
    super.dispose();
  }

  void _write(String field, String text) {
    final editor = _story.editor;
    // The card is begun with the first letter, not with a blank.
    if (text.trim().isEmpty && editor.card(conceptId) == null) return;
    editor.writeConcept({field: text});
  }

  /// Puts the caret into `logline` or one of the quiet fields.
  void ask(String field) {
    if (field != 'logline') setState(() => _asked.add(field));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final node = field == 'logline' ? _logline : _nodeOf(field);
      if (!mounted || node == null) return;
      if (!node.hasFocus) return node.requestFocus();
      // The caret is there already, but may be out of sight.
      node.context?.findRenderObject()?.showOnScreen(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
      );
    });
  }

  FocusNode? _nodeOf(String field) {
    FocusNode? found;
    void look(Element element) {
      if (found != null) return;
      final widget = element.widget;
      if (widget is StoryField && widget.field == field) {
        found = widget.focusNode;
      } else {
        element.visitChildren(look);
      }
    }

    _fields.currentContext?.visitChildElements(look);
    return found;
  }

  void _print() {
    final StoryDesk(:editor, :controller, :title) = _story;
    showPrintSheet(
      context,
      editor: editor,
      title: title,
      subtitle: controller?.productionById(editor.productionId)?.subtitle ?? '',
      memberName: controller == null
          ? null
          : (id) => switch (int.tryParse(id)) {
              final id? => controller.memberById(id)?.name,
              _ => null,
            },
      ensemble: ensembleReader(editor, controller),
      kind: PrintKind.dossier,
    );
  }

  @override
  Widget build(BuildContext context) {
    final concept = widget.book.concept, stand = widget.stand;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StoryPageHead(
          eyebrow: 'Stoffmappe',
          title: _story.title.isEmpty ? 'Ohne Titel' : _story.title,
          actions: [
            // Of an empty folder there is nothing to print.
            if (!stand.isEmpty)
              if (widget.onStand == null)
                TextButton.icon(
                  style: ConceptSheet._tool.copyWith(
                    foregroundColor: WidgetStatePropertyAll(
                      Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  onPressed: _print,
                  icon: const Icon(Icons.print_outlined, size: 20),
                  label: const Text('Stoffmappe drucken'),
                )
              else
                IconButton(
                  tooltip: 'Stoffmappe drucken',
                  style: ConceptSheet._tool,
                  onPressed: _print,
                  icon: const Icon(Icons.print_outlined),
                ),
          ],
        ),
        StoryField(
          'logline',
          kind: CardKind.concept,
          value: concept?['logline'] ?? '',
          hint: 'Worum geht es?',
          style: ConceptSheet._leading,
          focusNode: _logline,
          onChanged: (text) => _write('logline', text),
        ),
        // Below the field, which so keeps its place with the first letter.
        if (stand.isEmpty)
          _Invitation(onBegin: _logline.requestFocus)
        else if (widget.onStand != null && stand.short.isNotEmpty)
          _StandLine(stand.short, onTap: widget.onStand!),
        const SizedBox(height: StageSpace.l),
        QuietFields(
          key: _fields,
          kind: CardKind.concept,
          hints: ConceptSheet._hints,
          always: _asked,
          valueOf: (field) => concept?[field] ?? '',
          onChanged: _write,
        ),
        StorySection(
          cardFieldLabel('text', CardKind.concept),
          children: [
            StoryField(
              'text',
              kind: CardKind.concept,
              caption: false,
              value: concept?.text ?? '',
              hint: 'Was passiert, von Anfang bis Ende?',
              style: ConceptSheet._prose,
              minLines: 4,
              onChanged: (text) => _write('text', text),
            ),
          ],
        ),
      ],
    );
  }
}

/// Before the first word: one sentence is enough to begin.
class _Invitation extends StatelessWidget {
  const _Invitation({required this.onBegin});
  final VoidCallback onBegin;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: StageSpace.xs),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Ein Satz reicht für den Anfang. Er darf sich noch oft ändern.',
          style: StoryField.textStyle.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: StageSpace.m),
        OutlinedButton(
          onPressed: onBegin,
          child: const Text(
            'Mit einem Satz beginnen',
            textAlign: TextAlign.center,
          ),
        ),
      ],
    ),
  );
}

/// How the play stands on one line, and the way down to the rest.
class _StandLine extends StatelessWidget {
  const _StandLine(this.text, {required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      container: true,
      button: true,
      label: 'Stand des Stücks: $text',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Flexible(
                child: Text(text, style: StageText.note.copyWith(color: color)),
              ),
              const SizedBox(width: StageSpace.xs),
              Icon(Icons.arrow_downward_rounded, size: 16, color: color),
            ],
          ),
        ),
      ),
    );
  }
}
