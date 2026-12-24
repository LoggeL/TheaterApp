import 'package:flutter/material.dart';

import '../../../domain/script_source.dart';
import '../../planning/planning_parts.dart' show SourceBuilder;
import '../kit/kit.dart';
import 'sheet_part.dart';

String _nameOf(Figure figure) =>
    figure.name.isEmpty ? 'Figur ohne Namen' : figure.name;

/// What the character is to others, from both sides.
class RelationsPart extends StatefulWidget {
  const RelationsPart({
    super.key,
    required this.story,
    required this.book,
    required this.figure,
  });
  final StoryDesk story;
  final StoryBook book;
  final Figure figure;

  @override
  State<RelationsPart> createState() => _RelationsPartState();
}

class _RelationsPartState extends State<RelationsPart> {
  final _title = FocusNode(debugLabel: 'new relation');

  /// The one added last; its first field gets the caret.
  String? _fresh;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final editor = widget.story.editor, ref = widget.figure.ref;
    final other = await pickRef(
      context,
      widget.book,
      kinds: const {RefKind.figure},
      title: 'Beziehung zu',
      without: {ref},
    );
    if (other == null || !mounted) return;
    final id = editor.addRelation(ref, other);
    setState(() => _fresh = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _title.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book, ref = widget.figure.ref;
    final relations = [
      for (final relation in book.relationsOf(widget.figure))
        // One whose other half is gone is not shown.
        if (relation.links
                .where((link) => !book.samePlace(link, ref))
                .map(book.figure)
                .nonNulls
                .firstOrNull
            case final other?)
          (relation, other),
    ];
    return SheetPart(
      'Beziehungen',
      count: relations.length,
      children: [
        for (final (i, (relation, other)) in relations.indexed)
          Padding(
            key: ValueKey(relation.id),
            padding: EdgeInsets.only(top: i == 0 ? 0 : StageSpace.m),
            child: _Relation(
              story: widget.story,
              book: book,
              figure: widget.figure,
              relation: relation,
              other: other,
              titleFocus: relation.id == _fresh ? _title : null,
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AddChip(
            'Beziehung',
            key: const ValueKey('figure-relate'),
            said: 'Beziehung anlegen',
            onTap: _add,
          ),
        ),
      ],
    );
  }
}

class _Relation extends StatelessWidget {
  const _Relation({
    required this.story,
    required this.book,
    required this.figure,
    required this.relation,
    required this.other,
    this.titleFocus,
  });
  final StoryDesk story;
  final StoryBook book;
  final Figure figure, other;
  final StoryCard relation;
  final FocusNode? titleFocus;

  void _delete(BuildContext context) {
    final messenger = ScaffoldMessenger.of(context);
    story.editor.deleteCard(relation.id);
    showUndo(
      messenger,
      story.editor,
      'Beziehung zu ${_nameOf(other)} gelöscht',
    );
  }

  @override
  Widget build(BuildContext context) {
    void write(String field, String text) =>
        story.editor.updateCard(relation.id, {field: text});
    // The first of the two links is who `text` belongs to.
    final first = book.samePlace(relation.links.first, figure.ref);
    SideField side(Figure who, String field) => SideField(
      field,
      label: 'So sieht es ${_nameOf(who)}',
      add: 'Sicht von ${_nameOf(who)}',
      hint: 'Was denkt ${_nameOf(who)}, auch wenn es niemand hört?',
      value: relation[field],
      onChanged: (text) => write(field, text),
    );
    final chip = RefChip(
      place: book.place(other.ref)!,
      onTap: () => openRef(context, story, other.ref),
    );
    final title = StoryField(
      'title',
      kind: CardKind.relation,
      about: _nameOf(other),
      caption: false,
      value: relation.title,
      hint: 'Was sind sie einander?',
      focusNode: titleFocus,
      onChanged: (text) => write('title', text),
    );
    final more = MoreMenu(
      tooltip: 'Mehr zur Beziehung mit ${_nameOf(other)}',
      items: () => [
        DeskAction(
          Icons.hub_outlined,
          'Bei den Beziehungen zeigen',
          () => openRef(context, story, cardRef(relation.id)),
        ),
        DeskAction(
          Icons.delete_outline_rounded,
          'Löschen',
          () => _delete(context),
          destructive: true,
        ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) =>
              box.maxWidth < 420 || StageText.isLarge(context)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: chip,
                          ),
                        ),
                        more,
                      ],
                    ),
                    title,
                  ],
                )
              : Row(
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .45),
                      child: chip,
                    ),
                    const SizedBox(width: StageSpace.l),
                    Expanded(child: title),
                    const SizedBox(width: StageSpace.s),
                    more,
                  ],
                ),
        ),
        SideFields([
          side(figure, first ? 'text' : 'back'),
          side(other, first ? 'back' : 'text'),
        ]),
      ],
    );
  }
}

/// The strands and steps the character is linked to, and what happens to it
/// in the world of the play.
class StrandsPart extends StatelessWidget {
  const StrandsPart({
    super.key,
    required this.story,
    required this.book,
    required this.figure,
  });
  final StoryDesk story;
  final StoryBook book;
  final Figure figure;

