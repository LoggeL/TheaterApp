import 'package:flutter/foundation.dart';

import '../../domain/free/free_text.dart';
import '../../domain/script_parser.dart' show speakersNamed;
import '../../domain/script_source.dart';

/// A [StructurePlan] while somebody looks through it: who speaks can be put
/// right, line by line or for a whole role. The words cannot be changed.
class PlanDraft extends ChangeNotifier {
  PlanDraft(StructurePlan plan, this._roles)
    : _lines = [...plan.lines],
      _sure = plan.sure,
      _known = {for (final role in _roles) roleName(role.name): role.name} {
    for (final (i, line) in _lines.indexed) {
      if (line.kind == BlockKind.dialogue) {
        _lines[i] = line.copyWith(role: _asWritten(line.role ?? ''));
      }
      if (line.unclear || _speaksWithoutName(_lines[i])) _open.add(i);
    }
    _doubtful = {..._open};
    _first = _byLines();
  }

  final List<StructuredLine> _lines;
  final bool _sure;
  final List<SourceRole> _roles;

  /// The roles of the script by their [roleName].
  final Map<String, String> _known;

  /// Still to be looked at, and all that were at the beginning.
  final _open = <int>{};
  late final Set<int> _doubtful;

  bool _speaksWithoutName(StructuredLine line) =>
      line.kind == BlockKind.dialogue && _speakers(line.role).isEmpty;

  /// The name or names in [role] as the script writes them, or will once they
  /// are roles of it.
  String _asWritten(String role) => {
    for (final name in _speakers(role))
      _known[roleName(name)] ?? roleName(name),
  }.join(' & ');

  int get length => _lines.length;
  StructuredLine operator [](int i) => _lines[i];

  /// Something was put right or looked at.
  bool get isTouched => _touched;
  bool _touched = false;

  /// How many lines are worth a look.
  int get open => _open.length;
  bool isOpen(int i) => _open.contains(i);

  /// It was worth a look, and somebody has looked.
  bool isSettled(int i) => _doubtful.contains(i) && !_open.contains(i);

  /// The next line worth a look after [i], from the beginning again after the
  /// last one.
  int? openAfter(int i) {
    if (_open.isEmpty) return null;
    final sorted = _open.toList()..sort();
    return sorted.where((at) => at > i).firstOrNull ?? sorted.first;
  }

  /// The people who speak in [role], one or several together.
  List<String> _speakers(String? role) => role == null || role.trim().isEmpty
      ? const []
      : _people[role] ??= speakersNamed(role, _roles);
  final _people = <String, List<String>>{};

  /// How many lines each has, in the order in which they first speak.
  Map<String, int> get speakers {
    final found = <String, int>{};
    for (final line in _lines) {
      if (line.kind != BlockKind.dialogue) continue;
      for (final name in _speakers(line.role)) {
        found[name] = (found[name] ?? 0) + 1;
      }
    }
    return found;
  }

  /// Who speaks the line [i].
  List<String> speakersOf(int i) => _speakers(_lines[i].role);

  /// Everybody there is to choose from, one by one.
  List<String> get people =>
      {for (final name in choices) ..._speakers(name)}.toList();

  bool isNew(String name) => !_known.containsKey(roleName(name));

  /// Names that are no role of the script yet, with how often they speak.
  Map<String, int> get newRoles => {
    for (final MapEntry(:key, :value) in speakers.entries)
      if (isNew(key)) key: value,
  };

  /// Whom a line can be given to: first who speaks here, alone or together,
  /// then everybody else. The order stays while one goes through the lines.
  List<String> get choices {
    final now = {
      for (final line in _lines)
        if (line.kind == BlockKind.dialogue && !_speaksWithoutName(line))
          line.role!,
      ...speakers.keys,
    };
    return {
      for (final name in _first)
        if (_speakers(name).every((n) => now.contains(n) || !isNew(n))) name,
      ...now,
      ..._known.values,
    }.toList();
  }

  /// Who spoke at the beginning, the one with the most lines in front.
  late final List<String> _first;
  List<String> _byLines() {
    final counts = <String, int>{};
    for (final line in _lines) {
      if (line.kind == BlockKind.dialogue && !_speaksWithoutName(line)) {
        counts[line.role!] = (counts[line.role!] ?? 0) + 1;
      }
    }
    final place = {for (final (i, name) in counts.keys.indexed) name: i};
    return place.keys.toList()..sort((a, b) {
      final more = counts[b]!.compareTo(counts[a]!);
      return more != 0 ? more : place[a]!.compareTo(place[b]!);
    });
  }

  void _set(int i, StructuredLine line) {
    _lines[i] = line;
    _open.remove(i);
    _touched = true;
    notifyListeners();
  }

  /// Gives the line [i] to [role], or to several joined with ' & '.
  void speak(int i, String role) {
    final name = _asWritten(role);
    if (name.isEmpty) return;
    _set(i, _lines[i].copyWith(kind: BlockKind.dialogue, role: name));
  }

  /// Makes the line [i] a direction.
  void direct(int i) => _set(i, _lines[i].copyWith(kind: BlockKind.direction));

  /// The kind of cue the word before the line [i] says it is, if any.
  BlockKind? cueOf(int i) => switch (_lines[i].label?.kind) {
    final kind? when kind.isCue => kind,
    _ => null,
  };

  /// Makes the line [i] the cue it is by its [cueOf].
  void cue(int i) => _set(i, _lines[i].copyWith(kind: cueOf(i)));

  /// The line [i] is right as it is.
  void settle(int i) {
    if (isOpen(i)) _set(i, _lines[i]);
  }

  /// The new role [name] is one: where it speaks first there is nothing left
  /// to look at.
  void accept(String name) {
    if (_met(name)) notifyListeners();
  }

  bool _met(String name) {
    final first = _lines.indexWhere(
      (line) =>
          line.kind == BlockKind.dialogue &&
          _speakers(line.role).contains(name),
    );
    if (!_open.remove(first)) return false;
    return _touched = true;
  }

  /// Gives [into] all lines of [from]. A new role is only another name for it
  /// then, and stays the name before its lines. A role the script has is
  /// somebody else: its name is a word again, as when a line is given away.
  void rename(String from, String into) {
    final name = _asWritten(into);
    if (name.isEmpty || from == name) return;
    _met(from);
    final other = isNew(from);
    String? swapped(String? role) {
      final people = _speakers(role);
      return people.contains(from)
          ? _asWritten(
              {for (final s in people) s == from ? name : s}.join(' & '),
            )
          : null;
    }

    for (final (i, line) in _lines.indexed) {
      final role = line.kind == BlockKind.dialogue ? swapped(line.role) : null;
      final meant = other && line.label != null
          ? swapped(
              line.dropsLabel ? line.role : line.meant ?? line.label!.name,
            )
          : null;
      if (role == null && meant == null) continue;
      _lines[i] = line.copyWith(
        role: role,
        meant: meant,
        text: line.dropsLabel && !other ? null : line.text,
      );
    }
    _touched = true;
    notifyListeners();
  }

  /// As it stands now.
  StructurePlan get plan => StructurePlan(
    lines: List.unmodifiable(_lines),
    newRoles: [...newRoles.keys],
    sure: _sure && _open.isEmpty,
  );
}
