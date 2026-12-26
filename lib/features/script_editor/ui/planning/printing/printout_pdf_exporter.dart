import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart' show Brightness, Color;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../../../app/theme/stage_theme.dart';
import '../../../../../shared/format.dart';
import '../../../../scripts/domain/cue_category.dart';
import '../../../../scripts/domain/cue_list.dart';
import '../../../domain/free/free_lines.dart';
import '../../../domain/planning/ensemble_plan.dart';
import '../../../domain/planning/ensemble_words.dart';
import '../../../domain/planning/page_layout.dart';
import '../../../domain/planning/page_type.dart';
import '../../../domain/planning/printouts.dart';
import '../../../domain/planning/read_through.dart';
import '../../../domain/planning/scene_plan.dart';
import '../../../domain/planning/script_timeline.dart';
import '../../../domain/script_source.dart';
import '../../../domain/story/story_dossier.dart';
import '../../line_look.dart';
import 'manuscript_type.dart';
import 'print_job.dart';
import 'typesetter.dart';

part 'ensemble_printout.dart';

/// Sets [job] and opens the print dialog of the system.
Future<void> printJob(PrintJob job) async {
  final bytes = await buildPrintout(job);
  await Printing.layoutPdf(
    name: job.fileName,
    format: PdfPageFormat.a4,
    onLayout: (_) async => bytes,
  );
}

/// Sets [job] and hands the file over: a download in browsers, elsewhere the
/// share sheet.
Future<void> saveJob(PrintJob job) async {
  await Printing.sharePdf(
    bytes: await buildPrintout(job),
    filename: job.fileName,
  );
}

Future<Uint8List> buildPrintout(PrintJob job) async {
  final played = job.played;
  final fonts = await PrintFonts.forText([
    job.title,
    job.subtitle,
    for (final r in played.roles) ...[r.name, r.actor],
    for (final s in played.scenes) ...[s.title, s.setting],
    for (final b in played.blocks) b.text,
    for (final scene in job.cues ?? const <CueScene>[]) ...[
      scene.title,
      for (final cue in scene.cues) ...[
        cue.text,
        if (cue.after case final after?) ...[after.speaker, after.words],
      ],
    ],
    ...?job.dossier?.texts,
    ...?job.ensemble?.plan.names,
  ]);
  final document = pw.Document(
    title: '${job.title} – ${job.kind.label}',
    author: 'Kolpingtheater Ramsen',
  );
  final printout = _Printout(job, document, Typesetter(fonts, document));
  switch (job.kind) {
    case PrintKind.manuscript:
      printout.manuscript();
    case PrintKind.parts:
      printout.parts();
    case PrintKind.cues:
      printout.cues();
    case PrintKind.ensemble:
      printout.ensemble();
    case PrintKind.dossier:
      printout.dossier();
  }
  return document.save();
}

const _grey = PdfColor.fromInt(0xff5c5c5c);
const _hairline = PdfColor.fromInt(0xffc9c9c9);
const _format = PdfPageFormat.a4;

/// Wider on the left, for the holes of a folder.
const _margin = pw.EdgeInsets.fromLTRB(64, 40, 44, 34);
final double _width = _format.width - 64 - 44;

/// The pages of one booklet or list, which count from one.
class _Pages {
  int? first, last;

  /// What the header of a page says, by its number in the file.
  final titles = <int, String>{};

  void at(int page, String? title) {
    first ??= page;
    last = math.max(last ?? page, page);
    if (title != null) titles.putIfAbsent(page, () => title);
  }

  int numberOf(int page) => page - (first ?? page) + 1;
  int get count => first == null ? 1 : last! - first! + 1;
}

class _Printout {
  _Printout(this.job, this.document, this.set);
  final PrintJob job;
  final pw.Document document;
  final Typesetter set;
  late final _roles = {for (final r in job.played.roles) r.id: r};

  /// The names stand in a column that holds the longest word of them.
  late final double _names = () {
    var widest = 0.0;
    for (final role in job.played.roles) {
      for (final word in printable(role.name).split(' ')) {
        widest = math.max(widest, set.widthOf(word, Face.bold, 9.5));
      }
    }
    return (widest + 1).clamp(76.0, 132.0);
  }();
  double get _text => _width - _names - 10;

  // ------------------------------------------------------------- pages

