import 'package:flutter/foundation.dart' show immutable, setEquals;

import '../data/wardrobe_api.dart';

/// What of the wardrobe shows: everything, the own items, the missing ones,
/// or what the gage buys right now.
enum WardrobeOwnership { all, owned, missing, buyable }

enum WardrobeShine { all, shiny, plain }

/// How the collection is ordered, which is also how it is grouped.
enum WardrobeSort {
  playYear('Stück & Jahr'),
  rarity('Seltenheit'),
  ownedFirst('Besessen zuerst'),
  alpha('Name A–Z');

  const WardrobeSort(this.label);
  final String label;

  static const standard = playYear;

  /// The order that holds for [kind]: only figures belong to plays.
  WardrobeSort of(WardrobeKind kind) =>
      this == playYear && kind != WardrobeKind.character ? rarity : this;
}

/// The technicians in place of a play.
const wardrobeTech = '\u0000Technik';

/// Everything that narrows and orders the collection. The same filter gives
/// the same page, so it is compared by value.
@immutable
class WardrobeFilter {
  const WardrobeFilter({
    this.kind = WardrobeKind.character,
    this.query = '',
    this.play,
    this.person,
    this.rarity,
    this.ownership = WardrobeOwnership.all,
    this.shine = WardrobeShine.all,
    this.newOnly = false,
    this.sort = WardrobeSort.standard,
  });

  final WardrobeKind kind;
  final String query;

  /// A production ("Creepshow 2026") or [wardrobeTech]; figures only.
  final String? play;

  /// Figures only.
  final int? person;

  /// The id of a rarity.
  final String? rarity;
  final WardrobeOwnership ownership;
  final WardrobeShine shine;

  /// Only what came in this session.
  final bool newOnly;
  final WardrobeSort sort;

  static const _keep = Object();

  WardrobeFilter copyWith({
    WardrobeKind? kind,
    String? query,
    Object? play = _keep,
    Object? person = _keep,
    Object? rarity = _keep,
    WardrobeOwnership? ownership,
    WardrobeShine? shine,
    bool? newOnly,
    WardrobeSort? sort,
  }) => WardrobeFilter(
    kind: kind ?? this.kind,
    query: query ?? this.query,
    play: identical(play, _keep) ? this.play : play as String?,
    person: identical(person, _keep) ? this.person : person as int?,
    rarity: identical(rarity, _keep) ? this.rarity : rarity as String?,
    ownership: ownership ?? this.ownership,
    shine: shine ?? this.shine,
    newOnly: newOnly ?? this.newOnly,
    sort: sort ?? this.sort,
  );

  /// The same kind in the same order, nothing left out.
  WardrobeFilter get cleared => WardrobeFilter(kind: kind, sort: sort);

  /// What the filter sheet has set, for the number on its button.
  int get inSheet => [
    kind == WardrobeKind.character && play != null,
    kind == WardrobeKind.character && person != null,
    rarity != null,
    shine == WardrobeShine.plain,
  ].where((set) => set).length;

  /// Something is left out.
  bool get narrows =>
      inSheet > 0 ||
      query.trim().isNotEmpty ||
      ownership != WardrobeOwnership.all ||
      shine != WardrobeShine.all ||
      newOnly;

  Object get _values =>
      (kind, query, play, person, rarity, ownership, shine, newOnly, sort);

  @override
  bool operator ==(Object other) =>
      other is WardrobeFilter && other._values == _values;

  @override
  int get hashCode => _values.hashCode;
}

/// A part of the collection under its own head.
@immutable
class WardrobeGroup {
  const WardrobeGroup({
    required this.id,
    required this.title,
    required this.items,
    this.missing = const [],
    this.rarity,
    this.unique = false,
    this.play = false,
    this.owned = 0,
    this.total = 0,
    this.note,
  });

  /// Stable over sessions: `gold`, `owned`, `play-Creepshow 2026`, `unique`.
  final String id;
  final String title;

  /// What shows, in order.
  final List<WardrobeItem> items;

  /// What is still to be found and only counted until somebody asks for it.
  final List<WardrobeItem> missing;

  /// The rarity all items share, if that is what groups them.
  final WardrobeRarity? rarity;

  /// The figures of complete collections.
  final bool unique;

  /// A play or the technicians: its cards need not name it again.
  final bool play;

  /// How much of the whole group is collected, whatever the filter leaves
  /// of it; [total] is 0 for a group that is no goal of its own.
  final int owned, total;

  /// What unlocks the group.
  final String? note;

  bool get complete => total > 0 && owned >= total;
}

