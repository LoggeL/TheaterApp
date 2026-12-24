import '../script_source.dart';
import 'story_book.dart';
import 'story_words.dart';

/// What can go into the dossier.
enum DossierPart {
  concept('Stoff'),
  figures('Figuren und Beziehungen'),
  strands('Stränge'),
  scenes('Aufbau und Szenen'),
  timeline('Zeitleiste'),
  notebook('Notizbuch');

  const DossierPart(this.label);
  final String label;

  /// Everything but the notebook: that is for thinking, not for handing on.
  static const usual = {concept, figures, strands, scenes, timeline};
}

/// The story of a play in order, to be printed or copied ([dossierText]).
/// Whatever is empty is not in it.
class StoryDossier {
  const StoryDossier({
    required this.title,
    this.subtitle = '',
    required this.day,
    this.sections = const [],
  });

  /// Of the play.
  final String title, subtitle;
  final DateTime day;
  final List<DossierSection> sections;

  static const name = 'Stoffmappe';
  static const remark = 'Nur für Schreibende';

  String get date =>
      '${'${day.day}'.padLeft(2, '0')}.${'${day.month}'.padLeft(2, '0')}.'
      '${day.year}';

  /// What [part] holds, in a few words; null when there is nothing.
  String? summaryOf(DossierPart part) {
    final all = [
      for (final section in sections)
        if (section.part == part) section.summary,
    ];
    return all.isEmpty ? null : all.join(', ');
  }

  /// Whether it says whom the author imagines in the parts.
  bool get hasWishes => sections.any(
    (s) => s.items.any((i) => i is DossierField && i.label == wishLabel),
  );
  static const wishLabel = 'Wunschbesetzung';

  /// Everything it says, for choosing a typeface.
  Iterable<String> get texts sync* {
    yield title;
    yield subtitle;
    for (final section in sections) {
      yield section.title;
      for (final item in section.items) {
        yield* switch (item) {
          DossierHeading() => [item.text, item.note],
          DossierText() => [item.text],
          DossierField() => [item.label, item.text],
          DossierPoint() => [item.mark, item.title, item.note, item.text],
        };
      }
    }
  }
}

class DossierSection {
  const DossierSection(
    this.part,
    this.title,
    this.items, {
    required this.summary,
  });
  final DossierPart part;
  final String title, summary;
  final List<DossierItem> items;
}

sealed class DossierItem {
  const DossierItem();
}

/// A character, strand, act or scene, with a [note] on one line below. Level
/// 2 belongs to the level 1 before it.
class DossierHeading extends DossierItem {
  const DossierHeading(this.text, {this.note = '', this.level = 1});
  final String text, note;
  final int level;
}

/// Text in its paragraphs; [lead] is the one sentence at the beginning.
class DossierText extends DossierItem {
  const DossierText(this.text, {this.lead = false});
  final String text;
  final bool lead;
}

/// Text with what it answers in front: 'Fürchtet'.
class DossierField extends DossierItem {
  const DossierField(this.label, this.text);
  final String label, text;
}

/// One of several things in a row, a beat or an event: [mark] says where or
/// when. Title or text may be empty.
class DossierPoint extends DossierItem {
  const DossierPoint({
    this.mark = '',
    this.title = '',
    this.note = '',
    this.text = '',
  });
  final String mark, title, note, text;
}

/// Puts the [parts] of [book] in order. Whom the author imagines in the parts
/// stays out unless [wishes] asks for it; [nameOf] tells the names, those it
/// does not know are left out.
StoryDossier buildDossier(
  StoryBook book, {
  required String title,
  String subtitle = '',
  Set<DossierPart> parts = DossierPart.usual,
  bool wishes = false,
  String? Function(String memberId)? nameOf,
  DateTime? day,
}) {
  final make = _Maker(book, wishes ? nameOf ?? (_) => null : null);
  return StoryDossier(
    title: title.trim(),
    subtitle: _line(subtitle),
    day: day ?? DateTime.now(),
    sections: [
      for (final part in DossierPart.values)
        if (parts.contains(part))
          ...switch (part) {
            DossierPart.concept => make.concept(),
            DossierPart.figures => [...make.figures(), ...make.relations()],
            DossierPart.strands => make.strands(),
            DossierPart.scenes => make.scenes(),
            DossierPart.timeline => make.timeline(),
            DossierPart.notebook => make.notebook(),
          },
    ],
  );
}

final _breaks = RegExp(r'\s*\n\s*');
final _trailing = RegExp(r'[ \t]+$', multiLine: true);
final _gaps = RegExp(r'\n{3,}');

/// On one line, for headings.
String _line(String text) => text.trim().replaceAll(_breaks, ' ');

