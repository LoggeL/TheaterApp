import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../app/theme/stage_tokens.dart';
import '../../../shared/format.dart';
import '../../../shared/widgets/row_sheet.dart';
import 'editor_parts.dart';

/// When an event takes place, on one sheet: its day, begin and end, and
/// below them how it repeats ([repetition]).
class EventTimeFields extends StatelessWidget {
  const EventTimeFields({
    super.key,
    required this.start,
    required this.end,
    this.dayPerEvent = false,
    required this.onDay,
    required this.onStart,
    required this.onEnd,
    this.onNextDay,
    this.repetition = const [],
  });
  final DateTime start, end;

  /// A whole series: every event keeps its own day.
  final bool dayPerEvent;
  final VoidCallback? onDay, onStart, onEnd;

  /// Offered while the end lies before the begin, e.g. for a party until
  /// one o'clock.
  final VoidCallback? onNextDay;
  final List<Widget> repetition;

  @override
  Widget build(BuildContext context) {
    final invalid = !end.isAfter(start);
    final otherDay = !dayPerEvent && !DateUtils.isSameDay(start, end);
    final begin = ValueCell(
      key: const ValueKey('event-start'),
      label: 'Beginn',
      value: Fmt.time(start),
      onTap: onStart,
    );
    final finish = ValueCell(
      key: const ValueKey('event-end'),
      label: 'Ende',
      value: otherDay
          ? '${Fmt.time(end)} · ${Fmt.weekday(end)} ${Fmt.numericDay.format(end)}'
          : Fmt.time(end),
      invalid: invalid,
      onTap: onEnd,
    );
    return RowSheet(
      leading: false,
      children: [
        ValueCell(
          key: const ValueKey('event-date'),
          label: 'Datum',
          value: dayPerEvent
              ? 'Jeder Termin behält sein Datum'
              : Fmt.weekdayDateYear.format(start),
          onTap: dayPerEvent ? null : onDay,
          radius: ValueCell.top,
        ),
        if (StageText.isLarge(context)) ...[
          begin,
          finish,
        ] else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: begin),
                Expanded(child: finish),
              ],
            ),
          ),
        if (invalid) _EndProblem(onNextDay: onNextDay),
        ...repetition,
      ],
    );
  }
}

class _EndProblem extends StatelessWidget {
  const _EndProblem({this.onNextDay});
  final VoidCallback? onNextDay;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: StageSpace.l,
      vertical: StageSpace.s,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Das Ende muss nach dem Beginn liegen.',
          style: StageText.note.copyWith(
            color: StageTheme.redTone.of(Theme.of(context).brightness),
          ),
        ),
        if (onNextDay != null)
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              padding: EdgeInsets.zero,
            ),
            onPressed: onNextDay,
            child: const Text('Endet am nächsten Tag'),
          ),
      ],
    ),
  );
}