/// What a [WardrobeFilter] leaves of a wardrobe, and what it offers.
@immutable
class WardrobeSelection {
  const WardrobeSelection({
    required this.groups,
    required this.mine,
    required this.missing,
    required this.fresh,
    required this.buyable,
    required this.shiny,
    required this.shown,
    required this.plays,
    required this.persons,
    required this.play,
    required this.person,
    required this.open,
  });

  final List<WardrobeGroup> groups;

  /// How many items each quick filter would show with the play, person,
  /// rarity and search as they are. Unique figures and the default outfit
  /// are no goals to count.
  final int mine, missing, fresh, buyable, shiny;

  /// Cards in all [groups].
  final int shown;

  /// The choices of the filter sheet: newest play first, the technicians
  /// last; persons by name. Each only with figures the other one leaves.
  final List<(String, String)> plays;
  final List<(int, String)> persons;

  /// The play and person that hold: one that no longer exists, or a person
  /// without a role in the play, is dropped.
  final String? play;
  final int? person;

  /// The groups that are open until somebody chooses otherwise.
  final Set<String> open;

  bool get isEmpty => groups.isEmpty;
}

/// The way to the unique figure [item]: by its id once unlocked, by its play
/// for the hidden stand-in; null for other items.
UniqueFigureProgress? uniqueProgressOf(Wardrobe wardrobe, WardrobeItem item) {
  if (!item.unique) return null;
  final plays = wardrobe.uniqueFigures?.plays ?? const [];
  return plays.where((p) => p.itemId == item.id).firstOrNull ??
      plays
          .where(
            (p) => !p.unlocked && item.id == 'unique-hidden:${p.production}',
          )
          .firstOrNull ??
      plays.where((p) => !p.unlocked && p.play == item.role?.play).firstOrNull;
}

/// A stand-in card for the unique figure of [p] while it is a secret: no
/// id, name or picture of its own (the server sends none), only its play.
WardrobeItem uniqueStandIn(WardrobeCatalog catalog, UniqueFigureProgress p) =>
    WardrobeItem(
      id: 'unique-hidden:${p.production}',
      kind: WardrobeKind.character,
      name: '???',
      rarity: catalog.uniqueRarity?.id ?? 'unique',
      rarities: [catalog.uniqueRarity?.id ?? 'unique'],
      unique: true,
      role: WardrobeRole('???', play: p.play, year: p.year),
    );

/// The cards of the unique figures (`runnerUniqueFigures`), one per play in
/// the server's order: an unlocked one as itself, the others as a hidden
/// stand-in ("???", silhouette, the play's progress). Empty without them.
List<WardrobeItem> uniqueCards(Wardrobe w) => [
  for (final p in w.uniqueFigures?.plays ?? const <UniqueFigureProgress>[])
    if (p.unlocked && p.itemId != null && w.catalog.item(p.itemId!) != null)
      w.catalog.item(p.itemId!)!
    else
      uniqueStandIn(w.catalog, p),
];

/// Whether the gage buys [i] right now.
bool isBuyable(Wardrobe w, WardrobeItem i) {
  final cost = w.buyCost(i);
  return cost != null && w.gage >= cost && w.lockHint(i) == null;
}

/// Narrows and groups a wardrobe. The answer to the last question is kept,
/// and per wardrobe the text each item is searched by: the page asks at
/// every build.
class WardrobeSorter {
  Wardrobe? _of;
  final _texts = <String, String>{};
  ({
    Wardrobe wardrobe,
    WardrobeFilter filter,
    Set<String> fresh,
    bool gage,
    bool unique,
    WardrobeSelection selection,
  })?
  _last;

  /// [fresh]: the ids that came in this session. [gage] and [unique]:
  /// whether the server has those features.
  WardrobeSelection select(
    Wardrobe w,
    WardrobeFilter filter, {
    Set<String> fresh = const {},
    bool gage = true,
    bool unique = true,
  }) {
    final last = _last;
    if (last != null &&
        identical(last.wardrobe, w) &&
        last.filter == filter &&
        last.gage == gage &&
        last.unique == unique &&
        setEquals(last.fresh, fresh)) {
      return last.selection;
    }
    if (!identical(_of, w)) {
      _of = w;
      _texts.clear();
    }
    final selection = _select(w, filter, fresh, gage, unique);
    _last = (
      wardrobe: w,
      filter: filter,
      fresh: {...fresh},
      gage: gage,
      unique: unique,
      selection: selection,
    );
    return selection;
  }

  static final _space = RegExp(r'\s+');

