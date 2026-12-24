import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../../shared/feedback.dart' show confirmAction;
import '../../../domain/script_editor.dart';
import '../../../domain/script_source.dart';
import '../../actions/role_dialog.dart' show atPlaces;
import '../../planning/notes_panel.dart' show showNoteSheet;
import '../kit/kit.dart';
import 'figure_edits.dart';
import 'figure_head.dart';
import 'figure_lines.dart';
import 'figure_question.dart';
import 'figure_ties.dart';
import 'figures_memory.dart';
import 'played_cast.dart';
import 'sheet_part.dart';

/// The sheet of one character: who it is, what it is tied to, and all it says
/// in the play. Only what has been written takes up room.
class FigureSheet extends StatefulWidget {
  const FigureSheet({
    super.key,
    required this.story,
    required this.book,
    required this.figure,
    required this.cast,
  });
  final StoryDesk story;
  final StoryBook book;
  final Figure figure;
  final PlayedCast cast;

  @override
  State<FigureSheet> createState() => _FigureSheetState();
}

class _FigureSheetState extends State<FigureSheet> {
  final _text = FocusNode(debugLabel: 'about');

  StoryDesk get _story => widget.story;
  ScriptEditor get _editor => widget.story.editor;
  Figure get _figure => widget.figure;
  FiguresMemory get _memory => FiguresMemory.of(_story);

  String get _name => _figure.name.isEmpty ? 'Figur' : _figure.name;

