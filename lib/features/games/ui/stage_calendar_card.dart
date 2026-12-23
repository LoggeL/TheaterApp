import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../app/theme/stage_tokens.dart';
import '../../../core/app_controller.dart';
import '../data/missions_api.dart';
import '../data/stage_calendar_api.dart';
import '../data/wardrobe_api.dart';
import 'missions_card.dart' show openStageCalendar;
import 'runner/menu_parts.dart';
import 'stage_calendar_door_tile.dart';
import 'stage_calendar_screen.dart' show StageProscenium;
import 'stage_mesh.dart';
import 'stage_runner_art.dart';

/// The stage calendar on the Bühnenlauf menu: a small stage of its own with
/// the picture of the day, whether today's door is still to be earned and how
/// many are collected, all in the server's words. A tap anywhere on it opens
/// the calendar.
///
/// It follows the live calendar by itself, so a run or a reroll changes only
/// this card, and takes no room without one to show.
class StageCalendarCard extends StatefulWidget {
  const StageCalendarCard({
    super.key,
    required this.controller,
    this.margin = EdgeInsets.zero,
    this.onMissions,
    this.onShowMissions,
  });
  final AppController controller;

  /// The room around it, which comes and goes with it.
  final EdgeInsets margin;

  /// The day's missions, loaded anew from within the calendar.
  final ValueChanged<DailyMissions>? onMissions;

  /// Leads from the calendar back to the missions of the menu; without it the
  /// calendar does not offer that.
  final VoidCallback? onShowMissions;

  @override
  State<StageCalendarCard> createState() => _StageCalendarCardState();
}

class _StageCalendarCardState extends State<StageCalendarCard> {
  late ValueListenable<StageCalendar?> _calendar;
  late ValueListenable<Wardrobe?> _wardrobe;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  void _attach() {
    _calendar = stageCalendarNotifier(widget.controller)..addListener(_changed);
    _wardrobe = wardrobeNotifier(widget.controller)..addListener(_changed);
  }