  /// What [item] is searched by. A missing one keeps its secret: neither
  /// its name nor its role finds it.
  String _textOf(Wardrobe w, WardrobeItem item) => _texts[item.id] ??= () {
    final owned = w.owns(item);
    final catalog = w.catalog;
    final role = owned ? (w.roleOf(item) ?? item.role) : item.role;
    final unique = uniqueProgressOf(w, item);
    return [
      if (owned || item.reward) item.name,
      if (owned && role != null) role.role,
      ?role?.play,
      if (role?.year case final year?) '$year',
      if (role?.isFunction == true) 'technik',
      if (owned) ?catalog.labelOf(item),
      if (owned)
        for (final d in item.departments) ?catalog.department(d)?.name,
      for (final r in catalog.raritiesOf(item)) r.name,
      if (item.unique) 'unique',
      if (unique != null) ...[
        unique.play,
        if (unique.allTechnicians) 'technik',
        if (unique.itemSet) ...[unique.itemNoun!.one, unique.itemNoun!.many],
        for (final p in unique.parts) p.production,
      ],
      if (owned && w.isShiny(item)) 'glanz shiny',
      item.kind.singular,
      item.kind.plural,
    ].join(' ').toLowerCase();
  }();

  WardrobeSelection _select(
    Wardrobe w,
    WardrobeFilter f,
    Set<String> fresh,
    bool gage,
    bool unique,
  ) {
    final catalog = w.catalog;
    final figures = f.kind == WardrobeKind.character;
    final worn = w.worn(f.kind)?.id;
    final defaults = <WardrobeItem>[], all = <WardrobeItem>[];
    for (final i in catalog.items) {
      if (i.kind != f.kind || i.unique) continue;
      (i.isDefault ? defaults : all).add(i);
    }

    bool inPlay(WardrobeItem i, String? play) =>
        play == null ||
        (play == wardrobeTech
            ? i.role?.isFunction == true
            : i.role?.production == play);
    String? play = figures && all.any((i) => inPlay(i, f.play)) ? f.play : null;
    int? person = figures && all.any((i) => i.personId == f.person)
        ? f.person
        : null;
    if (person != null &&
        !all.any((i) => inPlay(i, play) && i.personId == person)) {
      person = null;
    }

    final words = [
      for (final t in f.query.trim().toLowerCase().split(_space))
        if (t.isNotEmpty) t,
    ];
    bool found(WardrobeItem i) {
      if (f.rarity case final r?
          when i.rarity != r && !i.rarities.contains(r)) {
        return false;
      }
      if (words.isEmpty) return true;
      final text = _textOf(w, i);
      return words.every(text.contains);
    }

    bool quick(WardrobeItem i) =>
        switch (f.ownership) {
          WardrobeOwnership.all => true,
          WardrobeOwnership.owned => w.owns(i),
          WardrobeOwnership.missing => !w.owns(i),
          WardrobeOwnership.buyable => gage && isBuyable(w, i),
        } &&
        switch (f.shine) {
          WardrobeShine.all => true,
          WardrobeShine.shiny => w.owns(i) && w.isShiny(i),
          WardrobeShine.plain =>
            w.owns(i) && !w.isShiny(i) && !i.unique && !i.isDefault,
        } &&
        (!f.newOnly || fresh.contains(i.id));

    // The goals of the chosen play and person, whatever else is filtered:
    // the groups say how far they are.
    final goals = [
      for (final i in all)
        if (inPlay(i, play) && (person == null || i.personId == person)) i,
    ];
    final items = <WardrobeItem>[];
    var mine = 0, missing = 0, isNew = 0, buyable = 0, shiny = 0;
    for (final i in goals) {
      if (!found(i)) continue;
      if (w.counts(i)) {
        if (w.owns(i)) {
          mine++;
          if (w.isShiny(i)) shiny++;
        } else {
          missing++;
          if (gage && isBuyable(w, i)) buyable++;
        }
      }
      if (fresh.contains(i.id)) isNew++;
      if (quick(i)) items.add(i);
    }

    final groups = figures
        ? [
            if (unique && person == null)
              ?_uniques(w, play, (i) => found(i) && quick(i)),
            ..._figures(w, f, goals, items),
            // The default figure only for whoever still has it: with a
            // figure of their own (a present) it is not in the collection.
            if (!f.narrows)
              if ([
                    for (final i in defaults)
                      if (w.owns(i)) i,
                  ]
                  case final own when own.isNotEmpty)
                WardrobeGroup(
                  id: 'basic',
                  title: 'Grundausstattung',
                  items: own,
                ),
          ]
        : _others(w, f, [
            for (final i in defaults)
              if (found(i) && quick(i)) i,
            ...items,
          ]);

    return WardrobeSelection(
      groups: groups,
      mine: mine,
      missing: missing,
      fresh: isNew,
      buyable: buyable,
      shiny: shiny,
      shown: groups.fold(
        0,
        (sum, g) => sum + g.items.length + g.missing.length,
      ),
      plays: figures ? _plays(all, person) : const [],
      persons: figures ? _persons(all, (i) => inPlay(i, play)) : const [],
      play: play,
      person: person,
      open: {
        for (final (i, g) in groups.indexed)
          if (f.narrows ||
              !figures ||
              f.sort != WardrobeSort.playYear ||
              // The newest play, whose way starts here, and what is worn.
              (g.play && !groups.take(i).any((g) => g.play)) ||
              g.id == 'basic' ||
              g.items.any(
                (i) => i.id == worn || !g.unique && fresh.contains(i.id),
              ))
            g.id,
      },
    );
  }

