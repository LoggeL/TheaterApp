import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/games/ui/wardrobe/flat_box.dart';

Future<void> _wait(WidgetTester tester) async {
  await tester.pump();
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Narrows the collection in its filter sheet: chooses [play] and [person]
/// by their entry in the lists, taps the chips with the keys [chips], and
/// closes it again.
Future<void> filterWardrobe(
  WidgetTester tester, {
  String? play,
  String? person,
  List<String> chips = const [],
}) async {
  await openWardrobeFilters(tester);
  for (final (list, entry) in [
    ('wardrobe-filter-play', play),
    ('wardrobe-filter-person', person),
  ]) {
    if (entry == null) continue;
    await tester.tap(find.byKey(ValueKey(list)));
    await _wait(tester);
    await tester.tap(find.text(entry).last);
    await _wait(tester);
  }
  for (final key in chips) {
    await tester.ensureVisible(find.byKey(ValueKey(key)));
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pump();
  }
  await closeWardrobeFilters(tester);
}

Future<void> openWardrobeFilters(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('wardrobe-filter')));
  await _wait(tester);
}

Future<void> closeWardrobeFilters(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('wardrobe-filter-done')));
  await _wait(tester);
}

/// Taps the quick filter [key], swiping its line there first.
Future<void> quickFilter(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pump();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pump();
}

WardrobeChip wardrobeChip(WidgetTester tester, String key) =>
    tester.widget<WardrobeChip>(find.byKey(ValueKey(key), skipOffstage: false));

/// Scrolls the tab with the numbers down to [target].
Future<void> scrollProgressTo(WidgetTester tester, Finder target) =>
    tester.scrollUntilVisible(
      target,
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const PageStorageKey('wardrobe-stats')),
            matching: find.byType(Scrollable),
          )
          .first,
    );

/// Groups the figures by rarity: every group is open, and the missing
/// figures show as cards.
Future<void> groupByRarity(WidgetTester tester) =>
    filterWardrobe(tester, chips: ['wardrobe-sort-rarity']);

/// Opens or closes the group [id], or with `missing-play-…` what it lacks.
Future<void> toggleGroup(WidgetTester tester, String id) async {
  final head = find.byKey(
    ValueKey(id.startsWith('missing-') ? 'wardrobe-$id' : 'wardrobe-group-$id'),
  );
  await tester.ensureVisible(head);
  await tester.pump();
  await tester.tap(head);
  await tester.pump();
}
