import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/story/concept/concept_view.dart';
import 'package:theater_app/features/script_editor/ui/story/concept/stand.dart';
import 'package:theater_app/features/script_editor/ui/story/concept/stand_column.dart';
import 'package:theater_app/features/script_editor/ui/story/kit/kit.dart';

import 'app_controller_test.dart' show TestServer, signIn;
import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_planning_fixture.dart' show longPlay;
import 'script_editor_ui_memory.dart' show emptySource;
import 'story_fixture.dart';

/// The bus play with two more scenes and something to say about its shape.
MemoryEditor fullEditor() {
  final editor = storyEditor();
  for (final (i, title) in ['Mitternacht', 'Der Morgen danach'].indexed) {
    final scene = editor.insertScene(
      after: editor.source.scenes.lastWhere((s) => !s.parked).id,
      title: title,
    );
    if (i == 0) {
      editor.insertBlock(
        sceneId: scene,
        kind: BlockKind.dialogue,
        roles: ['MARTA'],
        text: 'Und jetzt?',
      );
    }
  }
  editor
    ..writeFigure('role:WIRT', {'weight': 'main'})
    ..addCard(
      CardKind.strand,
      id: 'hut',
      fields: {
        'title': 'Der Hut von Frau Kröger',
        'question': 'Findet sie ihn wieder?',
        'color': 'violet',
        'order': 'z',
      },
    )
    ..addCard(
      CardKind.page,
      id: 'aufgabe',
      fields: {
        'title': 'Den Anfang kürzen',
        'text': 'Vor allem den Aushang.',
        'state': 'task',
        'order': 'x',
      },
    )
    ..addCard(
      CardKind.page,
      id: 'aufgabe2',
      fields: {
        'title': 'Nachfragen, wie lange ein Bus nachts überhaupt fahren darf',
        'state': 'task',
        'order': 'y',
      },
    );
  return editor;
}

/// 60 scenes, 40 characters and 300 steps behind a whole evening of text.
MemoryEditor largeEditor() {
  final editor = MemoryEditor(longPlay(1500));
  final scenes = editor.source.scenes;
  editor.writeConcept({'logline': 'Lang.', 'minutes': '120'});
  for (var i = editor.source.roles.length; i < 40; i++) {
    editor.addCard(
      CardKind.figure,
      id: 'f$i',
      fields: {'title': 'Figur $i', 'order': 'f$i'},
    );
  }
  for (var i = 0; i < 6; i++) {
    editor.addCard(
      CardKind.strand,
      id: 'st$i',
      fields: {'title': 'Strang $i', 'order': 's$i'},
    );
  }
  for (var i = 0; i < 300; i++) {
    editor.addCard(
      CardKind.beat,
      id: 'be$i',
      fields: {
        'title': 'Schritt $i',
        'strand': 'st${i % 6}',
        'scene': scenes[i * scenes.length ~/ 300].id,
        'done': i.isEven,
        'order': 'b${1000 + i}',
      },
    );
  }
  for (var i = 0; i < 80; i++) {
    editor.addCard(
      CardKind.page,
      id: 'pa$i',
      fields: {
        'title': 'Seite $i',
        'state': i.isEven ? 'question' : 'task',
        'order': 'p${1000 + i}',
      },
    );
  }
  return editor;
}

Finder field(String label) => find.byWidgetPredicate(
  (w) => w is InlineField && w.label.split(',').first == label,
);
Finder caretIn(String label) =>
    find.descendant(of: field(label), matching: find.byType(EditableText));
EditableText editable(WidgetTester tester, String label) =>
    tester.widget<EditableText>(caretIn(label));

final _shooting = Platform.environment.containsKey('STORY_SHOTS');

