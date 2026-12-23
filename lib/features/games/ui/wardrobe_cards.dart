import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../data/wardrobe_api.dart';
import '../domain/stage_runner.dart';
import 'stage_runner_art.dart';
import 'stage_runner_look.dart';
import 'wardrobe/card_light.dart';

export 'wardrobe/card_light.dart' show holoColors;

/// Dark card ground, like the stage.
const wardrobeInk = Color(0xFF151A17);

final _shineRate = NumberFormat('0.##', 'de');

String shineRateText(double share) => _shineRate.format(share * 100);

/// Both the full figure page and the smaller detail sheet for other skins.
String? skinRunHint(Wardrobe w, WardrobeItem item) {
  if (w.catalog.dupes.shinyPerRun <= 0 ||
      !w.owns(item) ||
      item.isDefault ||
      item.unique ||
      item.reward) {
    return null;
  }
  final runs = w.skinRuns[item.id] ?? 0;
  final played = runs == 1 ? '1 Lauf' : '$runs Läufe';
  if (w.isShiny(item)) return '$played mit diesem Skin angerechnet';
  final chance = shineRateText(w.shineChanceFor(item));
  return '$played mit diesem Skin angerechnet. Bei einem Duplikat aus der Zufallskiste beträgt die Glanzchance $chance %.';
}

String uniqueUnlockText(UniqueFigureProgress? progress, WardrobeItem item) {
  if (progress != null && progress.itemSet) {
    return progress.have < progress.total
        ? 'Über die Tagesmissionen freigeschaltet.'
        : 'Freigeschaltet: alle ${progress.itemNoun!.many} gesammelt.';
  }
  if (progress?.allTechnicians == true) {
    return 'Freigeschaltet: alle Techniker gesammelt.';
  }
  return 'Freigeschaltet: alle Rollen aus ${progress?.play ?? item.role?.play ?? 'dem Stück'} gesammelt.';
}

final _legibleCache = <(int, int, int), Color>{};

/// Memoized [StageTheme.legible]: contrast search loops up to 100 HSL steps,
/// which adds up across grids of cards and status chips on Web JS/WASM.
Color legibleColor(Color foreground, Color background, {double minimum = 4.5}) {
  final key = (
    foreground.toARGB32(),
    background.toARGB32(),
    (minimum * 100).round(),
  );
  final cached = _legibleCache[key];
  if (cached != null) return cached;
  if (_legibleCache.length >= 256) _legibleCache.clear();
  return _legibleCache[key] = StageTheme.legible(
    foreground,
    background,
    minimum: minimum,
  );
}

final _tintCache = <(double, double, double), ColorFilter?>{};

ColorFilter? _cachedTintFilter(WardrobeTint? tint) {
  if (tint == null) return null;
  if (tint.hue == 0 && tint.saturation == 1 && tint.brightness == 1) {
    return null;
  }
  final key = (tint.hue, tint.saturation, tint.brightness);
  if (_tintCache.containsKey(key)) return _tintCache[key];
  if (_tintCache.length >= 128) _tintCache.clear();
  return _tintCache[key] = tintFilter(tint);
}

/// The rarity colours of [item], rarest first; a hybrid has several.
List<Color> rarityColors(WardrobeCatalog catalog, WardrobeItem item) {
  final colors = [for (final r in catalog.raritiesOf(item)) r.color];
  return colors.isEmpty ? [catalog.rarityOf(item).color] : colors;
}

/// A bar in the rarity colours; a hybrid's colours side by side with a short
/// blend in between.
Gradient rarityGradient(List<Color> colors) {
  if (colors.length == 1) {
    return LinearGradient(colors: [colors.first, colors.first]);
  }
  final stops = <double>[], all = <Color>[];
  for (final (i, c) in colors.indexed) {
    final from = i / colors.length, to = (i + 1) / colors.length;
    all
      ..add(c)
      ..add(c);
    stops
      ..add(i == 0 ? 0 : from + .04)
      ..add(i == colors.length - 1 ? 1 : to - .04);
  }
  return LinearGradient(colors: all, stops: stops);
}

IconData departmentIcon(String? icon) => switch (icon) {
  'light' => Icons.lightbulb_outline,
  'sound' => Icons.graphic_eq,
  'stage' => Icons.handyman_outlined,
  'video' => Icons.videocam_outlined,
  'costume' => Icons.checkroom_outlined,
  'photo' => Icons.photo_camera_outlined,
  'web' => Icons.language,
  'makeup' => Icons.face_retouching_natural,
  'props' => Icons.category_outlined,
  'direction' => Icons.movie_creation_outlined,
  _ => Icons.build_outlined,
};

IconData kindIcon(WardrobeKind kind) => switch (kind) {
  WardrobeKind.character => Icons.person_outline,
  WardrobeKind.backdrop => Icons.landscape_outlined,
  WardrobeKind.obstacles => Icons.inventory_2_outlined,
  WardrobeKind.fx => Icons.auto_awesome_outlined,
};

