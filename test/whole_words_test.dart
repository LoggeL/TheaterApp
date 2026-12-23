import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer, fixedNow, signIn;
import 'stage_blocks_test.dart' show pumpBlock;

const _words = ['Premierenfeier', 'Kostümanprobe', 'Hauptprobenwochenende'];

/// Fails for every text that breaks inside a word.
void expectWholeWords(WidgetTester tester, {required Iterable<String> texts}) {
  final paragraphs = tester.renderObjectList<RenderParagraph>(
    find.byElementPredicate(
      (e) => e.renderObject is RenderParagraph && e.widget is RichText,
    ),
  );
  final seen = <String>{};
  for (final paragraph in paragraphs) {
    final text = paragraph.text.toPlainText();
    seen.add(text);
    for (final word in RegExp(r'[^\s\-–/\uFFFC]+').allMatches(text)) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: word.start, extentOffset: word.end),
      );
      expect(
        boxes.map((b) => b.top.round()).toSet().length,
        lessThanOrEqualTo(1),
        reason: '„${word[0]}“ in „$text“',
      );
    }
  }
  for (final text in texts) {
    expect(seen.any((s) => s.contains(text)), isTrue, reason: text);
  }
}

void main() {
  // The test font is almost twice as wide as the app's.
  setUpAll(() async {
    await initializeDateFormatting('de');
    final roboto = FontLoader('Roboto');
    for (final face in ['Regular', 'Medium', 'Bold', 'Black']) {
      roboto.addFont(
        File(
          'assets/fonts/roboto/Roboto-$face.ttf',
        ).readAsBytes().then((b) => ByteData.view(b.buffer)),
      );
    }
    await roboto.load();
  });

  for (final (width, scale) in [
    (320.0, 1.3),
    (320.0, 2.0),
    (360.0, 1.6),
    (390.0, 1.3),
    (390.0, 2.0),
  ]) {
    testWidgets('rows keep long words whole at $width and ${scale}x', (
      tester,
    ) async {
      final server = TestServer();
      server.data['events'] = [
        for (final (i, word) in _words.indexed)
          {
            'id': word,
            'title': word,
            'startsAt': fixedNow
                .add(Duration(days: i + 1))
                .toUtc()
                .toIso8601String(),
            'endsAt': fixedNow
                .add(Duration(days: i + 1, hours: 2))
                .toUtc()
                .toIso8601String(),
            'place': 'Probenraumverwaltung',
          },
      ];
      server.data['attendanceByEvent'] = {
        for (final word in _words) word: 'yes',
      };
      final AppController controller = server.controller();
      await signIn(controller);
      await pumpBlock(
        tester,
        ListView(
          padding: const EdgeInsets.all(16),
          children: [
            RowSheet(
              children: [
                for (final word in _words)
                  SheetRow(
                    icon: Icons.how_to_vote_outlined,
                    title: 'Was gibt es bei der $word?',
                    subtitle: 'Abstimmung · bis Di. 15. Sept., 20:00',
                    onTap: () {},
                  ),
                // Beside a picture and a tick 21 letters do not even fit 320
                // at their original size.
                for (final word in _words.take(2))
                  SheetRow(
                    leading: MemberAvatar(
                      controller: controller,
                      initials: 'MW',
                    ),
                    title: word,
                    subtitle: word,
                    trailing: const Icon(Icons.check_box),
                    onTap: () {},
                  ),
              ],
            ),
            RowSheet(
              children: [
                for (final event in controller.events)
                  EventRow(event: event, controller: controller),
              ],
            ),
            TileGroup(
              tiles: [
                for (final word in _words)
                  GroupTile(
                    icon: Icons.checkroom,
                    title: word,
                    subtitle: 'Nächste $word',
                    onTap: () {},
                  ),
              ],
            ),
            for (final word in _words)
              BottomActionBar(
                message: 'Noch fehlt: $word',
                detail: word,
                icon: Icons.error_outline,
                action: const SizedBox(height: 48),
              ),
          ],
        ),
        width: width,
        height: 6000,
        scale: scale,
      );
      expect(tester.takeException(), isNull);
      expectWholeWords(tester, texts: [..._words, 'Probenraumverwaltung']);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });
  }

  testWidgets('headings keep long words whole on a small phone', (
    tester,
  ) async {
    await pumpBlock(
      tester,
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final word in _words) ...[
            SectionHead(word, count: 3),
            WholeText('Fotos: $word', style: StageText.detail),
            SpotlightCard(title: word),
            EmptyState(icon: Icons.inbox_outlined, title: word, message: ''),
          ],
        ],
      ),
      height: 6000,
      scale: 2,
    );
    expect(tester.takeException(), isNull);
    expectWholeWords(tester, texts: _words);
  });

  testWidgets('a word that fits alone keeps the size the member chose', (
    tester,
  ) async {
    await pumpBlock(
      tester,
      Padding(
        padding: const EdgeInsets.all(16),
        child: RowSheet(
          children: [
            SheetRow(
              icon: Icons.how_to_vote_outlined,
              title: 'Premierenfeier',
              onTap: () {},
            ),
          ],
        ),
      ),
      scale: 2,
    );
    final title = tester.renderObject<RenderParagraph>(
      find.text('Premierenfeier'),
    );
    expect(title.textScaler.scale(10), 20);
    // Icon and chevron gave way; that the row opens is still announced.
    expect(find.byType(Icon), findsNothing);
    expect(
      tester.getSemantics(find.text('Premierenfeier')),
      isSemantics(isButton: true, hasTapAction: true),
    );
  });

  testWidgets('ordinary text sizes measure no words', (tester) async {
    await pumpBlock(
      tester,
      RowSheet(
        children: [
          SheetRow(
            icon: Icons.how_to_vote_outlined,
            title: _words.last,
            onTap: () {},
          ),
        ],
      ),
      scale: 1.29,
    );
    expect(
      find.descendant(
        of: find.byType(SheetRow),
        matching: find.byType(LayoutBuilder),
      ),
      findsNothing,
    );
    expect(find.byType(Icon), findsNWidgets(2));
  });

  testWidgets('initials stay inside their circle', (tester) async {
    final controller = TestServer().controller();
    await signIn(controller);
    await pumpBlock(
      tester,
      Center(
        child: MemberAvatar(controller: controller, initials: 'MW', radius: 20),
      ),
      scale: 2,
    );
    expect(tester.getSize(find.text('MW')).width, lessThan(34));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('lines of chips keep their distance', (tester) async {
    for (final (platform, scale) in [
      (TargetPlatform.android, 1.0),
      (TargetPlatform.android, 1.29),
      (TargetPlatform.android, 1.3),
      (TargetPlatform.android, 2.0),
      (TargetPlatform.macOS, 1.0),
      (TargetPlatform.macOS, 2.0),
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      await pumpBlock(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: FilterChips<int>(
            options: const [
              FilterOption(0, 'Alle'),
              FilterOption(1, 'Abstimmungen', count: 2),
              FilterOption(2, 'Formulare', count: 1),
              FilterOption(3, 'Terminfinder', count: 1),
            ],
            selected: 0,
            onSelected: (_) {},
          ),
        ),
        scale: scale,
      );
      final chips = [
        for (final e in find.byType(ChoiceChip).evaluate())
          tester.getRect(
            find
                .descendant(
                  of: find.byWidget(e.widget),
                  matching: find.byType(Material),
                )
                .first,
          ),
      ];
      final lines = chips.map((r) => r.top).toSet().toList()..sort();
      expect(lines.length, greaterThan(1));
      for (final above in chips) {
        for (final below in chips.where((r) => r.top > above.top + 1)) {
          expect(
            below.top - above.bottom,
            greaterThanOrEqualTo(6),
            reason: '$platform $scale',
          );
        }
      }
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