void main() {
  setUpAll(loadStoryFonts);

  Widget page(StoryDesk desk, [Brightness brightness = Brightness.light]) =>
      stageApp(
        Scaffold(body: ConceptView(story: desk)),
        brightness: brightness,
      );

  Future<void> show(
    WidgetTester tester,
    StoryDesk desk, {
    Size size = const Size(1440, 900),
  }) async {
    setDevice(tester, size);
    await tester.pumpWidget(page(desk));
    await tester.pumpAndSettle();
    addTearDown(() => tester.pumpWidget(const SizedBox()));
  }

  Future<void> tapAt(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('looks', () {
    for (final (name, size, scale, brightness) in [
      if (_shooting)
        ('wide-light', const Size(1440, 900), 1.0, Brightness.light),
      if (_shooting) ('wide-dark', const Size(1440, 900), 1.0, Brightness.dark),
      if (_shooting) ('tablet', const Size(820, 1180), 1.0, Brightness.light),
      if (_shooting)
        ('phone-light', const Size(390, 844), 1.0, Brightness.light),
      if (_shooting) ('phone-dark', const Size(390, 844), 1.0, Brightness.dark),
      ('small-large', const Size(320, 640), 2.0, Brightness.light),
    ]) {
      for (final (what, make) in [
        ('empty', () => MemoryEditor(emptySource(), isDraft: true)),
        ('full', fullEditor),
      ]) {
        testWidgets('$what, $name', (tester) async {
          setDevice(tester, size, textScale: scale);
          await tester.pumpWidget(page(storyDesk(make()), brightness));
          await tester.pumpAndSettle();
          for (var i = 1; i < 9; i++) {
            await shoot(tester, '$what-$name-$i');
            expect(tester.takeException(), isNull);
            expect(brokenWords(tester), isEmpty);
            final scroll = tester
                .widget<StoryScroll>(find.byType(StoryScroll).first)
                .controller!;
            if (scroll.offset >= scroll.position.maxScrollExtent) break;
            await tester.drag(
              find.byType(StoryScroll).first,
              Offset(0, -size.height * .7),
            );
            await tester.pumpAndSettle();
          }
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  });

  testWidgets('the questions are not cut off', (tester) async {
    setDevice(tester, const Size(320, 3000), textScale: 2);
    await tester.pumpWidget(
      page(storyDesk(MemoryEditor(emptySource(), isDraft: true))),
    );
    while (find.byType(AddChip).evaluate().isNotEmpty) {
      await tester.tap(find.byType(AddChip).first);
      await tester.pumpAndSettle();
    }
    await shoot(tester, 'questions');
    for (final hint in ['Was zeigt', 'Worüber', 'Wie soll', 'Wo und', 'Wer']) {
      final text = tester.renderObject<RenderParagraph>(
        find.textContaining(hint),
      );
      expect(text.didExceedMaxLines, isFalse, reason: hint);
    }
    expect(brokenWords(tester), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('everything is large enough to press beside the page', (
    tester,
  ) async {
    await show(tester, storyDesk(fullEditor()), size: const Size(1440, 2000));
    expect(await pageProblems(tester), isEmpty);
  });

  testPage('The page of a full story', (tester, brightness) async {
    await tester.pumpWidget(page(storyDesk(fullEditor()), brightness));
    return () {};
  });
  testPage('The page before the first word', (tester, brightness) async {
    await tester.pumpWidget(
      page(storyDesk(MemoryEditor(emptySource())), brightness),
    );
    return () {};
  });

  group('writing', () {
    testWidgets('the card is begun with the first letter, and goes with undo', (
      tester,
    ) async {
      final editor = MemoryEditor(emptySource(), isDraft: true);
      await show(tester, storyDesk(editor));
      final place = tester.getTopLeft(caretIn('In einem Satz'));
      await tester.tap(find.text('Mit einem Satz beginnen'));
      await tester.pumpAndSettle();
      expect(editable(tester, 'In einem Satz').focusNode.hasFocus, isTrue);
      expect(editor.changes, 0);
      await tester.enterText(field('In einem Satz'), ' ');
      expect(editor.card(conceptId), isNull);

      await tester.enterText(field('In einem Satz'), 'E');
      await tester.pumpAndSettle();
      expect(editor.card(conceptId)!['logline'], 'E');
      // Everything around it changes, the field and its caret stay.
      expect(find.text('Mit einem Satz beginnen'), findsNothing);
      expect(find.text('Oder anders anfangen'), findsNothing);
      expect(find.text('Als Nächstes'), findsOneWidget);
      expect(find.text('Stand des Stücks'), findsNothing);
      expect(tester.getTopLeft(caretIn('In einem Satz')), place);
      expect(editable(tester, 'In einem Satz').focusNode.hasFocus, isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(editor.card(conceptId), isNull);
      expect(editable(tester, 'In einem Satz').controller.text, isEmpty);
      expect(find.text('Mit einem Satz beginnen'), findsOneWidget);
    });

    testWidgets('every field goes to the one card', (tester) async {
      final editor = MemoryEditor(emptySource(), isDraft: true);
      await show(tester, storyDesk(editor));
      const written = {
        'Prämisse': 'premise',
        'Thema': 'theme',
        'Ton und Stil': 'tone',
        'Ort, Zeit, Welt': 'world',
        'Genre': 'genre',
        'Publikum': 'audience',
        'Geplante Dauer in Minuten': 'minutes',
      };
      for (final MapEntry(key: label, value: name) in written.entries) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        final input = find.byWidgetPredicate(
          (w) => w is StoryField && w.field == name,
        );
        await tester.enterText(input, 'Zu $name');
        await tester.pump();
        expect(editor.card(conceptId)![name], 'Zu $name');
      }
      await tester.enterText(field('Exposé'), 'Erst.\n\nDann.');
      expect(editor.card(conceptId)!.text, 'Erst.\n\nDann.');
      expect(editor.source.cards, hasLength(1));
      await tester.pumpAndSettle();
      expect(find.byType(AddChip), findsNothing);
    });

    testWidgets('what somebody else writes leaves the caret alone', (
      tester,
    ) async {
      final editor = storyEditor();
      await show(tester, storyDesk(editor));
      await tester.tap(caretIn('In einem Satz'));
      await tester.pump();
      editable(tester, 'In einem Satz').controller.selection =
          const TextSelection.collapsed(offset: 11);
      void unmoved() {
        final field = editable(tester, 'In einem Satz');
        expect(field.focusNode.hasFocus, isTrue);
        expect(field.controller.selection.extentOffset, 11);
      }

      editor.updateCard(conceptId, {'tone': 'Trocken'});
      await tester.pumpAndSettle();
      expect(find.text('Trocken'), findsOneWidget);
      unmoved();
      editor.updateCard('frage', {'done': true});
      await tester.pumpAndSettle();
      expect(find.text('Offene Fragen 1'), findsNothing);
      unmoved();
      editor.updateCard(conceptId, {'logline': 'Ein Ausflug endet im Regen.'});
      await tester.pumpAndSettle();
      expect(
        editable(tester, 'In einem Satz').controller.text,
        'Ein Ausflug endet im Regen.',
      );
      unmoved();
    });

    testWidgets('the caret stays when the window gets narrower', (
      tester,
    ) async {
      await show(tester, storyDesk(storyEditor()));
      await tester.tap(find.text('Ton und Stil'));
      await tester.pumpAndSettle();
      expect(editable(tester, 'Ton und Stil').focusNode.hasFocus, isTrue);
      tester.view.physicalSize = const Size(600, 900);
      await tester.pumpAndSettle();
      expect(editable(tester, 'Ton und Stil').focusNode.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the keys lead through the page before the column', (
      tester,
    ) async {
      await show(tester, storyDesk(fullEditor()));
      await tester.tap(caretIn('Prämisse'));
      for (final label in ['Thema', 'Genre', 'Publikum']) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(editable(tester, label).focusNode.hasFocus, isTrue);
      }
    });
  });

  group('the state of the play', () {
    testWidgets('is told in sentences that lead to their pages', (
      tester,
    ) async {
      final opened = <String>[];
      await show(tester, storyDesk(fullEditor(), opened: opened));
      String told(String caption) =>
          (tester
                      .widgetList<Text>(
                        find.descendant(
                          of: find
                              .ancestor(
                                of: find.text(caption),
                                matching: find.byType(InkWell),
                              )
                              .first,
                          matching: find.byType(Text),
                        ),
                      )
                      .last
                      .data ??
                  '')
              .replaceAll('\u00a0', ' ');
      expect(
        told('Dauer'),
        matches(r'^Im Moment etwa \d Min\., geplant sind 1 Std\. 30 Min\.$'),
      );
      expect(
        told('Schritte'),
        '1 von 5 Schritten ist erzählt. Einer hat noch keine Szene.',
      );
      expect(told('Figuren'), '6 Rollen sprechen, dazu ein Einfall.');
      expect(told('Szenen'), startsWith('8 Szenen, davon 2 fertig, '));
      for (final caption in ['Szenen', 'Schritte', 'Figuren']) {
        await tester.tap(find.text(caption));
      }
      expect(opened, ['scenes', 'strands', 'figures']);
      await tester.tap(find.text('Dauer'));
      await tester.pumpAndSettle();
      expect(
        editable(tester, 'Geplante Dauer in Minuten').focusNode.hasFocus,
        isTrue,
      );
    });

    testWidgets('a length that is not planned yet is asked for', (
      tester,
    ) async {
      final editor = storyEditor()..writeConcept({'minutes': ''});
      await show(tester, storyDesk(editor), size: const Size(390, 844));
      expect(field('Geplante Dauer in Minuten'), findsNothing);
      await tapAt(tester, find.text('Dauer'));
      final minutes = field('Geplante Dauer in Minuten');
      expect(
        editable(tester, 'Geplante Dauer in Minuten').focusNode.hasFocus,
        isTrue,
      );
      expect(tester.getRect(minutes).top, greaterThanOrEqualTo(0));
      expect(tester.getRect(minutes).bottom, lessThanOrEqualTo(844));
      await tester.enterText(minutes, '75');
      expect(editor.card(conceptId)!['minutes'], '75');
    });

    testWidgets('on a phone one line leads down to it', (tester) async {
      await show(tester, storyDesk(fullEditor()), size: const Size(390, 844));
      expect(tester.getTopLeft(find.text('Als Nächstes')).dy, greaterThan(700));
      await tester.tap(find.textContaining('3\u00a0offen'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Als Nächstes')).dy, lessThan(100));
    });

    testWidgets('what to do next leads to the place', (tester) async {
      final opened = <String>[];
      final editor = fullEditor();
      await show(tester, storyDesk(editor, opened: opened));
      final next = StoryProgress.of(editor.story).next;
      await tester.tap(find.text(next.text));
      expect(opened, ['scene:${next.ref!.split(':').last}']);
    });

    testWidgets('or to its page as long as there is no place', (tester) async {
      final opened = <String>[];
      final editor = MemoryEditor(emptySource(), isDraft: true)
        ..writeConcept({'logline': 'Ein Satz.'});
      await show(tester, storyDesk(editor, opened: opened));
      Future<void> follow(NextKind kind) async {
        final next = StoryProgress.of(editor.story).next;
        expect((next.kind, next.ref), (kind, null));
        await tester.tap(find.text(next.text));
        await tester.pumpAndSettle();
      }

      await follow(NextKind.figure);
      editor.addFigure('Der Fahrgast');
      await tester.pumpAndSettle();
      await follow(NextKind.strand);
      expect(opened, ['figures', 'strands']);
    });

    testWidgets('or into the field for the one sentence', (tester) async {
      final opened = <String>[];
      final editor = MemoryEditor(emptySource(), isDraft: true)
        ..writeConcept({'tone': 'Trocken'});
      await show(tester, storyDesk(editor, opened: opened));
      await tester.tap(
        find.text('Schreib in einem Satz auf, worum es gehen könnte.'),
      );
      await tester.pumpAndSettle();
      expect(editable(tester, 'In einem Satz').focusNode.hasFocus, isTrue);
      expect(opened, isEmpty);
    });

    testWidgets('an empty play can be begun anywhere', (tester) async {
      final opened = <String>[];
      final editor = MemoryEditor(emptySource(), isDraft: true);
      await show(tester, storyDesk(editor, opened: opened));
      expect(find.text('Als Nächstes'), findsNothing);
      expect(find.text('Stand des Stücks'), findsNothing);
      expect(find.text('Stoffmappe drucken'), findsNothing);
      for (final way in ['Figur', 'Szene', 'Notiz']) {
        await tester.tap(find.text('Mit einer $way'));
      }
      await tester.tap(find.text('Mit einem Strang'));
      expect(opened, ['figures', 'scenes', 'notebook', 'strands']);
    });
  });

  group('questions and tasks', () {
    testWidgets('open their page', (tester) async {
      final opened = <String>[];
      final desk = storyDesk(fullEditor(), opened: opened);
      await show(tester, desk);
      await tester.tap(find.text('Warum merkt niemand den Fahrgast?'));
      expect(desk.page.value, 'frage');
      await tester.tap(find.text('Den Anfang kürzen'));
      expect(desk.page.value, 'aufgabe');
      expect(opened, ['notebook', 'notebook']);
    });

    testWidgets('a task is ticked off right here', (tester) async {
      final editor = fullEditor();
      await show(tester, storyDesk(editor));
      final box = find.bySemanticsLabel('Erledigt: Den Anfang kürzen');
      await tester.tap(box);
      await tester.pumpAndSettle();
      expect(editor.card('aufgabe')!.done, isTrue);
      // It stays to be seen, and to be taken back.
      expect(find.text('Den Anfang kürzen'), findsOneWidget);
      expect(find.text('Aufgaben 1', findRichText: true), findsOneWidget);
      await tester.tap(box);
      await tester.pumpAndSettle();
      expect(editor.card('aufgabe')!.done, isFalse);
      await tester.tap(box);
      editor.undo();
      await tester.pumpAndSettle();
      expect(editor.card('aufgabe')!.done, isFalse);
      expect(find.text('Aufgaben 2', findRichText: true), findsOneWidget);
    });

    testWidgets('what is done is gone when one comes back', (tester) async {
      final editor = fullEditor(), desk = storyDesk(editor);
      setDevice(tester, const Size(1440, 900));
      Widget view({required bool front}) => stageApp(
        Scaffold(
          body: Offstage(
            offstage: !front,
            child: TickerMode(
              enabled: front,
              child: ConceptView(story: desk),
            ),
          ),
        ),
      );
      await tester.pumpWidget(view(front: true));
      await tester.tap(find.bySemanticsLabel('Erledigt: Den Anfang kürzen'));
      await tester.pumpAndSettle();
      expect(find.text('Den Anfang kürzen'), findsOneWidget);
      await tester.pumpWidget(view(front: false));
      await tester.pumpWidget(view(front: true));
      await tester.pumpAndSettle();
      expect(find.text('Den Anfang kürzen'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('hints', () {
    const loose =
        '„Der Hut von Frau Kröger“ stellt eine Frage, hat aber noch '
        'keinen Schritt.';
    // The cross stands in the row around the text that is a button.
    Finder hide(String hint) => find.descendant(
      of: find.ancestor(of: find.text(hint), matching: find.byType(Row)).at(1),
      matching: find.byTooltip('Hinweis ausblenden'),
    );

    testWidgets('all lead to what they are about', (tester) async {
      final editor = fullEditor(), opened = <String>[];
      final desk = storyDesk(editor, opened: opened);
      await show(tester, desk, size: const Size(1440, 2000));
      final hints = StandMemo().of(editor.story).hints;
      expect(hints.length, greaterThan(2));
      for (final hint in hints) {
        opened.clear();
        await tester.tap(find.text(hint.text));
        final id = hint.ref.split(':').last;
        if (hint.ref.startsWith('scene:')) {
          expect(opened, ['scene:$id']);
        } else {
          expect(opened, hasLength(1), reason: hint.text);
          expect([
            desk.figure.value,
            desk.strand.value,
            desk.beat.value,
          ], anyOf(contains(id), contains(hint.ref)));
        }
      }
    });

    testWidgets('one can be put away and fetched again', (tester) async {
      await show(tester, storyDesk(fullEditor()));
      final count = find.byTooltip('Hinweis ausblenden').evaluate().length;
      await tapAt(tester, hide(loose));
      expect(find.text(loose), findsNothing);
      await tester.tap(find.text('Rückgängig'));
      await tester.pumpAndSettle();
      expect(find.text(loose), findsOneWidget);

      await tapAt(tester, hide(loose));
      expect(
        find.byTooltip('Hinweis ausblenden').evaluate(),
        hasLength(count - 1),
      );
      ScaffoldMessenger.of(
        tester.element(find.byType(ConceptView)),
      ).removeCurrentSnackBar();
      await tapAt(
        tester,
        find.text('Einen ausgeblendeten Hinweis wieder zeigen'),
      );
      expect(find.text(loose), findsOneWidget);
      expect(find.textContaining('ausgeblendet'), findsNothing);
    });

    testWidgets('and stays away on this device', (tester) async {
      setDevice(tester, const Size(1440, 900));
      final server = TestServer();
      final controller = server.controller();
      await signIn(controller);
      addTearDown(controller.dispose);
      final editor = fullEditor(), changes = editor.changes;
      StoryDesk desk() {
        final desk = StoryDesk(editor: editor, controller: controller);
        addTearDown(desk.dispose);
        return desk;
      }

      await tester.pumpWidget(page(desk()));
      await tester.pumpAndSettle();
      await tapAt(tester, hide(loose));
      const key = 'story.bus.hiddenHints';
      expect(controller.preferences[key], ['strandWithoutBeats card:hut']);
      expect(editor.changes, changes);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(page(desk()));
      await tester.pumpAndSettle();
      expect(find.text(loose), findsNothing);
      await tapAt(
        tester,
        find.text('Einen ausgeblendeten Hinweis wieder zeigen'),
      );
      expect(find.text(loose), findsOneWidget);
      expect(controller.preferences, isNot(contains(key)));
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('the folder is printed from here', (tester) async {
    await show(tester, storyDesk(fullEditor()));
    await tester.tap(find.text('Stoffmappe drucken'));
    await tester.pumpAndSettle();
    expect(find.text('Als Text kopieren'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a large play is counted once and not with every letter', (
    tester,
  ) async {
    final editor = largeEditor();
    await show(tester, storyDesk(editor));
    expect(find.text('Offene Fragen 40', findRichText: true), findsOneWidget);
    expect(find.text('34 weitere im Notizbuch'), findsWidgets);
    final column = tester.widget(find.byType(StandColumn));
    await tester.enterText(field('In einem Satz'), 'Lang und länger.');
    await tester.pumpAndSettle();
    expect(editor.card(conceptId)!['logline'], 'Lang und länger.');
    expect(tester.widget(find.byType(StandColumn)), same(column));
    await tester.enterText(field('Geplante Dauer in Minuten'), '200');
    await tester.pumpAndSettle();
    expect(tester.widget(find.byType(StandColumn)), isNot(same(column)));
    expect(find.textContaining('3\u00a0Std.\u00a020\u00a0Min.'), findsWidgets);
  });

  test('the sentences fit every count', () {
    Stand stand(MemoryEditor editor) => StandMemo().of(editor.story);
    final editor = MemoryEditor(emptySource(), isDraft: true);
    expect(stand(editor).isEmpty, isTrue);
    expect(stand(editor).short, isEmpty);
    final scene = editor.insertScene(title: 'Anfang');
    expect(stand(editor).isEmpty, isFalse);
    expect(stand(editor).scenes, 'Eine Szene. Geschrieben ist noch nichts.');
    expect(stand(editor).time, isNull);
    editor
      ..updateScene(scene, status: SceneStatus.draft)
      ..insertBlock(
        sceneId: scene,
        kind: BlockKind.dialogue,
        roles: [editor.roleNamed('Ada')],
        text: 'Hallo.',
      );
    expect(stand(editor).scenes, 'Eine Szene, in Rohfassung.');
    expect(stand(editor).figures, 'Eine Rolle spricht.');
    expect(stand(editor).time, endsWith('Wie lang soll es werden?'));
    editor
      ..insertScene(after: scene, title: 'Ende')
      ..roleNamed('Ben')
      ..addFigure('Cleo')
      ..addFigure('Dora');
    expect(
      stand(editor).figures,
      'Eine Rolle spricht, eine noch nicht, dazu 2 Einfälle.',
    );
    expect(
      stand(editor).scenes!.replaceAll('\u00a0', ' '),
      '2 Szenen, davon 1 in Rohfassung und 1 ohne Stand. In einer steht noch '
      'kein Text.',
    );
    final beat = editor.addBeat(title: 'Sie geht');
    expect(
      stand(editor).beats,
      'Ein Schritt, noch nicht erzählt und noch ohne Szene.',
    );
    editor.updateCard(beat, {'done': true, 'scene': scene});
    expect(stand(editor).beats, 'Ein Schritt, er ist erzählt.');
    editor.addBeat(title: 'Er bleibt', scene: scene);
    expect(stand(editor).beats, '1 von 2 Schritten ist erzählt.');
  });
}
