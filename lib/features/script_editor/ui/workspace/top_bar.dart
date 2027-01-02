import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/widgets/whole_words.dart';
import '../../domain/script_editor.dart';
import '../actions/line_actions.dart';
import '../manuscript/row_marks.dart' show PresenceDot;
import '../panels/panel_parts.dart';
import '../planning/planning_parts.dart' show commandKey;
import '../watch.dart';
import 'page_count.dart';
import 'share_button.dart';
import 'tab_line.dart';
import 'view_tabs.dart';
import 'workbench.dart';

/// Above everything: which play, whether it is saved, how it is looked at.
class TopBar extends StatelessWidget {
  const TopBar({
    super.key,
    required this.bench,
    required this.view,
    required this.onView,
    required this.wide,
    required this.railOpen,
    required this.sideOpen,
    required this.onRail,
    required this.onSide,
    required this.onFind,
    required this.onCapture,
    this.onAi,
    this.aiRunning,
    required this.onPublish,
    this.mayPublish = true,
    this.shareWays,
    required this.onPages,
    required this.actions,
    this.showViews = true,
  });
  final Workbench bench;
  final EditorView view;
  final ValueChanged<EditorView> onView;

  /// Room for the columns beside the manuscript, and all buttons.
  final bool wide, railOpen, sideOpen;
  final VoidCallback onRail, onSide, onFind;

  /// Takes down a thought, from any view; null where none can be kept.
  final VoidCallback? onCapture;

  /// Opens on-demand AI assistance; null for non-owners or unsupported servers.
  final VoidCallback? onAi;

  /// Whether an AI job is currently active in the background.
  final ValueListenable<bool>? aiRunning;

  /// Null as long as there is nothing to publish.
  final VoidCallback? onPublish;

  /// Whether that is up to the member at all.
  final bool mayPublish;

  /// The ways to let others read, publishing among them: they take the place
  /// of [onPublish]. Null where the play belongs to somebody else.
  final List<DeskAction> Function()? shareWays;

  /// More about how long the play is, and how that is measured.
  final VoidCallback onPages;
  final List<DeskAction> Function() actions;

  /// Whether the views may have a line of their own where they do not fit
  /// beside the title; it goes while the keyboard needs the room.
  final bool showViews;

  static const _button = 48.0;

