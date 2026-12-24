import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/ui/story/kit/kit.dart';

import 'page_quality.dart';
import 'probentag_fixture.dart' show brokenWords;
import 'script_editor_ui_memory.dart' show emptySource;
import 'story_fixture.dart';

/// Everything of the kit on one page, as the pages of the story use it.
class SamplePage extends StatelessWidget {
  const SamplePage({super.key, required this.desk});
  final StoryDesk desk;

  @override
  Widget build(BuildContext context) => StorySplit(
    desk: desk,
    selected: desk.figure,
    pageTitle: 'Figur',
    first: (book) => book.figures.firstOrNull?.ref,
    empty: (context) => const StoryEmpty(
      icon: Icons.theater_comedy_outlined,
      text: 'Wer kommt in deinem Stück vor?',
    ),
    list: (context, book, shown) => CustomScrollView(
      slivers: [
        SliverRowSheet.builder(
          leading: false,
          padding: const EdgeInsets.all(StageSpace.l),
          itemCount: book.figures.length,
          itemBuilder: (context, i) {
            final figure = book.figures[i];
            return SheetRow(
              key: ValueKey(figure.ref),
              title: figure.name,
              subtitle: choicesOf('weight', CardKind.figure)[figure.weight],
              selected: figure.ref == shown,
              trailing: shown == null ? null : const SizedBox.shrink(),
              onTap: () => desk.figure.value = figure.ref,
            );
          },
        ),
      ],
    ),
    detail: (context, book, ref) {
      final editor = desk.editor, figure = book.figure(ref)!;
      void write(String field, String text) =>
          editor.writeFigure(ref, {field: text});
      return StoryScroll(
        children: [
          StoryPageHead(
            eyebrow: figure.inPlay ? 'Rolle im Stück' : 'Noch keine Rolle',
            title: figure.name,
            titleHint: 'Name der Figur',
            onTitle: (text) => write('title', text),
            actions: [
              MoreMenu(
                tooltip: 'Mehr zu ${figure.name}',
                items: () => [
                  DeskAction(
                    Icons.theater_comedy_outlined,
                    'Ins Stück übernehmen',
                    figure.inPlay ? null : () => editor.takeIntoPlay(ref),
                  ),
                  DeskAction(
                    Icons.sticky_note_2_outlined,
                    'Notiz anlegen',
                    () => editor.addPage(links: [ref]),
                    keys: '$commandKey+J',
                  ),
                  if (figure.card case final card?)
                    DeskAction(
                      Icons.delete_outline_rounded,
                      'Bogen löschen',
                      () => editor.deleteCard(card.id),
                      destructive: true,
                    ),
                ],
              ),
            ],
            below: Wrap(
              spacing: StageSpace.s,
              children: [
                ChoiceMenu(
                  field: 'weight',
                  kind: CardKind.figure,
                  value: figure.weight,
                  onChanged: (value) => write('weight', value),
                ),
                ColorMenu(
                  named: true,
                  value: figure['color'],
                  onChanged: (value) => write('color', value),
                ),
              ],
            ),
          ),
          StoryField(
            'text',
            kind: CardKind.figure,
            value: figure.text,
            hint: 'Wer ist das, in einem Satz?',
            maxLength: 5000,
            onChanged: (text) => write('text', text),
          ),
          StorySection(
            'Antrieb',
            note: 'Was die Figur bewegt, auch wenn sie es nicht sagt.',
            children: [
              QuietFields(
                kind: CardKind.figure,
                hints: const {
                  'want': 'Was will die Figur unbedingt?',
                  'need': 'Was fehlt ihr wirklich?',
                  'fear': 'Wovor läuft sie davon?',
                  'secret': 'Was darf niemand wissen?',
                },
                valueOf: (field) => figure[field],
                onChanged: write,
              ),
            ],
          ),
          StorySection(
            'Herkunft',
            children: [
              QuietFields(
                kind: CardKind.figure,
                hints: const {
                  'age': 'Wie alt?',
                  'job': 'Wovon lebt sie?',
                  'past': 'Was war vor dem ersten Vorhang?',
                  'look': 'Woran erkennt man sie von hinten?',
                },
                valueOf: (field) => figure[field],
                onChanged: write,
              ),
            ],
          ),
          StorySection(
            'Verknüpft',
            count: figure.card?.links.length,
            children: [
              RefChips(
                desk: desk,
                book: book,
                without: ref,
                refs: figure.card?.links ?? const [],
                onRemove: (link) => editor.unlink(figure.card!.id, link),
                onAdd: () async {
                  final links = await pickRefs(
                    context,
                    book,
                    selected: figure.card?.links ?? const [],
                    without: {ref},
                  );
                  if (links != null) editor.writeFigure(ref, {'links': links});
                },
              ),
            ],
          ),
          StorySection(
            'Schritte und Stimmung',
            action: 'Alle zeigen',
            onAction: () => goFrom(context, () => desk.show(StoryArea.strands)),
            children: [
              for (final beat in book.beats.take(3)) _step(context, book, beat),
              Wrap(
                spacing: StageSpace.s,
                children: [
                  for (final level in ['', '2', '5'])
                    ChoiceMenu(field: 'level', value: level, onChanged: (_) {}),
                  for (final state in ['', 'question', 'task'])
                    ChoiceMenu(field: 'state', value: state, onChanged: (_) {}),
                ],
              ),
            ],
          ),
          StorySection(
            'Notizen',
            children: [
              StoryEmpty(
                icon: Icons.sticky_note_2_outlined,
                text: 'Was geht dir zu dieser Figur durch den Kopf?',
                action: 'Notiz schreiben',
                onAction: () => editor.addPage(links: [ref]),
              ),
            ],
          ),
        ],
      );
    },
  );
}

