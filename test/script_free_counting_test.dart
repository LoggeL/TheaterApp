import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/export/export_docx.dart';
import 'package:theater_app/features/script_editor/domain/export/export_text.dart';
import 'package:theater_app/features/script_editor/domain/export/script_export.dart';
import 'package:theater_app/features/script_editor/domain/free/free_lines.dart';
import 'package:theater_app/features/script_editor/domain/free/free_text.dart';
import 'package:theater_app/features/script_editor/domain/planning/page_format.dart';
import 'package:theater_app/features/script_editor/domain/planning/page_layout.dart';
import 'package:theater_app/features/script_editor/domain/planning/scene_plan.dart';
import 'package:theater_app/features/script_editor/domain/planning/script_timeline.dart';
import 'package:theater_app/features/script_editor/domain/script_checks.dart';
import 'package:theater_app/features/script_editor/domain/script_mentions.dart';
import 'package:theater_app/features/script_editor/domain/script_parser.dart';
import 'package:theater_app/features/script_editor/domain/script_search.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/script_statistics.dart';
import 'package:theater_app/features/script_editor/domain/story/story_book.dart';
import 'package:theater_app/features/script_editor/domain/story/story_progress.dart';
import 'package:theater_app/features/script_editor/domain/story/story_search.dart';

import 'script_editor_session_fixture.dart';
import 'script_editor_speed_test.dart' show longPlay;

/// [source] with [draft] as the free text of [sceneId].
ScriptSource free(ScriptSource source, String sceneId, String draft) =>
    ScriptSource(
      productionId: source.productionId,
      roles: source.roles,
      scenes: [
        for (final s in source.scenes)
          s.id == sceneId ? s.copyWith(draft: draft) : s,
      ],
      blocks: source.blocks,
      notes: source.notes,
      cards: source.cards,
    );

