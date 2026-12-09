import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../shared/layout/content_width.dart';
import '../data/stage_calendar_api.dart';
import '../data/wardrobe_api.dart';
import 'stage_calendar_detail_sheet.dart';
import 'stage_calendar_door_tile.dart';
import 'stage_runner_art.dart';

/// Full-page atmospheric visual stage calendar screen.
///
/// Renders numbered doors dynamically from [calendar], shows real existing
/// character portraits on collected doors, highlights today's door with clear
/// non-color cues, and opens a server-driven detail sheet when tapping any day.
/// Never hardcodes day counts or rewards, and never grants items directly.
class StageCalendarScreen extends StatefulWidget {
  const StageCalendarScreen({
    super.key,
    required this.calendar,
    required this.controller,
    this.wardrobe,
    this.art,
    this.onRefresh,
    this.onOpenMissions,
    this.onOpenFigure,
    this.onOpenRules,
  });

  final StageCalendar calendar;
  final AppController controller;
  final Wardrobe? wardrobe;
  final RunnerArt? art;
  final Future<StageCalendar?> Function()? onRefresh;
  final VoidCallback? onOpenMissions;
  final ValueChanged<StageCalendarDoor>? onOpenFigure;
  final VoidCallback? onOpenRules;

  @override
  State<StageCalendarScreen> createState() => _StageCalendarScreenState();
}

