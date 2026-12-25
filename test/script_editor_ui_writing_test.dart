import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/scene_order.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/ui/desk/line_menu.dart';
import 'package:theater_app/features/script_editor/ui/desk/writing_desk.dart';
import 'package:theater_app/features/script_editor/ui/line_look.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_list.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';

import 'probentag_fixture.dart' show loadRoboto, setDevice;
import 'script_editor_planning_fixture.dart' show readPlay;
import 'script_editor_ui_keyboard.dart';
import 'script_editor_ui_memory.dart';

void main() {
  setUpAll(loadRoboto);

  late MemoryEditor editor;
  late WritingDesk desk;
  late ManuscriptListController list;
  late Typist typist;

  Future<void> open(
    WidgetTester tester, {
    ScriptSource? source,
    Size size = const Size(1100, 800),
    bool touch = false,
    bool draft = true,
  }) async {
    setDevice(tester, size);
    typist = Typist(tester);
    editor = MemoryEditor(source ?? lakeSource(), isDraft: draft);
    desk = WritingDesk(editor, touch: touch);
    list = ManuscriptListController();
    addTearDown(() {
      desk.dispose();
      list.dispose();
      editor.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: Scaffold(
          body: ManuscriptView(
            desk: desk,
            list: list,
            title: 'Am See',
            summary: () => '',
            summaryChanged: editor.structure,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    bool shift = false,
    bool alt = false,
    bool control = false,
  }) => typist.press(key, shift: shift, alt: alt, control: control);

  Future<void> type(WidgetTester tester, String text, {bool pump = true}) =>
      typist.type(text, frames: pump);

  String line(String id) {
    final block = desk.block(id)!;
    final who = block.kind == BlockKind.dialogue
        ? desk.speakers(block)
        : block.kind.name;
    return '$who: ${block.text}';
  }

  List<String> scene(String id) => [for (final b in desk.linesOf(id)) line(b)];

  testWidgets(
    'a click puts the caret where it lands, typing changes the line',
    (tester) async {
      await open(tester);
      await tester.tapAt(
        tester.getTopLeft(find.text('Einer noch.', findRichText: true)) +
            const Offset(1, 8),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(desk.place, const WritingPlace('b3'));
      expect(desk.text.extent, 0);
      await type(tester, 'Nur ');
      expect(line('b3'), 'ANNA: Nur Einer noch.');
      expect(tester.testTextInput.isVisible, isTrue);
    },
  );

  testWidgets('Enter goes on with the one who spoke before', (tester) async {
    await open(tester);
    desk.write(const WritingPlace('b6'));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter);
    expect(line(desk.lineId!), 'ANNA: ');
    await type(tester, 'Gleich.');
    await press(tester, LogicalKeyboardKey.enter);
    await type(tester, 'Jetzt.');
    expect(scene('s1').sublist(5), [
      'BENNO: Komm rein, der Kaffee wird kalt.',
      'ANNA: Gleich.',
      'BENNO: Jetzt.',
    ]);
  });

  testWidgets('fast typing loses nothing between two lines', (tester) async {
    await open(tester);
    desk.write(const WritingPlace('b6'));
    await tester.pump();
    // No frame in between.
    await type(tester, ' Ja.', pump: false);
    await typist.press(LogicalKeyboardKey.enter, frame: false);
    await type(tester, 'Schnell', pump: false);
    await typist.press(LogicalKeyboardKey.enter, frame: false);
    await type(tester, 'getippt.', pump: false);
    expect(scene('s1').sublist(5), [
      'BENNO: Komm rein, der Kaffee wird kalt. Ja.',
      'ANNA: Schnell',
      'BENNO: getippt.',
    ]);
    expect(desk.field.hasFocus, isTrue);
  });

  testWidgets('Enter in the middle splits, backspace joins again', (
    tester,
  ) async {
    await open(tester);
    desk.write(const WritingPlace('b4'), offset: 8);
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter);
    expect(scene('s1').sublist(3, 5), [
      'BENNO: Das hast',
      'BENNO: du vor zehn Steinen auch gesagt.',
    ]);
    expect(desk.text.extent, 0);
    await press(tester, LogicalKeyboardKey.backspace);
    expect(line('b4'), 'BENNO: Das hast du vor zehn Steinen auch gesagt.');
    expect(desk.place, const WritingPlace('b4'));
    expect(desk.text.extent, 9);
  });

  testWidgets('Enter twice in an empty line: a direction, then the end', (
    tester,
  ) async {
    await open(tester);
    desk.write(const WritingPlace('b6'));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter);
    final added = desk.lineId!;
    await press(tester, LogicalKeyboardKey.enter);
    expect(desk.block(added)!.kind, BlockKind.direction);
    expect(desk.lineId, added);
    await press(tester, LogicalKeyboardKey.enter);
    expect(desk.block(added), isNull);
    expect(desk.place, isNull);
    expect(desk.linesOf('s1'), hasLength(6));
  });

  testWidgets('Tab changes the kind, escape is the way out', (tester) async {
    await open(tester);
    desk.write(const WritingPlace('b3'));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.tab);
    expect(line('b3'), 'direction: Einer noch.');
    await press(tester, LogicalKeyboardKey.tab);
    expect(line('b3'), 'lighting: Einer noch.');
    await press(tester, LogicalKeyboardKey.tab, shift: true);
    await press(tester, LogicalKeyboardKey.tab, shift: true);
    expect(line('b3'), 'ANNA: Einer noch.');
    expect(desk.field.hasFocus, isTrue);
    await press(tester, LogicalKeyboardKey.escape);
    expect(desk.place, isNull);
    expect(desk.chosen, {'b3'});
    // From here Tab leaves the page as on any other.
    expect(
      desk.page.onKeyEvent!(
        desk.page,
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.tab,
          logicalKey: LogicalKeyboardKey.tab,
          timeStamp: Duration.zero,
        ),
      ),
      KeyEventResult.ignored,
    );
    await press(tester, LogicalKeyboardKey.enter);
    expect(desk.place, const WritingPlace('b3'));
  });

  testWidgets('a slash opens the kinds and is text if none follows', (
    tester,
  ) async {
    await open(tester);
    desk.write(const WritingPlace('b6'));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter);
    final id = desk.lineId!;
    await type(tester, '/');
    expect(find.text('Licht'), findsWidgets);
    expect((desk.menu.value! as KindMenu).items, hasLength(8));
    expect(desk.block(id)!.text, '');
    await type(tester, 'to');
    expect(find.text('Technik'), findsNothing);
    await press(tester, LogicalKeyboardKey.enter);
    expect(line(id), 'audio: ');
    await type(tester, 'Regen');
    expect(line(id), 'audio: Regen');

    await press(tester, LogicalKeyboardKey.enter);
    final next = desk.lineId!;
    await type(tester, '/xy');
    expect(desk.menu.value, isNull);
    expect(desk.block(next)!.text, '/xy');

    await press(tester, LogicalKeyboardKey.enter);
    final last = desk.lineId!;
    await type(tester, '/requisiten');
    await press(tester, LogicalKeyboardKey.enter);
    expect(line(last), 'props: ');
  });

  testWidgets('a slash and the arrows', (tester) async {
    await open(tester);
    desk.write(const WritingPlace('b3'), offset: 0);
    await tester.pump();
    await type(tester, '/');
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.enter);
    expect(line('b3'), 'lighting: Einer noch.');
  });

  testWidgets('a bracket begins a direction, its end is swallowed', (
    tester,
  ) async {
    await open(tester);
    desk.write(const WritingPlace('b6'));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter);
    final id = desk.lineId!;
    await type(tester, '(Er geht (langsam) ab.)');
    expect(line(id), 'direction: Er geht (langsam) ab.');
  });

  testWidgets('how something is said stays with the one who says it', (
    tester,
  ) async {
    await open(tester);
    desk.write(const WritingPlace('b6'));
    await tester.pump();
    Future<String> next(String typed, {bool pump = true}) async {
      await press(tester, LogicalKeyboardKey.enter);
      final id = desk.lineId!;
      await type(tester, typed, pump: pump);
      return line(id);
    }

    // Whoever names the speaker means text, whatever comes first.
    expect(
      await next('CLARA: (leise) Nicht hinsehen.'),
      'CLARA: (leise) Nicht hinsehen.',
    );
    expect(await next('CLARA (laut): Doch!'), 'CLARA: (laut) Doch!');
    expect(
      await next('CLARA (laut):Doch!', pump: false),
      'CLARA: (laut) Doch!',
    );
    // Only proposed: what follows the bracket tells.
    final proposed = await next('(leise) Nicht hinsehen.');
    expect(proposed, isNot(startsWith('CLARA')));
    expect(proposed, endsWith(': (leise) Nicht hinsehen.'));
    expect(proposed, isNot(startsWith('direction')));
    expect(await next('(geht)ab'), endsWith(': (geht)ab'));
    expect(await next('(Er geht ab.)'), 'direction: Er geht ab.');
    // Chosen with a click it is not a proposal any more.
    await press(tester, LogicalKeyboardKey.enter);
    desk.setSpeaker(desk.roles.first);
    await type(tester, '(leise)');
    expect(line(desk.lineId!), 'ANNA: (leise)');
  });

  testWidgets('a bracket that was meant as one comes back', (tester) async {
    await open(tester);
    desk.write(const WritingPlace('b6'));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter);
    final id = desk.lineId!, proposed = line(id);
    await type(tester, '(');
    expect(line(id), 'direction: ');
    await press(tester, LogicalKeyboardKey.backspace);
    expect(line(id), '$proposed(');
    await type(tester, 'leise) Ja.');
    expect(line(id), '$proposed(leise) Ja.');

    await press(tester, LogicalKeyboardKey.enter);
    final second = desk.lineId!, before = line(second);
    await type(tester, '(');
    expect(line(second), 'direction: ');
    await press(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(line(second), '$before(');
  });

  testWidgets('a planned scene without a title does not go without a word', (
    tester,
  ) async {
    await open(tester);
    final said = <(String, bool)>[];
    desk.onNotice = (message, {undoable = false}) =>
        said.add((message, undoable));
    final first = desk.scenes.first.id;
    for (final planned in [false, true]) {
      final id = editor.addScene((act: null, after: first));
      if (planned) editor.writeSceneSheet(id, {'goal': 'Er will heim'});
      await tester.pump();
      desk.write(WritingPlace(id, LinePart.title));
      await tester.pump();
      await press(tester, LogicalKeyboardKey.backspace);
      expect(desk.scenes.map((scene) => scene.id), isNot(contains(id)));
      expect(said, planned ? [('Szene 2 gelöscht', true)] : isEmpty);
      if (!planned) continue;
      desk.undo();
      expect(desk.scenes.map((scene) => scene.id), contains(id));
      expect(editor.story.sheetOf(id)!['goal'], 'Er will heim');
    }
  });

  testWidgets('beside the line a sentence is no name', (tester) async {
    await open(tester, source: readPlay('# 1 | Anfang | | | \n'));
    final scene = desk.scenes.single.id;
    desk.addLine(scene);
    await tester.pump();
    expect(desk.place!.part, LinePart.role);
    expect(find.textContaining('Wer spricht?'), findsOneWidget);

    // Enter takes it as a direction and goes on in the next line.
    await type(tester, 'Klaus steht am Fenster.');
    final offered = (desk.menu.value! as RoleMenu).items;
    expect(offered.first.direction, isTrue);
    await press(tester, LogicalKeyboardKey.enter);
    expect(desk.place!.part, LinePart.role);

    // Tab, the way out and a click elsewhere lose nothing either.
    await type(tester, 'Es wird langsam dunkel.');
    await press(tester, LogicalKeyboardKey.tab);
    await press(tester, LogicalKeyboardKey.enter);
    await type(tester, 'Irgendwo bellt ein Hund.');
    await press(tester, LogicalKeyboardKey.escape);
    await press(tester, LogicalKeyboardKey.enter);
    await type(tester, 'Dann ist wieder alles still.');
    desk.write(WritingPlace(desk.linesOf(scene).first));
    await tester.pump();
    expect(
      [for (final id in desk.linesOf(scene)) desk.block(id)!.text],
      [
        'Klaus steht am Fenster.',
        'Es wird langsam dunkel.',
        'Irgendwo bellt ein Hund.',
        'Dann ist wieder alles still.',
      ],
    );
    expect(desk.roles, isEmpty);
  });

  testWidgets('with one role so far the next name comes first', (tester) async {
    await open(tester, source: readPlay('# 1 | Anfang | | | \n'));
    final scene = desk.scenes.single.id;
    List<String> lines() => [for (final id in desk.linesOf(scene)) line(id)];
    desk.addLine(scene);
    await tester.pump();
    Future<void> enter([String? typed]) async {
      if (typed != null) await type(tester, typed);
      await press(tester, LogicalKeyboardKey.enter);
    }

    // As one types it down: a name, what they say, the next name.
    await enter('Marta');
    await enter('Ist da noch jemand?');
    expect(desk.place!.part, LinePart.role);
    // Enter alone is the same one again.
    await enter();
    await enter('Hallo?');
    await enter('Wirt');
    await enter('Nur ich.');
    // From two on they take turns, and the text is next.
    expect(desk.place!.part, LinePart.text);
    await type(tester, 'Und der Kaffee?');
    expect(lines(), [
      'MARTA: Ist da noch jemand?',
      'MARTA: Hallo?',
      'WIRT: Nur ich.',
      'MARTA: Und der Kaffee?',
    ]);
  });

  testWidgets('names stay names, even odd ones', (tester) async {
    await open(tester, source: readPlay('# 1 | Anfang | | | \n'));
    for (final (typed, name) in [
      ('Klaus', 'KLAUS'),
      ('Dr. Pfeiffer', 'DR. PFEIFFER'),
      ('Der alte Mann', 'DER ALTE MANN'),
      ('Prof. Dr. Klein', 'PROF. DR. KLEIN'),
      ('Kind 2', 'KIND 2'),
    ]) {
      desk.addLine(desk.scenes.single.id);
      final id = desk.lineId!;
      desk.writeSpeaker(id);
      await tester.pump();
      await type(tester, typed);
      await press(tester, LogicalKeyboardKey.enter);
      await type(tester, 'Ja.');
      expect(line(id), '$name: Ja.');
    }
  });

  testWidgets('a slash and a bracket work beside the line as well', (
    tester,
  ) async {
    await open(tester, source: readPlay('# 1 | Anfang | | | \n'));
    final scene = desk.scenes.single.id;
    desk.addLine(scene);
    await tester.pump();
    final first = desk.lineId!;
    await type(tester, '/');
    expect(desk.menu.value, isA<KindMenu>());
    await type(tester, 'li');
    await press(tester, LogicalKeyboardKey.enter);
    await type(tester, 'Morgensonne');
    expect(line(first), 'lighting: Morgensonne');
    await press(tester, LogicalKeyboardKey.enter);
    expect(desk.place!.part, LinePart.role);
    final second = desk.lineId!;
    await type(tester, '(Ein Hahn kräht.)');
    expect(line(second), 'direction: Ein Hahn kräht.');
    expect(desk.roles, isEmpty);
    await press(tester, LogicalKeyboardKey.enter);
    final third = desk.lineId!;
    await type(tester, 'KLAUS (gähnt)');
    await press(tester, LogicalKeyboardKey.enter);
    await type(tester, 'Schon?');
    expect(line(third), 'KLAUS: (gähnt) Schon?');
  });

  testWidgets('whoever speaks in an empty title begins the scene', (
    tester,
  ) async {
    await open(tester, source: readPlay('# 1 | | | | \n# 2 | | | | \n'));
    final [first, second] = [for (final s in desk.scenes) s.id];
    desk.write(WritingPlace(first, LinePart.title));
    await tester.pump();
    await type(tester, 'ANNA: Kalt.');
    expect(desk.scene(first)!.title, '');
    expect(scene(first), ['ANNA: Kalt.']);
    // These head a scene.
    desk.write(WritingPlace(second, LinePart.title));
    await tester.pump();
    await type(tester, 'AKT 2: Am See');
    expect(desk.scene(second)!.title, 'AKT 2: Am See');
    expect(desk.linesOf(second), isEmpty);
  });

  testWidgets('a name and a colon set who speaks', (tester) async {
    await open(tester);
    desk.write(const WritingPlace('b6'));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter);
    final id = desk.lineId!;
    await type(tester, 'CLARA: Tür zu!');
    expect(line(id), 'CLARA: Tür zu!');
    await press(tester, LogicalKeyboardKey.enter);
    final second = desk.lineId!;
    await type(tester, 'DER NACHBAR: Was ist los?');
    expect(line(second), 'DER NACHBAR: Was ist los?');
    await press(tester, LogicalKeyboardKey.enter);
    final third = desk.lineId!;
    await type(tester, 'Hör zu: nichts.');
    expect(line(third), 'CLARA: Hör zu: nichts.');
    await press(tester, LogicalKeyboardKey.enter);
    final fourth = desk.lineId!;
    await type(tester, 'LICHT: Aus');
    expect(line(fourth), 'lighting: Aus');
  });

  testWidgets('a cue needs no capitals in a new line, and can be taken back', (
    tester,
  ) async {
    await open(tester);
    desk.write(const WritingPlace('b6'));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter);
    final first = desk.lineId!;
    await type(tester, 'Licht: Aus');
    expect(line(first), 'lighting: Aus');
    await press(tester, LogicalKeyboardKey.enter);
    await type(tester, 'mikro: Ersatz bereit');
    expect(line(desk.lineId!), 'microphone: Ersatz bereit');
    await press(tester, LogicalKeyboardKey.enter);
    final said = desk.lineId!;
    await type(tester, 'Licht:');
    expect(line(said), 'lighting: ');
    // It was the word that was meant.
    desk.undo();
    await tester.pump();
    await type(tester, ': das fehlt uns.');
    expect(line(said), 'ANNA: Licht: das fehlt uns.');
    // Nor does a colon put into an old line make it a cue.
    desk.write(const WritingPlace('b3'), offset: 0);
    await tester.pump();
    await type(tester, 'Ton: ');
    expect(line('b3'), endsWith('Ton: Einer noch.'));
  });

  testWidgets('umlauts, accents and input methods arrive whole', (
    tester,
  ) async {
    await open(tester);
    desk.write(const WritingPlace('b3'));
    await tester.pump();
    await type(tester, ' Ä');
    final now = desk.text.text;
    // A dead key: the accent stands there until its letter comes.
    await typist.send(
      TextEditingValue(
        text: '$now´',
        selection: TextSelection.collapsed(offset: now.length + 1),
        composing: TextRange(start: now.length, end: now.length + 1),
      ),
    );
    await tester.pump();
    // Keys belong to the input method meanwhile.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(desk.lineId, 'b3');
    await typist.send(
      TextEditingValue(
        text: '$nowé',
        selection: TextSelection.collapsed(offset: now.length + 1),
      ),
    );
    await tester.pump();
    expect(line('b3'), 'ANNA: Einer noch. Äé');
  });

  testWidgets('arrows cross lines and keep their column', (tester) async {
    await open(tester);
    desk.write(const WritingPlace('b5'), offset: 30);
    await tester.pump();
    await press(tester, LogicalKeyboardKey.arrowUp);
    final long = desk.text.extent;
    expect(desk.lineId, 'b4');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(desk.lineId, 'b3');
    expect(desk.text.extent, 'Einer noch.'.length);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(desk.lineId, 'b4');
    expect(desk.text.extent, long);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(desk.text.extent, 30);
    // Over the end into the next line.
    desk.write(const WritingPlace('b6'));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(desk.place, const WritingPlace('s2', LinePart.title));
    expect(desk.text.extent, 0);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(desk.place, const WritingPlace('b6'));
    expect(desk.text.extent, desk.text.line.length);
  });

  testWidgets('Alt and an arrow move the line, into the next scene as well', (
    tester,
  ) async {
    await open(tester);
    desk.write(const WritingPlace('b6'), offset: 4);
    await tester.pump();
    await press(tester, LogicalKeyboardKey.arrowDown, alt: true);
    expect(desk.linesOf('s2').first, 'b6');
    expect(desk.text.extent, 4);
    expect(desk.field.hasFocus, isTrue);
    await press(tester, LogicalKeyboardKey.arrowUp, alt: true);
    expect(desk.linesOf('s1').last, 'b6');
    await press(tester, LogicalKeyboardKey.arrowUp, alt: true);
    expect(desk.linesOf('s1').sublist(4), ['b6', 'b5']);
    await type(tester, '!');
    expect(desk.block('b6')!.text, startsWith('Komm!'));
  });

  testWidgets('Ctrl and Enter begin a scene', (tester) async {
    await open(tester);
    desk.write(const WritingPlace('b4'));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter, control: true);
    expect(desk.place!.part, LinePart.title);
    await type(tester, 'Zwischenspiel');
    final id = desk.place!.id;
    expect(desk.scene(id)!.title, 'Zwischenspiel');
    expect(desk.linesOf(id), ['b5', 'b6']);
    // Enter begins a line above what is there.
    await press(tester, LogicalKeyboardKey.enter);
    expect(desk.linesOf(id), hasLength(3));
    expect(desk.linesOf(id).first, desk.lineId);
  });

  testWidgets('undo goes back to the place and the text', (tester) async {
    await open(tester);
    desk.write(const WritingPlace('b3'));
    await tester.pump();
    await type(tester, ' Versprochen.');
    desk.write(const WritingPlace('b11'));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(line('b3'), 'ANNA: Einer noch.');
    expect(desk.place, const WritingPlace('b3'));
    expect(desk.text.line, 'Einer noch.');
    await press(tester, LogicalKeyboardKey.keyZ, control: true, shift: true);
    expect(desk.text.line, 'Einer noch. Versprochen.');
    expect(desk.text.extent, desk.text.line.length);
  });

  testWidgets('Shift and Enter break the line', (tester) async {
    await open(tester);
    desk.write(const WritingPlace('b3'), offset: 5);
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter, shift: true);
    expect(desk.block('b3')!.text, 'Einer\n noch.');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(desk.lineId, 'b3');
    expect(desk.text.extent, lessThan(6));
  });

  testWidgets('a colon ends the name beside the line, and one writes on', (
    tester,
  ) async {
    await open(tester);
    desk.write(const WritingPlace('b3'));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter, alt: true);
    await type(tester, 'benno: Na ');
    expect(line('b3'), 'BENNO: Na Einer noch.');
    await press(tester, LogicalKeyboardKey.enter, alt: true);
    await type(tester, 'ANNA und Dora:');
    expect(line('b3'), 'ANNA, DORA: Na Einer noch.');
    expect(desk.place, const WritingPlace('b3'));
    // All of it at once, as a keyboard with suggestions sends it.
    await press(tester, LogicalKeyboardKey.enter, alt: true);
    await typist.send(
      const TextEditingValue(
        text: 'Licht: Aus. ',
        selection: TextSelection.collapsed(offset: 12),
      ),
    );
    await tester.pump();
    expect(line('b3'), 'lighting: Aus. Na Einer noch.');
  });

  testWidgets('somebody deletes the line one is in: on in the next', (
    tester,
  ) async {
    await open(tester);
    desk.write(const WritingPlace('b3'));
    await tester.pump();
    editor.remote(const BlockDelete(['b3']));
    await tester.pump();
    expect(desk.place, const WritingPlace('b4'));
    // At the end of a scene the one above, not the next scene.
    desk.write(const WritingPlace('b6'));
    await tester.pump();
    editor.remote(const BlockDelete(['b5', 'b6']));
    await tester.pump();
    expect(desk.place, const WritingPlace('b4'));
    expect(desk.field.hasFocus, isTrue);
    editor.remote(const SceneDelete('s1'));
    await tester.pump();
    expect(desk.place, const WritingPlace('b7'));
  });

  testWidgets('the name in front of a line: choose, add, several', (
    tester,
  ) async {
    await open(tester);
    desk.write(const WritingPlace('b3'));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.enter, alt: true);
    expect(desk.place, const WritingPlace('b3', LinePart.role));
    expect(find.text('BENNO'), findsWidgets);
    await type(tester, 'cl');
    await press(tester, LogicalKeyboardKey.enter);
    expect(line('b3'), 'CLARA: Einer noch.');
    expect(desk.place, const WritingPlace('b3'));
    await press(tester, LogicalKeyboardKey.enter, alt: true);
    await type(tester, 'Der Hund');
    expect(find.text('Neue Rolle'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.enter);
    expect(line('b3'), 'DER HUND: Einer noch.');
    await press(tester, LogicalKeyboardKey.enter, alt: true);
    await type(tester, 'ANNA, be');
    await press(tester, LogicalKeyboardKey.enter);
    expect(line('b3'), 'ANNA, BENNO: Einer noch.');
  });

  testWidgets('lines are chosen, moved, changed and deleted together', (
    tester,
  ) async {
    await open(tester);
    Offset at(String text) =>
        tester.getTopLeft(find.text(text, findRichText: true)) +
        const Offset(4, 8);
    await tester.tapAt(at('Einer noch.'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tapAt(
      at('Da wusste ich noch nicht, wie gut der nächste wird.'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(desk.subject, ['b3', 'b4', 'b5']);
    expect(desk.place, isNull);
    await press(tester, LogicalKeyboardKey.arrowUp, alt: true);
    expect(desk.linesOf('s1'), ['b1', 'b3', 'b4', 'b5', 'b2', 'b6']);
    await press(tester, LogicalKeyboardKey.delete);
    expect(desk.linesOf('s1'), ['b1', 'b2', 'b6']);
    expect(desk.chosen, {'b2'});
    await press(tester, LogicalKeyboardKey.keyZ, control: true);
    expect(desk.linesOf('s1'), hasLength(6));
  });

  testWidgets('dragging selects within a line, then whole lines', (
    tester,
  ) async {
    await open(tester);
    final from = tester.getTopLeft(
      find.text('Einer noch.', findRichText: true),
    );
    final gesture = await tester.startGesture(
      from + const Offset(1, 8),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(const Offset(300, 0));
    await tester.pump();
    expect((desk.text.start, desk.text.end), (0, 'Einer noch.'.length));
    await gesture.moveBy(const Offset(0, 70));
    await tester.pump();
    expect(desk.subject, contains('b4'));
    expect(desk.subject.first, 'b3');
    await gesture.up();
    await tester.pump();
    expect(desk.subject, contains('b4'));
  });

  testWidgets('typing builds one line and nothing else', (tester) async {
    await open(tester);
    desk.write(const WritingPlace('b3'));
    await tester.pump();
    await type(tester, ' W');
    final built = <String>[];
    debugOnRebuildDirtyWidget = (element, _) =>
        built.add('${element.widget.runtimeType}');
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    await typist.type('a', frames: false);
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    // Only the field sees the character.
    expect(built.where((w) => w == 'EditableText'), hasLength(1));
    for (final other in [
      'LineRow',
      'SceneRow',
      'RestingText',
      'ManuscriptList',
      'ManuscriptView',
    ]) {
      expect(built, isNot(contains(other)));
    }
  });

  testWidgets('a line at rest and being written has the same height', (
    tester,
  ) async {
    await open(tester, size: const Size(700, 900));
    for (final row in desk.rows) {
      if (!row.writable || list.span(row) == null) continue;
      final before = list.span(row)!;
      desk.write(
        WritingPlace(
          row.id,
          row.kind == RowKind.scene ? LinePart.title : LinePart.text,
        ),
        show: false,
      );
      await tester.pump();
      final after = list.span(row)!;
      expect(
        after.bottom - after.top,
        closeTo(before.bottom - before.top, .01),
        reason: '$row',
      );
      desk.rest();
      await tester.pump();
    }
  });

  testWidgets('somebody else changes and deletes the line being written', (
    tester,
  ) async {
    await open(tester);
    desk.write(const WritingPlace('b5'), offset: 2);
    await tester.pump();
    editor.updateBlock('b5', text: 'Nun ja. Da wusste ich nichts.');
    await tester.pump();
    expect(desk.text.line, 'Nun ja. Da wusste ich nichts.');
    editor.deleteBlocks(['b5']);
    await tester.pump();
    await tester.pump();
    expect(desk.place, isNot(const WritingPlace('b5')));
    expect(tester.takeException(), isNull);
  });
}
