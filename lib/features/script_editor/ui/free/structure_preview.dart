import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/format.dart';
import '../../../../shared/layout/breakpoints.dart';
import '../../../../shared/widgets/notice_bar.dart';
import '../../../../shared/widgets/whole_words.dart';
import '../../domain/free/free_text.dart';
import '../../domain/planning/scene_plan.dart' show sceneName;
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../../domain/story/story_text.dart' show shortened;
import '../actions/edit_dialogs.dart' show chooseSpeakers;
import '../actions/line_actions.dart';
import '../line_look.dart';
import '../panels/panel_parts.dart';
import '../planning/planning_parts.dart' show commandKey, hasKeyboard;
import 'plan_draft.dart';

/// What somebody decided about the preview. Null when it was only closed.
sealed class StructureChoice {
  const StructureChoice();
}

/// The scene is put in order like this.
class StructureTaken extends StructureChoice {
  const StructureTaken(this.plan);
  final StructurePlan plan;
}

/// It stays as it is written.
class StructureLeft extends StructureChoice {
  const StructureLeft();
}

/// The text says something else by now: once more from the beginning.
class StructureAgain extends StructureChoice {
  const StructureAgain();
}

/// Shows the lines [text] is to become before anything changes: the words as
/// they were written, who speaks, and what was not clear. Who speaks can be
/// put right here, the words cannot be touched. [note] says why something was
/// left open.
Future<StructureChoice?> showStructurePreview(
  BuildContext context,
  ScriptEditor editor,
  String sceneId, {
  required String text,
  required StructurePlan plan,
  String? note,
}) {
  final size = MediaQuery.sizeOf(context);
  final page = _Preview(
    editor: editor,
    sceneId: sceneId,
    text: text,
    plan: plan,
    note: note,
  );
  return showDialog<StructureChoice>(
    context: context,
    builder: (_) => size.width < Breakpoints.compact
        ? Dialog.fullscreen(child: SafeArea(child: page))
        : Dialog(
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: 760,
              height: math.min(size.height * .88, 900),
              child: page,
            ),
          ),
  );
}

class _Preview extends StatefulWidget {
  const _Preview({
    required this.editor,
    required this.sceneId,
    required this.text,
    required this.plan,
    required this.note,
  });
  final ScriptEditor editor;
  final String sceneId, text;
  final StructurePlan plan;
  final String? note;

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  late final _draft = PlanDraft(widget.plan, widget.editor.source.roles);
  late final _title = switch (widget.editor.source.scenes
      .where((s) => s.id == widget.sceneId)
      .firstOrNull) {
    final scene? => sceneName(scene),
    null => null,
  };

  /// How many words were written, whoever says them.
  late final _words = _word.allMatches(widget.text).length;
  static final _word = RegExp(
    r"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*",
    unicode: true,
  );

  late final _written = widget.editor.draft(widget.sceneId);

  final _scroll = ScrollController(), _menu = MenuController();
  final _list = FocusNode(debugLabel: 'lines of the preview');
  final _anchor = GlobalKey();

  /// The lines that are laid out.
  final _rows = <int, BuildContext>{};

  /// The line the keys are for, and the one whose menu is open.
  int _at = 0;
  List<DeskAction> _actions = const [];

  /// Not one word is missing, new or changed in the lines as they are now.
  late bool _same;
  void _compare() => _same = sameWords(widget.text, _draft.plan);

  bool get _outdated => _written.value != widget.text;
  bool get _can => _same && !_outdated;

  @override
  void initState() {
    super.initState();
    _compare();
    // Before the page hears of it: it says so.
    _draft.addListener(_compare);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _list.dispose();
    _draft.dispose();
    super.dispose();
  }

  void _take() {
    if (_can) Navigator.pop(context, StructureTaken(_draft.plan));
  }

  // --------------------------------------------------------------- Lines

