import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../domain/script_editor.dart';
import '../../domain/story/story_card.dart';
import '../../domain/story/story_edits.dart';
import '../story/story_desk.dart';

enum _Way { write, figure, logline }

/// A play without a scene: how it begins. With a line, an idea, a character,
/// a sentence or a text there is already, whichever comes first.
class StartPage extends StatefulWidget {
  const StartPage({
    super.key,
    required this.title,
    required this.story,
    required this.first,
    required this.onStart,
    required this.onCapture,
    required this.onPaste,
    this.autofocus = true,
    this.freely = false,
  });
  final String title;
  final StoryDesk story;

  /// The title of the first scene, or the first line right away.
  final TextEditingController first;

  /// Begins with what [first] says, which may be nothing.
  final VoidCallback onStart;
  final VoidCallback onCapture, onPaste;
  final bool autofocus;

  /// The first scene is a blank page: nothing has to be asked for it, and the
  /// first letter in [first] opens it.
  final bool freely;

  @override
  State<StartPage> createState() => _StartPageState();
}

class _StartPageState extends State<StartPage> {
  final _name = TextEditingController(), _logline = TextEditingController();
  final _focus = FocusNode();

  /// The one with an open field.
  var _way = _Way.write;

  /// The character that is being named.
  String? _figure;

