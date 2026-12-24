import '../../../../casting/domain/casting.dart' show normalizeName;
import '../../../domain/planning/characters.dart';
import '../../../domain/planning/source_memo.dart';
import '../../../domain/script_source.dart';
import '../../../domain/story/story_book.dart';

export '../../../domain/planning/characters.dart';

/// Who speaks where in the scenes that are played.
class PlayedCast {
  PlayedCast(ScriptSource source) {
    final played = source.played;
    scenes = played.scenes;
    roles = {for (final role in played.roles) role.id: role};
    _characters = {for (final c in charactersOf(played)) c.role.id: c};
    for (final (i, block) in played.blocks.indexed) {
      for (final id in block.roles) {
        _first.putIfAbsent(id, () => i);
      }
    }
  }

  late final List<SourceScene> scenes;

  /// By id. Only their names count here; the rest may have changed since.
  late final Map<String, SourceRole> roles;
  late final Map<String, Character> _characters;
  final _first = <String, int>{};

  Character? of(Figure figure) => _characters[figure.role?.id];
}

/// Counts anew only when lines, scenes or names have changed: neither a
/// letter on a sheet does that nor one in the description of a role.
class PlayedCastMemo {
  ScriptSource? _source;
  late PlayedCast _cast;

  PlayedCast of(ScriptSource source) {
    final last = _source;
    if (last == null || !_same(last, source)) _cast = PlayedCast(source);
    _source = source;
    return _cast;
  }

  static bool _same(ScriptSource a, ScriptSource b) =>
      identical(a, b) ||
      sameEntries(a.blocks, b.blocks) &&
          sameEntries(a.scenes, b.scenes) &&
          a.roles.length == b.roles.length &&
          a.roles.indexed.every((e) {
            final other = b.roles[e.$1];
            return e.$2.id == other.id && e.$2.name == other.name;
          });
}

/// How the list of characters is put in order, the roles and those without
/// one each for themselves.
enum FigureSort {
  play('Reihenfolge im Stück'),
  text('Textmenge'),
  name('Alphabet');

  const FigureSort(this.label);
  final String label;

  static const _never = 1000000000;

  /// Whoever has no line yet comes last, as in the cast list.
  List<Figure> apply(Iterable<Figure> figures, PlayedCast cast) {
    final all = figures.toList();
    final place = {for (final (i, f) in all.indexed) f.ref: i};
    final names = {
      if (this == name)
        for (final f in all) f.ref: normalizeName(f.name),
    };
    int by(Figure a, Figure b) => switch (this) {
      play => (cast._first[a.role?.id] ?? _never).compareTo(
        cast._first[b.role?.id] ?? _never,
      ),
      text => (cast.of(b)?.words ?? 0).compareTo(cast.of(a)?.words ?? 0),
      name => names[a.ref]!.compareTo(names[b.ref]!),
    };
    return all..sort((a, b) {
      final order = by(a, b);
      return order != 0 ? order : place[a.ref]!.compareTo(place[b.ref]!);
    });
  }
}