class _StageCalendarScreenState extends State<StageCalendarScreen> {
  late StageCalendar _calendar = widget.calendar;
  late Wardrobe? _wardrobe = widget.wardrobe;
  late ValueListenable<StageCalendar?> _calendarFeed;
  late ValueListenable<Wardrobe?> _wardrobeFeed;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _attachFeeds();
  }

  void _attachFeeds() {
    _calendarFeed = stageCalendarNotifier(widget.controller)
      ..addListener(_onCalendarFeedChanged);
    _wardrobeFeed = wardrobeNotifier(widget.controller)
      ..addListener(_onWardrobeFeedChanged);
  }

  void _detachFeeds() {
    _calendarFeed.removeListener(_onCalendarFeedChanged);
    _wardrobeFeed.removeListener(_onWardrobeFeedChanged);
  }

  void _onCalendarFeedChanged() {
    final next = _calendarFeed.value;
    if (mounted && next != null) {
      setState(() => _calendar = next);
    }
  }

  void _onWardrobeFeedChanged() {
    final next = _wardrobeFeed.value;
    if (mounted && next != null) {
      setState(() => _wardrobe = next);
    }
  }

  @override
  void didUpdateWidget(StageCalendarScreen old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      _detachFeeds();
      _attachFeeds();
    }
    if (old.calendar != widget.calendar) {
      _calendar = widget.calendar;
    }
    if (old.wardrobe != widget.wardrobe) {
      _wardrobe = widget.wardrobe;
    }
  }

  @override
  void dispose() {
    _detachFeeds();
    super.dispose();
  }

  Future<void> _handleRefresh() async {
    final refresh = widget.onRefresh;
    if (refresh == null || _refreshing) return;
    setState(() => _refreshing = true);
    try {
      final updated = await refresh();
      if (mounted && updated != null) {
        setState(() => _calendar = updated);
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final calendar = _calendar;
    final copy = calendar.copy;
    final body = StageCalendarBody(
      calendar: calendar,
      controller: widget.controller,
      wardrobe: _wardrobe,
      art: widget.art,
      onOpenMissions: widget.onOpenMissions,
      onOpenFigure: widget.onOpenFigure,
      onOpenRules: widget.onOpenRules,
    );

    return Scaffold(
      key: const ValueKey('stage-calendar-screen'),
      appBar: AppBar(
        title: Text(calendar.title),
        actions: [
          if (calendar.hasRules && widget.onOpenRules != null)
            IconButton(
              key: const ValueKey('stage-calendar-appbar-rules'),
              tooltip: copy.rulesCta,
              onPressed: widget.onOpenRules,
              icon: const Icon(Icons.info_outline_rounded),
            ),
          if (widget.onRefresh != null)
            IconButton(
              key: const ValueKey('stage-calendar-refresh'),
              tooltip: 'Aktualisieren',
              onPressed: _refreshing ? null : _handleRefresh,
              icon: _refreshing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: widget.onRefresh == null
          ? body
          : RefreshIndicator(onRefresh: _handleRefresh, child: body),
    );
  }
}

/// Reusable scrollable visual calendar body (header, today spotlight, dynamic
/// responsive grid of numbered doors, and non-color legend / rules footer).
class StageCalendarBody extends StatelessWidget {
  const StageCalendarBody({
    super.key,
    required this.calendar,
    required this.controller,
    this.wardrobe,
    this.art,
    this.onOpenMissions,
    this.onOpenFigure,
    this.onOpenRules,
  });

  final StageCalendar calendar;
  final AppController controller;
  final Wardrobe? wardrobe;
  final RunnerArt? art;
  final VoidCallback? onOpenMissions;
  final ValueChanged<StageCalendarDoor>? onOpenFigure;
  final VoidCallback? onOpenRules;

  void _openDoor(BuildContext context, StageCalendarDoor door) {
    showStageCalendarDoorSheet(
      context,
      calendar: calendar,
      door: door,
      controller: controller,
      wardrobe: wardrobe,
      art: art,
      onOpenMissions: onOpenMissions,
      onOpenFigure: onOpenFigure,
      onOpenRules: onOpenRules,
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final horizontalPad = screenW >= 720 ? 24.0 : 14.0;
    final textScale = MediaQuery.textScalerOf(
      context,
    ).scale(1.0).clamp(1.0, 2.0);

    return CustomScrollView(
      key: const ValueKey('stage-calendar-scroll'),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            horizontalPad,
            screenW >= 720 ? 12 : 10,
            horizontalPad,
            screenW >= 720 ? 16 : 12,
          ),
          sliver: SliverToBoxAdapter(
            child: ContentWidth(
              maxWidth: 1080,
              child: _CalendarStageHeader(
                calendar: calendar,
                controller: controller,
                wardrobe: wardrobe,
                art: art,
                textScale: textScale,
                onTapToday: calendar.todayDoor == null
                    ? null
                    : () => _openDoor(context, calendar.todayDoor!),
                onOpenMissions: onOpenMissions,
                onOpenFigure: onOpenFigure,
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: horizontalPad),
          sliver: SliverToBoxAdapter(
            child: ContentWidth(
              maxWidth: 1080,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  final int columns;
                  final double spacing;
                  if (width >= 820) {
                    columns = 6;
                    spacing = 14;
                  } else if (width >= 500) {
                    columns = 4;
                    spacing = 12;
                  } else {
                    columns = 3;
                    spacing = 10;
                  }
                  final tileWidth =
                      (width - spacing * (columns - 1)) / columns;
                  final baseHeight = max(tileWidth * 1.28, 148.0);
                  final tileHeight =
                      baseHeight + (textScale - 1.0) * 46.0;

                  return GridView.builder(
                    key: const ValueKey('stage-calendar-grid'),
                    shrinkWrap: true,
                    primary: false,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: calendar.doors.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      crossAxisSpacing: spacing,
                      mainAxisSpacing: spacing,
                      mainAxisExtent: tileHeight,
                    ),
                    itemBuilder: (context, index) {
                      final door = calendar.doors[index];
                      return StageCalendarDoorTile(
                        door: door,
                        copy: calendar.copy,
                        controller: controller,
                        wardrobe: wardrobe,
                        art: art,
                        todayMissions: door.isTodayEarnable
                            ? calendar.todayMissions
                            : null,
                        onTap: () => _openDoor(context, door),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            horizontalPad,
            18,
            horizontalPad,
            28 + MediaQuery.viewPaddingOf(context).bottom,
          ),
          sliver: SliverToBoxAdapter(
            child: ContentWidth(
              maxWidth: 1080,
              child: _CalendarFooter(
                calendar: calendar,
                onOpenRules: onOpenRules,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Compact atmospheric dark-stage header framed by subtle burgundy curtains
/// and warm golden stage lights, combining single-source collection progress
/// with today's integrated status and action.
class _CalendarStageHeader extends StatelessWidget {
  const _CalendarStageHeader({
    required this.calendar,
    required this.controller,
    required this.wardrobe,
    required this.art,
    required this.textScale,
    this.onTapToday,
    this.onOpenMissions,
    this.onOpenFigure,
  });

  final StageCalendar calendar;
  final AppController controller;
  final Wardrobe? wardrobe;
  final RunnerArt? art;
  final double textScale;
  final VoidCallback? onTapToday;
  final VoidCallback? onOpenMissions;
  final ValueChanged<StageCalendarDoor>? onOpenFigure;

  @override
  Widget build(BuildContext context) {
    final copy = calendar.copy;
    final today = calendar.todayDoor;
    final progressSummary = copy.progressSummary.isNotEmpty
        ? copy.progressSummary
        : '${calendar.collectedCount} / ${calendar.totalDays}';
    final rawPeriod = calendar.heading.isNotEmpty
        ? calendar.heading
        : calendar.eyebrow;
    final periodLine = rawPeriod.isNotEmpty && rawPeriod != calendar.title
        ? rawPeriod
        : '';

    final largeText = textScale > 1.2;
    final progressSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (periodLine.isNotEmpty) ...[
          Text(
            periodLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: StageCalendarPalette.goldSoft.withValues(alpha: .88),
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: .6,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 2),
        ],
        Text(
          progressSummary,
          key: const ValueKey('stage-calendar-progress-summary'),
          maxLines: largeText ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            key: const ValueKey('stage-calendar-progress-bar'),
            value: calendar.progressFraction,
            minHeight: 6.5,
            backgroundColor: const Color(0xFF2C352F),
            color: calendar.isComplete
                ? StageCalendarPalette.collectedGreenLight
                : StageTheme.orange,
          ),
        ),
      ],
    );

    Widget? buildSpotlight() {
      if (today != null) {
        return _TodayIntegratedPanel(
          calendar: calendar,
          today: today,
          controller: controller,
          wardrobe: wardrobe,
          art: art,
          textScale: textScale,
          onTap: onTapToday,
          onOpenMissions: onOpenMissions,
          onOpenFigure: onOpenFigure,
        );
      }
      if (calendar.ended && copy.endedBanner.isNotEmpty) {
        return Container(
          key: const ValueKey('stage-calendar-ended-banner'),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xFF232B26),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: StageCalendarPalette.gold.withValues(alpha: .36),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.event_available_rounded,
                  color: StageCalendarPalette.goldSoft,
                  size: 18,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  copy.endedBanner,
                  style: const TextStyle(
                    color: Color(0xE6F2F3ED),
                    fontSize: 12.5,
                    height: 1.32,
                  ),
                ),
              ),
            ],
          ),
        );
      }
      return null;
    }

    return Card(
      key: const ValueKey('stage-calendar-header'),
      clipBehavior: Clip.antiAlias,
      color: StageCalendarPalette.stageCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: StageCalendarPalette.gold.withValues(alpha: .42),
          width: 1.2,
        ),
      ),
      child: CustomPaint(
        painter: const _TheaterHeaderStagePainter(),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 700;
            final narrow = constraints.maxWidth < 345;
            final hPad = wide ? 30.0 : (narrow ? 22.0 : 24.0);
            final spotlight = buildSpotlight();

            return Padding(
              padding: EdgeInsets.fromLTRB(
                hPad,
                18,
                hPad,
                wide ? 14 : 13,
              ),
              child: spotlight != null && wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(flex: 10, child: progressSection),
                        const SizedBox(width: 20),
                        Expanded(flex: 14, child: spotlight),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        progressSection,
                        if (spotlight != null) ...[
                          const SizedBox(height: 10),
                          spotlight,
                        ],
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}

class _TodayIntegratedPanel extends StatelessWidget {
  const _TodayIntegratedPanel({
    required this.calendar,
    required this.today,
    required this.controller,
    required this.wardrobe,
    required this.art,
    required this.textScale,
    this.onTap,
    this.onOpenMissions,
    this.onOpenFigure,
  });

  final StageCalendar calendar;
  final StageCalendarDoor today;
  final AppController controller;
  final Wardrobe? wardrobe;
  final RunnerArt? art;
  final double textScale;
  final VoidCallback? onTap;
  final VoidCallback? onOpenMissions;
  final ValueChanged<StageCalendarDoor>? onOpenFigure;

  @override
  Widget build(BuildContext context) {
    final copy = calendar.copy;
    final earned = today.isCollected;
    final largeText = textScale > 1.2;
    final statusText = today.statusLabel.isNotEmpty
        ? today.statusLabel
        : (earned ? copy.statusTodayCollected : copy.statusTodayEarnable);

    final Widget leading = earned
        ? SizedBox(
            width: 40,
            height: 42,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: StageCalendarPalette.stageDark,
                  border: Border.all(
                    color: StageCalendarPalette.goldSoft.withValues(alpha: .85),
                    width: 1.2,
                  ),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: StageCalendarPortrait(
                    door: today,
                    controller: controller,
                    wardrobe: wardrobe,
                    art: art,
                    small: true,
                  ),
                ),
              ),
            ),
          )
        : Container(
            width: 38,
            height: 38,
            padding: const EdgeInsets.all(4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: StageCalendarPalette.todayDeep,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: StageCalendarPalette.goldSoft.withValues(alpha: .85),
                width: 1.2,
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${today.day}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                ),
              ),
            ),
          );

    final Widget infoColumn;
    if (earned) {
      final item = today.resolveItem(wardrobe);
      final figureName = today.displayName ?? item?.name ?? today.itemName;
      final hasFigureName = figureName != null && figureName.isNotEmpty;
      final headline = hasFigureName ? figureName : today.label;

      final statusRow = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.check_circle_rounded,
            size: 13,
            color: StageCalendarPalette.collectedGreenLight,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              statusText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: StageCalendarPalette.collectedGreenLight,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                height: 1.2,
              ),
            ),
          ),
        ],
      );
      final showDayLabel =
          hasFigureName && today.label.isNotEmpty && today.label != statusText;
      final dayLabelText = Text(
        today.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Color(0xBFD8DFD9),
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          height: 1.2,
        ),
      );

      infoColumn = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            headline,
            maxLines: largeText ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 3),
          if (largeText || !showDayLabel)
            Wrap(
              spacing: 6,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                statusRow,
                if (showDayLabel) dayLabelText,
              ],
            )
          else
            LayoutBuilder(
              builder: (context, c) => Row(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: c.maxWidth * .66),
                    child: statusRow,
                  ),
                  const SizedBox(width: 6),
                  Expanded(child: dayLabelText),
                ],
              ),
            ),
        ],
      );
    } else {
      final missionLine = copy.todayMissionsSummary.isNotEmpty
          ? copy.todayMissionsSummary
          : copy.todayHint;
      final showStatusPill =
          statusText.isNotEmpty && statusText != today.label;
      final labelText = Text(
        today.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13.5,
          fontWeight: FontWeight.w800,
          height: 1.2,
        ),
      );
      final statusPill = DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0x26FFE7A3),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Text(
            statusText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: StageCalendarPalette.goldSoft,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              height: 1.15,
            ),
          ),
        ),
      );

      infoColumn = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (largeText || !showStatusPill)
            Wrap(
              spacing: 6,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                labelText,
                if (showStatusPill) statusPill,
              ],
            )
          else
            LayoutBuilder(
              builder: (context, c) => Row(
                children: [
                  Flexible(child: labelText),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: c.maxWidth * .62),
                    child: statusPill,
                  ),
                ],
              ),
            ),
          if (missionLine.isNotEmpty && missionLine != statusText) ...[
            const SizedBox(height: 3),
            Text(
              missionLine,
              maxLines: largeText ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xDCF2F3ED),
                fontSize: 12,
                height: 1.25,
              ),
            ),
          ],
        ],
      );
    }

    Widget? buildCtaButton({required bool inlineCta}) {
      final ctaTextStyle = Theme.of(context).textTheme.labelLarge?.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        height: 1.15,
      );
      if (!earned && today.canOpenMissions && onOpenMissions != null) {
        return FilledButton.icon(
          key: const ValueKey('stage-calendar-today-missions-cta'),
          style: FilledButton.styleFrom(
            backgroundColor: StageCalendarPalette.todayDeep,
            foregroundColor: Colors.white,
            minimumSize: inlineCta
                ? const Size(0, 40)
                : const Size(double.infinity, 40),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
            textStyle: ctaTextStyle,
          ),
          onPressed: onOpenMissions,
          icon: const Icon(Icons.flag_rounded, size: 16),
          label: Text(
            copy.missionsCta,
            maxLines: largeText ? 2 : 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
      }
      if (earned &&
          today.canOpenFigure &&
          today.itemId != null &&
          onOpenFigure != null) {
        return FilledButton.tonalIcon(
          key: const ValueKey('stage-calendar-today-figure-cta'),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF284235),
            foregroundColor: StageCalendarPalette.goldSoft,
            side: BorderSide(
              color: StageCalendarPalette.collectedGreenLight.withValues(
                alpha: .35,
              ),
            ),
            minimumSize: inlineCta
                ? const Size(0, 40)
                : const Size(double.infinity, 40),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
            textStyle: ctaTextStyle,
          ),
          onPressed: () => onOpenFigure!(today),
          icon: const Icon(Icons.theater_comedy_rounded, size: 16),
          label: Text(
            copy.figureDetailCta,
            maxLines: largeText ? 2 : 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
      }
      return null;
    }

    return Material(
      key: const ValueKey('stage-calendar-today-panel'),
      color: earned ? const Color(0xFF192720) : const Color(0xFF271B16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: earned
              ? StageCalendarPalette.collectedGreenLight.withValues(alpha: .55)
              : StageCalendarPalette.goldSoft.withValues(alpha: .65),
          width: 1.2,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final inlineCta = !largeText && constraints.maxWidth >= 480;
              final ctaButton = buildCtaButton(inlineCta: inlineCta);
              if (inlineCta && ctaButton != null) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    leading,
                    const SizedBox(width: 10),
                    Expanded(child: infoColumn),
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * .46,
                      ),
                      child: ctaButton,
                    ),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      leading,
                      const SizedBox(width: 10),
                      Expanded(child: infoColumn),
                    ],
                  ),
                  if (ctaButton != null) ...[
                    const SizedBox(height: 8),
                    ctaButton,
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Paints a static festive theater stage frame for the compact calendar header:
/// soft warm top spotlight, velvet top valance with warm golden stage lights,
/// draped burgundy side curtains with fine gold trim, and tiny corner stars.
class _TheaterHeaderStagePainter extends CustomPainter {
  const _TheaterHeaderStagePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Subtle warm top-center stage spotlight wash.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -1.05),
          radius: 1.25,
          colors: [Color(0x2EFFE7A3), Color(0x22E96131), Color(0x001B211D)],
          stops: [0.0, 0.45, 1.0],
        ).createShader(rect),
    );

    const valanceH = 8.0;
    final maxDrape = (size.width * 0.044).clamp(13.0, 22.0);
    final waistY = size.height * 0.56;

    // Left draped burgundy velvet curtain.
    final leftCurtain = Path()
      ..moveTo(0, valanceH)
      ..lineTo(maxDrape, valanceH)
      ..quadraticBezierTo(
        maxDrape * 0.92,
        size.height * 0.30,
        maxDrape * 0.56,
        waistY,
      )
      ..quadraticBezierTo(
        maxDrape * 0.52,
        size.height * 0.78,
        maxDrape * 0.80,
        size.height,
      )
      ..lineTo(0, size.height)
      ..close();

    final leftTrim = Path()
      ..moveTo(maxDrape, valanceH)
      ..quadraticBezierTo(
        maxDrape * 0.92,
        size.height * 0.30,
        maxDrape * 0.56,
        waistY,
      )
      ..quadraticBezierTo(
        maxDrape * 0.52,
        size.height * 0.78,
        maxDrape * 0.80,
        size.height,
      );

    canvas.drawPath(
      leftCurtain,
      Paint()
        ..shader = LinearGradient(
          colors: [
            StageCalendarPalette.velvetDeep,
            StageCalendarPalette.velvetMid,
            StageCalendarPalette.velvetBright.withValues(alpha: .72),
            StageCalendarPalette.velvetDeep,
          ],
          stops: const [0.0, 0.42, 0.72, 1.0],
        ).createShader(
          Rect.fromLTWH(0, valanceH, maxDrape, size.height - valanceH),
        ),
    );

    // Right draped burgundy velvet curtain (mirrored).
    final rightCurtain = Path()
      ..moveTo(size.width, valanceH)
      ..lineTo(size.width - maxDrape, valanceH)
      ..quadraticBezierTo(
        size.width - maxDrape * 0.92,
        size.height * 0.30,
        size.width - maxDrape * 0.56,
        waistY,
      )
      ..quadraticBezierTo(
        size.width - maxDrape * 0.52,
        size.height * 0.78,
        size.width - maxDrape * 0.80,
        size.height,
      )
      ..lineTo(size.width, size.height)
      ..close();

    final rightTrim = Path()
      ..moveTo(size.width - maxDrape, valanceH)
      ..quadraticBezierTo(
        size.width - maxDrape * 0.92,
        size.height * 0.30,
        size.width - maxDrape * 0.56,
        waistY,
      )
      ..quadraticBezierTo(
        size.width - maxDrape * 0.52,
        size.height * 0.78,
        size.width - maxDrape * 0.80,
        size.height,
      );

    canvas.drawPath(
      rightCurtain,
      Paint()
        ..shader = LinearGradient(
          colors: [
            StageCalendarPalette.velvetDeep,
            StageCalendarPalette.velvetBright.withValues(alpha: .72),
            StageCalendarPalette.velvetMid,
            StageCalendarPalette.velvetDeep,
          ],
          stops: const [0.0, 0.28, 0.58, 1.0],
        ).createShader(
          Rect.fromLTWH(
            size.width - maxDrape,
            valanceH,
            maxDrape,
            size.height - valanceH,
          ),
        ),
    );

    // Soft velvet pleat creases and fine gold inner trim + tie-back bands.
    final pleatPaint = Paint()
      ..color = StageCalendarPalette.velvetDeep.withValues(alpha: .65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    canvas.drawPath(
      Path()
        ..moveTo(maxDrape * 0.44, valanceH)
        ..quadraticBezierTo(
          maxDrape * 0.30,
          waistY,
          maxDrape * 0.36,
          size.height,
        ),
      pleatPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(size.width - maxDrape * 0.44, valanceH)
        ..quadraticBezierTo(
          size.width - maxDrape * 0.30,
          waistY,
          size.width - maxDrape * 0.36,
          size.height,
        ),
      pleatPaint,
    );

    final trimPaint = Paint()
      ..color = StageCalendarPalette.gold.withValues(alpha: .72)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15;
    canvas.drawPath(leftTrim, trimPaint);
    canvas.drawPath(rightTrim, trimPaint);

    final tiePaint = Paint()
      ..color = StageCalendarPalette.goldSoft.withValues(alpha: .75)
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(1, waistY),
      Offset(maxDrape * 0.56, waistY),
      tiePaint,
    );
    canvas.drawLine(
      Offset(size.width - maxDrape * 0.56, waistY),
      Offset(size.width - 1, waistY),
      tiePaint,
    );

    // Top velvet valance + fine gold cornice trim.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, valanceH),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            StageCalendarPalette.velvetDeep,
            StageCalendarPalette.velvetMid,
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, valanceH)),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, valanceH - 1.5, size.width, 1.5),
      Paint()..color = StageCalendarPalette.gold,
    );

    // Warm golden stage lights spaced evenly along the top proscenium rim.
    final lightsLeft = maxDrape + 14;
    final lightsRight = size.width - maxDrape - 14;
    if (lightsRight > lightsLeft) {
      final span = lightsRight - lightsLeft;
      final count = (span / 48).round().clamp(5, 16);
      final bulbPaint = Paint()
        ..color = StageCalendarPalette.goldSoft.withValues(alpha: .92);
      for (var i = 0; i < count; i++) {
        final t = count == 1 ? 0.5 : i / (count - 1);
        final x = lightsLeft + span * t;
        final glowCenter = Offset(x, valanceH + 1.5);
        canvas.drawCircle(
          glowCenter,
          7.5,
          Paint()
            ..shader = const RadialGradient(
              colors: [Color(0x4DFFE7A3), Color(0x00FFE7A3)],
            ).createShader(Rect.fromCircle(center: glowCenter, radius: 7.5)),
        );
        canvas.drawCircle(Offset(x, valanceH + 0.8), 1.6, bulbPaint);
      }
    }

    // Delicate static 4-point star accents tucked into the top curtain corners.
    _drawStar(
      canvas,
      Offset(maxDrape + 5, valanceH + 5.5),
      2.8,
      StageCalendarPalette.goldSoft.withValues(alpha: .55),
    );
    _drawStar(
      canvas,
      Offset(size.width - maxDrape - 5, valanceH + 5.5),
      3.0,
      StageCalendarPalette.goldSoft.withValues(alpha: .62),
    );
  }

  static void _drawStar(Canvas canvas, Offset center, double r, Color color) {
    final inner = r * 0.28;
    final path = Path()
      ..moveTo(center.dx, center.dy - r)
      ..lineTo(center.dx + inner, center.dy - inner)
      ..lineTo(center.dx + r, center.dy)
      ..lineTo(center.dx + inner, center.dy + inner)
      ..lineTo(center.dx, center.dy + r)
      ..lineTo(center.dx - inner, center.dy + inner)
      ..lineTo(center.dx - r, center.dy)
      ..lineTo(center.dx - inner, center.dy - inner)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_TheaterHeaderStagePainter old) => false;
}

class _CalendarFooter extends StatelessWidget {
  const _CalendarFooter({required this.calendar, this.onOpenRules});

  final StageCalendar calendar;
  final VoidCallback? onOpenRules;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final copy = calendar.copy;
    final brightness = theme.brightness;

    return Card(
      key: const ValueKey('stage-calendar-footer'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                _LegendItem(
                  icon: Icons.check_circle_rounded,
                  label: copy.statusCollected,
                  color: StageTheme.accentText(StageTheme.green, brightness),
                ),
                _LegendItem(
                  icon: Icons.flag_rounded,
                  label: copy.statusTodayEarnable,
                  color: StageTheme.accentText(StageTheme.orange, brightness),
                ),
                _LegendItem(
                  icon: Icons.event_busy_outlined,
                  label: copy.statusMissed,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                _LegendItem(
                  icon: Icons.lock_rounded,
                  label: copy.statusFutureLocked,
                  color: StageTheme.accentText(StageTheme.amber, brightness),
                ),
              ],
            ),
            if (calendar.hasRules && onOpenRules != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('stage-calendar-footer-rules'),
                onPressed: onOpenRules,
                icon: const Icon(Icons.info_outline_rounded, size: 18),
                label: Text(copy.rulesCta),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
