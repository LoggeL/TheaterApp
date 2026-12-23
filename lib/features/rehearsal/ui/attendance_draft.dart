import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../data/api_client.dart';
import '../domain/implicit_attendance.dart';
import 'responses_view.dart' show memberResponseLabel;

/// What the row of one person shows: whether they are there (null = not
/// recorded), their answer to the event and whether the mark still has to be
/// saved.
@immutable
class AttendanceMark {
  const AttendanceMark({this.present, this.note = '', this.unsaved = false});
  final bool? present;
  final String note;
  final bool unsaved;

  @override
  bool operator ==(Object other) =>
      other is AttendanceMark &&
      present == other.present &&
      note == other.note &&
      unsaved == other.unsaved;
  @override
  int get hashCode => Object.hash(present, note, unsaved);
}

/// The sums shown above and below the list.
@immutable
class AttendanceTotals {
  const AttendanceTotals({
    this.people = 0,
    this.here = 0,
    this.away = 0,
    this.unsaved = 0,
    this.committed = 0,
    this.toMark = 0,
    this.undoable = 0,
    this.saving = false,
    this.queued = false,
    this.adopted = false,
  });

  final int people, here, away, unsaved;

  /// Invitees who said yes, and those of them not recorded yet.
  final int committed, toMark;

  /// People the last "mark all" recorded, while it can be taken back.
  final int undoable;

  /// Whether marks are on their way, and whether saved ones still wait on
  /// this device for a connection.
  final bool saving, queued;

  /// Whether the server took over commitments because nobody recorded.
  final bool adopted;
  int get unrecorded => people - here - away;

  List<Object> get _values => [
    people,
    here,
    away,
    unsaved,
    committed,
    toMark,
    undoable,
    saving,
    queued,
    adopted,
  ];

  @override
  bool operator ==(Object other) =>
      other is AttendanceTotals && listEquals(_values, other._values);
  @override
  int get hashCode => Object.hashAll(_values);
}

/// The attendance of one event while it is being recorded: the marks not
/// saved yet on top of the saved ones.
///
/// Every person has their own [markOf] and there is one [totals], so that a
/// tap rebuilds one row and the sums. Marks can be set at any time, also
/// while a save is on its way; none is lost by a refresh or a failed save.
class AttendanceDraft {
  AttendanceDraft(this.controller, this._opened) {
    controller.addListener(_controllerChanged);
    _read();
  }

  final AppController controller;
  final TheaterEvent _opened;
  TheaterEvent get event => controller.eventById(_opened.id) ?? _opened;

  /// The invitees: people without a record first, each group by name. The
  /// order is the one at opening; marking and saving never move a row away
  /// under the finger.
  ValueListenable<List<TheaterMember>> get people => _people;
  final _people = ValueNotifier<List<TheaterMember>>(const []);

  ValueListenable<AttendanceTotals> get totals => _totals;
  final _totals = ValueNotifier(const AttendanceTotals());

  /// Whether there are unsaved marks.
  ValueListenable<bool> get dirty => _dirty;
  final _dirty = ValueNotifier(false);

  ValueListenable<AttendanceMark> markOf(int id) => _mark(id);
  final _marks = <int, ValueNotifier<AttendanceMark>>{};
  ValueNotifier<AttendanceMark> _mark(int id) =>
      _marks[id] ??= ValueNotifier(const AttendanceMark());

  final _changes = <int, bool?>{};

  /// The version of each changed entry when it was marked: the server
  /// refuses the mark if someone else changed the entry since.
  final _versions = <int, int>{};

  /// Marks the server refused once. From then on they build on the current
  /// entry, and the row says what someone else recorded in the meantime.
  final _refusedMarks = <int>{};

  /// Entries someone else recorded in the meantime.
  final _conflicts = <int>{};

  /// Marks set by [markCommitted], for [undoCommitted].
  final _bulk = <int>{};

  /// Outbox entries of refused saves whose marks live on here.
  final _refused = <String>{};

  /// The marks on their way to the server, null while none are.
  Map<int, bool?>? _sent;
  bool get _saving => _sent != null;
  bool _disposed = false;

  // What the controller knows, read once per change of its data.
  int _version = -1;
  JsonMap _saved = const {};
  Map<String, String> _responses = const {};
  Map<int, String> _labels = const {};
  Set<int> _auto = const {};

