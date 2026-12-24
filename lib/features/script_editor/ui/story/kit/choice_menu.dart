import 'package:flutter/material.dart';

import '../../../domain/story/story_card.dart';
import '../../../domain/story/story_words.dart';
import 'kit_menu.dart';

/// What may stand in the field `weight`, `state`, `step` or `level` of a
/// card, in plain words; '' first.
Map<String, String> choicesOf(String field, [CardKind? kind]) =>
    switch ((field, kind)) {
      ('weight', CardKind.figure) => const {
        '': 'Noch offen',
        'main': 'Hauptfigur',
        'side': 'Nebenfigur',
        'small': 'Kleine Rolle',
      },
      ('weight', CardKind.strand) => const {
        '': 'Noch offen',
        'main': 'Hauptstrang',
        'side': 'Nebenstrang',
        'small': 'Kleiner Strang',
      },
      ('weight', _) => const {'': 'Noch offen', ...weights},
      ('state', _) => const {'': 'Notiz', ...pageStates},
      ('step', _) => const {'': 'Einfacher Schritt', ...beatSteps},
      ('level', _) => const {
        '': 'Noch offen',
        '1': 'Ruhig',
        '2': 'Unruhig',
        '3': 'Gespannt',
        '4': 'Sehr gespannt',
        '5': 'Zum Zerreißen',
      },
      _ => const {},
    };

String _name(String field) => switch (field) {
  'weight' => 'Gewicht',
  'state' => 'Art der Notiz',
  'step' => 'Art des Schritts',
  'level' => 'Spannung',
  _ => cardFieldLabel(field),
};

/// The sign of a choice, for lists as well; null when words will do.
Widget? choiceMark(String field, String value) => switch ((field, value)) {
  ('level', _) => LevelBars(value),
  ('state', '') => const Icon(Icons.notes_rounded),
  ('state', 'question') => const Icon(Icons.help_outline_rounded),
  ('state', 'task') => const Icon(Icons.task_alt_rounded),
  ('step', 'setup') => const Icon(Icons.flag_outlined),
  ('step', 'turn') => const Icon(Icons.u_turn_right_rounded),
  ('step', 'climax') => const Icon(Icons.bolt_rounded),
  ('step', 'end') => const Icon(Icons.done_all_rounded),
  ('step', '') => const Icon(Icons.circle_outlined, size: 10),
  _ => null,
};

/// A small button for the fields `weight`, `state`, `step` and `level`: shows
/// what is chosen, and all there is when it opens.
class ChoiceMenu extends StatelessWidget {
  const ChoiceMenu({
    super.key,
    required this.field,
    required this.value,
    required this.onChanged,
    this.kind,
  });

  /// `weight`, `state`, `step` or `level`.
  final String field;
  final String value;

  /// Gets '' when nothing is to stand there.
  final ValueChanged<String> onChanged;

  /// Finds the words: a „Hauptfigur“ or a „Hauptstrang“.
  final CardKind? kind;

  @override
  Widget build(BuildContext context) {
    final choices = choicesOf(field, kind);
    // One of a newer app is shown as it is.
    final word = choices[value] ?? value, name = _name(field);
    // Nothing chosen says what for; a page without a state is a note.
    final open = value.isEmpty && field != 'state';
    return KitMenuButton(
      label: name,
      value: word,
      tooltip: name,
      entries: () => [
        for (final MapEntry(:key, value: label) in choices.entries)
          KitMenuEntry(
            label,
            () {
              if (key != value) onChanged(key);
            },
            mark: choiceMark(field, key),
            chosen: key == value,
          ),
      ],
      child: KitPill(
        text: !open
            ? word
            : field == 'step'
            ? 'Art'
            : name,
        mark: open && field != 'level' ? null : choiceMark(field, value),
        chosen: !open,
      ),
    );
  }
}

/// How tense a scene is, as five rising bars. Says nothing to a screen
/// reader; the word belongs beside it.
class LevelBars extends StatelessWidget {
  const LevelBars(this.level, {super.key, this.height = 14});

  /// '1' to '5', or '' when it is not said.
  final String level;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final full = int.tryParse(level) ?? 0;
    return SizedBox(
      width: 18,
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 1; i <= 5; i++)
            SizedBox(
              width: 2.5,
              height: height * (.3 + .14 * i),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: i <= full
                      ? scheme.onSurface
                      : scheme.onSurface.withValues(alpha: .22),
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
