import '../script_source.dart';

/// Keeps what was made of a script until something in it changes. Entries
/// that nobody touched stay the same objects, so comparing them costs next to
/// nothing, however long the script is.
class SourceMemo<T> {
  SourceMemo(this._make, {this.notes = false, this.cards = false});
  final T Function(ScriptSource source) _make;

  /// Whether the notes in the margin matter as well.
  final bool notes;

  /// Whether the cards of the story matter as well.
  final bool cards;

  ScriptSource? _source;
  late T _value;

  T of(ScriptSource source) {
    final last = _source;
    if (last == null || !_same(last, source)) _value = _make(source);
    _source = source;
    return _value;
  }

  bool _same(ScriptSource a, ScriptSource b) =>
      identical(a, b) ||
      sameEntries(a.blocks, b.blocks) &&
          sameEntries(a.scenes, b.scenes) &&
          sameEntries(a.roles, b.roles) &&
          (!notes || sameEntries(a.notes, b.notes)) &&
          (!cards || sameEntries(a.cards, b.cards));
}

/// Whether both lists hold the very same objects.
bool sameEntries(List<Object> a, List<Object> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!identical(a[i], b[i])) return false;
  }
  return true;
}
