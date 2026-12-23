import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/one_line_segmented_button.dart';
import '../../rehearsal/domain/implicit_attendance.dart';
import '../../slots/ui/slot_pools_screen.dart';
import '../domain/event_places.dart';
import '../domain/event_series.dart';
import '../domain/event_types.dart';
import 'event_cancel.dart';
import 'event_place_field.dart';
import 'event_time_fields.dart';

/// Matches `changePushWindowDays` on the server.
const changePushWindowDays = 14;

/// How the [EventEditorScreen] was left, if not by going back.
enum EventEditorResult { saved, deleted }

/// Opens the editor for [event]. Events from a slot pool follow their
/// bookings and are edited in the pool instead.
Future<EventEditorResult?> editEvent(
  BuildContext context,
  AppController controller,
  TheaterEvent event,
) async {
  if (event.fromSlotPool) {
    openSlotPool(context, controller, event.slotPoolId!);
    return null;
  }
  return openPage<EventEditorResult>(
    context,
    EventEditorScreen(controller: controller, event: event),
  );
}

class EventEditorScreen extends StatefulWidget {
  const EventEditorScreen({
    super.key,
    required this.controller,
    this.event,
    this.initialDay,
  });
  final AppController controller;
  final TheaterEvent? event;

  /// Day preselected for a new event, e.g. from the calendar.
  final DateTime? initialDay;
  @override
  State<EventEditorScreen> createState() => _EventEditorScreenState();
}

class _EventEditorScreenState extends State<EventEditorScreen> {
  late final TextEditingController _title, _place, _description;
  late final _typed = Listenable.merge([_title, _place, _description]);
  final _titleFocus = FocusNode();

  /// Where the save bar jumps to.
  final _timeKey = GlobalKey(), _audienceKey = GlobalKey();
  late DateTime _start, _end;
  late bool _locked;

  /// "Alle gelten als zugesagt": invitees only decline (servers with
  /// `autoAccept`).
  late bool _autoAccept;
  late String _kind;
  String? _production;

  /// The play an event belongs to (scenes, script) follows the chosen
  /// ensemble; without one an existing link is kept, e.g. a premiere for all.
  String? get _linkedProduction {
    if (_productionIds.isEmpty || _productionIds.contains(_production)) {
      return _production;
    }
    return widget.controller.productions
            .where((p) => _productionIds.contains(p.id))
            .firstOrNull
            ?.id ??
        _production;
  }

  /// Who is invited. The event stores three lists; all of them empty mean
  /// everyone, so a selection without anybody is never saved.
  late Recipients _to;
  Set<String> get _roleIds => _to.everyone ? const {} : _to.roleIds;
  Set<int> get _personIds => _to.everyone ? const {} : _to.personIds;
  Set<String> get _productionIds => _to.everyone ? const {} : _to.productionIds;
  bool _busy = false;

  /// Why the last attempt to save failed, and what it tried to save: the
  /// message goes once something changed.
  String? _error, _failedState;

  /// The title error shows only once the field has been edited.
  bool _titleTouched = false;

  /// Places of earlier events, worked out again only for a new plan.
  List<TheaterEvent>? _placesOf;
  List<String> _places = const [];
  List<String> get _knownPlaces {
    final events = widget.controller.events;
    if (!identical(events, _placesOf)) {
      _placesOf = events;
      _places = knownPlaces(events);
    }
    return _places;
  }

  /// Everything the member can change, to detect unsaved input.
  late final String _initialState;

  /// Repetition of a new event; null creates a single event.
  SeriesRhythm? _repeat;
  late DateTime _until;
  SeriesPlan? get _series => widget.event == null && _repeat != null
      ? planSeries(_start, _end, _repeat!, _until)
      : null;

  /// "Ganze Serie" instead of "Nur dieser Termin" for an occurrence of a
  /// series: the changes reach all its occurrences that have not started yet.
  bool _wholeSeries = false;

  /// "Wiederholen bis" of the whole series; the day of its last occurrence
  /// until changed.
  late DateTime _seriesEnd;
  late final DateTime _lastSeriesDay;

  /// Whether an occurrence can be edited for the whole series (servers with
  /// `seriesManage`).
  bool get _canEditSeries =>
      widget.event?.inSeries == true &&
      widget.controller.supports('seriesManage');

