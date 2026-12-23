import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/ids.dart';
import 'package:theater_app/shared/layout/breakpoints.dart';
import 'package:theater_app/shared/layout/content_width.dart';
import 'package:theater_app/shared/widgets.dart';

/// Pumps [child] at the width of the smallest phone.
Future<void> pumpBlock(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
  double scale = 1,
  double width = 320,
  double height = 3000,
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(brightness),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  final blocks = <Widget>[
    StageHeader(
      'Hallo, Maximiliane.',
      actions: [
        IconButton(onPressed: () {}, icon: const Icon(Icons.calendar_month)),
        IconButton(onPressed: () {}, icon: const Icon(Icons.add)),
        IconButton(onPressed: () {}, icon: const Icon(Icons.more_vert)),
      ],
    ),
    const StageSubtitle('Mittwoch, 23. Dezember'),
    const PageHeader('Drehbücher.', eyebrow: 'Bühne', subtitle: 'Alle Stücke'),
    SectionHead('Demnächst', count: 9, action: 'Alle Termine', onAction: () {}),
    FilterChips<int>(
      options: const [
        FilterOption(0, 'Kommend'),
        FilterOption(1, 'Offen', count: 9),
        FilterOption(2, 'Abstimmungen', count: 2),
        FilterOption(3, 'Vergangen'),
      ],
      selected: 1,
      onSelected: (_) {},
    ),
    NoticeBar(
      'Fotos fürs Programmheft: Zeit wählen',
      icon: Icons.edit_calendar_outlined,
      onTap: () {},
    ),
    NoticeBar(
      'Dieser Termin ist abgesagt.',
      detail: 'Saal ist belegt',
      tone: NoticeTone.error,
      actionLabel: 'Mehr erfahren',
      onAction: () {},
    ),
    const NoticeBar('Stand von 18:42', tone: NoticeTone.neutral),
    SpotlightCard(
      eyebrow: 'Morgen, 19:00–21:00',
      title: 'Szenenprobe · Der erste Auftritt',
      subtitle: 'Probe · Kolpingheim, Großer Saal',
      subtitleIcon: Icons.theater_comedy_outlined,
      onTap: () {},
      ticket: true,
      footer: SpotlightLink(
        'Drehbuch · Szenen 1, 3, 4',
        icon: Icons.menu_book_outlined,
        onTap: () {},
      ),
      child: const Text('Inhalt'),
    ),
    RowSheet(
      children: [
        SheetRow(
          icon: Icons.group_outlined,
          title: 'Unser Donaudampfschifffahrtsensemble',
          subtitle: '29 aktive Mitglieder',
          onTap: () {},
        ),
        SheetRow(
          icon: Icons.info_outline,
          title: 'Über die App',
          subtitle: 'Version, Neuigkeiten, Datenschutz',
          trailing: const StatePill('Neuigkeiten'),
          stackTrailing: true,
          onTap: () {},
        ),
        SheetRow(title: 'Ausgewählt', selected: true, onTap: () {}),
      ],
    ),
    TileGroup(
      title: 'Für mich',
      tiles: [
        GroupTile(
          icon: Icons.beach_access_outlined,
          title: 'Abwesenheiten',
          subtitle: 'Nächste: 01.02.–08.02.',
          onTap: () {},
        ),
      ],
    ),
    const EmptyRow('Alles erledigt. Vorhang auf.', icon: Icons.check),
    EmptyState(
      icon: Icons.mail_outline,
      title: 'Keine Post.',
      message: 'Neue Mitteilungen erscheinen hier.',
      action: FilledButton(onPressed: () {}, child: const Text('Schreiben')),
    ),
    const LoadingRows(count: 3),
    LoadError(message: 'Keine Verbindung.', onRetry: () {}),
    BottomActionBar(
      message: 'Noch fehlt: Titel',
      detail: 'Antippen springt zum Feld',
      icon: Icons.error_outline,
      onMessageTap: () {},
      action: FilledButton(
        onPressed: () {},
        child: const Text('Für diese Probe speichern'),
      ),
    ),
    BottomActionBar(
      secondary: OutlinedButton(onPressed: () {}, child: const Text('Zurück')),
      action: FilledButton(onPressed: () {}, child: const Text('Weiter')),
    ),
  ];

  for (final brightness in Brightness.values) {
    for (final scale in [1.0, 1.29, 1.3, 2.0]) {
      testWidgets(
        'every block fits 320 at ${scale}x in ${brightness.name} mode',
        (tester) async {
          // One at a time, so that a failure names its block.
          for (final block in blocks) {
            await pumpBlock(
              tester,
              ListView(padding: const EdgeInsets.all(16), children: [block]),
              brightness: brightness,
              scale: scale,
            );
            expect(
              tester.takeException(),
              isNull,
              reason: '${block.runtimeType}',
            );
          }
        },
      );
    }
  }

  testWidgets('the header is 52 high and takes the shell\'s logo and actions', (
    tester,
  ) async {
    await pumpBlock(
      tester,
      StageHeaderScope(
        logo: const SizedBox.square(key: ValueKey('logo'), dimension: 30),
        actions: [
          IconButton(
            tooltip: 'Admin',
            onPressed: () {},
            icon: const Icon(Icons.admin_panel_settings_outlined),
          ),
        ],
        child: const Column(children: [StageHeader('Termine.')]),
      ),
      width: 390,
    );
    // It stays in place and takes this from every list.
    expect(tester.getSize(find.byType(StageHeader)).height, 52);
    expect(find.byKey(const ValueKey('logo')), findsOneWidget);
    expect(tester.getSize(find.byTooltip('Admin')), const Size(44, 44));
    // The full stop is coloured, the text stays one title.
    final title = tester.widget<Text>(find.text('Termine.'));
    final dot = (title.textSpan! as TextSpan).children!.single as TextSpan;
    expect(dot.text, '.');
    expect(
      dot.style!.color,
      StageTheme.build(Brightness.light).colorScheme.primary,
    );
  });

  testWidgets('without a logo the title starts at the edge of the page', (
    tester,
  ) async {
    await pumpBlock(
      tester,
      const StageHeaderScope(
        showLogo: false,
        child: Column(children: [StageHeader('Termine.')]),
      ),
      width: 390,
    );
    expect(find.byType(BrandLogo), findsNothing);
    // As high as the logo on the rail beside it.
    expect(tester.getSize(find.byType(StageHeader)).height, 60);
    expect(
      tester.getTopLeft(find.text('Termine.')).dx,
      tester.getTopLeft(find.byType(StageHeader)).dx,
    );
  });

  testWidgets('headings are announced as such, rows as buttons', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var opened = 0, answered = 0;
    await pumpBlock(
      tester,
      Column(
        children: [
          const SectionHead('Zu erledigen', count: 9),
          RowSheet(
            children: [
              SheetRow(
                icon: Icons.mail_outline,
                title: 'Mitteilungen',
                subtitle: '2 neue',
                onTap: () => opened++,
                trailing: TextButton(
                  onPressed: () => answered++,
                  child: const Text('Antworten'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    expect(
      tester.getSemantics(find.text('Zu erledigen 9')),
      isSemantics(label: 'Zu erledigen 9', isHeader: true),
    );
    final row = tester.getSemantics(find.text('Mitteilungen'));
    expect(row, isSemantics(isButton: true, hasTapAction: true));
    expect(row.label, contains('2 neue'));
    // The button in the row stays one of its own.
    expect(row.label, isNot(contains('Antworten')));
    await tester.tap(find.text('Antworten'));
    expect((opened, answered), (0, 1));
    await tester.tap(find.text('Mitteilungen'));
    expect((opened, answered), (1, 1));
    semantics.dispose();
  });

  testWidgets('sheets are neither clipped nor layered, the long one is lazy', (
    tester,
  ) async {
    Set<Type> layers() {
      final types = <Type>{};
      void visit(Layer? layer) {
        if (layer == null) return;
        types.add(layer.runtimeType);
        if (layer is ContainerLayer) visit(layer.firstChild);
        visit(layer.nextSibling);
      }

      visit(tester.binding.renderViews.first.debugLayer);
      return types;
    }

    // What the app frame itself brings along.
    await pumpBlock(tester, const SizedBox.expand(), height: 640);
    final frame = layers();
    final built = <int>{};
    await pumpBlock(
      tester,
      CustomScrollView(
        slivers: [
          SliverRowSheet.builder(
            padding: const EdgeInsets.all(16),
            itemCount: 500,
            itemBuilder: (context, i) {
              built.add(i);
              return SheetRow(
                key: ValueKey('row-$i'),
                icon: Icons.person_outline,
                title: 'Person $i',
                onTap: () {},
              );
            },
          ),
        ],
      ),
      height: 640,
    );
    expect(built.length, lessThan(30));
    expect(find.byType(Opacity), findsNothing);
    expect(
      layers().difference(frame).intersection(<Type>{
        OpacityLayer,
        ClipRRectLayer,
        ClipPathLayer,
      }),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a row keeps its state when the order of a long list changes', (
    tester,
  ) async {
    var order = ['a', 'b', 'c'];
    late StateSetter update;
    await pumpBlock(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          update = setState;
          return CustomScrollView(
            slivers: [
              SliverRowSheet.builder(
                itemCount: order.length,
                indexOfKey: (key) {
                  final i = order.indexOf((key as ValueKey<String>).value);
                  return i < 0 ? null : i;
                },
                itemBuilder: (context, i) =>
                    _Counter(key: ValueKey(order[i]), name: order[i]),
              ),
            ],
          );
        },
      ),
    );
    await tester.tap(find.text('a 0'));
    await tester.pump();
    update(() => order = ['c', 'b', 'a']);
    await tester.pump();
    expect(find.text('a 1'), findsOneWidget);
    expect(find.text('c 0'), findsOneWidget);
  });

  testWidgets('waiting costs no frames', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpBlock(tester, const LoadingRows());
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.bySemanticsLabel('Wird geladen'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the bar puts its button below the state for large text', (
    tester,
  ) async {
    Widget bar() => BottomActionBar(
      message: 'Keine Änderungen',
      action: FilledButton(onPressed: () {}, child: const Text('Speichern')),
    );
    await pumpBlock(tester, bar(), width: 390);
    final button = find.byType(FilledButton);
    expect(
      tester.getCenter(find.text('Keine Änderungen')).dy,
      closeTo(tester.getCenter(button).dy, 1),
    );
    await pumpBlock(tester, bar(), width: 390, scale: 1.3);
    expect(
      tester.getBottomLeft(find.text('Keine Änderungen')).dy,
      lessThan(tester.getTopLeft(button).dy),
    );
  });

  testWidgets('one button fills the bar of a phone, not that of a window', (
    tester,
  ) async {
    Widget bar() => BottomActionBar(
      action: FilledButton(onPressed: () {}, child: const Text('Speichern')),
    );
    final button = find.byType(FilledButton);
    await pumpBlock(tester, bar(), width: 430);
    expect(tester.getTopLeft(button).dx, StageSpace.pageForWidth(430));
    expect(tester.getTopRight(button).dx, 430 - StageSpace.pageForWidth(430));
    await pumpBlock(tester, bar(), width: 1280);
    expect(tester.getSize(button).width, 320);
    // In line with the right edge of the page's column.
    expect(
      tester.getTopRight(button).dx,
      (1280 + Breakpoints.readableWidth) / 2,
    );
  });

  testWidgets('a page is as wide and as centred as its bar, rail or not', (
    tester,
  ) async {
    const rail = 221.0;
    for (final (width, inset) in [
      (390.0, 0.0),
      (1000.0, 0.0),
      (1280.0, rail),
    ]) {
      await pumpBlock(
        tester,
        Row(
          children: [
            SizedBox(width: inset),
            Expanded(
              child: RailInset(
                width: inset,
                child: Column(
                  children: [
                    Builder(
                      builder: (context) => Padding(
                        padding: pagePadding(context),
                        child: const SizedBox(
                          key: ValueKey('column'),
                          width: double.infinity,
                          height: 40,
                        ),
                      ),
                    ),
                    BottomActionBar(
                      message: 'Keine Änderungen',
                      action: FilledButton(
                        onPressed: () {},
                        child: const Text('Speichern'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        width: width,
      );
      final column = tester.getRect(find.byKey(const ValueKey('column')));
      expect(
        column.right,
        tester.getTopRight(find.byType(FilledButton)).dx,
        reason: '$width',
      );
      expect(
        column.left,
        tester.getTopLeft(find.text('Keine Änderungen')).dx,
        reason: '$width',
      );
      if (width > 800) expect(column.width, Breakpoints.readableWidth);
    }
  });

  for (final brightness in Brightness.values) {
    test('block colours reach WCAG AA in ${brightness.name} mode', () {
      void check(Color fg, Color bg, String what, [double minimum = 4.5]) =>
          expect(
            StageTheme.contrast(fg, bg),
            greaterThanOrEqualTo(minimum),
            reason: what,
          );
      final scheme = StageTheme.build(brightness).colorScheme;
      check(
        StageTheme.onSelectedTint(brightness),
        StageTheme.selectedTint(brightness),
        'Antworten',
      );
      final page = scheme.surface;
      for (final tone in NoticeTone.values) {
        final (:fill, :foreground) = NoticeBar.colors(tone, brightness);
        check(foreground, Color.alphaBlend(fill, page), '$tone');
      }
      for (final tone in SpotlightTone.values) {
        final background = SpotlightCard.background(tone, brightness);
        check(Colors.white, background, '$tone title');
        check(SpotlightCard.muted, background, '$tone line');
        check(StageTheme.onInkAccent, background, '$tone eyebrow');
      }
      check(Colors.white, StageTheme.orangeDeep, 'performance date');
      check(Colors.white, StageTheme.violetTone.light, 'dress rehearsal date');
      final card = StageTheme.build(brightness).cardTheme.color!;
      check(scheme.onSurfaceVariant, card, 'second line');
      check(
        scheme.onSurfaceVariant,
        StageTheme.selectedTint(brightness),
        'second line of the selected row',
      );
    });
  }

  test('formats are shared and German', () {
    final date = DateTime(2026, 12, 24, 9, 5);
    expect(Fmt.weekdayDate.format(date), 'Donnerstag, 24. Dezember');
    expect(Fmt.weekdayDateYear.format(date), 'Donnerstag, 24. Dezember 2026');
    expect(Fmt.dayMonthTime.format(date), '24. Dezember · 09:05');
    expect(Fmt.numericDateTime.format(date), '24.12.2026, 09:05');
    expect(Fmt.time(date), '09:05');
    expect(Fmt.weekday(date), 'Do');
    expect(Fmt.count(1, 'Person', 'Personen'), '1 Person');
    expect(Fmt.count(1234, 'Person', 'Personen'), '1.234 Personen');
    expect(identical(Fmt.weekdayDate, Fmt.weekdayDate), isTrue);
  });

  test('random hex has two digits per byte and differs', () {
    expect(randomHex(), matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(randomHex(4), hasLength(8));
    expect(randomHex(), isNot(randomHex()));
  });
}

class _Counter extends StatefulWidget {
  const _Counter({super.key, required this.name});
  final String name;
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _taps = 0;
  @override
  Widget build(BuildContext context) => SheetRow(
    title: '${widget.name} $_taps',
    onTap: () => setState(() => _taps++),
  );
}
