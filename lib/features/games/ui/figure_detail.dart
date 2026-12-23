import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../data/wardrobe_api.dart';
import 'runner/menu_parts.dart';
import 'stage_runner_art.dart';
import 'stage_runner_look.dart';
import 'wardrobe/card_light.dart';
import 'wardrobe/flat_box.dart';
import 'wardrobe_cards.dart';

/// Opens the page of the owned figure [item]; [onWear] wears it (the page
/// closes first, as the details did before). [onMissingTap] handles tapping
/// a missing role of the same person.
Future<void> openFigureDetail(
  BuildContext context, {
  required Wardrobe wardrobe,
  required WardrobeItem item,
  required AppController controller,
  RunnerArt? art,
  bool busy = false,
  bool dupes = false,
  ValueChanged<WardrobeItem>? onWear,
  ValueChanged<WardrobeItem>? onMissingTap,
}) => openPage<void>(
  context,
  FigureDetailPage(
    wardrobe: wardrobe,
    item: item,
    controller: controller,
    art: art,
    busy: busy,
    dupes: dupes,
    onWear: onWear,
    onMissingTap: onMissingTap,
  ),
);

/// One moment of the showcase loop: the pose, how high it hangs on the
/// wire (0 on the floor, 1 at the top) and its tilt.
@immutable
class ShowcasePose {
  const ShowcasePose(this.sprite, {this.lift = 0, this.angle = 0});
  final RunnerSprite sprite;
  final double lift, angle;
}

/// How long one loop of the showcase takes, in seconds.
const showcasePeriod = 6.4;

/// The showcase at [seconds]: a run on the floor in the game's strides,
/// up on the wire (fly), sinking back (dangle), a cheer, and again. The
/// poses and tilts are those of the game.
ShowcasePose showcasePose(double seconds) {
  final t = seconds % showcasePeriod;
  if (t < 2.4) return ShowcasePose(RunnerSprite.stride(t * .6));
  if (t < 3.4) {
    final u = t - 2.4;
    return ShowcasePose(
      RunnerSprite.fly,
      lift: Curves.easeOut.transform(u),
      angle: -.16 * (1 - u),
    );
  }
  if (t < 4.6) {
    final u = (t - 3.4) / 1.2;
    return ShowcasePose(
      RunnerSprite.dangle,
      lift: 1 - Curves.easeIn.transform(u),
      angle: .06 + .1 * u,
    );
  }
  return const ShowcasePose(RunnerSprite.cheer);
}

/// The game's art dressed in [look] alone: its atlas, tint and wire points,
/// and the shine of a [shiny] figure, as the game draws it. Null when the
/// figure has an atlas of its own that does not load (or does not fit):
/// then it shows its picture instead, never the default figure.
Future<RunnerArt?> dressFigure(
  RunnerArt base,
  WardrobeItem look,
  AppController controller, {
  bool shiny = false,
}) async {
  final image = await WardrobePictures.load(controller, look.image);
  final fits =
      image != null &&
      image.width == base.atlas.width &&
      image.height == base.atlas.height;
  if (look.image != null && !fits) return null;
  return base.dressed(
    runner: fits ? image : null,
    runnerFilter: tintFilter(look.tint),
    harness: {
      for (final sprite in RunnerSprite.values)
        if (look.harness[sprite.name] case (final x, final y))
          sprite: ui.Offset(x, y),
    },
    effect: shiny ? const RunnerEffectStyle('', [], shine: true) : null,
  );
}

/// A small stage with the figure of [art] on the flying wire, going through
/// its run, flight and cheer ([showcasePose]): [rounds] times, or on and on
/// without a number. Still (cheering) when [playing] is off from the start
/// or animations are turned off.
class FigureShowcase extends StatefulWidget {
  const FigureShowcase({
    super.key,
    required this.art,
    this.glow = const Color(0xFF5E98D9),
    this.playing = true,
    this.rounds,
    this.onRest,
  });
  final RunnerArt art;
  final Color glow;
  final bool playing;
  final int? rounds;

  /// All [rounds] are played; the figure rests in its cheer.
  final VoidCallback? onRest;

  @override
  State<FigureShowcase> createState() => _FigureShowcaseState();
}