  /// Least room for the title of the play beside the buttons of a phone.
  static const _leastTitle = 68.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final editor = bench.editor;
    final access = editor.access.value;
    final writing = view == EditorView.write;
    final large = StageText.isLarge(context);
    return Material(
      color: scheme.surface,
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth;
            final roomy = wide && width >= 1080 && !large;
            final tablet = width >= 600;
            final shares = shareWays != null;
            final aiInBar = onAi != null && tablet && !large;
            final extra = aiInBar ? 1 : 0;
            final tabs = TabLine.widthOf(
              context,
              ViewTabs.tabsFor(access),
              spread: wide ? 8 : 5,
            );
            // Beside the title where that keeps its room, else on a line of
            // their own. On a low screen a line costs more than the title.
            final beside =
                !large &&
                (wide
                    ? width - tabs - (9 + extra) * _button - 176 >= 2 * 160
                    : !showViews &&
                          width -
                                  tabs -
                                  ((shares ? 9 : 7) + extra) * _button >=
                              112);
            final below = !beside && showViews;
            // The word needs room, but says more than any sign.
            final worded =
                tablet ||
                !large &&
                    width -
                            StageSpace.m -
                            4 * _button -
                            ShareButton.compactWidth(context) >=
                        _leastTitle;
            final views = ViewTabs(view: view, onView: onView, access: access);
            Widget button(
              String tooltip,
              IconData icon,
              VoidCallback? onPressed, {
              bool? selected,
            }) => IconButton(
              tooltip: tooltip,
              isSelected: selected,
              onPressed: onPressed,
              icon: Icon(icon),
            );
            final undo = Watch(
              on: editor,
              what: () => [editor.canUndo],
              builder: (context) => button(
                'Rückgängig ($commandKey+Z)',
                Icons.undo_rounded,
                editor.canUndo ? bench.desk.undo : null,
              ),
            );
            final capture = onCapture == null
                ? const SizedBox.shrink()
                : button(
                    'Gedanke festhalten ($commandKey+J)',
                    Icons.lightbulb_outline_rounded,
                    onCapture,
                  );
            final ai = !aiInBar
                ? const SizedBox.shrink()
                : aiRunning == null
                ? button('KI-Hilfe', Icons.auto_awesome_outlined, onAi)
                : Watch(
                    on: aiRunning!,
                    what: () => [aiRunning!.value],
                    builder: (context) => IconButton(
                      key: const ValueKey('top-bar-ai'),
                      tooltip: aiRunning!.value
                          ? 'KI-Hilfe läuft …'
                          : 'KI-Hilfe',
                      onPressed: onAi,
                      icon: aiRunning!.value
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome_outlined),
                    ),
                  );
            final side = button(
              wide && sideOpen
                  ? 'Spalte ausblenden'
                  : 'Story, Rollen, Prüfung, Notizen, Verlauf',
              Icons.view_sidebar_outlined,
              onSide,
              selected: wide && sideOpen,
            );
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Padding(
                    padding: const EdgeInsets.all(StageSpace.xs),
                    child: Row(
                      children: [
                        if (Navigator.canPop(context))
                          IconButton(
                            tooltip: 'Zurück',
                            // Out of the editor, from any view.
                            onPressed: () => Navigator.pop(context),
                            icon: const BackButtonIcon(),
                          )
                        else
                          const SizedBox(width: StageSpace.s),
                        // Both columns belong to the manuscript.
                        // On a phone large type needs the room.
                        if (writing || tablet || !large)
                          _Kept(
                            shown: writing,
                            // The column is on the other side of the picture.
                            child: Transform.flip(
                              flipX: true,
                              child: button(
                                wide && railOpen
                                    ? 'Szenen ausblenden'
                                    : 'Szenen',
                                Icons.view_sidebar_outlined,
                                onRail,
                                selected: wide && railOpen,
                              ),
                            ),
                          ),
                        const SizedBox(width: StageSpace.xs),
                        Expanded(
                          child: Watch(
                            on: Listenable.merge([
                              editor,
                              editor.structure,
                              bench.pages,
                            ]),
                            what: () => [
                              editor.saveState,
                              editor.isDraft,
                              editor.hasUnpublished,
                              editor.publishedEdition,
                              editor.isPartiallyPublished,
                              editor.publishedSceneCount,
                              if (editor.isPartiallyPublished)
                                editor.playableSceneCount,
                              editor.hasChoices,
                              bench.pages.count,
                            ],
                            builder: (context) => _Title(
                              title: bench.title,
                              editor: editor,
                              pages: bench.pages.count,
                              onPages: onPages,
                            ),
                          ),
                        ),
                        if (beside) ...[
                          const SizedBox(width: StageSpace.s),
                          SizedBox(width: tabs, child: views),
                          const SizedBox(width: StageSpace.s),
                        ],
                        if (roomy)
                          Expanded(
                            child: Watch(
                              on: editor,
                              what: () => [
                                for (final other in editor.others) ...[
                                  other.id,
                                  other.name,
                                ],
                              ],
                              builder: (context) => _others(editor),
                            ),
                          ),
                        // On a phone it takes the place of the column.
                        if (tablet || !writing) _withText(undo),
                        if (roomy)
                          _withText(
                            Watch(
                              on: editor,
                              what: () => [editor.canRedo],
                              builder: (context) => button(
                                'Wiederholen ($commandKey+Umschalt+Z)',
                                Icons.redo_rounded,
                                editor.canRedo ? bench.desk.redo : null,
                              ),
                            ),
                          ),
                        if (!wide && tablet || roomy)
                          _withText(
                            button(
                              'Suchen und ersetzen ($commandKey+F)',
                              Icons.search_rounded,
                              onFind,
                            ),
                            shown: writing,
                          ),
                        if (tablet)
                          _Kept(shown: writing, child: side)
                        else if (writing)
                          side,
                        // A phone has no room for both; the menu knows it.
                        if (tablet || !shares) capture,
                        if (aiInBar) ai,
                        MoreButton(
                          title: bench.title,
                          touch: bench.desk.touchKeyboard || !wide,
                          actions: () => [
                            if (!beside && !below) _views(),
                            ...actions(),
                          ],
                        ),
                        if (shareWays case final ways?)
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: tablet ? StageSpace.s : 0,
                            ),
                            child: Watch(
                              on: Listenable.merge([bench.insight, editor]),
                              what: () => [
                                bench.insight.bare,
                                editor.history?.isDeleted,
                              ],
                              // It comes with the text, like the others. On a
                              // phone the thought has its place until then.
                              builder: (context) => IndexedStack(
                                alignment: AlignmentDirectional.centerEnd,
                                index: bench.insight.bare ? 0 : 1,
                                children: [
                                  tablet ? const SizedBox.shrink() : capture,
                                  ShareButton(
                                    ways: ways,
                                    enabled:
                                        !(editor.history?.isDeleted ?? false),
                                    touch: bench.desk.touchKeyboard || !wide,
                                    compact: !tablet,
                                    worded: worded,
                                  ),
                                ],
                              ),
                            ),
                          )
                        else if (wide && mayPublish)
                          _withText(
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: StageSpace.s,
                              ),
                              child: Watch(
                                on: editor,
                                what: () => [editor.publishable],
                                builder: (context) => FilledButton(
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 44),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: StageSpace.l,
                                    ),
                                  ),
                                  onPressed: editor.publishable
                                      ? onPublish
                                      : null,
                                  child: const Text('Veröffentlichen'),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (below)
                  Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: tablet ? StageSpace.m : StageSpace.xs,
                      end: StageSpace.xs,
                      bottom: StageSpace.xs,
                    ),
                    child: SizedBox(width: double.infinity, child: views),
                  ),
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: .6),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// What is of no use in an empty play. It comes with the text, a moment
  /// after the first word.
  Widget _withText(Widget child, {bool shown = true}) => Watch(
    on: bench.insight,
    what: () => [bench.insight.bare],
    builder: (context) =>
        _Kept(shown: shown && !bench.insight.bare, child: child),
  );

  /// The way to the other views while there is no room for their tabs.
  DeskAction _views() => DeskAction(
    Icons.space_dashboard_outlined,
    'Ansicht wechseln',
    null,
    children: [
      for (final other in EditorView.openFor(bench.editor.access.value))
        DeskAction(
          other.icon,
          other.label,
          () => onView(other),
          keys: viewKeys(other),
          checked: other == view,
        ),
    ],
  );

  Widget _others(ScriptEditor editor) {
    final names = {for (final other in editor.others) other.id: other.name};
    if (names.isEmpty) return const SizedBox.shrink();
    return Tooltip(
      message: 'Auch hier: ${names.values.join(', ')}',
      child: Row(
        children: [
          for (final name in names.values.take(4))
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: PresenceDot(name),
            ),
          if (names.length > 4) Text('+${names.length - 4}'),
        ],
      ),
    );
  }
}