  /// The page is kept while another view is shown. The character named here
  /// is done with then: the next name is that of another one.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled) return;
    _name.clear();
    _figure = null;
  }

  @override
  void dispose() {
    _name.dispose();
    _logline.dispose();
    _focus.dispose();
    super.dispose();
  }

  ScriptEditor get _editor => widget.story.editor;

  void _open(_Way way) {
    if (way == _Way.logline) {
      _logline.text = _editor.story.concept?['logline'] ?? '';
    }
    setState(() => _way = way);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  // Both are kept with every letter: whoever goes on elsewhere without Enter
  // finds them there.

  void _nameFigure(String text) {
    final name = text.trim(), figure = _editor.story.figure(_figure ?? '');
    if (figure == null) {
      if (name.isNotEmpty) _figure = _editor.addFigure(name);
    } else if (name.isEmpty) {
      _editor.deleteCard(figure.card!.id);
      _figure = null;
    } else {
      _editor.writeFigure(figure.ref, {'title': name});
    }
  }

  void _addFigure() {
    _nameFigure(_name.text);
    final figure = _figure;
    if (figure == null) return _focus.requestFocus();
    _name.clear();
    _figure = null;
    widget.story.open(figure);
  }

  void _writeLogline() {
    final text = _logline.text.trim();
    if (text.isEmpty) return _focus.requestFocus();
    _editor.writeConcept({'logline': text});
    widget.story.show(StoryArea.concept);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);

    Widget field({
      required TextEditingController text,
      required String label,
      required String done,
      required VoidCallback onDone,
      ValueChanged<String>? onChanged,
      String? hint,
      bool autofocus = false,
      bool long = false,
      int? length,
      TextCapitalization capitals = TextCapitalization.sentences,
    }) => TextField(
      key: ValueKey(label),
      controller: text,
      focusNode: _focus,
      autofocus: autofocus,
      textCapitalization: capitals,
      // Pasted text keeps its paragraphs.
      minLines: 1,
      maxLines: long ? 3 : 1,
      inputFormatters: [
        if (length != null) LengthLimitingTextInputFormatter(length),
      ],
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        suffixIcon: IconButton(
          tooltip: done,
          onPressed: onDone,
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ),
      onChanged: onChanged,
      // The field keeps the keyboard until the page takes it over.
      onEditingComplete: onDone,
    );

    final ways = [
      if (widget.freely)
        _WayRow(
          icon: Icons.edit_note_rounded,
          title: 'Losschreiben',
          note: 'Auf einem leeren Blatt',
          onTap: widget.onStart,
          below: _way != _Way.write || !widget.autofocus
              ? null
              : [
                  field(
                    text: widget.first,
                    label: 'Der erste Satz',
                    done: 'Leeres Blatt öffnen',
                    onDone: widget.onStart,
                    autofocus: true,
                    long: true,
                  ),
                ],
        )
      else
        _WayRow(
          icon: Icons.edit_note_rounded,
          title: 'Losschreiben',
          note: 'Mit der ersten Szene, ihr Titel darf fehlen',
          // With the field open there is nothing left to ask.
          onTap: () =>
              _way == _Way.write ? widget.onStart() : _open(_Way.write),
          below: _way != _Way.write
              ? null
              : [
                  field(
                    text: widget.first,
                    label: 'Titel der ersten Szene',
                    hint: 'Darf auch leer bleiben',
                    done: 'Erste Szene beginnen',
                    onDone: widget.onStart,
                    autofocus: widget.autofocus,
                  ),
                  const SizedBox(height: StageSpace.s),
                  Text(
                    'Auch der erste Satz geht hier: „ANNA: Ist da jemand?“ Der '
                    'Doppelpunkt sagt, wer spricht. In der Szene bringt jedes '
                    'Enter die nächste Zeile, ein Schrägstrich am Anfang '
                    'öffnet Regie, Licht und Ton.',
                    style: quiet,
                  ),
                ],
        ),
      if (_editor.hasStory)
        _WayRow(
          icon: Icons.lightbulb_outline_rounded,
          title: 'Eine Idee festhalten',
          note: 'Ein Bild, ein Satz, eine Frage. Kommt ins Notizbuch',
          onTap: widget.onCapture,
        ),
      if (_editor.hasStory)
        _WayRow(
          icon: Icons.person_outline_rounded,
          title: 'Eine Figur',
          note: 'Wer geht dir nicht aus dem Kopf?',
          onTap: () => _way == _Way.figure ? _addFigure() : _open(_Way.figure),
          below: _way != _Way.figure
              ? null
              : [
                  field(
                    text: _name,
                    label: 'Name der Figur',
                    done: 'Figur anlegen',
                    onDone: _addFigure,
                    onChanged: _nameFigure,
                    length: roleNameLimit,
                    capitals: TextCapitalization.words,
                  ),
                ],
        ),
      if (_editor.hasStory)
        _WayRow(
          icon: Icons.auto_stories_outlined,
          title: 'Der Stoff in einem Satz',
          note: 'Wer will was, und was steht im Weg?',
          onTap: () =>
              _way == _Way.logline ? _writeLogline() : _open(_Way.logline),
          below: _way != _Way.logline
              ? null
              : [
                  field(
                    text: _logline,
                    label: 'Worum geht es?',
                    done: 'Satz festhalten',
                    onDone: _writeLogline,
                    onChanged: (text) =>
                        _editor.writeConcept({'logline': text}),
                    length: cardFieldLimit('logline'),
                  ),
                ],
        ),
      _WayRow(
        icon: Icons.content_paste_rounded,
        title: 'Vorhandenen Text einfügen',
        note: 'Aus einem anderen Programm, mit Rollen und Szenen',
        onTap: widget.onPaste,
      ),
    ];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(
          horizontal: StageSpace.l,
          vertical: StageSpace.xl,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
                child: Text(widget.title, style: StageText.page),
              ),
              const SizedBox(height: StageSpace.xs),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
                child: Text(
                  'Noch ist alles offen. Womit fängst du an?',
                  style: StageText.row.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
              const SizedBox(height: StageSpace.l),
              for (final (i, way) in ways.indexed) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: StageSpace.s,
                    endIndent: StageSpace.s,
                    color: scheme.outlineVariant.withValues(alpha: .6),
                  ),
                way,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One way to begin, with what it needs to know [below] it.
class _WayRow extends StatelessWidget {
  const _WayRow({
    required this.icon,
    required this.title,
    required this.note,
    required this.onTap,
    this.below,
  });
  final IconData icon;
  final String title, note;
  final VoidCallback onTap;
  final List<Widget>? below;

  static const _icon = 22.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final large = StageText.isLarge(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Semantics(
            button: true,
            child: InkWell(
              onTap: onTap,
              borderRadius: StageRadius.controlAll,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 60),
                child: Padding(
                  padding: const EdgeInsets.all(StageSpace.s),
                  child: Row(
                    children: [
                      Icon(icon, size: _icon, color: scheme.onSurfaceVariant),
                      const SizedBox(width: StageSpace.m),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: StageText.row),
                            Text(
                              note,
                              style: StageText.note.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (below case final below?)
          Padding(
            padding: EdgeInsetsDirectional.only(
              start: large ? StageSpace.s : StageSpace.s + _icon + StageSpace.m,
              end: StageSpace.s,
              top: StageSpace.s,
              bottom: StageSpace.l,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: below,
            ),
          ),
      ],
    );
  }
}