  List<DeskAction> _choices(int i) {
    final line = _draft[i];
    final speaks = line.kind == BlockKind.dialogue;
    return [
      if (_draft.isOpen(i) && (!speaks || line.role != null))
        DeskAction(Icons.check_rounded, 'Stimmt so', () => _draft.settle(i)),
      if (_draft.cueOf(i) case final cue?)
        DeskAction(
          cue.icon,
          cue.label,
          () => _draft.cue(i),
          color: cue.color,
          checked: line.kind == cue,
        ),
      DeskAction(
        BlockKind.direction.icon,
        BlockKind.direction.label,
        () => _draft.direct(i),
        color: BlockKind.direction.color,
        checked: line.kind == BlockKind.direction,
        keys: hasKeyboard ? '0' : null,
      ),
      for (final (n, name) in _draft.choices.indexed)
        DeskAction(
          name.contains(' & ')
              ? Icons.people_outline_rounded
              : Icons.person_outline_rounded,
          name,
          () => _draft.speak(i, name),
          checked: speaks && line.role == name,
          keys: hasKeyboard && n < 9 ? '${n + 1}' : null,
        ),
      DeskAction(
        Icons.group_add_outlined,
        'Andere oder mehrere …',
        () => _askFor(i),
      ),
    ];
  }

  Future<void> _askFor(int i) async {
    final names = await chooseSpeakers(
      context,
      title: 'Wer spricht?',
      roles: [
        for (final name in _draft.people) (id: name, name: name, note: ''),
      ],
      picked: {..._draft.speakersOf(i)},
      create: roleName,
      touch: !hasKeyboard,
    );
    if (names != null && mounted) _draft.speak(i, names.join(' & '));
  }

  void _open(int i) {
    final row = _rows[i], actions = _choices(i);
    setState(() => _at = i);
    if (!hasKeyboard) {
      final text = shortened(_draft[i].text, 60);
      showActionSheet(context, '„$text“', actions);
      return;
    }
    final box = row?.findRenderObject(), anchor = _anchor.currentContext;
    if (box is! RenderBox || anchor == null) return;
    setState(() => _actions = actions);
    final below = box.localToGlobal(
      Offset(StageSpace.l, math.min(box.size.height, 40)),
      ancestor: anchor.findRenderObject(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _menu.open(position: below);
    });
  }

  void _goTo(int i, {bool far = false}) {
    setState(() => _at = i);
    _list.requestFocus();
    unawaited(_reveal(i, far: far));
  }

