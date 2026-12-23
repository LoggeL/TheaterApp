import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../data/wardrobe_api.dart';
import 'crate_choice.dart';
import 'stage_mesh.dart';
import 'stage_runner_art.dart';
import 'stage_runner_look.dart';

/// How a crate's lid comes off.
enum CrateLid {
  /// Wobbles, then bursts open (the Zufallskiste).
  pop,

  /// Two latches click, a flash, open (the Technik-Kiste's flightcase).
  unlatch,

  /// Snaps shut and open like a jaw (Creepshow).
  snap,

  /// Flickers, then the open crate glides up like a hologram (Nexus).
  slide,

  /// Squats, then a heavy lid lifts slowly with a thud (Anno 1146).
  heavy,

  /// Fades open while threads gather in it (Schicksalsfäden).
  weave,

  /// Smoulders and trembles hotter, ducks, then the lid blows open in a
  /// burst of fire and the open crate bounces (Eine höllische Herausforderung).
  blaze,
}

/// What flies out of a crate.
enum CrateParticle { confetti, spark, leaf, pixel, dust, thread, ember }

/// One opening animation, pure data: [CrateTarget.animation] names one of
/// [variants]; an unknown name (a future play) plays `generic`. Only
/// transforms, opacity and simple particles, so weak devices stay smooth.
class CrateMotion {
  const CrateMotion({
    required this.lid,
    required this.particle,
    required this.colors,
    required this.accent,
    this.count = 36,
    this.gravity = 1,
    this.speed = 1,
    this.flash = false,
    this.flashColor = Colors.white,
    this.scanlines = false,
    this.shake = .06,
    this.millis = 1300,
  });
  final CrateLid lid;
  final CrateParticle particle;

  /// The particles' colours, and the crate's own colour (glow, marks).
  final List<Color> colors;
  final Color accent;
  final int count;

  /// Positive falls, negative rises; [speed] scales how far they fly.
  final double gravity, speed;

  /// A white flash when it opens; scanlines while it flickers.
  final bool flash, scanlines;

  /// The colour of the light that hides the swap of the two pictures.
  final Color flashColor;

  /// How much the closed crate wobbles while the server draws (radians).
  final double shake;

  /// How long the opening takes.
  final int millis;

  static const variants = <String, CrateMotion>{
    'generic': CrateMotion(
      lid: CrateLid.pop,
      particle: CrateParticle.spark,
      colors: [Color(0xFFFFE7A3), Color(0xFFFFFFFF), Color(0xFFE88A3A)],
      accent: Color(0xFFE88A3A),
      count: 28,
      millis: 1100,
    ),
    'burst': CrateMotion(
      lid: CrateLid.pop,
      particle: CrateParticle.confetti,
      colors: [
        Color(0xFFE4AE39),
        Color(0xFFEB4B4B),
        Color(0xFF4B69FF),
        Color(0xFFD32CE6),
        Color(0xFF2FBF71),
        Color(0xFFFFFFFF),
      ],
      accent: Color(0xFFE4AE39),
      count: 48,
      shake: .09,
    ),
    'flightcase': CrateMotion(
      lid: CrateLid.unlatch,
      particle: CrateParticle.spark,
      colors: [Color(0xFFFFF4C2), Color(0xFFFFC14D), Color(0xFFFFFFFF)],
      accent: Color(0xFF2FBF71),
      count: 34,
      flash: true,
      shake: .03,
    ),
    'maw': CrateMotion(
      lid: CrateLid.snap,
      particle: CrateParticle.leaf,
      colors: [Color(0xFF5E8C31), Color(0xFF8DBF4A), Color(0xFF3E6B24)],
      accent: Color(0xFF7FBF3F),
      count: 30,
      gravity: .8,
      speed: .8,
      millis: 1500,
    ),
    'glitch': CrateMotion(
      lid: CrateLid.slide,
      particle: CrateParticle.pixel,
      colors: [Color(0xFF4FD8FF), Color(0xFF9B7BFF), Color(0xFFFFFFFF)],
      accent: Color(0xFF4FD8FF),
      count: 40,
      gravity: -.7,
      speed: .6,
      scanlines: true,
      shake: .02,
    ),
    'heavy': CrateMotion(
      lid: CrateLid.heavy,
      particle: CrateParticle.dust,
      colors: [Color(0xFFC9B48F), Color(0xFFE4AE39), Color(0xFF9C8566)],
      accent: Color(0xFFB07A45),
      count: 30,
      gravity: .5,
      speed: .7,
      shake: .025,
      millis: 1700,
    ),
    'threads': CrateMotion(
      lid: CrateLid.weave,
      particle: CrateParticle.thread,
      colors: [Color(0xFFFFD86B), Color(0xFFE08AD8), Color(0xFFB8F1FF)],
      accent: Color(0xFFE08AD8),
      count: 26,
      gravity: -.2,
      speed: .7,
      shake: .03,
      millis: 1600,
    ),
    'inferno': CrateMotion(
      lid: CrateLid.blaze,
      particle: CrateParticle.ember,
      colors: [
        Color(0xFFFFE27A),
        Color(0xFFFF9A1F),
        Color(0xFFE8461E),
        Color(0xFFB3121B),
      ],
      accent: Color(0xFFE8461E),
      flashColor: Color(0xFFFFC46B),
      count: 40,
      gravity: -.6,
      speed: .8,
      shake: .05,
      millis: 1500,
    ),
  };

