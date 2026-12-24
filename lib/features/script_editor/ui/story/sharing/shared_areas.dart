import '../../../domain/story/story_access.dart';

/// [areas] with everything they need to be shared at all.
Set<StoryArea> withNeeds(Set<StoryArea> areas, {required bool writes}) {
  final all = {...areas};
  var open = [...areas];
  while (open.isNotEmpty) {
    open = [
      for (final area in open)
        for (final needed in area.needs(writes: writes))
          if (all.add(needed)) needed,
    ];
  }
  return all;
}

/// [areas] without [area] and without what is nothing without it.
Set<StoryArea> withoutArea(
  Set<StoryArea> areas,
  StoryArea area, {
  required bool writes,
}) {
  var rest = {...areas}..remove(area);
  while (true) {
    final kept = {
      for (final a in rest)
        if (rest.containsAll(a.needs(writes: writes))) a,
    };
    if (kept.length == rest.length) return rest;
    rest = kept;
  }
}
