import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets.dart';
import '../../events/admin/editor_parts.dart';
import '../../events/domain/event_types.dart';
import '../domain/slot_pool.dart';
import 'draft_slots.dart';
import 'slot_generator.dart';

class SlotPoolEditorScreen extends StatefulWidget {
  const SlotPoolEditorScreen({super.key, required this.controller, this.pool});
  final AppController controller;

  /// Raw snapshot entry of the pool to edit; null creates a new pool.
  final JsonMap? pool;
  @override
  State<SlotPoolEditorScreen> createState() => _SlotPoolEditorScreenState();
}

class _SlotPoolEditorScreenState extends State<SlotPoolEditorScreen> {
  static const maxSlots = 100;
  static const _defaultPlace = 'Kolpingheim';
  late final TextEditingController _title, _description, _place;
  late final _typed = Listenable.merge([_title, _description, _place]);
  final _titleFocus = FocusNode();

  /// Where the save bar jumps to.
  final _slotsKey = GlobalKey(), _audienceKey = GlobalKey();
  late String _kind;

  /// Who is invited. The pool stores three lists; all of them empty mean
  /// everyone, so a selection without anybody is never saved.
  late Recipients _to;
  late List<DraftSlot> _slots;

  /// The day whose slots are listed.
  DateTime? _openDay;

  /// The day the generator starts with.
  late final DateTime _firstDay;
  bool _busy = false;

  /// Why the last attempt to save failed, and what it tried to save: the
  /// message goes once something changed.
  String? _error;
  List<Object?>? _failedState;

  /// The pool as opened, to tell whether anything changed since.
  late final List<Object?> _initial;

  @override
  void initState() {
    super.initState();
    final json = widget.pool;
    final pool = json == null ? null : SlotPool.fromJson(json);
    _title = TextEditingController(text: pool?.title);
    _description = TextEditingController(text: pool?.description);
    _place = TextEditingController(text: pool?.place ?? _defaultPlace);
    _kind = eventTypes.containsKey(pool?.kind) ? pool!.kind : 'other';
    _to = Recipients.fromIds(
      pool?.roleIds ?? const [],
      pool?.personIds ?? const [],
      pool?.productionIds ?? const [],
    );
    _slots = [
      for (final s in pool?.slots ?? const <TimeSlot>[])
        DraftSlot(s.startsAt, s.endsAt, s.capacity, id: s.id, booked: s.booked),
    ];
    final last = _slots.lastOrNull?.start ?? widget.controller.now;
    _firstDay = DateTime(last.year, last.month, last.day + 1);
    if (_slots.isNotEmpty && DateUtils.isSameDay(_slots.first.start, last)) {
      _openDay = DateUtils.dateOnly(last);
    }
    _initial = _state;
  }

  List<Object?> get _state => [
    _title.text,
    _description.text,
    _place.text,
    _kind,
    _to.everyone,
    if (!_to.everyone) ...[
      (_to.roleIds.toList()..sort()).join(','),
      (_to.personIds.toList()..sort()).join(','),
      (_to.productionIds.toList()..sort()).join(','),
    ],
    for (final s in _slots) ...[s.id, s.start, s.end, s.capacity],
  ];

