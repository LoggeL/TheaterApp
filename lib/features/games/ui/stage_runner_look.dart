import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../../core/app_controller.dart';
import '../data/wardrobe_api.dart';
import '../domain/stage_runner.dart';
import 'stage_runner_art.dart';
import 'wardrobe_pictures.dart';

export 'runner_trail.dart';
export 'shine.dart';
export 'wardrobe_pictures.dart';

/// A colour matrix that turns the hue by [WardrobeTint.hue] degrees and
/// scales saturation and brightness; null for no change.
ColorFilter? tintFilter(WardrobeTint? tint) {
  if (tint == null) return null;
  if (tint.hue == 0 && tint.saturation == 1 && tint.brightness == 1) {
    return null;
  }
  return ColorFilter.matrix(tintMatrix(tint));
}

@visibleForTesting
List<double> tintMatrix(WardrobeTint tint) {
  // Hue rotation around the luminance axis (as in CSS hue-rotate), then
  // saturation towards the same luminance, then brightness.
  final a = tint.hue * pi / 180, c = cos(a), s = sin(a);
  const lr = .213, lg = .715, lb = .072;
  final hue = [
    lr + c * (1 - lr) + s * -lr,
    lg + c * -lg + s * -lg,
    lb + c * -lb + s * (1 - lb),
    lr + c * -lr + s * .143,
    lg + c * (1 - lg) + s * .14,
    lb + c * -lb + s * -.283,
    lr + c * -lr + s * -(1 - lr),
    lg + c * -lg + s * lg,
    lb + c * (1 - lb) + s * lb,
  ];
  final t = tint.saturation;
  final sat = [
    lr + (1 - lr) * t,
    lg - lg * t,
    lb - lb * t,
    lr - lr * t,
    lg + (1 - lg) * t,
    lb - lb * t,
    lr - lr * t,
    lg - lg * t,
    lb + (1 - lb) * t,
  ];
  final m = List<double>.filled(9, 0);
  for (var r = 0; r < 3; r++) {
    for (var col = 0; col < 3; col++) {
      var v = 0.0;
      for (var k = 0; k < 3; k++) {
        v += sat[r * 3 + k] * hue[k * 3 + col];
      }
      m[r * 3 + col] = v * tint.brightness;
    }
  }
  return [
    m[0], m[1], m[2], 0, 0, //
    m[3], m[4], m[5], 0, 0,
    m[6], m[7], m[8], 0, 0,
    0, 0, 0, 1, 0,
  ];
}

/// Sepia for the antique (legacy) cards.
const antiqueFilter = ColorFilter.matrix([
  .393, .769, .189, 0, 0, //
  .349, .686, .168, 0, 0,
  .272, .534, .131, 0, 0,
  0, 0, 0, 1, 0,
]);

/// What of a [Wardrobe] counts for [dressArt].
class _Worn {
  factory _Worn(Wardrobe wardrobe) {
    WardrobeItem? worn(WardrobeKind kind) {
      final item = wardrobe.worn(kind);
      return item == null || item.isDefault ? null : item;
    }

    // The worn role of the character, if one is chosen.
    final plain = worn(WardrobeKind.character);
    final backdrop = worn(WardrobeKind.backdrop);
    // A backdrop with obstacles of its own brings them along (the default
    // stage keeps the game's own); otherwise the worn obstacle set counts.
    final stageSet = backdrop?.obstacles;
    return _Worn._(
      plain?.inRole(wardrobe.variantOf(plain)),
      plain != null && wardrobe.isShiny(plain),
      backdrop,
      stageSet,
      stageSet == null ? worn(WardrobeKind.obstacles) : null,
      worn(WardrobeKind.fx),
    );
  }
  _Worn._(
    this.character,
    this.shiny,
    this.backdrop,
    this.stageSet,
    this.obstacles,
    this.fx,
  );
  final WardrobeItem? character, backdrop, obstacles, fx;
  final bool shiny;
  final String? stageSet;

  /// The atlas of the obstacles.
  String? get obstacleAtlas => stageSet ?? obstacles?.image;

  /// The picture of each layer, those not worn null.
  List<String?> get pictures => [
    character?.image,
    obstacleAtlas,
    backdrop?.image,
    backdrop?.collectibles,
  ];
}

/// The costume [wardrobe] dresses the game in: equal for two wardrobes that
/// [dressArt] would dress alike, whatever else changed between them.
String outfitOf(Wardrobe wardrobe) {
  final worn = _Worn(wardrobe);
  return [
    worn.character?.id,
    worn.shiny,
    worn.obstacles?.id,
    worn.backdrop?.id,
    worn.fx?.id,
    ...worn.pictures,
  ].join('|');
}