  void dispose() {
    _disposed = true;
    controller.removeListener(_controllerChanged);
    _people.dispose();
    _totals.dispose();
    _dirty.dispose();
    for (final mark in _marks.values) {
      mark.dispose();
    }
  }

  void _controllerChanged() {
    // A change announced while widgets build is applied after the frame.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) _read();
      });
    } else {
      _read();
    }
  }

  void _reread() {
    _version = -1;
    _read();
  }

  void _read() {
    if (_version != controller.dataVersion) {
      _version = controller.dataVersion;
      final event = this.event;
      _saved = readJsonMap(controller.checkinsByEvent[event.id]);
      // Implicit attendees of an auto-accepted event count as confirmed.
      _responses = plannedResponses(controller, event);
      _auto = controller.autoCheckins(event.id);
      final people = _ordered(event);
      if (!_sameRows(people, _people.value)) _people.value = people;
      _labels = {
        for (final m in _people.value)
          m.id: memberResponseLabel(controller, event, m.id),
      };
      if (!_saving) {
        _recoverRefused();
        _rebase();
        _settle();
      }
    }
    _publish();
  }

  /// The current invitees in the order of the page; newly invited people
  /// follow at the end.
  List<TheaterMember> _ordered(TheaterEvent event) {
    final ensembles = controller.ensemblesOf(event.productionIds);
    final invited = [
      for (final m in controller.members)
        if (m.active && m.inAudience(event.roleIds, event.personIds, ensembles))
          m,
    ];
    final before = {for (final (i, m) in _people.value.indexed) m.id: i};
    final names = {for (final m in invited) m.id: m.name.toLowerCase()};
    int rank(TheaterMember m) =>
        before[m.id] ?? before.length + (_savedOf(m.id) == null ? 0 : 1);
    return invited..sort((a, b) {
      final order = rank(a).compareTo(rank(b));
      return order != 0 ? order : names[a.id]!.compareTo(names[b.id]!);
    });
  }

  /// Whether two lists show the same people in the same way; then the rows
  /// on screen stay as they are.
  static bool _sameRows(List<TheaterMember> a, List<TheaterMember> b) {
    if (a.length != b.length) return false;
    for (final (i, x) in a.indexed) {
      final y = b[i];
      if (x.id != y.id ||
          x.name != y.name ||
          x.initials != y.initials ||
          x.avatarId != y.avatarId ||
          !listEquals(x.roleIds, y.roleIds)) {
        return false;
      }
    }
    return true;
  }

  bool? _savedOf(int id) => _saved['$id'] as bool?;
  bool? _presentOf(int id) =>
      _changes.containsKey(id) ? _changes[id] : _savedOf(id);
  int _versionOf(int id) =>
      intValue(controller.checkinVersions['${_opened.id}:$id']);

  /// Takes marks back that the server refused after they had waited for a
  /// connection: they would otherwise only live on among the failed changes
  /// while the page shows the people as not recorded.
  void _recoverRefused() {
    final saves = controller.outbox.where(_savesThis).toList();
    for (final (i, action) in saves.indexed) {
      if (!action.failed || !_refused.add(action.id)) continue;
      // What was recorded after it is the newer word.
      final later = {
        for (final next in saves.skip(i + 1))
          for (final entry in jsonList(next.payload['members']))
            intValue(jsonMap(entry)['id']),
      };
      for (final entry in jsonList(action.payload['members'])) {
        final member = jsonMap(entry), id = intValue(member['id']);
        final present = member['present'] as bool?;
        if (later.contains(id) ||
            _changes.containsKey(id) ||
            present == _savedOf(id)) {
          continue;
        }
        _changes[id] = present;
        _versions[id] = intValue(member['version']);
        _refusedMarks.add(id);
      }
    }
  }

  void _rebase() {
    for (final id in _refusedMarks) {
      final current = _versionOf(id);
      if (!_changes.containsKey(id) || _versions[id] == current) continue;
      _versions[id] = current;
      if (_savedOf(id) != null) _conflicts.add(id);
    }
  }

  bool _savesThis(PendingAction action) =>
      action.payload['action'] == 'checkin.save' &&
      action.payload['eventId'] == _opened.id;

  /// Drops marks that say what is saved anyway and those of people who are
  /// no longer on the list.
  void _settle() {
    final listed = {for (final m in _people.value) m.id};
    _changes.removeWhere(
      (id, value) => value == _savedOf(id) || !listed.contains(id),
    );
    _versions.removeWhere((id, _) => !_changes.containsKey(id));
    _conflicts.removeWhere((id) => !_changes.containsKey(id));
    _refusedMarks.removeWhere((id) => !_changes.containsKey(id));
  }

  /// Records [value] for the person; null takes the record back.
  void mark(int id, bool? value) {
    _change(id, value);
    _bulk.remove(id);
    _publish(only: id);
  }

  void _change(int id, bool? value) {
    // While a save is on its way the saved state already shows it, although
    // it may still be refused: then every mark counts until it is settled.
    if (!_saving && value == _savedOf(id)) {
      _changes.remove(id);
      _versions.remove(id);
      _conflicts.remove(id);
      return;
    }
    _versions.putIfAbsent(id, () => _versionOf(id));
    _changes[id] = value;
  }

  bool _toMark(int id) => _responses['$id'] == 'yes' && _presentOf(id) == null;

  /// Records everyone who said yes as there, except those already recorded:
  /// a "Fehlt" set by hand stays.
  void markCommitted() {
    _bulk.clear();
    for (final m in _people.value) {
      if (!_toMark(m.id)) continue;
      _change(m.id, true);
      _bulk.add(m.id);
    }
    _publish();
  }

  /// Takes the last [markCommitted] back, except where it was corrected.
  void undoCommitted() {
    for (final id in _bulk) {
      _change(id, null);
    }
    _bulk.clear();
    _publish();
  }

  void _publish({int? only}) {
    var here = 0, away = 0, committed = 0, toMark = 0, adopted = false;
    for (final m in _people.value) {
      final id = m.id, present = _presentOf(id);
      if (present == true) here++;
      if (present == false) away++;
      if (_responses['$id'] == 'yes') {
        committed++;
        if (present == null) toMark++;
      }
      // Adopted from the own commitment after the deadline: an admin can
      // still correct it.
      final auto = _auto.contains(id) && _savedOf(id) == true;
      adopted = adopted || auto;
      if (only != null && only != id) continue;
      final unsaved = _changes.containsKey(id);
      final label = _labels[id] ?? '';
      _mark(id).value = AttendanceMark(
        present: present,
        unsaved: unsaved,
        note: _conflicts.contains(id)
            ? '$label · inzwischen als ${_savedOf(id) == true ? '„Da“' : '„Fehlt“'} erfasst'
            : auto
            // As long as the other one, so that the row keeps its height.
            ? '$label · ${unsaved ? 'von Hand korrigiert' : 'automatisch übernommen'}'
            : label,
      );
    }
    // Marks on their way are safe in the outbox, also when the page closes.
    final sent = _sent;
    _dirty.value = sent == null
        ? _changes.isNotEmpty
        : _changes.entries.any(
            (e) => !sent.containsKey(e.key) || sent[e.key] != e.value,
          );
    _totals.value = AttendanceTotals(
      people: _people.value.length,
      here: here,
      away: away,
      unsaved: _changes.length,
      committed: committed,
      toMark: toMark,
      undoable: _bulk.length,
      saving: _saving,
      queued: controller.outbox.any((a) => !a.failed && _savesThis(a)),
      adopted: adopted,
    );
  }

  /// Hands the marks over; null when there was nothing to save. Throws when
  /// the server refused them: they stay as unsaved marks then, based on the
  /// current state, so that saving again is possible.
  Future<ActionOutcome?> save() async {
    if (_saving || _changes.isEmpty) return null;
    final sent = _sent = Map.of(_changes);
    _bulk.clear();
    _publish();
    try {
      final outcome = await controller.performAction({
        'action': 'checkin.save',
        'eventId': _opened.id,
        'members': [
          for (final MapEntry(:key, :value) in sent.entries)
            {'id': key, 'present': value, 'version': _versions[key] ?? 0},
        ],
      });
      for (final MapEntry(:key, :value) in sent.entries) {
        _conflicts.remove(key);
        _refusedMarks.remove(key);
        if (_changes[key] == value) {
          _changes.remove(key);
          _versions.remove(key);
        } else {
          // Marked again meanwhile, now on top of what was just saved.
          _versions[key] = _versionOf(key);
        }
      }
      for (final id in _refused) {
        await controller.discardAction(id);
      }
      _refused.clear();
      return outcome;
    } on ApiException catch (e) {
      if (e.statusCode == 409) _refusedMarks.addAll(sent.keys);
      rethrow;
    } finally {
      _sent = null;
      if (!_disposed) _reread();
    }
  }
}