/// Items not found yet: a silhouette a little lighter than the card, so the
/// missing ones stay recognisable as such.
final _silhouette = ColorFilter.mode(const Color(0xFF4A544D), BlendMode.srcIn);

/// Whether [item] brings pictures of its own (portrait, atlas or backdrop);
/// stand-ins and the default outfit show the game's art.
bool hasOwnPictures(WardrobeItem item) =>
    item.portrait != null ||
    (item.image != null && item.kind != WardrobeKind.fx);

final _placeholder = Paint()..color = const Color(0x14FFFFFF);
final _emptyFxPaint = Paint()
  ..color = const Color(0x66FFFFFF)
  ..strokeWidth = 3
  ..strokeCap = StrokeCap.round;
final _fallbackCirclePaint = Paint()..color = const Color(0xFF39413B);

/// Draws the picture of [item] into [rect]: its [portrait] if loaded, else
/// the cheer pose (or crate and lamp) of its [own] atlas, else the default
/// art in the item's tint (stand-ins). Both default to what
/// [WardrobePictures] has; a given [own] is what the card chose to show,
/// a cached portrait does not replace it. An item with pictures of its own
/// that are not there (yet, or dropped from the cache) gets a neutral
/// placeholder, never the default figure. [hidden] shows only a silhouette,
/// for items not found yet.
void paintItemArt(
  Canvas canvas,
  Rect rect,
  WardrobeItem item,
  RunnerArt? base, {
  bool hidden = false,
  bool antique = false,
  ui.Image? portrait,
  ui.Image? own,
  double opacity = 1,
  bool lowQuality = false,
}) {
  final alpha = opacity.clamp(0.0, 1.0);
  final paint = Paint()
    // Small pictures end transparent: smoothed edges would only make another
    // kind of drawing of every place that is not on a whole pixel.
    ..isAntiAlias = !lowQuality
    ..filterQuality = (lowQuality || kIsWeb)
        ? FilterQuality.low
        : FilterQuality.medium
    ..colorFilter = hidden
        ? _silhouette
        : antique
        ? antiqueFilter
        : _cachedTintFilter(item.tint);
  if (alpha < 1) {
    paint.color = Color.fromRGBO(0, 0, 0, alpha);
  }
  void fit(ui.Image image, Rect src, Rect into, {bool cover = false}) {
    if (cover) {
      // The part of the picture that fills the place, instead of a clip.
      final scale = max(into.width / src.width, into.height / src.height);
      canvas.drawImageRect(
        image,
        Rect.fromCenter(
          center: src.center,
          width: into.width / scale,
          height: into.height / scale,
        ),
        into,
        paint,
      );
      return;
    }
    final scale = min(into.width / src.width, into.height / src.height);
    final dst = Rect.fromCenter(
      center: into.center,
      width: src.width * scale,
      height: src.height * scale,
    );
    canvas.drawImageRect(image, src, dst, paint);
  }

  final preview =
      portrait ??
      (own != null
          ? null
          : WardrobePictures.cached(item.portrait) ??
                WardrobePictures.cached(item.thumb));
  if (preview != null) {
    fit(
      preview,
      Rect.fromLTWH(0, 0, preview.width.toDouble(), preview.height.toDouble()),
      rect,
      cover: item.kind == WardrobeKind.backdrop,
    );
    return;
  }
  final mine = item.kind == WardrobeKind.fx
      ? null
      : own ?? WardrobePictures.cached(item.image);
  if (mine == null && hasOwnPictures(item)) {
    final r = rect.deflate(rect.shortestSide * .1);
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, Radius.circular(r.shortestSide * .12)),
      _placeholder,
    );
    return;
  }
  final atlas =
      mine != null &&
          base != null &&
          mine.width == base.atlas.width &&
          mine.height == base.atlas.height
      ? mine
      : base?.atlas;
  switch (item.kind) {
    case WardrobeKind.character when atlas != null:
      fit(
        atlas,
        RunnerSprite.cheer.rect,
        rect.deflate(rect.shortestSide * .06),
      );
    case WardrobeKind.backdrop when base != null:
      final image = mine ?? base.backdrop;
      fit(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        rect,
        cover: true,
      );
    case WardrobeKind.obstacles when atlas != null:
      final r = rect.deflate(rect.shortestSide * .08);
      fit(
        atlas,
        RunnerSprite.lamp.rect,
        Rect.fromLTWH(
          r.left + r.width * .5,
          r.top,
          r.width * .5,
          r.height * .55,
        ),
      );
      fit(
        atlas,
        RunnerSprite.crate.rect,
        Rect.fromLTWH(
          r.left,
          r.top + r.height * .4,
          r.width * .6,
          r.height * .6,
        ),
      );
    case WardrobeKind.fx:
      final colors = hidden
          ? const [Color(0xFF39413B)]
          : item.effect?.colors ?? const <Color>[];
      if (colors.isEmpty) {
        // "Ohne Effekt": a plain dash.
        canvas.drawLine(
          rect.center - Offset(rect.width * .18, 0),
          rect.center + Offset(rect.width * .18, 0),
          _emptyFxPaint,
        );
        return;
      }
      // A trail across the card, thinning out to the left.
      final random = Random(item.id.hashCode);
      final dotPaint = Paint();
      for (var i = 0; i < 26; i++) {
        final u = i / 25;
        final p = Offset(
          rect.left + rect.width * (.12 + .76 * u),
          rect.center.dy +
              sin(u * pi * 1.4) * rect.height * .18 +
              (random.nextDouble() - .5) * rect.height * .16,
        );
        final c = colors[i % colors.length];
        dotPaint.color = alpha < 1 ? c.withValues(alpha: c.a * alpha) : c;
        canvas.drawCircle(
          p,
          rect.shortestSide * (.015 + .05 * u * random.nextDouble()),
          dotPaint,
        );
      }
    default:
      canvas.drawCircle(
        rect.center,
        rect.shortestSide * .25,
        _fallbackCirclePaint,
      );
  }
}

