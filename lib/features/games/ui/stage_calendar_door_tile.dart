import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../data/stage_calendar_api.dart';
import '../data/wardrobe_api.dart';
import 'stage_mesh.dart';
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
    'unique' => const Color(0xFFB388FF),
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
    this.light = true,
  });

  final StageCalendarDoor door;
  final AppController controller;
  final Wardrobe? wardrobe;
  final RunnerArt? art;
  final bool small;
  final bool animateShine;

  /// Whether the light of a shiny or unique figure lies over it. It is a
  /// gradient, which the menu of the game does without.
  final bool light;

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
          ? await WardrobePictures.load(widget.controller, path, shown: shown)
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
      final shiny = widget.light && wardrobe.isShiny(item);
      final holo = widget.light && (item.unique || rarity.holo);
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
/// - Collected (past): real portrait on a ground in the tone of its rarity,
///   green check emblem, character name, rarity lip.
/// - Collected (today): real portrait, thick gold frame, parted curtains,
///   TODAY star/check emblem.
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

  /// The tappable surface on a painted ground. Nothing is clipped, so there is
  /// no ripple either, which would have to be cut to the round corners; a
  /// tapped tile lights up instead.
  Widget _surface({
    required StageGround ground,
    CustomPainter? scene,
    required Widget child,
  }) => CustomPaint(
    painter: ground,
    child: Material(
      key: ValueKey('calendar-door-${door.day}'),
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: _tileRadius,
        splashFactory: NoSplash.splashFactory,
        child: scene == null
            ? child
            : CustomPaint(painter: scene, child: child),
      ),
    ),
  );

  Widget _buildCollected(BuildContext context, {required bool isToday}) {
    final item = door.resolveItem(wardrobe);
    final colors = stageCalendarRarityColors(door, wardrobe);
    final primaryRarity = colors.first;
    final shiny = item != null && (wardrobe?.isShiny(item) ?? false);
    final figureName = item?.name ?? door.itemName ?? door.displayName ?? '';
    final statusText = _statusText();
    final statusColor = isToday
        ? StageCalendarPalette.goldSoft
        : StageCalendarPalette.collectedGreenLight;

    return _surface(
      ground: StageGround(
        color: Color.alphaBlend(
          (isToday ? StageCalendarPalette.gold : primaryRarity).withValues(
            alpha: isToday ? .2 : .22,
          ),
          StageCalendarPalette.stageDark,
        ),
        border: isToday
            ? StageCalendarPalette.goldSoft
            : primaryRarity.withValues(alpha: .72),
        borderWidth: isToday ? 2.4 : 1.5,
        lip: colors,
      ),
      scene: isToday
          ? const _CurtainScene(drape: 11, valance: 10, spot: .22, foot: 4)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(6, isToday ? 22 : 20, 6, 2),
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
                        : StageCalendarPalette.stageDark,
                    foreground: isToday
                        ? StageCalendarPalette.stageDark
                        : StageCalendarPalette.goldSoft,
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
                        )
                      : Icon(
                          Icons.check_circle_rounded,
                          key: ValueKey('calendar-check-${door.day}'),
                          size: 20,
                          color: StageCalendarPalette.collectedGreenLight,
                        ),
                ),
                if (shiny)
                  const Positioned(
                    right: 6,
                    bottom: 2,
                    child: Icon(
                      Icons.auto_awesome,
                      size: 14,
                      color: StageCalendarPalette.goldSoft,
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(isToday ? 15 : 8, 2, 8, 9),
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
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                    ),
                  ),
                const SizedBox(height: 1.5),
                Text(
                  statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTodayEarnable(BuildContext context) {
    final statusText = _statusText();
    final missions = todayMissions;
    final missionBadge = missions != null && missions.total > 0
        ? '${missions.done}/${missions.total}'
        : null;

    return _surface(
      ground: const StageGround(
        color: Color(0xFF211714),
        border: StageCalendarPalette.goldSoft,
        borderWidth: 2.5,
      ),
      scene: const _CurtainScene(drape: 16, valance: 8, spot: .4),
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
                    ),
                  ),
                ),
              ],
            ),
            const Expanded(
              child: Center(
                child: StageMedallion(
                  size: 48,
                  color: Color(0xFF9F3310),
                  light: StageCalendarPalette.todayGlow,
                  rim: StageCalendarPalette.goldSoft,
                  rimWidth: 1.8,
                  glow: Color(0x66FFE7A3),
                  child: Icon(
                    Icons.flag_rounded,
                    size: 24,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            _TileStrip(
              icon: Icons.play_arrow_rounded,
              label: missionBadge ?? statusText,
              background: StageCalendarPalette.todayDeep,
              foreground: Colors.white,
              strong: true,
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
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMissed(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? const Color(0xFF1F2421) : const Color(0xFFECE9E1);
    final dashColor = dark ? const Color(0xFF647068) : const Color(0xFF8C867A);
    final ink = dark ? const Color(0xFFD5DCD6) : const Color(0xFF39413C);
    final subInk = dark ? const Color(0xFF9EA8A0) : const Color(0xFF5D645E);

    return _surface(
      ground: StageGround(color: bg, border: bg),
      scene: _DashedRRectPainter(
        color: dashColor,
        radius: 13,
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
                      ? const Color(0xFF2F3732)
                      : const Color(0xFFDAD4C7),
                  foreground: ink,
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
                child: Icon(
                  Icons.hourglass_empty_rounded,
                  size: 28,
                  color: dashColor,
                ),
              ),
            ),
            _TileStrip(
              icon: Icons.remove_circle_outline_rounded,
              label: _statusText(),
              background: dark
                  ? const Color(0xFF2B322E)
                  : const Color(0xFFDFDACE),
              foreground: ink,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFutureLocked(BuildContext context) => _surface(
    ground: StageGround(
      color: StageCalendarPalette.velvetDeep,
      border: StageCalendarPalette.goldRim.withValues(alpha: .58),
      borderWidth: 1.4,
    ),
    scene: const _ClosedTheaterDoorPainter(),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(9, 12, 9, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: Color(0xE621070B),
                borderRadius: _plaqueRadius,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 3,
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
          ),
          Expanded(
            child: Center(
              child: StageMedallion(
                size: 38,
                color: const Color(0xFF26090E),
                rim: StageCalendarPalette.gold.withValues(alpha: .75),
                rimWidth: 1.2,
                child: const Icon(
                  Icons.lock_rounded,
                  size: 18,
                  color: StageCalendarPalette.goldSoft,
                ),
              ),
            ),
          ),
          _TileStrip(
            icon: Icons.schedule_rounded,
            label: _statusText(),
            background: const Color(0xD91C060A),
            foreground: StageCalendarPalette.goldSoft,
          ),
        ],
      ),
    ),
  );
}

const _tileRadius = BorderRadius.all(Radius.circular(14));
const _plaqueRadius = BorderRadius.all(Radius.circular(7));

/// The state of a door in words, on a strip along its foot.
class _TileStrip extends StatelessWidget {
  const _TileStrip({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    this.strong = false,
  });

  final IconData icon;
  final String label;
  final Color background, foreground;
  final bool strong;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: background, borderRadius: _plaqueRadius),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 5,
        vertical: strong ? 4.5 : 3.5,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: strong ? 13 : 11, color: foreground),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foreground,
                fontSize: 11,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w700,
                height: 1.1,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Crisp numbered plaque used across door states.
class _DayNumberPlaque extends StatelessWidget {
  const _DayNumberPlaque({
    required this.day,
    required this.background,
    required this.foreground,
  });

  final int day;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: background, borderRadius: _plaqueRadius),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 24, minHeight: 22),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Text(
          '$day',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: foreground,
            fontSize: 13,
            fontWeight: FontWeight.w900,
            height: 1.15,
          ),
        ),
      ),
    ),
  );
}

