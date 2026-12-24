import 'package:flutter/material.dart';

import '../../domain/planning/scene_plan.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart' show NoteTarget;
import '../story/kit/kit.dart';
import 'scene_steps.dart';
import 'scene_story.dart';

/// The sheet of a scene, opened below its card: what it is to do, how tense
/// it is, which steps are told in it, who belongs to it and what was noted.
class SceneSheet extends StatefulWidget {
  const SceneSheet({
    super.key,
    required this.desk,
    required this.book,
    required this.card,
    required this.notch,
    required this.onClose,
    required this.onKey,
    this.strand,
  });
  final StoryDesk desk;
  final StoryBook book;
  final PlanCard card;

  /// How far from the left the tip stands that points to the card.
  final double notch;
  final VoidCallback onClose;

  /// The keys of the card work here as well.
  final FocusOnKeyEventCallback onKey;

  /// The strand one is looking at, for new steps.
  final String? strand;

  /// From this width on what is told stands beside what drives the scene.
  static const _twoColumns = 720.0;

  @override
  State<SceneSheet> createState() => SceneSheetState();
}

class SceneSheetState extends State<SceneSheet> {
  final _inside = FocusNode(
    debugLabel: 'scene sheet',
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// A note is being written.
  bool _noting = false;

  ScriptEditor get _editor => widget.desk.editor;
  String get _id => widget.card.scene.id;

  @override
  void dispose() {
    _inside.dispose();
    super.dispose();
  }

  /// Puts the caret into the first field.
  void begin() {
    for (final node in _inside.descendants) {
      if (node.context?.findAncestorWidgetOfExactType<EditableText>() != null) {
        return node.requestFocus();
      }
    }
  }

  void _write(String field, Object? value) =>
      _editor.writeSceneSheet(_id, {field: value});

  Future<void> _pickFigures(BuildContext context) async {
    final links = widget.book.sheetOf(_id)?.links ?? const <String>[];
    final chosen = await pickRefs(
      context,
      widget.book,
      selected: links,
      kinds: const {RefKind.figure},
      title: 'Wer soll dabei sein?',
      without: {for (final role in widget.card.roles) roleRef(role.id)},
    );
    if (chosen == null) return;
    final now = _editor.story.sheetOf(_id)?.links ?? const <String>[];
    _write('links', withPicked(now, was: links, picked: chosen));
  }

  Future<void> _pickPages(BuildContext context, List<StoryCard> pages) async {
    final before = {for (final page in pages) cardRef(page.id)};
    final chosen = await pickRefs(
      context,
      widget.book,
      selected: before.toList(),
      kinds: const {RefKind.page},
      title: 'Welche Notizen gehören dazu?',
    );
    if (chosen == null) return;
    String idOf(String ref) => ref.substring(ref.indexOf(':') + 1);
    _editor.together(() {
      for (final ref in chosen) {
        if (!before.contains(ref)) _editor.link(idOf(ref), sceneRef(_id));
      }
      for (final ref in before) {
        if (!chosen.contains(ref)) _editor.unlink(idOf(ref), sceneRef(_id));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    return Focus(
      focusNode: _inside,
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: widget.onKey,
      child: FocusTraversalGroup(
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          label: 'Szenenbogen von ${sceneName(widget.card.scene)}',
          child: Material(
            color: theme.cardTheme.color,
            shape: _SheetBorder(
              tip: widget.notch,
              side: BorderSide(color: sheetOutline(scheme)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                StageSpace.l,
                StageSpace.s,
                StageSpace.l,
                StageSpace.l,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _head(context),
                  LayoutBuilder(
                    builder: (context, box) {
                      final beside =
                          box.maxWidth >= SceneSheet._twoColumns &&
                          !StageText.isLarge(context);
                      final told = _told(context);
                      // With room for them the four questions stand there.
                      final drive = _drive(all: beside);
                      if (!beside) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            drive,
                            const SizedBox(height: StageSpace.l),
                            told,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: drive),
                          const SizedBox(width: StageSpace.xxl),
                          Expanded(child: told),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _head(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = Semantics(
      header: true,
      child: Text(
        sceneName(widget.card.scene),
        style: StageText.small.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
    final level = ChoiceMenu(
      field: 'level',
      value: widget.book.sheetOf(_id)?['level'] ?? '',
      onChanged: (level) => _write('level', level),
    );
    final close = IconButton(
      tooltip: hasKeyboard
          ? 'Szenenbogen schließen (Esc)'
          : 'Szenenbogen schließen',
      onPressed: widget.onClose,
      icon: Icon(Icons.expand_less_rounded, color: scheme.onSurfaceVariant),
    );
    if (StageText.isLarge(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: name),
              close,
            ],
          ),
          level,
          const SizedBox(height: StageSpace.s),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: StageSpace.xs),
      child: Row(
        children: [
          Expanded(child: name),
          const SizedBox(width: StageSpace.s),
          level,
          close,
        ],
      ),
    );
  }

  Widget _drive({required bool all}) {
    final sheet = widget.book.sheetOf(_id);
    return QuietFields(
      hints: const {...sceneQuestions, 'text': 'Was dir sonst dazu einfällt'},
      kind: CardKind.scene,
      always: {
        'goal',
        if (all) ...const {'conflict', 'turn', 'outcome'},
      },
      about: sceneLabel(widget.card.scene),
      valueOf: (field) => sheet?[field] ?? '',
      onChanged: _write,
    );
  }

  Widget _told(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.desk.has(StoryArea.strands)) ...[
        _Group('Schritte', [
          SceneSteps(
            desk: widget.desk,
            book: widget.book,
            sceneId: _id,
            strand: widget.strand,
          ),
        ]),
        const SizedBox(height: StageSpace.m),
      ],
      ..._figures(context),
      if (widget.desk.has(StoryArea.notebook)) ...[
        const SizedBox(height: StageSpace.m),
        _notes(context),
      ],
    ],
  );

  List<Widget> _figures(BuildContext context) {
    final book = widget.book, card = widget.card;
    final links = book.sheetOf(_id)?.links ?? const <String>[];
    RefChip chip(String ref, {VoidCallback? onRemove}) => RefChip(
      key: ValueKey(ref),
      place: book.place(ref)!,
      onTap: () => openRef(context, widget.desk, ref),
      onRemove: onRemove,
    );
    final there = [
      for (final role in card.roles)
        if (book.place(roleRef(role.id)) != null) chip(roleRef(role.id)),
    ];
    final planned = [
      for (final role in card.planned)
        if (book.place(roleRef(role.id)) != null) chip(roleRef(role.id)),
      for (final figure in plannedIn(book, card))
        chip(
          figure.ref,
          onRemove: () => _write('links', [
            for (final link in links)
              if (!book.samePlace(link, figure.ref)) link,
          ]),
        ),
      AddChip(
        'Figur',
        said: 'Figur einplanen',
        tooltip: 'Wer dabei sein soll, auch ohne Text',
        onTap: () => _pickFigures(context),
      ),
    ];
    return [
      if (there.isNotEmpty) ...[
        _Group('Figuren', [Wrap(spacing: StageSpace.s, children: there)]),
        const SizedBox(height: StageSpace.m),
      ],
      _Group(there.isEmpty ? 'Figuren' : 'Noch ohne Text', [
        Wrap(spacing: StageSpace.s, children: planned),
      ]),
    ];
  }

  Widget _notes(BuildContext context) {
    final scheme = Theme.of(context).colorScheme, book = widget.book;
    final pages = book.pagesFor(sceneRef(_id));
    return _Group('Notizen', [
      for (final note in book.source.notes)
        if (note.on == NoteTarget.scene && note.target == _id && !note.done)
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.xs),
            child: Text(
              'Am Rand: ${note.text}',
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
      Wrap(
        spacing: StageSpace.s,
        children: [
          for (final page in pages)
            RefChip(
              key: ValueKey(page.id),
              place: book.place(cardRef(page.id))!,
              onTap: () => openRef(context, widget.desk, cardRef(page.id)),
              onRemove: () => _editor.unlink(page.id, sceneRef(_id)),
            ),
          if (!_noting)
            AddChip(
              'Notiz',
              said: 'Notiz zur Szene schreiben',
              tooltip: 'Kommt ins Notizbuch, mit dieser Szene verknüpft',
              onTap: () => setState(() => _noting = true),
            ),
          if (book.pages.length > pages.length)
            AddChip(
              'Notiz verknüpfen',
              tooltip: 'Etwas, das schon im Notizbuch steht',
              onTap: () => _pickPages(context, pages),
            ),
        ],
      ),
      if (_noting)
        NameField(
          label: 'Neue Notiz',
          hint: 'Was willst du dir merken?',
          onDone: (text) {
            setState(() => _noting = false);
            if (text != null) {
              _editor.addPage(title: text, links: [sceneRef(_id)]);
            }
          },
        ),
    ]);
  }
}

/// Around an open sheet and the card it belongs to.
Color sheetOutline(ColorScheme scheme) =>
    scheme.onSurfaceVariant.withValues(alpha: .55);

/// What belongs together on the sheet, under a caption like that of a field.
class _Group extends StatelessWidget {
  const _Group(this.title, this.children);
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        header: true,
        child: Text(
          title,
          style: StoryField.captionStyle.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      ...children,
    ],
  );
}

/// The outline of a card with a small tip on top, [tip] from the left.
class _SheetBorder extends ShapeBorder {
  const _SheetBorder({required this.tip, required this.side});
  final double tip;
  final BorderSide side;

  /// How far it reaches up, and half as wide again to each side.
  static const _height = 8.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.width);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    const radius = Radius.circular(StageRadius.sheet);
    const half = _height * 1.25;
    final at =
        rect.left +
        tip.clamp(
          StageRadius.sheet + half,
          rect.width - StageRadius.sheet - half,
        );
    return Path()
      ..moveTo(rect.left, rect.top + StageRadius.sheet)
      ..arcToPoint(rect.topLeft + const Offset(16, 0), radius: radius)
      ..lineTo(at - half, rect.top)
      ..lineTo(at, rect.top - _height)
      ..lineTo(at + half, rect.top)
      ..lineTo(rect.right - StageRadius.sheet, rect.top)
      ..arcToPoint(rect.topRight + const Offset(0, 16), radius: radius)
      ..lineTo(rect.right, rect.bottom - StageRadius.sheet)
      ..arcToPoint(rect.bottomRight - const Offset(16, 0), radius: radius)
      ..lineTo(rect.left + StageRadius.sheet, rect.bottom)
      ..arcToPoint(rect.bottomLeft - const Offset(0, 16), radius: radius)
      ..close();
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect.deflate(side.width), textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) => canvas
      .drawPath(getOuterPath(rect.deflate(side.width / 2)), side.toPaint());

  @override
  ShapeBorder scale(double t) =>
      _SheetBorder(tip: tip * t, side: side.scale(t));

  @override
  bool operator ==(Object other) =>
      other is _SheetBorder && other.tip == tip && other.side == side;
  @override
  int get hashCode => Object.hash(tip, side);
}
