import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pdf/pdf.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/features/script_editor/domain/planning/page_format.dart';
import 'package:theater_app/features/script_editor/domain/planning/page_layout.dart';
import 'package:theater_app/features/script_editor/domain/planning/page_type.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/page_format_store.dart';
import 'package:theater_app/features/script_editor/ui/line_look.dart';
import 'package:theater_app/features/script_editor/ui/planning/printing/print_job.dart';
import 'package:theater_app/features/script_editor/ui/planning/printing/printout_pdf_exporter.dart';

import 'script_editor_planning_fixture.dart';

const _formats = [
  PageFormat(),
  PageFormat(font: PageFont.serif, size: 12, lineHeight: 1),
  PageFormat(font: PageFont.mono, size: 12, lineHeight: 1, margin: 20),
  PageFormat(size: 16, lineHeight: 2, margin: 40),
  PageFormat(size: 8, lineHeight: 1, margin: 10),
  PageFormat(gap: ParagraphGap.none),
  PageFormat(font: PageFont.serif, size: 12, gap: ParagraphGap.line),
];

const _words =
    'der Abend ist lang und keiner will der Erste sein der es ausspricht '
    'draußen fährt ein Wagen vorbei „vielleicht“ morgen – oder nie … '
    'Bus-Fahrer Vereinsheim (leise) Donnerstag, Schlüssel! Warum?';

String _text(math.Random random, int words) {
  final all = _words.split(' ');
  return [
    for (var i = 0; i < words; i++) all[random.nextInt(all.length)],
  ].join(' ');
}

/// An invented play of [blocks] lines, most of them short and some very long.
ScriptSource inventedPlay(int blocks, {int seed = 1, int scene = 30}) {
  final random = math.Random(seed);
  final roles = [
    for (final name in ['MARTA', 'PAUL', 'FRAU KRÖGER', 'BUSFAHRER', 'WIRT'])
      SourceRole(id: name, name: name),
  ];
  final scenes = <SourceScene>[], lines = <SourceBlock>[];
  while (lines.length < blocks) {
    final id = 's${scenes.length}';
    scenes.add(
      SourceScene(
        id: id,
        number: '${scenes.length + 1}',
        title: random.nextInt(4) == 0 ? '' : _text(random, 3),
        setting: random.nextInt(3) == 0 ? '' : _text(random, 4),
        summary: _text(random, 50),
      ),
    );
    final count = random.nextInt(9) == 0 ? 0 : 1 + random.nextInt(scene * 2);
    for (var i = 0; i < count && lines.length < blocks; i++) {
      final kind = switch (random.nextInt(12)) {
        0 => BlockKind.direction,
        1 => lineKinds[2 + random.nextInt(5)],
        _ => BlockKind.dialogue,
      };
      final words = switch (random.nextInt(40)) {
        0 => 400,
        < 8 => 60,
        9 => 0,
        _ => 1 + random.nextInt(25),
      };
      lines.add(
        SourceBlock(
          id: 'b${lines.length}',
          sceneId: id,
          kind: kind,
          roles: kind == BlockKind.dialogue
              ? [
                  roles[random.nextInt(5)].id,
                  if (random.nextInt(9) == 0) roles[random.nextInt(5)].id,
                ]
              : const [],
          text: _text(random, words),
        ),
      );
    }
  }
  return ScriptSource(
    productionId: 'p',
    roles: roles,
    scenes: scenes,
    blocks: lines,
  );
}

/// One scene with these lines, in the notation of [readPlay].
ScriptSource _scene(List<String> lines) =>
    readPlay('# 1 | Anfang\n${lines.join('\n')}');

