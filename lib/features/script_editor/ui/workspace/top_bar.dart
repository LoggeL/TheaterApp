import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/widgets/one_line_segmented_button.dart';
import '../../domain/script_editor.dart';
import '../actions/line_actions.dart';
import '../manuscript/row_marks.dart' show PresenceDot;
import '../panels/panel_parts.dart';
import '../planning/planning_parts.dart' show commandKey;
import '../watch.dart';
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
    required this.onPublish,
    required this.actions,
    this.showViews = true,
  });
  final Workbench bench;
  final EditorView view;
  final ValueChanged<EditorView> onView;

  /// Room for the columns beside the manuscript, and all buttons.
  final bool wide, railOpen, sideOpen;
  final VoidCallback onRail, onSide, onFind;

  /// Null as long as there is nothing to publish.
  final VoidCallback? onPublish;
  final List<DeskAction> Function() actions;

  /// Narrow, the views have a line of their own; it goes while the keyboard
  /// needs the room.
  final bool showViews;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final editor = bench.editor;
    final writing = view == EditorView.write;
    final large = StageText.isLarge(context);
    // In large type they need a line of their own.
    final apart = !wide || large;
    final views = OneLineSegmentedButton<EditorView>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: EditorView.write, label: Text('Schreiben')),
        ButtonSegment(value: EditorView.plan, label: Text('Szenenplan')),
        ButtonSegment(value: EditorView.characters, label: Text('Figuren')),
      ],
      selected: {view},
      onSelectionChanged: (s) => onView(s.single),
    );
    return Material(
      color: scheme.surface,
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, box) {
            final roomy = wide && box.maxWidth >= 1080 && !large;
            final back = Navigator.canPop(context)
                ? IconButton(
                    tooltip: 'Zurück',
                    onPressed: () => Navigator.maybePop(context),
                    icon: const BackButtonIcon(),
                  )
                : const SizedBox(width: StageSpace.s);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: StageSpace.xs,
                    ),
                    child: Row(
                      children: [
                        back,
                        _Kept(
                          shown: writing || !wide,
                          child: IconButton(
                            tooltip: wide && railOpen
                                ? 'Szenen ausblenden'
                                : 'Szenen',
                            isSelected: wide && railOpen,
                            onPressed: onRail,
                            icon: const Icon(Icons.view_sidebar_outlined),
                          ),
                        ),
                        const SizedBox(width: StageSpace.xs),
                        Expanded(
                          child: Watch(
                            on: editor,
                            what: () => [
                              editor.saveState,
                              editor.isDraft,
                              editor.hasUnpublished,
                              editor.hasChoices,
                            ],
                            builder: (context) =>
                                _Title(title: bench.title, editor: editor),
                          ),
                        ),
                        if (!apart) ...[
                          const SizedBox(width: StageSpace.s),
                          SizedBox(width: 316, child: views),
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
                        if (wide)
                          Watch(
                            on: editor,
                            what: () => [editor.canUndo],
                            builder: (context) => IconButton(
                              tooltip: 'Rückgängig ($commandKey+Z)',
                              onPressed: editor.canUndo
                                  ? bench.desk.undo
                                  : null,
                              icon: const Icon(Icons.undo_rounded),
                            ),
                          ),
                        if (roomy)
                          Watch(
                            on: editor,
                            what: () => [editor.canRedo],
                            builder: (context) => IconButton(
                              tooltip: 'Wiederholen ($commandKey+Umschalt+Z)',
                              onPressed: editor.canRedo
                                  ? bench.desk.redo
                                  : null,
                              icon: const Icon(Icons.redo_rounded),
                            ),
                          ),
                        if (!wide || roomy)
                          _Kept(
                            shown: writing,
                            child: IconButton(
                              tooltip: 'Suchen und ersetzen ($commandKey+F)',
                              onPressed: onFind,
                              icon: const Icon(Icons.search_rounded),
                            ),
                          ),
                        _Kept(
                          shown: writing || !wide,
                          child: IconButton(
                            tooltip: wide && sideOpen
                                ? 'Spalte ausblenden'
                                : 'Rollen, Prüfung, Notizen, Verlauf',
                            isSelected: wide && sideOpen,
                            onPressed: onSide,
                            icon: const Icon(Icons.people_outline_rounded),
                          ),
                        ),
                        MoreButton(
                          title: bench.title,
                          touch: bench.desk.touchKeyboard || !wide,
                          actions: actions,
                        ),
                        if (wide)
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
                      ],
                    ),
                  ),
                ),
                if (apart && showViews)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      StageSpace.l,
                      0,
                      StageSpace.l,
                      StageSpace.s,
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

/// A button that keeps its place, so that nothing else moves when the view
/// changes.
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

class _Title extends StatelessWidget {
  const _Title({required this.title, required this.editor});
  final String title;
  final ScriptEditor editor;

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
    // In large type there is no room for it next to the buttons.
    final standing = large && MediaQuery.sizeOf(context).width < 600
        ? null
        : editor.isDraft
        ? 'Entwurf'
        : editor.hasUnpublished
        ? 'nicht veröffentlicht'
        : null;
    return Column(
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
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                state == SaveState.saved &&
                        standing != null &&
                        !editor.hasChoices
                    ? '$text · $standing'
                    : text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: StageText.note.copyWith(fontSize: 12, color: color),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