/// A large card of a stage shows the picture itself: its portrait is only as
/// large as a small card.
bool _largeShowsImage(WardrobeItem item) =>
    item.kind == WardrobeKind.backdrop && item.image != null;

/// Loads what a large card of [item] shows.
Future<ui.Image?> loadLargeArt(AppController controller, WardrobeItem item) =>
    _largeShowsImage(item)
    ? WardrobePictures.load(controller, item.image)
    : WardrobePictures.loadPortrait(controller, item.portrait);

/// The picture of an item, loading its preview on demand.
class WardrobeItemArt extends StatefulWidget {
  const WardrobeItemArt({
    super.key,
    required this.item,
    required this.controller,
    this.art,
    this.hidden = false,
    this.antique = false,
    this.small = false,
    this.opacity = 1,
  });
  final WardrobeItem item;
  final AppController controller;
  final RunnerArt? art;
  final bool hidden, antique;

  /// A small card (up to about 130 pt, as in the grid): the thumbnail is
  /// enough, if there is one. So is it for a silhouette.
  final bool small;

  /// Direct alpha applied to the draw [Paint], avoiding [Opacity] saveLayers.
  final double opacity;

  @override
  State<WardrobeItemArt> createState() => _WardrobeItemArtState();
}

class _WardrobeItemArtState extends State<WardrobeItemArt> {
  // The pictures this card shows, held here: the shared cache may drop
  // them meanwhile without the card falling back to the default figure.
  ui.Image? _portrait, _own;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(WardrobeItemArt old) {
    super.didUpdateWidget(old);
    // Another role of the same figure keeps its id ([WardrobeItem.inRole])
    // but brings its own pictures: without them the card would show the
    // default art (Engel Logge) instead of the chosen role.
    if (old.item.id != widget.item.id ||
        old.item.portrait != widget.item.portrait ||
        old.item.thumb != widget.item.thumb ||
        old.item.image != widget.item.image) {
      _portrait = _own = null;
      _load();
    } else if (_portrait == null && _own == null && !_loading) {
      // Not there yet (offline before): try again.
      _load();
    }
  }

  /// The thumbnail on a small card, else the portrait; without one (or
  /// offline) the item's own atlas or backdrop, which the fallback picture
  /// is cut from. Dropped from the cache, they are fetched again.
  Future<void> _load() async {
    final item = widget.item;
    if (!hasOwnPictures(item)) return;
    final preview = widget.small || widget.hidden
        ? item.thumb ?? item.portrait
        : _largeShowsImage(item)
        ? null
        : item.portrait;
    _portrait = WardrobePictures.cached(preview);
    if (_portrait != null) return;
    _loading = true;
    try {
      bool shown() => mounted;
      final portrait = preview == item.thumb
          ? await WardrobePictures.load(
              widget.controller,
              preview,
              shown: shown,
            )
          : await WardrobePictures.loadPortrait(
              widget.controller,
              preview,
              shown: shown,
            );
      ui.Image? own;
      if (portrait == null &&
          item.image != null &&
          item.kind != WardrobeKind.fx) {
        own = await WardrobePictures.load(
          widget.controller,
          item.image,
          shown: shown,
        );
      }
      // Only for the item still shown: a late picture of the one before
      // must not land on this card.
      if (!mounted ||
          item.portrait != widget.item.portrait ||
          item.thumb != widget.item.thumb ||
          item.image != widget.item.image) {
        return;
      }
      setState(() {
        _portrait = portrait;
        _own = own;
      });
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.infinite,
    painter: _ArtPainter(
      widget.item,
      widget.art,
      widget.hidden,
      widget.antique,
      _portrait,
      _own,
      widget.opacity,
      widget.small && kIsWeb,
    ),
  );
}

class _ArtPainter extends CustomPainter {
  _ArtPainter(
    this.item,
    this.art,
    this.hidden,
    this.antique,
    this.portrait,
    this.own,
    this.opacity,
    this.lowQuality,
  );
  final WardrobeItem item;
  final RunnerArt? art;
  final bool hidden, antique, lowQuality;
  final ui.Image? portrait, own;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) => paintItemArt(
    canvas,
    Offset.zero & size,
    item,
    art,
    hidden: hidden,
    antique: antique,
    portrait: portrait,
    own: own,
    opacity: opacity,
    lowQuality: lowQuality,
  );