class _FigureShowcaseState extends State<FigureShowcase>
    with SingleTickerProviderStateMixin {
  int get _rounds => widget.rounds ?? 1;
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (showcasePeriod * _rounds * 1000).round()),
    value: _cheer,
  );

  /// The place within a round.
  late final Animation<double> _phase = _loop.drive(
    Animatable.fromCallback((v) => v * _rounds % 1),
  );

  /// The end of the last round, which is a cheer: the pose the cards show.
  double get _cheer => (_rounds - .02) / _rounds;
  bool _started = false;
  final _rimCache = RunnerRimCache();
  final _stageCache = _ShowcaseStageCache();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(FigureShowcase old) {
    super.didUpdateWidget(old);
    _run();
  }

  void _run() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _loop.value = _cheer;
    } else if (!widget.playing) {
      _loop.stop();
    } else if (!_loop.isAnimating) {
      if (!_started || _loop.value >= _cheer) _loop.value = 0;
      _started = true;
      if (widget.rounds == null) {
        _loop.repeat();
      } else {
        _loop.animateTo(_cheer).then((_) {
          if (mounted) widget.onRest?.call();
        });
      }
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    _rimCache.dispose();
    _stageCache.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.infinite,
      painter: _ShowcasePainter(
        widget.art,
        _phase,
        widget.glow,
        _rimCache,
        _stageCache,
      ),
    ),
  );
}

const _wall = Color(0xFF191F1C);
const _velvet = Color(0xFF8E2420), _velvetDark = Color(0xFF5E1714);
const _gold = Color(0xFFD9A441), _rope = Color(0xFFBDB29C);
const _floorColor = Color(0xFF3B2A1E), _plank = Color(0xFF2C1F16);
const _floorEdge = Color(0xFF6B4A30);

/// Caches the static stage layers (wall, glow, floor base, curtains) as
/// [ui.Picture]s per `(size, glow)` so 60Hz showcase frames only animate
/// floor planks and the figure.
class _ShowcaseStageCache {
  _ShowcaseStageCache() {
    // The glow comes a frame after it was first asked for.
    CardLight.ready.addListener(dispose);
  }

  /// No more pictures: the showcase is gone.
  void close() {
    CardLight.ready.removeListener(dispose);
    dispose();
  }

  Size? _size;
  Color? _glow;
  ui.Picture? _back;
  ui.Picture? _front;

  void ensure(Size size, Color glow) {
    if (_size == size && _glow == glow && _back != null && _front != null) {
      return;
    }
    dispose();
    _size = size;
    _glow = glow;
    final floor = size.height * .86;
    final rect = Offset.zero & size;

    final backRec = ui.PictureRecorder();
    final back = Canvas(backRec);
    back.drawRect(rect, Paint()..color = _wall);
    CardLight.glow(
      back,
      Rect.fromCircle(
        center: Offset(size.width / 2, floor - size.height * .3),
        radius: size.height * .6,
      ),
      glow,
      owned: true,
    );
    back.drawRect(
      Rect.fromLTRB(0, floor, size.width, size.height),
      Paint()..color = _floorColor,
    );
    _back = backRec.endRecording();

    final frontRec = ui.PictureRecorder();
    final front = Canvas(frontRec);
    final side = size.width * .08;
    final velvet = Paint()..color = _velvet;
    final fold = Paint()..color = _velvetDark;
    for (final left in const [true, false]) {
      final r = left
          ? Rect.fromLTWH(0, 0, side, size.height)
          : Rect.fromLTWH(size.width - side, 0, side, size.height);
      front.drawRect(r, velvet);
      for (var i = 1; i < 3; i++) {
        final x = r.left + r.width * i / 3;
        front.drawRect(Rect.fromLTWH(x - 1.5, 0, 3, size.height), fold);
      }
    }
    final valance = size.height * .07;
    front.drawRect(Rect.fromLTWH(0, 0, size.width, valance), velvet);
    front.drawRect(
      Rect.fromLTWH(0, valance - 3, size.width, 3),
      Paint()..color = _gold,
    );
    _front = frontRec.endRecording();
  }

  void dispose() {
    _back?.dispose();
    _front?.dispose();
    _back = null;
    _front = null;
    _size = null;
    _glow = null;
  }
}

