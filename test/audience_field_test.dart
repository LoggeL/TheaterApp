import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/shared/audience/audience_picker_screen.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer, signIn;

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  late AppController controller;
  late Recipients value;

  Future<void> pump(
    WidgetTester tester,
    Recipients initial, {
    Size size = const Size(390, 900),
    double scale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = TestServer();
    // Robin (1, Schauspiel) and Kim (4, Regie) make up the play's ensemble.
    final plays = server.data['productions'] as List;
    (plays.first as Map)['ensemble'] = [2, 4];
    controller = server.controller();
    await signIn(controller);
    value = initial;
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AudienceField(
                  controller: controller,
                  value: value,
                  pickerTitle: 'Eingeladene',
                  onChanged: (v) => setState(() => value = v),
                ),
              ],
            ),
          ),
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

  test('ids map to everyone only when there are none', () {
    expect(Recipients.fromIds(const [], const [], const []).everyone, isTrue);
    final some = Recipients.fromIds(const ['role-1'], const [], const []);
    expect((some.everyone, some.chosen), (false, true));
    // Nothing chosen is not everyone: editors must not save it.
    const none = Recipients(everyone: false);
    expect((none.everyone, none.chosen), (false, false));
  });

  testWidgets(
    'switching to a selection reaches nobody until someone is chosen',
    (tester) async {
      await pump(tester, const Recipients());
      expect(find.text('Alle (5)'), findsOneWidget);
      expect(find.textContaining('Erreicht 5 Personen'), findsOneWidget);
      expect(find.text('Hinzufügen'), findsNothing);
      await tester.tap(find.text('Auswahl'));
      await tester.pumpAndSettle();
      expect(value.chosen, isFalse);
      expect(find.text('Noch niemand ausgewählt.'), findsOneWidget);
      await finish(tester);
    },
  );

  testWidgets('plays, roles and people are chosen in one place', (
    tester,
  ) async {
    await pump(tester, const Recipients(everyone: false));
    await tester.tap(find.text('Hinzufügen'));
    await tester.pumpAndSettle();
    expect(find.text('Eingeladene'), findsOneWidget);
    await tester.tap(find.text('Technik 1'));
    await tester.pumpAndSettle();
    // Covered people stay selectable but say why they are already in.
    expect(find.text('Schon über „Technik“ dabei'), findsOneWidget);
    await tester.tap(find.text('Wenn das Licht angeht'));
    await tester.pumpAndSettle();
    expect(find.text('3 Personen'), findsOneWidget);
    expect(find.text('1 Stück · 1 Rolle'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'sam');
    await tester.pumpAndSettle();
    expect(find.text('Rollen'), findsNothing);
    await tester.tap(find.text('Sam Vorhang'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(value.roleIds, {'role-3'});
    expect(value.personIds, {5});
    expect(value.productionIds, hasLength(1));
    expect(find.textContaining('Erreicht 4 Personen'), findsOneWidget);
    // A chip takes its entry out again.
    await tester.tap(find.byTooltip('Technik entfernen'));
    await tester.pumpAndSettle();
    expect(value.roleIds, isEmpty);
    expect(find.textContaining('Erreicht 3 Personen'), findsOneWidget);
    await tester.tap(find.textContaining('Namen ansehen'));
    await tester.pumpAndSettle();
    for (final name in ['Robin Spielmann', 'Kim Kulisse', 'Sam Vorhang']) {
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(name),
        ),
        findsOneWidget,
      );
    }
    await finish(tester);
  });

  testWidgets('leaving the selection keeps the former one', (tester) async {
    await pump(tester, const Recipients(everyone: false, roleIds: {'role-1'}));
    await tester.tap(find.text('Hinzufügen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Technik 1'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byType(CloseButton).evaluate().isEmpty
          ? find.byType(BackButton)
          : find.byType(CloseButton),
    );
    await tester.pumpAndSettle();
    expect(value.roleIds, {'role-1'});
    await finish(tester);
  });

  testWidgets('a search without a hit says so', (tester) async {
    await pump(tester, const Recipients(everyone: false));
    await tester.tap(find.text('Hinzufügen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'xyz');
    await tester.pumpAndSettle();
    expect(find.text('Niemand gefunden für „xyz“'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('wide windows choose in a dialog, ticks are announced', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pump(
      tester,
      const Recipients(everyone: false, personIds: {2}),
      size: const Size(1280, 900),
    );
    await tester.tap(find.text('Hinzufügen'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.getSize(find.byType(AudiencePickerScreen)).width, 560);
    expect(
      tester.getSemantics(find.text('Robin Spielmann').last),
      isSemantics(hasCheckedState: true, isChecked: true),
    );
    expect(
      tester.getSemantics(find.text('Kim Kulisse')),
      isSemantics(hasCheckedState: true, isChecked: false),
    );
    semantics.dispose();
    await finish(tester);
  });

  testWidgets('one person is picked with a tap, suggestions first', (
    tester,
  ) async {
    await pump(tester, const Recipients());
    final picked = <TheaterMember?>[];
    final context = tester.element(find.byType(AudienceField));
    pickPerson(
      context,
      controller,
      suggested: {4},
      detail: (m) => 'Nr. ${m.id}',
    ).then(picked.add);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Kim Kulisse')).dy,
      lessThan(tester.getTopLeft(find.text('Alex Bühnenfreund')).dy),
    );
    expect(find.text('Vorschlag'), findsOneWidget);
    expect(find.text('Nr. 1'), findsOneWidget);
    await tester.tap(find.text('Kim Kulisse'));
    await tester.pumpAndSettle();
    expect(picked.single!.id, 4);
    await finish(tester);
  });

  for (final brightness in Brightness.values) {
    testWidgets('field and selection fit 320 at double text in '
        '${brightness.name} mode', (tester) async {
      await pump(
        tester,
        const Recipients(
          everyone: false,
          roleIds: {'role-1', 'role-3'},
          personIds: {2},
        ),
        size: const Size(320, 640),
        scale: 2,
        brightness: brightness,
      );
      await tester.ensureVisible(find.text('Hinzufügen'));
      await tester.tap(find.text('Hinzufügen'));
      await tester.pumpAndSettle();
      expect(find.byType(AudiencePickerScreen), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await tester.pumpAndSettle();
      await finish(tester);
    });
  }
}
