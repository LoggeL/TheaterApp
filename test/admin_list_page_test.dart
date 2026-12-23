import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer, signIn;

typedef _Item = ({String name, bool active});

List<_Item> _items(int count) => [
  for (var i = 0; i < count; i++) (name: 'Übung $i', active: i.isEven),
];

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  late AppController controller;

  Future<void> pump(
    WidgetTester tester,
    List<_Item>? items, {
    Size size = const Size(390, 800),
    double scale = 1,
    Brightness brightness = Brightness.light,
    String? error,
    VoidCallback? onRetry,
    VoidCallback? onCreate,
    String? staleNote,
    String Function(_Item)? sectionOf,
    int initialFilter = 0,
    int moreFiltersActive = 0,
    int? total,
    VoidCallback? onResetMore,
    EdgeInsets padding = EdgeInsets.zero,
    void Function(String name)? onBuilt,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    controller = TestServer().controller();
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            padding: padding,
            viewPadding: padding,
          ),
          child: child!,
        ),
        home: AdminListPage<_Item>(
          controller: controller,
          title: 'Formulare',
          items: items,
          searchText: (item) => item.name,
          searchHint: 'Name suchen',
          filters: [
            const ListFilter('Alle'),
            ListFilter('Aktiv', (item) => item.active),
            ListFilter('Archiviert', (item) => !item.active),
          ],
          sectionOf: sectionOf,
          initialFilter: initialFilter,
          moreFilters: moreFiltersActive > 0 ? () {} : null,
          moreFiltersActive: moreFiltersActive,
          onResetMore: onResetMore,
          total: total,
          createLabel: 'Neues Formular',
          onCreate: onCreate,
          emptyTitle: 'Noch keine Formulare',
          error: error,
          onRetry: onRetry,
          staleNote: staleNote,
          row: (context, item) {
            onBuilt?.call(item.name);
            return SheetRow(
              key: ValueKey(item.name),
              icon: Icons.description_outlined,
              title: item.name,
              onTap: () {},
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  testWidgets('filters show their counts, search ignores accents and case', (
    tester,
  ) async {
    await pump(tester, _items(13));
    expect(
      find.descendant(
        of: find.widgetWithText(ChoiceChip, 'Aktiv'),
        matching: find.text(' 7'),
      ),
      findsOneWidget,
    );
    expect(find.text('Zurücksetzen'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Archiviert'));
    await tester.pumpAndSettle();
    expect(find.text('6 von 13'), findsOneWidget);
    expect(find.text('Übung 0'), findsNothing);
    await tester.enterText(find.byType(TextField), 'uebung 11');
    await tester.pumpAndSettle();
    expect(find.text('1 von 13'), findsOneWidget);
    expect(find.text('Übung 11'), findsOneWidget);
    await tester.tap(find.text('Zurücksetzen'));
    await tester.pumpAndSettle();
    expect(find.text('Übung 0'), findsOneWidget);
    expect(find.textContaining(' von 13'), findsNothing);
    await finish(tester);
  });

  testWidgets('a search without a hit offers the way back', (tester) async {
    await pump(tester, _items(12));
    await tester.enterText(find.byType(TextField), 'xyz');
    await tester.pumpAndSettle();
    expect(find.text('Nichts gefunden für „xyz“'), findsOneWidget);
    expect(find.text('Noch keine Formulare'), findsNothing);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Zurücksetzen'));
    await tester.pumpAndSettle();
    expect(find.text('Übung 0'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('„Alle“ counts nothing where the page starts with less', (
    tester,
  ) async {
    await pump(tester, _items(12), initialFilter: 1);
    expect(find.textContaining(' von '), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Alle'));
    await tester.pumpAndSettle();
    expect(find.text('Übung 1'), findsOneWidget);
    expect(find.textContaining(' von '), findsNothing);
    expect(find.text('Zurücksetzen'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Archiviert'));
    await tester.pumpAndSettle();
    expect(find.text('6 von 12'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('filters of the caller count towards the whole', (tester) async {
    var reset = 0;
    await pump(
      tester,
      _items(4),
      moreFiltersActive: 1,
      total: 40,
      onResetMore: () => reset++,
    );
    expect(find.text('4 von 40'), findsOneWidget);
    // Searching goes on although only four are left.
    expect(find.byType(TextField), findsOneWidget);
    await finish(tester);
    // With nothing left the filters stay, and there is a way back.
    await pump(
      tester,
      const [],
      moreFiltersActive: 1,
      total: 40,
      onResetMore: () => reset++,
    );
    expect(find.text('Filter (1)'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNWidgets(3));
    expect(find.text('Noch keine Formulare'), findsNothing);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Zurücksetzen'));
    expect(reset, 1);
    await finish(tester);
  });

  testWidgets('the create button clears the last row above a gesture bar', (
    tester,
  ) async {
    await pump(
      tester,
      _items(30),
      onCreate: () {},
      padding: const EdgeInsets.only(bottom: 34),
    );
    await tester.scrollUntilVisible(
      find.text('Übung 29'),
      400,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.byKey(const ValueKey('Übung 29'))).dy,
      lessThan(tester.getTopLeft(find.byType(FloatingActionButton)).dy),
    );
    await finish(tester);
  });

  testWidgets('a create button as wide as the phone shows its icon only', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      _items(3),
      onCreate: () {},
      size: const Size(320, 640),
      scale: 2,
    );
    final button = find.byType(FloatingActionButton);
    expect(find.text('Neues Formular'), findsNothing);
    expect(tester.getSize(button).width, lessThan(80));
    expect(
      tester.getSemantics(button),
      isSemantics(label: 'Neues Formular', isButton: true, hasTapAction: true),
    );
    semantics.dispose();
    await finish(tester);
  });

  testWidgets('short lists need no search, empty ones no filters', (
    tester,
  ) async {
    await pump(tester, _items(9));
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(ChoiceChip), findsNWidgets(3));
    await finish(tester);
    var created = 0;
    await pump(tester, const [], onCreate: () => created++);
    expect(find.text('Noch keine Formulare'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Neues Formular'));
    expect(created, 1);
    await finish(tester);
  });

  testWidgets('loading, failed and stale lists say so', (tester) async {
    await pump(tester, null);
    expect(find.byType(LoadingRows), findsOneWidget);
    await finish(tester);
    var retries = 0;
    await pump(
      tester,
      null,
      error: 'Keine Verbindung.',
      onRetry: () => retries++,
    );
    expect(find.byType(LoadingRows), findsNothing);
    await tester.tap(find.text('Erneut versuchen'));
    expect(retries, 1);
    await finish(tester);
    // What is there stays visible.
    await pump(
      tester,
      _items(3),
      error: 'Keine Verbindung.',
      onRetry: () => retries++,
      staleNote: 'Stand von 18:42',
    );
    expect(find.text('Übung 0'), findsOneWidget);
    expect(find.text('Stand von 18:42'), findsOneWidget);
    await tester.tap(find.text('Erneut versuchen'));
    expect(retries, 2);
    await finish(tester);
  });

  testWidgets('sections head their entries and long lists build lazily', (
    tester,
  ) async {
    final built = <String>{};
    await pump(
      tester,
      _items(400),
      sectionOf: (item) =>
          int.parse(item.name.split(' ').last) < 2 ? 'Wartend' : 'Aktiv ab',
      onBuilt: built.add,
    );
    expect(find.text('Wartend'), findsOneWidget);
    expect(find.text('Aktiv ab'), findsOneWidget);
    expect(find.byType(SliverRowSheet), findsNWidgets(2));
    expect(built.length, lessThan(40));
    await finish(tester);
  });

  testWidgets('creating sits in the app bar on wide screens', (tester) async {
    await pump(tester, _items(3), onCreate: () {});
    expect(find.byType(FloatingActionButton), findsOneWidget);
    await finish(tester);
    await pump(tester, _items(3), onCreate: () {}, size: const Size(1280, 800));
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Neues Formular'),
      ),
      findsOneWidget,
    );
    await finish(tester);
  });

  for (final brightness in Brightness.values) {
    testWidgets('the list fits 320 at double text in ${brightness.name} mode', (
      tester,
    ) async {
      await pump(
        tester,
        _items(12),
        size: const Size(320, 640),
        scale: 2,
        brightness: brightness,
        onCreate: () {},
        staleNote: 'Stand von 18:42',
      );
      await tester.enterText(find.byType(TextField), 'nichts davon');
      await tester.pumpAndSettle();
      await finish(tester);
    });
  }
}
