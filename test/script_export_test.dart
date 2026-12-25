import 'dart:convert';
import 'dart:io' show File, Platform;
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/export/export_docx.dart';
import 'package:theater_app/features/script_editor/domain/export/export_text.dart';
import 'package:theater_app/features/script_editor/domain/export/script_export.dart';
import 'package:theater_app/features/script_editor/domain/planning/page_format.dart';
import 'package:theater_app/features/script_editor/domain/planning/page_layout.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_parser.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_book.dart';
import 'package:theater_app/features/script_editor/domain/story/story_dossier.dart';

import 'script_editor_planning_fixture.dart';
import 'story_fixture.dart' show storyEditor;

final _day = DateTime(2026, 12, 25, 10);

/// The parts of a Word document by their names.
Map<String, String> partsOf(List<int> file) => {
  for (final part in ZipDecoder().decodeBytes(file))
    part.name: utf8.decode(part.content),
};

/// What Word puts on the clipboard: a line for each paragraph, and its own
/// sign, or in other programs a plain one, for a break within.
String copied(List<int> file, {String within = '\u000B'}) {
  final body = partsOf(file)['word/document.xml']!;
  return [
    for (final paragraph in RegExp('<w:p>(.*?)</w:p>').allMatches(body))
      [
        for (final m in RegExp(
          '<w:t [^>]*>([^<]*)</w:t>|<w:br/>|<w:tab/>',
        ).allMatches(paragraph[1]!))
          switch (m[0]) {
            '<w:br/>' => within,
            '<w:tab/>' => '\t',
            _ =>
              m[1]!
                  .replaceAll('&lt;', '<')
                  .replaceAll('&gt;', '>')
                  .replaceAll('&quot;', '"')
                  .replaceAll('&amp;', '&'),
          },
      ].join(),
  ].join('\n');
}

/// The text of [source] as it is pasted from each kind of file.
Map<String, String> pasted(
  ScriptSource source, {
  bool aside = false,
  StoryDossier? dossier,
}) {
  ScriptExport export(ExportFormat format) => exportScript(
    source,
    format: format,
    title: 'Sommerstück',
    subtitle: 'Ein Abend: in vier Bildern',
    day: _day,
    aside: aside,
    dossier: dossier,
  );
  final word = wordDocumentOf(export(ExportFormat.word), const PageFormat());
  return {
    'Word': copied(word),
    'Word, einfache Umbrüche': copied(word, within: '\n'),
    'Word, Windows': copied(word).replaceAll('\n', '\r\n'),
    'Markdown': markdownOf(export(ExportFormat.markdown)),
    'Text': plainTextOf(export(ExportFormat.text)),
  };
}

String _tidy(String text) =>
    text.trim().split('\n').map((l) => l.trimRight()).join('\n');

/// Everything that has to survive, line by line.
List<String> contentOf(ScriptSource source, {bool parked = false}) {
  final names = {for (final r in source.roles) r.id: roleName(r.name)};
  return [
    for (final r in source.roles)
      '${roleName(r.name)} = ${_tidy(r.description)}',
    for (final s in source.scenes)
      if (parked || !s.parked) ...[
        '#${s.parked ? '-' : ''} ${s.number} | ${s.title} | ${s.setting}',
        for (final b in source.blocks)
          if (b.sceneId == s.id && b.text.trim().isNotEmpty)
            '${b.kind.name} ${b.roles.map((r) => names[r]).join('+')}: '
                '${_tidy(b.text)}',
      ],
  ];
}

ScriptSource _asSource(ParsedScript parsed) => ScriptSource(
  productionId: 'x',
  roles: [
    for (final r in parsed.cast)
      SourceRole(id: r.name, name: r.name, description: r.description),
    for (final name in parsed.roles)
      if (!parsed.cast.any((r) => r.name == name))
        SourceRole(id: name, name: name),
  ],
  scenes: parsed.scenes,
  blocks: parsed.blocks,
);

void expectSurvives(ScriptSource source, {bool aside = false}) {
  final all = pasted(source, aside: aside);
  for (final MapEntry(key: format, value: text) in all.entries) {
    final parsed = parseScript(text);
    expect(
      contentOf(_asSource(parsed), parked: aside),
      contentOf(source, parked: aside),
      reason: format,
    );
    expect(parsed.unclear, isEmpty, reason: format);
  }
}

