import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/features/scripts/ui/widgets/cue_card.dart';

void main() {
  final calls = <String>[];
  setUp(calls.clear);

  ScriptCue cue({
    String kind = 'dialogue',
    String role = 'LENA',
    String microphone = '',
    String text = 'Das Licht geht an.',
  }) => ScriptCue.fromJson({
    'id': 'c1',
    'sceneId': 's1',
    'ordinal': 1,
    'category': kind,
    'role': role,
    'microphone': microphone,
    'text': text,
  });

  Future<void> show(
    WidgetTester tester,
    ScriptCue cue, {
    String? speaker,
    bool own = false,
    bool hidden = false,
    bool bookmarked = false,
    bool hasNote = false,
    int comments = 0,
    bool desktop = false,
    String query = '',
    double scale = 1,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: StageTheme.build(Brightness.light),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: ListView(
            children: [
              CueCard(
                cue: cue,
                speakerLabel: speaker,
                own: own,
                hidden: hidden,
                active: false,
                bookmarked: bookmarked,
                hasNote: hasNote,
                commentCount: comments,
                fontScale: 1,
                dark: false,
                query: query,
                showActionsButton: desktop,
                onTap: () => calls.add('tap'),
                onActions: () => calls.add('actions'),
                onBookmark: () => calls.add('bookmark'),
                onNote: () => calls.add('note'),
                onComments: () => calls.add('comments'),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  testWidgets('is read out with speaker, microphone and text in one go', (
    tester,
  ) async {
    await show(tester, cue(microphone: '3'));
    expect(
      tester.getSemantics(find.byType(CueCard)),
      matchesSemantics(
        label: 'LENA   Mikro 3\nDas Licht geht an.',
        hasTapAction: true,
        hasLongPressAction: true,
      ),
    );
    await show(tester, cue(), speaker: 'LENA (Kim Adler)');
    expect(
      find.bySemanticsLabel('LENA (Kim Adler)\nDas Licht geht an.'),
      findsOneWidget,
    );
  });

  testWidgets('names a speaker that is not shown to screen readers', (
    tester,
  ) async {
    await show(tester, cue(kind: 'direction'));
    expect(find.bySemanticsLabel('LENA: Das Licht geht an.'), findsOneWidget);
    expect(find.text('LENA'), findsNothing);
    await show(tester, cue(kind: 'direction', role: ''));
    expect(find.bySemanticsLabel('Das Licht geht an.'), findsOneWidget);
    await show(tester, cue(kind: 'lighting'));
    expect(
      find.bySemanticsLabel(RegExp(r'^LICHT\nLENA: Das Licht geht an\.$')),
      findsOneWidget,
    );
  });

  testWidgets('says that an own line is covered and never spoils it', (
    tester,
  ) async {
    await show(tester, cue(), own: true, hidden: true);
    expect(find.text('Text aufdecken'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Licht geht an')), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('Eigener Text verdeckt')),
      findsOneWidget,
    );
    await tester.tap(find.text('Text aufdecken'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, ['tap']);
  });

  testWidgets('offers what was left on it, also with very large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final kind in ['dialogue', 'direction', 'lighting']) {
      for (final scale in [1.0, 2.0]) {
        calls.clear();
        await show(
          tester,
          cue(kind: kind, microphone: '3'),
          speaker: 'LENA (Katharina Musterhausen)',
          bookmarked: true,
          hasNote: true,
          comments: 2,
          scale: scale,
        );
        expect(tester.takeException(), isNull, reason: '$kind $scale');
        await tester.tap(find.byTooltip('Lesezeichen entfernen'));
        await tester.tap(find.byTooltip('Notiz zur Textstelle'));
        await tester.tap(find.bySemanticsLabel(RegExp('2 Kommentare')));
        await tester.pump(const Duration(milliseconds: 200));
        expect(calls, ['bookmark', 'note', 'comments'], reason: kind);
      }
    }
  });

  testWidgets('marks every match of a search', (tester) async {
    await show(tester, cue(text: 'Licht an, Licht aus.'), query: 'licht');
    var marked = 0;
    tester
        .widget<Text>(find.text('Licht an, Licht aus.'))
        .textSpan!
        .visitChildren((span) {
          if (span.style?.backgroundColor != null) marked++;
          return true;
        });
    expect(marked, 2);
  });

  testWidgets('answers taps with a tint, long presses and right clicks', (
    tester,
  ) async {
    await show(tester, cue());
    CueMark mark() =>
        tester
                .widget<DecoratedBox>(
                  find.descendant(
                    of: find.byType(CueCard),
                    matching: find.byType(DecoratedBox),
                  ),
                )
                .decoration
            as CueMark;
    expect(mark().fill, isNull);
    await tester.tap(find.byType(CueCard));
    await tester.pump();
    expect(mark().fill, isNotNull);
    await tester.pump(const Duration(milliseconds: 200));
    expect(mark().fill, isNull);
    await tester.longPress(find.byType(CueCard));
    await tester.tap(find.byType(CueCard), buttons: kSecondaryButton);
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, ['tap', 'actions', 'actions']);
    expect(mark().fill, isNull);
  });

  testWidgets('works by keyboard on a desktop', (tester) async {
    await show(tester, cue(), desktop: true);
    expect(find.byTooltip('Aktionen zur Textstelle'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.byTooltip('Aktionen zur Textstelle'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(calls, ['tap', 'actions']);
  });
}