  @override
  bool shouldRepaint(_ArtPainter old) =>
      old.item != item ||
      old.art != art ||
      old.hidden != hidden ||
      old.antique != antique ||
      old.portrait != portrait ||
      old.own != own ||
      old.opacity != opacity ||
      old.lowQuality != lowQuality;
}

/// A card of the wardrobe: picture, name, the role ("als Lucy · Creepshow
/// 2026"), the label and the rarity bar below. Items not found yet show as a
/// silhouette with "?" in their rarity colour.
class WardrobeCard extends StatelessWidget {
  const WardrobeCard({
    super.key,
    required this.item,
    required this.wardrobe,
    required this.controller,
    this.art,
    this.worn = false,
    this.onTap,
    this.onQuickEquip,
    this.isNew = false,
    this.showPrice = false,
    this.animateShine = false,
    this.replay = 0,
    this.role,
    this.showRole = true,
    this.small = false,
  });
  final WardrobeItem item;
  final Wardrobe wardrobe;
  final AppController controller;
  final RunnerArt? art;
  final bool worn;
  final VoidCallback? onTap;

  /// Direct 1-tap / long-press equip for an owned, currently unworn item.
  final VoidCallback? onQuickEquip;

  /// Marks an item newly acquired during the current session.
  final bool isNew;

  /// Shows a compact Gage price badge on missing buyable items.
  final bool showPrice;

  /// Lets the light of a shiny or unique card pass over it twice (in the
  /// reveal and the details); in the grid it stands still.
  final bool animateShine;

  /// Another number lets the light pass once more.
  final int replay;

  /// Shows the card in this role (e.g. the one just won) instead of the
  /// worn one.
  final WardrobeVariant? role;

  /// The role line; off where it stands next to the card.
  final bool showRole;

  /// A small card: see [WardrobeItemArt.small].
  final bool small;