/// Paragraphs with one empty line between them.
String _prose(String text) => text
    .trim()
    .replaceAll('\r\n', '\n')
    .replaceAll(_trailing, '')
    .replaceAll(_gaps, '\n\n');

String _join(Iterable<String> parts, [String by = ' · ']) => [
  for (final part in parts)
    if (_line(part) case final line when line.isNotEmpty) line,
].join(by);

String _count(int count, String one, String many) =>
    '$count ${count == 1 ? one : many}';

class _Maker {
  _Maker(this.book, this.nameOf);
  final StoryBook book;

  /// Missing when nobody asked for the wishes.
  final String? Function(String memberId)? nameOf;

  List<DossierField> _fields(StoryCard? card, List<String> fields) => [
    if (card != null)
      for (final field in fields)
        if (card[field].trim().isNotEmpty)
          DossierField(cardFieldLabel(field, card.kind), _prose(card[field])),
  ];

  List<DossierItem> _text(String text, {bool lead = false}) => [
    if (text.trim().isNotEmpty) DossierText(_prose(text), lead: lead),
  ];

  /// How a beat or event names its scene: the title is in the plan.
  String _sceneMark(String id) => switch (book.scene(id)) {
    null => '',
    SourceScene(parked: true) => 'Ablage',
    SourceScene(:final number) when number.trim().isNotEmpty =>
      'Szene ${number.trim()}',
    final scene => _line(StoryBook.sceneLabel(scene)),
  };

  String _names(Iterable<Figure> figures) =>
      _join(figures.map((f) => f.name), ', ');

  List<DossierSection> _section(
    DossierPart part,
    String title,
    List<DossierItem> items,
    String summary,
  ) => [
    if (items.isNotEmpty) DossierSection(part, title, items, summary: summary),
  ];

  // ------------------------------------------------------------- the parts

  List<DossierSection> concept() {
    final card = book.concept;
    if (card == null) return const [];
    final minutes = card['minutes'].trim();
    final items = [
      ..._text(card['logline'], lead: true),
      ..._fields(card, const ['genre', 'audience']),
      if (minutes.isNotEmpty)
        DossierField(
          'Geplante Dauer',
          minutes.contains(RegExp(r'\d$')) ? '$minutes Minuten' : minutes,
        ),
      ..._fields(card, const ['premise', 'theme', 'tone', 'world']),
      if (card.text.trim().isNotEmpty) ...[
        DossierHeading(cardFieldLabel('text', CardKind.concept)),
        ..._text(card.text),
      ],
    ];
    return _section(
      DossierPart.concept,
      DossierPart.concept.label,
      items,
      [
        for (final item in items)
          ...switch (item) {
            DossierText(lead: true) => ['Ein Satz'],
            DossierField(:final label) => [label],
            DossierHeading(:final text) => [text],
            _ => const <String>[],
          },
      ].join(', '),
    );
  }

  List<DossierSection> figures() {
    final items = <DossierItem>[];
    final bare = <Figure>[];
    var count = 0;
    for (final figure in book.figures) {
      final wish = nameOf == null
          ? ''
          : _join([
              for (final id in figure.people) nameOf!(id) ?? '',
              figure.guest,
            ], ', ');
      final said = _join([
        switch (figure.weight) {
          'main' => 'Hauptfigur',
          'side' => 'Nebenfigur',
          'small' => 'Kleine Rolle',
          _ => '',
        },
        figure['age'],
        figure['job'],
      ]);
      final about = [
        ..._text(figure.text),
        ..._fields(figure.card, const [
          'want',
          'need',
          'fear',
          'secret',
          'past',
          'look',
          'traits',
          'voice',
          'arc',
        ]),
        if (wish.isNotEmpty) DossierField(StoryDossier.wishLabel, wish),
      ];
      if (about.isEmpty && said.isEmpty) {
        if (_line(figure.name).isNotEmpty) bare.add(figure);
        continue;
      }
      count++;
      items
        ..add(
          DossierHeading(
            _line(figure.name).isEmpty ? 'Ohne Namen' : _line(figure.name),
            note: _join([said, if (!figure.inPlay) 'noch keine Rolle']),
          ),
        )
        ..addAll(about);
    }
    // A name alone is not a page, but an idea is not to get lost.
    if (items.isEmpty) bare.removeWhere((figure) => figure.inPlay);
    if (bare.isNotEmpty) {
      items
        ..add(DossierHeading(count == 0 ? 'Einfälle' : 'Außerdem'))
        ..add(DossierText(_names(bare)));
    }
    return _section(
      DossierPart.figures,
      'Figuren',
      items,
      _count(count + bare.length, 'Figur', 'Figuren'),
    );
  }

