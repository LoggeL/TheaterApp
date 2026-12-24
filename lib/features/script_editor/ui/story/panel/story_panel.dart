import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../domain/script_source.dart';
import '../../planning/planning_parts.dart' show SourceBuilder;
import '../capture/capture_dialog.dart';
import '../kit/kit.dart';
import 'panel_pages.dart';
import 'panel_people.dart';
import 'panel_steps.dart';
import 'scene_story.dart';

/// What the story says about the scene being written, beside the manuscript.
class StoryPanel extends StatefulWidget {
  const StoryPanel({
    super.key,
    required this.story,
    required this.scene,
    this.onOpened,
  });
  final StoryDesk story;

  /// The id of the scene one is in.
  final ValueListenable<String?> scene;

  /// After another page was opened, for a sheet to close.
  final VoidCallback? onOpened;

  @override
  State<StoryPanel> createState() => _StoryPanelState();
}

class _StoryPanelState extends State<StoryPanel> {
  final _focus = FocusNode(
    debugLabel: 'story panel',
    canRequestFocus: false,
    skipTraversal: true,
  );
  ModalRoute<Object?>? _route;

  /// The scene that is shown. It is not always the one of [StoryPanel.scene]:
  /// with the caret in the panel the manuscript has none, and then says what
  /// is on top of the page. The field one writes in must not go because of
  /// that.
  late String? _scene = widget.scene.value;
  late var _reader = SceneReader(_scene ?? '');

  @override
  void initState() {
    super.initState();
    widget.scene.addListener(_follow);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void didUpdateWidget(StoryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scene != widget.scene) {
      oldWidget.scene.removeListener(_follow);
      widget.scene.addListener(_follow);
    }
    if (oldWidget.story != widget.story || oldWidget.scene != widget.scene) {
      _scene = widget.scene.value;
      _reader = SceneReader(_scene ?? '');
    }
  }

  @override
  void dispose() {
    widget.scene.removeListener(_follow);
    _focus.dispose();
    super.dispose();
  }

  /// Whether one turned to something else since the caret came here. On a
  /// phone or tablet the field keeps it after a tap beside the panel.
  bool _left = false;

  /// On to the scene one is in, unless one is writing here or in something
  /// that was opened from here.
  void _follow() {
    final now = widget.scene.value;
    if (!mounted ||
        now == _scene ||
        _focus.hasFocus && !_left ||
        !(_route?.isCurrent ?? true)) {
      return;
    }
    setState(() {
      _scene = now;
      _reader = SceneReader(now ?? '');
    });
  }

  void _focused(bool here) {
    if (here) _left = false;
    // Lost to nothing, it is likely to come back with the next click.
    final now = FocusManager.instance.primaryFocus;
    if (!here && now != null && now is! FocusScopeNode) _follow();
  }

  void _open(String ref) {
    if (widget.story.editor.story.place(ref) == null) return;
    widget.onOpened?.call();
    widget.story.open(ref);
  }

  void _capture(BuildContext context) => unawaited(
    captureThought(
      context,
      widget.story,
      sceneId: _scene,
      onOpened: widget.onOpened,
    ),
  );

  Object _read(ScriptSource source) =>
      _reader(source) ??
      (source.scenes.isEmpty
          ? 'Sobald es eine Szene gibt, steht hier, was sie erzählen soll.'
          : 'Geh im Text in eine Szene, dann steht hier, was sie erzählen '
                'soll.');

  @override
  Widget build(BuildContext context) {
    final panel = Focus(
      focusNode: _focus,
      onFocusChange: _focused,
      child: TapRegion(
        onTapInside: (_) => _left = false,
        onTapOutside: (_) {
          _left = _route?.isCurrent ?? true;
          _follow();
        },
        child: MouseRegion(
          opaque: false,
          onExit: (_) => _follow(),
          child: SourceBuilder<Object>(
            key: ValueKey((widget.story, _scene)),
            editor: widget.story.editor,
            cards: true,
            make: _read,
            builder: (context, shown) => shown is SceneStory
                ? _ScenePage(
                    story: widget.story,
                    view: shown,
                    onOpen: _open,
                    onCapture: _capture,
                  )
                : StoryEmpty(
                    icon: Icons.auto_stories_outlined,
                    text: shown as String,
                    action: widget.story.editor.access.value.takesThoughts
                        ? 'Gedanke festhalten'
                        : null,
                    onAction: () => _capture(context),
                  ),
          ),
        ),
      ),
    );
    if (widget.onOpened == null) return panel;
    // In a sheet the messages of the page would lie below it, and the
    // keyboard above.
    return ScaffoldMessenger(
      child: Scaffold(backgroundColor: Colors.transparent, body: panel),
    );
  }
}

