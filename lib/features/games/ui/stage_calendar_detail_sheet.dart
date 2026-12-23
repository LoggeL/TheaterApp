import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../app/theme/stage_tokens.dart';
import '../../../core/app_controller.dart';
import '../data/stage_calendar_api.dart';
import '../data/wardrobe_api.dart';
import 'stage_calendar_door_tile.dart';
import 'stage_mesh.dart';
import 'stage_runner_art.dart';
import 'wardrobe_cards.dart' show legibleColor;

/// Opens the polished server-driven detail sheet for a tapped [door].
Future<void> showStageCalendarDoorSheet(
  BuildContext context, {
  required StageCalendar calendar,
  required StageCalendarDoor door,
  required AppController controller,
  Wardrobe? wardrobe,
  RunnerArt? art,
  VoidCallback? onOpenMissions,
  ValueChanged<StageCalendarDoor>? onOpenFigure,
  VoidCallback? onOpenRules,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (sheetContext) => StageCalendarDetailSheet(
    calendar: calendar,
    door: door,
    controller: controller,
    wardrobe: wardrobe,
    art: art,
    onOpenMissions: onOpenMissions == null
        ? null
        : () {
            Navigator.of(sheetContext).pop();
            onOpenMissions();
          },
    onOpenFigure: onOpenFigure == null
        ? null
        : (selected) {
            Navigator.of(sheetContext).pop();
            onOpenFigure(selected);
          },
    onOpenRules: onOpenRules == null
        ? null
        : () {
            Navigator.of(sheetContext).pop();
            onOpenRules();
          },
  ),
);

/// Server-driven detail sheet shown when tapping any day in [StageCalendar].
///
/// Strictly respects spoiler boundaries and never offers direct unlocking or
/// fake claiming: earnable today doors route to the daily missions callback.
class StageCalendarDetailSheet extends StatelessWidget {
  const StageCalendarDetailSheet({
    super.key,
    required this.calendar,
    required this.door,
    required this.controller,
    this.wardrobe,
    this.art,
    this.onOpenMissions,
    this.onOpenFigure,
    this.onOpenRules,
  });

  final StageCalendar calendar;
  final StageCalendarDoor door;
  final AppController controller;
  final Wardrobe? wardrobe;
  final RunnerArt? art;
  final VoidCallback? onOpenMissions;
  final ValueChanged<StageCalendarDoor>? onOpenFigure;
  final VoidCallback? onOpenRules;

  String _statusLabel() {
    if (door.statusLabel.isNotEmpty) return door.statusLabel;
    final copy = calendar.copy;
    return switch (door.status) {
      StageCalendarDoorStatus.collected => copy.statusCollected,
      StageCalendarDoorStatus.todayCollected => copy.statusTodayCollected,
      StageCalendarDoorStatus.todayEarnable => copy.statusTodayEarnable,
      StageCalendarDoorStatus.missed => copy.statusMissed,
      StageCalendarDoorStatus.futureLocked => copy.statusFutureLocked,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final copy = calendar.copy;
    final item = door.resolveItem(wardrobe);
    final statusText = _statusLabel().trim();
    final showMissions = door.canOpenMissions && onOpenMissions != null;
    final showFigure =
        door.canOpenFigure && door.itemId != null && onOpenFigure != null;
    final showRules =
        door.canOpenRules && calendar.hasRules && onOpenRules != null;
    final metadata = door.isCollected
        ? _collectedMetadata(context, item)
        : null;
    final bodyText = door.detailBody.trim().isNotEmpty
        ? door.detailBody.trim()
        : door.isMissed && copy.missedDetail.trim().isNotEmpty
        ? copy.missedDetail.trim()
        : door.isFutureLocked && copy.futureLockedDetail.trim().isNotEmpty
        ? copy.futureLockedDetail.trim()
        : '';
    final fallbackHint = bodyText.isEmpty && !door.isCollected
        ? (door.hint?.trim() ?? '')
        : '';
    final hasBodyOrHint = bodyText.isNotEmpty || fallbackHint.isNotEmpty;

    return SingleChildScrollView(
      key: ValueKey('calendar-detail-sheet-${door.day}'),
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        24 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: statusText.isNotEmpty
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: _stateBadge(context, statusText),
                      )
                    : const SizedBox.shrink(),
              ),
              IconButton(
                key: const ValueKey('calendar-detail-close'),
                tooltip: 'Schließen',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Semantics(
            header: true,
            child: Text(
              door.detailTitle,
              key: const ValueKey('calendar-detail-title'),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (door.dateLabel.isNotEmpty &&
              !door.detailTitle.contains(door.dateLabel)) ...[
            const SizedBox(height: 2),
            Text(
              door.dateLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 16),
          _visualShowcase(context, item),
          const SizedBox(height: 16),
          if (metadata != null) ...[metadata, const SizedBox(height: 12)],
          if (door.isTodayEarnable && calendar.todayMissions != null) ...[
            _missionsProgressBox(context, calendar.todayMissions!),
            const SizedBox(height: 12),
          ],
          if (bodyText.isNotEmpty)
            Text(
              bodyText,
              key: const ValueKey('calendar-detail-body'),
              style: theme.textTheme.bodyLarge,
            )
          else if (fallbackHint.isNotEmpty)
            _hintStrip(context, fallbackHint),
          if (showMissions || showFigure || showRules) ...[
            SizedBox(height: hasBodyOrHint ? 20 : 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showMissions)
                  FilledButton.icon(
                    key: const ValueKey('calendar-detail-missions-cta'),
                    style: FilledButton.styleFrom(
                      backgroundColor: StageCalendarPalette.todayDeep,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: onOpenMissions,
                    icon: const Icon(Icons.flag_rounded),
                    label: Text(copy.missionsCta, textAlign: TextAlign.center),
                  ),
                if (showFigure) ...[
                  if (showMissions) const SizedBox(height: 10),
                  FilledButton.icon(
                    key: const ValueKey('calendar-detail-figure-cta'),
                    onPressed: () => onOpenFigure!(door),
                    icon: Icon(
                      door.isCollected
                          ? Icons.theater_comedy_rounded
                          : Icons.checkroom_outlined,
                    ),
                    label: Text(
                      copy.figureDetailCta,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
                if (showRules) ...[
                  if (showMissions || showFigure) const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const ValueKey('calendar-detail-rules-cta'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                    ),
                    onPressed: onOpenRules,
                    icon: const Icon(Icons.info_outline_rounded),
                    label: Text(copy.rulesCta, textAlign: TextAlign.center),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _stateBadge(BuildContext context, String label) {
    final brightness = Theme.of(context).brightness;
    return switch (door.status) {
      StageCalendarDoorStatus.todayCollected => StageCalendarStateBadge(
        icon: Icons.stars_rounded,
        label: label,
        background: StageCalendarPalette.collectedGreen,
        foreground: Colors.white,
        borderColor: StageCalendarPalette.goldSoft.withValues(alpha: .8),
      ),
      StageCalendarDoorStatus.collected => StageCalendarStateBadge(
        icon: Icons.check_circle_rounded,
        label: label,
        background: StageTheme.tintedLabel(StageTheme.green, brightness).fill,
        foreground: StageTheme.tintedLabel(
          StageTheme.green,
          brightness,
        ).foreground,
        borderColor: StageTheme.green.withValues(alpha: .35),
      ),
      StageCalendarDoorStatus.todayEarnable => StageCalendarStateBadge(
        icon: Icons.flag_rounded,
        label: label,
        background: StageCalendarPalette.todayDeep,
        foreground: Colors.white,
        borderColor: StageCalendarPalette.goldSoft.withValues(alpha: .85),
      ),
      StageCalendarDoorStatus.missed => StageCalendarStateBadge(
        icon: Icons.event_busy_outlined,
        label: label,
        background: Theme.of(
          context,
        ).colorScheme.surfaceContainerHighest.withValues(alpha: .7),
        foreground: Theme.of(context).colorScheme.onSurfaceVariant,
        borderColor: Theme.of(context).colorScheme.outlineVariant,
      ),
      StageCalendarDoorStatus.futureLocked => StageCalendarStateBadge(
        icon: Icons.lock_rounded,
        label: label,
        background: StageCalendarPalette.velvetDeep,
        foreground: StageCalendarPalette.goldSoft,
        borderColor: StageCalendarPalette.gold.withValues(alpha: .55),
      ),
    };
  }

  Widget _visualShowcase(BuildContext context, WardrobeItem? item) {
    const radius = StageRadius.sheet;
    if (door.isCollected) {
      final colors = stageCalendarRarityColors(door, wardrobe);
      return SizedBox(
        key: const ValueKey('calendar-detail-portrait-stage'),
        height: 210,
        child: CustomPaint(
          painter: StageGround(
            color: StageCalendarPalette.stageDark,
            border: door.isToday
                ? StageCalendarPalette.goldSoft
                : colors.first.withValues(alpha: .72),
            borderWidth: door.isToday ? 2.2 : 1.5,
            radius: radius,
            lip: colors,
            lipHeight: 6,
          ),
          child: CustomPaint(
            painter: _PortraitLight(colors.first),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
              child: StageCalendarPortrait(
                door: door,
                controller: controller,
                wardrobe: wardrobe,
                art: art,
                small: false,
                animateShine: true,
              ),
            ),
          ),
        ),
      );
    }

    if (door.isTodayEarnable) {
      return _stage(
        key: const ValueKey('calendar-detail-today-stage'),
        height: 140,
        ground: const StageGround(
          color: Color(0xFF211714),
          border: StageCalendarPalette.goldSoft,
          borderWidth: 2,
          radius: radius,
        ),
        backdrop: (child) =>
            StageSpotlightBackdrop(radius: radius, child: child),
        plaqueBackground: StageCalendarPalette.goldSoft,
        plaqueForeground: StageCalendarPalette.stageDark,
        plaqueLeft: 24,
        emblem: const StageMedallion(
          size: 64,
          color: Color(0xFF9F3310),
          light: StageCalendarPalette.todayGlow,
          rim: StageCalendarPalette.goldSoft,
          rimWidth: 2,
          glow: Color(0x59FFE7A3),
          child: Icon(Icons.flag_rounded, size: 32, color: Colors.white),
        ),
      );
    }

    if (door.isMissed) {
      final theme = Theme.of(context);
      final dark = theme.brightness == Brightness.dark;
      final dashColor = dark
          ? const Color(0xFF6B7870)
          : const Color(0xFF8C867A);
      final ground = dark ? const Color(0xFF1F2421) : const Color(0xFFECE9E1);
      return _stage(
        key: const ValueKey('calendar-detail-missed-stage'),
        height: 116,
        ground: StageGround(color: ground, border: ground, radius: radius),
        backdrop: (child) =>
            StageDashedFrame(color: dashColor, radius: 15, child: child),
        plaqueBackground: dark
            ? const Color(0xFF2F3732)
            : const Color(0xFFDAD4C7),
        plaqueForeground: dark
            ? const Color(0xFFD5DCD6)
            : const Color(0xFF39413C),
        emblem: Icon(
          Icons.event_busy_outlined,
          size: 40,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }

    return _stage(
      key: const ValueKey('calendar-detail-locked-stage'),
      height: 140,
      ground: StageGround(
        color: StageCalendarPalette.velvetDeep,
        border: StageCalendarPalette.gold.withValues(alpha: .7),
        radius: radius,
      ),
      backdrop: (child) =>
          StageClosedDoorBackdrop(radius: radius, child: child),
      plaqueBackground: const Color(0xE621070B),
      plaqueForeground: StageCalendarPalette.goldSoft,
      emblem: const StageMedallion(
        size: 60,
        color: Color(0xFF26090E),
        rim: StageCalendarPalette.gold,
        child: Icon(
          Icons.lock_rounded,
          size: 28,
          color: StageCalendarPalette.goldSoft,
        ),
      ),
    );
  }

  /// A small stage with the emblem of the door's state and its number.
  Widget _stage({
    required Key key,
    required double height,
    required StageGround ground,
    required Widget Function(Widget child) backdrop,
    required Color plaqueBackground,
    required Color plaqueForeground,
    required Widget emblem,
    double plaqueLeft = 14,
  }) => SizedBox(
    key: key,
    height: height,
    child: CustomPaint(
      painter: ground,
      child: backdrop(
        Stack(
          fit: StackFit.expand,
          children: [
            Center(child: emblem),
            Positioned(
              left: plaqueLeft,
              top: 16,
              child: _StageDayPlaque(
                day: door.day,
                background: plaqueBackground,
                foreground: plaqueForeground,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget? _collectedMetadata(BuildContext context, WardrobeItem? item) {
    final theme = Theme.of(context);
    final surface = theme.colorScheme.surface;
    final rarityColor = legibleColor(
      stageCalendarRarityColor(door, wardrobe),
      surface,
      minimum: 4.5,
    );
    final detailTitle = door.detailTitle.trim();
    final rarityName =
        (item != null && wardrobe != null
                ? wardrobe!.catalog.rarityOf(item).name
                : door.rarity ?? '')
            .trim();
    final headline =
        (door.displayName ?? item?.name ?? door.itemName ?? door.label).trim();
    final roleLine = (door.roleLine ?? item?.role?.role ?? '').trim();
    final playLine = (door.playLine ?? item?.role?.production ?? '').trim();
    final shiny = item != null && (wardrobe?.isShiny(item) ?? false);

    final showHeadline = headline.isNotEmpty && headline != detailTitle;
    final showRoleLine =
        roleLine.isNotEmpty &&
        !detailTitle.contains(roleLine) &&
        (!showHeadline || !headline.contains(roleLine));
    final showPlayLine =
        playLine.isNotEmpty &&
        !detailTitle.contains(playLine) &&
        (!showHeadline || !headline.contains(playLine)) &&
        (!showRoleLine || !roleLine.contains(playLine));
    final hasBadges = rarityName.isNotEmpty || shiny;

    final rows = <Widget>[];
    if (showHeadline) {
      rows.add(
        Text(
          headline,
          key: const ValueKey('calendar-detail-figure-name'),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    }
    if (showRoleLine) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 3));
      rows.add(Text(roleLine, style: theme.textTheme.bodyMedium));
    }
    if (showPlayLine) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 2));
      rows.add(
        Text(
          playLine,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    if (hasBadges) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 8));
      rows.add(
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (rarityName.isNotEmpty)
              StageCalendarStateBadge(
                icon: Icons.diamond_outlined,
                label: rarityName,
                background: stageCalendarRarityColor(
                  door,
                  wardrobe,
                ).withValues(alpha: .14),
                foreground: rarityColor,
                borderColor: rarityColor.withValues(alpha: .35),
              ),
            if (shiny)
              StageCalendarStateBadge(
                icon: Icons.auto_awesome,
                label: 'Glanz-Version',
                background: StageCalendarPalette.gold.withValues(alpha: .16),
                foreground: legibleColor(StageCalendarPalette.gold, surface),
                borderColor: StageCalendarPalette.gold.withValues(alpha: .4),
              ),
          ],
        ),
      );
    }

    if (rows.isEmpty) return null;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: rows,
        ),
      ),
    );
  }

  Widget _missionsProgressBox(
    BuildContext context,
    StageCalendarMissionsSummary missions,
  ) {
    final theme = Theme.of(context);
    final summary = calendar.copy.todayMissionsSummary.trim().isNotEmpty
        ? calendar.copy.todayMissionsSummary.trim()
        : '${missions.done} / ${missions.total}';
    return Card(
      key: const ValueKey('calendar-detail-missions-progress'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.flag_outlined,
                    size: 18,
                    color: missions.allDone
                        ? StageTheme.green
                        : StageTheme.orange,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    summary,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            StageBar(
              value: missions.fraction,
              height: 7,
              color: missions.allDone ? StageTheme.green : StageTheme.orange,
              track: theme.colorScheme.surfaceContainerHighest,
            ),
          ],
        ),
      ),
    );
  }

  Widget _hintStrip(BuildContext context, String hint) {
    final theme = Theme.of(context);
    final icon = switch (door.status) {
      StageCalendarDoorStatus.todayEarnable => Icons.flag_outlined,
      StageCalendarDoorStatus.missed => Icons.info_outline_rounded,
      StageCalendarDoorStatus.futureLocked => Icons.schedule_rounded,
      _ => Icons.check_circle_outline_rounded,
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: 18, color: theme.colorScheme.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                hint,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StageDayPlaque extends StatelessWidget {
  const _StageDayPlaque({
    required this.day,
    required this.background,
    required this.foreground,
  });

  final int day;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: const BorderRadius.all(Radius.circular(8)),
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 30, minHeight: 26),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text(
          '$day',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: foreground,
            fontSize: 15,
            fontWeight: FontWeight.w900,
            height: 1.15,
          ),
        ),
      ),
    ),
  );
}

/// The light in the rarity's colour behind the figure, gone before the frame.
class _PortraitLight extends CustomPainter {
  const _PortraitLight(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    (StageMesh()..oval(
          Offset(size.width / 2, size.height * .47),
          size.width / 2 - 3,
          size.height * .47 - 3,
          [
            (0, color.withValues(alpha: .4)),
            (.45, color.withValues(alpha: .26)),
            (.8, color.withValues(alpha: .07)),
            (1, color.withValues(alpha: 0)),
          ],
          sides: 48,
        ))
        .draw(canvas);
  }

  @override
  bool shouldRepaint(_PortraitLight old) => old.color != color;
}