  /// Scrolls to the line [i]. Those far away are not laid out yet: then it
  /// comes closer by what a line measures, until it is there.
  Future<void> _reveal(int i, {required bool far}) async {
    for (var tries = 0; tries < 30 && mounted; tries++) {
      final row = _rows[i];
      if (row != null && row.mounted) {
        if (far) return Scrollable.ensureVisible(row, alignment: .3);
        for (final policy in const [
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ]) {
          await Scrollable.ensureVisible(row, alignmentPolicy: policy);
          if (!row.mounted) return;
        }
        return;
      }
      if (_rows.isEmpty) return;
      final first = _rows.keys.reduce(math.min);
      final last = _rows.keys.reduce(math.max);
      final at = _scroll.position;
      final line = (at.viewportDimension + 500) / (last - first + 1);
      final away = i < first ? i - first : i - last;
      at.jumpTo(
        (at.pixels + away * line).clamp(at.minScrollExtent, at.maxScrollExtent),
      );
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  void _nextOpen() {
    // The one the keys are at counts as well, unless it is done.
    final next = _draft.openAfter(_list.hasFocus ? _at : _at - 1);
    if (next != null) _goTo(next, far: true);
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_list.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final last = _draft.length - 1;
    final to = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp => _at - 1,
      LogicalKeyboardKey.arrowDown => _at + 1,
      LogicalKeyboardKey.pageUp => _at - 8,
      LogicalKeyboardKey.pageDown => _at + 8,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => last,
      _ => null,
    };
    if (to != null) {
      _goTo(to.clamp(0, last));
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter ||
        event.logicalKey == LogicalKeyboardKey.space) {
      unawaited(_reveal(_at, far: false).then((_) => _open(_at)));
      return KeyEventResult.handled;
    }
    final number = int.tryParse(event.character ?? '');
    if (number == null) return KeyEventResult.ignored;
    final choices = _draft.choices;
    if (number == 0) {
      _draft.direct(_at);
    } else if (number <= choices.length) {
      _draft.speak(_at, choices[number - 1]);
    }
    return KeyEventResult.handled;
  }

  // --------------------------------------------------------------- Roles

  List<DeskAction> _rolesFor(String name) => [
    DeskAction(
      Icons.person_add_alt_1_outlined,
      'Als neue Rolle anlegen',
      () => _draft.accept(name),
      checked: true,
    ),
    for (final other in _draft.choices)
      if (other != name && !other.contains(' & '))
        DeskAction(
          Icons.person_outline_rounded,
          'Das ist $other',
          () => _draft.rename(name, other),
        ),
    DeskAction(Icons.edit_outlined, 'Anders nennen …', () async {
      final other = await _askName(context, name);
      if (other != null && mounted) _draft.rename(name, other);
    }),
  ];

  // --------------------------------------------------------------- Build

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      for (final control in const [true, false])
        SingleActivator(
          LogicalKeyboardKey.enter,
          control: control,
          meta: !control,
        ): _take,
    },
    child: ListenableBuilder(
      listenable: Listenable.merge([_draft, _written]),
      builder: (context, _) => DiscardGuard(
        dirty: _draft.isTouched && _can,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _head(context),
            Divider(
              height: 1,
              thickness: 1,
              color: Theme.of(
                context,
              ).colorScheme.outlineVariant.withValues(alpha: .6),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => _body(
                  context,
                  stacked:
                      box.maxWidth < Breakpoints.compact ||
                      StageText.isLarge(context),
                ),
              ),
            ),
            _foot(context),
          ],
        ),
      ),
    ),
  );

  Widget _head(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final green = StageTheme.tintedLabel(
      StageTheme.green,
      theme.brightness,
    ).foreground;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.l,
        StageSpace.m,
        StageSpace.xs,
        StageSpace.m,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.34,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_title case final title?)
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: StageText.note.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  Semantics(
                    header: true,
                    child: const WholeText(
                      'So wird die Szene gegliedert',
                      style: StageText.spotlight,
                    ),
                  ),
                  if (_can) ...[
                    const SizedBox(height: StageSpace.xs),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.check_circle_outline_rounded,
                          size: 18,
                          color: green,
                        ),
                        const SizedBox(width: StageSpace.xs + 2),
                        Expanded(
                          child: Text(
                            _words == 1
                                ? 'Dein Wort ist unverändert.'
                                : 'Alle $_words Wörter sind unverändert.',
                            key: const ValueKey('structure-words'),
                            style: StageText.chip.copyWith(color: green),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Schließen',
            onPressed: () => Navigator.maybePop(context),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, {required bool stacked}) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final added = _draft.newRoles;
    return MenuAnchor(
      key: _anchor,
      controller: _menu,
      style: menuStyle(context),
      consumeOutsideTap: true,
      onClose: () {
        if (mounted) _list.requestFocus();
      },
      menuChildren: menuButtons(context, _actions, focusFirst: true),
      child: Scrollbar(
        controller: _scroll,
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                StageSpace.l,
                StageSpace.m,
                StageSpace.l,
                0,
              ),
              sliver: SliverList.list(
                children: [
                  if (!_same)
                    const Padding(
                      padding: EdgeInsets.only(bottom: StageSpace.m),
                      child: NoticeBar(
                        'Hier stimmt nicht jedes Wort mit deinem Text '
                        'überein. Deshalb lässt sich das nicht übernehmen.',
                        key: ValueKey('structure-words-lost'),
                        icon: Icons.error_outline_rounded,
                        tone: NoticeTone.error,
                      ),
                    )
                  else if (_outdated)
                    const Padding(
                      padding: EdgeInsets.only(bottom: StageSpace.m),
                      child: NoticeBar(
                        'Der Text der Szene hat sich inzwischen geändert. '
                        'Gliedere ihn noch einmal.',
                        key: ValueKey('structure-outdated'),
                        icon: Icons.history_edu_outlined,
                      ),
                    ),
                  if (widget.note case final note?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: StageSpace.m),
                      child: NoticeBar(
                        note,
                        key: const ValueKey('structure-note'),
                        icon: Icons.info_outline_rounded,
                        tone: NoticeTone.neutral,
                      ),
                    ),
                  if (added.isNotEmpty) _newRoles(context, added),
                  Text(
                    'Stimmt eine Zeile nicht? '
                    '${hasKeyboard ? 'Klicke' : 'Tippe'} sie an.',
                    style: quiet,
                  ),
                  const SizedBox(height: StageSpace.s),
                ],
              ),
            ),
            Focus(
              focusNode: _list,
              // Not the button below: the preview may open by itself, while
              // somebody presses Enter for something else.
              autofocus: true,
              includeSemantics: false,
              onKeyEvent: _key,
              child: ListenableBuilder(
                listenable: _list,
                builder: (context, _) => SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    StageSpace.s,
                    0,
                    StageSpace.s,
                    StageSpace.xl,
                  ),
                  sliver: SliverList.builder(
                    itemCount: _draft.length,
                    itemBuilder: (context, i) => _Line(
                      key: ValueKey('structure-line-$i'),
                      line: _draft[i],
                      index: i,
                      rows: _rows,
                      stacked: stacked,
                      open: _draft.isOpen(i),
                      settled: _draft.isSettled(i),
                      active: hasKeyboard && _list.hasFocus && i == _at,
                      onTap: () => _open(i),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _newRoles(BuildContext context, Map<String, int> added) {
    final scheme = Theme.of(context).colorScheme;
    final one = added.length == 1;
    // Nothing to compare with where it is the only one.
    final others = _draft.choices.length > 1;
    return Padding(
      padding: const EdgeInsets.only(bottom: StageSpace.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(one ? 'Neue Rolle' : 'Neue Rollen', style: StageText.chip),
          Text(
            [
              one ? 'Sie wird angelegt.' : 'Sie werden angelegt.',
              if (others)
                'Gibt es ${one ? 'sie' : 'eine'} schon unter anderem Namen, '
                    '${hasKeyboard ? 'klicke' : 'tippe'} sie an.',
            ].join(' '),
            style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: StageSpace.s),
          Wrap(
            spacing: StageSpace.s,
            runSpacing: StageSpace.s,
            children: [
              for (final MapEntry(key: name, value: count) in added.entries)
                MoreButton(
                  key: ValueKey('structure-role-$name'),
                  title: name,
                  touch: !hasKeyboard,
                  actions: () => _rolesFor(name),
                  button: (focus, open) => OutlinedButton(
                    focusNode: focus,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: StageSpace.m,
                      ),
                    ),
                    onPressed: open,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text.rich(
                            TextSpan(
                              text: name,
                              children: [
                                TextSpan(
                                  text:
                                      '  ${Fmt.count(count, 'Zeile', 'Zeilen')}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w400,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            style: StageText.chip,
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(Icons.expand_more_rounded, size: 18),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _foot(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final open = _draft.open;
    final amber = StageTheme.amberTone.of(theme.brightness);
    final speakers = _draft.speakers.length;
    final Widget state = open > 0 && _can
        ? TextButton.icon(
            key: const ValueKey('structure-open'),
            style: TextButton.styleFrom(
              foregroundColor: scheme.onSurface,
              padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
              alignment: AlignmentDirectional.centerStart,
            ),
            onPressed: _nextOpen,
            icon: Icon(Icons.help_outline_rounded, size: 20, color: amber),
            label: Text(
              open == 1
                  ? 'Eine unklare Zeile ansehen'
                  : '$open unklare Zeilen ansehen',
            ),
          )
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
            child: Text(
              [
                Fmt.count(_draft.length, 'Zeile', 'Zeilen'),
                if (speakers > 0) Fmt.count(speakers, 'Rolle', 'Rollen'),
              ].join(', '),
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
          );
    final stay = TextButton(
      onPressed: () => Navigator.pop(context, const StructureLeft()),
      child: const Text('Weiter frei schreiben'),
    );
    final Widget go = _can
        ? Tooltip(
            message: hasKeyboard ? '$commandKey+Enter' : '',
            child: FilledButton(
              key: const ValueKey('structure-take'),
              onPressed: _take,
              child: const Text('Übernehmen'),
            ),
          )
        : FilledButton(
            key: const ValueKey('structure-again'),
            onPressed: () => Navigator.pop(context, const StructureAgain()),
            child: const Text('Noch einmal gliedern'),
          );
    return Material(
      color: theme.cardTheme.color ?? scheme.surface,
      shape: Border(
        top: BorderSide(color: scheme.outlineVariant.withValues(alpha: .6)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: StageSpace.m,
          vertical: StageSpace.s,
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final live = Semantics(
              container: true,
              liveRegion: true,
              child: state,
            );
            if (StageText.isLarge(context)) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [live, go, stay],
              );
            }
            if (box.maxWidth < Breakpoints.compact) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  live,
                  const SizedBox(height: StageSpace.xs),
                  Row(
                    children: [
                      Expanded(child: stay),
                      const SizedBox(width: StageSpace.s),
                      Expanded(child: go),
                    ],
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: live,
                  ),
                ),
                stay,
                const SizedBox(width: StageSpace.s),
                go,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// One line as it will stand in the script. All of it is a button: what can
/// be changed is who speaks, or that nobody does.
class _Line extends StatefulWidget {
  const _Line({
    super.key,
    required this.line,
    required this.index,
    required this.rows,
    required this.stacked,
    required this.open,
    required this.settled,
    required this.active,
    required this.onTap,
  });
  final StructuredLine line;
  final int index;
  final Map<int, BuildContext> rows;

  /// Who speaks stands above the text.
  final bool stacked;

  /// Not clear, or looked at since.
  final bool open, settled;

  /// The keys are for this one.
  final bool active;
  final VoidCallback onTap;

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  @override
  void initState() {
    super.initState();
    widget.rows[widget.index] = context;
  }

  @override
  void dispose() {
    if (widget.rows[widget.index] == context) widget.rows.remove(widget.index);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final _Line(:line, :open, :stacked) = widget;
    final quiet = scheme.onSurfaceVariant;
    final speaks = line.kind == BlockKind.dialogue;
    final amber = StageTheme.tintedLabel(
      StageTheme.amber,
      theme.brightness,
      alpha: .12,
    );
    final role = (line.role ?? '').trim(), cue = line.kind.isCue;
    final who = speaks
        ? (role.isEmpty ? 'Rolle fehlt' : role)
        : line.kind.label;
    final tone = StageTheme.tintedLabel(
      line.kind.color,
      theme.brightness,
    ).foreground;
    final name = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (cue) ...[
          Icon(line.kind.icon, size: 16, color: tone),
          const SizedBox(width: StageSpace.xs + 2),
        ],
        Flexible(
          child: Text(
            who,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              letterSpacing: speaks ? .4 : 0,
              fontWeight: speaks ? FontWeight.w700 : FontWeight.w400,
              color: speaks && role.isNotEmpty
                  ? scheme.onSurface
                  : open
                  ? amber.foreground
                  : cue
                  ? tone
                  : quiet,
            ),
          ),
        ),
        const SizedBox(width: 2),
        Icon(Icons.expand_more_rounded, size: 16, color: quiet),
      ],
    );
    final text = Text(
      line.text,
      style: TextStyle(
        fontSize: 16,
        height: 1.45,
        letterSpacing: 0,
        fontStyle: speaks || cue ? null : FontStyle.italic,
        color: speaks || cue ? scheme.onSurface : quiet,
      ),
    );
    final Widget? sign = open
        ? Icon(Icons.help_outline_rounded, size: 20, color: amber.foreground)
        : widget.settled
        ? Icon(
            Icons.check_rounded,
            size: 20,
            color: StageTheme.tintedLabel(
              StageTheme.green,
              theme.brightness,
              minimum: 3,
            ).foreground,
          )
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Semantics(
        container: true,
        button: true,
        label: '$who: ${line.text}',
        value: open
            ? 'Unklar'
            : widget.settled
            ? 'Geprüft'
            : null,
        hint: 'Rolle oder Art ändern',
        onTap: widget.onTap,
        excludeSemantics: true,
        child: Material(
          color: open ? amber.fill : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: StageRadius.controlAll,
            side: widget.active
                ? BorderSide(color: scheme.primary, width: 2)
                : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: StageRadius.controlAll,
            canRequestFocus: false,
            onTap: widget.onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: StageSpace.s,
                  vertical: StageSpace.s,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!stacked) ...[
                      SizedBox(
                        width: 148,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: name,
                        ),
                      ),
                      const SizedBox(width: StageSpace.m),
                    ],
                    Expanded(
                      child: stacked
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [name, text],
                            )
                          : text,
                    ),
                    SizedBox(
                      width: 28,
                      child: Align(
                        alignment: AlignmentDirectional.topEnd,
                        child: sign,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for the name of a role; null when nothing was written.
Future<String?> _askName(BuildContext context, String name) async {
  final written = await showDialog<String>(
    context: context,
    builder: (_) => _NameDialog(name: name),
  );
  final role = roleName(written ?? '');
  return role.isEmpty ? null : role;
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.name});
  final String name;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _name.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Wie heißt die Rolle?'),
    content: TextField(
      controller: _name,
      autofocus: true,
      textCapitalization: TextCapitalization.characters,
      decoration: const InputDecoration(labelText: 'Name der Rolle'),
      onSubmitted: (_) => _done(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Abbrechen'),
      ),
      ListenableBuilder(
        listenable: _name,
        builder: (context, _) => FilledButton(
          onPressed: roleName(_name.text).isEmpty ? null : _done,
          child: const Text('Übernehmen'),
        ),
      ),
    ],
  );
}
