import 'package:flutter/material.dart';

import '../../../domain/story/figure_questions.dart';
import '../kit/kit.dart';
import 'figures_memory.dart';
import 'sheet_part.dart';

/// One question to the character; the answer goes into the field it belongs
/// to. It stays until one asks for another, however much is written.
class FigureQuestionPart extends StatefulWidget {
  const FigureQuestionPart({
    super.key,
    required this.story,
    required this.figure,
  });
  final StoryDesk story;
  final Figure figure;

  @override
  State<FigureQuestionPart> createState() => _FigureQuestionPartState();
}

class _FigureQuestionPartState extends State<FigureQuestionPart> {
  late final Set<String> _passed =
      FiguresMemory.of(widget.story).passed[widget.figure.ref] ??= {};
  late FigureQuestion? _question = questionFor(widget.figure, skip: _passed);

  void _other() {
    _passed.add(_question!.id);
    var next = questionFor(widget.figure, skip: _passed);
    if (next == null) {
      // All have been asked: from the beginning, but not the same again.
      _passed
        ..clear()
        ..add(_question!.id);
      next = questionFor(widget.figure, skip: _passed);
    }
    setState(() => _question = next);
  }

  @override
  Widget build(BuildContext context) {
    final question = _question;
    if (question == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final field = question.field, ref = widget.figure.ref;
    final place = cardFieldLabel(field, CardKind.figure);
    return SheetPart(
      'Frage',
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            question.text,
            style: StoryField.textStyle.copyWith(
              fontStyle: FontStyle.italic,
              color: scheme.onSurface,
            ),
          ),
        ),
        StoryField(
          field,
          key: ValueKey(question.id),
          caption: false,
          label: 'Antwort, kommt zu „$place“',
          value: widget.figure[field],
          hint: 'Deine Antwort kommt zu „$place“.',
          onChanged: (text) =>
              widget.story.editor.writeFigure(ref, {field: text}),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              padding: EdgeInsets.zero,
            ),
            onPressed: _other,
            child: const Text('Andere Frage'),
          ),
        ),
      ],
    );
  }
}
