import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/shared/widgets/row_sheet.dart';
import 'package:theater_app/shared/widgets/spotlight_card.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;
import 'stage_blocks_test.dart' show pumpBlock;

Map<String, Object?> _event(
  String id, {
  int days = 2,
  String kind = 'rehearsal',
  Map<String, Object?> extra = const {},
}) {
  final start = DateTime(
    fixedNow.year,
    fixedNow.month,
    fixedNow.day + days,
    19,
  );
  return {
    'id': id,
    'title': 'Probe $id',
    'kind': kind,
    'startsAt': start.toUtc().toIso8601String(),
    'endsAt': start.add(const Duration(hours: 2)).toUtc().toIso8601String(),
    'place': 'Kolpingheim, Großer Saal',
    ...extra,
  };
}

Future<(TestServer, AppController)> _controller(
  WidgetTester tester,
  List<Map<String, Object?>> events, [
  Map<String, Object?> responses = const {},
]) async {
  final server = TestServer();
  server.data['events'] = events;
  server.data['attendanceByEvent'] = {...responses};
  final controller = server.controller();
  await signIn(controller);
  return (server, controller);
}

Widget _sheet(AppController controller, {String? answering}) =>
    ListenableBuilder(
      listenable: controller,
      builder: (context, _) => SingleChildScrollView(
        child: RowSheet(
          children: [
            for (final event in controller.events)
              EventRow(
                key: ValueKey(event.id),
                event: event,
                controller: controller,
                answering: event.id == answering,
              ),
          ],
        ),
      ),
    );