  List<DossierSection> relations() {
    final items = <DossierItem>[];
    var count = 0;
    for (final relation in book.relations) {
      final two = [for (final ref in relation.links) ?book.figure(ref)];
      if (two.length < 2) continue;
      final [first, second, ...] = [
        for (final f in two) _line(f.name).isEmpty ? 'Ohne Namen' : f.name,
      ];
      final sides = [
        for (final (name, text) in [
          (first, relation.text),
          (second, relation['back']),
        ])
          if (text.trim().isNotEmpty)
            DossierField('So sieht es ${_line(name)}', _prose(text)),
      ];
      if (sides.isEmpty && relation.title.trim().isEmpty) continue;
      count++;
      items
        ..add(
          DossierHeading(
            _line('$first und $second'),
            note: _line(relation.title),
          ),
        )
        ..addAll(sides);
    }
    return _section(
      DossierPart.figures,
      'Beziehungen',
      items,
      _count(count, 'Beziehung', 'Beziehungen'),
    );
  }

  List<DossierSection> strands() {
    final items = <DossierItem>[];
    var strands = 0, beats = 0;
    void steps(List<StoryCard> all) {
      final written = [
        for (final beat in all)
          if ('${beat.title}${beat.text}'.trim().isNotEmpty) beat,
      ];
      beats += written.length;
      // As long as nothing is placed, that needs no saying.
      final placed = written.any((b) => _sceneMark(b.scene).isNotEmpty);
      for (final beat in written) {
        final scene = _sceneMark(beat.scene);
        items.add(
          DossierPoint(
            mark: scene.isEmpty && placed ? 'Ohne Szene' : scene,
            title: _line(beat.title),
            note: _join([
              beatSteps[beat['step']] ?? '',
              if (beat.done) 'erzählt',
            ]),
            text: _prose(beat.text),
          ),
        );
      }
    }

    for (final strand in book.strands) {
      final before = items.length;
      items
        ..addAll(_text(strand.text))
        ..addAll(
          _fields(strand, const ['question', 'stakes', 'conflict', 'outcome']),
        );
      steps(book.beatsOf(strand.id));
      if (items.length == before && strand.title.trim().isEmpty) continue;
      strands++;
      items.insert(
        before,
        DossierHeading(
          strand.title.trim().isEmpty ? 'Ohne Namen' : _line(strand.title),
          note: switch (strand['weight']) {
            'main' => 'Hauptstrang',
            'side' => 'Nebenstrang',
            'small' => 'Kleiner Strang',
            _ => '',
          },
        ),
      );
    }
    final before = items.length;
    steps(book.strayBeats);
    if (items.length > before && before > 0) {
      items.insert(before, const DossierHeading('Ohne Strang'));
    }
    return _section(
      DossierPart.strands,
      DossierPart.strands.label,
      items,
      [
        if (strands > 0) _count(strands, 'Strang', 'Stränge'),
        if (beats > 0) _count(beats, 'Schritt', 'Schritte'),
      ].join(', '),
    );
  }

  List<DossierSection> scenes() {
    final items = <DossierItem>[];
    var acts = 0, scenes = 0;
    // One that nobody has named still divides the play, once it has scenes.
    bool counts(StoryCard act) =>
        !(book.scene(act.scene)?.parked ?? true) ||
        '${act.title}${act.text}'.trim().isNotEmpty;
    void act(StoryCard card, {String note = ''}) {
      if (!counts(card)) return;
      acts++;
      items
        ..add(
          DossierHeading(
            card.title.trim().isEmpty
                ? 'Akt ${book.acts.indexOf(card) + 1}'
                : _line(card.title),
            note: note,
          ),
        )
        ..addAll(_text(card.text));
    }

    final level = book.acts.any(counts) ? 2 : 1;
    final placed = <StoryCard>{}, range = <StoryCard?, List<String>>{};
    for (final scene in book.scenes) {
      final numbers = range[book.actOf(scene.id)] ??= [];
      if (scene.number.trim().isNotEmpty) numbers.add(scene.number.trim());
    }
    for (final scene in book.scenes) {
      for (final card in book.acts) {
        if (card.scene != scene.id || !placed.add(card)) continue;
        act(
          card,
          note: switch (range[card]) {
            [final only] => 'Szene $only',
            [final first, ..., final last] => 'Szene $first bis $last',
            _ => '',
          },
        );
      }
      final sheet = book.sheetOf(scene.id);
      final about = [
        ..._text(scene.summary),
        ..._fields(sheet, const ['goal', 'conflict', 'turn', 'outcome']),
        if (sheet != null && sheet['level'].isNotEmpty)
          DossierField('Spannung', '${sheet['level']} von 5'),
        ..._fields(sheet, const ['text']),
        for (final (label, text) in [
          ('Es sprechen', _names(book.figuresIn(scene.id))),
          ('Schritte', _join(book.beatsIn(scene.id).map((b) => b.title))),
        ])
          if (text.isNotEmpty) DossierField(label, text),
      ];
      if (about.isEmpty &&
          scene.title.trim().isEmpty &&
          scene.setting.trim().isEmpty) {
        continue;
      }
      scenes++;
      items
        ..add(
          DossierHeading(
            _line(StoryBook.sceneLabel(scene)),
            note: _line(scene.setting),
            level: level,
          ),
        )
        ..addAll(about);
    }
    // Its first scene is gone or put aside; what is written on it is not.
    for (final card in book.acts) {
      if (!placed.contains(card)) act(card, note: 'Noch ohne Szene');
    }
    return _section(
      DossierPart.scenes,
      acts == 0 ? 'Szenen' : DossierPart.scenes.label,
      items,
      [
        if (acts > 0) _count(acts, 'Akt', 'Akte'),
        if (scenes > 0) _count(scenes, 'Szene', 'Szenen'),
      ].join(', '),
    );
  }

