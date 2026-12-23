import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../app/theme/stage_tokens.dart';
import '../../../core/app_controller.dart';
import '../data/stage_calendar_api.dart';
import '../data/wardrobe_api.dart';
import 'stage_calendar_door_tile.dart';
import 'stage_mesh.dart';
import 'stage_runner_art.dart';

/// Inviting, atmospheric entry card for placing the visual stage calendar into
/// normal player surfaces (e.g. Bühnenlauf menu, Garderobe).
///
/// Surfaces collection progress and today's live status at a glance using
/// non-color-only visual cues (icons, badges, portrait preview or spotlight
/// emblem, progress bar) and strictly server-driven labels.
class StageCalendarEntryCard extends StatelessWidget {
  const StageCalendarEntryCard({
    super.key,
    required this.calendar,
    required this.controller,
    this.wardrobe,
    this.art,
    required this.onOpen,
    this.compact = false,
  });

  final StageCalendar calendar;
  final AppController controller;
  final Wardrobe? wardrobe;
  final RunnerArt? art;
  final VoidCallback onOpen;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final copy = calendar.copy;
    final today = calendar.todayDoor;
    final todayEarnable = today?.isTodayEarnable ?? false;
    final todayCollected = today?.isCollected ?? false;
    final title =
        (copy.entryTitle.isNotEmpty ? copy.entryTitle : calendar.title).trim();
    final progressShort = copy.progressShort.trim().isNotEmpty
        ? copy.progressShort.trim()
        : '${calendar.collectedCount} / ${calendar.totalDays}';
    final progressSummary = copy.progressSummary.trim().isNotEmpty
        ? copy.progressSummary.trim()
        : '$progressShort ${copy.statusCollected}'.trim();

    final IconData statusIcon;
    final String statusLabel;
    final Color statusBg;
    final Color statusFg;
    if (todayCollected) {
      statusIcon = Icons.stars_rounded;
      statusLabel = today!.statusLabel.trim().isNotEmpty
          ? today.statusLabel.trim()
          : copy.statusTodayCollected.trim();
      statusBg = StageCalendarPalette.collectedGreen;
      statusFg = Colors.white;
    } else if (todayEarnable) {
      statusIcon = Icons.flag_rounded;
      statusLabel = today!.statusLabel.trim().isNotEmpty
          ? today.statusLabel.trim()
          : copy.statusTodayEarnable.trim();
      statusBg = StageCalendarPalette.todayDeep;
      statusFg = Colors.white;
    } else {
      statusIcon = Icons.event_available_rounded;
      statusLabel = calendar.heading.trim();
      statusBg = const Color(0xFF2D3530);
      statusFg = StageCalendarPalette.goldSoft;
    }

    final showStatusBadge = statusLabel.isNotEmpty && statusLabel != title;
    final fallbackSubtitle =
        (copy.entrySubtitle.trim().isNotEmpty
                ? copy.entrySubtitle
                : calendar.subtitle)
            .trim();
    final collectedFigureLabel = todayCollected && today != null
        ? [
                today.displayName,
                today.resolveItem(wardrobe)?.name,
                today.itemName,
                today.label,
              ]
              .map((value) => value?.trim() ?? '')
              .firstWhere((value) => value.isNotEmpty, orElse: () => '')
        : '';
    final subtitle = collectedFigureLabel.isNotEmpty
        ? collectedFigureLabel
        : fallbackSubtitle;
    final showSubtitle =
        subtitle.isNotEmpty &&
        subtitle != title &&
        subtitle != statusLabel &&
        subtitle != progressSummary &&
        subtitle != progressShort &&
        (progressSummary.isEmpty || !subtitle.contains(progressSummary));

    final semanticsParts = <String>[
      if (title.isNotEmpty) title,
      if (showStatusBadge) statusLabel,
      if (progressSummary.isNotEmpty) progressSummary,
      if (copy.entryCta.isNotEmpty) copy.entryCta,
    ];

    final accent = todayEarnable
        ? StageCalendarPalette.todayGlow
        : todayCollected
        ? StageCalendarPalette.collectedGreen
        : StageCalendarPalette.velvetBright;