extension on SamplePage {
  Widget _step(BuildContext context, StoryBook book, StoryCard beat) {
    final strand = book.card(beat.strand);
    final title = Text(beat.title);
    final tools = Wrap(
      children: [
        ChoiceMenu(
          field: 'step',
          value: beat['step'],
          onChanged: (value) =>
              desk.editor.updateCard(beat.id, {'step': value}),
        ),
        ColorMenu(
          label: 'Farbe des Strangs',
          value: strand?.color ?? '',
          onChanged: (value) =>
              desk.editor.updateCard(beat.strand, {'color': value}),
        ),
      ],
    );
    return IntrinsicHeight(
      child: Row(
        children: [
          StoryStripe(strand?.color ?? ''),
          const SizedBox(width: StageSpace.m),
          Expanded(
            child: StageText.isLarge(context)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, tools],
                  )
                : Row(
                    children: [
                      Expanded(child: title),
                      tools,
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// The colours side by side: what a dot, a tender ground and text look like.
class ColorPage extends StatelessWidget {
  const ColorPage({super.key});

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return ListView(
      padding: const EdgeInsets.all(StageSpace.l),
      children: [
        for (final color in StoryColor.values)
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.s),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  StoryStripe(color.name),
                  const SizedBox(width: StageSpace.s),
                  StoryDot(color.name),
                  const SizedBox(width: StageSpace.s),
                  Expanded(
                    child: Container(
                      color: color.fill(brightness),
                      padding: const EdgeInsets.all(StageSpace.m),
                      child: Text(
                        color.label,
                        style: StageText.chip.copyWith(
                          color: color.ink(brightness),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

Finder field(String label) => find.byWidgetPredicate(
  (w) => w is InlineField && w.label.split(',').first == label,
);
Finder caretIn(String label) =>
    find.descendant(of: field(label), matching: find.byType(EditableText));
bool hasCaret(WidgetTester tester, String label) =>
    tester.widget<EditableText>(caretIn(label)).focusNode.hasFocus;

/// Pictures of every size and mode are only taken to look at them; else the
/// tightest will do.
final _shooting = Platform.environment.containsKey('STORY_SHOTS');

void main() {
  setUpAll(loadStoryFonts);

  Widget page(Widget body, [Brightness brightness = Brightness.light]) =>
      stageApp(Scaffold(body: body), brightness: brightness);

  group('looks', () {
    for (final (name, size, scale, brightness) in [
      if (_shooting)
        ('wide-light', const Size(1440, 900), 1.0, Brightness.light),
      if (_shooting) ('wide-dark', const Size(1440, 900), 1.0, Brightness.dark),
      if (_shooting)
        ('phone-light', const Size(390, 844), 1.0, Brightness.light),
      if (_shooting) ('phone-dark', const Size(390, 844), 1.0, Brightness.dark),
      ('small-large', const Size(320, 640), 2.0, Brightness.light),
    ]) {
      testWidgets(name, (tester) async {
        setDevice(tester, size, textScale: scale);
        final editor = storyEditor()
          ..writeFigure('role:MARTA', {
            'links': ['role:PAUL', 'scene:s3', 'card:bus', 'card:frage'],
          });
        final desk = storyDesk(editor);
        await tester.pumpWidget(page(SamplePage(desk: desk), brightness));
        await tester.pumpAndSettle();
        await shoot(tester, '$name-1');
        desk.figure.value = 'role:MARTA';
        await tester.pumpAndSettle();
        await shoot(tester, '$name-2');
        for (var i = 3; i < 7; i++) {
          await tester.drag(
            find.byType(StoryScroll),
            Offset(0, -size.height * .6),
          );
          await tester.pumpAndSettle();
          await shoot(tester, '$name-$i');
        }
        expect(tester.takeException(), isNull);
        expect(brokenWords(tester), isEmpty);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(page(const ColorPage(), brightness));
        await tester.pumpAndSettle();
        await shoot(tester, '$name-colors');
        await tester.pumpWidget(const SizedBox());
      });
    }

    for (final (name, size, scale, brightness) in [
      if (_shooting)
        ('wide-light', const Size(1440, 900), 1.0, Brightness.light),
      if (_shooting) ('wide-dark', const Size(1440, 900), 1.0, Brightness.dark),
      if (_shooting)
        ('phone-light', const Size(390, 844), 1.0, Brightness.light),
      ('small-large', const Size(320, 640), 2.0, Brightness.light),
    ]) {
      testWidgets('$name, what opens', (tester) async {
        setDevice(tester, size, textScale: scale);
        final editor = storyEditor()
          ..writeFigure('role:MARTA', {
            'links': ['role:PAUL', 'card:bus'],
          });
        final desk = storyDesk(editor)..figure.value = 'role:MARTA';
        await tester.pumpWidget(page(SamplePage(desk: desk), brightness));
        await tester.pumpAndSettle();
        Future<void> open(Finder button, String shot) async {
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(brokenWords(tester), isEmpty);
          await shoot(tester, '$name-$shot');
        }

        await open(find.byType(ChoiceMenu).first, 'choice');
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();
        await open(find.byType(ColorMenu).first, 'color');
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();
        await open(find.byType(MoreMenu), 'more');
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();
        await open(find.text('Geheimnis'), 'field');
        await tester.scrollUntilVisible(
          find.text('Verknüpfen'),
          200,
          scrollable: find
              .descendant(
                of: find.byType(StoryScroll),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await open(find.text('Verknüpfen'), 'pick');
        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('every part', () {
    testPage('The sample page', (tester, brightness) async {
      final desk = storyDesk(storyEditor())..figure.value = 'role:MARTA';
      await tester.pumpWidget(page(SamplePage(desk: desk), brightness));
      return () {};
    });
    testPage('The colours', (tester, brightness) async {
      await tester.pumpWidget(page(const ColorPage(), brightness));
      return () {};
    });
    testPage('The picker', (tester, brightness) async {
      final book = storyEditor().story;
      await tester.pumpWidget(page(const SizedBox(), brightness));
      pickRefs(
        tester.element(find.byType(SizedBox).first),
        book,
        selected: ['role:PAUL'],
      );
      return () {};
    });
  });

  group('colours', () {
    test('there is a look for every name, and grey for all others', () {
      expect([for (final c in StoryColor.values) c.name], storyColors);
      expect(StoryColor.of(''), StoryColor.grey);
      expect(StoryColor.of('neon'), StoryColor.grey);
      expect(StoryColor.of('teal').label, 'Türkis');
    });

    test('dots stand out and text can be read on every surface', () {
      for (final brightness in Brightness.values) {
        final theme = StageTheme.build(brightness);
        final surfaces = [theme.colorScheme.surface, theme.cardTheme.color!];
        for (final color in StoryColor.values) {
          for (final surface in surfaces) {
            final ground = Color.alphaBlend(color.fill(brightness), surface);
            final what = '${color.name} in ${brightness.name}';
            expect(
              StageTheme.contrast(color.mark(brightness), surface),
              greaterThanOrEqualTo(3),
              reason: what,
            );
            for (final under in [surface, ground]) {
              expect(
                StageTheme.contrast(color.ink(brightness), under),
                greaterThanOrEqualTo(4.5),
                reason: what,
              );
            }
          }
        }
      }
    });

    testWidgets('another one is chosen from the menu', (tester) async {
      final handle = tester.ensureSemantics();
      final chosen = <String>[];
      await tester.pumpWidget(
        page(
          Center(
            child: ColorMenu(
              value: 'red',
              label: 'Farbe des Strangs',
              onChanged: chosen.add,
            ),
          ),
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Farbe des Strangs')),
        isSemantics(
          label: 'Farbe des Strangs',
          value: 'Rot',
          isButton: true,
          hasTapAction: true,
        ),
      );
      await tester.tap(find.byType(ColorMenu));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.text('Rot')),
        isSemantics(label: 'Rot', isSelected: true, isButton: true),
      );
      await tester.tap(find.text('Blau'));
      await tester.pumpAndSettle();
      expect(chosen, ['blue']);
      expect(find.text('Blau'), findsNothing);
      handle.dispose();
    });
  });

  group('menus', () {
    testWidgets('a choice is shown in plain words and changes the card', (
      tester,
    ) async {
      final editor = storyEditor();
      await tester.pumpWidget(
        page(
          Center(
            child: StoryBuilder(
              editor: editor,
              builder: (context, book) => ChoiceMenu(
                field: 'weight',
                kind: CardKind.strand,
                value: book.card('bus')!['weight'],
                onChanged: (value) =>
                    editor.updateCard('bus', {'weight': value}),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Hauptstrang'), findsOneWidget);
      await tester.tap(find.byType(ChoiceMenu));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Noch offen'));
      await tester.pumpAndSettle();
      expect(editor.card('bus')!['weight'], '');
      expect(find.text('Gewicht'), findsOneWidget);
      editor.undo();
      await tester.pump();
      expect(find.text('Hauptstrang'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('work with the keys alone', (tester) async {
      final done = <String>[];
      await tester.pumpWidget(
        page(
          Center(
            child: MoreMenu(
              tooltip: 'Mehr zum Schritt',
              items: () => [
                DeskAction(Icons.north, 'Nach vorn', () => done.add('up')),
                const DeskAction(Icons.south, 'Nach hinten', null),
                DeskAction(
                  Icons.delete_outline,
                  'Löschen',
                  () => done.add('delete'),
                  destructive: true,
                ),
              ],
            ),
          ),
        ),
      );
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }

      await press(LogicalKeyboardKey.tab);
      await press(LogicalKeyboardKey.enter);
      expect(find.text('Löschen'), findsOneWidget);
      await press(LogicalKeyboardKey.escape);
      expect(find.text('Löschen'), findsNothing);
      expect(done, isEmpty);

      await press(LogicalKeyboardKey.enter);
      await press(LogicalKeyboardKey.arrowDown);
      // Over the one that does not apply right now.
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.enter);
      expect(done, ['delete']);
    });
  });

  group('fields', () {
    Widget concept(MemoryEditor editor) => page(
      StoryBuilder(
        editor: editor,
        builder: (context, book) => StoryScroll(
          children: [
            StoryField(
              'premise',
              value: book.concept?['premise'] ?? '',
              hint: 'Was soll hängen bleiben?',
              onChanged: (text) => editor.writeConcept({'premise': text}),
            ),
            StoryField(
              'genre',
              value: book.concept?['genre'] ?? '',
              onChanged: (text) => editor.writeConcept({'genre': text}),
            ),
            StoryField(
              'audience',
              value: book.concept?['audience'] ?? '',
              onChanged: (text) => editor.writeConcept({'audience': text}),
            ),
          ],
        ),
      ),
    );

    testWidgets('write on the card at once and show what comes back', (
      tester,
    ) async {
      final editor = storyEditor();
      await tester.pumpWidget(concept(editor));
      final before = editor.card('concept')!['premise'];
      await tester.enterText(caretIn('Prämisse'), 'Wer wartet, verpasst sich.');
      expect(editor.card('concept')!['premise'], 'Wer wartet, verpasst sich.');
      editor.undo();
      await tester.pump();
      expect(find.text(before), findsOneWidget);
      expect(hasCaret(tester, 'Prämisse'), isTrue);

      // Somebody else writes in it: the caret stays where it is.
      tester.widget<EditableText>(caretIn('Prämisse')).controller.selection =
          const TextSelection.collapsed(offset: 4);
      editor.writeConcept({'premise': 'Wer mitfährt, kommt an.'});
      await tester.pump();
      final field = tester.widget<EditableText>(caretIn('Prämisse'));
      expect(field.controller.text, 'Wer mitfährt, kommt an.');
      expect(field.controller.selection.baseOffset, 4);
      expect(field.focusNode.hasFocus, isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('keep to the limits of the card', (tester) async {
      final editor = storyEditor();
      await tester.pumpWidget(concept(editor));
      await tester.enterText(caretIn('Genre'), 'x' * 400);
      expect(editor.card('concept')!['genre'], hasLength(300));
      expect(
        tester.widget<InlineField>(field('Prämisse')).maxLength,
        cardFieldLimit('premise'),
      );
      expect(tester.widget<InlineField>(field('Prämisse')).lines, isTrue);
      expect(tester.widget<InlineField>(field('Genre')).lines, isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Enter in a line goes on, a tap on the caption begins', (
      tester,
    ) async {
      await tester.pumpWidget(concept(storyEditor()));
      await tester.tap(find.text('Genre'));
      await tester.pump();
      expect(hasCaret(tester, 'Genre'), isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      expect(hasCaret(tester, 'Publikum'), isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('text and caption begin at the same edge', (tester) async {
      await tester.pumpWidget(concept(storyEditor()));
      expect(
        tester.getTopLeft(caretIn('Genre')).dx,
        tester.getTopLeft(find.text('Genre')).dx,
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('quiet ones wait as chips and open with the caret', (
      tester,
    ) async {
      final editor = storyEditor();
      await tester.pumpWidget(
        page(
          StoryBuilder(
            editor: editor,
            builder: (context, book) => QuietFields(
              kind: CardKind.figure,
              hints: const {
                'want': 'Was will er?',
                'secret': 'Was darf niemand wissen?',
                'age': 'Wie alt?',
              },
              valueOf: (field) => book.figure('role:PAUL')![field],
              onChanged: (field, text) =>
                  editor.writeFigure('role:PAUL', {field: text}),
            ),
          ),
        ),
      );
      expect(field('Will'), findsOneWidget);
      expect(field('Geheimnis'), findsNothing);
      await tester.tap(find.text('Geheimnis'));
      await tester.pump();
      expect(hasCaret(tester, 'Geheimnis'), isTrue);
      expect(find.text('Was darf niemand wissen?'), findsOneWidget);
      await tester.enterText(caretIn('Geheimnis'), 'Er kann nicht Rad fahren.');
      expect(
        editor.card('figure:PAUL')!['secret'],
        'Er kann nicht Rad fahren.',
      );
      // Emptied while writing it does not jump away.
      await tester.enterText(caretIn('Geheimnis'), '');
      await tester.pump();
      expect(hasCaret(tester, 'Geheimnis'), isTrue);

      // Another field that arrives leaves the caret alone.
      editor.writeFigure('role:PAUL', {'age': '61'});
      await tester.pump();
      expect(field('Alter'), findsOneWidget);
      expect(hasCaret(tester, 'Geheimnis'), isTrue);
      // Undone, it is a chip again.
      editor.undo();
      await tester.pump();
      expect(field('Alter'), findsNothing);
      expect(find.byKey(const ValueKey('add-age')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('links', () {
    testWidgets('lead there, can be taken away, and dead ones are left out', (
      tester,
    ) async {
      final editor = storyEditor(), opened = <String>[];
      final desk = storyDesk(editor, opened: opened);
      final removed = <String>[];
      await tester.pumpWidget(
        page(
          StoryBuilder(
            editor: editor,
            builder: (context, book) => RefChips(
              desk: desk,
              book: book,
              refs: const [
                'role:PAUL',
                'card:figure:PAUL',
                'role:NIEMAND',
                'scene:s3',
                'card:bus',
              ],
              without: 'card:bus',
              onRemove: removed.add,
            ),
          ),
        ),
      );
      expect(find.byType(RefChip), findsNWidgets(2));
      await tester.tap(find.text('PAUL'));
      expect(desk.figure.value, 'role:PAUL');
      await tester.tap(find.textContaining('An der Haltestelle'));
      expect(opened, ['figures', 'scene:s3']);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('scene:s3')),
          matching: find.byIcon(Icons.close_rounded),
        ),
      );
      expect(removed, ['scene:s3']);
      expect(opened, hasLength(2));
      await tester.pumpWidget(const SizedBox());
    });

    Future<Future<List<String>?>> pick(
      WidgetTester tester, {
      List<String> selected = const [],
      Set<RefKind> kinds = const {RefKind.figure, RefKind.scene},
    }) async {
      final book = storyEditor().story;
      await tester.pumpWidget(page(const SizedBox()));
      final picked = pickRefs(
        tester.element(find.byType(SizedBox).first),
        book,
        selected: selected,
        kinds: kinds,
      );
      await tester.pumpAndSettle();
      return picked;
    }

    for (final (name, size) in [
      ('dialog', const Size(1440, 900)),
      ('sheet', const Size(390, 844)),
    ]) {
      testWidgets('are chosen in a $name', (tester) async {
        setDevice(tester, size);
        final picked = await pick(
          tester,
          // One of another kind and one that is gone stay as they are.
          selected: ['card:bus', 'role:PAUL', 'role:WEG', 'scene:s1'],
        );
        expect(find.text('Szene in der Ablage'), findsNothing);
        await tester.tap(find.text('PAUL'));
        await tester.tap(find.text('Der letzte Fahrgast'));
        await tester.tap(find.text('Fertig'));
        await tester.pumpAndSettle();
        expect(await picked, [
          'card:bus',
          'role:WEG',
          'scene:s1',
          'card:fahrgast',
        ]);
      });
    }

    test('of others that came or went meanwhile stay as they are', () {
      const was = ['role:PAUL', 'scene:s1', 'card:bus'];
      const picked = ['scene:s1', 'card:bus', 'role:MARTA', 'role:LENE'];
      expect(
        withPicked(
          ['role:PAUL', 'scene:s1', 'card:neu', 'role:LENE'],
          was: was,
          picked: picked,
        ),
        ['scene:s1', 'card:neu', 'role:LENE', 'role:MARTA'],
      );
      expect(withPicked(was, was: was, picked: picked), picked);
    });

    testWidgets('are found and chosen with the keys', (tester) async {
      setDevice(tester, const Size(1440, 900));
      final picked = await pick(tester);
      await tester.enterText(find.byType(TextField), 'kröger');
      await tester.pump();
      expect(find.text('WIRT'), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      // The first two are PAUL and MARTA.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.enterText(find.byType(TextField), 'gibt es nicht');
      await tester.pump();
      expect(find.text('Nichts gefunden.'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(await picked, ['role:FRAU KRÖGER', 'role:MARTA']);
    });

    testWidgets('stay as they were when the dialog is left', (tester) async {
      setDevice(tester, const Size(1440, 900));
      final picked = await pick(tester, selected: ['role:PAUL']);
      await tester.tap(find.text('PAUL'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(await picked, isNull);
    });

    testWidgets('a single one takes one tap', (tester) async {
      setDevice(tester, const Size(390, 844));
      final book = storyEditor().story;
      await tester.pumpWidget(page(const SizedBox()));
      final context = tester.element(find.byType(SizedBox).first);
      Future<String?> ask() => pickRef(
        context,
        book,
        selected: 'scene:s1',
        kinds: {RefKind.scene},
        title: 'In welche Szene?',
        none: 'In keine',
        without: {'scene:s2'},
      );
      var picked = ask();
      await tester.pumpAndSettle();
      expect(find.textContaining('Fahrt ins Blaue'), findsNothing);
      await tester.tap(find.textContaining('An der Haltestelle'));
      await tester.pumpAndSettle();
      expect(await picked, 'scene:s3');
      picked = ask();
      await tester.pumpAndSettle();
      await tester.tap(find.text('In keine'));
      await tester.pumpAndSettle();
      expect(await picked, '');
    });
  });

  group('the split', () {
    const phone = Size(390, 844), wide = Size(1440, 900);
    final onPage = find.widgetWithText(AppBar, 'Figur');

    Future<StoryDesk> show(
      WidgetTester tester,
      Size size, {
      MemoryEditor? editor,
      List<String>? opened,
      Widget Function(Widget child)? around,
    }) async {
      setDevice(tester, size);
      final desk = storyDesk(editor ?? storyEditor(), opened: opened);
      final sample = SamplePage(desk: desk);
      await tester.pumpWidget(page(around?.call(sample) ?? sample));
      await tester.pumpAndSettle();
      return desk;
    }

    testWidgets('wide: the choice stands beside the list', (tester) async {
      final desk = await show(tester, wide);
      String name() =>
          tester.widget<StoryPageHead>(find.byType(StoryPageHead)).title;
      expect(name(), 'PAUL');
      await tester.tap(find.byKey(const ValueKey('role:KIND')));
      await tester.pump();
      expect(name(), 'KIND');
      desk.figure.value = 'card:fahrgast';
      await tester.pump();
      expect(name(), 'Der letzte Fahrgast');
      // Gone, the first one takes its place.
      desk.editor.deleteCard('fahrgast');
      await tester.pump();
      expect(name(), 'PAUL');
      expect(onPage, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('narrow: a row opens a page, again after going back', (
      tester,
    ) async {
      final desk = await show(tester, phone);
      expect(find.byType(StoryPageHead), findsNothing);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('WIRT'));
        await tester.pumpAndSettle();
        expect(onPage, findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(onPage, findsNothing);
        expect(desk.figure.value, isNull);
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('narrow: what is written there can be undone there', (
      tester,
    ) async {
      final desk = await show(tester, phone);
      desk.figure.value = 'role:WIRT';
      await tester.pumpAndSettle();
      await tester.enterText(caretIn('Kurz gesagt'), 'Zapft gern nach.');
      await tester.pump();
      expect(desk.editor.story.figure('role:WIRT')!.text, 'Zapft gern nach.');
      await tester.tap(find.byIcon(Icons.undo_rounded));
      await tester.pump();
      expect(desk.editor.story.figure('role:WIRT')!.text, '');
      expect(find.text('Zapft gern nach.'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('narrow: a link of the same kind stays on the page', (
      tester,
    ) async {
      final editor = storyEditor()
        ..writeFigure('role:WIRT', {
          'links': ['role:PAUL', 'card:bus'],
        });
      final opened = <String>[];
      final desk = await show(tester, phone, editor: editor, opened: opened);
      desk.figure.value = 'role:WIRT';
      await tester.pumpAndSettle();
      Future<void> follow(String key) async {
        final chip = find.byKey(ValueKey(key));
        await tester.scrollUntilVisible(
          chip,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }

      await follow('role:PAUL');
      expect(onPage, findsOneWidget);
      expect(
        tester.widget<StoryPageHead>(find.byType(StoryPageHead)).title,
        'PAUL',
      );
      // Anywhere else it would stand in the way.
      desk.figure.value = 'role:WIRT';
      await tester.pumpAndSettle();
      await follow('card:bus');
      expect(onPage, findsNothing);
      expect(desk.strand.value, 'bus');
      expect(opened, ['figures', 'strands']);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('narrow: a way out makes room and keeps what it chose', (
      tester,
    ) async {
      final desk = await show(tester, phone);
      desk.figure.value = 'role:WIRT';
      await tester.pumpAndSettle();
      goFrom(
        tester.element(find.byType(StoryPageHead)),
        () => desk.figure.value = 'role:KIND',
      );
      await tester.pumpAndSettle();
      expect(onPage, findsOneWidget);
      expect(
        tester.widget<StoryPageHead>(find.byType(StoryPageHead)).title,
        'KIND',
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('narrow: the page closes when what it shows is gone', (
      tester,
    ) async {
      final desk = await show(tester, phone);
      desk.figure.value = 'card:fahrgast';
      await tester.pumpAndSettle();
      expect(onPage, findsOneWidget);
      // It becomes a role: still the same.
      desk.editor.takeIntoPlay('card:fahrgast');
      await tester.pumpAndSettle();
      expect(onPage, findsOneWidget);
      desk.editor
        ..undo()
        ..deleteCard('fahrgast');
      await tester.pumpAndSettle();
      expect(onPage, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('behind another view nothing opens until it is in front', (
      tester,
    ) async {
      final front = ValueNotifier(false);
      addTearDown(front.dispose);
      final desk = await show(
        tester,
        phone,
        around: (child) => ValueListenableBuilder(
          valueListenable: front,
          builder: (context, shown, _) => Offstage(
            offstage: !shown,
            child: TickerMode(enabled: shown, child: child),
          ),
        ),
      );
      desk.figure.value = 'role:MARTA';
      await tester.pumpAndSettle();
      expect(onPage, findsNothing);
      front.value = true;
      await tester.pumpAndSettle();
      expect(onPage, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('nothing opens above a dialog', (tester) async {
      final desk = await show(tester, phone);
      final context = tester.element(find.byType(SamplePage));
      showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(title: Text('Suchen')),
      );
      await tester.pumpAndSettle();
      desk.figure.value = 'role:MARTA';
      await tester.pumpAndSettle();
      expect(onPage, findsNothing);
      Navigator.pop(context);
      await tester.pumpAndSettle();
      expect(onPage, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the page goes when there is room for both, and comes back', (
      tester,
    ) async {
      final desk = await show(tester, phone);
      desk.figure.value = 'role:MARTA';
      await tester.pumpAndSettle();
      expect(onPage, findsOneWidget);
      tester.view.physicalSize = wide;
      await tester.pumpAndSettle();
      expect(onPage, findsNothing);
      expect(desk.figure.value, 'role:MARTA');
      expect(
        tester.widget<StoryPageHead>(find.byType(StoryPageHead)).title,
        'MARTA',
      );
      tester.view.physicalSize = phone;
      await tester.pumpAndSettle();
      expect(onPage, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('its page goes with it', (tester) async {
      final there = ValueNotifier(true);
      addTearDown(there.dispose);
      final desk = await show(
        tester,
        phone,
        around: (child) => ValueListenableBuilder(
          valueListenable: there,
          builder: (context, shown, _) => shown ? child : const SizedBox(),
        ),
      );
      desk.figure.value = 'role:MARTA';
      await tester.pumpAndSettle();
      there.value = false;
      await tester.pumpAndSettle();
      expect(onPage, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('an empty play invites', (tester) async {
      await show(tester, wide, editor: MemoryEditor(emptySource()));
      expect(find.text('Wer kommt in deinem Stück vor?'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
