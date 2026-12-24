import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/kit.dart';
import 'relation_actions.dart';

/// What two characters are to each other, to write on: the short word for
/// it, and how each of them sees the other.
class RelationSheet extends StatefulWidget {
  const RelationSheet({
    super.key,
    required this.desk,
    required this.book,
    required this.bond,
    this.shared,
    this.back,
    this.onBack,
  });
  final StoryDesk desk;
  final StoryBook book;
  final Bond bond;
  final SharedStage? shared;

  /// Where [onBack] leads, in words; without it the page has its own way.
  final String? back;
  final VoidCallback? onBack;

  @override
  State<RelationSheet> createState() => _RelationSheetState();
}

class _RelationSheetState extends State<RelationSheet> {
  final _title = FocusNode(debugLabel: 'relation');
  bool _allScenes = false;
  static const _fewScenes = 6;

  @override
  void initState() {
    super.initState();
    final memory = RelationsMemory.of(widget.desk);
    if (memory.fresh != widget.bond.card.id) return;
    memory.fresh = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _title.requestFocus();
    });
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _write(String field, String text) =>
      widget.desk.editor.updateCard(widget.bond.card.id, {field: text});

  void _delete() => deleteBond(context, widget.desk, widget.bond);

  /// Del, unless one is writing.
  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.delete ||
        FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<EditableText>() !=
            null) {
      return KeyEventResult.ignored;
    }
    _delete();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final desk = widget.desk, bond = widget.bond, card = bond.card;
    final first = nameOf(bond.first), second = nameOf(bond.second);
    final scenes = {...?widget.shared?.scenes(bond.first.ref, bond.second.ref)};
    final together = [
      for (final scene in widget.book.scenes)
        if (scenes.contains(scene.id)) sceneRef(scene.id),
    ];
    final some = _allScenes || together.length <= _fewScenes + 1;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _key,
      child: StoryScroll(
        children: [
          if (widget.back case final back?)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsetsDirectional.only(end: StageSpace.m),
                ),
                onPressed: widget.onBack,
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: Text(back),
              ),
            ),
          StoryPageHead(
            eyebrow: '$first und $second',
            title: card.title,
            titleHint: 'Was sind sie einander?',
            titleFocus: _title,
            onTitle: (text) => _write('title', text),
            actions: [
              MoreMenu(
                tooltip: 'Mehr zu dieser Beziehung',
                items: () => [
                  DeskAction(
                    Icons.delete_outline_rounded,
                    'Löschen',
                    _delete,
                    keys: hasKeyboard ? 'Entf' : null,
                    destructive: true,
                  ),
                ],
              ),
            ],
            below: Wrap(
              spacing: StageSpace.s,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final figure in [bond.first, bond.second])
                  RefChip(
                    place: widget.book.place(figure.ref)!,
                    onTap: () => openRef(context, desk, figure.ref),
                  ),
                ColorMenu(
                  label: 'Farbe der Beziehung',
                  named: true,
                  value: card.color,
                  onChanged: (color) => _write('color', color),
                ),
              ],
            ),
          ),
          StoryField(
            'text',
            key: const ValueKey('text'),
            kind: CardKind.relation,
            label: 'Was ist $second für $first?',
            hint: 'Ein Halt, ein Rätsel, eine alte Rechnung …',
            value: card.text,
            onChanged: (text) => _write('text', text),
          ),
          const SizedBox(height: StageSpace.m),
          StoryField(
            'back',
            key: const ValueKey('back'),
            kind: CardKind.relation,
            label: 'Was ist $first für $second?',
            hint: 'Und umgekehrt?',
            value: card['back'],
            onChanged: (text) => _write('back', text),
          ),
          if (bond.first.inPlay && bond.second.inPlay)
            StorySection(
              'Zusammen auf der Bühne',
              count: together.isEmpty ? null : together.length,
              note: together.isEmpty
                  ? 'Bisher sprechen die beiden in keiner Szene gemeinsam.'
                  : null,
              children: [
                RefChips(
                  desk: desk,
                  book: widget.book,
                  refs: some ? together : together.take(_fewScenes).toList(),
                ),
                if (!some)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(44, 44),
                      ),
                      onPressed: () => setState(() => _allScenes = true),
                      child: Text(
                        'Und ${together.length - _fewScenes} weitere',
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