    return Semantics(
      key: const ValueKey('stage-calendar-entry-semantics'),
      button: true,
      label: semanticsParts.join(', '),
      child: ExcludeSemantics(
        // A painted ground without shadow, gradient or clip: this card is
        // scrolled past, and on an iPhone each of them compiles shaders.
        child: CustomPaint(
          key: const ValueKey('stage-calendar-entry-card'),
          painter: StageGround(
            color: Color.alphaBlend(
              accent.withValues(alpha: .1),
              StageCalendarPalette.stageCard,
            ),
            border: todayEarnable
                ? StageCalendarPalette.goldSoft.withValues(alpha: .82)
                : StageCalendarPalette.gold.withValues(alpha: .5),
            borderWidth: todayEarnable ? 1.8 : 1.2,
            radius: StageRadius.sheet,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onOpen,
              borderRadius: StageRadius.sheetAll,
              splashFactory: NoSplash.splashFactory,
              child: Padding(
                padding: EdgeInsets.all(compact ? StageSpace.m : StageSpace.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _EntryMedallion(
                          today: today,
                          controller: controller,
                          wardrobe: wardrobe,
                          art: art,
                          compact: compact,
                        ),
                        const SizedBox(width: StageSpace.m),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (showStatusBadge) ...[
                                StageCalendarStateBadge(
                                  key: const ValueKey(
                                    'stage-calendar-entry-status',
                                  ),
                                  icon: statusIcon,
                                  label: statusLabel,
                                  background: statusBg,
                                  foreground: statusFg,
                                ),
                                const SizedBox(height: 6),
                              ],
                              Text(
                                title,
                                key: const ValueKey(
                                  'stage-calendar-entry-title',
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -.2,
                                  height: 1.15,
                                ),
                              ),
                              if (showSubtitle) ...[
                                const SizedBox(height: StageSpace.xs),
                                Text(
                                  subtitle,
                                  key: const ValueKey(
                                    'stage-calendar-entry-subtitle',
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xD9F2F3ED),
                                    fontSize: 13,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: StageSpace.m),
                    StageBar(
                      value: calendar.progressFraction,
                      height: compact ? 5 : 6,
                      track: const Color(0xFF2F3932),
                      color: calendar.isComplete || todayCollected
                          ? StageCalendarPalette.collectedGreenLight
                          : StageTheme.orange,
                    ),
                    const SizedBox(height: StageSpace.s),
                    Wrap(
                      spacing: StageSpace.m,
                      runSpacing: StageSpace.s,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          progressSummary,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xD6F2F3ED),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                copy.entryCta,
                                key: const ValueKey('stage-calendar-entry-cta'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: StageCalendarPalette.goldSoft,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  height: 1.2,
                                ),
                              ),
                            ),
                            const SizedBox(width: StageSpace.xs),
                            const Icon(
                              Icons.arrow_forward_rounded,
                              size: 16,
                              color: StageCalendarPalette.goldSoft,
                            ),
                          ],
                        ),
                      ],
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

/// Today at a glance: the figure collected, today's number on its stage, or
/// the closed door.
class _EntryMedallion extends StatelessWidget {
  const _EntryMedallion({
    required this.today,
    required this.controller,
    required this.wardrobe,
    required this.art,
    required this.compact,
  });

  final StageCalendarDoor? today;
  final AppController controller;
  final Wardrobe? wardrobe;
  final RunnerArt? art;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final door = today;
    final Color ground, border;
    final Widget child;
    if (door != null && door.isCollected) {
      ground = StageCalendarPalette.stageDark;
      border = StageCalendarPalette.goldSoft;
      child = Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: const EdgeInsets.all(4),
            child: StageCalendarPortrait(
              door: door,
              controller: controller,
              wardrobe: wardrobe,
              art: art,
              small: true,
            ),
          ),
          const Positioned(
            right: 3,
            bottom: 3,
            child: Icon(
              Icons.check_circle_rounded,
              size: 16,
              color: StageCalendarPalette.collectedGreenLight,
            ),
          ),
        ],
      );
    } else if (door != null && door.isTodayEarnable) {
      ground = const Color(0xFF211714);
      border = StageCalendarPalette.goldSoft;
      child = StageSpotlightBackdrop(
        radius: StageRadius.control,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(5, 9, 5, 5),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${door.day}',
                  style: const TextStyle(
                    color: StageCalendarPalette.goldSoft,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                  ),
                ),
                const SizedBox(height: 3),
                const Icon(Icons.flag_rounded, size: 16, color: Colors.white),
              ],
            ),
          ),
        ),
      );
    } else {
      ground = StageCalendarPalette.velvetDeep;
      border = StageCalendarPalette.gold.withValues(alpha: .65);
      child = const StageClosedDoorBackdrop(
        radius: StageRadius.control,
        child: Center(
          child: Icon(
            Icons.calendar_month_rounded,
            size: 28,
            color: StageCalendarPalette.goldSoft,
          ),
        ),
      );
    }
    return SizedBox(
      width: compact ? 56 : 64,
      height: compact ? 68 : 78,
      child: CustomPaint(
        painter: StageGround(
          color: ground,
          border: border,
          borderWidth: 1.6,
          radius: StageRadius.control,
        ),
        child: child,
      ),
    );
  }
}