Finder _inRow(String id, Finder matching) =>
    find.descendant(of: find.byKey(ValueKey(id)), matching: matching);

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  final all = [
    _event('offen'),
    _event('ja', days: 3, kind: 'performance'),
    _event('nein', days: 4, kind: 'dress'),
    _event('auto', days: 6, extra: {'autoAccept': true, 'implicitYes': true}),
    _event('zu', days: 7, extra: {'locked': true}),
    _event(
      'weg',
      days: 8,
      extra: {
        'cancelledAt': '2026-09-10T10:00:00Z',
        'cancelReason': 'Saal ist belegt',
      },
    ),
    _event('fremd', days: 9, extra: {'addressedToMe': false}),
    _event('alt', days: -3),
  ];
  const responses = {'ja': 'yes', 'nein': 'no', 'alt': 'yes'};

  for (final brightness in Brightness.values) {
    for (final scale in [1.0, 1.29, 1.3, 2.0]) {
      testWidgets('event rows and answers fit 320 at ${scale}x in '
          '${brightness.name} mode', (tester) async {
        final (_, controller) = await _controller(tester, all, responses);
        await pumpBlock(
          tester,
          _sheet(controller, answering: 'offen'),
          brightness: brightness,
          scale: scale,
        );
        expect(tester.takeException(), isNull);
        for (final (selected, implicit) in [
          (null, false),
          ('yes', false),
          ('yes', true),
          ('late', false),
          ('no', false),
        ]) {
          for (final onDark in [false, true]) {
            await pumpBlock(
              tester,
              Padding(
                padding: const EdgeInsets.all(28),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: RsvpChoices(
                    selected: selected,
                    implicit: implicit,
                    onDark: onDark,
                    onYes: () {},
                    onLate: () {},
                    onNo: null,
                  ),
                ),
              ),
              brightness: brightness,
              scale: scale,
            );
            expect(
              tester.takeException(),
              isNull,
              reason: '$selected $implicit $onDark',
            );
          }
        }
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      });
    }
  }

  testWidgets('the state on the right is never told by colour alone', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final (_, controller) = await _controller(tester, all, responses);
    await pumpBlock(tester, _sheet(controller), width: 390);
    String label(String id) =>
        tester.getSemantics(find.byKey(ValueKey(id))).label;
    for (final (id, state) in [
      ('offen', 'Rückmeldung offen'),
      ('ja', 'Zugesagt'),
      ('nein', 'Abgesagt'),
      ('auto', 'Eingeplant'),
      ('zu', 'Rückmeldung geschlossen'),
      ('weg', 'Abgesagt'),
      ('fremd', 'Nicht eingeladen'),
    ]) {
      expect(label(id), contains(state), reason: id);
    }
    // Date and kind are only drawn, but told in words.
    expect(label('offen'), contains('Montag, 14. September'));
    expect(label('offen'), contains('Probe'));
    expect(label('ja'), contains('Aufführung'));
    expect(_inRow('weg', find.textContaining('Saal ist belegt')), findsOne);
    expect(_inRow('offen', find.text('Antworten')), findsOne);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('past and cancelled rows are muted without a layer', (
    tester,
  ) async {
    final (_, controller) = await _controller(tester, all, responses);
    await pumpBlock(tester, _sheet(controller), width: 390);
    final muted = StageTheme.build(
      Brightness.light,
    ).colorScheme.onSurfaceVariant;
    Text title(String id) => tester.widget(find.text('Probe $id'));
    expect(title('alt').style!.color, muted);
    expect(title('weg').style!.color, muted);
    expect(title('weg').style!.decoration, TextDecoration.lineThrough);
    expect(title('offen').style!.color, isNot(muted));
    expect(find.byType(Opacity), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('„Antworten“ is a button of its own only when it can answer', (
    tester,
  ) async {
    final (_, controller) = await _controller(tester, [_event('a')]);
    var answers = 0, opened = 0;
    Widget row({VoidCallback? onAnswer}) => RowSheet(
      children: [
        EventRow(
          event: controller.events.single,
          controller: controller,
          onTap: () => opened++,
          onAnswer: onAnswer,
        ),
      ],
    );
    await pumpBlock(tester, row(), width: 390);
    await tester.tap(find.text('Antworten'));
    expect((answers, opened), (0, 1));
    await pumpBlock(tester, row(onAnswer: () => answers++), width: 390);
    await tester.tap(find.text('Antworten'));
    expect((answers, opened), (1, 1));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('a row answers in place', (tester) async {
    final (server, controller) = await _controller(tester, [_event('a')]);
    await pumpBlock(
      tester,
      _sheet(controller, answering: 'a'),
      width: 390,
      height: 1000,
    );
    expect(find.text('Antworten'), findsNothing);
    await tester.tap(find.text('Bin dabei'));
    await tester.pumpAndSettle();
    expect(server.actionBodies.last['status'], 'yes');
    // Answered, the row shows the thumb instead of the three answers.
    expect(find.text('Bin dabei'), findsNothing);
    expect(find.byIcon(Icons.thumb_up_alt), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('the answers share one row until the text is large', (
    tester,
  ) async {
    Widget bar() => Align(
      alignment: Alignment.topCenter,
      child: RsvpChoices(onYes: () {}, onLate: () {}, onNo: () {}),
    );
    List<Rect> rects() => [
      for (final label in ['Bin dabei', 'Komme später', 'Kann nicht'])
        tester.getRect(find.widgetWithText(RsvpChoice, label)),
    ];
    // The test font is far wider than Roboto: a wide phone stands in for 390.
    await pumpBlock(tester, bar(), width: 420, scale: 1.29);
    expect(rects().map((r) => r.top).toSet(), hasLength(1));
    expect(rects().map((r) => r.height), everyElement(48));
    await pumpBlock(tester, bar(), width: 420, scale: 1.3);
    expect(rects().map((r) => r.left).toSet(), hasLength(1));
    expect(
      rects().map((r) => r.height),
      everyElement(greaterThanOrEqualTo(48)),
    );
  });

  testWidgets('answers are one exclusive group', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpBlock(
      tester,
      RsvpChoices(selected: 'late', onYes: () {}, onLate: () {}, onNo: null),
    );
    expect(
      tester.getSemantics(find.text('Komme später')),
      isSemantics(
        label: 'Komme später',
        hasCheckedState: true,
        isChecked: true,
        isInMutuallyExclusiveGroup: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    final group = tester.getSemantics(find.byType(RsvpChoices));
    expect(group.label, 'Bist du dabei?');
    expect(group.role, SemanticsRole.radioGroup);
    expect(group.childrenCount, 3);
    expect(
      tester.getSemantics(find.text('Kann nicht')),
      isSemantics(
        hasCheckedState: true,
        isChecked: false,
        isEnabled: false,
        hasEnabledState: true,
      ),
    );
    semantics.dispose();
  });

  Finder part<T extends Widget>(RsvpChoice choice) =>
      find.descendant(of: find.byWidget(choice), matching: find.byType(T));

  for (final brightness in Brightness.values) {
    testWidgets('only a given answer stands out in ${brightness.name} mode', (
      tester,
    ) async {
      final theme = StageTheme.build(brightness);
      for (final (onDark, base) in [
        (false, theme.cardTheme.color!),
        (false, theme.colorScheme.surface),
        (true, SpotlightCard.background(SpotlightTone.ink, brightness)),
        (true, SpotlightCard.background(SpotlightTone.brown, brightness)),
      ]) {
        for (final selected in [null, 'yes', 'late', 'no']) {
          await pumpBlock(
            tester,
            RsvpChoices(
              selected: selected,
              onDark: onDark,
              onYes: () {},
              onLate: () {},
              onNo: () {},
            ),
            brightness: brightness,
          );
          Color fill(RsvpChoice choice) => Color.alphaBlend(
            tester.widget<Material>(part<Material>(choice)).color!,
            base,
          );
          final choices = tester
              .widgetList<RsvpChoice>(find.byType(RsvpChoice))
              .toList();
          final open = choices.where((c) => c.status != selected);
          final reason = 'onDark:$onDark $selected';
          // The others share one look: same plane, same text, no icon.
          expect(open.map(fill).toSet(), hasLength(1), reason: reason);
          expect(
            open
                .map((c) => tester.widget<Text>(part<Text>(c)).style!.color)
                .toSet(),
            hasLength(1),
            reason: reason,
          );
          for (final choice in open) {
            expect(part<Icon>(choice), findsNothing, reason: reason);
            // Without an outline the plane alone shows the button.
            expect(
              StageTheme.contrast(fill(choice), base),
              greaterThanOrEqualTo(1.3),
              reason: reason,
            );
          }
          for (final choice in choices.where((c) => c.status == selected)) {
            expect(part<Icon>(choice), findsOneWidget, reason: reason);
            expect(
              StageTheme.contrast(fill(choice), fill(open.first)),
              greaterThanOrEqualTo(3),
              reason: reason,
            );
          }
        }
      }
    });
  }

  testWidgets('the icon of the given answer never costs the label a word', (
    tester,
  ) async {
    Future<bool> above(double width, double scale, {bool auto = false}) async {
      await pumpBlock(
        tester,
        Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: width,
            child: RsvpChoices(
              selected: 'yes',
              implicit: auto,
              onYes: () {},
              onLate: () {},
              onNo: () {},
            ),
          ),
        ),
        width: 420,
        scale: scale,
      );
      return tester
          .widget<RsvpChoice>(find.widgetWithText(RsvpChoice, 'Bin dabei'))
          .iconAbove;
    }

    expect(await above(326, 1), isFalse);
    expect(await above(326, 1.29), isFalse);
    expect(await above(326, 1, auto: true), isFalse);
    expect(await above(326, 1.2, auto: true), isTrue);
    expect(await above(264, 1), isFalse);
    expect(await above(264, 1.29), isTrue);
    // Below each other there is always room beside it.
    double top(String label) =>
        tester.getTopLeft(find.widgetWithText(RsvpChoice, label)).dy;
    expect(top('Bin dabei'), top('Kann nicht'));
    expect(await above(264, 1.29, auto: true), isFalse);
    expect(top('Bin dabei'), lessThan(top('Kann nicht')));
    expect(await above(264, 1.3), isFalse);
    expect(top('Bin dabei'), lessThan(top('Kann nicht')));
  });

  for (final brightness in Brightness.values) {
    testWidgets('answers stay legible in ${brightness.name} mode', (
      tester,
    ) async {
      final theme = StageTheme.build(brightness);
      for (final (onDark, base) in [
        (false, theme.cardTheme.color!),
        (false, theme.colorScheme.surface),
        (true, SpotlightCard.background(SpotlightTone.ink, brightness)),
      ]) {
        for (final selected in [null, 'yes', 'late', 'no']) {
          for (final enabled in [true, false]) {
            final onTap = enabled ? () {} : null;
            await pumpBlock(
              tester,
              RsvpChoices(
                selected: selected,
                onDark: onDark,
                onYes: onTap,
                onLate: onTap,
                onNo: onTap,
              ),
              brightness: brightness,
            );
            for (final choice in find.byType(RsvpChoice).evaluate()) {
              final text = tester.widget<Text>(
                find.descendant(
                  of: find.byWidget(choice.widget),
                  matching: find.byType(Text),
                ),
              );
              final material = tester.widget<Material>(
                find.descendant(
                  of: find.byWidget(choice.widget),
                  matching: find.byType(Material),
                ),
              );
              expect(
                StageTheme.contrast(
                  text.style!.color!,
                  Color.alphaBlend(material.color!, base),
                ),
                greaterThanOrEqualTo(4.5),
                reason: '${text.data} dark:$onDark $selected on:$enabled',
              );
            }
          }
        }
      }
    });
  }
}
