import 'package:flutter/material.dart';

import '../../../domain/script_editor.dart';
import '../kit/kit.dart';

/// The strand a step belongs to: one that is there, a new one, or none.
@immutable
class StrandPick {
  const StrandPick([this.id = '']) : name = null;
  const StrandPick.added(String this.name) : id = '';
  final String id;

  /// Of a new one; it only comes to be with the step.
  final String? name;

  /// The id for the step, after adding what is new.
  String take(ScriptEditor editor) {
    final name = this.name?.trim() ?? '';
    if (name.isNotEmpty) return editor.addStrand(title: name);
    return editor.card(id)?.kind == CardKind.strand ? id : '';
  }

  /// The one to begin with in a scene: told there, else the first of all.
  static StrandPick likely(StoryBook book, String? sceneId) => StrandPick(
    (book.strandsIn(sceneId ?? '').firstOrNull ?? book.strands.firstOrNull)
            ?.id ??
        '',
  );
}

/// The strands as chips, one of them chosen; another tap takes it back. A new
/// one is named right here.
class StrandChoice extends StatefulWidget {
  const StrandChoice({
    super.key,
    required this.book,
    required this.value,
    required this.onChanged,
    this.onEnter,
  });
  final StoryBook book;
  final StrandPick value;
  final ValueChanged<StrandPick> onChanged;

  /// Enter behind the name of a new one.
  final VoidCallback? onEnter;

  @override
  State<StrandChoice> createState() => _StrandChoiceState();
}

class _StrandChoiceState extends State<StrandChoice> {
  final _name = FocusNode(debugLabel: 'new strand');

  /// More are found with a search.
  static const _most = 6;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add() {
    widget.onChanged(const StrandPick.added(''));
    _name.requestFocus();
  }

  Future<void> _more() async {
    final ref = await pickRef(
      context,
      widget.book,
      selected: widget.value.id.isEmpty ? null : cardRef(widget.value.id),
      kinds: const {RefKind.strand},
      title: 'Strang',
      none: 'Ohne Strang',
    );
    if (ref == null || !mounted) return;
    widget.onChanged(
      StrandPick(ref.isEmpty ? '' : widget.book.place(ref)?.card?.id ?? ''),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strands = widget.book.strands, value = widget.value;
    final few = strands.length <= _most + 1
        ? strands
        : [
            ...strands.take(_most),
            // What is chosen can always be seen.
            for (final strand in strands.skip(_most))
              if (strand.id == value.id) strand,
          ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: StageSpace.s,
          children: [
            for (final strand in few)
              _StrandChip(
                key: ValueKey(strand.id),
                strand: strand,
                chosen: strand.id == value.id,
                onTap: () => widget.onChanged(
                  StrandPick(strand.id == value.id ? '' : strand.id),
                ),
              ),
            if (few.length < strands.length)
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                onPressed: _more,
                child: const Text('Alle Stränge …'),
              ),
            if (value.name == null)
              AddChip(
                strands.isEmpty ? 'Strang' : 'Neuer Strang',
                said: 'Neuer Strang',
                onTap: _add,
              ),
          ],
        ),
        if (value.name case final name?)
          Row(
            children: [
              Expanded(
                child: StoryField(
                  'title',
                  kind: CardKind.strand,
                  label: 'Name des neuen Strangs',
                  caption: false,
                  hint: 'Wie heißt der Strang?',
                  value: name,
                  focusNode: _name,
                  onChanged: (text) => widget.onChanged(StrandPick.added(text)),
                  onEnter: widget.onEnter,
                ),
              ),
              const SizedBox(width: StageSpace.s),
              IconButton(
                tooltip: 'Doch kein neuer Strang',
                onPressed: () =>
                    widget.onChanged(StrandPick(strands.firstOrNull?.id ?? '')),
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ],
          ),
      ],
    );
  }
}

class _StrandChip extends StatelessWidget {
  const _StrandChip({
    super.key,
    required this.strand,
    required this.chosen,
    required this.onTap,
  });
  final StoryCard strand;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final color = StoryColor.of(strand.color);
    final label = StoryBook.cardLabel(strand);
    return Semantics(
      container: true,
      button: true,
      selected: chosen,
      inMutuallyExclusiveGroup: true,
      label: 'Strang: $label',
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Container(
            constraints: const BoxConstraints(minHeight: 32, minWidth: 44),
            decoration: BoxDecoration(
              color: chosen ? color.fill(brightness) : null,
              borderRadius: StageRadius.controlAll,
              border: Border.all(
                color: chosen ? color.mark(brightness) : scheme.outlineVariant,
              ),
            ),
            padding: const EdgeInsets.fromLTRB(10, 5, 12, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 14,
                  child: Center(
                    child: chosen
                        ? Icon(
                            Icons.check_rounded,
                            size: 14,
                            color: scheme.onSurface,
                          )
                        : StoryDot(strand.color),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 240),
                    child: Text(
                      label,
                      maxLines: StageText.isLarge(context) ? null : 1,
                      overflow: StageText.isLarge(context)
                          ? null
                          : TextOverflow.ellipsis,
                      style: StageText.chip.copyWith(
                        fontWeight: chosen ? FontWeight.w700 : FontWeight.w500,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