class _ShowcasePainter extends CustomPainter {
  _ShowcasePainter(
    this.art,
    this.loop,
    this.glow,
    this.rimCache,
    this.stageCache,
  ) : super(repaint: Listenable.merge([loop, CardLight.ready]));
  final RunnerArt art;
  final Animation<double> loop;
  final Color glow;
  final RunnerRimCache rimCache;
  final _ShowcaseStageCache stageCache;

  static final _ropePaint = Paint()
    ..color = _rope
    ..strokeWidth = 1.5
    ..style = PaintingStyle.stroke;
  static final _plankPaint = Paint()
    ..color = _plank
    ..strokeWidth = 2;
  static final _floorEdgePaint = Paint()..color = _floorEdge;
  static final _spotPaint = Paint()..color = const Color(0x33FFE7A3);
  final _glint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final time = loop.value * showcasePeriod;
    final floor = size.height * .86;
    final cx = size.width / 2;
    stageCache.ensure(size, glow);
    canvas.drawPicture(stageCache._back!);
    // The floor planks passing by as on the moving stage.
    final spacing = size.height * .22;
    final shift = (time * size.height * .55) % spacing;
    for (var x = -shift; x < size.width; x += spacing) {
      canvas.drawLine(Offset(x, floor), Offset(x, size.height), _plankPaint);
    }
    canvas.drawRect(
      Rect.fromLTWH(0, floor - 1, size.width, 3),
      _floorEdgePaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cx, floor + size.height * .03),
        width: size.height * .7,
        height: size.height * .08,
      ),
      _spotPaint,
    );
    _figure(canvas, size, floor, time);
    canvas.drawPicture(stageCache._front!);
  }

  void _figure(Canvas canvas, Size size, double floor, double time) {
    final pose = showcasePose(time);
    final sprite = pose.sprite;
    // The cheer, the tallest pose, takes half the stage's height.
    final scale = size.height * .5 / RunnerSprite.cheer.height;
    final width = sprite.width * scale, height = sprite.height * scale;
    final range = size.height * .3;
    final cx = size.width / 2;
    final Rect dst;
    if (sprite == RunnerSprite.fly) {
      // Flying flat, the body lies around the middle of a standing figure.
      final middle =
          floor - pose.lift * range - RunnerSprite.runA.height * scale / 2;
      dst = Rect.fromCenter(
        center: Offset(cx, middle),
        width: width,
        height: height,
      );
    } else {
      final bottom = floor - pose.lift * range + size.height * .01;
      dst = Rect.fromLTWH(cx - width / 2, bottom - height, width, height);
    }
    final harness = dst.topLeft + art.harnessOf(sprite) * scale;
    canvas.drawLine(Offset(harness.dx, 0), harness, _ropePaint);
    final shine = art.effect?.shine ?? false;
    final image = art.imageOf(sprite);
    canvas.save();
    if (pose.angle != 0) {
      final pivot = dst.center;
      canvas
        ..translate(pivot.dx, pivot.dy)
        ..rotate(pose.angle)
        ..translate(-pivot.dx, -pivot.dy);
    }
    if (shine) rimCache.paint(canvas, image, sprite.rect, dst, time);
    canvas.drawImageRect(image, sprite.rect, dst, art.paintOf(sprite));
    if (shine) paintSheen(canvas, image, sprite.rect, dst, time);
    canvas.restore();
    if (shine) {
      // Glints around the figure, twinkling one after the other.
      for (var i = 0; i < 7; i++) {
        final a = i * 2 * pi / 7 + .4;
        final flash = (sin(time * 3 + i * 1.7) + 1) / 2;
        _glint.color = shineColor(i, flash);
        paintGlint(
          canvas,
          dst.center +
              Offset(cos(a) * dst.width * .55, sin(a) * dst.height * .5),
          size.height * (.012 + .018 * flash),
          _glint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ShowcasePainter old) =>
      old.art != art || old.loop != loop || old.glow != glow;
}

/// The page of an owned figure: the figure on the flying wire, who plays
/// whom in which play and year, its rarity and why, shine and duplicates,
/// and the person's other roles. "Anlegen" wears it.
class FigureDetailPage extends StatefulWidget {
  const FigureDetailPage({
    super.key,
    required this.wardrobe,
    required this.item,
    required this.controller,
    this.art,
    this.busy = false,
    this.dupes = false,
    this.onWear,
    this.onMissingTap,
  });
  final Wardrobe wardrobe;
  final WardrobeItem item;
  final AppController controller;
  final RunnerArt? art;
  final bool busy, dupes;
  final ValueChanged<WardrobeItem>? onWear;
  final ValueChanged<WardrobeItem>? onMissingTap;

  @override
  State<FigureDetailPage> createState() => _FigureDetailPageState();
}

class _FigureDetailPageState extends State<FigureDetailPage> {
  late WardrobeItem _item = widget.item;
  late RunnerArt? _base = widget.art;
  RunnerArt? _dressed;
  bool _dressing = true;

  /// The figure stands in its cheer until a tap lets it play one round.
  bool _playing = false;

  void _togglePlay() => setState(() => _playing = !_playing);

  Wardrobe? _rolesForWardrobe;
  String? _rolesForId;
  List<WardrobeItem> _cachedOtherRoles = const [];
  int _cachedOwnedRoles = 0, _cachedTotalRoles = 0;

  Wardrobe get w => widget.wardrobe;

  @override
  void initState() {
    super.initState();
    if (_base == null) {
      RunnerArt.load().then((art) {
        if (!mounted) return;
        setState(() => _base = art);
        _dress();
      });
    } else {
      _dress();
    }
  }

  /// The figure in its worn role, as the game would show it.
  Future<void> _dress() async {
    final base = _base, item = _item;
    if (base == null) {
      if (mounted) setState(() => _dressing = false);
      return;
    }
    final dressed = await dressFigure(
      base,
      item.inRole(w.variantOf(item)),
      widget.controller,
      shiny: w.isShiny(item),
    );
    if (!mounted || !identical(item, _item)) return;
    setState(() {
      _dressed = dressed;
      _dressing = false;
    });
  }

  void _show(WardrobeItem other) {
    setState(() {
      _item = other;
      _dressed = null;
      _dressing = true;
      _playing = false;
    });
    _dress();
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final theme = Theme.of(context);
    final catalog = w.catalog;
    final rarities = catalog.raritiesOf(item);
    final colors = rarityColors(catalog, item);
    final worn = w.worn(item.kind)?.id == item.id;
    final shiny = w.isShiny(item);
    final gift = w.isGift(item);
    final dupes = w.dupesOf(item);
    final playing = w.roleOf(item);
    final unique = uniqueProgressOf(w, item);
    final milestone = item.reward ? w.ensemble?.rewardOf(item) : null;
    final scheme = theme.colorScheme;
    final rarityColor = legibleColor(colors.first, scheme.surface, minimum: 3);
    final tags = [
      if (catalog.labelOf(item) case final label?)
        _Tag(
          item.departments.isEmpty
              ? Icons.badge_outlined
              : departmentIcon(
                  catalog.department(item.departments.first)?.icon,
                ),
          label,
        ),
      if (shiny)
        const _Tag(
          Icons.auto_awesome,
          'Glanz-Version',
          key: ValueKey('figure-shiny'),
        ),
      if (gift)
        const _Tag(
          Icons.card_giftcard,
          'Geschenk',
          key: ValueKey('figure-gift'),
        ),
      if (dupes != null)
        _Tag(
          Icons.copy_all_outlined,
          dupes == 1 ? '1 Duplikat gezogen' : '$dupes Duplikate gezogen',
          key: const ValueKey('figure-dupes'),
        ),
    ];
    final notes = [
      if (gift)
        (
          Icons.card_giftcard,
          'Dein Geschenk zum Start: deine eigene Figur in ihrer niedrigsten Stufe. Weitere eigene Rollen kommen aus Kisten.',
        ),
      if (skinRunHint(w, item) case final hint? when widget.dupes)
        (Icons.auto_awesome_outlined, hint)
      else if (!shiny &&
          widget.dupes &&
          !item.unique &&
          !item.reward &&
          !item.isDefault)
        (
          Icons.auto_awesome_outlined,
          'Noch ohne Glanz: ein Duplikat aus einer Kiste kann sie glänzen lassen.',
        ),
      if (item.placeholder)
        (Icons.brush_outlined, 'Platzhalter: die eigene Grafik kommt noch.'),
      if (milestone != null)
        (
          Icons.groups_outlined,
          'Ensemble-Belohnung für ${kmText(milestone.meters)} gemeinsam.',
        ),
      if (item.unique) (Icons.diamond_outlined, uniqueUnlockText(unique, item)),
    ];
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          playing == null
              ? item.name
              : item.unique
              ? uniqueRoleLine(playing, unique)
              : playing.line,
          key: playing == null ? null : const ValueKey('wardrobe-role'),
          style: StageText.detail.copyWith(color: scheme.onSurface),
        ),
        const SizedBox(height: StageSpace.xs),
        Text(
          [item.kind.singular, ...rarities.map((r) => r.name)].join(' · '),
          style: StageText.rowStrong.copyWith(color: rarityColor),
        ),
        if (tags.isNotEmpty) ...[
          const SizedBox(height: StageSpace.m),
          Wrap(spacing: StageSpace.s, runSpacing: StageSpace.s, children: tags),
        ],
        if (item.rarityReason != null || notes.isNotEmpty) ...[
          const SizedBox(height: StageSpace.l),
          FlatBox(
            color: theme.cardTheme.color ?? scheme.surface,
            radius: StageRadius.sheet,
            child: Padding(
              padding: const EdgeInsets.all(StageSpace.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: StageSpace.m,
                children: [
                  if (item.rarityReason case final reason?)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          'Warum ${catalog.rarityOf(item).name}?',
                          style: StageText.rowStrong.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                        Text(reason, style: theme.textTheme.bodyMedium),
                      ],
                    ),
                  for (final (icon, text) in notes)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: StageSpace.s,
                      children: [
                        Icon(icon, size: 18, color: scheme.onSurfaceVariant),
                        Expanded(
                          child: Text(
                            text,
                            style: StageText.note.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
    final stage = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _stage(context, item, colors.first)),
        // The rarity bar of the cards.
        SizedBox(
          height: 5,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final color in item.unique ? holoColors : colors)
                Expanded(child: ColoredBox(color: color)),
            ],
          ),
        ),
      ],
    );
    // The bar of the game's other pages, its button as wide as the page.
    final bar = RunnerActionBar(
      primary: worn
          ? const RunnerBarAction(
              icon: Icons.check,
              label: 'Angelegt',
              onPressed: null,
            )
          : RunnerBarAction(
              key: const ValueKey('figure-wear'),
              icon: Icons.checkroom,
              label: 'Anlegen',
              onPressed: widget.busy || widget.onWear == null
                  ? null
                  : () {
                      Navigator.pop(context);
                      widget.onWear!(item);
                    },
            ),
    );
    return Scaffold(
      appBar: AppBar(title: Text(item.name)),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide =
              constraints.maxWidth >= 640 &&
              constraints.maxWidth > constraints.maxHeight;
          final side = StageSpace.page(context);
          Widget list(List<Widget> above) => ListView(
            key: const PageStorageKey('figure-details'),
            padding: const EdgeInsets.only(bottom: StageSpace.xl),
            children: [
              ...above,
              Padding(
                padding: EdgeInsets.fromLTRB(side, StageSpace.l, side, 0),
                child: details,
              ),
              ..._otherRoles(context, item, side),
            ],
          );
          if (!wide) {
            final height = min(
              constraints.maxWidth * .82,
              max(220.0, constraints.maxHeight * .45),
            );
            return Column(
              children: [
                Expanded(
                  child: list([SizedBox(height: height, child: stage)]),
                ),
                bar,
              ],
            );
          }
          return SafeArea(
            top: false,
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 5, child: stage),
                    Expanded(
                      flex: 6,
                      child: Column(
                        children: [
                          Expanded(child: list(const [])),
                          bar,
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// The figure on the wire; while its atlas loads (or without one that
  /// fits) its picture.
  Widget _stage(BuildContext context, WardrobeItem item, Color glow) {
    final dressed = _dressed;
    final holo = item.unique;
    final shiny = w.isShiny(item);
    final animated = dressed != null;
    // With animations turned off there is nothing to play.
    final still = MediaQuery.disableAnimationsOf(context);
    final playing = w.roleOf(item);
    final who = item.unique ? item.name : nameInRole(item.name, playing);
    return Semantics(
      container: true,
      image: true,
      label: animated
          ? '$who am Flugseil${_playing ? ': läuft, fliegt und jubelt' : ''}${shiny ? ', mit Glanz' : ''}'
          : who,
      // Square like the opening of a stage: no round shape cuts through the
      // moving picture.
      child: ClipRect(
        child: ColoredBox(
          color: holo ? holoInk : wardrobeInk,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(
                child: animated
                    ? FigureShowcase(
                        key: ValueKey('figure-showcase-${item.id}'),
                        art: dressed,
                        glow: glow,
                        playing: _playing,
                        rounds: 1,
                        onRest: () => setState(() => _playing = false),
                      )
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child: WardrobeItemArt(
                          item: item.inRole(w.variantOf(item)),
                          controller: widget.controller,
                          art: _base,
                          antique: w.catalog.rarityOf(item).antique,
                        ),
                      ),
              ),
              if (holo)
                Positioned.fill(
                  child: IgnorePointer(
                    child: HoloOverlay(animate: _playing, strength: .35),
                  ),
                ),
              if (animated && !still)
                Positioned.fill(
                  child: GestureDetector(
                    key: const ValueKey('figure-stage'),
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: _togglePlay,
                  ),
                ),
              if (_dressing)
                const Positioned(
                  right: 12,
                  top: 12,
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              if (animated && !still)
                Positioned(
                  right: 6,
                  bottom: 6,
                  child: IconButton.filledTonal(
                    key: const ValueKey('figure-play'),
                    tooltip: _playing
                        ? 'Animation anhalten'
                        : 'Animation abspielen',
                    onPressed: _togglePlay,
                    icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The person's other roles, owned and missing; an owned one shows here
  /// at a tap.
  List<Widget> _otherRoles(
    BuildContext context,
    WardrobeItem item,
    double side,
  ) {
    final person = item.personId;
    if (person == null || item.unique) return const [];
    if (!identical(_rolesForWardrobe, w) || _rolesForId != item.id) {
      _rolesForWardrobe = w;
      _rolesForId = item.id;
      final roles =
          [
            for (final i in w.catalog.items)
              if (i.kind == WardrobeKind.character &&
                  i.personId == person &&
                  !i.isDefault &&
                  !i.unique)
                i,
          ]..sort((a, b) {
            if (w.owns(a) != w.owns(b)) return w.owns(a) ? -1 : 1;
            return (b.role?.year ?? 0).compareTo(a.role?.year ?? 0);
          });
      _cachedTotalRoles = roles.length;
      _cachedOwnedRoles = roles.where(w.owns).length;
      _cachedOtherRoles = [
        for (final i in roles)
          if (i.id != item.id) i,
      ];
    }
    final others = _cachedOtherRoles;
    if (others.isEmpty) return const [];
    final owned = _cachedOwnedRoles;
    final totalRoles = _cachedTotalRoles;
    final scale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
      1.0,
      2.0,
    );
    return [
      Padding(
        padding: EdgeInsets.symmetric(horizontal: side),
        child: SectionHead(
          'Weitere Rollen von ${item.name}',
          // As tall as the link that stands here elsewhere.
          trailing: Padding(
            padding: const EdgeInsets.symmetric(vertical: StageSpace.m),
            child: Text(
              '$owned von $totalRoles gefunden',
              style: StageText.note.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
      SizedBox(
        height: 150 * scale,
        child: ListView.separated(
          key: const PageStorageKey('figure-other-roles'),
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: side),
          itemCount: others.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, i) {
            final other = others[i];
            return SizedBox(
              width: 104 * scale,
              child: WardrobeCard(
                key: ValueKey('figure-role-${other.id}'),
                item: other,
                wardrobe: w,
                controller: widget.controller,
                art: _base,
                worn: w.worn(other.kind)?.id == other.id,
                small: true,
                showPrice: widget.dupes,
                onTap: w.owns(other)
                    ? () => _show(other)
                    : widget.onMissingTap == null
                    ? null
                    : () => widget.onMissingTap!(other),
              ),
            );
          },
        ),
      ),
    ];
  }
}

/// Something the figure has: a word with its picture on a quiet ground.
class _Tag extends StatelessWidget {
  const _Tag(this.icon, this.label, {super.key});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FlatBox(
      color: theme.cardTheme.color ?? theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: StageSpace.m,
          vertical: StageSpace.s,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Icon(
              icon,
              size: 16,
              color: StageTheme.accentText(StageTheme.orange, theme.brightness),
            ),
            Flexible(
              child: Text(
                label,
                style: StageText.chip.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
