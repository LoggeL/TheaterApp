import 'package:flutter/material.dart';

import '../../../domain/script_editor.dart';
import '../../../domain/script_mentions.dart';
import '../../../domain/script_source.dart';
import '../../actions/role_dialog.dart' show atPlaces;
import '../kit/kit.dart';
import '../wishes/person_label.dart';
import '../wishes/person_picker.dart';

/// Name, weight, colour and person. The name of an idea is written as one
/// types. That of a role stands in every line and in the directions, so it
/// changes there once, when one is done with it: half a name would be taken
/// for a word in them.
class FigureHead extends StatefulWidget {
  const FigureHead({
    super.key,
    required this.story,
    required this.book,
    required this.figure,
    required this.actions,
    required this.onNext,
    required this.onMerge,
  });
  final StoryDesk story;
  final StoryBook book;
  final Figure figure;
  final List<DeskAction> Function() actions;

  /// Enter in the name.
  final VoidCallback onNext;

  /// Joins this character with the role that has the name already.
  final ValueChanged<Figure> onMerge;

  @override
  State<FigureHead> createState() => _FigureHeadState();
}

class _FigureHeadState extends State<FigureHead> {
  final _focus = FocusNode(debugLabel: 'name');

  /// The new name of a role, not taken over yet.
  String? _draft;

  /// Where else the old one stands, counted once for each new one.
  ({String name, int places})? _mentions;

  ScriptEditor get _editor => widget.story.editor;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _take();
    });
  }

  @override
  void dispose() {
    // Another character was opened meanwhile. While the page is taken down
    // nobody can be told of a change.
    if (_draft case final draft?) {
      final editor = _editor, role = widget.figure.role;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final name = roleName(draft);
        if (role == null || name.isEmpty || name == roleName(role.name)) return;
        if (editor.roleCalled(name, except: role.id) != null) return;
        editor.renameRole(role.id, name);
      });
    }
    _focus.dispose();
    super.dispose();
  }

  void _write(String text) {
    if (widget.figure.inPlay) {
      setState(() => _draft = text);
    } else {
      _editor.writeFigure(widget.figure.ref, {'title': text});
    }
  }

  /// Puts the new name of the role into the script. One that is taken stays
  /// in the field with what can be done about it.
  void _take() {
    final draft = _draft, role = widget.figure.role;
    if (draft == null || role == null || !mounted) return;
    final name = roleName(draft);
    if (name.isEmpty || name == roleName(role.name)) {
      return setState(() => _draft = null);
    }
    if (_editor.roleCalled(name, except: role.id) != null) return;
    final messenger = ScaffoldMessenger.of(context);
    final places = _editor.renameRole(role.id, name);
    setState(() => _draft = null);
    showUndo(
      messenger,
      _editor,
      [
        '${role.name} heißt jetzt $name',
        if (places > 0) 'auch ${atPlaces(places)} in Regie und Cues',
      ].join(', '),
    );
  }

  /// What becomes of the name that is being written.
  Widget? _hint(BuildContext context) {
    final draft = _draft, role = widget.figure.role;
    if (draft == null || role == null) return null;
    final scheme = Theme.of(context).colorScheme;
    final name = roleName(draft);
    if (name == roleName(role.name)) return null;
    Widget note(String text, {Color? color}) => Semantics(
      liveRegion: true,
      child: Text(
        text,
        style: StageText.note.copyWith(color: color ?? scheme.onSurfaceVariant),
      ),
    );
    if (name.isEmpty) return note('Eine Rolle braucht einen Namen.');
    final taken = _editor.roleCalled(name, except: role.id);
    if (taken == null) {
      if (_mentions?.name != name) {
        _mentions = (
          name: name,
          places: _editor.mentionsOf(role.id, newName: name).length,
        );
      }
      final places = _mentions!.places;
      return note(
        places == 0
            ? 'Gilt dann in allen Zeilen.'
            : 'Gilt dann in allen Zeilen, auch ${atPlaces(places)} in Regie '
                  'und Cues.',
      );
    }
    final other = widget.book.figure(roleRef(taken.id));
    return Wrap(
      spacing: StageSpace.s,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        note('${taken.name} gibt es schon.', color: scheme.error),
        if (other != null)
          TextButton(
            onPressed: () {
              _draft = null;
              widget.onMerge(other);
            },
            child: const Text('Zusammenführen'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final figure = widget.figure, ref = figure.ref, story = widget.story;
    void write(String field, String value) =>
        _editor.writeFigure(ref, {field: value});
    return StoryPageHead(
      eyebrow: figure.inPlay ? 'Rolle im Stück' : 'Einfall, noch keine Rolle',
      title: _draft ?? figure.name,
      titleHint: 'Name der Figur',
      titleFocus: _focus,
      maxLength: roleNameLimit,
      onTitle: _write,
      onEnter: () {
        _take();
        widget.onNext();
      },
      actions: [
        MoreMenu(
          tooltip: figure.name.isEmpty
              ? 'Mehr zu dieser Figur'
              : 'Mehr zu ${figure.name}',
          items: widget.actions,
        ),
      ],
      below: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ?_hint(context),
          if (_editor.opens(StoryArea.figures))
            Wrap(
              spacing: StageSpace.s,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceMenu(
                  field: 'weight',
                  kind: CardKind.figure,
                  value: figure.weight,
                  onChanged: (value) => write('weight', value),
                ),
                ColorMenu(
                  named: figure['color'].isNotEmpty,
                  value: figure['color'],
                  label: 'Farbe der Figur',
                  onChanged: (value) => write('color', value),
                ),
                if (_editor.opens(StoryArea.wishes))
                  WishCastBuilder(
                    story: story,
                    book: widget.book,
                    builder: (context, cast) {
                      void pick() =>
                          pickWishes(context, story: story, figure: ref);
                      final person = cast.castOf(ref);
                      return person == null || person.isOpen
                          ? AddChip(
                              'Wer spielt das?',
                              said: 'Wunschbesetzung wählen',
                              tooltip: 'Wen stellst du dir beim Schreiben vor?',
                              onTap: pick,
                            )
                          : PersonLabel(
                              cast: person,
                              controller: story.controller,
                              large: true,
                              onTap: pick,
                            );
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
