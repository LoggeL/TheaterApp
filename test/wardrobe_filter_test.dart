import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/features/games/data/wardrobe_api.dart';
import 'package:theater_app/features/games/data/wardrobe_preferences.dart';
import 'package:theater_app/features/games/domain/wardrobe_filter.dart';

import 'wardrobe_layout_test.dart' show layoutWardrobe;

void main() {
  final w = Wardrobe.fromJson(layoutWardrobe(gage: 200));
  WardrobeSelection select(WardrobeFilter filter, {Set<String>? fresh}) =>
      WardrobeSorter().select(w, filter, fresh: fresh ?? const {});
  List<WardrobeItem> cards(WardrobeSelection s) => [
    for (final g in s.groups)
      if (!g.unique) ...g.items,
  ];

  group('filter', () {
    test('is compared by value, and cleared keeps kind and order', () {
      const filter = WardrobeFilter(play: 'Nexus 2025', rarity: 'gold');
      expect(filter, const WardrobeFilter(play: 'Nexus 2025', rarity: 'gold'));
      expect(filter.copyWith(play: null), const WardrobeFilter(rarity: 'gold'));
      expect(filter.copyWith(query: 'a').play, 'Nexus 2025');
      expect(filter.inSheet, 2);
      expect(filter.narrows, isTrue);
      final cleared = filter
          .copyWith(kind: WardrobeKind.fx, sort: WardrobeSort.alpha)
          .cleared;
      expect(cleared.narrows, isFalse);
      expect(cleared.kind, WardrobeKind.fx);
      expect(cleared.sort, WardrobeSort.alpha);
    });

    test('the quick filters show as many cards as they count', () {
      final all = select(const WardrobeFilter());
      for (final (filter, count) in [
        (const WardrobeFilter(ownership: WardrobeOwnership.owned), all.mine),
        (
          const WardrobeFilter(ownership: WardrobeOwnership.missing),
          all.missing,
        ),
        (
          const WardrobeFilter(ownership: WardrobeOwnership.buyable),
          all.buyable,
        ),
        (const WardrobeFilter(shine: WardrobeShine.shiny), all.shiny),
      ]) {
        expect(count, greaterThan(0));
        expect(cards(select(filter)), hasLength(count));
      }
      expect(all.mine + all.missing, 97);
      expect(
        cards(
          select(const WardrobeFilter(ownership: WardrobeOwnership.buyable)),
        ).every((i) => !w.owns(i) && w.buyCost(i)! <= 200),
        isTrue,
      );
    });

    test('what is new shows alone', () {
      final s = select(
        const WardrobeFilter(newOnly: true),
        fresh: {'character.f3'},
      );
      expect(cards(s).map((i) => i.id), ['character.f3']);
      expect(s.fresh, 1);
    });

    test('a missing figure is not found by its name or role', () {
      final missing = w.catalog.items.firstWhere(
        (i) => i.kind == WardrobeKind.character && !w.owns(i) && !i.isDefault,
      );
      for (final secret in [missing.name, missing.role!.role]) {
        expect(
          cards(select(WardrobeFilter(query: secret))).map((i) => i.id),
          isNot(contains(missing.id)),
        );
      }
      expect(
        cards(select(WardrobeFilter(query: missing.role!.production!))),
        contains(missing),
      );
    });

    test('a person without a role in the play is dropped', () {
      final all = select(const WardrobeFilter(play: 'Creepshow 2026'));
      final elsewhere = select(
        const WardrobeFilter(),
      ).persons.firstWhere((p) => !all.persons.contains(p));
      final s = select(
        WardrobeFilter(play: 'Creepshow 2026', person: elsewhere.$1),
      );
      expect(s.play, 'Creepshow 2026');
      expect(s.person, isNull);
      expect(cards(s), hasLength(26));
      // A play the wardrobe does not know leaves everything.
      expect(select(const WardrobeFilter(play: 'Nie gespielt')).play, isNull);
    });
  });

  group('groups', () {
    List<String> ids(WardrobeSort sort) => [
      for (final g in select(WardrobeFilter(sort: sort)).groups) g.id,
    ];

    test('by rarity the rarest first', () {
      expect(ids(WardrobeSort.rarity), [
        'unique', 'gold', 'rot', 'pink', 'technik', 'blau', 'legacy', //
        'hellblau',
      ]);
    });

    test('by play the newest first, the technicians last', () {
      expect(ids(WardrobeSort.playYear), [
        'unique',
        'play-Creepshow 2026',
        'play-Nexus 2025',
        'play-Anno 1146 2024',
        'play-Schicksalsfäden 2023',
        'play-Technik',
      ]);
      final groups = select(
        const WardrobeFilter(sort: WardrobeSort.playYear),
      ).groups;
      final creep = groups.firstWhere((g) => g.id == 'play-Creepshow 2026');
      expect(creep.play, isTrue);
      expect(creep.total, 26);
      expect(creep.items.take(creep.owned).every(w.owns), isTrue);
      expect(groups.last.complete, isTrue);
    });

    test('a group says how far it is, whatever is filtered', () {
      final gold = select(
        const WardrobeFilter(
          ownership: WardrobeOwnership.missing,
          sort: WardrobeSort.rarity,
        ),
      ).groups.firstWhere((g) => g.id == 'gold');
      expect(gold.items, hasLength(4));
      expect((gold.owned, gold.total), (2, 6));
    });

    test('by play the missing figures are counted, a filter shows them', () {
      const byPlay = WardrobeFilter(sort: WardrobeSort.playYear);
      final nexus = select(
        byPlay,
      ).groups.firstWhere((g) => g.id == 'play-Nexus 2025');
      expect(nexus.items, hasLength(nexus.owned));
      expect(nexus.items.every(w.owns), isTrue);
      expect(nexus.missing, hasLength(nexus.total - nexus.owned));
      expect(nexus.missing.any(w.owns), isFalse);
      // The rarest first.
      final ranks = [for (final i in nexus.missing) w.catalog.rarityOf(i).rank];
      expect(ranks, orderedEquals([...ranks]..sort((a, b) => b - a)));
      expect(select(byPlay).shown, 97 + 4);
      final found = select(byPlay.copyWith(play: 'Nexus 2025')).groups;
      expect(found.singleWhere((g) => g.play).items, hasLength(22));
      expect(found.singleWhere((g) => g.play).missing, isEmpty);
    });

    test('open are the newest play and what is worn or new', () {
      const byPlay = WardrobeFilter(sort: WardrobeSort.playYear);
      Set<String> open(String worn, {Set<String> fresh = const {}}) {
        final json = layoutWardrobe();
        (json['selected'] as Map)['character'] = worn;
        return WardrobeSorter()
            .select(Wardrobe.fromJson(json), byPlay, fresh: fresh)
            .open;
      }

      expect(open('character.f0'), {'play-Creepshow 2026'});
      expect(open('character.t2'), {'play-Creepshow 2026', 'play-Technik'});
      expect(open('character.f0', fresh: {'character.f27'}), {
        'play-Creepshow 2026',
        'play-Nexus 2025',
      });
      // With a filter or in another order every group is open.
      for (final filter in [
        byPlay.copyWith(ownership: WardrobeOwnership.missing),
        const WardrobeFilter(sort: WardrobeSort.rarity),
      ]) {
        final s = select(filter);
        expect(s.open, {for (final g in s.groups) g.id});
      }
    });

    test('the selection is kept until something changes', () {
      final sorter = WardrobeSorter();
      final first = sorter.select(w, const WardrobeFilter());
      expect(sorter.select(w, const WardrobeFilter()), same(first));
      expect(
        sorter.select(w, const WardrobeFilter(query: 'x')),
        isNot(same(first)),
      );
    });
  });

  group('open groups', () {
    test('what was opened or closed by hand is remembered', () async {
      SharedPreferences.setMockInitialValues({});
      final first = WardrobePreferences();
      await first.loaded;
      expect(first['gold'], isNull);
      var told = 0;
      first.addListener(() => told++);
      first
        ..setOpen('gold', false)
        ..setOpen('rot', true)
        ..setOpen('rot', true);
      expect(told, 2);
      await pumpEventQueue();
      first.dispose();
      final second = WardrobePreferences();
      await second.loaded;
      expect(
        (second['gold'], second['rot'], second['blau']),
        (false, true, null),
      );
      second.dispose();
    });

    test('without storage the page decides', () async {
      final preferences = WardrobePreferences(
        loadPreferences: () async => throw StateError('no storage'),
      );
      await preferences.loaded;
      expect(preferences['gold'], isNull);
      preferences.setOpen('gold', true);
      expect(preferences['gold'], isTrue);
      await pumpEventQueue();
      preferences.dispose();
    });
  });
}
