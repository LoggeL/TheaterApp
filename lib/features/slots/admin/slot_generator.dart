import 'package:flutter/material.dart';

import '../../../shared/widgets.dart';
import '../../events/admin/editor_parts.dart';
import '../domain/slot_pool.dart';
import 'draft_slots.dart';

/// Turns a day, a span of time and a length into slots without gaps.
class SlotGenerator extends StatefulWidget {
  const SlotGenerator({
    super.key,
    required this.firstDay,
    required this.now,
    required this.taken,
    required this.room,
    required this.enabled,
    required this.onAdd,
  });
  final DateTime firstDay, now;

  /// The slots there already; none is made twice.
  final List<DraftSlot> taken;

  /// How many more slots fit into the pool.
  final int room;
  final bool enabled;

  final ValueChanged<List<DraftSlot>> onAdd;
  @override
  State<SlotGenerator> createState() => _SlotGeneratorState();
}

class _SlotGeneratorState extends State<SlotGenerator> {
  static const _durations = [5, 10, 15, 20, 30, 45, 60];
  static const _maxCapacity = 50;
  late DateTime _day = widget.firstDay;
  TimeOfDay _from = const TimeOfDay(hour: 10, minute: 0),
      _to = const TimeOfDay(hour: 12, minute: 0);
  int _minutes = 15, _capacity = 1;

  DateTime _at(TimeOfDay t) =>
      DateTime(_day.year, _day.month, _day.day, t.hour, t.minute);

  Future<void> _pickDay() async {
    final today = DateUtils.dateOnly(widget.now);
    final day = await showDatePicker(
      context: context,
      initialDate: _day.isBefore(today) ? today : _day,
      firstDate: today,
      lastDate: DateTime(2100),
    );
    if (day != null && mounted) setState(() => _day = day);
  }

  Future<void> _pickTime(bool from) async {
    final time = await showTimePicker(
      context: context,
      initialTime: from ? _from : _to,
      helpText: from ? 'Von' : 'Bis',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null || !mounted) return;
    setState(() => from ? _from = time : _to = time);
  }

  @override
  Widget build(BuildContext context) {
    final windows = slotWindows(_at(_from), _at(_to), _minutes);
    final fresh = [
      for (final (start, end) in windows)
        if (!widget.taken.any((s) => s.start.isAtSameMomentAs(start)))
          DraftSlot(start, end, _capacity),
    ];
    final problem = windows.isEmpty
        ? '„Bis“ muss mindestens $_minutes Minuten nach „Von“ liegen.'
        : !windows.first.$1.isAfter(widget.now)
        ? 'Die Zeitfenster müssen in der Zukunft liegen.'
        : fresh.isEmpty
        ? 'Diese Zeitfenster sind schon angelegt.'
        : fresh.length > widget.room
        ? 'Ein Terminfinder kann höchstens '
              '${widget.taken.length + widget.room} Zeitfenster haben.'
        : null;
    final skipped = windows.length - fresh.length;
    final from = ValueCell(
      key: const ValueKey('slot-from'),
      label: 'Von',
      value: '${_from.format24()} Uhr',
      onTap: widget.enabled ? () => _pickTime(true) : null,
    );
    final to = ValueCell(
      key: const ValueKey('slot-to'),
      label: 'Bis',
      value: '${_to.format24()} Uhr',
      invalid: windows.isEmpty,
      onTap: widget.enabled ? () => _pickTime(false) : null,
    );
    return RowSheet(
      leading: false,
      children: [
        ValueCell(
          key: const ValueKey('slot-day'),
          label: 'Datum',
          value: Fmt.weekdayDateYear.format(_day),
          onTap: widget.enabled ? _pickDay : null,
          radius: ValueCell.top,
        ),
        if (StageText.isLarge(context)) ...[
          from,
          to,
        ] else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: from),
                Expanded(child: to),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(StageSpace.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<int>(
                key: const ValueKey('slot-minutes'),
                initialValue: _minutes,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Dauer je Zeitfenster',
                ),
                items: [
                  for (final m in _durations)
                    DropdownMenuItem(value: m, child: Text('$m Minuten')),
                ],
                onChanged: widget.enabled
                    ? (v) => setState(() => _minutes = v!)
                    : null,
              ),
              const SizedBox(height: StageSpace.m),
              _CapacityStepper(
                value: _capacity,
                max: _maxCapacity,
                onChanged: widget.enabled
                    ? (v) => setState(() => _capacity = v)
                    : null,
              ),
              const SizedBox(height: StageSpace.m),
              // Says what was added as well: a message at the bottom would
              // cover the save bar.
              Semantics(
                liveRegion: true,
                child: Text(
                  problem ??
                      'Ergibt ${fresh.length} Zeitfenster '
                          'von ${Fmt.time(fresh.first.start)} '
                          'bis ${Fmt.time(fresh.last.end)} Uhr.'
                          '${skipped == 0 ? '' : ' $skipped weitere sind schon angelegt.'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: StageSpace.s),
              OutlinedButton.icon(
                onPressed: widget.enabled && problem == null
                    ? () => widget.onAdd(fresh)
                    : null,
                icon: const Icon(Icons.add),
                label: const Text('Zeitfenster hinzufügen'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Places per slot as a −/+ stepper.
class _CapacityStepper extends StatelessWidget {
  const _CapacityStepper({
    required this.value,
    required this.max,
    required this.onChanged,
  });
  final int value, max;
  final ValueChanged<int>? onChanged;
  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: const InputDecoration(labelText: 'Plätze je Zeitfenster'),
    child: Row(
      children: [
        IconButton.outlined(
          tooltip: 'Ein Platz weniger',
          onPressed: onChanged == null || value <= 1
              ? null
              : () => onChanged!(value - 1),
          icon: const Icon(Icons.remove),
        ),
        Expanded(
          child: Text(
            Fmt.count(value, 'Platz', 'Plätze'),
            key: const ValueKey('slot-capacity'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        IconButton.outlined(
          tooltip: 'Ein Platz mehr',
          onPressed: onChanged == null || value >= max
              ? null
              : () => onChanged!(value + 1),
          icon: const Icon(Icons.add),
        ),
      ],
    ),
  );
}

extension on TimeOfDay {
  String format24() => '${Fmt.two(hour)}:${Fmt.two(minute)}';
}
