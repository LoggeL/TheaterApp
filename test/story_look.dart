import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';
import 'package:theater_app/features/script_editor/domain/story/story_words.dart';
import 'package:theater_app/features/script_editor/ui/story/story_desk.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';
import 'package:theater_app/features/script_editor/ui/workspace/workbench.dart';

import 'page_quality.dart' show pageProblems;
import 'probentag_fixture.dart' show brokenWords, ensembleServer;
import 'script_editor_ui_keyboard.dart';
import 'script_editor_ui_memory.dart' show emptySource;
import 'story_fixture.dart';
import 'story_strands_fixture.dart' show busyStory;
import 'story_wish_test.dart' show theatre;

typedef Way = Future<void> Function(WidgetTester tester);
typedef LookScreen = ({String name, Size size, double scale, bool dark});

const List<LookScreen> lookScreens = [
  (name: 'wide', size: Size(1440, 900), scale: 1, dark: false),
  (name: 'wide-dark', size: Size(1440, 900), scale: 1, dark: true),
  (name: 'tablet', size: Size(1024, 768), scale: 1, dark: false),
  (name: 'phone', size: Size(390, 844), scale: 1, dark: false),
  (name: 'phone-dark', size: Size(390, 844), scale: 1, dark: true),
  (name: 'tiny', size: Size(320, 640), scale: 2, dark: true),
];

/// The busy story with people to imagine in it and a full notebook.
MemoryEditor fullStory() {
  final editor = busyStory()
    ..wishFor('role:MARTA', ['7', '12'], guest: 'Robin Fern')
    ..wishFor('role:PAUL', ['7'])
    ..wishFor('role:WIRT', ['9'])
    ..wishFor('role:BUSFAHRER', ['9', '5']);
  void card(CardKind kind, String id, Map<String, Object?> fields) =>
      editor.addCard(kind, id: id, fields: fields);
  card(CardKind.page, 'aufgabe', {
    'title': 'Fahrplan von 1994 besorgen',
    'state': 'task',
    'order': 'l',
    'links': ['role:BUSFAHRER'],
  });
  card(CardKind.page, 'fertig', {
    'title': 'Wer hat den Schlüssel?',
    'state': 'question',
    'done': true,
    'order': 'm',
  });
  card(CardKind.page, 'dialog', {
    'text': 'Marta zählt durch und kommt jedes Mal auf eine andere Zahl.',
    'folder': pageFolders[2],
    'order': 'n',
    'links': ['role:MARTA'],
  });
  card(CardKind.relation, 'marta-kind', {
    'title': 'Kennt sie das Kind?',
    'color': 'green',
    'links': ['role:MARTA', 'role:KIND'],
    'order': 'k',
  });
  card(CardKind.event, 'schluessel', {
    'title': 'Der Schlüssel verschwindet',
    'when': 'Samstag, 21 Uhr',
    'scene': 's3',
    'order': 'k',
  });
  editor.hasUnpublished = false;
  return editor;
}

MemoryEditor blankStory() => MemoryEditor(emptySource(), isDraft: true);

StoryDesk storyDesk(WidgetTester tester) =>
    (tester.state<State<EditorWorkspace>>(find.byType(EditorWorkspace))
            as Workbench)
        .story;

/// The pages, by the name of their picture, and the way there.
final lookViews = <String, Way>{
  'write': (tester) async {},
  for (final area in StoryArea.values)
    area.name: (tester) async => storyDesk(tester).show(area),
};

/// One chosen on its page, which is a page of its own on a phone.
final lookChosen = <String, Way>{
  for (final (name, ref) in [
    ('figure', 'role:MARTA'),
    ('idea', 'card:fahrgast'),
    ('relation', 'card:marta-paul'),
    ('strand', 'card:hut'),
    ('step', 'card:panne'),
    ('act', 'card:akt2'),
    ('event', 'card:fahrt'),
    ('page', 'card:frage'),
  ])
    name: (tester) async => storyDesk(tester).open(ref),
  'sheet': (tester) async {
    storyDesk(tester).show(StoryArea.scenes);
    await tester.pumpAndSettle();
    final sheet = find.byTooltip(RegExp('^Szenenbogen')).first;
    await tester.ensureVisible(sheet);
    await tester.pumpAndSettle();
    await tester.tap(sheet);
  },
  'relations-list': (tester) async {
    storyDesk(tester).show(StoryArea.relations);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Liste').first);
  },
  'step-new': (tester) async {
    storyDesk(tester).show(StoryArea.strands);
    await tester.pumpAndSettle();
    final strand = find.text('Frau Krögers Hut').hitTestable();
    if (strand.evaluate().isEmpty) return;
    // Into the first empty field of its row.
    await tester.tapAt(
      Offset(490, tester.getCenter(strand.first).dy + 12),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(EditableText).last,
      'Der Hut liegt auf dem Fahrersitz und niemand war es',
    );
  },
  // In place, or on a page of its own.
  for (final (name, title) in [
    ('step-writing', 'Zweimal am selben'),
    ('strand-writing', 'Marta und Paul'),
  ])
    name: (tester) async {
      storyDesk(tester).show(StoryArea.strands);
      await tester.pumpAndSettle();
      final text = find.textContaining(title).hitTestable();
      if (text.evaluate().isEmpty) return;
      await tester.tap(text.first);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    },
};

