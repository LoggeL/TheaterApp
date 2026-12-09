import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../data/stage_calendar_api.dart';
import '../data/wardrobe_api.dart';
import 'stage_calendar_door_tile.dart';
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
    final title = (copy.entryTitle.isNotEmpty ? copy.entryTitle : calendar.title)
        .trim();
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
    final Color? statusBorder;
    if (todayCollected) {
      statusIcon = Icons.stars_rounded;
      statusLabel = today!.statusLabel.trim().isNotEmpty
          ? today.statusLabel.trim()
          : copy.statusTodayCollected.trim();
      statusBg = StageCalendarPalette.collectedGreen;
      statusFg = Colors.white;
      statusBorder = StageCalendarPalette.goldSoft.withValues(alpha: .72);
    } else if (todayEarnable) {
      statusIcon = Icons.flag_rounded;
      statusLabel = today!.statusLabel.trim().isNotEmpty
          ? today.statusLabel.trim()
          : copy.statusTodayEarnable.trim();
      statusBg = StageCalendarPalette.todayDeep;
      statusFg = Colors.white;
      statusBorder = StageCalendarPalette.goldSoft.withValues(alpha: .82);
    } else {
      statusIcon = Icons.event_available_rounded;
      statusLabel = calendar.heading.trim();
      statusBg = const Color(0xFF2D3530);
      statusFg = StageCalendarPalette.goldSoft;
      statusBorder = StageCalendarPalette.gold.withValues(alpha: .45);
    }

    final showStatusBadge = statusLabel.isNotEmpty && statusLabel != title;
    final fallbackSubtitle = (copy.entrySubtitle.trim().isNotEmpty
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

    final radius = BorderRadius.circular(compact ? 18 : 22);
    final pad = compact
        ? const EdgeInsets.fromLTRB(14, 14, 14, 12)
        : const EdgeInsets.fromLTRB(16, 16, 16, 14);

    return Semantics(
      key: const ValueKey('stage-calendar-entry-semantics'),
      button: true,
      label: semanticsParts.join(', '),
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: const [
              BoxShadow(
                color: Color(0x28000000),
                blurRadius: 12,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Material(
            key: const ValueKey('stage-calendar-entry-card'),
            color: StageCalendarPalette.stageCard,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(
                color: todayEarnable
                    ? StageCalendarPalette.goldSoft.withValues(alpha: .82)
                    : StageCalendarPalette.gold.withValues(alpha: .48),
                width: todayEarnable ? 1.8 : 1.2,
              ),
            ),
            child: InkWell(
              onTap: onOpen,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-.85, -1.1),
                    radius: 1.45,
                    colors: [
                      (todayEarnable
                              ? StageCalendarPalette.todayGlow
                              : todayCollected
                              ? StageCalendarPalette.collectedGreen
                              : StageCalendarPalette.velvetBright)
                          .withValues(alpha: .28),
                      const Color(0x001B211D),
                    ],
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Thin theater curtain valance bar across the top.
                    Container(
                      height: 4,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            StageCalendarPalette.velvetMid,
                            StageCalendarPalette.gold,
                            StageCalendarPalette.velvetMid,
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: pad,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _EntryMedallion(
                                calendar: calendar,
                                today: today,
                                controller: controller,
                                wardrobe: wardrobe,
                                art: art,
                                compact: compact,
                              ),
                              SizedBox(width: compact ? 12 : 14),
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
                                        borderColor: statusBorder,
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
                                      const SizedBox(height: 4),
                                      Text(
                                        subtitle,
                                        key: const ValueKey(
                                          'stage-calendar-entry-subtitle',
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xD9F2F3ED),
                                          fontSize: 12.5,
                                          height: 1.3,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: compact ? 10 : 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: calendar.progressFraction,
                              minHeight: compact ? 5 : 6,
                              backgroundColor: const Color(0xFF2B342E),
                              color: calendar.isComplete || todayCollected
                                  ? StageCalendarPalette.collectedGreenLight
                                  : StageTheme.orange,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                progressSummary,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xD6F2F3ED),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  height: 1.2,
                                ),
                              ),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: todayEarnable
                                      ? StageCalendarPalette.todayDeep
                                      : const Color(0xFF2B352F),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: todayEarnable
                                        ? StageCalendarPalette.goldSoft
                                        : StageCalendarPalette.gold.withValues(
                                            alpha: .55,
                                          ),
                                    width: 1,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          copy.entryCta,
                                          key: const ValueKey(
                                            'stage-calendar-entry-cta',
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            height: 1.05,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(
                                        Icons.arrow_forward_rounded,
                                        size: 14,
                                        color: Colors.white,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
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
    );
  }
}

class _EntryMedallion extends StatelessWidget {
  const _EntryMedallion({
    required this.calendar,
    required this.today,
    required this.controller,
    required this.wardrobe,
    required this.art,
    required this.compact,
  });

  final StageCalendar calendar;
  final StageCalendarDoor? today;
  final AppController controller;
  final Wardrobe? wardrobe;
  final RunnerArt? art;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final width = compact ? 56.0 : 64.0;
    final height = compact ? 68.0 : 78.0;
    final door = today;

    if (door != null && door.isCollected) {
      return SizedBox(
        width: width,
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: StageCalendarPalette.stageDark,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: StageCalendarPalette.goldSoft,
                width: 1.6,
              ),
            ),
            child: Stack(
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
                Positioned(
                  right: 3,
                  bottom: 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: StageCalendarPalette.collectedGreen,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(
                        Icons.check_rounded,
                        size: 10,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (door != null && door.isTodayEarnable) {
      return SizedBox(
        width: width,
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFF211714),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: StageCalendarPalette.goldSoft,
                width: 1.8,
              ),
            ),
            child: StageSpotlightBackdrop(
              child: Padding(
                padding: const EdgeInsets.all(5),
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
                      const Icon(
                        Icons.flag_rounded,
                        size: 16,
                        color: Colors.white,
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

    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: StageCalendarPalette.velvetDeep,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: StageCalendarPalette.gold.withValues(alpha: .65),
              width: 1.4,
            ),
          ),
          child: const StageClosedDoorBackdrop(
            child: Center(
              child: Icon(
                Icons.calendar_month_rounded,
                size: 28,
                color: StageCalendarPalette.goldSoft,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
