import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../data/stage_calendar_api.dart';
import '../data/wardrobe_api.dart';
import 'stage_runner_art.dart';
import 'stage_runner_look.dart';
import 'wardrobe_cards.dart';

/// Shared theatrical palette for the visual stage calendar widgets.
abstract final class StageCalendarPalette {
  static const stageDark = Color(0xFF151A17);
  static const stageCard = Color(0xFF1B211D);
  static const velvetDeep = Color(0xFF3E0E15);
  static const velvetMid = Color(0xFF6B1823);
  static const velvetBright = Color(0xFF9E2534);
  static const gold = Color(0xFFE4AE39);
  static const goldSoft = Color(0xFFFFE7A3);
  static const goldRim = Color(0xFFD9A441);
  static const collectedGreen = Color(0xFF32775D);
  static const collectedGreenLight = Color(0xFF9ED6B6);
  static const todayGlow = Color(0xFFE96131);
  static const todayDeep = Color(0xFFCB4516);
}

/// Resolves the rarity accent colour for a collected [door], preferring live
/// catalog metadata from [wardrobe] and falling back to standard tier tones.
Color stageCalendarRarityColor(StageCalendarDoor door, Wardrobe? wardrobe) {
  final item = door.resolveItem(wardrobe);
  if (item != null && wardrobe != null) {
    return wardrobe.catalog.rarityOf(item).color;
  }
  return switch (door.rarity) {
    'gold' => const Color(0xFFE4AE39),
    'rot' => const Color(0xFFEB4B4B),
    'pink' => const Color(0xFFD32CE6),
    'lila' => const Color(0xFF8847FF),
    'blau' => const Color(0xFF4B69FF),
    'hellblau' => const Color(0xFF5E98D9),
    'legacy' => const Color(0xFFA47A4B),
    _ => StageCalendarPalette.gold,
  };
}

/// Resolves all rarity colours for a collected [door] (for hybrid bars).
List<Color> stageCalendarRarityColors(
  StageCalendarDoor door,
  Wardrobe? wardrobe,
) {
  final item = door.resolveItem(wardrobe);
  if (item != null && wardrobe != null) {
    return rarityColors(wardrobe.catalog, item);
  }
  return [stageCalendarRarityColor(door, wardrobe)];
}

/// Renders the real existing TheaterApp figure portrait for a collected [door].
///
/// Strictly enforces spoiler boundaries: returns an empty box if [door] is not
/// collected. Uses [WardrobeItemArt] when the catalog item is available in
/// [wardrobe] (preserving role variants, atlas fallbacks, tints, antique and
/// shine/holo treatments), and falls back to [WardrobePictures] loading from
/// the door's own portrait/thumbnail paths if [wardrobe] has not loaded yet.
class StageCalendarPortrait extends StatefulWidget {
  const StageCalendarPortrait({
    super.key,
    required this.door,
    required this.controller,
    this.wardrobe,
    this.art,
    this.small = true,
    this.animateShine = false,
  });

  final StageCalendarDoor door;
  final AppController controller;
  final Wardrobe? wardrobe;
  final RunnerArt? art;
  final bool small;
  final bool animateShine;

  @override
  State<StageCalendarPortrait> createState() => _StageCalendarPortraitState();
}

class _StageCalendarPortraitState extends State<StageCalendarPortrait> {
  ui.Image? _directImage;
  bool _loading = false;

  String? get _directPath {
    if (!widget.door.isCollected) return null;
    return widget.small
        ? (widget.door.thumb ?? widget.door.portrait)
        : (widget.door.portrait ?? widget.door.thumb);
  }

  @override
  void initState() {
    super.initState();
    _loadDirectIfNeeded();
  }

  @override
  void didUpdateWidget(StageCalendarPortrait old) {
    super.didUpdateWidget(old);
    if (old.door.itemId != widget.door.itemId ||
        old.door.portrait != widget.door.portrait ||
        old.door.thumb != widget.door.thumb ||
        old.door.isCollected != widget.door.isCollected ||
        old.wardrobe != widget.wardrobe ||
        old.small != widget.small) {
      _directImage = null;
      _loadDirectIfNeeded();
    }
  }