/// A button that keeps its place, so that nothing else moves when it comes
/// and goes.
class _Kept extends StatelessWidget {
  const _Kept({required this.shown, required this.child});
  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) => Visibility(
    visible: shown,
    maintainSize: true,
    maintainAnimation: true,
    maintainState: true,
    child: child,
  );
}

/// The name of the play and below it how long it is and whether it is saved.
/// A tap tells more about the length.
class _Title extends StatelessWidget {
  const _Title({
    required this.title,
    required this.editor,
    required this.pages,
    required this.onPages,
  });
  final String title;
  final ScriptEditor editor;

  /// 0 as long as nothing is written.
  final int pages;
  final VoidCallback onPages;

  static final _style = StageText.note.copyWith(fontSize: 12);
  static const _between = ' · ';

  static const _icon = 14.0, _iconRoom = _icon + 4;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = editor.saveState;
    final (icon, text) = switch (state) {
      SaveState.saved when editor.hasChoices => (
        Icons.call_split_rounded,
        'Entscheidung offen',
      ),
      SaveState.saved => (null, 'Gespeichert'),
      SaveState.saving => (null, 'Wird gespeichert'),
      SaveState.offline => (
        Icons.cloud_off_outlined,
        'Offline, wird nachgereicht',
      ),
      SaveState.failed => (Icons.error_outline_rounded, 'Nicht gespeichert'),
    };
    final color = state == SaveState.failed
        ? scheme.error
        : scheme.onSurfaceVariant;
    final large = StageText.isLarge(context);
    final partialCount = editor.isPartiallyPublished
        ? (pub: editor.publishedSceneCount, total: editor.playableSceneCount)
        : null;
    // In large type there is no room for it next to the buttons.
    final standing = large && MediaQuery.sizeOf(context).width < 600
        ? null
        : editor.isDraft
        ? 'Entwurf'
        : partialCount != null &&
              partialCount.pub > 0 &&
              partialCount.pub < partialCount.total
        ? '${partialCount.pub}/${partialCount.total} veröffentlicht'
        : editor.hasUnpublished
        ? 'nicht veröffentlicht'
        : null;
    final quiet = _style.copyWith(color: color);
    final length = pages == 0 ? null : pagesText(pages);