void main() {
  const format = PageFormat();
  final tea = teaPlay();

  test('Frei geschrieben zählt eine Szene wie vorher in Zeilen', () {
    for (final play in [tea, longPlay(400)]) {
      var all = play;
      for (final scene in play.scenes) {
        all = free(all, scene.id, freeTextOf(play, scene.id));
      }
      final before = ScriptStatistics.of(play), now = ScriptStatistics.of(all);
      expect(
        (now.lines, now.words, now.duration),
        (before.lines, before.words, before.duration),
      );
      for (final (i, scene) in now.scenes.indexed) {
        expect(scene.linesByRole, before.scenes[i].linesByRole);
      }
      final pages = ScriptPages.of(all, format);
      final set = ScriptPages.of(play, format);
      expect(pages.count, set.count);
      final plan = ScenePlan.of(all), cards = ScenePlan.of(play);
      expect(plan.duration, cards.duration);
      expect(
        [for (final c in plan.played) (c.lines, c.words, c.roles.length)],
        [for (final c in cards.played) (c.lines, c.words, c.roles.length)],
      );
      expect(
        ScriptTimeline.of(asWritten(all)).total,
        ScriptTimeline.of(play).total,
      );
    }
  });

  test('Was darunter liegt, zählt nicht', () {
    final play = free(tea, 's2', 'Ein stiller Morgen, niemand sagt etwas.');
    final scene = ScriptStatistics.of(play).scenes[1];
    expect((scene.lines, scene.words), (1, 6));
    expect(scene.linesByRole, isEmpty);
    expect(
      ScenePlan.of(
        free(tea, 's3', 'Ida lächelt.'),
      ).played.last.planned.single.id,
      'ida',
    );
  });

  test('Wer spricht, steht in der Zeile, darüber oder zu zweit davor', () {
    const text =
        'IDA: Komm rein.\n'
        'OTTO\n'
        '(lacht)\n'
        'Gern.\n'
        'Und wie.\n'
        '\n'
        'Er setzt sich.\n'
        '(Pause.\n'
        'Lange.)\n'
        'Ida und Otto: Tee?\n'
        'LICHT: blau\n'
        '(Ton: Regen)\n'
        'KLARA: Ich auch.\n'
        'Ergebnis: alles gut.\n'
        '  otto (leise): Nein.\n'
        '\u00a0Doch.';
    final lines = freeLinesOf(
      tea.scenes.first.copyWith(draft: text),
      tea.roles,
    );
    expect(
      [for (final l in lines) '${l.kind.name} ${l.roles} ${saidIn(l)}'],
      [
        'dialogue [ida] Komm rein.',
        'dialogue [otto] ',
        'direction [] (lacht)',
        'dialogue [otto] Gern.',
        'dialogue [otto] Und wie.',
        'dialogue [] Er setzt sich.',
        'direction [] (Pause.',
        'direction [] Lange.)',
        'dialogue [ida, otto] Tee?',
        'lighting [] LICHT: blau',
        'audio [] (Ton: Regen)',
        'dialogue [] Ich auch.',
        'dialogue [] Ergebnis: alles gut.',
        'dialogue [otto] Nein.\n\u00a0Doch.',
      ],
    );
    for (final line in lines) {
      expect(text.substring(line.start), startsWith(line.text));
    }
  });

  test('Seiten: wo man im freien Text ist, und wo eine beginnt', () {
    final text = [
      for (var i = 0; i < 300; i++)
        'IDA: Satz Nummer $i, und er ist nicht kurz.',
    ].join('\n');
    final pages = ScriptPages.of(free(tea, 's2', text), format);
    expect(pages.count, greaterThan(3));
    expect(pages.pageOf('b5'), 0, reason: 'liegt darunter');
    expect(pages.pageOf('b2'), 1);
    expect(pages.pageInDraft('s2', 0), pages.pageOfScene('s2'));
    expect(pages.pageInDraft('s2', text.length), pages.count);
    expect(pages.pageInDraft('s1', 0), 0);
    for (final at in pages.breaks) {
      final place = pages.inDraft(at)!;
      expect(place.sceneId, 's2');
      expect(pages.pageInDraft('s2', place.offset), at.page);
      expect(pages.pageInDraft('s2', place.offset - 1), at.page - 1);
    }
    // One paragraph over several pages.
    final long = ScriptPages.of(
      free(tea, 's2', 'Regen und Wind. ' * 900),
      format,
    );
    expect(long.count, greaterThan(3));
    for (final at in long.breaks) {
      final place = long.inDraft(at)!;
      expect(place.offset, greaterThan(0));
      expect(long.pageInDraft('s2', place.offset), at.page);
      expect(long.pageInDraft('s2', place.offset - 1), at.page - 1);
    }
  });

  test('Prüfung: nicht leer, keine Hinweise zu Zeilen, Rollen kommen vor', () {
    final odd = ScriptSource(
      productionId: 'tee',
      roles: [
        ...tea.roles,
        const SourceRole(id: 'x', name: 'KLARA'),
        const SourceRole(id: 'y', name: 'BERTA'),
      ],
      scenes: tea.scenes,
      blocks: [
        ...tea.blocks,
        const SourceBlock(id: 'n', sceneId: 's2', kind: BlockKind.dialogue),
        line('m', 's2', 'KLAAR geht ab.'),
      ],
    );
    List<ScriptIssueKind> kinds(ScriptSource source) => [
      for (final i in checkScript(source)) i.kind,
    ];
    expect(kinds(odd), [
      ScriptIssueKind.roleWithoutLines,
      ScriptIssueKind.roleWithoutLines,
      ScriptIssueKind.lineWithoutRole,
      ScriptIssueKind.emptyScene,
    ]);
    final play = free(free(odd, 's2', 'Klara kommt.'), 's3', 'Alle ab.');
    expect(kinds(play), [
      ScriptIssueKind.roleWithoutLines, // Gast
      ScriptIssueKind.roleWithoutLines, // Berta
    ]);
    expect(linesWithoutRole(odd), ['n']);
    expect(linesWithoutRole(play), isEmpty);
    expect(staleMentions(odd), hasLength(1));
    expect(staleMentions(play), isEmpty);
    expect(freeScenes(play).map((s) => s.id), ['s2', 's3']);
  });

  test('Der Stand des Stücks: die Szene ist geschrieben', () {
    final play = free(tea, 's3', 'IDA: Leb wohl.');
    final before = StoryProgress.of(StoryBook.of(tea));
    final now = StoryProgress.of(StoryBook.of(play));
    expect((before.written, now.written), (2, 3));
    expect(now.roles['ida']!.last, 2);
  });

  test('Die Suche von überall findet die Szene über ihren freien Text', () {
    final play = free(tea, 's3', 'Draußen blüht der Flieder.');
    final hit = searchStory(StoryBook.of(play), 'flieder').single;
    expect((hit.ref, hit.label), (sceneRef('s3'), 'Freier Text'));
    expect(hit.excerpt, contains('Flieder'));
  });

  group('Suchen und Ersetzen', () {
    const text = 'IDA: Der Tee ist weg.\n\n(Tee tropft.)\nKein Tee mehr.';

    testWidgets('findet im freien Text und nicht darunter', (tester) async {
      final editor = await tester.open(
        Device(ScriptServer(free(tea, 's1', text)), 'Leo'),
      );
      List<(String, String, int)> found(ScriptSearch search) => [
        for (final h in findInScript(editor.source, search))
          (h.blockId, h.sceneId, h.start),
      ];
      const tee = ScriptSearch('Tee');
      expect(found(tee), [('', 's1', 9), ('', 's1', 24), ('', 's1', 42)]);
      expect(found(const ScriptSearch('Tee', spokenOnly: true)), hasLength(2));
      expect(found(const ScriptSearch('klopft')), [('b5', '', 3)]);

      final hits = findInScript(editor.source, tee);
      expect(replaceHit(editor, tee, hits[1], 'Kaffee'), isTrue);
      expect(editor.draft('s1').value, text.replaceFirst('(Tee', '(Kaffee'));
      expect(replaceHit(editor, tee, hits[2], 'Kaffee'), isFalse);
      expect(replaceInScript(editor, tee, 'Milch'), 2);
      expect(
        editor.draft('s1').value,
        'IDA: Der Milch ist weg.\n\n(Kaffee tropft.)\nKein Milch mehr.',
      );
      expect(editor.block('b2').value!.text, 'Der Tee ist kalt.');
      editor.undo();
      editor.undo();
      expect(editor.draft('s1').value, text);
      await tester.close(editor);
    });

    testWidgets('eine umbenannte Rolle heißt auch dort so', (tester) async {
      final editor = await tester.open(
        Device(
          ScriptServer(
            free(
              tea,
              's1',
              'IDA: Ich bin Ida.\n(Ida und Otto gehen.)\nOTTO: Ja.',
            ),
          ),
          'Leo',
        ),
      );
      expect(editor.renameRole('ida', 'Eva'), 2);
      expect(
        editor.draft('s1').value,
        'EVA: Ich bin Ida.\n(Eva und Otto gehen.)\nOTTO: Ja.',
      );
      editor.undo();
      expect(editor.draft('s1').value, startsWith('IDA: Ich'));
      await tester.close(editor);
    });
  });

  group('Als Datei', () {
    final play = free(
      tea,
      's2',
      'IDA\nWer klopft da?\n\nGAST: Ich.\nOTTO: *Wer?*\n\u00a0Na gut.\n\n(Er öffnet.)',
    );
    ScriptExport export(ExportFormat format) =>
        exportScript(play, format: format, title: 'Tee', day: DateTime(2026));

    test('Text steht da, wie er geschrieben ist, und wird wieder gelesen', () {
      final text = plainTextOf(export(ExportFormat.text));
      expect(
        text,
        contains(
          'IDA\nWer klopft da?\n\nGAST: Ich.\nOTTO: *Wer?*\n\u00a0Na gut.\n\n(Er öffnet.)',
        ),
      );
      expect(text, isNot(contains('Störe ich?')));
      final read = parseScript(text);
      expect(
        [
          for (final b in read.blocks)
            if (b.sceneId == read.scenes[1].id) '${b.roles.join()}|${b.text}',
        ],
        [
          'IDA|Wer klopft da?',
          'GAST|Ich.',
          'OTTO|*Wer?*\nNa gut.',
          '|Er öffnet.',
        ],
      );
    });

    test('Markdown und Word', () {
      final marked = markdownOf(export(ExportFormat.markdown));
      expect(marked, contains('IDA\\\nWer klopft da?\n\nGAST: Ich.\\\nOTTO: '));
      expect(marked, contains(r'\*Wer?\*'));
      final read = parseScript(marked);
      expect(
        read.blocks.where((b) => b.roles.contains('OTTO')).last.text,
        '*Wer?*\nNa gut.',
      );
      expect(
        wordDocumentOf(export(ExportFormat.word), format).length,
        greaterThan(500),
      );
    });
  });
}