  List<DossierSection> timeline() {
    final items = [
      for (final event in book.events)
        if ('${event.title}${event.text}${event['when']}'.trim().isNotEmpty)
          DossierPoint(
            mark: _line(event['when']),
            title: _line(event.title),
            note: _join([
              _sceneMark(event.scene),
              _names([for (final ref in event.links) ?book.figure(ref)]),
            ]),
            text: _prose(event.text),
          ),
    ];
    return _section(
      DossierPart.timeline,
      DossierPart.timeline.label,
      items,
      _count(items.length, 'Ereignis', 'Ereignisse'),
    );
  }

  /// The text of [page] under its heading, without a first line that already
  /// is the heading.
  String _below(StoryCard page) {
    final text = page.text.trim();
    if (page.title.trim().isNotEmpty) return text;
    final [first, ...rest] = text.split('\n');
    return first.trim() == StoryBook.cardLabel(page) ? rest.join('\n') : text;
  }

  List<DossierSection> notebook() {
    final folders = <String, List<StoryCard>>{'': []};
    for (final folder in pageFolders) {
      folders[folder] = [];
    }
    var count = 0;
    for (final page in book.pages) {
      if ('${page.title}${page.text}'.trim().isEmpty) continue;
      (folders[page.folder.trim()] ??= []).add(page);
      count++;
    }
    folders.removeWhere((_, pages) => pages.isEmpty);
    final sorted = folders.keys.any((folder) => folder.isNotEmpty);
    return _section(
      DossierPart.notebook,
      DossierPart.notebook.label,
      [
        for (final MapEntry(key: folder, value: pages) in folders.entries) ...[
          if (folder.isNotEmpty) DossierHeading(_line(folder)),
          for (final page in pages) ...[
            DossierHeading(
              _line(StoryBook.cardLabel(page)),
              note: _join([
                pageStates[page.state] ?? '',
                if (page.done) 'erledigt',
                _join([
                  for (final ref in page.links) ?book.place(ref)?.label,
                ], ', '),
              ]),
              level: sorted ? 2 : 1,
            ),
            ..._text(_below(page)),
          ],
        ],
      ],
      _count(count, 'Notiz', 'Notizen'),
    );
  }
}

/// [dossier] as text, for a mail or any other program.
String dossierText(StoryDossier dossier) {
  final out = StringBuffer(
    [
      dossier.title,
      if (dossier.subtitle.isNotEmpty) dossier.subtitle,
      '${StoryDossier.name} vom ${dossier.date}',
      StoryDossier.remark,
    ].join('\n'),
  );
  for (final section in dossier.sections) {
    out.write('\n\n\n${section.title.toUpperCase()}');
    DossierItem? before;
    for (final item in section.items) {
      final text = switch (item) {
        DossierHeading(:final text, :final note) =>
          note.isEmpty ? text : '$text\n$note',
        DossierText(:final text) => text,
        DossierField(:final label, :final text) => '$label: $text',
        DossierPoint() => _point(item),
      };
      // Fields and points stand together like the lines of a list.
      final list = switch (item) {
        DossierField() => before is DossierField,
        DossierPoint() => before is DossierPoint,
        _ => false,
      };
      out.write('${list ? '\n' : '\n\n'}$text');
      before = item;
    }
  }
  return '$out\n';
}

String _point(DossierPoint point) {
  final head = [
    if (point.mark.isNotEmpty) '${point.mark}:',
    if (point.title.isNotEmpty) point.title,
    if (point.note.isNotEmpty) '(${point.note.replaceAll(' · ', ', ')})',
  ].join(' ');
  final lines = [
    if (head.isNotEmpty) head,
    if (point.text.isNotEmpty) ...point.text.split('\n'),
  ];
  return [
    for (final (i, line) in lines.indexed)
      line.isEmpty ? '' : '${i == 0 ? '– ' : '  '}$line',
  ].join('\n');
}