ScriptSource _play(
  List<SourceBlock> blocks, {
  List<SourceRole>? roles,
  List<SourceScene>? scenes,
}) => ScriptSource(
  productionId: 'x',
  roles:
      roles ??
      const [
        SourceRole(id: 'm', name: 'MARTA'),
        SourceRole(id: 'p', name: 'PAUL'),
      ],
  scenes:
      scenes ?? const [SourceScene(id: 's', number: '1', title: 'Der Aushang')],
  blocks: blocks,
);

int _count = 0;
SourceBlock _line(
  String text, {
  BlockKind kind = BlockKind.dialogue,
  List<String>? roles,
  String scene = 's',
}) => SourceBlock(
  id: 'b${_count++}',
  sceneId: scene,
  kind: kind,
  roles: kind == BlockKind.dialogue ? roles ?? const ['m'] : const [],
  text: text,
);

void main() {
  group('comes back whole:', () {
    test('the bus play, with what lies in the store', () {
      final source = readPlay(busPlay);
      expectSurvives(source);
      expectSurvives(source, aside: true);
    });

    test('a long play', () {
      final source = longPlay(3000);
      final watch = Stopwatch()..start();
      expectSurvives(source);
      // Five files written and read; a second on their own.
      expect(watch.elapsed, lessThan(const Duration(seconds: 40)));
    });

    test('speeches that look like something else', () {
      expectSurvives(
        _play([
          for (final text in [
            'Ich sage nur: komm!',
            'PAUL: sagt er immer.',
            'Szene 3 – Der Streit',
            'Licht: aus!',
            'NEIN',
            '12',
            '(leise) Komm. (geht)',
            '(lacht)',
            '[winkt]',
            '**laut** und *leise*, _so_ `oder` #1 <so> [da](dort) ~~nie~~',
            r'Ein \ und \\ und \* am Ende \',
            '&amp; & &lt; "so" \'da\'',
            '# keine Überschrift',
            '- kein Punkt',
            'Zwei  Leerzeichen\tund ein Tabulator',
            '– Gedankenstrich – mittendrin',
            'Personen',
            'Ablage',
            'Akt 2 – Pause',
            'Ort und Zeit: egal',
            'geht weiter…',
            'Schluss-',
          ])
            _line(text),
        ]),
      );
    });

    test('speeches over several lines, like a song', () {
      expectSurvives(
        _play([
          _line('Ein Lied:\nDer Mond ist rund,\n  die Nacht ist blau.'),
          _line('Und dann?\n\nNichts.\n\n\nGar nichts.', roles: ['p']),
          _line('Erst so\n(lacht)\nPAUL: dann so\nLICHT: aus\nSzene 5\n12'),
          _line('Merke\nMarta geht ab.\nund weiter\\\nso'),
          _line('Der Vorhang fällt.\nLangsam.', kind: BlockKind.direction),
          _line('Blau\nErst links\n\n3: rechts', kind: BlockKind.lighting),
          _line('Ende.'),
        ]),
      );
    });

    test('directions and cues of all kinds', () {
      expectSurvives(
        _play([
          for (final text in [
            'Marta geht ab.',
            'leise',
            'Musik: leise, dann laut',
            'Licht aus',
            'eine Klammer ) zu viel',
            'eine ( offen',
            '(zögert) und geht (schnell) ab',
            'MARTA: stumm',
            'Szene 4 beginnt',
            '- 7 -',
            '*Sternchen*',
          ])
            _line(text, kind: BlockKind.direction),
          for (final kind in BlockKind.values)
            if (kind != BlockKind.dialogue)
              for (final text in ['Blackout', '12: hell', '(kurz)', 'a – b: c'])
                if (kind != BlockKind.direction || text != '(kurz)')
                  _line(text, kind: kind),
        ]),
      );
      // Brackets that were written along are the same direction.
      for (final text in pasted(
        _play([_line('(Marta geht ab.)', kind: BlockKind.direction)]),
      ).values) {
        final [block] = parseScript(text).blocks;
        expect(block.kind, BlockKind.direction);
        expect(block.text, 'Marta geht ab.');
        expect(text, isNot(contains('((')));
      }
    });

    test('names of all kinds, alone and together', () {
      final names = [
        'KÖNIG (JUNG)',
        'KÖNIG',
        'KÖNIG (ALT) [GEIST]',
        'HINZ UND KUNZ',
        'MARTA, DIE WIRTIN',
        'DJ: MAX',
        'DJ',
        '1. BÜRGER',
        'TON',
        'REGIE',
        'SZENE 3',
        'PROLOG',
        '😀 KASPER',
        'SEHR LANGER NAME MIT VIELEN WÖRTERN UND TEILEN',
        '*STERN* & _STRICH_',
        'O’NEIL/SMITH + SOHN',
        'STRASSE 5',
        'X',
      ];
      expectSurvives(
        _play(
          roles: [
            for (final (i, name) in names.indexed)
              SourceRole(
                id: 'r$i',
                name: name,
                description: switch (i % 4) {
                  0 => 'Wirtin – mit Herz: und Verstand (55)',
                  1 => 'Zwei Sätze.\nIn zwei Zeilen.',
                  _ => '',
                },
              ),
          ],
          [
            for (final i in names.indexed.map((e) => e.$1)) ...[
              _line('Ja: ich.', roles: ['r$i']),
              _line(
                'Wir.',
                roles: {'r$i', 'r${(i + 5) % names.length}', 'r1'}.toList(),
              ),
            ],
            _line('Möwen', kind: BlockKind.audio),
            _line('Musik: laut', kind: BlockKind.direction),
            _line('Noch niemand.', roles: const []),
          ],
        ),
      );
    });

    test('scenes of all kinds, also empty ones', () {
      final long = 'Ein sehr langer Titel, der einfach nicht enden will, ' * 4;
      final scenes = [
        for (final (i, (number, title, setting)) in [
          ('1', 'Am Hafen', 'Steg, früher Morgen'),
          ('2', '', ''),
          ('10', 'Vorher', 'Nacht'),
          ('10.5', 'Dazwischen: ein Traum', 'nirgends – oder überall'),
          ('10.55', '(im Schlaf)', ''),
          ('3a', 'Mit Buchstabe', ''),
          ('3 b', 'Mit Lücke', ''),
          ('B', 'Nur ein Buchstabe', ''),
          ('Prolog', 'Vor dem Vorhang', 'MARTA: allein'),
          ('Epilog', '', 'LICHT: aus'),
          ('', 'Ohne Nummer', ''),
          ('', '', ''),
          ('4', '– Strich –', ''),
          ('5', long.trim(), long.trim()),
          ('6', 'Prolog', ''),
          ('7', '*Stern* & 😀', '_Hof_'),
        ].indexed)
          SourceScene(
            id: 's$i',
            number: number,
            title: title,
            setting: setting,
          ),
      ];
      expectSurvives(
        _play(scenes: scenes, [
          for (final (i, scene) in scenes.indexed)
            if (i % 3 != 1) _line('Text in $i.', scene: scene.id),
        ]),
      );
      expectSurvives(_play(scenes: scenes, const []));
    });

    test('whatever somebody writes', () {
      final random = Random(23);
      const words = [
        'Marta', 'PAUL', 'Licht', 'aus', 'geht', 'ab', 'Szene', '3', '10.5', //
        'Müll',
        'Straße',
        '😀',
        '👨‍👩‍👧',
        '(leise)',
        '(',
        ')',
        '[',
        ']',
        ':', //
        '–', '-', '*', '**', '_', '#', '>', r'\', '&', '&amp;', '<b>', '`', //
        '"', '…', '.', '!', 'TON:', 'Akt', 'Personen', '\n', '\n\n', '\t', //
        '\u00A0', '1.', 'REGIE:', 'und', ',', ';', '~', '|', '=',
      ];
      String some(int most, {bool line = false}) {
        final text = [
          for (var i = random.nextInt(most); i >= 0; i--)
            words[random.nextInt(words.length)],
        ].join(random.nextInt(4) == 0 ? '' : ' ');
        return line ? text.replaceAll(RegExp(r'[\n\t\u00A0]+'), ' ') : text;
      }

      String name(int i) {
        final text = some(4, line: true)
            .replaceAll('–', '')
            .replaceAll(' & ', ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        return roleName('$text ${String.fromCharCode(65 + i)}');
      }

      String flat(String text) => text.replaceAll(RegExp(r' +'), ' ').trim();
      for (var round = 0; round < 300; round++) {
        final roles = [
          for (var i = 0; i < 5; i++)
            SourceRole(
              id: 'r$i',
              name: name(i),
              description: random.nextBool() ? some(8).trim() : '',
            ),
        ];
        final scenes = [
          for (var i = 0; i < 4; i++)
            SourceScene(
              id: 's$i',
              number: '${i + 1}',
              title: flat(some(6, line: true)),
              setting: random.nextBool() ? flat(some(6, line: true)) : '',
            ),
        ];
        expectSurvives(
          _play(
            roles: roles,
            scenes: scenes,
            [
                  for (var i = 0; i < 24; i++)
                    _line(
                      // What stands in brackets as a whole comes back without.
                      switch (i % 3) {
                        1 => 'a ${some(9)} z',
                        _ => some(12),
                      },
                      scene: 's${i ~/ 6}',
                      roles: {
                        for (var n = random.nextInt(3); n >= 0; n--)
                          'r${random.nextInt(5)}',
                      }.toList(),
                      kind: switch (i % 3) {
                        0 => BlockKind.dialogue,
                        1 => BlockKind.direction,
                        _ =>
                          BlockKind.values[random.nextInt(
                            BlockKind.values.length,
                          )],
                      },
                    ),
                ]
                .where(
                  (b) => b.kind != BlockKind.direction || !_wrapped(b.text),
                )
                .toList(),
          ),
        );
      }
    });

    test('a single scene that was copied out of the file', () {
      final source = readPlay(busPlay);
      for (final text in pasted(source).values) {
        final from = text.indexOf('Szene 3'), to = text.indexOf('Szene 4');
        final parsed = parseScript(
          text.substring(from, to).replaceFirst(RegExp(r'[#\s]+$'), ''),
          roles: source.roles,
        );
        expect(parsed.roles, isEmpty);
        expect(parsed.scenes.single.title, 'An der Haltestelle');
        expect(parsed.scenes.single.setting, 'Landstraße, später Abend');
        expect(
          [for (final b in parsed.blocks) (b.kind, b.roles.join('+'), b.text)],
          [
            for (final b in source.blocks)
              if (b.sceneId == 's3') (b.kind, b.roles.join('+'), b.text),
          ],
        );
        expect(parsed.unclear, isEmpty);
      }
    });

    test('what somebody added in Word', () {
      final source = readPlay(busPlay);
      final text = pasted(source)['Word']!.replaceFirst(
        '\nSzene 3 ',
        '\nPETER: Wartet auf mich!\n(PETER steigt ein.)\nTON: Hupe\n'
            'Szene 2.5: Unterwegs\nMARTA (leise): Der schon wieder.\nSzene 3 ',
      );
      final parsed = parseScript(text, roles: source.roles);
      expect(parsed.roles, ['PETER']);
      expect(parsed.scenes[2].number, '2.5');
      expect(parsed.scenes[2].title, 'Unterwegs');
      expect(
        parsed.blocks.firstWhere((b) => b.sceneId == 'scene-3').text,
        '(leise) Der schon wieder.',
      );
      expect(parsed.blocks, hasLength(source.played.blocks.length + 4));
      expect(parsed.unclear, isEmpty);
    });

    test('the acts, which are not taken for lines', () {
      final editor = storyEditor(), source = editor.source;
      final acts = [
        for (final act in StoryBook.of(source).acts)
          if (source.scenes.any((s) => s.id == act.scene && !s.parked)) act,
      ];
      expect(acts, isNotEmpty);
      for (final text in pasted(source).values) {
        final parsed = parseScript(text);
        expect(parsed.acts, hasLength(acts.length));
        expect(parsed.scenes, hasLength(source.played.scenes.length));
        for (final (i, act) in acts.indexed) {
          final scene = parsed.scenes.firstWhere(
            (s) => s.id == parsed.acts[i].sceneId,
          );
          final its = source.scenes.firstWhere((s) => s.id == act.scene);
          expect(scene.title, its.title);
        }
        expect(parsed.unclear, isEmpty);
      }
    });
  });

  group('what is in the file', () {
    ScriptSource noted() {
      final play = readPlay(
        busPlay,
        notes: [
          SourceNote(
            id: 'n1',
            on: NoteTarget.block,
            target: 'b4',
            text: 'Pointe schärfen & kürzen\nOder streichen?',
            byName: 'Sam Beispiel',
            at: DateTime.utc(2026, 12, 23, 9),
          ),
          const SourceNote(
            id: 'n2',
            on: NoteTarget.scene,
            target: 's2',
            text: 'Tempo!',
            done: true,
          ),
          const SourceNote(
            id: 'n3',
            on: NoteTarget.role,
            target: 'KIND',
            text: 'Wie alt?',
          ),
          const SourceNote(
            id: 'n4',
            on: NoteTarget.block,
            target: 'weg',
            text: 'Gehört nirgends hin',
          ),
        ],
      );
      return play;
    }

    test('nothing that was not asked for', () {
      for (final text in pasted(noted()).values) {
        expect(text, contains('Sommerstück'));
        expect(text, contains('Ein Abend: in vier Bildern'));
        for (final secret in [
          'Pointe',
          'Tempo!',
          'Wie alt?',
          'Der Traum vom Zug',
          'Bahnhofslokal',
          // What happens in a scene is for those who write.
          'hat sich verfahren und gibt es nicht zu',
          'Stoffmappe',
        ]) {
          expect(text, isNot(contains(secret)));
        }
      }
    });

    test('the notes: in the margin of Word, else in a list', () {
      final all = pasted(noted(), aside: true);
      for (final format in ['Markdown', 'Text']) {
        for (final note in ['Pointe', 'Tempo!', 'Wie alt?', 'nirgends']) {
          expect(all[format], contains(note));
        }
      }
      expect(all['Word'], isNot(contains('Tempo!')));
      expect(all['Word'], contains('Gehört nirgends hin'));
      final parts = partsOf(
        wordDocumentOf(
          exportScript(
            noted(),
            format: ExportFormat.word,
            title: 'x',
            day: _day,
            aside: true,
          ),
          const PageFormat(),
        ),
      );
      final comments = parts['word/comments.xml']!;
      expect('<w:comment '.allMatches(comments), hasLength(3));
      expect(comments, contains('w:author="Sam Beispiel"'));
      expect(comments, contains('Pointe schärfen &amp; kürzen'));
      expect(comments, contains('Erledigt.'));
      final body = parts['word/document.xml']!;
      for (final mark in ['RangeStart', 'RangeEnd', 'Reference']) {
        expect('<w:comment$mark '.allMatches(body), hasLength(3));
      }
      // They do not come back into the play as lines.
      for (final text in all.values) {
        expect(
          parseScript(text).blocks,
          hasLength(readPlay(busPlay).blocks.length),
        );
      }
    });

    test('a note on a line that stays out is not lost', () {
      final source = noted();
      final export = exportScript(
        ScriptSource(
          productionId: 'x',
          roles: source.roles,
          scenes: source.scenes,
          blocks: source.blocks,
          notes: const [
            SourceNote(
              id: 'n',
              on: NoteTarget.block,
              target: 'b1',
              text: 'Zu hell',
            ),
          ],
        ),
        format: ExportFormat.word,
        title: 'x',
        cues: false,
        aside: true,
      );
      expect(export.lines.where((l) => l.style == ExportStyle.cue), isEmpty);
      expect(export.lines.last.text, startsWith('Zu hell'));
    });

    test('the dossier behind the play, without the wishes', () {
      final editor = storyEditor(), source = editor.source;
      final dossier = buildDossier(
        StoryBook.of(source),
        title: 'x',
        parts: DossierPart.values.toSet(),
        day: _day,
      );
      final all = pasted(source, dossier: dossier);
      final words = RegExp(r'[\p{L}\d]+', unicode: true);
      for (final MapEntry(key: format, value: text) in all.entries) {
        final got = words
            .allMatches(text.toLowerCase())
            .map((m) => m[0])
            .toSet();
        for (final said in dossier.texts.skip(2)) {
          for (final word in words.allMatches(said.toLowerCase())) {
            expect(got, contains(word[0]), reason: format);
          }
        }
        expect(text, contains('Vertraulich'));
        expect(text, isNot(contains(StoryDossier.wishLabel)));
        // None of it is taken for a part of the play.
        expect(
          parseScript(text).blocks,
          hasLength(
            source.played.blocks.where((b) => b.text.trim().isNotEmpty).length,
          ),
        );
      }
    });

    test('an empty play', () {
      const source = ScriptSource(productionId: 'x');
      for (final text in pasted(source).values) {
        expect(parseScript(text).blocks, isEmpty);
        expect(parseScript(text).scenes, isEmpty);
      }
    });
  });

  group('the Word document', () {
    Map<String, String> word(ScriptSource source, [PageFormat? format]) =>
        partsOf(
          wordDocumentOf(
            exportScript(
              source,
              format: ExportFormat.word,
              title: 'Sommerstück',
              day: _day,
            ),
            format ?? const PageFormat(),
          ),
        );

    test('has the pages somebody measures by', () {
      final parts = word(
        readPlay(busPlay),
        const PageFormat(
          font: PageFont.serif,
          size: 12.5,
          lineHeight: 1.5,
          margin: 20,
        ),
      );
      final body = parts['word/document.xml']!,
          styles = parts['word/styles.xml']!;
      expect('w:w="11906" w:h="16838"'.allMatches(body), hasLength(2));
      expect(body, contains('w:top="1134" w:right="1134"'));
      expect(styles, contains('w:ascii="Times New Roman"'));
      expect(styles, contains('<w:sz w:val="25"/>'));
      expect(styles, contains('w:line="360" w:lineRule="auto"'));
      expect(styles, contains('<w:lang w:val="de-DE"'));
      expect(parts['word/footer1.xml'], contains(' PAGE '));
      // The play begins on page 1, behind the cast.
      expect('<w:sectPr>'.allMatches(body), hasLength(2));
      expect('<w:pgNumType w:start="1"/>'.allMatches(body), hasLength(1));
    });

    for (final gap in ParagraphGap.values) {
      test('has the gaps of the pages, each on one side only: $gap', () {
        final format = PageFormat(gap: gap, size: 12);
        int twips(double points) => (points * 20).round();
        final between = twips(ScriptPages.gapOf(format));
        final above = twips(
          ScriptPages.gapOf(format) + ScriptPages.lineOf(format),
        );
        final source = storyEditor().source;
        final parts = partsOf(
          wordDocumentOf(
            exportScript(
              source,
              format: ExportFormat.word,
              title: 'x',
              day: _day,
              aside: true,
              dossier: buildDossier(
                StoryBook.of(source),
                title: 'x',
                parts: DossierPart.values.toSet(),
              ),
            ),
            format,
          ),
        );
        // Before and after, as far as [xml] says something about it.
        (int?, int?) spacing(String? xml) {
          final tag = RegExp('<w:spacing[^>]*>').stringMatch(xml ?? '') ?? '';
          int? of(String side) => int.tryParse(
            RegExp('w:$side="(\\d+)"').firstMatch(tag)?[1] ?? '',
          );
          return (of('before'), of('after'));
        }

        final styles = parts['word/styles.xml']!;
        final usual = spacing(
          RegExp('<w:pPrDefault>.*?</w:pPrDefault>').stringMatch(styles),
        );
        expect(usual, (0, between));
        final paragraphs = [
          for (final m in RegExp(
            '<w:p><w:pPr><w:pStyle w:val="([^"]+)"/>(.*?)</w:pPr>',
          ).allMatches(parts['word/document.xml']!))
            () {
              final own = spacing(m[2]!.replaceAll(RegExp('<w:sectPr.*'), ''));
              final style = spacing(
                RegExp(
                  '<w:style [^>]*w:styleId="${m[1]}">.*?</w:style>',
                ).stringMatch(styles),
              );
              return (
                style: m[1]!,
                turns: m[2]!.contains('pageBreakBefore'),
                before: own.$1 ?? style.$1 ?? usual.$1!,
                after: own.$2 ?? style.$2 ?? usual.$2!,
              );
            }(),
        ];
        expect(paragraphs, hasLength(greaterThan(100)));
        for (var i = 1; i < paragraphs.length; i++) {
          final last = paragraphs[i - 1], next = paragraphs[i];
          final reason = '${last.style} > ${next.style}';
          if (next.turns || last.style == 'Abschnitt') {
            expect(next.before, 0, reason: reason);
            continue;
          }
          if (next.style == 'Abschnitt') continue;
          expect(min(last.after, next.before), 0, reason: reason);
          expect(last.after + next.before, switch (next.style) {
            'Heading1' || 'Heading2' || 'Heading3' || 'Stoffmappe' => above,
            'Personenliste' => 2 * twips(ScriptPages.lineOf(format)),
            'OrtundZeit' => 0,
            'Vermerk' when last.style == 'Heading3' => 0,
            _ => between,
          }, reason: reason);
        }
      });
    }

    test('uses only styles there are, and refers to parts there are', () {
      final parts = word(storyEditor().source);
      final known = {
        for (final m in RegExp(
          'w:styleId="([^"]+)"',
        ).allMatches(parts['word/styles.xml']!))
          m[1],
      };
      final used = {
        for (final m in RegExp(
          '<w:[pr]Style w:val="([^"]+)"',
        ).allMatches(parts['word/document.xml']!))
          m[1],
      };
      expect(known, containsAll(used));
      expect(used, containsAll(['Heading1', 'Heading2', 'Sprechzeile', 'Cue']));
      for (final m in RegExp(
        'Target="([^"]+)"',
      ).allMatches(parts['word/_rels/document.xml.rels']!)) {
        expect(parts, contains('word/${m[1]}'));
      }
    });

    test('holds nothing XML does not know', () {
      final parts = word(
        _play([
          _line(
            'Eins\u0000\u0007\u000b\u001f zwei\ufffe & <drei> \u0085 "vier"',
          ),
        ]),
      );
      final body = parts['word/document.xml']!;
      expect(
        RegExp('[\u0000-\u0008\u000b-\u001f\ufffe\uffff]').hasMatch(body),
        isFalse,
      );
      expect(body, contains('&amp; &lt;drei&gt;'));
    });
  });

  test('the file is named so that every system takes it', () {
    String name(String title, [ExportFormat format = ExportFormat.word]) =>
        ScriptExport(title: title, day: _day, lines: const []).fileName(format);
    expect(name('Sommerstück'), 'Sommerstück 2026-12-25.docx');
    expect(
      name('Wer? Wie: "Was"/Warum', ExportFormat.markdown),
      'Wer Wie Was Warum 2026-12-25.md',
    );
    expect(name('  ..  ', ExportFormat.text), 'Drehbuch 2026-12-25.txt');
    expect(name('CON'), 'CON 2026-12-25.docx');
    final long = name('Sehr langer Titel 😀 ' * 30);
    expect(utf8.encode(long).length, lessThan(255));
    expect(long, endsWith(' 2026-12-25.docx'));
  });

  test('files to look at', () {
    // With `$EXPORT_FILES` they are kept there.
    final dir = Platform.environment['EXPORT_FILES'] ?? '';
    if (dir.isEmpty) return;
    final plain = storyEditor().source;
    final source = ScriptSource(
      productionId: plain.productionId,
      roles: plain.roles,
      scenes: plain.scenes,
      blocks: plain.blocks,
      cards: plain.cards,
      notes: [
        SourceNote(
          id: 'n1',
          on: NoteTarget.block,
          target: plain.blocks[2].id,
          text: 'Pointe schärfen & kürzen\nOder streichen?',
          byName: 'Sam Beispiel',
          at: DateTime.utc(2026, 12, 23, 9),
        ),
        SourceNote(
          id: 'n2',
          on: NoteTarget.scene,
          target: plain.scenes[1].id,
          text: 'Tempo!',
          byName: 'Kim Muster',
          done: true,
        ),
      ],
    );
    final dossier = buildDossier(
      StoryBook.of(source),
      title: 'x',
      parts: DossierPart.values.toSet(),
      day: _day,
    );
    for (final format in ExportFormat.values) {
      for (final (suffix, aside, story) in [
        ('', false, null),
        (' mit allem', true, dossier),
      ]) {
        final export = exportScript(
          source,
          format: format,
          title: 'Der letzte Bus$suffix',
          subtitle: 'Ein Ausflug in sechs Szenen',
          day: _day,
          aside: aside,
          dossier: story,
        );
        final bytes = switch (format) {
          ExportFormat.word => wordDocumentOf(export, const PageFormat()),
          ExportFormat.markdown => utf8.encode(markdownOf(export)),
          ExportFormat.text => utf8.encode(plainTextOf(export)),
        };
        File('$dir/${export.fileName(format)}')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(bytes);
      }
    }
  });
}

bool _wrapped(String text) =>
    text.trim().startsWith('(') || text.trim().startsWith('[');