  void _add(
    _Pages pages,
    List<pw.Widget> children, {
    required String title,
    pw.Widget? columns,
    bool plainFirst = true,
    bool numbered = true,
  }) => document.addPage(
    pw.MultiPage(
      maxPages: 2000,
      pageFormat: _format,
      margin: _margin,
      header: (context) {
        pages.at(context.pageNumber, null);
        final plain = plainFirst && context.pageNumber == pages.first;
        return pw.Column(
          children: [
            pw.SizedBox(
              height: 26,
              child: plain
                  ? null
                  : pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        _short(title, _width * .45),
                        _short(
                          pages.titles[context.pageNumber] ?? '',
                          _width * .5,
                        ),
                      ],
                    ),
            ),
            if (!plain) ?columns,
          ],
        );
      },
      footer: (context) => pw.SizedBox(
        height: 26,
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            set.single([_small(_foot)]),
            if (numbered)
              set.single([
                _small(
                  '${pages.numberOf(context.pageNumber)} / ${pages.count}',
                ),
              ]),
          ],
        ),
      ),
      build: (_) => children,
    ),
  );

  String? get _draft => switch (job.draft) {
    final day? => 'Entwurf vom ${Fmt.numericDate.format(day)}',
    null => null,
  };

  /// What every page says at its foot, in case it gets lost.
  String get _foot => switch (job.dossier) {
    final dossier? => '${StoryDossier.remark} · ${dossier.date}',
    null => _draft ?? job.title,
  };

  static Run _small(String text) => Run(text, size: 8.5, color: _grey);

  /// One line that ends with an ellipsis where the room does.
  pw.Widget _short(String text, double width) {
    final lines = set.lay([_small(text)], width);
    if (lines.length == 1) return set.single(lines.first);
    final cut = set.lay([_small(text)], width - 8).first;
    return set.single([...cut, _small(' …')]);
  }

  /// Notes the page [child] ends up on.
  pw.Widget _placed(pw.Widget child, void Function(int page) on) => pw.Builder(
    builder: (context) {
      on(context.pageNumber);
      return child;
    },
  );

  Column _column(List<Run> runs, double width, {double? lead}) =>
      Column(set.lay(runs, width), width: width, lead: lead);

  List<pw.Widget> _paragraph(List<Run> runs, {double? width}) =>
      set.rows([_column(runs, width ?? _width)]);

  // ------------------------------------------------------------- parts

  List<pw.Widget> _titleBlock(
    String title,
    List<String> lines, {
    String subtitle = '',
  }) => [
    pw.SizedBox(height: 30),
    for (final line in set.lay([Run(title, face: Face.bold, size: 26)], _width))
      pw.SizedBox(height: 32, child: set.single(line)),
    if (subtitle.trim().isNotEmpty)
      for (final line in set.lay([Run(subtitle.trim(), size: 15)], _width))
        pw.SizedBox(height: 21, child: set.single(line)),
    pw.SizedBox(height: 4),
    for (final line in lines)
      ..._paragraph([Run(line, size: 11, color: _grey)]),
  ];

  pw.Widget _section(String title) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 26, bottom: 8),
    child: set.single([Run(title, face: Face.bold, size: 13)]),
  );

  /// Number, title and place of a scene, kept with what follows. In a table
  /// ([compact]) all of it takes one line, if it fits.
  List<pw.Widget> _heading(
    SourceScene scene,
    _Pages pages, {
    bool compact = false,
  }) {
    final title = scene.title.trim(), setting = scene.setting.trim();
    final label = sceneLabel(scene), name = sceneName(scene);
    List<pw.Widget> lines(Line runs, double height) => [
      for (final line in set.lay(runs, _width))
        pw.SizedBox(height: height, child: set.single(line)),
    ];
    final heading = pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: compact
          ? [
              ...lines([
                Run(name, face: Face.bold, size: 12),
                if (setting.isNotEmpty)
                  Run('   $setting', face: Face.italic, size: 10, color: _grey),
              ], 17),
              _rule(top: 2, bottom: 4),
            ]
          : [
              if (title.isNotEmpty)
                ...lines([
                  Run(label, face: Face.bold, size: 9.5, color: _grey),
                ], 14),
              ...lines([
                Run(title.isEmpty ? label : title, face: Face.bold, size: 16),
              ], 21),
              if (setting.isNotEmpty)
                ...lines([
                  Run(setting, face: Face.italic, size: 10.5, color: _grey),
                ], 14),
              pw.SizedBox(height: 8),
            ],
    );
    return [
      // Room for the heading and a few lines of the scene.
      pw.NewPage(freeSpace: compact ? 90 : 150),
      pw.SizedBox(height: compact ? 16 : 22),
      _placed(pw.Inseparable(child: heading), (page) => pages.at(page, name)),
    ];
  }

  pw.Widget _rule({double top = 4, double bottom = 4}) => pw.Container(
    margin: pw.EdgeInsets.only(top: top, bottom: bottom),
    height: .5,
    width: _width,
    color: _hairline,
  );

  List<Run> _spoken(String text, {double size = 11}) => [
    for (final part in _bracketed(text))
      Run(
        part.text,
        size: size,
        face: part.aside ? Face.italic : Face.regular,
        color: part.aside ? _grey : PdfColors.black,
      ),
  ];

  static final _aside = RegExp(r'\([^()]*\)|\[[^\[\]]*\]');

  static Iterable<SpokenPart> _bracketed(String text) sync* {
    var from = 0;
    for (final match in _aside.allMatches(text)) {
      if (match.start > from) {
        yield SpokenPart(text.substring(from, match.start), aside: false);
      }
      yield SpokenPart(match[0]!, aside: true);
      from = match.end;
    }
    if (from < text.length) {
      yield SpokenPart(text.substring(from), aside: false);
    }
  }

  static PdfColor _ink(BlockKind kind) => _tinted(kind.color);

  static PdfColor _tinted(Color color) => PdfColor.fromInt(
    StageTheme.tintedLabel(color, Brightness.light).foreground.toARGB32(),
  );

  /// One entry of the script: who or what on the left, the text beside it.
  List<pw.Widget> _block(SourceBlock block) => switch (block.kind) {
    BlockKind.dialogue => set.rows([
      _column(
        [Run(speakersOf(block, _roles), face: Face.bold, size: 9.5)],
        _names,
        lead: 11,
      ),
      _column(_spoken(block.text), _text),
    ]),
    BlockKind.direction => set.rows([
      Column(const [], width: _names),
      _column([
        Run(block.text, face: Face.italic, size: 11, color: _grey),
      ], _text),
    ]),
    _ => set.rows([
      _column(
        [
          Run(
            block.kind.label.toUpperCase(),
            face: Face.bold,
            size: 8,
            color: _ink(block.kind),
          ),
        ],
        _names,
        lead: 10,
      ),
      _column([Run(block.text, size: 10, color: _ink(block.kind))], _text),
    ]),
  };

  // -------------------------------------------------------- manuscript

  /// The title and what the play is made of on pages of their own, then the
  /// text on those the author counts, which begin with number one.
  void manuscript() {
    final played = job.played;
    final printed = job.withCues
        ? played
        : ScriptSource(
            productionId: played.productionId,
            roles: played.roles,
            scenes: played.scenes,
            blocks: [
              for (final b in played.blocks)
                if (!b.kind.isCue) b,
            ],
          );
    final text = ScriptPages.of(printed, job.format);
    final written = asWritten(played);
    final speaking = <String>{for (final b in written.blocks) ...b.roles};
    final cast = [
      for (final r in played.roles)
        if (speaking.contains(r.id)) r,
    ];
    final time = ScriptTimeline.of(written).total;
    _add(_Pages(), title: job.title, numbered: false, [
      pw.SizedBox(height: 150),
      ..._titleBlock(job.title, [
        [PrintKind.manuscript.label, ?_draft].join(' · '),
        if (time > const Duration(minutes: 1)) 'Spielzeit ${aboutTime(time)}',
        '${Fmt.count(text.count, 'Seite', 'Seiten')} Text'
            '${printed == played ? '' : ' ohne Cues'} in ${job.typeName}',
      ], subtitle: job.subtitle),
      if (cast.isNotEmpty || played.scenes.length > 1) pw.NewPage(),
      if (cast.isNotEmpty) ...[
        _section('Personen'),
        for (final role in cast)
          ...set.rows([
            _column([Run(role.name, size: 11)], _width * .45),
            _column([Run(role.actor, size: 11, color: _grey)], _width * .5),
          ]),
      ],
      if (played.scenes.length > 1) ...[
        _section('Szenen'),
        for (final scene in played.scenes)
          _contents(sceneName(scene), text.pageOfScene(scene.id)),
      ],
    ]);
    final type = ManuscriptType(document.document, job.format, set);
    for (final (i, sheet) in text.sheets.indexed) {
      _addSheet(sheet, type, '${i + 1} / ${text.count}');
    }
  }

  void _addSheet(PageSheet sheet, ManuscriptType type, String number) {
    final format = job.format;
    final margin = format.margin * PdfPageFormat.mm;
    final width = _format.width - 2 * margin;
    final top =
        _format.height -
        margin -
        PageType.of(
          format.font,
        ).baseline(format.size, ScriptPages.lineOf(format));
    pw.Widget edge(pw.Widget left, pw.Widget right, {required bool above}) {
      // In the middle of the margin, but where printers still reach.
      final from = math.max(12.0, margin / 2 - 5);
      return pw.Positioned(
        left: margin,
        right: margin,
        top: above ? from : null,
        bottom: above ? null : from,
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [left, right],
        ),
      );
    }

    document.addPage(
      pw.Page(
        pageFormat: _format,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Stack(
          children: [
            pw.CustomPaint(
              size: PdfPoint(_format.width, _format.height),
              painter: (canvas, _) {
                for (final line in sheet.lines) {
                  type.draw(
                    canvas,
                    line,
                    margin,
                    top - line.top,
                    (face) => _inkOf(line.kind, face),
                  );
                }
              },
            ),
            edge(
              _short(job.title, width * .45),
              _short(sceneName(sheet.scene), width * .5),
              above: true,
            ),
            edge(
              _short(_foot, width * .6),
              set.single([_small(number)]),
              above: false,
            ),
          ],
        ),
      ),
    );
  }

  /// Directions stand back, cues have the colour of their kind.
  static PdfColor _inkOf(BlockKind? kind, PageFace face) => switch (kind) {
    null ||
    BlockKind.dialogue ||
    BlockKind.direction => face == PageFace.italic ? _grey : PdfColors.black,
    _ => _ink(kind),
  };

  pw.Widget _contents(String title, int? page) {
    final lines = set.lay([Run(title, size: 11)], _width - 40);
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: [
        pw.SizedBox(
          width: _width - 40,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              for (final line in lines)
                pw.SizedBox(
                  height: Typesetter.leading,
                  child: set.single(line),
                ),
            ],
          ),
        ),
        pw.SizedBox(
          width: 40,
          height: Typesetter.leading,
          child: pw.Align(
            alignment: pw.Alignment.topRight,
            child: set.single([Run('${page ?? ''}', color: _grey)]),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------- booklets

  void parts() {
    for (final part in roleParts(job.played, roleIds: job.roleIds)) {
      final pages = _Pages();
      _add(pages, title: '${part.role.name} · ${job.title}', [
        ..._titleBlock(part.role.name, [
          [job.title, PrintKind.parts.label, ?_draft].join(' · '),
          '${Fmt.count(part.lines, 'Zeile', 'Zeilen')} in '
              '${Fmt.count(part.scenes.length, 'Szene', 'Szenen')}',
        ]),
        pw.SizedBox(height: 6),
        for (final scene in part.scenes) ..._partScene(scene, pages),
      ]);
      final odd = pages.count.isOdd;
      if (job.duplex && odd) {
        document.addPage(
          pw.Page(
            pageFormat: _format,
            // Without anything on it some programs call the page broken.
            build: (_) => set.single([_small(' ')]),
          ),
        );
      }
    }
  }

  List<pw.Widget> _partScene(PartScene part, _Pages pages) {
    final rows = <pw.Widget>[..._heading(part.scene, pages)];
    pw.Widget placed(pw.Widget row) =>
        _placed(row, (page) => pages.at(page, sceneName(part.scene)));
    if (part.silent) {
      rows.addAll(
        _paragraph([
          const Run('Auf der Bühne, ohne Text.', size: 10, color: _grey),
        ]),
      );
    }
    pw.Widget? cue;
    for (final entry in part.entries) {
      if (entry is PartCue) {
        rows.add(pw.SizedBox(height: 7));
        cue = pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: set.rows([
            _column(
              [Run(speakersOf(entry.block, _roles), size: 8.5, color: _grey)],
              _names,
              lead: 9.5,
            ),
            _column([Run(entry.text, size: 9.5, color: _grey)], _text),
          ]),
        );
        continue;
      }
      final own = _block(entry.block);
      if (cue != null) {
        // The words to wait for never stand on the page before.
        own[0] = pw.Inseparable(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [cue, own[0]],
          ),
        );
        cue = null;
      }
      rows
        ..addAll(own.map(placed))
        ..add(pw.SizedBox(height: 4));
    }
    return rows;
  }

  // --------------------------------------------------------- cue sheets

  static const _number = 30.0, _kind = 62.0;

  void cues() {
    final all = job.cues ?? cueSheet(job.played, kinds: job.kinds);
    if (!job.apart) return _cues(all);
    for (final kind in cueKinds) {
      _cues(cuesOfKinds(all, {kind}));
    }
  }

  void _cues(List<CueScene> scenes) {
    if (scenes.isEmpty) return;
    final count = scenes.fold(0, (sum, s) => sum + s.cues.length);
    final kinds = {
      for (final s in scenes)
        for (final cue in s.cues) cue.kind,
    };
    final single = kinds.length == 1 ? kinds.single : null;
    final kind = single == null ? _kind : 0.0;
    final gaps = single == null ? 30 : 20;
    final wait = (_width - _number - kind - gaps) * .47;
    final text = _width - _number - kind - gaps - wait;
    pw.Widget heads() => pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 4),
      padding: const pw.EdgeInsets.only(bottom: 3),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _hairline, width: .6)),
      ),
      child: pw.Row(
        children: [
          for (final (name, width) in [
            if (single == null) ('Art', kind),
            ('Nr.', _number),
            ('Stichwort', wait),
            ('Cue', text),
          ])
            pw.Padding(
              padding: pw.EdgeInsets.only(right: name == 'Cue' ? 0 : 10),
              child: pw.SizedBox(
                width: width,
                child: set.single([_small(name)]),
              ),
            ),
        ],
      ),
    );
    final pages = _Pages();
    final name = single == null
        ? PrintKind.cues.label
        : '${PrintKind.cues.label} ${cueKindLabel(single)}';
    final version = switch (job.edition) {
      final edition? => 'Ausgabe $edition',
      null => _draft,
    };
    _add(pages, title: '${job.title} · $name', columns: heads(), [
      ..._titleBlock(job.title, [
        [name, ?version].join(' · '),
        '${Fmt.count(count, 'Cue', 'Cues')} in '
            '${Fmt.count(scenes.length, 'Szene', 'Szenen')}. '
            'Mit einer neuen Ausgabe können sich die Nummern verschieben.',
      ]),
      pw.SizedBox(height: 16),
      heads(),
      for (final scene in scenes) ...[
        ..._heading(
          SourceScene(
            id: scene.id,
            number: scene.number,
            title: scene.title,
            setting: scene.setting,
          ),
          pages,
          compact: true,
        ),
        for (final cue in scene.cues) ...[
          for (final row in set.rows([
            if (single == null)
              _column(
                [
                  Run(
                    cueKindLabel(cue.kind).toUpperCase(),
                    face: Face.bold,
                    size: 8,
                    color: _tinted(cueCategoryInfo(cue.kind).color),
                  ),
                ],
                kind,
                lead: 10.5,
              ),
            _column([
              Run('${cue.number}', face: Face.bold, size: 10.5),
            ], _number),
            _column(_waitFor(cue.after), wait, lead: 10.5),
            _column([Run(cue.text, size: 10.5)], text),
          ]))
            _placed(row, (page) => pages.at(page, scene.name)),
          _rule(),
        ],
      ],
    ]);
  }

  /// What the crew waits for: the end of the line before, or the beginning.
  List<Run> _waitFor(CueSignal? after) => [
    if (after == null)
      const Run(CueSignal.none, size: 9.5, color: _grey)
    else ...[
      if (after.speaker.isNotEmpty)
        Run('${after.speaker}: ', face: Face.bold, size: 9.5, color: _grey),
      Run(
        after.words,
        face: after.isDirection ? Face.italic : Face.regular,
        size: 9.5,
        color: _grey,
      ),
    ],
  ];

  // ----------------------------------------------------------- dossier

  /// What a text answers, or where a beat is, stands in a column of its own.
  static const _label = 104.0;
  static const double _beside = 14;
  double get _answer => _width - _label - _beside;

  void dossier() {
    final dossier = job.dossier!, pages = _Pages();
    final starts = <DossierSection, int>{};
    _add(pages, title: '${dossier.title} · ${StoryDossier.name}', [
      ..._titleBlock(dossier.title, [
        '${StoryDossier.name} vom ${dossier.date}',
        StoryDossier.remark,
      ], subtitle: dossier.subtitle),
      if (dossier.sections.length > 1) ...[
        _section('Inhalt'),
        for (final section in dossier.sections)
          pw.DelayedWidget(
            build: (_) => _contents(section.title, starts[section]),
          ),
      ],
      for (final section in dossier.sections)
        ..._dossierSection(
          section,
          pages,
          on: (page) => starts[section] = page,
        ),
    ]);
  }

  List<pw.Widget> _dossierSection(
    DossierSection section,
    _Pages pages, {
    required void Function(int page) on,
  }) {
    final rows = <pw.Widget>[];
    // Headings wait for the first lines below them, so that none ends a page.
    // A deeper one waits along; one of the same level ends an entry of which
    // nothing but the name is known.
    var waiting = <pw.Widget>[_placed(_sectionTitle(section.title), on)];
    var level = 0;
    var name = section.title;
    pw.Widget placed(pw.Widget row) {
      final title = name;
      return _placed(row, (page) => pages.at(page, title));
    }

    void add(List<pw.Widget> content, {double gap = 0}) {
      if (waiting.isNotEmpty) {
        content = [
          pw.Inseparable(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [...waiting, ...content.take(1)],
            ),
          ),
          ...content.skip(1),
        ];
        waiting = [];
      }
      rows
        ..addAll(content.map(placed))
        ..add(pw.SizedBox(height: gap));
    }

    for (final (i, item) in section.items.indexed) {
      switch (item) {
        case DossierHeading():
          if (level > 0 && item.level <= level) {
            if (waiting.isNotEmpty) add(const []);
          }
          if (item.level == 1) name = '${section.title} · ${item.text}';
          // Not above the first one: there it belongs to the title.
          if (i > 0) {
            // Bare names one after the other are a list.
            final bare = switch (section.items[i - 1]) {
              DossierHeading(note: '', :final level) => level == item.level,
              _ => false,
            };
            final gap = pw.SizedBox(
              height: bare
                  ? 2
                  : item.level == 1
                  ? 18
                  : 12,
            );
            waiting.isEmpty ? rows.add(gap) : waiting.add(gap);
          }
          waiting.add(_dossierHeading(item));
          level = item.level;
        case DossierText(:final text, :final lead):
          for (final paragraph in text.split('\n\n')) {
            add(
              lead
                  ? [
                      for (final line in set.lay([
                        Run(paragraph, size: 14),
                      ], _width))
                        pw.SizedBox(height: 20, child: set.single(line)),
                    ]
                  : _paragraph([Run(paragraph)]),
              gap: lead ? 12 : 7,
            );
          }
        case DossierField(:final label, :final text):
          add(
            set.rows([
              _column(
                [Run(label, face: Face.bold, size: 9.5, color: _grey)],
                _label,
                lead: 11,
              ),
              _column([Run(text)], _answer),
            ], gap: _beside),
            gap: 5,
          );
        case DossierPoint(:final mark, :final title, :final note, :final text):
          if (i > 0 && section.items[i - 1] is DossierField) {
            rows.add(pw.SizedBox(height: 6));
          }
          add(
            set.rows([
              _column([Run(mark, size: 9.5, color: _grey)], _label, lead: 11),
              _column([
                if (title.isNotEmpty) Run(title, face: Face.bold),
                if (note.isNotEmpty)
                  Run(
                    title.isEmpty ? note : ' · $note',
                    size: 9.5,
                    color: _grey,
                  ),
                if (text.isNotEmpty)
                  Run(title.isEmpty && note.isEmpty ? text : '\n$text'),
              ], _answer),
            ], gap: _beside),
            gap: 6,
          );
      }
    }
    if (waiting.isNotEmpty) add(const []);
    return [
      // A part begins on a page of its own unless there is room for some of it.
      pw.NewPage(freeSpace: 260),
      pw.SizedBox(height: 30),
      ...rows,
    ];
  }

  pw.Widget _sectionTitle(String title) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.SizedBox(
        height: 25,
        child: set.single([Run(title, face: Face.bold, size: 19)]),
      ),
      _rule(top: 3, bottom: 10),
    ],
  );

  pw.Widget _dossierHeading(DossierHeading heading) {
    final first = heading.level == 1;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (final line in set.lay([
          Run(heading.text, face: Face.bold, size: first ? 15 : 12),
        ], _width))
          pw.SizedBox(height: first ? 20 : 17, child: set.single(line)),
        if (heading.note.isNotEmpty)
          for (final line in set.lay([
            Run(heading.note, size: 10, color: _grey),
          ], _width))
            pw.SizedBox(height: 14, child: set.single(line)),
        pw.SizedBox(height: first ? 5 : 3),
      ],
    );
  }
}