  @override
  void initState() {
    super.initState();
    if (_memory.fresh != _figure.ref) return;
    _memory.fresh = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _text.requestFocus();
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _write(String field, String text) =>
      _editor.writeFigure(_figure.ref, {field: text});

  // ------------------------------------------------------------- What to do

  List<DeskAction> _actions() {
    final role = _figure.role;
    final speaks = role != null && _editor.speaks(role);
    return [
      if (role == null)
        DeskAction(
          Icons.theater_comedy_outlined,
          'Ins Stück übernehmen …',
          _way.action == null ? null : _askToTake,
        )
      else
        DeskAction(
          Icons.push_pin_outlined,
          'Randnotiz …',
          () => showNoteSheet(
            context,
            editor: _editor,
            on: NoteTarget.role,
            target: role.id,
          ),
        ),
      DeskAction(
        Icons.merge_rounded,
        'Zusammenführen mit …',
        _partners.isEmpty ? null : _chooseMerge,
      ),
      DeskAction(
        Icons.delete_outline_rounded,
        speaks ? 'Löschen (hat noch Text)' : 'Löschen',
        speaks ? null : _delete,
        destructive: true,
      ),
    ];
  }

  void _delete() {
    final messenger = ScaffoldMessenger.of(context);
    final editor = _editor, story = _story, memory = _memory;
    final figure = _figure;
    // Beside the list the next one takes its place; a page of its own closes.
    final at = memory.order.indexOf(figure.ref);
    memory.first = at < 0
        ? null
        : memory.order.elementAtOrNull(at + 1) ??
              memory.order.elementAtOrNull(at - 1);
    story.figure.value = null;
    editor.deleteFigure(figure);
    showUndo(
      messenger,
      editor,
      '$_name gelöscht',
      undo: () {
        editor.undo();
        memory.first = figure.ref;
      },
    );
  }

  /// Whom it can become one with. An idea is gone with that, and what others
  /// wrote about it where the member cannot look would lead nowhere: so ideas
  /// only where nothing of the story is kept from them.
  List<Figure> get _partners => [
    for (final other in widget.book.figures)
      if (other.ref != _figure.ref && _joins(other)) other,
  ];
  bool _joins(Figure other) =>
      _figure.inPlay && other.inPlay || _editor.access.value.isWhole;

  Future<void> _chooseMerge() async {
    final ref = await pickRef(
      context,
      widget.book,
      kinds: const {RefKind.figure},
      title: '$_name zusammenführen mit',
      without: {
        for (final other in widget.book.figures)
          if (other.ref == _figure.ref || !_joins(other)) other.ref,
      },
    );
    if (ref == null || !mounted) return;
    if (_editor.story.figure(ref) case final other?) _merge(other);
  }

  /// Makes one of this character and [other]. Whoever is in the play stays.
  void _merge(Figure other) {
    final messenger = ScaffoldMessenger.of(context);
    final editor = _editor;
    // As it stands now; the page may be a moment behind.
    final self = editor.story.figure(_figure.ref);
    if (self == null) return;
    final (from, into) = self.inPlay && !other.inPlay
        ? (other, self)
        : (self, other);
    final gone = from.name.isEmpty ? 'Der Einfall' : from.name;
    final stays = into.name.isEmpty ? 'der anderen Figur' : into.name;
    final places = editor.mergeFigures(from, into);
    _story.figure.value = into.ref;
    showUndo(messenger, editor, switch (from.inPlay) {
      false => '$gone gehört jetzt zu $stays',
      true => [
        '$gone heißt jetzt überall $stays'
            '${places == 0 ? '' : ', auch ${atPlaces(places)} in Regie und Cues'}',
        if (from.card != null && into.card != null)
          'Der Bogen von $gone liegt bei den Einfällen',
      ].join('. '),
    });
  }

  /// What it means to take an idea into the play, and what to press for it;
  /// null while that cannot be.
  ({String text, String? action, Figure? there}) get _way {
    final name = roleName(_figure.name);
    if (name.isEmpty) {
      return (
        text: 'Mit einem Namen kann daraus eine Rolle werden.',
        action: null,
        there: null,
      );
    }
    final role = _editor.roleCalled(name);
    if (role != null && !_editor.access.value.isWhole) {
      return (
        text:
            '${role.name} gibt es im Stück schon. Zusammenführen kann beide, '
            'wer die ganze Story sieht.',
        action: null,
        there: null,
      );
    }
    if (role != null) {
      return (
        text:
            '${role.name} gibt es im Stück schon. Beim Zusammenführen kommt '
            'alles aus diesem Bogen zu der Rolle.',
        action: 'Mit ${role.name} zusammenführen',
        there: _editor.story.figure(roleRef(role.id)),
      );
    }
    if (name.length > roleNameLimit) {
      return (
        text: 'Für eine Rolle ist der Name zu lang.',
        action: null,
        there: null,
      );
    }
    return (
      text:
          '$_name steht dann in der Rollenliste und kann im Manuskript '
          'sprechen. Nach dem ${_editor.isDraft ? '' : 'nächsten '}'
          'Veröffentlichen sieht das Ensemble den Namen, auch wenn die Rolle '
          'noch keinen Text hat. Was hier im Bogen steht, bleibt in der '
          'Story.',
      action: 'Ins Stück übernehmen',
      there: null,
    );
  }

  Future<void> _askToTake() async {
    final way = _way;
    final sure = await confirmAction(
      context,
      title: 'Ins Stück übernehmen?',
      message: way.text,
      confirmLabel: way.there == null ? 'Übernehmen' : 'Zusammenführen',
      scrollable: true,
    );
    if (sure && mounted) _take();
  }

  void _take() {
    final way = _way;
    if (way.there case final there?) return _merge(there);
    final figure = _editor.story.figure(_figure.ref);
    if (way.action == null || figure == null || figure.inPlay) return;
    final messenger = ScaffoldMessenger.of(context);
    _editor.takeIntoPlay(figure.ref);
    showUndo(messenger, _editor, '$_name ist jetzt eine Rolle');
  }

  // -------------------------------------------------------------- The sheet

  static const _drive = {
    'want': 'Was will die Figur unbedingt?',
    'need': 'Was fehlt ihr wirklich, auch wenn sie es nicht weiß?',
    'fear': 'Was darf auf keinen Fall passieren?',
    'secret': 'Was darf niemand erfahren?',
  };
  static const _origin = {
    'age': 'Wie alt?',
    'job': 'Wovon lebt sie?',
    'past': 'Was war vor dem ersten Vorhang?',
  };
  static const _manner = {
    'look': 'Woran erkennt man sie im Dunkeln?',
    'traits': 'Wie ist sie, wenn niemand hinsieht?',
    'voice': 'Lange Sätze, kurze Sätze, Lieblingswörter?',
  };
  static const _course = {
    'arc': 'Was ist am Ende anders an ihr als am Anfang?',
  };

  Widget _fields(String title, Map<String, String> hints) => SheetPart(
    title,
    children: [
      QuietFields(
        kind: CardKind.figure,
        hints: hints,
        valueOf: (field) => _figure[field],
        onChanged: _write,
      ),
    ],
  );

  Widget _form(BuildContext context) {
    final figure = _figure, role = figure.role;
    final scheme = Theme.of(context).colorScheme;
    // What an idea said about itself when the role had a description already.
    final more = figure.inPlay ? figure.card?.text ?? '' : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FigureHead(
          story: _story,
          book: widget.book,
          figure: figure,
          actions: _actions,
          onNext: _text.requestFocus,
          onMerge: _merge,
        ),
        SheetPart(
          cardFieldLabel('text', CardKind.figure),
          top: 0,
          children: [
            StoryField(
              'text',
              kind: CardKind.figure,
              caption: false,
              value: figure.text,
              hint: 'Wer ist das, in einem Satz?',
              maxLength: figure.inPlay ? roleTextLimit : null,
              focusNode: _text,
              onChanged: (text) => _write('text', text),
            ),
            if (more.isNotEmpty)
              StoryField(
                'text',
                label: 'Außerdem auf dem Bogen',
                value: more,
                onChanged: (text) =>
                    _editor.updateCard(figure.card!.id, {'text': text}),
              ),
          ],
        ),
        if (_editor.opens(StoryArea.figures)) ...[
          FigureQuestionPart(story: _story, figure: figure),
          _fields('Antrieb', _drive),
          _fields('Herkunft', _origin),
          _fields('Auftreten', _manner),
          _fields('Im Lauf des Stücks', _course),
          const SizedBox(height: StageSpace.l),
        ],
        if (_editor.opens(StoryArea.relations))
          RelationsPart(story: _story, book: widget.book, figure: figure),
        if (_editor.opens(StoryArea.strands))
          StrandsPart(story: _story, book: widget.book, figure: figure),
        if (_editor.opens(StoryArea.notebook))
          NotesPart(story: _story, book: widget.book, figure: figure),
        if (role != null)
          SheetPart(
            'Rollenliste',
            children: [
              SideFields([
                SideField(
                  'actor',
                  label: 'Gespielt von',
                  add: 'Gespielt von',
                  hint: 'Sieht nach dem Veröffentlichen auch das Ensemble',
                  value: role.actor,
                  maxLength: 200,
                  onChanged: (text) => _editor.updateRole(role.id, actor: text),
                ),
                SideField(
                  'microphone',
                  label: 'Mikrofon',
                  add: 'Mikrofon',
                  hint: 'z. B. 3',
                  value: role.microphone,
                  maxLength: 100,
                  onChanged: (text) =>
                      _editor.updateRole(role.id, microphone: text),
                ),
              ]),
            ],
          )
        else
          SheetPart(
            'Ins Stück',
            children: [
              Text(
                _way.text,
                style: StageText.note.copyWith(
                  fontSize: 14,
                  height: 1.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (_way.action case final action?)
                Padding(
                  padding: const EdgeInsets.only(top: StageSpace.s),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton(
                      onPressed: _take,
                      child: Text(action, textAlign: TextAlign.center),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final character = widget.cast.of(_figure);
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.max(
          StageSpace.pageForWidth(box.maxWidth),
          (box.maxWidth - Breakpoints.readableWidth) / 2,
        );
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, StageSpace.l, side, 0),
              // All of it at once: a field that was opened stays open, and
              // the page does not jump, wherever one scrolls.
              sliver: SliverToBoxAdapter(child: _form(context)),
            ),
            if (character != null)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: side - StageSpace.s),
                sliver: FigureLines(
                  story: _story,
                  character: character,
                  cast: widget.cast,
                ),
              ),
            const SliverPadding(
              padding: EdgeInsets.only(bottom: StageSpace.xxl * 2),
            ),
          ],
        );
      },
    );
  }
}
