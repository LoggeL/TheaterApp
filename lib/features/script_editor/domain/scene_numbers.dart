import 'script_model.dart';
import 'script_ops.dart';

final _number = RegExp(r'^\s*(\d{1,9})(?:[.,](\d{1,6}))?');
final _plain = RegExp(r'^\s*\d*\s*$');

/// The value of a scene number ('10', '10.5', '3a') and its decimals; null
/// for one without a number ('Prolog').
({double value, int digits})? _parse(String number) {
  final match = _number.firstMatch(number);
  if (match == null) return null;
  final decimals = (match[2] ?? '').replaceFirst(RegExp(r'0+$'), '');
  return (
    value: double.parse(decimals.isEmpty ? match[1]! : '${match[1]}.$decimals'),
    digits: decimals.length,
  );
}

/// The number of a scene put at [index] of a script whose scenes keep their
/// [numbers]: between 10 and 11 it is 10.5, after 10.5 it is 10.6, between
/// 10.5 and 10.6 it is 10.55, after the last one simply the next.
String sceneNumberAt(List<String> numbers, int index) {
  ({double value, int digits})? lower, upper;
  for (var i = index - 1; i >= 0 && lower == null; i--) {
    lower = _parse(numbers[i]);
  }
  final from = lower ?? (value: 0.0, digits: 0);
  for (var i = index; i < numbers.length && upper == null; i++) {
    final next = _parse(numbers[i]);
    if (next != null && next.value > from.value) upper = next;
  }
  final taken = {for (final n in numbers) n.trim().replaceAll(',', '.')};
  final to = upper?.value ?? double.infinity;
  for (var whole = from.value.floor() + 1; whole < to; whole++) {
    if (!taken.contains('$whole')) return '$whole';
  }
  const tiny = 1e-7;
  for (var digits = 1, scale = 10; digits <= 7; digits++, scale *= 10) {
    final first = (from.value * scale + tiny).floor() + 1,
        last = (to * scale - tiny).ceil() - 1;
    if (first > last) continue;
    // Goes on counting after 10.5, and leaves room on both sides of a new
    // half: 10.5 between 10 and 11.
    final start = from.digits == digits ? first : (first + last + 1) ~/ 2;
    for (final n in [
      for (var i = start; i <= last; i++) i,
      for (var i = start - 1; i >= first; i--) i,
    ]) {
      final number = _format(n, digits);
      if (!taken.contains(number)) return number;
    }
  }
  return '${from.value.floor() + 1}';
}

String _format(int scaled, int digits) {
  final text = '$scaled'.padLeft(digits + 1, '0');
  final split = text.length - digits;
  final decimals = text.substring(split).replaceFirst(RegExp(r'0+$'), '');
  return decimals.isEmpty
      ? text.substring(0, split)
      : '${text.substring(0, split)}.$decimals';
}

/// What numbers the scenes of a draft through again. Numbers somebody gave
/// by hand ('Prolog', '10.5') stay, the others count past them.
List<ScriptOp> draftNumbers(ScriptModel model) {
  final scenes = [for (final id in model.playedScenes) model.scene(id)!];
  final counted = [
    for (final s in scenes)
      if (_plain.hasMatch(s.number)) s,
  ];
  final wrong = [
    for (final (i, s) in counted.indexed)
      if (s.number != '${i + 1}')
        UpdateOp(
          EntryType.scene,
          s.id,
          set: {'number': '${i + 1}'},
          was: {'number': s.number},
        ),
  ];
  return wrong.isEmpty || counted.length < scenes.length
      ? wrong
      : const [SceneRenumber()];
}