  bool _linked(StoryCard card) =>
      card.links.any((link) => book.samePlace(link, figure.ref));

  Future<void> _link(BuildContext context) async {
    final editor = story.editor, ref = figure.ref;
    final now = {
      for (final card in [...book.strands, ...book.beats])
        if (_linked(card)) cardRef(card.id),
    };
    final chosen = await pickRefs(
      context,
      book,
      selected: [...now],
      kinds: const {RefKind.strand, RefKind.beat},
      title: 'Wo kommt ${_nameOf(figure)} vor?',
    );
    if (chosen == null) return;
    String id(String ref) => ref.substring('card:'.length);
    editor.together(() {
      for (final card in chosen.toSet().difference(now)) {
        editor.link(id(card), ref);
      }
      for (final card in now.difference(chosen.toSet())) {
        editor.unlink(id(card), ref);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    void open(StoryCard card) => openRef(context, story, cardRef(card.id));
    final strands = [
      for (final strand in book.strands)
        if ((
              strand,
              [
                for (final beat in book.beatsOf(strand.id))
                  if (_linked(beat)) beat,
              ],
            )
            case (final strand, final beats)
            when beats.isNotEmpty || _linked(strand))
          (strand, beats),
    ];
    final stray = [
      for (final beat in book.strayBeats)
        if (_linked(beat)) beat,
    ];
    final events = [
      for (final event in book.events)
        if (_linked(event)) cardRef(event.id),
    ];
    Widget beatRow(StoryCard beat) => TieRow(
      key: ValueKey(beat.id),
      mark: DoneMark(beat.done, size: 16),
      title: StoryBook.cardLabel(beat),
      note: [
        if (book.scene(beat.scene) case final scene?)
          StoryBook.sceneLabel(scene)
        else
          'Noch keiner Szene zugeordnet',
        if (beat.done) 'erzählt',
      ].join(' · '),
      onTap: () => open(beat),
    );
    return SheetPart(
      'Stränge',
      count: strands.length,
      children: [
        for (final (strand, beats) in strands) ...[
          TieRow(
            key: ValueKey(strand.id),
            mark: StoryDot(strand.color, size: 10),
            title: StoryBook.cardLabel(strand),
            strong: true,
            onTap: () => open(strand),
          ),
          for (final beat in beats) beatRow(beat),
        ],
        for (final beat in stray) beatRow(beat),
        if (events.isNotEmpty) RefChips(desk: story, book: book, refs: events),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AddChip(
            'Strang oder Schritt',
            key: const ValueKey('figure-link'),
            said: 'Mit Strang oder Schritt verknüpfen',
            onTap: () => _link(context),
          ),
        ),
      ],
    );
  }
}

/// The pages of the notebook that link to the character, and the notes in the
/// margin of its role.
class NotesPart extends StatelessWidget {
  const NotesPart({
    super.key,
    required this.story,
    required this.book,
    required this.figure,
  });
  final StoryDesk story;
  final StoryBook book;
  final Figure figure;

  static String _excerpt(StoryCard page) {
    final text = page.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    return [
      if (page.state.isNotEmpty) ?pageStates[page.state],
      if (page.title.trim().isNotEmpty && text.isNotEmpty) text,
    ].join(' · ');
  }

  void _add(BuildContext context) {
    final id = story.editor.addPage(links: [figure.ref]);
    openRef(context, story, cardRef(id));
  }

  @override
  Widget build(BuildContext context) {
    final pages = book.pagesFor(figure.ref);
    Widget part(List<Widget> margin) => SheetPart(
      'Notizen',
      count: pages.length + margin.length,
      children: [
        for (final page in pages)
          TieRow(
            key: ValueKey(page.id),
            mark: PlaceMark(book.place(cardRef(page.id))!),
            title: StoryBook.cardLabel(page),
            note: _excerpt(page),
            onTap: () => openRef(context, story, cardRef(page.id)),
          ),
        ...margin,
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: AddChip(
            'Notiz',
            key: const ValueKey('figure-note'),
            said: 'Notiz im Notizbuch anlegen',
            tooltip: 'Im Notizbuch ist Platz für alles, was in kein Feld passt',
            onTap: () => _add(context),
          ),
        ),
      ],
    );
    final role = figure.role?.id;
    if (role == null) return part(const []);
    final editor = story.editor;
    return SourceBuilder(
      editor: editor,
      notes: true,
      make: (source) => [
        for (final note in source.notes)
          if (note.on == NoteTarget.role && !note.done) note,
      ],
      builder: (context, notes) => part([
        for (final note in notes)
          if (note.target == role)
            TieRow(
              key: ValueKey(note.id),
              mark: Icon(
                Icons.push_pin_outlined,
                size: 16,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              title: note.text,
              note: [
                'Randnotiz',
                if (note.byName.isNotEmpty) note.byName,
              ].join(' · '),
              trailing: IconButton(
                tooltip: 'Erledigt',
                icon: const Icon(Icons.check_rounded, size: 20),
                onPressed: () {
                  editor.updateNote(note.id, done: true);
                  showUndo(
                    ScaffoldMessenger.of(context),
                    editor,
                    'Randnotiz erledigt',
                  );
                },
              ),
            ),
      ]),
    );
  }
}