  /// The motion called [name]; `generic` for any other.
  static CrateMotion of(String name) => variants[name] ?? variants['generic']!;
}

/// A crate of [target] on stage: wobbling while [opening] is false (the
/// server draws), then its opening; [onOpened] when it is done. [quick]
/// (reduced motion) plays it in a third of the time.
class CrateUnboxing extends StatefulWidget {
  const CrateUnboxing({
    super.key,
    required this.target,
    required this.controller,
    this.art,
    this.opening = false,
    this.onOpened,
    this.quick = false,
    this.size = 220,
  });
  final CrateTarget target;
  final AppController controller;
  final RunnerArt? art;
  final bool opening, quick;
  final VoidCallback? onOpened;
  final double size;

  @override
  State<CrateUnboxing> createState() => _CrateUnboxingState();
}

class _CrateUnboxingState extends State<CrateUnboxing>
    with TickerProviderStateMixin {
  late CrateMotion _motion = CrateMotion.of(widget.target.animation);
  late final AnimationController _idle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: Duration(
      milliseconds: (_motion.millis * (widget.quick ? .33 : 1)).round(),
    ),
  );
  late final Listenable _merged = Listenable.merge([_idle, _open]);
  late List<_Particle> _particles = _Particle.many(
    _motion,
    Random(widget.target.id.hashCode),
  );
  ui.Image? _fx;

  @override
  void initState() {
    super.initState();
    _loadFx();
    if (widget.opening) {
      _start();
    } else if (!widget.quick) {
      _idle.repeat();
    }
  }

  void _loadFx() {
    final fx = widget.target.fxImage;
    _fx = WardrobePictures.cached(fx);
    if (fx != null && _fx == null) {
      WardrobePictures.loadPortrait(widget.controller, fx).then((image) {
        if (mounted && image != null && fx == widget.target.fxImage) {
          setState(() => _fx = image);
        }
      });
    }
  }

  @override
  void didUpdateWidget(CrateUnboxing old) {
    super.didUpdateWidget(old);
    // Another crate in the same place: its own motion, particles and fx.
    if (widget.target.id != old.target.id ||
        widget.target.animation != old.target.animation ||
        widget.target.fxImage != old.target.fxImage ||
        widget.quick != old.quick) {
      _motion = CrateMotion.of(widget.target.animation);
      _particles = _Particle.many(_motion, Random(widget.target.id.hashCode));
      _open.duration = Duration(
        milliseconds: (_motion.millis * (widget.quick ? .33 : 1)).round(),
      );
      if (widget.target.fxImage != old.target.fxImage) _loadFx();
      if (!widget.opening) {
        if (widget.quick) {
          _idle.stop();
        } else if (!_idle.isAnimating) {
          _idle.repeat();
        }
      }
    }
    if (widget.opening && !old.opening) _start();
    // Closed again (the next crate): back to waiting.
    if (!widget.opening && old.opening) {
      _open.reset();
      if (!widget.quick) _idle.repeat();
    }
  }

  void _start() {
    _idle.stop();
    _open.forward(from: 0).whenComplete(() {
      if (mounted && _open.isCompleted) widget.onOpened?.call();
    });
  }

  @override
  void dispose() {
    _idle.dispose();
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    CratePicture picture({required bool open, double opacity = 1}) =>
        CratePicture(
          target: widget.target,
          controller: widget.controller,
          art: widget.art,
          open: open && widget.target.openImage != null,
          opacity: opacity,
        );
    final closed = picture(open: false), open = picture(open: true);
    return RepaintBoundary(
      child: SizedBox(
        width: size * 1.8,
        height: size * 1.8,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Glow and flash behind, driven by repaint without widget rebuilds.
            Positioned.fill(
              child: CustomPaint(
                painter: _BackPainter(
                  _motion,
                  _idle,
                  _open,
                  _merged,
                  widget.opening,
                  widget.quick,
                ),
              ),
            ),
            AnimatedBuilder(
              animation: _merged,
              builder: (context, _) {
                final pose = _CratePose.of(
                  _motion,
                  _open.value,
                  _idle.value,
                  widget.opening,
                  quick: widget.quick,
                );
                Widget layer(
                  bool lid,
                  double opacity,
                  Offset shift,
                  double sx,
                  double sy,
                ) {
                  if (opacity <= 0) return const SizedBox.shrink();
                  // The picture itself fades: an [Opacity] would paint into a
                  // layer of its own. Fully opaque it is the same widget in
                  // every frame.
                  Widget box = SizedBox.square(
                    dimension: size,
                    child: opacity < .999
                        ? picture(open: lid, opacity: opacity.clamp(0, 1))
                        : lid
                        ? open
                        : closed,
                  );
                  if (sx != 1 || sy != 1) {
                    box = Transform(
                      alignment: Alignment.bottomCenter,
                      transform: Matrix4.diagonal3Values(sx, sy, 1),
                      child: box,
                    );
                  }
                  if (shift != Offset.zero) {
                    box = Transform.translate(offset: shift * size, child: box);
                  }
                  return box;
                }

                return Transform.rotate(
                  angle: pose.angle,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      layer(false, pose.closed, pose.shift, pose.sx, pose.sy),
                      layer(
                        true,
                        pose.open,
                        pose.openShift,
                        pose.openSx,
                        pose.openSy,
                      ),
                    ],
                  ),
                );
              },
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _ParticlePainter(
                    _motion,
                    _particles,
                    _idle,
                    _open,
                    _merged,
                    widget.opening,
                    widget.quick,
                    size,
                    _fx,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Where the crate's layers stand at opening progress [t] (0..1), or while
/// waiting at the idle phase [idle].
class _CratePose {
  const _CratePose({
    this.angle = 0,
    this.closed = 1,
    this.open = 0,
    this.shift = Offset.zero,
    this.openShift = Offset.zero,
    this.sx = 1,
    this.sy = 1,
    this.openSx = 1,
    this.openSy = 1,
    this.flash = 0,
    this.glow = 0,
  });

  /// [flash] lights the stage behind the crate and, fainter, in front of it:
  /// the closed and the open picture are drawn apart (only their feet
  /// match), so their swap hides under a flash, a pop or a squash.
  final double angle, closed, open, sx, sy, openSx, openSy, flash;
  final Offset shift, openShift;

  /// Extra light of the crate's own glow behind it (a smouldering crate).
  final double glow;

  /// From 0 to 1 while [t] goes from [a] to [b].
  static double span(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0, 1).toDouble();

  /// [quick] (reduced motion) leaves out the fast flicker of a shimmer.
  factory _CratePose.of(
    CrateMotion m,
    double t,
    double idle,
    bool opening, {
    bool quick = false,
  }) {
    final wobble = sin(idle * 2 * pi);
    if (!opening) {
      return _CratePose(
        angle: wobble * m.shake,
        // The hell crate smoulders while it waits: its glow breathes.
        glow: m.lid == CrateLid.blaze ? .12 + .1 * sin(idle * 2 * pi) : 0,
      );
    }
    switch (m.lid) {
      case CrateLid.pop:
        // Wobbles harder, swells, bursts: the open crate pops in.
        final build = span(t, 0, .32);
        final out = span(t, .3, .38);
        final settle = Curves.elasticOut.transform(span(t, .38, .8));
        return _CratePose(
          angle: sin(t * 40) * m.shake * 1.6 * (1 - out),
          sx: 1 + .1 * build,
          sy: 1 + .1 * build,
          openSx: 1.1 - .1 * settle,
          openSy: 1.1 - .1 * settle,
          closed: 1 - out,
          open: out,
          flash: out * (1 - span(t, .4, .58)),
        );
      case CrateLid.unlatch:
        // Two clicks (a short squash each), a flash, open.
        double click(double at) => 1 - (t - at).abs() / .04;
        final squash = max(0.0, max(click(.15), click(.3))) * .05;
        final out = span(t, .41, .46);
        final settle = Curves.easeOutBack.transform(span(t, .44, .7));
        return _CratePose(
          sx: 1 + squash,
          sy: 1 - squash,
          openSy: .94 + .06 * settle,
          closed: 1 - out,
          open: out,
          flash: span(t, .36, .43) * (1 - span(t, .46, .62)),
        );
      case CrateLid.snap:
        // Shut – open – shut – open, each bite a squash.
        final bite = (t >= .12 && t < .22) || (t >= .32 && t < .4);
        final open = t >= .45 || bite;
        final chew = sin(t * pi * 10).abs() * .04 * (1 - span(t, .45, .6));
        return _CratePose(
          sx: 1 + chew,
          sy: 1 - chew,
          closed: open ? 0 : 1,
          open: open ? 1 : 0,
        );
      case CrateLid.slide:
        // Glitch: the closed crate jumps sideways for a few frames, the open
        // one flickers and glides up into place.
        final glitch = t < .5 && (t * 23).floor().isOdd;
        final rise = span(t, .2, .62);
        final flicker = t < .62 && (t * 31).floor() % 3 == 0 ? .35 : 1.0;
        return _CratePose(
          shift: Offset(glitch ? .03 * sin(t * 97) : 0, 0),
          closed: 1 - span(t, .25, .55),
          open: rise * flicker,
          openShift: Offset(0, .12 * (1 - Curves.easeOutCubic.transform(rise))),
          flash: .5 * span(t, .3, .4) * (1 - span(t, .45, .62)),
        );
      case CrateLid.heavy:
        // Squats, heaves (stretches up), the lid swings back in a puff of
        // dust and rocks on its hinges (the stage shakes).
        final squat = span(t, 0, .25) * (1 - span(t, .25, .35));
        final heave = span(t, .3, .4) * (1 - span(t, .4, .46));
        final thud = t > .42 && t < .58 ? sin(t * 90) * .012 : 0.0;
        final out = span(t, .4, .45);
        final rock = t > .45
            ? sin((t - .45) * 38) * (1 - span(t, .45, .9))
            : 0.0;
        return _CratePose(
          sx: 1 + .04 * squat - .02 * heave,
          sy: 1 - .06 * squat + .05 * heave,
          shift: Offset(thud, 0),
          openSy: 1 + .035 * rock,
          closed: 1 - out,
          open: out,
          openShift: Offset(thud, 0),
          flash: .7 * span(t, .37, .43) * (1 - span(t, .45, .6)),
        );
      case CrateLid.weave:
        // A slow fade while the threads gather.
        // The threads gather into a glow, under it the crate is open.
        final out = Curves.easeInOut.transform(span(t, .46, .58));
        final rise = Curves.easeOutCubic.transform(span(t, .5, .85));
        return _CratePose(
          angle: sin(t * 6) * .01,
          sx: 1 + .02 * sin(span(t, .1, .5) * pi),
          sy: 1 + .02 * sin(span(t, .1, .5) * pi),
          openSy: .97 + .03 * rise,
          closed: 1 - out,
          open: out,
          flash: .75 * span(t, .3, .5) * (1 - span(t, .56, .9)),
        );
      case CrateLid.blaze:
        // Smoulders hotter (its glow swells and flickers) and trembles
        // faster and harder, ducks, then the lid blows open in a fireball,
        // the open crate bounces and the air above it shimmers in the heat.
        final heat = span(t, 0, .36);
        final duck = span(t, .18, .36) * (1 - span(t, .36, .4));
        final out = span(t, .36, .42);
        final bounce = sin(span(t, .42, .7) * pi) * (1 - span(t, .42, .7));
        final shimmer = quick
            ? 0.0
            : span(t, .44, .52) * (1 - span(t, .62, .86)) * sin(t * 70);
        return _CratePose(
          angle:
              sin(t * (30 + 60 * heat)) *
              m.shake *
              (.4 + 1.2 * heat) *
              (1 - out),
          sx: 1 + .04 * duck,
          sy: 1 - .07 * duck,
          openShift: Offset(.004 * shimmer, -.08 * bounce),
          openSx: 1 - .03 * bounce + .012 * shimmer,
          openSy: 1 + .06 * bounce,
          closed: 1 - out,
          open: out,
          flash: span(t, .32, .4) * (1 - span(t, .44, .68)),
          // From the smoulder of the waiting crate up to the blaze.
          glow:
              (.12 + heat * (.25 + .15 * sin(t * 60))) * (1 - span(t, .4, .7)),
        );
    }
  }
}

/// One particle, fixed once per crate: where it flies, when, how it turns.
class _Particle {
  const _Particle(
    this.angle,
    this.speed,
    this.size,
    this.spin,
    this.color,
    this.delay,
    this.sprite,
  );
  final double angle, speed, size, spin, delay;
  final int color;

  /// Drawn as the crate's fx picture (if it has one).
  final bool sprite;

  static List<_Particle> many(CrateMotion m, Random r) => [
    for (var i = 0; i < m.count; i++)
      _Particle(
        // Mostly upwards and to the sides; rising ones all around.
        m.gravity < 0
            ? r.nextDouble() * 2 * pi
            : -pi / 2 + (r.nextDouble() - .5) * pi * 1.3,
        (.35 + r.nextDouble() * .65) * m.speed,
        .5 + r.nextDouble(),
        (r.nextDouble() - .5) * 12,
        r.nextInt(m.colors.length),
        r.nextDouble() * .15,
        i % 3 == 0,
      ),
  ];
}

/// A tongue of flame around the origin, tip up, about one unit wide.
const _flame = [
  Offset(0, -1.1),
  Offset(.3, -.52),
  Offset(.45, -.12),
  Offset(.45, .2),
  Offset(.32, .5),
  Offset(0, .6),
  Offset(-.32, .5),
  Offset(-.45, .2),
  Offset(-.45, -.12),
  Offset(-.3, -.52),
];

/// When the particles of each lid set off, as a share of the opening.
double _burstAt(CrateLid lid) => switch (lid) {
  CrateLid.pop => .32,
  CrateLid.unlatch => .4,
  CrateLid.snap => .45,
  CrateLid.slide => .2,
  CrateLid.heavy => .4,
  CrateLid.weave => .15,
  CrateLid.blaze => .38,
};

/// A round light that is full up to [core] and fades out to its edge.
List<(double, Color)> _light(Color color, double alpha, {double core = 0}) => [
  (0, color.withValues(alpha: alpha)),
  if (core > 0) (core, color.withValues(alpha: alpha)),
  (core + (1 - core) * .45, color.withValues(alpha: alpha * .42)),
  (1, color.withValues(alpha: 0)),
];

/// The glow behind the crate and the flash of an opening, one mesh.
class _BackPainter extends CustomPainter {
  _BackPainter(
    this.motion,
    this.idle,
    this.open,
    Listenable repaint,
    this.opening,
    this.quick,
  ) : super(repaint: repaint);
  final CrateMotion motion;
  final Animation<double> idle, open;
  final bool opening, quick;

  final _mesh = StageMesh();

  @override
  void paint(Canvas canvas, Size size) {
    final t = open.value;
    final pose = _CratePose.of(motion, t, idle.value, opening, quick: quick);
    final flash = pose.flash;
    final c = size.center(Offset.zero), r = size.shortestSide / 2;
    final glow =
        .18 + .3 * _CratePose.span(t, _burstAt(motion.lid), 1) + pose.glow;
    _mesh.oval(c, r, r, _light(motion.accent, min(.9, glow * 1.15)));
    if (flash > 0) {
      final f = r * (.6 + .5 * flash);
      _mesh.oval(c, f, f, _light(motion.flashColor, .5 * flash, core: .55));
    }
    if (motion.scanlines && t > .1 && t < .75) {
      final color = motion.accent.withValues(alpha: .14);
      final step = size.height / 18, drift = (t * 40 % 1) * step;
      // Over the crate only, not the whole stage.
      final left = size.width * .2, width = size.width * .6;
      for (var y = size.height * .2 + drift; y < size.height * .8; y += step) {
        _mesh.rect(Rect.fromLTWH(left, y, width, step * .3), color);
      }
    }
    _mesh.draw(canvas);
  }

  @override
  bool shouldRepaint(_BackPainter old) =>
      old.motion != motion || old.opening != opening || old.quick != quick;
}

/// The particles: simple shapes in one mesh and, on top, the crate's own
/// sprites, which share one picture.
class _ParticlePainter extends CustomPainter {
  _ParticlePainter(
    this.motion,
    this.particles,
    this.idle,
    this.open,
    Listenable repaint,
    this.opening,
    this.quick,
    this.crate,
    this.fx,
  ) : super(repaint: repaint);
  final CrateMotion motion;
  final List<_Particle> particles;
  final Animation<double> idle, open;
  final bool opening, quick;
  final double crate;
  final ui.Image? fx;

  final _mesh = StageMesh();
  static final _paint = Paint()
    ..isAntiAlias = false
    ..filterQuality = FilterQuality.low;

  @override
  void paint(Canvas canvas, Size size) {
    final t = open.value;
    final flash = opening
        ? _CratePose.of(motion, t, idle.value, true, quick: quick).flash
        : 0.0;
    if (flash > 0) {
      // Fainter than behind: enough to hide the swap of the two pictures.
      final c = size.center(Offset(0, crate * .1));
      final near = crate * (.4 + .3 * flash), far = crate * (.6 + .25 * flash);
      _mesh
        ..oval(
          c,
          near,
          near,
          _light(motion.flashColor, .45 * flash * flash, core: .5),
        )
        ..oval(c, far, far, _light(motion.accent, .24 * flash, core: .4));
    }
    final start = _burstAt(motion.lid);
    if (t <= start) {
      _mesh.draw(canvas);
      return;
    }
    final origin = size.center(Offset(0, -crate * .1));
    final reach = size.shortestSide * .55;
    final sprites = <(Offset, double, double, double)>[];
    for (final p in particles) {
      final u = ((t - start - p.delay) / (1 - start)).clamp(0, 1).toDouble();
      if (u <= 0 || u >= 1) continue;
      final ease = Curves.easeOutCubic.transform(u);
      final at =
          origin +
          Offset(cos(p.angle), sin(p.angle)) * (reach * p.speed * ease) +
          Offset(0, motion.gravity * reach * .6 * u * u);
      final alpha = 1 - u * u;
      final s = crate * .045 * p.size;
      // Embers and flames sway upright, everything else tumbles.
      final turn = motion.particle == CrateParticle.ember
          ? sin(p.spin * u) * .3
          : p.spin * u;
      // Every third one is the crate's own piece (a star, a coin, a leaf …)
      // if it has one, the others the simple shapes around it.
      if (p.sprite && fx != null) {
        sprites.add((at, turn, s * 3, alpha));
      } else {
        _shape(p, at, turn, s, u, alpha);
      }
    }
    _mesh.draw(canvas);
    if (sprites.isEmpty) return;
    final image = fx!;
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    for (final (at, turn, side, alpha) in sprites) {
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(turn)
        ..drawImageRect(
          image,
          src,
          Rect.fromCenter(center: Offset.zero, width: side, height: side),
          _paint..color = Color.fromRGBO(255, 255, 255, alpha),
        )
        ..restore();
    }
  }

  void _shape(
    _Particle p,
    Offset at,
    double turn,
    double s,
    double u,
    double alpha,
  ) {
    final color = motion.colors[p.color].withValues(alpha: alpha);
    final along = Offset.fromDirection(turn),
        across = Offset(-along.dy, along.dx);
    Offset place(double x, double y) => at + along * x + across * y;
    void box(double w, double h) => _mesh.quad(
      place(-w / 2, -h / 2),
      color,
      place(w / 2, -h / 2),
      color,
      place(w / 2, h / 2),
      color,
      place(-w / 2, h / 2),
      color,
    );
    switch (motion.particle) {
      case CrateParticle.confetti:
        box(s, s * .5);
      case CrateParticle.spark:
        box(s * 1.6, s * .25);
      case CrateParticle.leaf:
        _mesh.star(at, [
          for (var i = 0; i < 10; i++)
            place(cos(i * pi / 5) * s * .65, sin(i * pi / 5) * s * .3),
        ], color);
      case CrateParticle.pixel:
        _mesh.rect(
          Rect.fromCenter(center: at, width: s * .6, height: s * .6),
          color,
        );
      case CrateParticle.dust:
        _mesh.oval(
          at,
          s * (.6 + 1.1 * u),
          s * (.6 + 1.1 * u),
          _light(color, alpha * .7),
          sides: 12,
        );
      case CrateParticle.thread:
        final sweep = pi * (.4 + u);
        _mesh.line(
          [
            for (var i = 0; i <= 10; i++)
              place(
                cos(sweep * i / 10) * s * 1.5,
                sin(sweep * i / 10) * s * 1.5,
              ),
          ],
          max(1, s * .14),
          color,
        );
      case CrateParticle.ember:
        final flicker = .75 + .25 * sin(u * 30 + p.spin);
        if (p.size > 1.1) {
          // A tongue of flame that shrinks as it rises.
          final scale = s * (1.3 - .7 * u);
          _mesh.star(
            place(0, .15 * scale),
            [for (final f in _flame) place(f.dx * scale, f.dy * scale)],
            color.withValues(alpha: alpha * flicker),
            edge: color.withValues(alpha: alpha * flicker * .8),
          );
        } else {
          // A glowing ember that flickers as it rises.
          _mesh.oval(at, s, s, [
            (0, color.withValues(alpha: alpha * flicker)),
            (.38, color.withValues(alpha: alpha * flicker)),
            (.5, color.withValues(alpha: alpha * .3 * flicker)),
            (1, color.withValues(alpha: 0)),
          ], sides: 12);
        }
    }
  }

  @override
  bool shouldRepaint(_ParticlePainter old) =>
      old.motion != motion ||
      old.particles != particles ||
      old.opening != opening ||
      old.quick != quick ||
      old.crate != crate ||
      old.fx != fx;
}