  Future<void> _loadDirectIfNeeded() async {
    if (!widget.door.isCollected) return;
    if (widget.door.resolveItem(widget.wardrobe) != null) return;
    final path = _directPath;
    if (path == null) return;
    final cached = WardrobePictures.cached(path);
    if (cached != null) {
      _directImage = cached;
      return;
    }
    if (_loading) return;
    _loading = true;
    try {
      bool shown() => mounted;
      final loaded = path == widget.door.thumb
          ? await WardrobePictures.load(
              widget.controller,
              path,
              shown: shown,
            )
          : await WardrobePictures.loadPortrait(
              widget.controller,
              path,
              shown: shown,
            );
      if (!mounted || path != _directPath) return;
      setState(() => _directImage = loaded);
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final door = widget.door;
    if (!door.isCollected) return const SizedBox.shrink();

    final wardrobe = widget.wardrobe;
    final item = door.resolveItem(wardrobe);
    if (item != null && wardrobe != null) {
      final variant = wardrobe.variantOf(item);
      final look = item.inRole(variant);
      final rarity = wardrobe.catalog.rarityOf(item);
      final shiny = wardrobe.isShiny(item);
      final holo = item.unique || rarity.holo;
      return Stack(
        fit: StackFit.expand,
        children: [
          WardrobeItemArt(
            key: ValueKey('calendar-portrait-art-${door.day}'),
            item: look,
            controller: widget.controller,
            art: widget.art,
            antique: rarity.antique,
            small: widget.small,
          ),
          if (shiny)
            Positioned.fill(
              child: IgnorePointer(
                child: ShineOverlay(animate: widget.animateShine),
              ),
            ),
          if (holo)
            Positioned.fill(
              child: IgnorePointer(
                child: HoloOverlay(animate: widget.animateShine),
              ),
            ),
        ],
      );
    }

    final image = _directImage ?? WardrobePictures.cached(_directPath);
    if (image != null) {
      return RawImage(
        key: ValueKey('calendar-portrait-raw-${door.day}'),
        image: image,
        fit: BoxFit.contain,
        filterQuality: kIsWeb ? FilterQuality.low : FilterQuality.medium,
      );
    }

    return Center(
      child: Icon(
        Icons.theater_comedy_rounded,
        key: ValueKey('calendar-portrait-fallback-${door.day}'),
        size: widget.small ? 32 : 52,
        color: StageCalendarPalette.goldSoft.withValues(alpha: .72),
      ),
    );
  }
}

/// Non-color-only state badge pairing a distinct [icon] with a concise [label].
class StageCalendarStateBadge extends StatelessWidget {
  const StageCalendarStateBadge({
    super.key,
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    this.borderColor,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final Color? borderColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(compact ? 6 : 999),
        border: borderColor == null
            ? null
            : Border.all(color: borderColor!, width: 1),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 5 : 8,
          vertical: compact ? 2 : 3.5,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: compact ? 11 : 13, color: foreground),
            SizedBox(width: compact ? 3 : 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: foreground,
                  fontSize: compact ? 9.5 : 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .2,
                  height: 1.1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One numbered day tile in the visual stage calendar grid.
///
/// Every state uses distinct non-color cues (iconography, frame geometry/border
/// style, background texture, badge label and full semantics):
/// - Collected (past): real portrait, solid stage frame, green check emblem,
///   character name, rarity stripe.
/// - Collected (today): real portrait, glowing gold double frame, parted
///   curtain valance, TODAY star/check emblem.
/// - Today earnable: parted spotlight curtains, thick bright gold/orange frame,
///   prominent TODAY badge, mission flag/play medallion, actionable CTA cue.
/// - Past missed: muted dashed frame, empty/missed icon, zero unowned portrait,
///   clear status indicator.
/// - Future locked: closed pleated velvet theater doors, brass trim, sealed
///   padlock emblem, prominent gold number, zero spoilers.
class StageCalendarDoorTile extends StatelessWidget {
  const StageCalendarDoorTile({
    super.key,
    required this.door,
    required this.copy,
    required this.controller,
    required this.onTap,
    this.wardrobe,
    this.art,
    this.todayMissions,
  });

  final StageCalendarDoor door;
  final StageCalendarCopy copy;
  final AppController controller;
  final VoidCallback onTap;
  final Wardrobe? wardrobe;
  final RunnerArt? art;
  final StageCalendarMissionsSummary? todayMissions;

  String _statusText() {
    if (door.statusLabel.isNotEmpty) return door.statusLabel;
    return switch (door.status) {
      StageCalendarDoorStatus.collected => copy.statusCollected,
      StageCalendarDoorStatus.todayCollected => copy.statusTodayCollected,
      StageCalendarDoorStatus.todayEarnable => copy.statusTodayEarnable,
      StageCalendarDoorStatus.missed => copy.statusMissed,
      StageCalendarDoorStatus.futureLocked => copy.statusFutureLocked,
    };
  }

  String _semanticsLabel() {
    final item = door.resolveItem(wardrobe);
    final figureName = door.isCollected
        ? (door.displayName ?? item?.name ?? door.itemName)
        : null;
    final parts = <String>[
      door.label,
      door.dateLabel,
      if (door.isToday) copy.todayBadge,
      _statusText(),
      if (figureName != null && figureName.isNotEmpty) figureName,
      if (!door.isCollected && door.hint != null && door.hint!.isNotEmpty)
        door.hint!,
    ];
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final Widget tile = switch (door.status) {
      StageCalendarDoorStatus.collected => _buildCollected(
        context,
        isToday: false,
      ),
      StageCalendarDoorStatus.todayCollected => _buildCollected(
        context,
        isToday: true,
      ),
      StageCalendarDoorStatus.todayEarnable => _buildTodayEarnable(context),
      StageCalendarDoorStatus.missed => _buildMissed(context),
      StageCalendarDoorStatus.futureLocked => _buildFutureLocked(context),
    };

    return Semantics(
      key: ValueKey('calendar-door-semantics-${door.day}'),
      button: true,
      selected: door.isToday,
      label: _semanticsLabel(),
      child: ExcludeSemantics(child: tile),
    );
  }

  Widget _buildCollected(BuildContext context, {required bool isToday}) {
    final item = door.resolveItem(wardrobe);
    final colors = stageCalendarRarityColors(door, wardrobe);
    final primaryRarity = colors.first;
    final shiny = item != null && (wardrobe?.isShiny(item) ?? false);
    final figureName = item?.name ?? door.itemName ?? door.displayName ?? '';
    final statusText = _statusText();
    final radius = BorderRadius.circular(14);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: isToday
            ? const [
                BoxShadow(
                  color: Color(0x55E4AE39),
                  blurRadius: 14,
                  spreadRadius: 1,
                  offset: Offset(0, 3),
                ),
              ]
            : const [
                BoxShadow(
                  color: Color(0x22000000),
                  blurRadius: 6,
                  offset: Offset(0, 2),
                ),
              ],
      ),
      child: Material(
        key: ValueKey('calendar-door-${door.day}'),
        color: StageCalendarPalette.stageDark,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: isToday
                ? StageCalendarPalette.goldSoft
                : primaryRarity.withValues(alpha: .72),
            width: isToday ? 2.4 : 1.5,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0, -.15),
                      radius: .95,
                      colors: [
                        (isToday ? StageCalendarPalette.gold : primaryRarity)
                            .withValues(alpha: isToday ? .38 : .28),
                        StageCalendarPalette.stageDark,
                      ],
                    ),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (isToday)
                        const Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: _StageValancePainter(
                                showSideDrapes: true,
                              ),
                            ),
                          ),
                        ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          6,
                          isToday ? 22 : 20,
                          6,
                          4,
                        ),
                        child: StageCalendarPortrait(
                          door: door,
                          controller: controller,
                          wardrobe: wardrobe,
                          art: art,
                          small: true,
                        ),
                      ),
                      Positioned(
                        left: 6,
                        top: 6,
                        child: _DayNumberPlaque(
                          day: door.day,
                          background: isToday
                              ? StageCalendarPalette.gold
                              : const Color(0xD9151A17),
                          foreground: isToday
                              ? StageCalendarPalette.stageDark
                              : StageCalendarPalette.goldSoft,
                          borderColor: isToday
                              ? StageCalendarPalette.goldSoft
                              : StageCalendarPalette.gold.withValues(
                                  alpha: .55,
                                ),
                        ),
                      ),
                      Positioned(
                        right: 6,
                        top: 6,
                        child: isToday
                            ? _TodayCrownChip(
                                label: copy.todayBadge,
                                icon: Icons.stars_rounded,
                                background: StageCalendarPalette.collectedGreen,
                                foreground: Colors.white,
                                borderColor: StageCalendarPalette.goldSoft,
                              )
                            : DecoratedBox(
                                key: ValueKey('calendar-check-${door.day}'),
                                decoration: BoxDecoration(
                                  color: StageCalendarPalette.collectedGreen,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: StageCalendarPalette
                                        .collectedGreenLight,
                                    width: 1.2,
                                  ),
                                ),
                                child: const Padding(
                                  padding: EdgeInsets.all(2.5),
                                  child: Icon(
                                    Icons.check_rounded,
                                    size: 12,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                      ),
                      if (shiny)
                        const Positioned(
                          right: 6,
                          bottom: 4,
                          child: Icon(
                            Icons.auto_awesome,
                            size: 14,
                            color: StageCalendarPalette.goldSoft,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Container(
                color: const Color(0xFF1E2521),
                padding: const EdgeInsets.fromLTRB(7, 4, 7, 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (figureName.isNotEmpty)
                      Text(
                        figureName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                    const SizedBox(height: 1.5),
                    Row(
                      children: [
                        Icon(
                          isToday
                              ? Icons.stars_rounded
                              : Icons.check_circle_rounded,
                          size: 11,
                          color: isToday
                              ? StageCalendarPalette.goldSoft
                              : StageCalendarPalette.collectedGreenLight,
                        ),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            statusText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isToday
                                  ? StageCalendarPalette.goldSoft
                                  : StageCalendarPalette.collectedGreenLight,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 4,
                child: colors.length == 1
                    ? ColoredBox(color: colors.first)
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: rarityGradient(colors),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTodayEarnable(BuildContext context) {
    final radius = BorderRadius.circular(14);
    final statusText = _statusText();
    final missions = todayMissions;
    final missionBadge = missions != null && missions.total > 0
        ? '${missions.done}/${missions.total}'
        : null;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const [
          BoxShadow(
            color: Color(0x66E96131),
            blurRadius: 16,
            spreadRadius: 1,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        key: ValueKey('calendar-door-${door.day}'),
        color: const Color(0xFF211714),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: const BorderSide(
            color: StageCalendarPalette.goldSoft,
            width: 2.5,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: CustomPaint(
            painter: const _TodaySpotlightStagePainter(),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(7, 7, 7, 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _DayNumberPlaque(
                        day: door.day,
                        background: StageCalendarPalette.goldSoft,
                        foreground: StageCalendarPalette.stageDark,
                        borderColor: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: _TodayCrownChip(
                            label: copy.todayBadge,
                            icon: Icons.auto_awesome,
                            background: StageCalendarPalette.todayDeep,
                            foreground: Colors.white,
                            borderColor: StageCalendarPalette.goldSoft,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Expanded(
                    child: Center(
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const RadialGradient(
                            colors: [Color(0xFFE96131), Color(0xFF9F3310)],
                          ),
                          border: Border.all(
                            color: StageCalendarPalette.goldSoft,
                            width: 1.8,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x80FFE7A3),
                              blurRadius: 12,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.flag_rounded,
                          size: 24,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: StageCalendarPalette.todayDeep,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: StageCalendarPalette.goldSoft.withValues(
                          alpha: .65,
                        ),
                        width: 1,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.play_arrow_rounded,
                            size: 13,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 2),
                          Flexible(
                            child: Text(
                              missionBadge ?? statusText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                height: 1.1,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (missionBadge != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      statusText,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: StageCalendarPalette.goldSoft,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        height: 1.1,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMissed(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final bg = dark ? const Color(0xFF1F2421) : const Color(0xFFECE9E1);
    final dashColor = dark
        ? const Color(0xFF647068)
        : const Color(0xFF8C867A);
    final ink = dark ? const Color(0xFFD5DCD6) : const Color(0xFF39413C);
    final subInk = dark ? const Color(0xFF9EA8A0) : const Color(0xFF5D645E);
    final radius = BorderRadius.circular(14);
    final statusText = _statusText();

    return Material(
      key: ValueKey('calendar-door-${door.day}'),
      color: bg,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: CustomPaint(
          painter: _DashedRRectPainter(
            color: dashColor,
            radius: 13.5,
            strokeWidth: 1.5,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(7, 7, 7, 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    _DayNumberPlaque(
                      day: door.day,
                      background: dark
                          ? const Color(0xFF2B322E)
                          : const Color(0xFFDED9CE),
                      foreground: ink,
                      borderColor: dashColor.withValues(alpha: .7),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.event_busy_outlined,
                      key: ValueKey('calendar-missed-icon-${door.day}'),
                      size: 16,
                      color: subInk,
                    ),
                  ],
                ),
                Expanded(
                  child: Center(
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: dark
                            ? const Color(0xFF282F2B)
                            : const Color(0xFFE1DDD2),
                        border: Border.all(
                          color: dashColor.withValues(alpha: .55),
                          width: 1.2,
                        ),
                      ),
                      child: Icon(
                        Icons.hourglass_empty_rounded,
                        size: 21,
                        color: subInk,
                      ),
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: dark
                        ? const Color(0xFF29302C)
                        : const Color(0xFFE0DBD0),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(
                      color: dashColor.withValues(alpha: .6),
                      width: 1,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.remove_circle_outline_rounded,
                          size: 11,
                          color: ink,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            statusText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ink,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFutureLocked(BuildContext context) {
    final radius = BorderRadius.circular(14);
    final statusText = _statusText();

    return Material(
      key: ValueKey('calendar-door-${door.day}'),
      color: StageCalendarPalette.velvetDeep,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: StageCalendarPalette.goldRim.withValues(alpha: .58),
          width: 1.4,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: CustomPaint(
          painter: const _ClosedTheaterDoorPainter(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(7, 9, 7, 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.topCenter,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xCC21070B),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: StageCalendarPalette.gold.withValues(alpha: .72),
                        width: 1,
                      ),
                    ),
                    child: Text(
                      '${door.day}',
                      style: const TextStyle(
                        color: StageCalendarPalette.goldSoft,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -.2,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xCC24080D),
                        border: Border.all(
                          color: StageCalendarPalette.gold.withValues(
                            alpha: .65,
                          ),
                          width: 1.2,
                        ),
                      ),
                      child: const Icon(
                        Icons.lock_rounded,
                        size: 18,
                        color: StageCalendarPalette.goldSoft,
                      ),
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xB81C060A),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.schedule_rounded,
                          size: 10.5,
                          color: StageCalendarPalette.goldSoft,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            statusText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: StageCalendarPalette.goldSoft,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ],
                    ),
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

/// Crisp numbered plaque used across door states.
class _DayNumberPlaque extends StatelessWidget {
  const _DayNumberPlaque({
    required this.day,
    required this.background,
    required this.foreground,
    required this.borderColor,
  });

  final int day;
  final Color background;
  final Color foreground;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 24, minHeight: 22),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Text(
        '$day',
        style: TextStyle(
          color: foreground,
          fontSize: 12,
          fontWeight: FontWeight.w900,
          height: 1.05,
        ),
      ),
    );
  }
}

/// Prominent TODAY indicator chip pairing icon + uppercase server label.
class _TodayCrownChip extends StatelessWidget {
  const _TodayCrownChip({
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.borderColor,
  });

  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 10.5, color: foreground),
            const SizedBox(width: 2.5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: foreground,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .3,
                  height: 1.05,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Paints a top theater velvet valance and optional parted side drapes.
class _StageValancePainter extends CustomPainter {
  const _StageValancePainter({this.showSideDrapes = false});

  final bool showSideDrapes;

  @override
  void paint(Canvas canvas, Size size) {
    final velvet = Paint()..color = StageCalendarPalette.velvetMid;
    final darkFold = Paint()..color = StageCalendarPalette.velvetDeep;
    final fringe = Paint()..color = StageCalendarPalette.gold;

    if (showSideDrapes) {
      final drapeW = min(size.width * .11, 14.0);
      canvas.drawRect(Rect.fromLTWH(0, 0, drapeW, size.height), velvet);
      canvas.drawRect(
        Rect.fromLTWH(size.width - drapeW, 0, drapeW, size.height),
        velvet,
      );
      canvas.drawRect(
        Rect.fromLTWH(drapeW * .45, 0, 2, size.height),
        darkFold,
      );
      canvas.drawRect(
        Rect.fromLTWH(size.width - drapeW * .55, 0, 2, size.height),
        darkFold,
      );
    }

    final valanceH = min(size.height * .08, 10.0);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, valanceH), velvet);
    canvas.drawRect(Rect.fromLTWH(0, valanceH - 2, size.width, 2), fringe);
  }

  @override
  bool shouldRepaint(_StageValancePainter old) =>
      old.showSideDrapes != showSideDrapes;
}

/// Paints the spotlight beam + parted velvet curtains for TODAY's earnable tile.
class _TodaySpotlightStagePainter extends CustomPainter {
  const _TodaySpotlightStagePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // Warm top-down theater spotlight beam.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -.55),
          radius: 1.15,
          colors: [
            Color(0x66FFE7A3),
            Color(0x4DE96131),
            Color(0x001B211D),
          ],
          stops: [0.0, 0.45, 1.0],
        ).createShader(rect),
    );

    // Parted side curtains framing the lit stage.
    final drapeW = min(size.width * .12, 16.0);
    final velvet = Paint()..color = StageCalendarPalette.velvetMid;
    final fold = Paint()..color = StageCalendarPalette.velvetDeep;
    final leftPath = Path()
      ..moveTo(0, 0)
      ..lineTo(drapeW * 1.4, 0)
      ..quadraticBezierTo(drapeW * .55, size.height * .48, drapeW * .85, size.height)
      ..lineTo(0, size.height)
      ..close();
    final rightPath = Path()
      ..moveTo(size.width, 0)
      ..lineTo(size.width - drapeW * 1.4, 0)
      ..quadraticBezierTo(
        size.width - drapeW * .55,
        size.height * .48,
        size.width - drapeW * .85,
        size.height,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(leftPath, velvet);
    canvas.drawPath(rightPath, velvet);

    // Valance & gold trim across the top edge.
    const valanceH = 6.0;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, valanceH), fold);
    canvas.drawRect(
      Rect.fromLTWH(0, valanceH - 1.8, size.width, 1.8),
      Paint()..color = StageCalendarPalette.gold,
    );
  }

  @override
  bool shouldRepaint(_TodaySpotlightStagePainter old) => false;
}

/// Paints closed velvet double theater doors with subtle pleats and brass trim.
class _ClosedTheaterDoorPainter extends CustomPainter {
  const _ClosedTheaterDoorPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // Vertical velvet pleat gradient.
    final foldW = max(size.width / 6, 14.0);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          colors: [
            StageCalendarPalette.velvetDeep,
            StageCalendarPalette.velvetMid,
            StageCalendarPalette.velvetDeep,
          ],
          tileMode: TileMode.repeated,
        ).createShader(Rect.fromLTWH(0, 0, foldW, size.height)),
    );

    // Subtle vignette so center brass lock and door number pop clearly.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -.1),
          radius: .95,
          colors: [Color(0x18FFE7A3), Color(0x66160407)],
        ).createShader(rect),
    );

    // Double-door vertical seam + subtle inner brass frame.
    final cx = size.width / 2;
    canvas.drawLine(
      Offset(cx, 6),
      Offset(cx, size.height - 6),
      Paint()
        ..color = const Color(0x55120306)
        ..strokeWidth = 2,
    );
    final inset = Rect.fromLTWH(5, 5, size.width - 10, size.height - 10);
    canvas.drawRRect(
      RRect.fromRectAndRadius(inset, const Radius.circular(9)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = StageCalendarPalette.gold.withValues(alpha: .28),
    );

    // Top gold cornice bar.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, 4),
      Paint()..color = StageCalendarPalette.gold.withValues(alpha: .72),
    );
  }

  @override
  bool shouldRepaint(_ClosedTheaterDoorPainter old) => false;
}

/// Paints a crisp dashed rounded rectangle border (non-color-only indicator for
/// missed/empty past slots).
class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({
    required this.color,
    required this.radius,
    required this.strokeWidth,
  });

  final Color color;
  final double radius;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = strokeWidth;
    final rect = Rect.fromLTWH(
      inset,
      inset,
      max(0, size.width - inset * 2),
      max(0, size.height - inset * 2),
    );
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    const dash = 6.0;
    const gap = 4.5;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = min(distance + dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter old) =>
      old.color != color ||
      old.radius != radius ||
      old.strokeWidth != strokeWidth;
}

/// Public painter for a miniature closed velvet theater door (reused in detail
/// sheets and entry cards).
class StageClosedDoorBackdrop extends StatelessWidget {
  const StageClosedDoorBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: const _ClosedTheaterDoorPainter(), child: child);
  }
}

/// Public painter for a spotlight parted-curtain stage backdrop (reused in
/// detail sheets and entry cards).
class StageSpotlightBackdrop extends StatelessWidget {
  const StageSpotlightBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: const _TodaySpotlightStagePainter(),
      child: child,
    );
  }
}

/// Public dashed frame container (reused for missed state in detail sheets).
class StageDashedFrame extends StatelessWidget {
  const StageDashedFrame({
    super.key,
    required this.color,
    required this.child,
    this.radius = 16,
  });

  final Color color;
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _DashedRRectPainter(
        color: color,
        radius: radius,
        strokeWidth: 1.6,
      ),
      child: child,
    );
  }
}