/// Prominent TODAY indicator chip pairing icon + uppercase server label.
class _TodayCrownChip extends StatelessWidget {
  const _TodayCrownChip({
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
  });

  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: background, borderRadius: _plaqueRadius),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: foreground),
          const SizedBox(width: 2.5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foreground,
                fontSize: 10.5,
                fontWeight: FontWeight.w900,
                letterSpacing: .2,
                height: 1.05,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Parted velvet curtains around a warm spotlight: TODAY's stage.
class _CurtainScene extends CustomPainter {
  const _CurtainScene({
    required this.drape,
    required this.valance,
    required this.spot,
    this.radius = 14,
    this.foot = 0,
  });

  final double drape, valance, radius;

  /// Height of the ground's lip, which stays free.
  final double foot;
  static const inset = 2.0;

  /// Strength of the light in the middle.
  final double spot;

  @override
  void paint(Canvas canvas, Size size) {
    final mesh = StageMesh();
    const warm = StageCalendarPalette.goldSoft;
    const ember = StageCalendarPalette.todayGlow;
    // From above onto the middle of the stage, gone before the edges.
    mesh.field(
      Rect.fromLTRB(inset, valance, size.width - inset, size.height - radius),
      10,
      8,
      (x, y) {
        final d = sqrt(pow((x - .5) * 2, 2) + pow((y - .3) / .7, 2));
        final light = max(0.0, 1 - d);
        return Color.lerp(
          ember,
          warm,
          light,
        )!.withValues(alpha: spot * light * (1.6 - .6 * light));
      },
    );
    paintStageCurtain(
      mesh,
      Size(size.width, size.height - foot),
      radius: radius,
      inset: inset,
      drape: min(size.width * .12, drape),
      valance: valance,
    );
    mesh.draw(canvas);
  }

  @override
  bool shouldRepaint(_CurtainScene old) =>
      old.drape != drape ||
      old.valance != valance ||
      old.spot != spot ||
      old.radius != radius ||
      old.foot != foot;
}

/// Closed velvet double theater doors with pleats and brass trim.
class _ClosedTheaterDoorPainter extends CustomPainter {
  const _ClosedTheaterDoorPainter({this.radius = 14});

  /// The corners of the ground: the doors keep clear of them.
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final panel = (Offset.zero & size).deflate(radius * .3 + 1);
    if (panel.width <= 0 || panel.height <= 0) return;
    // Two fields per fold, and a whole number of folds per wing.
    final folds = max(2, (panel.width / 32).round()) * 2;
    const deep = StageCalendarPalette.velvetDeep;
    const mid = StageCalendarPalette.velvetMid;
    const gold = StageCalendarPalette.gold;
    var column = 0;
    final mesh = StageMesh()
      ..field(panel, folds * 2, 4, (x, y) {
        final fold = column++ % (folds * 2 + 1);
        // Lit in the upper middle, darker towards the floor.
        final shade = .1 + .4 * (y - .35).abs();
        return Color.lerp(
          fold.isOdd ? mid : deep,
          const Color(0xFF160407),
          shade,
        )!;
      })
      ..line([panel.topCenter, panel.bottomCenter], 2, const Color(0x80120306))
      ..line(
        [
          panel.topLeft,
          panel.topRight,
          panel.bottomRight,
          panel.bottomLeft,
          panel.topLeft,
        ],
        1,
        gold.withValues(alpha: .36),
      )
      ..rect(
        Rect.fromLTWH(panel.left, panel.top, panel.width, 3),
        gold.withValues(alpha: .72),
      );
    mesh.draw(canvas);
  }

  @override
  bool shouldRepaint(_ClosedTheaterDoorPainter old) => old.radius != radius;
}