  void _detach() {
    _calendar.removeListener(_changed);
    _wardrobe.removeListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(StageCalendarCard old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      _detach();
      _attach();
    }
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  /// Everything the calendar and the menu below it show. What does not arrive
  /// stays as it was.
  Future<StageCalendar?> _refresh() async {
    final controller = widget.controller;
    StageCalendar? latest;
    if (wardrobeAvailable(controller)) {
      try {
        latest = (await loadWardrobe(controller)).stageCalendar;
      } catch (_) {}
    }
    if (missionsAvailable(controller)) {
      try {
        final missions = await loadMissions(controller);
        if (mounted) widget.onMissions?.call(missions);
        latest ??= missions.stageCalendar;
      } catch (_) {}
    }
    if (latest == null && stageCalendarAvailable(controller)) {
      try {
        latest = await loadStageCalendar(controller);
      } catch (_) {}
    }
    return latest ?? stageCalendarNotifier(controller).value;
  }

  void _open(StageCalendar calendar) {
    final showMissions = widget.onShowMissions;
    unawaited(
      openStageCalendar(
        context,
        controller: widget.controller,
        initial: calendar,
        wardrobe: _wardrobe.value,
        art: RunnerArt.loaded,
        onRefresh: _refresh,
        onOpenMissions: showMissions == null
            ? null
            : (calendarContext) {
                Navigator.of(calendarContext).pop();
                showMissions();
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final calendar = _calendar.value;
    if (calendar == null || !calendar.visibleInMenu) {
      return const SizedBox.shrink();
    }
    final wardrobe = _wardrobe.value;
    return Padding(
      padding: widget.margin,
      child: MenuPart(
        inputs: [calendar, wardrobe],
        builder: (context) => _CalendarStage(
          calendar: calendar,
          controller: widget.controller,
          wardrobe: wardrobe,
          onOpen: () => _open(calendar),
        ),
      ),
    );
  }
}

/// How the card looks while today's door is open to be earned, once it is
/// collected, and on a day without a door.
enum _Mood {
  earnable(
    icon: Icons.flag_rounded,
    ground: Color(0xFF2B1A15),
    track: Color(0xFF4A352D),
    bar: StageTheme.orange,
    badge: StageCalendarPalette.todayDeep,
    onBadge: Colors.white,
    border: 2.4,
    light: .42,
  ),
  collected(
    icon: Icons.stars_rounded,
    ground: StageCalendarPalette.stageCard,
    track: Color(0xFF2F3932),
    bar: StageCalendarPalette.collectedGreenLight,
    badge: StageCalendarPalette.collectedGreen,
    onBadge: Colors.white,
  ),
  noDoor(
    icon: Icons.event_available_rounded,
    ground: StageCalendarPalette.stageCard,
    track: Color(0xFF2F3932),
    bar: StageTheme.orange,
    badge: Color(0xFF2D3530),
    onBadge: StageCalendarPalette.goldSoft,
  );

  const _Mood({
    required this.icon,
    required this.ground,
    required this.track,
    required this.bar,
    required this.badge,
    required this.onBadge,
    this.border = 1.2,
    this.light = .22,
  });
  final IconData icon;
  final Color ground, track, bar, badge, onBadge;
  final double border, light;
}

class _CalendarStage extends StatelessWidget {
  const _CalendarStage({
    required this.calendar,
    required this.controller,
    required this.wardrobe,
    required this.onOpen,
  });
  final StageCalendar calendar;
  final AppController controller;
  final Wardrobe? wardrobe;
  final VoidCallback onOpen;

  /// The first of [texts] that says something.
  static String _said(Iterable<String?> texts) => texts
      .map((text) => text?.trim() ?? '')
      .firstWhere((text) => text.isNotEmpty, orElse: () => '');

  @override
  Widget build(BuildContext context) {
    final copy = calendar.copy, today = calendar.todayDoor;
    final mood = switch (today) {
      StageCalendarDoor(isCollected: true) => _Mood.collected,
      StageCalendarDoor(isTodayEarnable: true) => _Mood.earnable,
      _ => _Mood.noDoor,
    };
    final title = _said([copy.entryTitle, calendar.title]);
    final status = switch (mood) {
      _Mood.collected => _said([today!.statusLabel, copy.statusTodayCollected]),
      _Mood.earnable => _said([today!.statusLabel, copy.statusTodayEarnable]),
      _Mood.noDoor => calendar.heading.trim(),
    };
    final count = _said([
      copy.progressSummary,
      copy.progressShort,
      '${calendar.collectedCount} von ${calendar.totalDays}',
    ]);
    final line = _said([
      // Whose figure it is, only once it is collected.
      if (mood == _Mood.collected) ...[
        today!.displayName,
        today.resolveItem(wardrobe)?.name,
        today.itemName,
        today.label,
      ],
      copy.entrySubtitle,
      calendar.subtitle,
    ]);
    // "Beendet · 21 von 24 …" says the count as well: it takes its place.
    final counted = line.contains(count);
    final progress = counted ? line : count;
    final note = counted || line == title || line == status ? '' : line;

    final large = StageText.isLarge(context);
    final heading = [
      FitWord(
        title,
        key: const ValueKey('stage-calendar-card-title'),
        style: StageText.section.copyWith(color: Colors.white),
      ),
      if (note.isNotEmpty)
        Text(
          note,
          key: const ValueKey('stage-calendar-card-note'),
          maxLines: large ? null : 2,
          overflow: large ? null : TextOverflow.ellipsis,
          style: StageText.note.copyWith(color: const Color(0xFFDAE0D9)),
        ),
      const SizedBox(height: StageSpace.s),
      RunnerBar(
        calendar.progressFraction,
        color: calendar.isComplete
            ? StageCalendarPalette.collectedGreenLight
            : mood.bar,
        track: mood.track,
      ),
      const SizedBox(height: StageSpace.xs),
      Text(
        progress,
        key: const ValueKey('stage-calendar-card-progress'),
        style: StageText.note.copyWith(
          color: const Color(0xFFF2F3ED),
          fontWeight: FontWeight.w500,
        ),
      ),
    ];
    final top = Row(
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: status.isEmpty || status == title
                ? null
                : _Badge(mood, status),
          ),
        ),
        const SizedBox(width: StageSpace.s),
        const Icon(
          Icons.chevron_right,
          size: 20,
          color: StageCalendarPalette.goldSoft,
        ),
      ],
    );
    final picture = _DayPicture(
      mood,
      today,
      controller: controller,
      wardrobe: wardrobe,
    );
    final scene = StageProscenium(
      radius: StageRadius.sheet,
      inset: mood.border,
      light: mood.light,
      ties: false,
    );
    return Semantics(
      key: const ValueKey('stage-calendar-card'),
      container: true,
      button: true,
      label: [
        title,
        status,
        note,
        progress,
      ].where((text) => text.isNotEmpty).toSet().join(', '),
      onTap: onOpen,
      excludeSemantics: true,
      child: CustomPaint(
        painter: StageGround(
          color: mood.ground,
          border: mood == _Mood.earnable
              ? StageCalendarPalette.goldSoft
              : StageCalendarPalette.gold.withValues(alpha: .6),
          borderWidth: mood.border,
          radius: StageRadius.sheet,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onOpen,
            borderRadius: StageRadius.sheetAll,
            splashFactory: NoSplash.splashFactory,
            child: CustomPaint(
              painter: scene,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  StageProscenium.sideRoom,
                  StageProscenium.topRoom,
                  StageProscenium.sideRoom,
                  StageSpace.m,
                ),
                // Beside the picture large text would break within its words.
                child: large
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              picture,
                              const SizedBox(width: StageSpace.m),
                              Expanded(child: top),
                            ],
                          ),
                          const SizedBox(height: StageSpace.s),
                          ...heading,
                        ],
                      )
                    : Row(
                        children: [
                          picture,
                          const SizedBox(width: StageSpace.m),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                top,
                                const SizedBox(height: StageSpace.xs),
                                ...heading,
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

/// The state of the day in a word, on a plate with a golden rim.
class _Badge extends StatelessWidget {
  const _Badge(this.mood, this.label);
  final _Mood mood;
  final String label;

  @override
  Widget build(BuildContext context) => CustomPaint(
    key: const ValueKey('stage-calendar-card-status'),
    painter: StageGround(
      color: mood.badge,
      border: StageCalendarPalette.goldSoft.withValues(alpha: .75),
      borderWidth: 1,
      radius: 11,
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: StageSpace.s,
        vertical: 3,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(mood.icon, size: 14, color: mood.onBadge),
          const SizedBox(width: StageSpace.xs),
          Flexible(
            child: FitWord(
              label,
              style: StageText.small.copyWith(color: mood.onBadge),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The day in a golden frame: the figure once it is collected, before that
/// only the number of the door in the light, never who waits behind it. A
/// closed door on a day without one.
class _DayPicture extends StatelessWidget {
  const _DayPicture(
    this.mood,
    this.door, {
    required this.controller,
    required this.wardrobe,
  });
  final _Mood mood;
  final StageCalendarDoor? door;
  final AppController controller;
  final Wardrobe? wardrobe;

  static const _radius = 10.0, _portrait = 90.0;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 72,
    height: 96,
    child: CustomPaint(
      painter: StageGround(
        color: switch (mood) {
          _Mood.collected => StageCalendarPalette.stageDark,
          _Mood.earnable => const Color(0xFF211714),
          _Mood.noDoor => StageCalendarPalette.velvetDeep,
        },
        border: mood == _Mood.noDoor
            ? StageCalendarPalette.gold.withValues(alpha: .65)
            : StageCalendarPalette.goldSoft,
        borderWidth: 1.6,
        radius: _radius,
      ),
      child: switch (mood) {
        // The pictures have room around the figure: larger than the frame,
        // it stands on the lower edge and fills it.
        _Mood.collected => Padding(
          padding: const EdgeInsets.all(2.5),
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.bottomCenter,
              minWidth: _portrait,
              maxWidth: _portrait,
              minHeight: _portrait,
              maxHeight: _portrait,
              child: StageCalendarPortrait(
                door: door!,
                controller: controller,
                wardrobe: wardrobe,
                art: RunnerArt.loaded,
                light: false,
              ),
            ),
          ),
        ),
        _Mood.earnable => StageSpotlightBackdrop(
          radius: _radius,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${door!.day}',
                  textScaler: TextScaler.noScaling,
                  style: StageText.page.copyWith(
                    color: StageCalendarPalette.goldSoft,
                    height: 1,
                  ),
                ),
                const SizedBox(height: StageSpace.xs),
                const Icon(Icons.flag_rounded, size: 18, color: Colors.white),
              ],
            ),
          ),
        ),
        _Mood.noDoor => const StageClosedDoorBackdrop(
          radius: _radius,
          child: Center(
            child: Icon(
              Icons.calendar_month_rounded,
              size: 28,
              color: StageCalendarPalette.goldSoft,
            ),
          ),
        ),
      },
    ),
  );
}