  /// All occurrences of the edited series, by start.
  List<TheaterEvent> get _occurrences {
    final series = widget.event?.seriesId;
    if (series == null) return const [];
    return widget.controller.events
        .where(
          (e) => e.seriesId == series && !e.fromSlotPool && e.startsAt != null,
        )
        .toList()
      ..sort((a, b) => a.startsAt!.compareTo(b.startsAt!));
  }

  /// Occurrences that have not started yet: those a whole-series edit changes.
  List<TheaterEvent> get _upcoming => _occurrences
      .where((e) => e.startsAt!.isAfter(widget.controller.now))
      .toList();

  /// The series rhythm; null when unknown (older series with irregular
  /// dates), which leaves its end as it is.
  SeriesRhythm? get _rhythm => SeriesRhythm.fromWire(
    _occurrences.map((e) => e.seriesEvery).nonNulls.firstOrNull,
  );

  /// What the picked "Wiederholen bis" day adds or removes.
  SeriesEndChange? get _endChange =>
      _wholeSeries && _rhythm != null && _occurrences.isNotEmpty
      ? planSeriesEnd(
          starts: [for (final e in _occurrences) e.startsAt!],
          anchor: widget.event!.startsAt!,
          rhythm: _rhythm,
          until: _seriesEnd,
          now: widget.controller.now,
        )
      : null;
  bool get _extending => _endChange?.added.isNotEmpty ?? false;

  /// On by default. For an edit the server pushes only a new date, time or
  /// place; switched off, nothing is pushed.
  bool _push = true;

  /// Whether an edit changes what attendees must know: date, time or place,
  /// or new dates of a series. Typo fixes in title or description are never
  /// pushed (as on the server).
  bool get _relevantChange => _extending || _relevantTimeOrPlace;
  bool get _relevantTimeOrPlace {
    final old = widget.event;
    return old == null ||
        !(old.startsAt?.isAtSameMomentAs(_start) ?? false) ||
        !(old.endsAt?.isAtSameMomentAs(_end) ?? false) ||
        old.place.trim() != _place.text.trim();
  }

  /// Changes are pushed only for events within the next two weeks (before or
  /// after the change), mirroring the server; new dates of a series always.
  bool get _changeIsNear {
    final old = widget.event?.startsAt;
    if (old == null || _extending) return true;
    final now = widget.controller.now;
    bool near(DateTime at) =>
        at.isAfter(now) &&
        !at.isAfter(now.add(const Duration(days: changePushWindowDays)));
    if (_wholeSeries) return _upcoming.any((e) => near(e.startsAt!));
    return near(old) || near(_start);
  }