/// Paints a crisp dashed rounded rectangle border (non-color-only indicator for
/// missed/empty past slots), all dashes in one drawing.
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
    final rect = (Offset.zero & size).deflate(strokeWidth);
    if (rect.width <= 2 * radius || rect.height <= 2 * radius) return;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    final mesh = StageMesh();
    for (final metric in path.computeMetrics()) {
      // Whole dashes only: the last gap is as wide as the others.
      final count = (metric.length / 10.5).round();
      final step = metric.length / count;
      for (var i = 0; i < count; i++) {
        mesh.line(
          [
            for (var k = 0; k < 4; k++)
              metric.getTangentForOffset(i * step + k * 2)!.position,
          ],
          strokeWidth,
          color,
        );
      }
    }
    mesh.draw(canvas);
  }

  @override
  bool shouldRepaint(_DashedRRectPainter old) =>
      old.color != color ||
      old.radius != radius ||
      old.strokeWidth != strokeWidth;
}

/// Public painter for a miniature closed velvet theater door (reused in detail
/// sheets and entry cards). [radius] is that of the frame around it.
class StageClosedDoorBackdrop extends StatelessWidget {
  const StageClosedDoorBackdrop({
    super.key,
    required this.child,
    this.radius = 14,
  });

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _ClosedTheaterDoorPainter(radius: radius),
    child: child,
  );
}

/// Public painter for a spotlight parted-curtain stage backdrop (reused in
/// detail sheets and entry cards). [radius] is that of the frame around it.
class StageSpotlightBackdrop extends StatelessWidget {
  const StageSpotlightBackdrop({
    super.key,
    required this.child,
    this.radius = 14,
  });

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _CurtainScene(
      drape: radius * 1.2,
      valance: 8,
      spot: .4,
      radius: radius,
    ),
    child: child,
  );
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