class _ScenePage extends StatefulWidget {
  const _ScenePage({
    required this.story,
    required this.view,
    required this.onOpen,
    required this.onCapture,
  });
  final StoryDesk story;
  final SceneStory view;
  final ValueChanged<String> onOpen;
  final ValueChanged<BuildContext> onCapture;

  @override
  State<_ScenePage> createState() => _ScenePageState();
}

class _ScenePageState extends State<_ScenePage> {
  /// Whose rows are open; they are so in every scene.
  static final _openIn = Expando<Set<String>>();
  late final _open = _openIn[widget.story] ??= {};

  /// Writing in one part leaves the others as they are.
  final _head = KeptPart(), _aim = KeptPart();
  final _steps = KeptPart(), _pages = KeptPart();

  void _toggle(String ref) =>
      setState(() => _open.remove(ref) || _open.add(ref));

  @override
  Widget build(BuildContext context) {
    final view = widget.view, editor = widget.story.editor;
    final id = view.scene.id, sheet = view.sheet;
    void write(String field, String text) =>
        editor.writeSceneSheet(id, {field: text});
    final has = editor.opens;
    return ListView(
      padding: const EdgeInsets.only(
        top: StageSpace.l,
        // A field that is scrolled to does not end at the very edge.
        bottom: StageSpace.xxl * 2,
      ),
      children: [
        _head(
          [
            view.title,
            view.number,
            view.act,
            view.scene.parked,
            sheet?['level'],
          ],
          () => Padding(
            padding: const EdgeInsets.symmetric(horizontal: panelSide),
            child: StoryPageHead(
              eyebrow: [
                if (view.scene.parked) 'In der Ablage',
                if (view.title.isNotEmpty && view.number.isNotEmpty)
                  view.number,
                if (view.act?.title.trim() case final act? when act.isNotEmpty)
                  act,
              ].join(' · ').ifEmpty(null),
              title: view.title.isNotEmpty
                  ? view.title
                  : view.number.ifEmpty('Szene ohne Titel')!,
              below: !has(StoryArea.scenes)
                  ? null
                  : Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ChoiceMenu(
                        field: 'level',
                        value: sheet?['level'] ?? '',
                        onChanged: (level) => write('level', level),
                      ),
                    ),
            ),
          ),
        ),
        if (has(StoryArea.scenes))
          _aim(
            [sheet],
            () => Padding(
              padding: const EdgeInsets.symmetric(horizontal: panelSide),
              child: QuietFields(
                kind: CardKind.scene,
                hints: {
                  ...sceneQuestions,
                  if (sheet?.text.isNotEmpty ?? false)
                    'text': 'Was dir sonst dazu einfällt',
                },
                valueOf: (field) => sheet?[field] ?? '',
                onChanged: write,
              ),
            ),
          ),
        if (has(StoryArea.strands))
          _steps(
            [
              for (final list in [view.strands, view.others])
                for (final here in list) ...[
                  here.strand,
                  ...here.steps,
                  here.course,
                ],
            ],
            () => StepsHere(editor: editor, view: view, onOpen: widget.onOpen),
          ),
        if (view.people.isNotEmpty && has(StoryArea.figures))
          const Padding(
            key: ValueKey('people'),
            padding: EdgeInsets.symmetric(horizontal: panelSide),
            child: SectionHead('Wer dabei ist'),
          ),
        for (final person in view.people)
          if (has(StoryArea.figures))
            Kept(
              key: ValueKey(person.figure.ref),
              value: (
                person.figure.role,
                person.figure.card,
                person.planned,
                _open.contains(person.figure.ref),
              ),
              builder: (_) => PersonRow(
                editor: editor,
                person: person,
                open: _open.contains(person.figure.ref),
                onToggle: () => _toggle(person.figure.ref),
                onOpen: widget.onOpen,
              ),
            ),
        if (has(StoryArea.notebook))
          _pages(
            [
              for (final PageHere(:page, :about) in view.pages) ...[
                page,
                about,
              ],
            ],
            () => Padding(
              key: const ValueKey('pages'),
              padding: const EdgeInsets.only(top: StageSpace.s),
              child: PagesHere(
                pages: view.pages,
                onOpen: widget.onOpen,
                onAdd: () => widget.onCapture(context),
              ),
            ),
          ),
      ],
    );
  }
}

extension on String {
  String? ifEmpty(String? other) => isEmpty ? other : this;
}