  EditorStatus _status() {
    final state = _state;
    return EditorStatus(
      dirty: !_busy && !listEquals(state, _initial),
      isNew: widget.pool == null,
      saving: _busy,
      missing: _title.text.trim().isEmpty
          ? EditorGap('Titel', focus: _titleFocus)
          : _slots.isEmpty
          ? EditorGap('Zeitfenster', field: _slotsKey)
          : _to.chosen
          ? null
          : EditorGap('Eingeladene', field: _audienceKey),
      error: listEquals(state, _failedState) ? _error : null,
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _place.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  /// The new day stays closed, so that the form for the next one is near.
  void _add(List<DraftSlot> slots) => setState(
    () =>
        _slots = [..._slots, ...slots]
          ..sort((a, b) => a.start.compareTo(b.start)),
  );

  Future<void> _save() async {
    final state = _state;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final outcome = await widget.controller.performAction({
        'action': 'slotPool.save',
        'id': widget.pool?['id'],
        'version': widget.pool?['version'],
        'title': _title.text,
        'description': _description.text,
        'place': _place.text,
        'type': _kind,
        'roleIds': [if (!_to.everyone) ..._to.roleIds],
        'personIds': [if (!_to.everyone) ..._to.personIds],
        'productionIds': [if (!_to.everyone) ..._to.productionIds],
        'slots': [
          for (final s in _slots)
            {
              'id': ?s.id,
              'startsAt': s.start.toUtc().toIso8601String(),
              'endsAt': s.end.toUtc().toIso8601String(),
              'capacity': s.capacity,
            },
        ],
      });
      if (!mounted) return;
      showDone(
        context,
        outcomeText(
          outcome,
          done: 'Terminfinder gespeichert',
          queued: 'Terminfinder vorgemerkt – wird bei Verbindung gesendet',
        ),
      );
      Navigator.pop(context);
    } catch (e) {
      _error = userMessage(e);
      _failedState = state;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _generator() => SlotGenerator(
    firstDay: _firstDay,
    now: widget.controller.now,
    taken: _slots,
    room: maxSlots - _slots.length,
    enabled: !_busy,
    onAdd: _add,
  );

  List<Widget> _fields(BuildContext context) => [
    EditorFields(
      children: [
        TextField(
          controller: _title,
          focusNode: _titleFocus,
          maxLength: 200,
          buildCounter: nearLimitCounter,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            label: RequiredLabel('Titel'),
            hintText: 'z. B. Fototermin',
          ),
        ),
      ],
    ),
    EditorFields(
      key: _slotsKey,
      title: _slots.isEmpty ? 'Zeitfenster' : 'Zeitfenster (${_slots.length})',
      children: [
        if (_slots.isNotEmpty)
          DraftSlotDays(
            slots: _slots,
            openDay: _openDay,
            onOpen: (day) => setState(() => _openDay = day),
            onRemove: _busy
                ? null
                : (slot) => setState(() => _slots = [..._slots]..remove(slot)),
          ),
        // A new pool starts with it; later on it is needed rarely.
        if (widget.pool == null)
          _generator()
        else
          RowSheet(
            children: [
              EditorDetail(
                icon: Icons.add,
                title: 'Weitere Zeitfenster',
                value: () => 'Hinzufügen, auch an anderen Tagen',
                child: _generator(),
              ),
            ],
          ),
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
        if (widget.pool == null && widget.controller.pushConfigured)
          const NoticeBar(
            'Wer eingeladen ist, bekommt beim Speichern eine Benachrichtigung.',
            icon: Icons.notifications_active_outlined,
            tone: NoticeTone.neutral,
          ),
      ],
    ),
    // Its rows show what is typed into them.
    ListenableBuilder(
      listenable: _typed,
      builder: (context, _) => EditorDetails(
        children: [
          EditorDetail(
            icon: Icons.notes,
            title: 'Beschreibung',
            value: () => excerpt(_description.text),
            open: _description.text.isNotEmpty,
            child: TextField(
              controller: _description,
              minLines: 2,
              maxLines: 6,
              maxLength: 3000,
              buildCounter: nearLimitCounter,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Beschreibung',
                alignLabelWithHint: true,
              ),
            ),
          ),
          EditorDetail(
            icon: Icons.place_outlined,
            title: 'Ort',
            value: () => excerpt(_place.text, empty: 'Kein Ort'),
            open: _place.text != _defaultPlace,
            child: TextField(
              controller: _place,
              decoration: const InputDecoration(labelText: 'Ort'),
            ),
          ),
          EditorDetail(
            icon: Icons.category_outlined,
            title: 'Art des Termins',
            value: () => eventTypes[_kind]!,
            open: _kind != 'other',
            child: DropdownButtonFormField<String>(
              key: const ValueKey('slot-pool-kind'),
              initialValue: _kind,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Art des Termins'),
              items: [
                for (final MapEntry(:key, :value) in eventTypes.entries)
                  DropdownMenuItem(value: key, child: Text(value)),
              ],
              onChanged: _busy ? null : (s) => setState(() => _kind = s!),
            ),
          ),
        ],
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) => EditorPage(
    controller: widget.controller,
    permission: eventsPermission,
    title: widget.pool == null
        ? 'Terminfinder anlegen'
        : 'Terminfinder bearbeiten',
    listenable: _typed,
    status: _status,
    saveLabel: 'Speichern',
    onSave: _save,
    children: _fields,
  );
}