  static List<(String, String)> _plays(List<WardrobeItem> all, int? person) {
    final years = <String, int>{};
    var technicians = false;
    for (final i in all) {
      if (person != null && i.personId != person) continue;
      if (i.role?.production case final p?) years[p] = i.role?.year ?? 0;
      if (i.role?.isFunction == true) technicians = true;
    }
    final titles = years.keys.toList()
      ..sort((a, b) => _byYear(years[a]!, a, years[b]!, b));
    return [
      for (final p in titles) (p, p),
      if (technicians) (wardrobeTech, 'Technik'),
    ];
  }

  static List<(int, String)> _persons(
    List<WardrobeItem> all,
    bool Function(WardrobeItem) inPlay,
  ) {
    final names = <int, String>{
      for (final i in all)
        if (inPlay(i)) ?i.personId: i.name,
    };
    return [for (final e in names.entries) (e.key, e.value)]
      ..sort((a, b) => a.$2.compareTo(b.$2));
  }

  /// Newest first, then by title.
  static int _byYear(int yearA, String a, int yearB, String b) {
    final year = yearB.compareTo(yearA);
    return year != 0 ? year : a.compareTo(b);
  }

  static WardrobeGroup? _uniques(
    Wardrobe w,
    String? play,
    bool Function(WardrobeItem) shown,
  ) {
    bool inPlay(WardrobeItem i) {
      if (play == null) return true;
      final p = uniqueProgressOf(w, i);
      if (play == wardrobeTech) return p?.allTechnicians == true;
      return p?.matchesProduction(play) == true || i.role?.production == play;
    }

    final cards = uniqueCards(w).where(inPlay).toList();
    final items = cards.where(shown).toList();
    if (items.isEmpty) return null;
    return WardrobeGroup(
      id: 'unique',
      title:
          '${w.catalog.uniqueRarity?.name ?? 'Unique'} · vollständige Sammlungen',
      unique: true,
      items: items,
      owned: cards.where(w.owns).length,
      total: cards.length,
    );
  }