/// [outfitOf] for art that came out of [dressArt] as worn; null if a picture
/// was missing, so that the next change dresses it again.
String? dressedOutfit(Wardrobe wardrobe) =>
    _Worn(wardrobe).pictures.every(
      (path) => path == null || WardrobePictures.cached(path) != null,
    )
    ? outfitOf(wardrobe)
    : null;

/// How often [dressArt] ran, for tests.
@visibleForTesting
int dressCount = 0;

/// The game's art in the worn costume of [wardrobe]. An atlas that does not
/// load on a second try either ([WardrobePictures.loadOrRetry]) or does not
/// have the size of the game's atlas is replaced by the
/// default one, tinted if the item says so. Hitbox and course stay the same
/// whatever is worn.
Future<RunnerArt> dressArt(
  RunnerArt base,
  Wardrobe wardrobe,
  AppController controller,
) async {
  dressCount++;
  final worn = _Worn(wardrobe);
  WardrobePictures.wear(worn.pictures.nonNulls);
  return loadRunnerLook(
    base,
    controller,
    character: worn.character,
    backdrop: worn.backdrop,
    obstacles: worn.obstacles,
    fx: worn.fx,
    shiny: worn.shiny,
    retryMissing: true,
  );
}

/// Dress the same stage for a run or an admin preview. Only a worn outfit
/// pins pictures in the cache. A preview can use the admin catalog's URLs.
Future<RunnerArt> loadRunnerLook(
  RunnerArt base,
  AppController controller, {
  WardrobeItem? character,
  WardrobeItem? backdrop,
  WardrobeItem? obstacles,
  WardrobeItem? fx,
  bool shiny = false,
  bool retryMissing = false,
}) async {
  final stageSet = backdrop?.obstacles;
  final obstacleAtlas = stageSet ?? obstacles?.image;
  final load = retryMissing
      ? WardrobePictures.loadOrRetry
      : WardrobePictures.load;
  bool fits(ui.Image? image) =>
      image != null &&
      image.width == base.atlas.width &&
      image.height == base.atlas.height;
  // A picture that fails is tried once more before the default art stands
  // in for it (Engel Logge instead of the worn figure).
  final images = await Future.wait([
    load(controller, character?.image),
    load(controller, obstacleAtlas),
    load(controller, backdrop?.image),
    // The backdrop's own collectibles; without them the game's own.
    load(controller, backdrop?.collectibles),
  ]);
  final runner = fits(images[0]) ? images[0] : null;
  final set = fits(images[1]) ? images[1] : null;
  if (kDebugMode && character?.image != null && runner == null) {
    debugPrint(
      images[0] == null
          ? 'Bühnenlauf: Figurenatlas ${character?.image} fehlt, '
                'Standardfigur statt ${character?.id}'
          : 'Bühnenlauf: Figurenatlas ${character?.id} hat falsche Maße '
                '${images[0]!.width}×${images[0]!.height}',
    );
  }
  final effect = fx?.effect;
  return base.dressed(
    runner: runner,
    obstacles: set,
    ownPile:
        set != null &&
        await RunnerArt.draws(set, RunnerSprite.pile, path: obstacleAtlas),
    ownTruss:
        set != null &&
        await RunnerArt.draws(
          set,
          RunnerSprite.trussAssembly,
          path: obstacleAtlas,
        ),
    ownTallCrate:
        set != null &&
        await RunnerArt.draws(set, RunnerSprite.tallCrate, path: obstacleAtlas),
    ownScenery:
        set != null &&
        await RunnerArt.draws(
          set,
          RunnerSprite.threeCrates,
          path: obstacleAtlas,
        ),
    pickups: fits(images[3]) ? images[3] : null,
    backdrop: images[2],
    runnerFilter: tintFilter(character?.tint),
    obstacleFilter: tintFilter(obstacles?.tint),
    backdropFilter: tintFilter(backdrop?.tint),
    harness: {
      for (final sprite in RunnerSprite.values)
        if (character?.harness[sprite.name] case (final x, final y))
          sprite: ui.Offset(x, y),
    },
    border: backdrop?.borderColor,
    obstacleCrashLines: {
      if (stageSet != null)
        for (final kind in ObstacleKind.values)
          kind: ?backdrop?.obstacleCrashLines[kind.name],
    },
    sceneryCrashLines: {
      if (stageSet != null)
        for (final key in RunnerArt.ownSceneryLines)
          key: ?backdrop?.obstacleCrashLines[key],
    },
    pickupNames: {
      for (final kind in PickupKind.values)
        kind: ?backdrop?.collectibleNames[kind.name],
    },
    effect: effect == null && !shiny
        ? null
        : RunnerEffectStyle(
            effect?.trail ?? '',
            effect?.colors ?? const [],
            shine: shiny,
          ),
  );
}
