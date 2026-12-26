import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/free/plan_draft.dart';
import 'package:theater_app/features/script_editor/ui/free/structure_preview.dart';

import 'free_structure_fixture.dart';
import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_ui_memory.dart' show lakeSource;
import 'story_fixture.dart';

/// What a free scene is to become, before anything changes.
void main() {
  setUpAll(loadStoryFonts);

  final desktop = TargetPlatformVariant.only(TargetPlatform.linux);
  final phone = TargetPlatformVariant.only(TargetPlatform.android);
  const wide = Size(1440, 900), small = Size(390, 844);
  late MemoryEditor editor;
  StructureChoice? choice;
  late bool closed;

  Future<void> open(
    WidgetTester tester, {
    String text = kitchenText,
    StructurePlan? plan,
    String? note,
    Size size = wide,
    double scale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    setDevice(tester, size, textScale: scale);
    editor = freeEditor(text: text);
    addTearDown(editor.dispose);
    closed = false;
    choice = null;
    late BuildContext page;
    await tester.pumpWidget(
      stageApp(
        Builder(
          builder: (context) {
            page = context;
            return const Scaffold();
          },
        ),
        brightness: brightness,
      ),
    );
    showStructurePreview(
      page,
      editor,
      's2',
      text: text,
      plan: plan ?? kitchenPlan,
      note: note,
    ).then((value) {
      choice = value;
      closed = true;
    });
    await tester.pumpAndSettle();
  }

  Finder line(int i) => find.byKey(ValueKey('structure-line-$i'));
  Finder key(String key) => find.byKey(ValueKey('structure-$key'));
  Finder inLine(int i, String text) =>
      find.descendant(of: line(i), matching: find.text(text));
  List<StructuredLine> taken() => (choice! as StructureTaken).plan.lines;
  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    int times = 1,
  }) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
  }

  testWidgets(
    'shows who speaks, what was unclear and that no word changed',
    (tester) async {
      await open(tester);
      expect(find.text('Szene 2 · Kaffee'), findsOneWidget);
      expect(find.text('Alle 109 Wörter sind unverändert.'), findsOneWidget);
      expect(inLine(0, 'Regie'), findsOneWidget);
      expect(inLine(1, 'CLARA'), findsOneWidget);
      expect(inLine(1, 'Wer hat die ganze Milch getrunken?'), findsOneWidget);
      expect(find.text('2 unklare Zeilen ansehen'), findsOneWidget);
      for (final i in [2, 6]) {
        expect(
          find.descendant(
            of: line(i),
            matching: find.byIcon(Icons.help_outline_rounded),
          ),
          findsOneWidget,
        );
      }
      expect(find.text('Neue Rollen'), findsOneWidget);
      expect(key('role-TANTE LOTTE'), findsOneWidget);
      expect(key('role-BENNI'), findsOneWidget);
      // Not one letter can be written here.
      expect(find.byType(EditableText), findsNothing);

      await tester.tap(key('take'));
      await tester.pumpAndSettle();
      expect(
        [for (final line in taken()) line.text],
        [for (final line in kitchenPlan.lines) line.text],
      );
    },
    variant: desktop,
  );

  for (final (name, size, variant) in [
    ('wide', wide, desktop),
    ('phone', small, phone),
  ]) {
    testWidgets('$name: two taps give a line to somebody else', (tester) async {
      await open(tester, size: size);
      await tester.tap(line(2));
      await tester.pumpAndSettle();
      await tester.tap(find.text('BENNO').last);
      await tester.pumpAndSettle();
      expect(inLine(2, 'BENNO'), findsOneWidget);
      expect(find.text('Eine unklare Zeile ansehen'), findsOneWidget);

      // The other way round: nobody says that.
      await tester.tap(line(3));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Regie').last);
      await tester.pumpAndSettle();
      expect(inLine(3, 'Regie'), findsOneWidget);

      await tester.tap(key('take'));
      await tester.pumpAndSettle();
      expect(taken()[2].kind, BlockKind.dialogue);
      expect(taken()[2].role, 'BENNO');
      expect(taken()[3].kind, BlockKind.direction);
    }, variant: variant);
  }

  for (final (name, size, variant) in [
    ('wide', wide, desktop),
    ('phone', small, phone),
  ]) {
    testWidgets('$name: a cue is one, and can be a direction', (tester) async {
      const text = 'Clara wartet.\n\nLICHT: Es wird hell.\n\nCLARA: Endlich.';
      await open(
        tester,
        text: text,
        plan: planLocally(text, lakeSource()),
        size: size,
      );
      expect(inLine(1, 'Licht'), findsOneWidget);
      expect(inLine(1, 'Es wird hell.'), findsOneWidget);
      expect(await pageProblems(tester, targets: false), isEmpty);

      Future<void> make(int i, String kind) async {
        await tester.tap(line(i));
        await tester.pumpAndSettle();
        await tester.tap(find.text(kind).last);
        await tester.pumpAndSettle();
      }

      await make(1, 'Regie');
      expect(inLine(1, 'Regie'), findsOneWidget);
      expect(inLine(1, 'LICHT: Es wird hell.'), findsOneWidget);
      await make(1, 'Licht');
      expect(inLine(1, 'Es wird hell.'), findsOneWidget);

      // Only where it says so.
      await tester.tap(line(2));
      await tester.pumpAndSettle();
      expect(find.text('Regie'), findsNWidgets(2));
      expect(find.text('Licht'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      if (name == 'phone') {
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
      }

      await tester.tap(key('take'));
      await tester.pumpAndSettle();
      expect(taken()[1].kind, BlockKind.lighting);
      expect(taken()[1].text, 'Es wird hell.');
    }, variant: variant);
  }

  testWidgets('an unclear line can be right as it is', (tester) async {
    await open(tester, size: small);
    await tester.tap(line(2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stimmt so'));
    await tester.pumpAndSettle();
    expect(find.text('Eine unklare Zeile ansehen'), findsOneWidget);
    expect(inLine(2, 'Regie'), findsOneWidget);
    // Nothing to confirm where nothing was unclear.
    await tester.tap(line(1));
    await tester.pumpAndSettle();
    expect(find.text('Stimmt so'), findsNothing);
  }, variant: phone);

  testWidgets('a new role can be one there is, in all its lines', (
    tester,
  ) async {
    await open(tester, size: small);
    await tester.tap(key('role-BENNI'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Das ist BENNO'));
    await tester.pumpAndSettle();
    expect(key('role-BENNI'), findsNothing);
    expect(find.text('Neue Rolle'), findsOneWidget);
    // Where it spoke first is clear with that.
    expect(find.text('Eine unklare Zeile ansehen'), findsOneWidget);
    await tester.tap(key('take'));
    await tester.pumpAndSettle();
    final plan = (choice! as StructureTaken).plan;
    expect(plan.newRoles, ['TANTE LOTTE']);
    expect(plan.lines[6].role, 'BENNO');
    expect(plan.lines[8].role, 'BENNO');
  }, variant: phone);

  testWidgets('a line can go to a role nobody has named yet', (tester) async {
    await open(tester);
    await tester.tap(line(2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Andere oder mehrere …'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'nachbarin');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(inLine(2, 'NACHBARIN'), findsOneWidget);
    expect(key('role-NACHBARIN'), findsOneWidget);
  }, variant: desktop);

  for (final (name, size, variant) in [
    ('wide', wide, desktop),
    ('phone', small, phone),
  ]) {
    testWidgets('$name: several who speak together stay together', (
      tester,
    ) async {
      const text = 'Clara & Tom: Kapitän!\n\nANNA: Wo?\n\nBENNO: Hier.';
      await open(
        tester,
        size: size,
        text: text,
        plan: StructurePlan(
          lines: [
            says('Clara & Tom', 'Kapitän!'),
            says('ANNA', 'Wo?'),
            says('BENNO', 'Hier.'),
          ],
        ),
      );
      expect(inLine(0, 'CLARA & TOM'), findsOneWidget);
      // Only one of them is new.
      expect(key('role-TOM'), findsOneWidget);
      expect(key('role-CLARA & TOM'), findsNothing);

      // Given to somebody else it can be given back.
      await tester.tap(line(0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ANNA').last);
      await tester.pumpAndSettle();
      await tester.tap(line(0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Andere oder mehrere …'));
      await tester.pumpAndSettle();
      for (final name in ['CLARA', 'BENNO']) {
        await tester.tap(find.widgetWithText(CheckboxListTile, name));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Übernehmen').last);
      await tester.pumpAndSettle();
      expect(inLine(0, 'ANNA & CLARA & BENNO'), findsOneWidget);
      await tester.tap(key('take'));
      await tester.pumpAndSettle();
      expect(taken()[0].role, 'ANNA & CLARA & BENNO');
      // Tom does not speak any more: his name is a word of the text again.
      expect(taken()[0].text, 'Clara & Tom: Kapitän!');
    }, variant: variant);
  }

  testWidgets('only with the keys', (tester) async {
    await open(tester);
    // The digits stand in the menu: 0 is a direction, 1 the one with the
    // most lines.
    await press(tester, LogicalKeyboardKey.arrowDown, times: 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1, character: '1');
    await tester.pumpAndSettle();
    expect(inLine(2, 'CLARA'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0, character: '0');
    await tester.pumpAndSettle();
    expect(inLine(3, 'Regie'), findsOneWidget);

    // Or with the menu, which leaves the keys where they were.
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Andere oder mehrere …'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    expect(inLine(3, 'CLARA'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.space);
    await press(tester, LogicalKeyboardKey.escape);
    expect(closed, isFalse, reason: 'only the menu closes');
    expect(find.text('Andere oder mehrere …'), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(taken()[2].role, 'CLARA');
    expect(taken()[3].role, 'CLARA');
  }, variant: desktop);

  testWidgets('Tab leads from the lines to the buttons', (tester) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.tab, times: 3);
    await press(tester, LogicalKeyboardKey.enter);
    expect(choice, isA<StructureTaken>());
  }, variant: desktop);

  for (final (name, size, variant) in [
    ('wide', wide, desktop),
    ('phone', small, phone),
  ]) {
    testWidgets('$name: jumps through 80 lines to what was unclear', (
      tester,
    ) async {
      final scene = longScene(80, unclear: {41, 77});
      await open(tester, text: scene.text, plan: scene.plan, size: size);
      expect(line(41), findsNothing, reason: 'too far away to be laid out');
      for (final i in [41, 77]) {
        await tester.tap(key('open'));
        await tester.pumpAndSettle();
        expect(line(i).hitTestable(), findsOneWidget);
        await tester.tap(line(i));
        await tester.pumpAndSettle();
        await tester.tap(find.text('BENNO').last);
        await tester.pumpAndSettle();
        expect(inLine(i, 'BENNO'), findsOneWidget);
      }
      expect(key('open'), findsNothing);
      expect(find.text('80 Zeilen, 3 Rollen'), findsOneWidget);
    }, variant: variant);
  }

  testWidgets('the keys reach the last of 80 lines and the first again', (
    tester,
  ) async {
    final scene = longScene(80);
    await open(tester, text: scene.text, plan: scene.plan);
    await press(tester, LogicalKeyboardKey.end);
    expect(line(79).hitTestable(), findsOneWidget);
    await press(tester, LogicalKeyboardKey.home);
    expect(line(0).hitTestable(), findsOneWidget);
    await press(tester, LogicalKeyboardKey.pageDown, times: 4);
    expect(line(32).hitTestable(), findsOneWidget);
  }, variant: desktop);

  testWidgets('what lost a word cannot be taken over', (tester) async {
    await open(
      tester,
      plan: StructurePlan(
        lines: [
          ...kitchenPlan.lines.take(12),
          says('ANNA', 'Ich bin zu Besuch.'),
        ],
      ),
    );
    expect(key('words'), findsNothing);
    expect(key('words-lost'), findsOneWidget);
    expect(key('take'), findsNothing);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(closed, isFalse);
    await tester.tap(key('again'));
    await tester.pumpAndSettle();
    expect(choice, isA<StructureAgain>());
  }, variant: desktop);

  testWidgets('counts the words of the lines as they are now', (tester) async {
    const text = 'BENNO: Wer da?\n\nEmmi – komm her!';
    StructuredLine passage(String said) => StructuredLine(
      kind: BlockKind.direction,
      text: 'Emmi – komm her!',
      label: (
        kind: BlockKind.dialogue,
        name: 'EMMI',
        said: said,
        written: 'Emmi – komm her!',
      ),
    );
    Future<void> give(String name) async {
      await tester.tap(line(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text(name).last);
      await tester.pumpAndSettle();
    }

    await open(
      tester,
      text: text,
      plan: StructurePlan(
        lines: [says('BENNO', 'Wer da?'), passage('komm her!')],
      ),
    );
    await give('ANNA');
    expect(inLine(1, 'Emmi – komm her!'), findsOneWidget);
    expect(find.text('Alle 6 Wörter sind unverändert.'), findsOneWidget);
    await tester.tap(key('take'));
    await tester.pumpAndSettle();
    expect((taken()[1].role, taken()[1].text), ('ANNA', 'Emmi – komm her!'));

    // Should a word ever get lost on the way, it is said right then.
    await open(
      tester,
      text: text,
      plan: StructurePlan(
        lines: [says('BENNO', 'Wer da?'), passage('komm!'), says('EMMI', '')],
      ),
    );
    expect(key('words-lost'), findsNothing);
    await give('EMMI');
    expect(key('words'), findsNothing);
    expect(key('words-lost'), findsOneWidget);
    expect(key('take'), findsNothing);
    await give('Regie');
    expect(key('words'), findsOneWidget);
    expect(key('words-lost'), findsNothing);
    expect(key('take'), findsOneWidget);
  }, variant: desktop);

  testWidgets('a text that changed meanwhile is not taken over', (
    tester,
  ) async {
    await open(tester);
    editor.updateScene('s2', draft: '$kitchenText\n\nANNA: Oder doch nicht.');
    await tester.pumpAndSettle();
    expect(key('outdated'), findsOneWidget);
    expect(key('words'), findsNothing);
    expect(key('take'), findsNothing);
    await tester.tap(key('again'));
    await tester.pumpAndSettle();
    expect(choice, isA<StructureAgain>());
  }, variant: desktop);

  testWidgets('closing asks once something was put right', (tester) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1, character: '1');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Schließen'));
    await tester.pumpAndSettle();
    expect(closed, isFalse);
    expect(find.byType(AlertDialog), findsOneWidget);
  }, variant: desktop);

  testWidgets('one can go on writing freely', (tester) async {
    await open(tester);
    await tester.tap(find.text('Weiter frei schreiben'));
    await tester.pumpAndSettle();
    expect(choice, isA<StructureLeft>());
    expect(editor.draft('s2').value, kitchenText);
  }, variant: desktop);

  for (final brightness in Brightness.values) {
    for (final (name, size, scale) in [
      ('phone', small, 1.0),
      ('large text', const Size(320, 700), 2.0),
      ('wide', wide, 1.0),
    ]) {
      testWidgets('$name, ${brightness.name}: readable and named', (
        tester,
      ) async {
        await open(
          tester,
          size: size,
          scale: scale,
          brightness: brightness,
          note: 'Was nicht eindeutig war, steht als Regie da.',
        );
        // Lines cut off below the header or above the buttons look small.
        expect(await pageProblems(tester, targets: false), isEmpty);
        expect(brokenWords(tester), isEmpty);
        expect(tester.takeException(), isNull);
      }, variant: phone);
    }
  }

  testWidgets('a screen reader hears who speaks and what is unclear', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    expect(
      tester.getSemantics(
        find.bySemanticsLabel('BENNI: Ich habe nichts gesagt.'),
      ),
      isSemantics(
        label: 'BENNI: Ich habe nichts gesagt.',
        value: 'Unklar',
        hint: 'Rolle oder Art ändern',
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  }, variant: desktop);

  group('The draft', () {
    PlanDraft draft([StructurePlan? plan]) {
      final draft = PlanDraft(plan ?? kitchenPlan, lakeSource().roles);
      addTearDown(draft.dispose);
      return draft;
    }

    test('offers first who speaks, in an order that stays', () {
      final plan = draft();
      expect(plan.choices, ['CLARA', 'TANTE LOTTE', 'BENNI', 'ANNA', 'BENNO']);
      plan
        ..speak(0, 'BENNO')
        ..speak(2, 'BENNO')
        ..speak(5, 'BENNO');
      expect(plan.choices, ['CLARA', 'TANTE LOTTE', 'BENNI', 'ANNA', 'BENNO']);
      plan.rename('BENNI', 'BENNO');
      expect(plan.choices, ['CLARA', 'TANTE LOTTE', 'ANNA', 'BENNO']);
    });

    test('writes a role as the script does', () {
      final plan = draft()..speak(0, ' benno ');
      expect(plan[0].role, 'BENNO');
      expect(plan.newRoles.keys, ['TANTE LOTTE', 'BENNI']);
    });

    test('two together can have their line back', () {
      final plan = draft(
        StructurePlan(
          lines: [says('Clara & Benno', 'Ja.'), says('ANNA', 'Nein.')],
        ),
      );
      expect(plan[0].role, 'CLARA & BENNO');
      plan.speak(0, 'ANNA');
      expect(plan.choices, contains('CLARA & BENNO'));
      expect(plan.people, ['CLARA', 'BENNO', 'ANNA']);
      plan.speak(0, 'CLARA & BENNO');
      expect(plan.speakersOf(0), ['CLARA', 'BENNO']);
    });

    test('knows two who speak together', () {
      final plan = draft(
        StructurePlan(lines: [says('BENNI & ANNA', 'Er heißt Kapitän!')]),
      );
      expect(plan.newRoles, {'BENNI': 1});
      plan.rename('BENNI', 'BENNO');
      expect(plan[0].role, 'BENNO & ANNA');
      plan.rename('BENNO', 'ANNA');
      expect(plan[0].role, 'ANNA');
    });

    test('keeps every word, whatever is put right', () {
      final source = lakeSource();
      final read = planLocally(kitchenText, source);
      final plan = PlanDraft(read, source.roles);
      addTearDown(plan.dispose);
      for (var i = 0; i < plan.length; i++) {
        plan.direct(i);
        expect(sameWords(kitchenText, plan.plan), isTrue, reason: '$i');
        plan.speak(i, 'BENNO');
        expect(sameWords(kitchenText, plan.plan), isTrue, reason: '$i');
      }
      plan.rename('BENNO', 'Kapitän');
      expect(sameWords(kitchenText, plan.plan), isTrue);
    });

    test('a speech without anybody is worth a look', () {
      final plan = draft(
        const StructurePlan(
          lines: [StructuredLine(kind: BlockKind.dialogue, text: 'Wer da?')],
        ),
      );
      expect(plan.open, 1);
      plan.speak(0, 'ANNA');
      expect(plan.open, 0);
      expect(plan.isSettled(0), isTrue);
      expect(plan.plan.lines.single.role, 'ANNA');
    });
  });
}