  static List<WardrobeGroup> _figures(
    Wardrobe w,
    WardrobeFilter f,
    List<WardrobeItem> goals,
    List<WardrobeItem> items,
  ) {
    if (items.isEmpty) return const [];
    final catalog = w.catalog;
    int owned(WardrobeItem a, WardrobeItem b) =>
        w.owns(a) == w.owns(b) ? 0 : (w.owns(a) ? -1 : 1);
    int rank(WardrobeItem a, WardrobeItem b) =>
        catalog.rarityOf(b).rank - catalog.rarityOf(a).rank;
    // Larger roles first; missing ones that are alike by id, not by name.
    int weight(WardrobeItem a, WardrobeItem b) {
      final weight = (b.importance ?? 0).compareTo(a.importance ?? 0);
      return weight != 0
          ? weight
          : w.owns(a)
          ? nameInRole(a.name, a.role).compareTo(nameInRole(b.name, b.role))
          : a.id.compareTo(b.id);
    }

    /// Sorts by the first of [orders] that tells two items apart.
    List<WardrobeItem> sorted(
      List<WardrobeItem> items,
      List<Comparator<WardrobeItem>> orders,
    ) => items
      ..sort((a, b) {
        for (final order in orders) {
          final result = order(a, b);
          if (result != 0) return result;
        }
        return 0;
      });

    /// Splits [items] by [key]; counts what of the [goals] belongs there.
    Map<String, (List<WardrobeItem>, int, int)> split(
      String Function(WardrobeItem) key,
    ) {
      final parts = <String, List<WardrobeItem>>{};
      for (final i in items) {
        (parts[key(i)] ??= []).add(i);
      }
      final have = <String, int>{}, total = <String, int>{};
      for (final i in goals) {
        if (!w.counts(i)) continue;
        final k = key(i);
        total[k] = (total[k] ?? 0) + 1;
        if (w.owns(i)) have[k] = (have[k] ?? 0) + 1;
      }
      return {
        for (final e in parts.entries)
          e.key: (e.value, have[e.key] ?? 0, total[e.key] ?? 0),
      };
    }

    switch (f.sort) {
      case WardrobeSort.rarity:
        final parts = split((i) => i.rarity);
        return [
          for (final r in catalog.rarities.reversed)
            if (parts[r.id] case (final items, final have, final total))
              WardrobeGroup(
                id: r.id,
                title: r.name,
                rarity: r,
                items: sorted(items, [owned, weight]),
                owned: have,
                total: total,
                note: w.lockedRarities.contains(r.id)
                    ? [
                        if (w.lockProgress(r) case (final have, final need))
                          '$have/$need',
                        r.hint ?? 'gesperrt',
                      ].join(' · ')
                    : null,
              ),
        ];
      case WardrobeSort.ownedFirst:
        final parts = split((i) => w.owns(i) ? 'owned' : 'missing');
        return [
          for (final (id, title) in const [
            ('owned', 'Besessen'),
            ('missing', 'Noch fehlend'),
          ])
            if (parts[id] case (final items, _, _))
              WardrobeGroup(
                id: id,
                title: title,
                items: sorted(items, [rank, weight]),
              ),
        ];
      case WardrobeSort.playYear:
        final years = <String, int>{};
        String playOf(WardrobeItem i) {
          final (title, year) = switch (i.role) {
            WardrobeRole(:final production?, :final year) => (
              production,
              year ?? 0,
            ),
            WardrobeRole(isFunction: true) => ('Technik', -1),
            _ => ('Sonstige', -2),
          };
          years[title] = year;
          return title;
        }

        final parts = split(playOf);
        final titles = parts.keys.toList()
          ..sort((a, b) => _byYear(years[a]!, a, years[b]!, b));
        return [
          for (final title in titles)
            if (parts[title] case (final items, final have, final total))
              WardrobeGroup(
                id: 'play-$title',
                title: title,
                play: true,
                items: sorted(
                  [
                    for (final i in items)
                      if (f.narrows || w.owns(i)) i,
                  ],
                  [owned, rank, weight],
                ),
                // A filter shows what it finds.
                missing: f.narrows
                    ? const []
                    : sorted(
                        [
                          for (final i in items)
                            if (!w.owns(i)) i,
                        ],
                        [rank, weight],
                      ),
                owned: have,
                total: total,
              ),
        ];
      case WardrobeSort.alpha:
        final names = {
          for (final i in items)
            if (w.owns(i)) i.id: nameInRole(i.name, i.role).toLowerCase(),
        };
        // A missing figure sorts by what its card says, never by its name.
        String play(WardrobeItem i) => i.role?.production ?? 'Technik';
        return [
          WardrobeGroup(
            id: 'alpha',
            title: 'Figuren A–Z',
            items: [...items]
              ..sort((a, b) {
                final own = owned(a, b);
                if (own != 0) return own;
                if (w.owns(a)) return names[a.id]!.compareTo(names[b.id]!);
                final plays = play(a).compareTo(play(b));
                if (plays != 0) return plays;
                final r = rank(a, b);
                return r != 0 ? r : a.id.compareTo(b.id);
              }),
          ),
        ];
    }
  }

  /// Backdrops, obstacles and effects: one group without a head.
  static List<WardrobeGroup> _others(
    Wardrobe w,
    WardrobeFilter f,
    List<WardrobeItem> items,
  ) {
    if (items.isEmpty) return const [];
    final catalog = w.catalog;
    int rank(WardrobeItem a, WardrobeItem b) {
      final rank = catalog.rarityOf(b).rank - catalog.rarityOf(a).rank;
      return rank != 0 ? rank : a.name.compareTo(b.name);
    }

    items.sort((a, b) {
      final owned = w.owns(a) == w.owns(b) ? 0 : (w.owns(a) ? -1 : 1);
      if (f.sort == WardrobeSort.alpha) {
        if (owned != 0) return owned;
        return w.owns(a)
            ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
            // What is missing never shows its place in the alphabet.
            : catalog.rarityOf(b).rank != catalog.rarityOf(a).rank
            ? rank(a, b)
            : a.id.compareTo(b.id);
      }
      if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
      if (f.sort == WardrobeSort.ownedFirst && owned != 0) return owned;
      return rank(a, b);
    });
    return [WardrobeGroup(id: f.kind.name, title: f.kind.plural, items: items)];
  }
}
