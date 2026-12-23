import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/format.dart';
import '../actions/edit_dialogs.dart';
import '../actions/line_actions.dart';
import '../desk/writing_desk.dart';
import '../panels/panel_parts.dart';

/// What to do with the chosen lines, floating at the lower edge.
class ChoiceBar extends StatelessWidget {
  const ChoiceBar({super.key, required this.desk});
  final WritingDesk desk;

  /// One line alone is chosen by Escape as well: with a keyboard that needs
  /// no bar.
  static bool shownFor(WritingDesk desk) =>
      desk.chosen.length > (desk.touchKeyboard ? 0 : 1);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([desk, desk.order]),
    builder: (context, _) {
      if (!shownFor(desk)) return const SizedBox.shrink();
      final theme = Theme.of(context);
      // The inverse surface lifts it off the page in light and dark alike.
      final ground = theme.colorScheme.inverseSurface;
      final tone = theme.colorScheme.onInverseSurface;
      Widget button(IconData icon, String label, VoidCallback onTap) =>
          IconButton(
            tooltip: label,
            onPressed: onTap,
            color: tone,
            icon: Icon(icon, size: 20),
          );
      final count = desk.chosen.length;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(StageSpace.m),
          child: Material(
            color: ground,
            elevation: 6,
            borderRadius: StageRadius.sheetAll,
            child: Theme(
              data: theme.copyWith(
                iconTheme: theme.iconTheme.copyWith(color: tone),
                iconButtonTheme: IconButtonThemeData(
                  style: IconButton.styleFrom(foregroundColor: tone),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: StageSpace.xs),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.center,
                  children: [
                    button(
                      Icons.close_rounded,
                      'Auswahl aufheben',
                      desk.clearChoice,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: StageSpace.s),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          Fmt.count(count, 'Zeile', 'Zeilen'),
                          style: StageText.button.copyWith(color: tone),
                        ),
                      ),
                    ),
                    button(
                      Icons.person_outline_rounded,
                      'Rolle ändern',
                      () => pickSpeakers(context, desk, desk.subject),
                    ),
                    button(
                      Icons.arrow_upward_rounded,
                      'Nach oben',
                      () => desk.moveLines(-1),
                    ),
                    button(
                      Icons.arrow_downward_rounded,
                      'Nach unten',
                      () => desk.moveLines(1),
                    ),
                    button(
                      Icons.delete_outline_rounded,
                      'Löschen',
                      desk.deleteLines,
                    ),
                    MoreButton(
                      title: Fmt.count(count, 'Zeile', 'Zeilen'),
                      touch: desk.touchKeyboard,
                      actions: () => lineActions(context, desk, desk.subject),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
