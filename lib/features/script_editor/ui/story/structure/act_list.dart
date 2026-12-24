import 'package:flutter/material.dart';

import '../kit/kit.dart';
import 'scene_panel.dart' show StepMark;
import 'structure_plan.dart';

/// Something in the list below the arc, with a key that stays the same
/// wherever it goes, so that a field keeps its caret.
typedef ActEntry = ({String key, Widget Function() build});

/// The parts of the list, built as they come into sight.
class ActSliver extends StatelessWidget {
  const ActSliver({super.key, required this.entries, required this.keys});
  final List<ActEntry> entries;

  /// To scroll to an entry; kept by the page.
  final Map<String, GlobalKey> keys;

  @override
  Widget build(BuildContext context) {
    final places = {for (final (i, entry) in entries.indexed) entry.key: i};
    return SliverList.builder(
      itemCount: entries.length,
      findChildIndexCallback: (key) => places[(key as ValueKey<String>).value],
      itemBuilder: (context, i) => KeyedSubtree(
        key: ValueKey(entries[i].key),
        child: KeyedSubtree(
          key: keys[entries[i].key] ??= GlobalKey(debugLabel: entries[i].key),
          child: entries[i].build(),
        ),
      ),
    );
  }
}

/// An act: its name and what it is about, written right here. Its scenes
/// follow below it.
class ActHead extends StatelessWidget {
  const ActHead({
    super.key,
    required this.card,
    required this.number,
    required this.facts,
    this.titleFocus,
    this.chosen = false,
    this.problem,
    this.onPick,
    required this.onField,
    required this.actions,
  });
  final StoryCard card;

  /// Null when it has no place in the play.
  final int? number;

  /// 'Szene 3–6 · etwa 4 Min.'.
  final String facts;
  final FocusNode? titleFocus;
  final bool chosen;

  /// What is wrong with its first scene; [onPick] chooses another.
  final String? problem;
  final VoidCallback? onPick;
  final void Function(String field, String text) onField;
  final List<DeskAction> Function() actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = card.title.trim();
    final called = number == null ? 'Akt' : 'Akt $number';
    return Padding(
      padding: const EdgeInsets.only(top: StageSpace.l),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  label: [called, if (name.isNotEmpty) name, facts].join(', '),
                  excludeSemantics: true,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: called,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: chosen ? scheme.primary : scheme.onSurface,
                          ),
                        ),
                        if (facts.isNotEmpty) TextSpan(text: '  $facts'),
                      ],
                    ),
                    style: StoryField.captionStyle.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                StoryField(
                  'title',
                  kind: CardKind.act,
                  caption: false,
                  label: 'Name des Akts',
                  about: called,
                  value: card.title,
                  hint: 'Wie heißt dieser Akt?',
                  style: StageText.section,
                  focusNode: titleFocus,
                  onChanged: (text) => onField('title', text),
                ),
                StoryField(
                  'text',
                  kind: CardKind.act,
                  caption: false,
                  label: 'Worum es im Akt geht',
                  about: called,
                  value: card.text,
                  hint: 'Worum geht es in diesem Akt?',
                  style: StoryField.textStyle.copyWith(fontSize: 15),
                  onChanged: (text) => onField('text', text),
                ),
                if (problem case final problem?)
                  Wrap(
                    spacing: StageSpace.s,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        problem,
                        style: StageText.note.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      TextButton(
                        onPressed: onPick,
                        child: const Text('Erste Szene wählen'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          MoreMenu(
            tooltip: 'Mehr zu ${name.isEmpty ? called : name}',
            items: actions,
          ),
        ],
      ),
    );
  }
}

/// A scene in the list: its name, and how tense it is, to be changed on the
/// spot. The page keeps the row as long as nothing on it changes.
class SceneRow extends StatelessWidget {
  const SceneRow({
    super.key,
    required this.scene,
    required this.beats,
    required this.color,
    required this.chosen,
    required this.onTap,
    required this.onLevel,
  });
  final ArcScene scene;

  /// The steps of the strand shown, and its `color`.
  final List<StoryCard> beats;
  final String color;
  final bool chosen;
  final VoidCallback onTap;
  final ValueChanged<int?> onLevel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final large = StageText.isLarge(context);
    final number = scene.scene.number.trim(), title = scene.scene.title.trim();
    final ink = chosen
        ? StageTheme.onSelectedTint(theme.brightness)
        : scheme.onSurface;
    final level = ChoiceMenu(
      field: 'level',
      value: scene.choice,
      onChanged: (value) => onLevel(int.tryParse(value)),
    );
    final words = Text.rich(
      TextSpan(
        children: [
          TextSpan(text: title.isEmpty ? scene.name : title),
          if (title.isEmpty && number.isNotEmpty)
            TextSpan(
              text: '  ohne Titel',
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
      style: StageText.row.copyWith(
        fontSize: 15,
        fontWeight: chosen ? FontWeight.w700 : FontWeight.w500,
        color: ink,
      ),
    );
    final name = Semantics(
      container: true,
      button: true,
      selected: chosen,
      label: [
        scene.name,
        for (final beat in beats) 'Schritt: ${StoryBook.cardLabel(beat)}',
      ].join(', '),
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: StageSpace.s,
              vertical: StageSpace.xs,
            ),
            child: Row(
              children: [
                if (!large)
                  SizedBox(
                    width: 36,
                    child: Text(
                      number,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: StageText.note.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                Expanded(child: words),
                for (final beat in beats.take(3))
                  Padding(
                    padding: const EdgeInsets.only(left: StageSpace.s),
                    child: Tooltip(
                      message: StoryBook.cardLabel(beat),
                      excludeFromSemantics: true,
                      child: StepMark(beat, color: color),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    final choice = Semantics(
      container: true,
      explicitChildNodes: true,
      label: scene.short,
      child: level,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: chosen
            ? StageTheme.selectedTint(theme.brightness)
            : Colors.transparent,
        borderRadius: StageRadius.controlAll,
        child: large
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  name,
                  Padding(
                    padding: const EdgeInsets.only(left: StageSpace.s),
                    child: choice,
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: name),
                  // One under the other, however long the word is.
                  SizedBox(
                    width: 148,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: choice,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// A step that no scene tells yet. Tapped it asks for one.
class LooseStep extends StatelessWidget {
  const LooseStep({
    super.key,
    required this.beat,
    required this.color,
    required this.hint,
    required this.onPlace,
    required this.actions,
  });
  final StoryCard beat;

  /// The `color` of its strand.
  final String color;

  /// Read out: what [onPlace] does.
  final String hint;
  final VoidCallback onPlace;
  final List<DeskAction> Function() actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = StoryBook.cardLabel(beat);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            button: true,
            label: 'Schritt: $name',
            hint: hint,
            onTap: onPlace,
            excludeSemantics: true,
            child: InkWell(
              borderRadius: StageRadius.controlAll,
              onTap: onPlace,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.all(StageSpace.s),
                  child: Row(
                    children: [
                      SizedBox(
                        width: StageSpace.xl,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: StepMark(beat, color: color),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          name,
                          style: StageText.row.copyWith(
                            fontSize: 15,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        MoreMenu(tooltip: 'Mehr zu $name', items: actions),
      ],
    );
  }
}