List<String> _lines(ScriptPages pages) => [
  for (final sheet in pages.sheets)
    for (final line in sheet.lines) line.text,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de'));
  const format = PageFormat();

  group('a line', () {
    test('ends between words and never beyond the margin', () {
      for (final format in _formats) {
        final type = PageType.of(format.font);
        final width = (PageFormat.width - 2 * format.margin) * 72 / 25.4;
        final pages = ScriptPages.of(inventedPlay(300), format);
        for (final sheet in pages.sheets) {
          for (final line in sheet.lines) {
            var wide = 0.0;
            for (final run in line.runs) {
              wide += type.measure(run.text, run.face, format.size);
            }
            expect(wide, lessThanOrEqualTo(width + 1e-6), reason: line.text);
            expect(line.text, line.text.trim());
          }
        }
      }
    });

    test('is as full as it can be', () {
      const text =
          'Seit einer Stunde ist hier niemand vorbeigekommen, und der Fahrer '
          'telefoniert noch immer mit jemandem, der ihm kein Wort glaubt. Wir '
          'sitzen auf einer Bank, die für drei gedacht ist, und warten.';
      final lines = _lines(ScriptPages.of(_scene(['($text)']), format));
      expect(lines.skip(1).join(' '), text);
      final type = PageType.of(PageFont.sans);
      final width = (PageFormat.width - 2 * format.margin) * 72 / 25.4;
      for (var i = 1; i + 1 < lines.length; i++) {
        final more = '${lines[i]} ${lines[i + 1].split(' ').first}';
        expect(type.measure(more, PageFace.italic, 11), greaterThan(width));
      }
    });

    test('breaks after a hyphen inside a word, not before a number', () {
      List<String> set(String text) =>
          _lines(ScriptPages.of(_scene(['($text)']), format)).skip(1).toList();
      final long = set('Nord-Ostsee-Kanal-Fahrt-Fest ' * 9);
      expect(long.any((l) => l.endsWith('-')), isTrue);
      expect(
        long.join(' ').replaceAll('- ', '-'),
        ('Nord-Ostsee-Kanal-Fahrt-Fest ' * 9).trim(),
      );
      expect(set('Um 19 -2 Grad ' * 40).any((l) => l.endsWith('-')), isFalse);
    });

    test('breaks a word that is too long for it', () {
      final word = 'Donau' * 100;
      final lines = _lines(ScriptPages.of(_scene(['MARTA: $word']), format));
      // The name keeps its line, the word begins below it as in a letter.
      expect(lines[1], 'MARTA:');
      expect(lines.length, greaterThan(6));
      expect(lines.skip(2).join(), word);
    });

    test('ends where the author ends it', () {
      final play = readPlay('# 1\nMARTA: a');
      final source = ScriptSource(
        productionId: 'p',
        roles: play.roles,
        scenes: play.scenes,
        blocks: [play.blocks.single.copyWith(text: '\n Eins \n\r\nZwei  \n')],
      );
      expect(_lines(ScriptPages.of(source, format)), [
        'Szene 1',
        'MARTA: Eins',
        '',
        'Zwei',
      ]);
    });

    test('copes with signs the typeface lacks', () {
      for (final format in _formats) {
        final text = '😀 中文 Łódź Привет → 👨‍👩‍👧 Mu\u0308ll ' * 60;
        final pages = ScriptPages.of(_scene(['MARTA: $text']), format);
        expect(
          _lines(pages).skip(1).join(' '),
          'MARTA: ${text.trim()}',
          reason: '$format',
        );
      }
      final type = PageType.of(PageFont.sans);
      double wide(String text) => type.measure(text, PageFace.regular, 10);
      expect(wide('Mu\u0308ll'), wide('Müll'));
      expect(wide('Kaf\u00adfee'), wide('Kaffee'));
      expect(wide('ł'), wide('l'));
      expect(wide('😀'), inInclusiveRange(10, 14));
    });
  });

  test('the widths are those of the fonts every PDF program has', () {
    final document = PdfDocument();
    final fonts = {
      (PageFont.sans, PageFace.regular): PdfFont.helvetica(document),
      (PageFont.sans, PageFace.bold): PdfFont.helveticaBold(document),
      (PageFont.sans, PageFace.italic): PdfFont.helveticaOblique(document),
      (PageFont.serif, PageFace.regular): PdfFont.times(document),
      (PageFont.serif, PageFace.bold): PdfFont.timesBold(document),
      (PageFont.serif, PageFace.italic): PdfFont.timesItalic(document),
      (PageFont.mono, PageFace.regular): PdfFont.courier(document),
      (PageFont.mono, PageFace.bold): PdfFont.courierBold(document),
      (PageFont.mono, PageFace.italic): PdfFont.courierOblique(document),
    };
    const signs =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
        'äöüßÄÖÜéàç .,:;!?-()„“”‚‘’–—…';
    for (final MapEntry(key: (font, face), value: pdf) in fonts.entries) {
      for (final rune in signs.runes) {
        final code = PageType.winAnsi(rune)!;
        expect(
          PageType.of(font).widthOf(rune, face) / PageType.perEm,
          closeTo(pdf.glyphMetrics(code).advanceWidth, .0021),
          reason: '${String.fromCharCode(rune)} in $font $face',
        );
      }
    }
  });

  group('the pages', () {
    test('of an empty play are none', () {
      const nothing = ScriptSource(productionId: 'p');
      final planned = readPlay('# 1 | Anfang | Hof\n# 2 | Ende\nMARTA:  ');
      for (final source in [nothing, planned]) {
        final pages = ScriptPages.of(source, format);
        expect(pages.count, 0);
        expect(pages.length, 0);
        expect(pages.breaks, isEmpty);
        expect(pages.sheets, isEmpty);
        expect(pages.pageOf('b1'), 0);
        expect(pages.pageOfScene('s1'), 0);
        expect(pages.lengthOfScene('s1'), 0);
      }
    });

    test('begin with the first scene and leave out what is not played', () {
      final source = readPlay(busPlay);
      final pages = ScriptPages.of(source, format);
      final played = ScriptPages.of(source.played, format);
      expect(pages.length, played.length);
      expect(pages.breaks, played.breaks);
      final text = _lines(pages);
      expect(text.first, 'Szene 1 · Der Aushang');
      expect(text[1], 'Vereinsheim, Dienstagabend');
      expect(text[2], startsWith('LICHT: '));
      // Neither the store nor what a scene is about.
      expect(text.join('\n'), isNot(contains('Bahnhofslokal')));
      expect(text.join('\n'), isNot(contains('BUSFAHRER hat sich')));
      expect(pages.pageOfScene('s7'), 0);
      expect(pages.lengthOfScene('s7'), 0);
      expect(pages.pageOf(source.blocks.last.id), 0);
      expect(pages.pageOf('unbekannt'), 0);
      expect(pages.sheets.first.lines.first.top, 0);
    });

    test('hold as many lines as a word processor puts there', () {
      // 246.2 mm less the paragraphs' gaps, by 11 pt * 1.15 * 1.15.
      final one = ScriptPages.of(
        _scene(['(${'Ein Wort nach dem anderen. ' * 400})']),
        format,
      );
      expect(one.sheets.first.lines, hasLength(47));
      final many = ScriptPages.of(
        _scene([for (var i = 0; i < 200; i++) 'MARTA: Ja.']),
        format,
      );
      expect(many.sheets[1].lines, hasLength(34));
    });

    test('grow with the gap between the paragraphs', () {
      final source = inventedPlay(600, seed: 6);
      for (final format in _formats) {
        final [none, small, line] = [
          for (final gap in ParagraphGap.values)
            ScriptPages.of(source, format.copyWith(gap: gap)),
        ];
        final reason = '${format.toJson()}';
        expect(none.length, lessThan(small.length), reason: reason);
        expect(small.length, lessThan(line.length), reason: reason);
        expect(none.count, lessThan(small.count), reason: reason);
        expect(small.count, lessThan(line.count), reason: reason);
      }
    });

    test('have the chosen gap between two paragraphs', () {
      final source = _scene(['MARTA: Ja.', 'PAUL: Nein.']);
      List<double> tops(PageFormat format) => [
        for (final line in ScriptPages.of(source, format).sheets.single.lines)
          line.top / ScriptPages.lineOf(format),
      ];
      expect(tops(const PageFormat(gap: ParagraphGap.none)), [
        0,
        closeTo(1, 1e-9),
        closeTo(2, 1e-9),
      ]);
      // An empty line is as high as any other, whatever the type.
      for (final format in _formats) {
        expect(
          tops(format.copyWith(gap: ParagraphGap.line)),
          [0, closeTo(2, 1e-9), closeTo(4, 1e-9)],
          reason: '${format.toJson()}',
        );
      }
      final small = ScriptPages.of(source, format).sheets.single.lines[1].top;
      expect(small, closeTo(ScriptPages.lineOf(format) + 6, 1e-9));
    });

    test('cross a long line and say where', () {
      final text = 'Und so weiter, bis das Blatt zu Ende ist. ' * 300;
      final source = _scene(['PAUL: Kurz.', 'MARTA: $text', 'PAUL: Aha.']);
      final pages = ScriptPages.of(source, format);
      expect(pages.count, 3);
      expect(pages.breaks, hasLength(2));
      for (final (i, turn) in pages.breaks.indexed) {
        expect(turn.page, i + 2);
        expect(turn.blockId, 'b2');
        expect(turn.sceneId, isNull);
        expect(turn.offset, greaterThan(0));
        final first = pages.sheets[i + 1].lines.first;
        expect(first.top, 0);
        expect(text.substring(turn.offset), startsWith(first.text));
      }
      expect(pages.pageOf('b2'), 1);
      expect(pages.pageOf('b3'), 3);
      expect(pages.length, inExclusiveRange(2, 3));
    });

    test('keep a heading with the first lines below it', () {
      final headings = <int>{};
      // Every height at which the heading can come.
      for (var before = 20; before < 40; before++) {
        final source = readPlay(
          '# 1 | Anfang\n${'MARTA: Ja.\n' * before}'
          '# 2 | Ende | Hof\nPAUL: ${'Und so weiter. ' * 40}',
        );
        final pages = ScriptPages.of(source, format);
        expect(pages.count, before > 25 ? 2 : anyOf(1, 2));
        final page = pages.pageOfScene('s2');
        headings.add(page);
        final lines = pages.sheets[page - 1].lines;
        final at = lines.indexWhere((l) => l.text == 'Szene 2 · Ende');
        expect(lines.length, greaterThanOrEqualTo(at + 4), reason: '$before');
        if (pages.breaks.singleOrNull case final turn?) {
          if (page == 2) {
            expect(turn.sceneId, anyOf('s2', isNull));
            if (at == 0) {
              expect(turn, PageBreak(2, 'b${before + 1}', 0, 's2'));
            }
          } else {
            expect(turn.blockId, 'b${before + 1}');
            expect(turn.offset, greaterThan(0));
          }
        }
      }
      expect(headings, {1, 2});
    });

    test('follow the rules in any play and any type', () {
      for (var seed = 0; seed < 12; seed++) {
        final source = inventedPlay(250, seed: seed);
        final blocks = {for (final b in source.blocks) b.id: b};
        for (final format in _formats) {
          final pages = ScriptPages.of(source, format);
          final reason = 'seed $seed, ${format.toJson()}';
          final height = (PageFormat.height - 2 * format.margin) * 72 / 25.4;
          expect(pages.sheets, hasLength(pages.count), reason: reason);
          expect(pages.breaks, hasLength(pages.count - 1), reason: reason);
          expect(pages.length.ceil(), pages.count, reason: reason);
          expect(
            source.scenes.fold(
              0.0,
              (sum, s) => sum + pages.lengthOfScene(s.id),
            ),
            closeTo(pages.length, 1e-6),
            reason: reason,
          );
          for (final (i, sheet) in pages.sheets.indexed) {
            expect(sheet.lines.first.top, 0);
            expect(
              sheet.lines.last.top + ScriptPages.lineOf(format),
              lessThanOrEqualTo(height + 1e-3),
              reason: reason,
            );
            if (i == 0) continue;
            final turn = pages.breaks[i - 1];
            expect(turn.page, i + 1);
            final first = sheet.lines.first;
            if (turn.sceneId case final sceneId?) {
              expect(first.kind, isNull);
              expect(pages.pageOfScene(sceneId), i + 1);
              if (turn.blockId == '') continue;
              expect(blocks[turn.blockId]!.text, isNotEmpty);
              continue;
            }
            // Nothing but the heading of a scene that is still empty ends a
            // page.
            final last = pages.sheets[i - 1].lines.last;
            expect(last.kind, isNotNull, reason: reason);
            final block = blocks[turn.blockId]!;
            expect(
              pages.pageOf(block.id),
              turn.offset == 0 ? i + 1 : lessThanOrEqualTo(i),
            );
            expect(
              turn.offset == 0 ? first.text : block.text.substring(turn.offset),
              turn.offset == 0
                  ? contains(block.text.split(' ').first)
                  : startsWith(first.text),
              reason: reason,
            );
          }
        }
      }
    });

    test('are the same whatever was set before', () {
      var source = inventedPlay(400, seed: 3);
      final random = math.Random(5);
      for (var i = 0; i < 40; i++) {
        final at = random.nextInt(source.blocks.length);
        source = ScriptSource(
          productionId: 'p',
          roles: [
            for (final r in source.roles)
              i == 20 && r.id == 'WIRT' ? r.copyWith(name: 'DIE WIRTIN') : r,
          ],
          scenes: source.scenes,
          blocks: [
            for (final (j, b) in source.blocks.indexed)
              if (j == at)
                b.copyWith(text: _text(random, random.nextInt(90)))
              else
                b,
          ],
        );
        final format = _formats[i % 2];
        final pages = ScriptPages.of(source, format);
        final anew = ScriptPages.of(
          ScriptSource.fromJson(source.toJson()),
          format,
        );
        expect(pages.length, anew.length);
        expect(pages.breaks, anew.breaks);
      }
      expect(
        _lines(ScriptPages.of(source, format)).join('\n'),
        contains('DIE WIRTIN: '),
      );
    });

    test('follow the scenes, even if the lines do not', () {
      final source = readPlay(busPlay);
      final mixed = ScriptSource(
        productionId: 'p',
        roles: source.roles,
        scenes: source.scenes,
        blocks: [
          for (final scene in source.scenes.reversed)
            for (final b in source.blocks)
              if (b.sceneId == scene.id) b,
        ],
      );
      expect(
        _lines(ScriptPages.of(mixed, format)),
        _lines(ScriptPages.of(source, format)),
      );
    });

    test('name a cue as the editor does', () {
      for (final kind in lineKinds) {
        expect(cueLabel(kind), kind.isCue ? kind.label.toUpperCase() : '');
      }
    });
  });

  group('the printout', () {
    /// What is set in the standard typefaces, page by page.
    List<String> textOf(Uint8List file) {
      final plain = latin1.decode(file), pages = <String>[];
      final stream = RegExp(r'/Filter\s*/FlateDecode[^>]*>>\s*stream\r?\n');
      final shown = RegExp(r'\[\(((?:[^\\)]|\\.)*)\)\]TJ');
      final signs = {
        for (var rune = 0x20; rune < 0x2200; rune++)
          if (PageType.winAnsi(rune) case final code?)
            if (rune < 0x100 || code >= 0x80 && code < 0xa0) code: rune,
      };
      for (final match in stream.allMatches(plain)) {
        final end = plain.indexOf('endstream', match.end);
        final String text;
        try {
          text = latin1.decode(
            ZLibDecoder().convert(file.sublist(match.end, end)),
          );
        } on FormatException {
          continue;
        }
        if (!text.contains(']TJ ET')) continue;
        pages.add(
          shown
              .allMatches(text)
              .map(
                (m) => m[1]!.replaceAllMapped(RegExp(r'\\(.)'), (e) => e[1]!),
              )
              .map(
                (t) => String.fromCharCodes(t.codeUnits.map((c) => signs[c]!)),
              )
              .join(),
        );
      }
      return pages;
    }

    String tight(String text) => text.replaceAll(RegExp(r'\s+'), '');

    Future<Uint8List> print(
      ScriptSource source,
      PageFormat format, {
      bool withCues = true,
    }) => buildPrintout(
      PrintJob(
        kind: PrintKind.manuscript,
        title: 'Der letzte Bus',
        played: source.played,
        format: format,
        withCues: withCues,
      ),
    );

    test('has the pages that were counted, word for word', () async {
      final plays = {
        'der Bus': readPlay(busPlay),
        'ein kurzes': _scene(['MARTA: Ja.']),
        'ein mittleres': inventedPlay(300, seed: 2),
        'eine lange Zeile': _scene([
          'MARTA: ${_words * 90}',
          '(${_words * 9})',
        ]),
      };
      for (final MapEntry(key: name, value: source) in plays.entries) {
        for (final format in _formats) {
          final pages = ScriptPages.of(source, format);
          final file = textOf(await print(source, format));
          final reason = '$name, ${format.toJson()}';
          final front = file.length - pages.count;
          expect(front, inInclusiveRange(2, 3), reason: reason);
          // Only the text is set in the type of the author.
          expect(file.take(front).join(), '', reason: reason);
          expect(
            [for (final page in file.skip(front)) tight(page)],
            [
              for (final sheet in pages.sheets)
                tight(sheet.lines.map((l) => l.text).join()),
            ],
            reason: reason,
          );
        }
      }
    });

    test('has them with every gap between the paragraphs', () async {
      final source = inventedPlay(400, seed: 9);
      final counts = <int>[];
      for (final gap in ParagraphGap.values) {
        final chosen = format.copyWith(gap: gap);
        final pages = ScriptPages.of(source, chosen);
        final file = textOf(await print(source, chosen));
        final text = [
          for (final page in file)
            if (page.isNotEmpty) tight(page),
        ];
        expect(text, hasLength(pages.count), reason: gap.name);
        expect(text, [
          for (final sheet in pages.sheets)
            tight(sheet.lines.map((l) => l.text).join()),
        ], reason: gap.name);
        counts.add(text.length);
      }
      expect(counts, [...counts]..sort());
      expect(counts.toSet(), hasLength(3));
    });

    test('of a long play has them as well, and soon', () async {
      final source = inventedPlay(3000);
      final pages = ScriptPages.of(source, format);
      final watch = Stopwatch()..start();
      final file = await print(source, format);
      debugPrint(
        'PDF mit ${pages.count} Seiten in ${watch.elapsedMilliseconds} ms',
      );
      final text = textOf(file);
      expect(
        [for (final page in text.skip(text.length - pages.count)) tight(page)],
        [
          for (final sheet in pages.sheets)
            tight(sheet.lines.map((l) => l.text).join()),
        ],
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 30)));
    });

    test('without cues has the pages of the play without them', () async {
      final source = inventedPlay(300, seed: 4);
      final bare = ScriptSource(
        productionId: 'p',
        roles: source.roles,
        scenes: source.scenes,
        blocks: [
          for (final b in source.blocks)
            if (!b.kind.isCue) b,
        ],
      );
      final text = textOf(await print(source, format, withCues: false));
      final count = text.where((t) => t.isNotEmpty).length;
      expect(count, ScriptPages.of(bare, format).count);
      expect(count, lessThan(ScriptPages.of(source, format).count));
      expect(text.join(), isNot(contains('LICHT: ')));
    });

    test('writes German quotes, dashes and signs of other fonts', () async {
      final source = _scene([
        'MARTA: „Schön“, sagte er – »ganz« … ‚so‘ für 5 €. (Mu\u0308ll)',
        'PAUL: 😀 中 Łódź → Привет 👨‍👩‍👧 (x\u0301) Ende',
      ]);
      for (final format in _formats) {
        final text = textOf(await print(source, format)).last;
        expect(
          tight(text),
          contains('MARTA:„Schön“,sagteer–»ganz«…‚so‘für5€.(Müll)PAUL:'),
          reason: '${format.toJson()}',
        );
        expect(text, contains('Ende'), reason: '${format.toJson()}');
      }
    });
  });

  test('a letter costs next to nothing in a long play', () {
    var source = inventedPlay(3000);
    final watch = Stopwatch()..start();
    ScriptPages.of(source, format);
    final first = watch.elapsedMicroseconds;
    final times = <int>[];
    const at = 1500;
    for (var i = 0; i < 300; i++) {
      final blocks = [...source.blocks];
      blocks[at] = blocks[at].copyWith(text: '${blocks[at].text}a');
      source = ScriptSource(
        productionId: 'p',
        roles: source.roles,
        scenes: source.scenes,
        blocks: blocks,
      );
      watch.reset();
      ScriptPages.of(source, format);
      times.add(watch.elapsedMicroseconds);
    }
    times.sort();
    final typed = times[times.length ~/ 2];
    debugPrint('3.000 Zeilen: zuerst $first µs, je Zeichen $typed µs');
    // Far less than a millisecond on its own; a busy machine takes longer.
    expect(typed, lessThan(8000));
    expect(
      ScriptPages.of(source, format),
      same(ScriptPages.of(source, format)),
    );
  });

  group('the format of this person', () {
    const chosen = PageFormat(
      font: PageFont.serif,
      size: 12,
      lineHeight: 1.5,
      gap: ParagraphGap.line,
    );
    Future<PageFormat> stored() async {
      final store = PageFormatStore();
      await store.loaded;
      addTearDown(store.dispose);
      return store.value;
    }

    test('is that of a new document until something is chosen', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await stored(), const PageFormat());
    });

    test('is remembered', () async {
      SharedPreferences.setMockInitialValues({});
      final store = PageFormatStore();
      await store.loaded;
      var told = 0;
      store.addListener(() => told++);
      store.value = chosen.copyWith(size: 14);
      store.value = chosen;
      expect(store.value, chosen);
      expect(told, 2);
      await pumpEventQueue();
      expect(await stored(), chosen);
      store.dispose();
      store.value = const PageFormat();
      await pumpEventQueue();
      expect(await stored(), chosen);
    });

    test('has the small gap where it was kept before there was one', () async {
      SharedPreferences.setMockInitialValues({
        PageFormatStore.key:
            '{"font":"serif","size":12,"lineHeight":1.5,"margin":20}',
      });
      final old = await stored();
      expect(old.gap, ParagraphGap.small);
      expect(
        old,
        const PageFormat(
          font: PageFont.serif,
          size: 12,
          lineHeight: 1.5,
          margin: 20,
        ),
      );
      SharedPreferences.setMockInitialValues({
        PageFormatStore.key: '{"gap":"riesig"}',
      });
      expect(await stored(), const PageFormat());
    });

    test('tells its gaps apart', () {
      for (final gap in ParagraphGap.values) {
        final one = PageFormat(gap: gap);
        expect(PageFormat.fromJson(one.toJson()), one);
        expect(one.copyWith(size: 12).gap, gap);
        for (final other in ParagraphGap.values) {
          expect(one == PageFormat(gap: other), gap == other);
        }
      }
    });

    test('is not undone by what is still being read', () async {
      SharedPreferences.setMockInitialValues({
        PageFormatStore.key: jsonEncode(const PageFormat(size: 9).toJson()),
      });
      final store = PageFormatStore()..value = chosen;
      await store.loaded;
      expect(store.value, chosen);
      await pumpEventQueue();
      expect(await stored(), chosen);
      store.dispose();
    });

    test('is the usual one where the stored one makes no sense', () async {
      for (final text in ['', '{', '[]', '7', 'null', '{"font": 3}']) {
        SharedPreferences.setMockInitialValues({PageFormatStore.key: text});
        expect(await stored(), const PageFormat(), reason: text);
      }
      SharedPreferences.setMockInitialValues({PageFormatStore.key: 11});
      expect(await stored(), const PageFormat());
      SharedPreferences.setMockInitialValues({
        PageFormatStore.key: '{"font":"mono","size":900,"margin":"weit"}',
      });
      expect(await stored(), const PageFormat(font: PageFont.mono, size: 16));
      final store = PageFormatStore(
        loadPreferences: () async => throw StateError('kein Speicher'),
      );
      await store.loaded;
      store.value = chosen;
      await pumpEventQueue();
      expect(store.value, chosen);
      store.dispose();
    });
  });
}
