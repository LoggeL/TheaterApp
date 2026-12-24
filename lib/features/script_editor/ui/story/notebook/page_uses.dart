import 'package:flutter/material.dart';

import '../../../domain/script_editor.dart';
import '../kit/kit.dart';
import '../kit/kit_menu.dart';
import 'notebook.dart';

/// What a page can become.
enum PageUse {
  figure('Figur', 'Figur daraus machen', Icons.person_outline_rounded),
  beat('Schritt eines Strangs', 'Schritt daraus machen', Icons.adjust_rounded),
  scene('Szene', 'Szene daraus machen', Icons.curtains_outlined),
  event('Ereignis', 'Ereignis daraus machen', Icons.history_rounded);

  const PageUse(this.label, this.action, this.icon);

  /// [action] says it where other actions stand beside it.
  final String label, action;
  final IconData icon;

  /// Those that have a place in what the member sees of the story.
  static Iterable<PageUse> of(ScriptEditor editor) => values.where(
    (use) => switch (use) {
      figure => editor.opens(StoryArea.figures),
      beat => editor.opens(StoryArea.strands),
      scene => true,
      event => editor.opens(StoryArea.timeline),
    },
  );
}

/// Makes something of a page, or of what is chosen on it. The page stays and
/// is linked with it.
class UseMenu extends StatelessWidget {
  const UseMenu({
    super.key,
    required this.notebook,
    required this.id,
    required this.chosen,
  });
  final Notebook notebook;
  final String id;

  /// What is selected in the text; empty for all of it. Asked when the menu
  /// opens.
  final String Function() chosen;

  @override
  Widget build(BuildContext context) => KitMenuButton(
    label: 'Daraus machen',
    tooltip: 'Eine Figur, einen Schritt, eine Szene oder ein Ereignis',
    entries: () {
      final part = chosen(), can = _canUse(notebook, id);
      return [
        if (part.isNotEmpty)
          KitMenuEntry(
            _from(part),
            null,
            mark: const Icon(Icons.format_quote_rounded),
          ),
        for (final use in PageUse.of(notebook.editor))
          KitMenuEntry(
            use.label,
            can ? () => makeOf(context, notebook, id, use, part: part) : null,
            mark: Icon(use.icon),
          ),
      ];
    },
    child: const KitPill(
      text: 'Daraus machen',
      mark: Icon(Icons.auto_awesome_outlined),
      chosen: false,
    ),
  );
}

bool _canUse(Notebook notebook, String id) {
  final page = notebook.page(id);
  return page != null && !Notebook.isBlank(page);
}

String _from(String part) => 'Aus der Markierung „${shortened(part, 32)}“';

/// The same for a menu with other actions.
List<DeskAction> useActions(
  BuildContext context,
  Notebook notebook,
  String id, {
  required String part,
}) {
  final can = _canUse(notebook, id);
  return [
    if (part.isNotEmpty)
      DeskAction(Icons.format_quote_rounded, _from(part), null),
    for (final use in PageUse.of(notebook.editor))
      DeskAction(
        use.icon,
        use.action,
        can ? () => makeOf(context, notebook, id, use, part: part) : null,
      ),
  ];
}

/// Makes [use] of a page as one step of undo; of [part] alone when that is
/// not empty.
Future<void> makeOf(
  BuildContext context,
  Notebook notebook,
  String id,
  PageUse use, {
  String part = '',
}) async {
  final editor = notebook.editor, page = notebook.page(id);
  if (page == null) return;
  final messenger = ScaffoldMessenger.of(context);
  var strand = '';
  if (use == PageUse.beat && editor.story.strands.isNotEmpty) {
    final chosen = await pickRef(
      context,
      editor.story,
      kinds: const {RefKind.strand},
      title: 'Zu welchem Strang?',
      none: 'Noch zu keinem',
    );
    if (chosen == null || editor.card(id) == null) return;
    strand = editor.story.place(chosen)?.card?.id ?? '';
  }
  final (:title, :text) = part.isNotEmpty
      ? headed(part)
      : page.title.trim().isNotEmpty
      ? (title: page.title.trim(), text: page.text.trim())
      : headed(page.text);
  final said = editor.together(() {
    final book = editor.story;
    switch (use) {
      case PageUse.figure:
        // It may become the name of a role, and those are short.
        final name = shortened(title, 120);
        editor.link(id, editor.addFigure(name, fields: {'text': text}));
        return 'Figur „${shortened(name, 40)}“ angelegt';
      case PageUse.beat:
        final beat = editor.addBeat(strand: strand, title: title, text: text);
        editor.link(id, cardRef(beat));
        return strand.isEmpty
            ? 'Schritt angelegt'
            : 'Schritt in „${shortened(StoryBook.cardLabel(book.card(strand)!), 40)}“ '
                  'angelegt';
      case PageUse.scene:
        final scene = editor.insertScene(
          after: book.scenes.lastOrNull?.id,
          title: title,
          summary: text.length > 5000
              ? text.substring(0, cutBefore(text, 5000))
              : text,
        );
        editor.link(id, sceneRef(scene));
        return 'Szene am Ende des Stücks angelegt';
      case PageUse.event:
        final event = editor.addEvent(title: title);
        if (text.isNotEmpty) editor.updateCard(event, {'text': text});
        editor.link(id, cardRef(event));
        return 'Ereignis angelegt';
    }
  });
  showUndo(messenger, editor, said);
}

final _sign = RegExp(r'^\s*(?:(?:[-–*•]|\d{1,3}[.)]) )?(?:\[[ xX]\] )?');

/// The first line as a title, without the sign of a list. One that is too
/// long for that only lends its beginning and stays in the text.
({String title, String text}) headed(String text) {
  final plain = text.trim(), end = plain.indexOf('\n');
  final first = (end < 0 ? plain : plain.substring(0, end))
      .replaceFirst(_sign, '')
      .trim();
  return first.length > 100
      ? (title: shortened(first, 60), text: plain)
      : (title: first, text: end < 0 ? '' : plain.substring(end).trim());
}