  @override
  Widget build(BuildContext context) {
    final catalog = wardrobe.catalog;
    final rarity = catalog.rarityOf(item);
    final colors = rarityColors(catalog, item);
    final owned = wardrobe.owns(item);
    final shiny = owned && wardrobe.isShiny(item);
    // The worn role's pictures, if one is chosen.
    final variant = role ?? wardrobe.variantOf(item);
    final look = owned ? item.inRole(variant) : item;
    final playing = !owned
        ? null
        : variant != null
        ? variant.role
        : item.role;
    final uniqueProgress = item.unique
        ? uniqueProgressOf(wardrobe, item)
        : null;
    final hint =
        wardrobe.lockHint(item) ??
        rewardHint(wardrobe, item) ??
        (item.unique && !owned
            ? (uniqueProgress != null && !uniqueProgress.unlocked
                  ? uniqueProgress.line
                  : 'Unique-Figur')
            : null);
    final label = catalog.labelOf(item);
    final department = item.departments.isEmpty
        ? null
        : catalog.department(item.departments.first);
    final antique = rarity.antique;
    // Unique figures shimmer like a hologram, unlocked or not.
    final holo = item.unique || rarity.holo;
    // A reward the wardrobe shows is no secret any more: only those of
    // reached milestones come (until then they are a surprise). A unique
    // figure not unlocked is "???".
    final name = owned || item.reward
        ? item.name
        : item.unique
        ? '???'
        : '?';
    final roleLine = playing == null
        ? null
        : item.unique
        ? uniqueRoleLine(playing, uniqueProgress)
        : playing.line;
    // A missing figure keeps its secret, but says where it belongs: the
    // play filter shows as much.
    final whereFrom = owned || item.unique || hint != null
        ? null
        : switch (item.role) {
            final r? when r.isFunction => 'Technik',
            final r? => r.production,
            null => null,
          };
    final gift = owned && wardrobe.isGift(item);
    final buyPrice = !owned && hint == null && showPrice
        ? wardrobe.buyCost(item)
        : null;
    final affordable = buyPrice != null && wardrobe.gage >= buyPrice;
    final quickEquip = owned && !worn ? onQuickEquip : null;
    final ink = antique
        ? const Color(0xFF2A2117)
        : holo
        ? holoInk
        : wardrobeInk;
    return Semantics(
      button: onTap != null,
      selected: worn,
      label: owned
          ? '${item.name}${roleLine == null ? '' : ' $roleLine'}, ${rarity.name}${shiny ? ', Glanz' : ''}${gift ? ', Geschenk' : ''}${worn ? ', angelegt' : ''}'
          : item.unique
          ? 'Unique-Figur, noch verborgen${hint == null ? '' : ', $hint'}'
          : 'Noch nicht gefunden, ${rarity.name}${whereFrom == null ? '' : ', $whereFrom'}',
      child: CustomPaint(
        painter: CardGround(
          sheet: ink,
          bar: holo ? holoColors : colors,
          border: worn
              ? const Color(0xFFFFE7A3)
              : Color.alphaBlend(
                  shiny
                      ? const Color(0xCCFFE7A3)
                      : holo
                      ? const Color(0xCCE6DAFF)
                      : colors.first.withValues(alpha: .35),
                  ink,
                ),
          borderWidth: worn ? 2.5 : (shiny || holo ? 1.5 : 1),
          framed: worn || shiny || holo,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: _cardRadius,
            // No ripple: it would be cut to the shape, a shader of its own.
            splashFactory: NoSplash.splashFactory,
            onTap: onTap,
            onLongPress: quickEquip,
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: CustomPaint(
                      painter: CardGlow(colors.first, owned: owned),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(6),
                            child: WardrobeItemArt(
                              item: look,
                              controller: controller,
                              art: art,
                              hidden: !owned && !item.reward,
                              antique: antique,
                              small: small,
                            ),
                          ),
                          if (shiny)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: ShineOverlay(
                                  animate: animateShine,
                                  replay: replay,
                                  rounded: true,
                                ),
                              ),
                            ),
                          if (holo)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: HoloOverlay(
                                  key: const ValueKey('holo-overlay'),
                                  animate: animateShine,
                                  replay: replay,
                                  strength: owned ? 1 : .55,
                                  rounded: true,
                                ),
                              ),
                            ),
                          if (!owned && (hint == null || item.unique))
                            Center(
                              child: Text(
                                item.unique ? '???' : '?',
                                style: TextStyle(
                                  color: item.unique
                                      ? const Color(0xFFF1EAFF)
                                      : colors.first,
                                  fontSize: 30,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          if (hint != null && !item.unique)
                            Center(
                              child: Icon(
                                item.reward
                                    ? Icons.groups_outlined
                                    : Icons.lock_outline,
                                color: const Color(0xFFD8C3A0),
                              ),
                            ),
                          if (shiny)
                            const Positioned(
                              right: 6,
                              bottom: 4,
                              child: Icon(
                                Icons.auto_awesome,
                                size: 16,
                                color: Color(0xFFFFE7A3),
                              ),
                            ),
                          if (department != null)
                            Positioned(
                              left: 6,
                              top: 6,
                              child: Icon(
                                departmentIcon(department.icon),
                                size: 16,
                                color: Colors.white70,
                              ),
                            ),
                          if (worn)
                            const Positioned(
                              right: 6,
                              top: 6,
                              child: Icon(
                                Icons.check_circle,
                                size: 18,
                                color: Color(0xFFFFE7A3),
                              ),
                            )
                          else if (quickEquip != null)
                            Positioned(
                              right: 0,
                              top: 0,
                              child: _QuickEquip(
                                key: ValueKey('card-equip-${item.id}'),
                                onTap: quickEquip,
                              ),
                            ),
                          if (isNew && owned)
                            Positioned(
                              left: 6,
                              top: department != null ? 24 : 6,
                              child: _CardBadge(
                                'NEU',
                                key: ValueKey('card-new-${item.id}'),
                                color: StageTheme.orangeDeep,
                              ),
                            ),
                          if (buyPrice != null)
                            Positioned(
                              right: 5,
                              bottom: 4,
                              child: _CardBadge(
                                '$buyPrice G',
                                key: ValueKey('card-price-${item.id}'),
                                color: affordable
                                    ? StageTheme.orangeDeep
                                    : const Color(0xB3000000),
                                icon: affordable
                                    ? Icons.shopping_bag_outlined
                                    : null,
                              ),
                            ),
                          if (gift)
                            const Positioned(
                              left: 6,
                              bottom: 4,
                              child: Icon(
                                Icons.card_giftcard,
                                key: ValueKey('card-gift'),
                                size: 16,
                                color: Color(0xFFFFE7A3),
                              ),
                            ),
                          if (item.placeholder && owned)
                            const Positioned(
                              right: 6,
                              bottom: 4,
                              child: Text(
                                'Platzhalter',
                                style: TextStyle(
                                  color: Colors.white38,
                                  fontSize: 9,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        if (showRole && roleLine != null)
                          Text(
                            roleLine,
                            key: const ValueKey('card-role'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 10.5,
                            ),
                          )
                        else if (showRole && whereFrom != null)
                          Text(
                            whereFrom,
                            key: const ValueKey('card-where'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 10.5,
                            ),
                          ),
                        Text(
                          hint ?? (owned ? label ?? rarity.name : rarity.name),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // The rarity bar: the lip of the ground below the sheet.
                  const SizedBox(height: CardGround.barHeight),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _cardRadius = BorderRadius.all(Radius.circular(12));

/// Puts an owned item on without opening it: a hanger in the corner, with
/// room for a finger around it.
class _QuickEquip extends StatelessWidget {
  const _QuickEquip({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final button = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: const SizedBox.square(
        dimension: 40,
        child: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: EdgeInsets.only(right: 4, top: 4),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Color(0xAA000000),
                borderRadius: BorderRadius.all(Radius.circular(8)),
              ),
              child: Padding(
                padding: EdgeInsets.all(5),
                child: Icon(Icons.checkroom, size: 15, color: Colors.white),
              ),
            ),
          ),
        ),
      ),
    );
    // Only a mouse can ask what it is for.
    return switch (Theme.of(context).platform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.fuchsia => button,
      _ => Tooltip(message: 'Direkt anlegen', child: button),
    };
  }
}

/// A small word on a card: „NEU“ or a price.
class _CardBadge extends StatelessWidget {
  const _CardBadge(this.text, {super.key, required this.color, this.icon});
  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: const BorderRadius.all(Radius.circular(6)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          if (icon != null) Icon(icon, size: 10, color: Colors.white),
          Text(
            text,
            textScaler: TextScaler.noScaling,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    ),
  );
}

/// What a reward not owned yet waits for: its milestone, or its picture
/// once the milestone is reached; null for other items.
String? rewardHint(Wardrobe wardrobe, WardrobeItem item) {
  if (!item.reward || wardrobe.owns(item)) return null;
  final m = wardrobe.ensemble?.rewardOf(item);
  if (m == null) return 'Ensemble-Belohnung';
  return m.reached
      ? 'Belohnung wird vorbereitet'
      : 'Ensemble-Ziel ${kmText(m.meters)}';
}

/// The way to the unique figure [item]: by its id once unlocked, by its play
/// for the hidden stand-in; null for other items.
UniqueFigureProgress? uniqueProgressOf(Wardrobe wardrobe, WardrobeItem item) {
  if (!item.unique) return null;
  final plays = wardrobe.uniqueFigures?.plays ?? const [];
  return plays.where((p) => p.itemId == item.id).firstOrNull ??
      plays
          .where(
            (p) => !p.unlocked && item.id == 'unique-hidden:${p.production}',
          )
          .firstOrNull ??
      plays.where((p) => !p.unlocked && p.play == item.role?.play).firstOrNull;
}

/// What a unique figure not unlocked yet waits for: "9/14 Rollen aus
/// Creepshow", "23/52 Rollen aus Creepshow und Nexus"; null for other items
/// and unlocked ones.
String? uniqueHint(Wardrobe wardrobe, WardrobeItem item) {
  if (!item.unique || wardrobe.owns(item)) return null;
  final p = uniqueProgressOf(wardrobe, item);
  return p != null && !p.unlocked ? p.line : 'Unique-Figur';
}

/// The line under a unique figure's name: "Unique · Creepshow 2026" (the
/// role is the character itself, so not "als Captain Kuschel"); across
/// plays ([progress]) "Unique · Creepshow und Nexus".
String uniqueRoleLine(WardrobeRole role, [UniqueFigureProgress? progress]) =>
    progress?.itemSet == true
    ? 'Unique · ${progress!.production}'
    : progress?.allTechnicians == true
    ? 'Unique · Technik'
    : progress != null && progress.several
    ? 'Unique · ${progress.play}'
    : ['Unique', ?role.production].join(' · ');

/// A stand-in card for the unique figure of [p] while it is a secret: no
/// id, name or picture of its own (the server sends none), only its play.
WardrobeItem uniqueStandIn(WardrobeCatalog catalog, UniqueFigureProgress p) =>
    WardrobeItem(
      id: 'unique-hidden:${p.production}',
      kind: WardrobeKind.character,
      name: '???',
      rarity: catalog.uniqueRarity?.id ?? 'unique',
      rarities: [catalog.uniqueRarity?.id ?? 'unique'],
      unique: true,
      role: WardrobeRole('???', play: p.play, year: p.year),
    );

/// The ground of a unique figure's card: deep violet, not the stage black.
const holoInk = Color(0xFF1A1630);

/// The rarity bar of a unique figure: the whole rainbow.
const holoGradient = LinearGradient(colors: holoColors);

/// Light that passes over a card or a stage, twice, and then rests: a
/// moving picture keeps the whole page painting.
abstract class _PassingLight extends StatefulWidget {
  const _PassingLight({
    super.key,
    required this.animate,
    required this.replay,
    required this.rounded,
  });
  final bool animate;

  /// Another number starts the passes again.
  final int replay;

  /// The two upper corners are those of a [WardrobeCard].
  final bool rounded;
}

abstract class _PassingLightState<T extends _PassingLight> extends State<T>
    with SingleTickerProviderStateMixin {
  static const _passes = 2;
  AnimationController? _run;
  Animation<double>? _phase;

  Duration get pass;

  /// Where the light rests, as a share of a pass.
  double get rest;
  CustomPainter painter(Animation<double>? phase);

  bool get _allowed =>
      widget.animate &&
      !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
  bool _wasAllowed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(T old) {
    super.didUpdateWidget(old);
    _sync(again: old.replay != widget.replay);
  }

  void _sync({bool again = false}) {
    final allowed = _allowed;
    if (allowed && (again || !_wasAllowed)) {
      final run = _run ??= AnimationController(
        vsync: this,
        duration: pass * _passes,
      );
      _phase ??= run.drive(
        Animatable.fromCallback((v) => (rest + v * _passes) % 1),
      );
      run.forward(from: 0);
    } else if (!allowed) {
      _run?.stop();
    }
    _wasAllowed = allowed;
  }

  @override
  void dispose() {
    _run?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final paint = CustomPaint(size: Size.infinite, painter: painter(_phase));
    // A layer of its own only where something moves; the cards of a grid
    // have the grid's.
    return _run == null ? paint : RepaintBoundary(child: paint);
  }
}

/// The largest side a baked light is stretched to; a larger surface draws it.
const _bakedLightSide = 260.0;

/// The shimmer of a unique figure's card: a rainbow foil across it with
/// fine diffraction lines and a light band; with [animate] the foil drifts
/// across it twice. [strength] dims it for a figure still hidden.
class HoloOverlay extends _PassingLight {
  const HoloOverlay({
    super.key,
    super.animate = false,
    super.replay = 0,
    super.rounded = false,
    this.strength = 1,
  });
  final double strength;

  @override
  State<HoloOverlay> createState() => _HoloOverlayState();
}

class _HoloOverlayState extends _PassingLightState<HoloOverlay> {
  @override
  Duration get pass => const Duration(milliseconds: 4200);
  @override
  double get rest => .3;
  @override
  CustomPainter painter(Animation<double>? phase) =>
      _HoloPainter(phase, widget.strength, widget.rounded);
}

/// The area of a light: a rectangle, or the picture of a card with its two
/// round corners.
RRect _lightShape(Rect rect, bool rounded) => rounded
    ? RRect.fromRectAndCorners(
        rect,
        topLeft: const Radius.circular(11),
        topRight: const Radius.circular(11),
      )
    : RRect.fromRectXY(rect, 0, 0);

class _HoloPainter extends CustomPainter {
  _HoloPainter(this.t, this.strength, this.rounded)
    : super(repaint: t ?? CardLight.ready);

  /// Null at rest: then the baked foil is enough.
  final Animation<double>? t;
  final double strength;
  final bool rounded;

  static final _diffractionCache = <Size, Path>{};
  static final _foilPaint = Paint()..blendMode = BlendMode.plus;
  static final _linesPaint = Paint()..strokeWidth = 1;
  static final _bandPaint = Paint()..blendMode = BlendMode.plus;

  static Path _diffractionLines(Size size) {
    final cached = _diffractionCache[size];
    if (cached != null) return cached;
    if (_diffractionCache.length >= 16) _diffractionCache.clear();
    final path = Path();
    final step = kIsWeb ? 8.0 : 6.0;
    for (var x = -size.height; x < size.width; x += step) {
      path
        ..moveTo(x, size.height)
        ..lineTo(x + size.height, 0);
    }
    return _diffractionCache[size] = path;
  }

  double? _cachedAlpha;
  List<Color>? _foilColors;
  List<Color>? _bandColors;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size, u = t?.value ?? .3;
    if (t == null && size.longestSide <= _bakedLightSide) {
      CardLight.foil(canvas, rect, strength, rounded: rounded);
      return;
    }
    final shape = _lightShape(rect, rounded);
    final alpha = (.22 * strength).clamp(0.0, 1.0);
    if (_cachedAlpha != alpha) {
      _cachedAlpha = alpha;
      _foilColors = [for (final c in holoColors) c.withValues(alpha: alpha)];
      _bandColors = [
        const Color(0x00FFFFFF),
        Colors.white.withValues(alpha: .28 * strength),
        const Color(0x00FFFFFF),
      ];
    }
    // The rainbow foil, drifting diagonally.
    _foilPaint.shader = LinearGradient(
      begin: Alignment(-1 + u * 2, -1),
      end: Alignment(1 + u * 2, 1),
      colors: _foilColors!,
      tileMode: TileMode.mirror,
    ).createShader(rect);
    canvas.drawRRect(shape, _foilPaint);
    // Fine diffraction lines batched into a single cached path (1 draw call).
    _linesPaint
      ..color = Colors.white.withValues(alpha: .05 * strength)
      ..style = PaintingStyle.stroke;
    canvas.drawPath(_diffractionLines(size), _linesPaint);
    // A light band crossing the other way.
    final at = 1.3 - u * 1.6;
    _bandPaint.shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: _bandColors!,
      stops: [(at - .15).clamp(0, 1), at.clamp(0, 1), (at + .15).clamp(0, 1)],
    ).createShader(rect);
    canvas.drawRRect(shape, _bandPaint);
  }

  @override
  bool shouldRepaint(_HoloPainter old) =>
      old.t != t || old.strength != strength || old.rounded != rounded;
}

final _km = NumberFormat('#,##0.#', 'de');

/// "1,2 km", "25 km".
String kmText(int meters) => '${_km.format(meters / 1000)} km';

/// The shine of a shiny card: a bright band across it and glints; with
/// [animate] the band sweeps over the card twice.
class ShineOverlay extends _PassingLight {
  const ShineOverlay({
    super.key,
    super.animate = false,
    super.replay = 0,
    super.rounded = false,
  });

  @override
  State<ShineOverlay> createState() => _ShineOverlayState();
}

class _ShineOverlayState extends _PassingLightState<ShineOverlay> {
  @override
  Duration get pass => const Duration(milliseconds: 2600);
  @override
  double get rest => .35;
  @override
  CustomPainter painter(Animation<double>? phase) =>
      _ShinePainter(phase, widget.rounded);
}

class _ShinePainter extends CustomPainter {
  _ShinePainter(this.t, this.rounded) : super(repaint: t ?? CardLight.ready);

  /// Null at rest: then the baked shine is enough.
  final Animation<double>? t;
  final bool rounded;

  static final _bandPaint = Paint()..blendMode = BlendMode.plus;
  static final _glintPaint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size, u = t?.value ?? .35;
    if (t == null && size.longestSide <= _bakedLightSide) {
      CardLight.shine(canvas, rect, rounded: rounded);
      return;
    }
    // The band runs from the lower left to the upper right corner.
    final at = -.4 + u * 1.8;
    _bandPaint.shader = LinearGradient(
      begin: Alignment.bottomLeft,
      end: Alignment.topRight,
      colors: const [
        Color(0x00FFFFFF),
        Color(0x40FFF4C2),
        Color(0x30B8F1FF),
        Color(0x00FFFFFF),
      ],
      stops: [
        (at - .18).clamp(0, 1),
        at.clamp(0, 1),
        (at + .08).clamp(0, 1),
        (at + .22).clamp(0, 1),
      ],
    ).createShader(rect);
    canvas.drawRRect(_lightShape(rect, rounded), _bandPaint);
    final shortest = size.shortestSide;
    final phase = u * 4 * pi;
    for (var i = 0; i < shineGlints.length; i++) {
      final (nx, ny) = shineGlints[i];
      final twinkle = (sin(phase + i * 1.3) + 1) / 2;
      _glintPaint.color = shineColor(i, .35 + .65 * twinkle);
      paintGlintAt(
        canvas,
        size.width * nx,
        size.height * ny,
        shortest * (.025 + .04 * twinkle),
        _glintPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_ShinePainter old) => old.t != t || old.rounded != rounded;
}

/// The picture of an obstacle in the worn obstacle set, e.g. for the
/// statistics; the velvet border is drawn.
class ObstacleIcon extends StatelessWidget {
  const ObstacleIcon(this.kind, {super.key, this.art});
  final ObstacleKind kind;
  final RunnerArt? art;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.infinite, painter: _ObstaclePainter(kind, art));
}

class _ObstaclePainter extends CustomPainter {
  _ObstaclePainter(this.kind, this.art);
  final ObstacleKind kind;
  final RunnerArt? art;

  static final _inkPaint = Paint()..color = wardrobeInk;
  static final _fringePaint = Paint()..color = const Color(0xFFD9A441);
  static final _borderPaint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(size.width * .2)),
      _inkPaint,
    );
    final inner = rect.deflate(size.width * .14);
    final a = art;
    final sprite = RunnerSprite.ofObstacle(
      kind,
      ownPile: a?.ownPile ?? false,
      ownTruss: a?.ownTruss ?? false,
      ownScenery: a?.ownScenery ?? false,
    );
    if (sprite == null || a == null) {
      // The velvet border with its gold fringe (or no pictures at all).
      final cloth = Rect.fromLTWH(
        inner.left + inner.width * .2,
        inner.top,
        inner.width * .6,
        inner.height * .8,
      );
      _borderPaint.color = a?.border ?? const Color(0xFF8E2420);
      canvas.drawRect(cloth, _borderPaint);
      canvas.drawRect(
        Rect.fromLTWH(cloth.left, cloth.bottom - 3, cloth.width, 3),
        _fringePaint,
      );
      return;
    }
    final scale = min(inner.width / sprite.width, inner.height / sprite.height);
    canvas.drawImageRect(
      a.imageOf(sprite),
      sprite.rect,
      Rect.fromCenter(
        center: inner.center,
        width: sprite.width * scale,
        height: sprite.height * scale,
      ),
      a.paintOf(sprite),
    );
  }

  @override
  bool shouldRepaint(_ObstaclePainter old) =>
      old.kind != kind || old.art != art;
}