  /// Explains the auto-accept switch; switching it off on a saved event warns
  /// that the implicit answers end. Switching it is silent (server).
  String get _autoAcceptHint {
    if (widget.event?.autoAccept == true && !_autoAccept) {
      return 'Wer nicht ausdrücklich zugesagt hat, gilt danach wieder als '
          'offen.';
    }
    return 'Eingeladene sagen nur ab, wenn sie nicht können. Sie werden zwei '
        'Tage vorher erinnert.${_series != null
            ? ' Gilt für alle Termine der Serie.'
            : _wholeSeries
            ? ' Gilt für alle kommenden Termine der Serie.'
            : ''}';
  }

  bool get _titleMissing => _title.text.trim().isEmpty;
  bool get _endBeforeStart => !_end.isAfter(_start);

  EditorStatus _status() => EditorStatus(
    dirty: _dirty && !_busy,
    isNew: widget.event == null,
    saving: _busy,
    missing: _titleMissing
        ? EditorGap('Titel', focus: _titleFocus)
        : !_to.chosen
        ? EditorGap('Eingeladene', field: _audienceKey)
        : null,
    problem: _endBeforeStart
        ? EditorGap('Das Ende muss nach dem Beginn liegen.', field: _timeKey)
        : _series?.problem != null || _endChange?.problem != null
        ? EditorGap('Das Ende der Serie passt nicht.', field: _timeKey)
        : null,
    error: _error != null && _failedState == _state ? _error : null,
  );

  String get _state => [
    _title.text,
    _place.text,
    _description.text,
    _start,
    _end,
    _locked,
    _autoAccept,
    _kind,
    _push,
    _repeat,
    _until,
    _wholeSeries,
    _seriesEnd,
    _to.everyone,
    (_roleIds.toList()..sort()).join(','),
    (_personIds.toList()..sort()).join(','),
    (_productionIds.toList()..sort()).join(','),
  ].join('\u0000');

  bool get _dirty => _state != _initialState;

  @override
  void initState() {
    super.initState();
    final e = widget.event;
    _to = Recipients.fromIds(
      e?.roleIds ?? const [],
      e?.personIds ?? const [],
      e?.productionIds ?? const [],
    );
    _title = TextEditingController(text: e?.title);
    _description = TextEditingController(text: e?.description);
    _place = TextEditingController(text: e?.place ?? 'Kolpingheim');
    final next =
        widget.initialDay ?? widget.controller.now.add(const Duration(days: 1));
    _start = e?.startsAt ?? DateTime(next.year, next.month, next.day, 19);
    _end = e?.endsAt ?? _start.add(const Duration(hours: 2));
    // Eight weeks; calendar arithmetic, as a Duration would shift at DST.
    _until = DateTime(_start.year, _start.month, _start.day + 56);
    _lastSeriesDay = DateUtils.dateOnly(
      [
        _start,
        for (final o in _occurrences) o.startsAt!,
      ].reduce((a, b) => a.isAfter(b) ? a : b),
    );
    _seriesEnd = _lastSeriesDay;
    _locked = e?.locked ?? false;
    _autoAccept = e?.autoAccept ?? false;
    _kind = e?.kind ?? 'rehearsal';
    _production = e?.productionId;
    _initialState = _state;
    _title.addListener(() {
      if (_title.text != (e?.title ?? '')) _titleTouched = true;
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _place.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  Future<DateTime?> _day(DateTime initial, {DateTime? first}) => showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: first ?? DateTime(2020),
    lastDate: DateTime(2100),
  );

  /// Moves the event to another day, with its times.
  Future<void> _pickDay() async {
    final d = await _day(_start);
    if (d == null || !mounted) return;
    setState(() {
      // Calendar arithmetic, as a Duration would shift at DST.
      final nights = DateTime.utc(
        _end.year,
        _end.month,
        _end.day,
      ).difference(DateTime.utc(_start.year, _start.month, _start.day)).inDays;
      _start = DateTime(d.year, d.month, d.day, _start.hour, _start.minute);
      _end = DateTime(d.year, d.month, d.day + nights, _end.hour, _end.minute);
    });
  }

  Future<void> _pickTime(bool start) async {
    final current = start ? _start : _end;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
      helpText: start ? 'Beginn' : 'Ende',
    );
    if (time == null || !mounted) return;
    setState(() {
      final value = DateTime(
        current.year,
        current.month,
        current.day,
        time.hour,
        time.minute,
      );
      if (start) {
        // The event keeps its length.
        final duration = _end.difference(_start);
        _start = value;
        _end = value.add(duration);
      } else {
        _end = value;
      }
    });
  }

  void _setEndDay(DateTime day) => setState(
    () => _end = DateTime(day.year, day.month, day.day, _end.hour, _end.minute),
  );

  Future<void> _pickEndDay() async {
    final first = DateUtils.dateOnly(_start);
    final d = await _day(_end.isBefore(first) ? first : _end, first: first);
    if (d != null && mounted) _setEndDay(d);
  }

  Future<void> _pickUntil() async {
    final first = DateUtils.dateOnly(_start);
    final last = DateTime(_start.year + 1, _start.month, _start.day);
    final d = await showDatePicker(
      context: context,
      // The start may have moved since the end of the series was picked.
      initialDate: _until.isBefore(first)
          ? first
          : _until.isAfter(last)
          ? last
          : _until,
      firstDate: first,
      lastDate: last,
    );
    if (d != null && mounted) setState(() => _until = d);
  }

  /// Switches between "Nur dieser Termin" and "Ganze Serie". The whole
  /// series keeps each occurrence's date, so a date picked for this one alone
  /// goes back to its own (with the picked times).
  void _setWholeSeries(bool whole) => setState(() {
    _wholeSeries = whole;
    _seriesEnd = _lastSeriesDay;
    final s = widget.event!.startsAt, e = widget.event!.endsAt;
    if (!whole || s == null || e == null) return;
    _start = DateTime(s.year, s.month, s.day, _start.hour, _start.minute);
    _end = DateTime(e.year, e.month, e.day, _end.hour, _end.minute);
  });

  /// "Wiederholen bis": from this occurrence (or the last started one) up to
  /// a year after the last occurrence, as the server allows.
  Future<void> _pickSeriesEnd() async {
    final now = widget.controller.now;
    var first = DateUtils.dateOnly(widget.event!.startsAt!);
    for (final o in _occurrences.where((o) => !o.startsAt!.isAfter(now))) {
      final day = DateUtils.dateOnly(o.startsAt!);
      if (day.isAfter(first)) first = day;
    }
    final last = DateTime(
      _lastSeriesDay.year + 1,
      _lastSeriesDay.month,
      _lastSeriesDay.day,
    );
    final d = await showDatePicker(
      context: context,
      initialDate: _seriesEnd.isBefore(first) ? first : _seriesEnd,
      firstDate: first,
      lastDate: last,
    );
    if (d != null && mounted) setState(() => _seriesEnd = d);
  }

  /// Ending a series earlier deletes its later occurrences; asked first.
  Future<bool> _confirmSeriesEnd(List<DateTime> removed) {
    final n = removed.length;
    // Deleting upcoming events always pushes the cancellation (server).
    final notice = widget.controller.pushConfigured
        ? ' Wer eingeladen ist und nicht abgesagt hat, erfährt per Push von '
              'der Absage.'
        : '';
    final day = Fmt.dayMonth.format(_seriesEnd);
    return confirmDestructive(
      context,
      title: 'Serie verkürzen?',
      message: n == 1
          ? 'Der Termin nach dem $day wird mit seinen Rückmeldungen '
                'gelöscht.$notice'
          : 'Die $n Termine nach dem $day werden mit ihren Rückmeldungen '
                'gelöscht.$notice',
      confirmLabel: n == 1 ? 'Termin löschen' : '$n Termine löschen',
    );
  }

  Future<void> _save() async {
    final whole = _wholeSeries, end = _endChange;
    final ending = end != null && end.removed.isNotEmpty;
    if (ending && (!await _confirmSeriesEnd(end.removed) || !mounted)) return;
    final state = _state;
    setState(() {
      _busy = true;
      _error = null;
    });
    final push = _withPush;
    final series = _series;
    try {
      final result = await widget.controller.performActionWithResult({
        'action': 'event.save',
        'id': widget.event?.id,
        'version': widget.event?.version,
        'title': _title.text.trim(),
        'description': _description.text,
        'startsAt': _start.toUtc().toIso8601String(),
        'endsAt': _end.toUtc().toIso8601String(),
        'place': _place.text,
        'locked': _locked,
        // Older servers do not know the field; edits there keep it unset.
        if (widget.controller.supports('autoAccept')) 'autoAccept': _autoAccept,
        'type': _kind,
        'productionId': _linkedProduction,
        'roleIds': _roleIds.toList(),
        'personIds': _personIds.toList(),
        'productionIds': _productionIds.toList(),
        'sceneIds': _linkedProduction == widget.event?.productionId
            ? widget.event?.sceneIds ?? []
            : [],
        'push': push,
        if (series != null)
          'repeat': {'every': _repeat!.wire, 'until': seriesUntilValue(_until)},
        if (whole) 'series': 'all',
        if (whole && (_extending || ending))
          'until': seriesUntilValue(_seriesEnd),
      });
      if (!mounted) return;
      final outcome = result.outcome, data = result.data;
      final what = series != null
          ? 'Terminserie'
          : whole
          ? 'Serie'
          : 'Termin';
      String count(String key, String label) {
        final n = jsonList(data?[key]).length;
        return n == 0 ? '' : '$n $label';
      }

      final details = [
        count('ids', 'geändert'),
        count('added', 'neu'),
        count('removed', 'gelöscht'),
      ].where((x) => x.isNotEmpty).join(', ');
      final saved = whole && details.isNotEmpty
          ? 'Serie gespeichert ($details)'
          : '$what gespeichert';
      // Without a reply (queued, demo, older server) the request decides.
      final skipped = switch (data?['pushSkipped']) {
        'far_future' =>
          ' – kein Push, der Termin liegt mehr als $changePushWindowDays Tage entfernt.',
        'disabled' => ' – kein Push, der Versand ist nicht eingerichtet.',
        'unchanged' => ' – kein Push, Zeit und Ort sind unverändert.',
        _ => ' – ohne Push.',
      };
      showDone(
        context,
        push
            ? outcomeText(
                outcome,
                done: data?['pushQueued'] == false
                    ? '$saved$skipped'
                    : '$saved, Benachrichtigung wird verschickt.',
                queued:
                    '$what vorgemerkt, Benachrichtigung folgt nach der Übertragung.',
              )
            : outcomeText(
                outcome,
                done: series != null
                    ? 'Terminserie mit ${series.starts.length} Terminen angelegt'
                    : saved,
                queued: '$what vorgemerkt – wird bei Verbindung übertragen.',
              ),
      );
      Navigator.pop(context, EventEditorResult.saved);
    } catch (e) {
      _error = userMessage(e);
      _failedState = state;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 'single' or, for a series, 'following'; null when cancelled.
  Future<String?> _confirmDelete() async {
    // Deleting an upcoming event always pushes the cancellation (server).
    final notice =
        widget.controller.pushConfigured &&
            (widget.event!.endsAt?.isAfter(widget.controller.now) ?? false)
        ? ' Wer eingeladen ist und nicht abgesagt hat, erfährt per Push von '
              'der Absage.'
        : '';
    if (!widget.event!.inSeries) {
      final confirmed = await confirmDestructive(
        context,
        title: 'Termin löschen?',
        message: 'Der Termin und seine Rückmeldungen werden entfernt.$notice',
        confirmLabel: 'Löschen',
      );
      return confirmed ? 'single' : null;
    }
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Serientermin löschen?'),
        content: Text(
          'Der Termin gehört zu einer Serie. Gelöschte Termine verlieren '
          'ihre Rückmeldungen.$notice',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, 'following'),
            child: const Text('Diesen und alle folgenden'),
          ),
          // The narrower choice is the safe default.
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'single'),
            child: const Text('Nur diesen Termin'),
          ),
        ],
      ),
    );
  }

  /// Calls the event off (or withdraws that) and leaves the editor; unsaved
  /// edits of the form are not kept.
  Future<void> _cancel({required bool undo}) async {
    final event = widget.event!;
    void sending() => setState(() => _busy = true);
    try {
      final done = undo
          ? await uncancelEvent(
              context,
              widget.controller,
              event,
              onSending: sending,
            )
          : await cancelEvent(
              context,
              widget.controller,
              event,
              onSending: sending,
            );
      if (done && mounted) Navigator.pop(context, EventEditorResult.saved);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final choice = await _confirmDelete();
    if (choice == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final outcome = await widget.controller.performAction({
        'action': 'event.delete',
        'id': widget.event!.id,
        'version': widget.event!.version,
        if (choice == 'following') 'series': 'following',
      });
      if (!mounted) return;
      showDone(
        context,
        outcomeText(
          outcome,
          done: choice == 'following' ? 'Termine gelöscht' : 'Termin gelöscht',
          queued: 'Löschen vorgemerkt – wird bei Verbindung übertragen.',
        ),
      );
      Navigator.pop(context, EventEditorResult.deleted);
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// "Nur dieser Termin" or "Ganze Serie", with what the choice means.
  Widget _seriesScope() {
    final upcoming = _upcoming.length;
    final String hint;
    if (!_wholeSeries) {
      hint = 'Teil einer Serie – Änderungen gelten nur für diesen Termin.';
    } else if (upcoming == 0) {
      hint =
          'Alle Termine der Serie haben schon begonnen und bleiben, wie sie '
          'sind.${_rhythm == null ? '' : ' Über „Wiederholen bis“ kannst du die Serie verlängern.'}';
    } else {
      hint =
          'Gilt für ${upcoming == 1 ? 'den kommenden Termin' : 'alle $upcoming kommenden Termine'} '
          'der Serie, vergangene bleiben unverändert. Übernommen wird nur, '
          'was du hier änderst: Einzeln angepasste Termine behalten ihre '
          'übrigen Angaben. Jeder Termin behält sein Datum, nur die Uhrzeit '
          'lässt sich ändern.';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OneLineSegmentedButton<bool>(
          key: const ValueKey('event-series-scope'),
          segments: const [
            ButtonSegment(
              value: false,
              label: Text('Nur dieser Termin'),
              icon: Icon(Icons.event_outlined),
            ),
            ButtonSegment(
              value: true,
              label: Text('Ganze Serie'),
              icon: Icon(Icons.repeat),
            ),
          ],
          selected: {_wholeSeries},
          onSelectionChanged: _busy
              ? null
              : (selection) => _setWholeSeries(selection.single),
        ),
        const SizedBox(height: StageSpace.s),
        Text(
          hint,
          key: const ValueKey('event-series-scope-hint'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  /// A line about the series below its rows: what saving does, or why it
  /// cannot be saved.
  Widget _seriesNote(Key key, {String? problem, required String summary}) =>
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: StageSpace.l,
          vertical: StageSpace.m,
        ),
        child: Text(
          problem ?? summary,
          key: key,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: problem == null ? null : Theme.of(context).colorScheme.error,
          ),
        ),
      );

  /// How a new event repeats.
  List<Widget> _repeatRows() => [
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
      child: DropdownButtonFormField<SeriesRhythm?>(
        key: const ValueKey('event-repeat'),
        initialValue: _repeat,
        decoration: const InputDecoration(
          labelText: 'Wiederholen',
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(vertical: 10),
        ),
        items: [
          const DropdownMenuItem(value: null, child: Text('Nie')),
          for (final r in SeriesRhythm.values)
            DropdownMenuItem(value: r, child: Text(r.label)),
        ],
        onChanged: (r) => setState(() => _repeat = r),
      ),
    ),
    if (_series case final series?) ...[
      ValueCell(
        key: const ValueKey('event-repeat-until'),
        label: 'Wiederholen bis',
        value: Fmt.weekdayDateYear.format(_until),
        onTap: _pickUntil,
      ),
      _seriesNote(
        const ValueKey('event-repeat-summary'),
        problem: series.problem,
        summary: series.summary,
      ),
    ],
  ];

  /// The rhythm of the series (read-only) and its end, which extends or
  /// shortens the series; an unknown rhythm only allows editing.
  List<Widget> _seriesEndRows() {
    final rhythm = _rhythm, end = _endChange;
    final starts = [for (final e in _occurrences) e.startsAt!];
    return [
      ValueCell(
        key: const ValueKey('event-series-rhythm'),
        label: 'Wiederholung',
        value: rhythm == null || starts.isEmpty
            ? 'Unregelmäßig – das Serienende lässt sich hier nicht ändern.'
            : seriesRhythmLabel(rhythm, starts),
      ),
      if (end != null) ...[
        ValueCell(
          key: const ValueKey('event-series-until'),
          label: 'Wiederholen bis',
          value: Fmt.weekdayDateYear.format(_seriesEnd),
          onTap: _busy ? null : _pickSeriesEnd,
        ),
        if ((end.problem ?? end.summary).isNotEmpty)
          _seriesNote(
            const ValueKey('event-series-end-summary'),
            problem: end.problem,
            summary: end.summary,
          ),
      ],
    ];
  }

  List<Widget> _fields(BuildContext context) {
    final event = widget.event;
    return [
      EditorFields(
        children: [
          if (event?.cancelled == true)
            const NoticeBar(
              key: ValueKey('event-editor-cancelled'),
              'Dieser Termin ist abgesagt. Änderungen werden nicht gepusht.',
              icon: Icons.event_busy_outlined,
              tone: NoticeTone.error,
            ),
          if (_canEditSeries)
            _seriesScope()
          else if (event?.inSeries == true)
            const NoticeBar(
              'Teil einer Serie – Änderungen gelten nur für diesen Termin.',
              icon: Icons.repeat,
              tone: NoticeTone.neutral,
            ),
          ListenableBuilder(
            listenable: _title,
            builder: (context, _) => TextField(
              controller: _title,
              focusNode: _titleFocus,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                label: const RequiredLabel('Titel'),
                errorText: _titleTouched && _titleMissing
                    ? 'Bitte einen Titel eingeben.'
                    : null,
              ),
            ),
          ),
          DropdownButtonFormField<String>(
            key: const ValueKey('event-kind'),
            initialValue: _kind,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Art des Termins'),
            items: [
              for (final MapEntry(:key, :value) in eventTypes.entries)
                DropdownMenuItem(value: key, child: Text(value)),
            ],
            onChanged: (s) => setState(() => _kind = s!),
          ),
          EventTimeFields(
            key: _timeKey,
            start: _start,
            end: _end,
            dayPerEvent: _wholeSeries,
            onDay: _pickDay,
            onStart: () => _pickTime(true),
            onEnd: () => _pickTime(false),
            onNextDay: _wholeSeries
                ? null
                : () => _setEndDay(
                    DateTime(_start.year, _start.month, _start.day + 1),
                  ),
            repetition: event == null
                ? _repeatRows()
                : _wholeSeries
                ? _seriesEndRows()
                : const [],
          ),
          EventPlaceField(controller: _place, places: _knownPlaces),
        ],
      ),
      EditorFields(
        key: _audienceKey,
        title: 'Eingeladen',
        children: [
          AudienceField(
            controller: widget.controller,
            value: _to,
            pickerTitle: 'Eingeladene',
            enabled: !_busy,
            onChanged: (value) => setState(() => _to = value),
          ),
          // A play's event for everyone is often meant for its ensemble only.
          if (_to.everyone &&
              widget.controller.activeProductions.any(
                (p) => p.id == _production,
              ))
            NoticeBar(
              key: const ValueKey('event-audience-everyone-hint'),
              'Dieser Termin gilt für alle Mitglieder. Nur fürs Ensemble?',
              icon: Icons.info_outline,
              actionLabel: 'Ensemble wählen',
              onAction: () => setState(
                () => _to = Recipients(
                  everyone: false,
                  productionIds: {_production!},
                ),
              ),
            ),
        ],
      ),
      // Its rows show what is typed into them.
      ListenableBuilder(
        listenable: _typed,
        builder: (context, _) => _details(),
      ),
    ];
  }

  EditorDetails _details() {
    final c = widget.controller;
    final autoAccept = c.supports('autoAccept');
    final otherDay = !DateUtils.isSameDay(_start, _end);
    return EditorDetails(
      children: [
        EditorDetail(
          icon: Icons.notes,
          title: 'Beschreibung',
          value: () => excerpt(_description.text),
          open: _description.text.isNotEmpty,
          child: TextField(
            controller: _description,
            minLines: 3,
            maxLines: 8,
            maxLength: 5000,
            buildCounter: nearLimitCounter,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Beschreibung',
              alignLabelWithHint: true,
            ),
          ),
        ),
        EditorDetail(
          icon: Icons.how_to_reg_outlined,
          title: 'Rückmeldungen',
          value: () => [
            _locked ? 'Geschlossen' : 'Offen',
            if (_autoAccept)
              'alle gelten als zugesagt'
            else if (autoAccept && !_locked)
              'ausdrückliche Antwort nötig',
          ].join(' · '),
          open: _locked || _autoAccept,
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _locked,
                onChanged: (v) => setState(() => _locked = v),
                title: const Text('Rückmeldungen geschlossen'),
              ),
              if (autoAccept)
                SwitchListTile(
                  key: const ValueKey('event-auto-accept'),
                  contentPadding: EdgeInsets.zero,
                  value: _autoAccept,
                  onChanged: (v) => setState(() => _autoAccept = v),
                  title: const Text('Alle gelten als zugesagt'),
                  subtitle: Text(_autoAcceptHint),
                ),
            ],
          ),
        ),
        // A cancelled event stays quiet (server).
        if (widget.event?.cancelled != true)
          EditorDetail(
            icon: Icons.notifications_active_outlined,
            title: 'Push',
            value: _pushValue,
            child: SwitchListTile(
              key: const ValueKey('event-push'),
              contentPadding: EdgeInsets.zero,
              value: _push && c.pushConfigured && _changeIsNear,
              onChanged: c.pushConfigured && _changeIsNear
                  ? (v) => setState(() => _push = v)
                  : null,
              title: Text(
                widget.event == null || _extending
                    ? 'Eingeladene per Push benachrichtigen'
                    : 'Neue Zeit oder neuen Ort per Push melden',
              ),
              subtitle: Text(_pushHint),
            ),
          ),
        // A whole series only changes its times. Last, so that the rows above
        // stay in place, and open or closed, when it comes and goes.
        if (!_wholeSeries)
          EditorDetail(
            icon: Icons.date_range_outlined,
            title: 'Mehrere Tage',
            value: () => otherDay
                ? 'Endet am ${Fmt.weekdayDateYear.format(_end)}'
                : 'Nein, endet am selben Tag',
            open: otherDay,
            child: Wrap(
              spacing: StageSpace.s,
              children: [
                OutlinedButton(
                  key: const ValueKey('event-end-day'),
                  onPressed: _busy ? null : _pickEndDay,
                  child: Text(
                    otherDay ? 'Anderes Enddatum' : 'Enddatum wählen',
                  ),
                ),
                if (otherDay)
                  TextButton(
                    onPressed: _busy ? null : () => _setEndDay(_start),
                    child: const Text('Endet am selben Tag'),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  // A cancelled event stays quiet (server).
  bool get _withPush =>
      _push &&
      widget.event?.cancelled != true &&
      widget.controller.pushConfigured &&
      _changeIsNear &&
      _relevantChange;

  /// How many people that push goes to: everyone invited to new dates, and
  /// of a change those who plan to come (server).
  int _informed() {
    if (!_withPush || !_to.chosen) return 0;
    final c = widget.controller, event = widget.event;
    final invited = _to.members(c);
    if (event == null || _extending) return invited.length;
    final answers = _autoAccept
        ? plannedResponses(c, event)
        : readJsonMap(c.memberAttendanceByEvent[event.id]);
    // Switched on just now, it counts everyone in who has not declined.
    final everyone = _autoAccept && !event.autoAccept;
    return invited.where((m) {
      final answer = answers['${m.id}'];
      return answer == 'yes' || answer == 'late' || everyone && answer != 'no';
    }).length;
  }

  /// Whether saving now sends a push, and to whom, in a few words.
  String _pushValue() {
    if (!widget.controller.pushConfigured) return 'Noch nicht eingerichtet';
    if (!_changeIsNear) return 'Nein, erst $changePushWindowDays Tage vorher';
    if (!_relevantChange) return 'Nein, Zeit und Ort sind unverändert';
    if (!_push) return 'Aus';
    if (widget.event == null || _extending) {
      return !_to.chosen
          ? 'An'
          : 'An, ${Fmt.count(_to.members(widget.controller).length, 'Person', 'Personen')}';
    }
    return _autoAccept
        ? 'An alle, die nicht abgesagt haben'
        : 'An alle, die zugesagt haben';
  }

  /// What the push switch does.
  String get _pushHint {
    if (!_changeIsNear) {
      return '${_wholeSeries ? 'Die kommenden Termine liegen' : 'Der Termin liegt'} '
          'mehr als $changePushWindowDays Tage in der Zukunft. Änderungen '
          'werden erst ab $changePushWindowDays Tagen vorher gepusht.';
    }
    if (!widget.controller.pushConfigured) {
      return 'Push ist noch nicht eingerichtet.';
    }
    final audience = _to.chosen
        ? widget.controller.audienceLabel(_roleIds, _personIds, _productionIds)
        : 'noch niemand ausgewählt';
    if (widget.event == null) {
      return '${_series == null ? '' : 'Eine Benachrichtigung für die ganze Serie. '}'
          'Geht an: $audience';
    }
    // Like a new series: one push for all new dates.
    if (_extending) {
      return 'Eine Benachrichtigung für die neuen Termine'
          '${_relevantTimeOrPlace ? ', eine weitere für die neue Zeit oder den neuen Ort' : ''}. '
          'Geht an: $audience';
    }
    // Changes only reach people who accepted (server).
    if (!_relevantChange) {
      return 'Datum, Uhrzeit und Ort sind unverändert, daher geht kein Push '
          'raus. Änderungen an Titel oder Beschreibung werden nie gepusht.';
    }
    return _autoAccept
        ? 'Geht an alle Eingeladenen, die nicht abgesagt haben ($audience). '
              'Ausgeschaltet geht kein Push raus.'
        : 'Geht an alle, die zugesagt haben ($audience). Ausgeschaltet geht '
              'kein Push raus.';
  }

  /// Ends the event for good; apart from what is saved with the button.
  List<Widget> _ending(BuildContext context) {
    final event = widget.event!;
    return [
      const SectionHead('Termin beenden', top: 0),
      RowSheet(
        leading: false,
        children: [
          if (canCancelEvent(widget.controller, event))
            DangerRow(
              key: const ValueKey('event-editor-cancel'),
              label: 'Termin absagen',
              onPressed: _busy ? null : () => _cancel(undo: false),
            )
          else if (canUncancelEvent(widget.controller, event))
            DangerRow(
              key: const ValueKey('event-editor-uncancel'),
              label: 'Absage zurücknehmen',
              danger: false,
              onPressed: _busy ? null : () => _cancel(undo: true),
            ),
          DangerRow(label: 'Termin löschen', onPressed: _busy ? null : _delete),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => EditorPage(
    controller: widget.controller,
    permission: eventsPermission,
    title: widget.event == null
        ? 'Termin anlegen'
        : _wholeSeries
        ? 'Serie bearbeiten'
        : 'Termin bearbeiten',
    listenable: _typed,
    status: _status,
    saveLabel: _series != null
        ? 'Terminserie speichern'
        : _wholeSeries
        ? 'Serie speichern'
        : 'Termin speichern',
    informs: _informed,
    onSave: _save,
    aside: widget.event == null ? null : _ending,
    children: _fields,
  );
}