    Widget build(BuildContext context, BoxConstraints box) {
      // Beside the length there has to be room for the longest usual word:
      // it must not come and go while one writes.
      final scaler = MediaQuery.textScalerOf(context);
      double widthOf(String text) =>
          scaler.scale(WholeWords.lineWidth(context, text, _style));
      final needed = widthOf(
        '$length$_between${icon == null ? 'Wird gespeichert' : text}',
      );
      final both =
          length != null &&
          needed + (icon == null ? 0 : _iconRoom) <= box.maxWidth;
      // What went wrong matters more than how long the play is.
      final shown = both || icon == null ? length : null;
      // In place of the word it is as large as that. Where there is no room
      // for it either, all is well as long as nothing else is said.
      final sign = scaler.clamp(maxScaleFactor: 1.6).scale(_icon);
      final signed = shown != null && widthOf(shown) + 4 + sign <= box.maxWidth;
      final counted = shown == null
          ? null
          : ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: math.max(0, box.maxWidth - (signed ? sign + 4 : 0)),
              ),
              child: ExcludeSemantics(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    shown,
                    style: _style.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
            );
      final between = ExcludeSemantics(child: Text(_between, style: quiet));
      final saved = Flexible(
        child: Text(
          state == SaveState.saved && standing != null && !editor.hasChoices
              ? '$text$_between$standing'
              : text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: quiet,
        ),
      );
      final texts = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                maxLines: large ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: StageText.section,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: _icon, color: color),
                  const SizedBox(width: 4),
                  saved,
                  if (counted != null) ...[between, counted],
                ] else ...[
                  ?counted,
                  if (counted == null || both) ...[
                    if (both) between,
                    saved,
                  ] else if (!signed)
                    Semantics(label: text, child: const SizedBox(height: 1))
                  else ...[
                    const SizedBox(width: 4),
                    Icon(
                      state == SaveState.saving
                          ? Icons.cloud_upload_outlined
                          : Icons.cloud_done_outlined,
                      size: sign,
                      color: color,
                      semanticLabel: text,
                    ),
                  ],
                ],
              ],
            ),
          ],
        ),
      );
      if (shown == null) return texts;
      return Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // A heading cannot be a button: it lies behind the texts.
            Positioned.fill(
              left: -6,
              right: -6,
              child: Semantics(
                container: true,
                button: true,
                label: '$shown, Seitenformat',
                onTap: onPages,
                excludeSemantics: true,
                child: Tooltip(
                  message: 'Länge und Seitenformat',
                  child: InkWell(
                    borderRadius: StageRadius.controlAll,
                    onTap: onPages,
                  ),
                ),
              ),
            ),
            IgnorePointer(child: texts),
          ],
        ),
      );
    }

    return LayoutBuilder(builder: build);
  }
}