/// What opens above the pages.
final lookAbove = <String, Way>{
  'palette': (tester) => _command(tester, LogicalKeyboardKey.keyK),
  'palette-marta': (tester) =>
      _command(tester, LogicalKeyboardKey.keyK, 'marta'),
  'capture': (tester) => _command(tester, LogicalKeyboardKey.keyJ),
  'capture-text': (tester) => _command(
    tester,
    LogicalKeyboardKey.keyJ,
    'Marta singt im Schlaf und keiner hört es',
  ),
  'menu': (tester) => tester.tap(find.byTooltip('Mehr').first),
  'print': (tester) => _more(tester, 'Drucken & Exportieren …'),
  // With a keyboard at hand.
  'keys': (tester) async {
    await tester.tap(find.byTooltip('Mehr').first);
    await tester.pumpAndSettle();
    final keys = find.text('Tasten');
    if (keys.evaluate().isEmpty) return;
    await tester.ensureVisible(keys);
    await tester.tap(keys);
  },
};

Future<void> _command(
  WidgetTester tester,
  LogicalKeyboardKey key, [
  String text = '',
]) async {
  final typist = Typist(tester);
  await typist.press(key, control: true);
  await tester.pumpAndSettle();
  if (text.isNotEmpty) await typist.type(text);
}

Future<void> _more(WidgetTester tester, String entry) async {
  await tester.tap(find.byTooltip('Mehr').first);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(entry));
  await tester.tap(find.text(entry));
}

/// The editor as in the app: with somewhere to go back to.
Future<void> openWorkspace(
  WidgetTester tester,
  MemoryEditor script,
  LookScreen screen, {
  AppController? controller,
}) async {
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    stageApp(
      Navigator(
        key: navigator,
        onGenerateRoute: (_) =>
            MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      ),
      brightness: screen.dark ? Brightness.dark : Brightness.light,
    ),
  );
  navigator.currentState!.push(
    MaterialPageRoute<void>(
      builder: (_) => EditorWorkspace(
        editor: script,
        title: 'Der letzte Bus',
        controller: controller,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Every page of the story inside the editor, on every kind of screen: what
/// the test of a single page does not show is how they look side by side.
/// Nothing may run over and no word may break; with `$STORY_SHOTS` set, the
/// pictures are there to be looked at.
void look(
  String name,
  MemoryEditor Function() editor,
  Map<String, Way> pages, {
  bool members = false,
  bool quality = false,
}) {
  for (final screen in lookScreens) {
    testWidgets(
      '$name on ${screen.name}',
      (tester) async {
        setDevice(tester, screen.size, textScale: screen.scale);
        final controller = members
            ? (await tester.runAsync(
                () => theatre(ensembleServer(people: 24)),
              ))!
            : null;
        if (controller != null) addTearDown(controller.dispose);
        final problems = <String>[];
        for (final MapEntry(key: page, value: go) in pages.entries) {
          final script = editor();
          await openWorkspace(tester, script, screen, controller: controller);
          await go(tester);
          await tester.pumpAndSettle();
          final where = '$name-$page-${screen.name}';
          await shoot(tester, where);
          expect(tester.takeException(), isNull, reason: where);
          expect(brokenWords(tester), isEmpty, reason: where);
          if (quality && screen.scale == 1) {
            // A mouse gets denser buttons than a finger.
            final touch =
                screen.size.width < 1400 &&
                // The grid cuts off what is scrolled half away.
                !(screen.name == 'tablet' &&
                    RegExp('^st(ep|rand)-?').hasMatch(page) &&
                    name == 'chosen');
            problems.addAll([
              for (final problem in await pageProblems(tester, targets: touch))
                '$where: $problem',
            ]);
          }
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 6));
          script.dispose();
        }
        expect(problems, isEmpty);
      },
      variant: TargetPlatformVariant.only(switch (screen.name) {
        'wide' || 'wide-dark' => TargetPlatform.linux,
        _ => TargetPlatform.android,
      }),
    );
  }
}
