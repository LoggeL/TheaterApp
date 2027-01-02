import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/format.dart';
import '../../../../shared/widgets/whole_words.dart';
import '../../data/story_ai_client.dart';
import '../../domain/planning/scene_plan.dart' show sceneName;
import '../../domain/script_editor.dart';

/// Metadata for one of the 5 on-demand AI actions.
typedef StoryAiMeta = ({String title, String subtitle, IconData icon});

StoryAiMeta storyAiMeta(StoryAiAction action) => switch (action) {
  StoryAiAction.proofread => (
    title: 'Lektorat',
    subtitle: 'Rechtschreibung, Grammatik und Wortwiederholungen',
    icon: Icons.spellcheck_rounded,
  ),
  StoryAiAction.logic => (
    title: 'Logik & Vergessenes',
    subtitle: 'Auf- und Abgänge, Requisiten und offene Fäden',
    icon: Icons.rule_rounded,
  ),
  StoryAiAction.figures => (
    title: 'Steckbrief-Vorschläge',
    subtitle: 'Fakten aus dem Text für Figurenbögen',
    icon: Icons.badge_outlined,
  ),
  StoryAiAction.strands => (
    title: 'Zeitleiste & Stränge',
    subtitle: 'Handlungsstränge, Schritte und Ereignisse',
    icon: Icons.timeline_rounded,
  ),
  StoryAiAction.summary => (
    title: 'Zusammenfassung',
    subtitle: 'Szenen-Inhalte und Exposé als Rohstoff',
    icon: Icons.summarize_outlined,
  ),
};

String storyAiCountLabel(StoryAiAction action, int count) => switch (action) {
  StoryAiAction.proofread =>
    count == 0 ? 'Keine Hinweise' : Fmt.count(count, 'Hinweis', 'Hinweise'),
  StoryAiAction.logic =>
    count == 0
        ? 'Keine Unstimmigkeiten'
        : Fmt.count(count, 'Hinweis', 'Hinweise'),
  StoryAiAction.figures || StoryAiAction.strands =>
    count == 0
        ? 'Keine Vorschläge'
        : Fmt.count(count, 'Vorschlag', 'Vorschläge'),
  StoryAiAction.summary =>
    count == 0 ? 'Keine Szenen' : Fmt.count(count, 'Szene', 'Szenen'),
};

/// Concise German timestamp for the last run display.
String storyAiTimeLabel(DateTime at, {DateTime? now}) {
  final local = at.toLocal();
  final ref = (now ?? DateTime.now()).toLocal();
  final today = DateTime(ref.year, ref.month, ref.day);
  final day = DateTime(local.year, local.month, local.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'heute, ${Fmt.time(local)}';
  if (diff == 1) return 'gestern, ${Fmt.time(local)}';
  if (local.year == ref.year) {
    return '${Fmt.dayMonth.format(local)}, ${Fmt.time(local)}';
  }
  return Fmt.numericDateTime.format(local);
}

/// Callbacks shared by all 5 AI result views.
class StoryAiViewActions {
  const StoryAiViewActions({
    required this.onJumpBlock,
    required this.onJumpScene,
    required this.onJumpDraft,
    required this.onOpenRef,
    required this.onFeedback,
  });

  final ValueChanged<String> onJumpBlock;
  final ValueChanged<String> onJumpScene;
  final void Function(String sceneId, {int? start, String quote}) onJumpDraft;
  final ValueChanged<String> onOpenRef;
  final void Function(String message, {bool undoable}) onFeedback;
}

/// Calm container card matching the editor's visual language.
class StoryAiCard extends StatelessWidget {
  const StoryAiCard({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    return Material(
      color: theme.cardTheme.color ?? scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: StageRadius.sheetAll,
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .6)),
      ),
      child: Padding(
        padding: padding ?? const EdgeInsets.all(StageSpace.m),
        child: child,
      ),
    );
  }
}

/// High-contrast small tinted label pill for categories and statuses.
class StoryAiTag extends StatelessWidget {
  const StoryAiTag(
    this.label, {
    super.key,
    this.color,
    this.icon,
  });

  final String label;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (:fill, :foreground) = StageTheme.tintedLabel(
      color ?? StageTheme.neutralTone.of(theme.brightness),
      theme.brightness,
      alpha: .14,
      minimum: 4.5,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: StageRadius.controlAll,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: StageSpace.s,
          vertical: 3,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: foreground),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                style: StageText.note.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Quiet confirmation label when a suggestion is already adopted.
class StoryAiDoneNote extends StatelessWidget {
  const StoryAiDoneNote(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final green = StageTheme.tintedLabel(
      StageTheme.green,
      Theme.of(context).brightness,
      minimum: 4.5,
    ).foreground;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.check_circle_outline_rounded, size: 16, color: green),
        const SizedBox(width: StageSpace.xs),
        Flexible(
          child: Text(
            label,
            style: StageText.note.copyWith(
              color: green,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// Resolves a [StoryAiPlace] against the live script and offers a jump button,
/// cleanly disabled when the scene or block has since been deleted.
class StoryAiPlaceButton extends StatelessWidget {
  const StoryAiPlaceButton({
    super.key,
    required this.editor,
    required this.place,
    required this.actions,
    this.start,
  });

  final ScriptEditor editor;
  final StoryAiPlace place;
  final StoryAiViewActions actions;
  final int? start;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final source = editor.source;
    final scene = source.scenes
        .where((s) => s.id == place.sceneId)
        .firstOrNull;
    final block = place.blockId == null
        ? null
        : editor.block(place.blockId!).value;
    final exists =
        scene != null && (place.blockId == null || block != null);
    final label = scene == null ? 'Gelöschte Stelle' : sceneName(scene);
    final quote = place.quote.trim();

    VoidCallback? onTap;
    if (exists) {
      onTap = () {
        if (place.blockId case final id? when block != null) {
          actions.onJumpBlock(id);
        } else if (scene.isFree) {
          actions.onJumpDraft(scene.id, start: start, quote: quote);
        } else {
          actions.onJumpScene(scene.id);
        }
      };
    }

    return Semantics(
      button: onTap != null,
      enabled: onTap != null,
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: StageSpace.s,
              vertical: 6,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    exists
                        ? Icons.near_me_outlined
                        : Icons.link_off_rounded,
                    size: 16,
                    color: exists
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: StageSpace.s),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      WholeText(
                        exists ? label : '$label (nicht mehr im Text)',
                        style: StageText.note.copyWith(
                          fontWeight: FontWeight.w600,
                          color: exists
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                      if (quote.isNotEmpty)
                        Text(
                          '„$quote“',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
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
    );
  }
}

/// Calm empty state inside a result view.
class StoryAiEmptyState extends StatelessWidget {
  const StoryAiEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
  });

  final IconData icon;
  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: StageSpace.l,
        vertical: StageSpace.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 32, color: scheme.onSurfaceVariant),
          const SizedBox(height: StageSpace.s),
          WholeText(
            title,
            textAlign: TextAlign.center,
            style: StageText.section,
          ),
          if (detail != null) ...[
            const SizedBox(height: StageSpace.xs),
            Text(
              detail!,
              textAlign: TextAlign.center,
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}
