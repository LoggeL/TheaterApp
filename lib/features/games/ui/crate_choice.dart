import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/stage_tokens.dart';
import '../../../core/app_controller.dart';
import '../data/wardrobe_api.dart';
import '../domain/amounts.dart';
import '../domain/stage_runner.dart';
import 'crate_animation.dart';
import 'stage_runner_art.dart';
import 'stage_runner_look.dart';
import 'wardrobe_cards.dart';

/// Asks which crate a crate of the own runs should be (`runnerCrateTargets`):
/// the Zufallskiste, a play or the Technik-Kiste. Null if dismissed.
Future<CrateTarget?> chooseCrateTarget(
  BuildContext context, {
  required AppController controller,
  required Wardrobe wardrobe,
  RunnerArt? art,
}) => showModalBottomSheet<CrateTarget>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) =>
      CrateChoiceSheet(controller: controller, wardrobe: wardrobe, art: art),
);

final _percentFormat = NumberFormat('0.#', 'de');

/// "3 %", "1,5 %".
String crateChanceText(double share) =>
    percentText(_percentFormat.format(share * 100));

/// "15/28" with "komplett" or the locked ones: a target's pool.
String crateTargetProgress(CrateTarget t) => [
  '${t.owned}/${t.total}',
  if (t.complete) 'komplett' else if (t.locked > 0) '${t.locked} gesperrt',
].join(' · ');

/// What a target holds, under its name.
String crateTargetSubtitle(CrateTarget t) => switch (t.kind) {
  CrateTargetKind.random =>
    'Alles aus dem Fundus, auch Bühnenbilder und Effekte',
  CrateTargetKind.tech => 'Nur die Technik',
  CrateTargetKind.play => 'Nur Rollen aus ${t.title}',
  CrateTargetKind.gala || CrateTargetKind.weekly => 'Alles aus dem Fundus',
};

/// The choice: one card per target, the Zufallskiste first, with picture,
/// progress, the chances of the rarities within it and its shine chance.
class CrateChoiceSheet extends StatelessWidget {
  const CrateChoiceSheet({
    super.key,
    required this.controller,
    required this.wardrobe,
    this.art,
  });
  final AppController controller;
  final Wardrobe wardrobe;
  final RunnerArt? art;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final targets = wardrobe.crateTargets;
    final page = StageSpace.page(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .88,
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            const gap = StageSpace.m;
            final width = box.maxWidth - page * 2;
            // Large text gets a whole row per crate, its picture beside it.
            final columns = StageText.isLarge(context)
                ? max(1, width ~/ 340)
                : max(2, width ~/ 190);
            return CustomScrollView(
              shrinkWrap: true,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: page),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            'Welche Kiste?',
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                        const SizedBox(height: StageSpace.xs),
                        Text(
                          'Gezielt kommen nur Figuren aus einem Stück oder der Technik – so wird ein Set schneller voll. Die Zufallskiste hat alles aus dem Fundus und glänzt öfter.',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: StageSpace.m),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(page, 0, page, StageSpace.l),
                  // Row by row, so that only the crates near the screen are
                  // built and load their pictures; the cards of a row are
                  // equally high whatever their text.
                  sliver: SliverList.separated(
                    itemCount: (targets.length / columns).ceil(),
                    separatorBuilder: (_, _) => const SizedBox(height: gap),
                    itemBuilder: (context, row) => IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < columns; i++) ...[
                            if (i > 0) const SizedBox(width: gap),
                            Expanded(
                              child: switch (targets.elementAtOrNull(
                                row * columns + i,
                              )) {
                                final t? => CrateTargetCard(
                                  key: ValueKey('crate-target-${t.id}'),
                                  target: t,
                                  wardrobe: wardrobe,
                                  controller: controller,
                                  art: art,
                                  beside: StageText.isLarge(context),
                                  onTap: t.available
                                      ? () => Navigator.pop(context, t)
                                      : null,
                                ),
                                _ => const SizedBox.shrink(),
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The catalog's collectible items belonging to [target], for showing how
/// many shiny versions are owned once the pool is complete.
List<WardrobeItem> crateTargetItems(Wardrobe wardrobe, CrateTarget target) {
  final collectible = wardrobe.catalog.collectible.where(
    (i) => i.lockHint == null,
  );
  bool isTech(WardrobeItem item) =>
      item.kind == WardrobeKind.character &&
      !item.generalCrateOnly &&
      ((item.role?.isFunction ?? false) || item.rarities.contains('gruen'));
  return switch (target.kind) {
    CrateTargetKind.random ||
    CrateTargetKind.gala ||
    CrateTargetKind.weekly => collectible.toList(),
    CrateTargetKind.tech => [
      for (final i in collectible)
        if (isTech(i)) i,
    ],
    CrateTargetKind.play => [
      for (final i in collectible)
        if (i.kind == WardrobeKind.character &&
            !i.generalCrateOnly &&
            !isTech(i) &&
            i.role?.play == (target.play ?? target.name) &&
            (target.year == null || i.role?.year == target.year))
          i,
    ],
  };
}

/// One target: its crate, name, what it holds and how far its set is.
class CrateTargetCard extends StatelessWidget {
  const CrateTargetCard({
    super.key,
    required this.target,
    required this.wardrobe,
    required this.controller,
    this.art,
    this.onTap,
    this.beside = false,
  });
  final CrateTarget target;
  final Wardrobe wardrobe;
  final AppController controller;
  final RunnerArt? art;
  final VoidCallback? onTap;

  /// The picture beside the name instead of above it, for large text.
  final bool beside;

  /// What keeps a locked target closed, e.g. "Sammle 10 hellblaue Figuren".
  String _lockHint() =>
      wardrobe.catalog.rarities
          .where((r) => wardrobe.lockedRarities.contains(r.id))
          .map((r) => r.hint)
          .nonNulls
          .firstOrNull ??
      'Noch gesperrt';

  /// Shiny ones and all of the target's pool, once it is complete. Going
  /// through the whole catalog is remembered per wardrobe.
  (int, int) _shiny() {
    final known = _shinyCounts[wardrobe] ??= {};
    return known[target.id] ??= () {
      final items = crateTargetItems(wardrobe, target);
      return (items.where(wardrobe.isShiny).length, items.length);
    }();
  }

  static final _shinyCounts = Expando<Map<String, (int, int)>>();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final t = target;
    final catalog = wardrobe.catalog;
    final accent = CrateMotion.of(t.animation).accent;
    final visibleOdds = [
      for (final (id, chance) in t.odds)
        if (chance > 0) (catalog.rarity(id), chance),
    ];
    final (shinyOwned, pool) = t.complete && t.available ? _shiny() : (0, 0);
    // A locked crate steps back by its colours, not by a transparent layer.
    final muted = scheme.onSurfaceVariant;
    final locked = !t.available;
    final picture = Stack(
      children: [
        Positioned.fill(
          child: CratePicture(
            target: t,
            controller: controller,
            art: art,
            crop: true,
            opacity: locked ? .45 : 1,
          ),
        ),
        if (!beside && (t.isRandom || t.complete) && !locked)
          Positioned(left: 0, top: 0, child: _badge(accent)),
      ],
    );
    final title = Text(
      t.title,
      maxLines: beside ? 3 : 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w700,
        color: locked ? muted : null,
      ),
    );
    final subtitle = Text(
      crateTargetSubtitle(t),
      maxLines: beside ? 5 : 2,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(color: muted),
    );
    final state = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (beside) ...[
          // The whole width for the name, so that no word is torn apart.
          title,
          const SizedBox(height: StageSpace.s),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 104, height: 84, child: picture),
              const SizedBox(width: StageSpace.m),
              Expanded(child: subtitle),
            ],
          ),
        ] else ...[
          AspectRatio(aspectRatio: 4 / 3, child: picture),
          const SizedBox(height: StageSpace.s),
          title,
          subtitle,
        ],
        const SizedBox(height: StageSpace.s),
        if (beside && (t.isRandom || t.complete) && !locked)
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.xs),
            child: _badge(accent),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (locked) ...[
              Icon(Icons.lock_outline, size: 16, color: muted),
              const SizedBox(width: StageSpace.xs),
            ],
            Expanded(
              child: Text(
                t.available
                    ? '${crateTargetProgress(t)} · ${catalog.dupes.shinyPerRun > 0 ? 'Grundchance auf Glanz' : 'Glanz'} ${crateChanceText(t.shinyChance)}'
                    : _lockHint(),
                key: ValueKey('crate-target-progress-${t.id}'),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        if (t.complete && t.available) ...[
          Text(
            'Bringt jetzt Glanz oder Gage.',
            style: theme.textTheme.bodySmall,
          ),
          if (pool > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                shinyOwned >= pool
                    ? 'Glanz: $shinyOwned/$pool komplett (nur noch Gage)'
                    : 'Glanz: $shinyOwned/$pool',
                key: ValueKey('crate-target-shiny-${t.id}'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ],
    );
    return Card(
      color: locked
          ? Color.alphaBlend(
              (theme.cardTheme.color ?? scheme.surface).withValues(alpha: .45),
              scheme.surface,
            )
          : null,
      shape: RoundedRectangleBorder(
        borderRadius: StageRadius.sheetAll,
        side: BorderSide(
          color: t.isRandom
              ? accent
              : scheme.outlineVariant.withValues(alpha: .5),
          width: t.isRandom ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: StageRadius.sheetAll,
        // The ripple would be a circle under a round clip, two shaders of
        // their own right before the opening; the card still lights up.
        splashFactory: NoSplash.splashFactory,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(StageSpace.m),
          // Two blocks: in a row of cards the chances stand at one height.
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              state,
              if (t.odds.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: StageSpace.s),
                  child: _odds(theme, visibleOdds),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _badge(Color accent) => target.isRandom
      ? _Badge(icon: Icons.auto_awesome, text: 'mehr Glanz', color: accent)
      : _Badge(
          key: ValueKey('crate-target-complete-${target.id}'),
          icon: Icons.check_circle,
          text: 'komplett',
          color: const Color(0xFF6FE0A3),
        );

  /// The chances of the rarities: a bar and its legend.
  Widget _odds(ThemeData theme, List<(WardrobeRarity?, double)> visible) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: [
              for (final (rarity, chance) in visible)
                if (rarity != null && rarity.name.isNotEmpty)
                  '${rarity.name}: ${crateChanceText(chance)}',
            ].join(' · '),
            child: SizedBox(
              height: 5,
              // Stretched: a ColoredBox without a child is only as high as
              // it must be, i.e. not at all.
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (id, chance) in target.odds)
                    Expanded(
                      flex: max(1, (chance * 1000).round()),
                      child: ColoredBox(
                        color:
                            wardrobe.catalog.rarity(id)?.color ??
                            WardrobeRarity.unknown.color,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (visible.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              key: ValueKey('crate-target-odds-${target.id}'),
              spacing: StageSpace.s,
              runSpacing: 2,
              children: [
                for (final (rarity, chance) in visible)
                  if (rarity != null && rarity.name.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // A letter of the icon font: drawn together with the
                        // text, unlike a circle.
                        Icon(Icons.circle, size: 8, color: rarity.color),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            '${rarity.name} ${crateChanceText(chance)}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
              ],
            ),
          ],
        ],
      );
}

class _Badge extends StatelessWidget {
  const _Badge({
    super.key,
    required this.icon,
    required this.text,
    required this.color,
  });
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: const BoxDecoration(
      color: Color(0xD9151A17),
      borderRadius: StageRadius.controlAll,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 3),
        Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

/// The closed crate of [target]: its own picture (`crate-<x>.webp`) once
/// loaded, until then (or without one) the stage's props crate with the
/// target's mark.
class CratePicture extends StatefulWidget {
  const CratePicture({
    super.key,
    required this.target,
    required this.controller,
    this.art,
    this.open = false,
    this.crop = false,
    this.opacity = 1,
  });
  final CrateTarget target;
  final AppController controller;
  final RunnerArt? art;

  /// Fades the picture itself instead of a layer around it.
  final double opacity;

  /// The open crate (`crate-<x>-open.webp`) instead.
  final bool open;

  /// Just the crate ([CrateTarget.imageBox]), without the room above it
  /// that the canvas keeps for the open lid: for the choice's cards.
  final bool crop;

  @override
  State<CratePicture> createState() => _CratePictureState();
}

class _CratePictureState extends State<CratePicture> {
  ui.Image? _image;

  String? get _path =>
      widget.open ? widget.target.openImage : widget.target.image;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CratePicture old) {
    super.didUpdateWidget(old);
    if (old.target.image != widget.target.image ||
        old.target.openImage != widget.target.openImage ||
        old.open != widget.open) {
      _load();
    }
  }

  void _load() {
    final path = _path;
    _image = WardrobePictures.cached(path);
    if (path == null || _image != null) return;
    WardrobePictures.loadPortrait(widget.controller, path).then((image) {
      if (mounted && image != null && path == _path) {
        setState(() => _image = image);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    final opacity = widget.opacity;
    if (image == null) {
      // Out of several shapes it cannot fade as one; it is swapped instead.
      return opacity < .4
          ? const SizedBox.expand()
          : CrateFallback(target: widget.target, art: widget.art);
    }
    final box = widget.crop && !widget.open ? widget.target.imageBox : null;
    if (box == null) {
      return RawImage(
        image: image,
        fit: BoxFit.contain,
        opacity: opacity < 1 ? AlwaysStoppedAnimation(opacity) : null,
        filterQuality: kIsWeb ? FilterQuality.low : FilterQuality.medium,
      );
    }
    return CustomPaint(
      key: ValueKey('crate-picture-crop-${widget.target.id}'),
      painter: _CropPainter(image, box, opacity),
      size: Size.infinite,
    );
  }
}

/// [box] of a picture whose canvas is 512² (the server's pictures; a picture
/// decoded smaller scales the box along), centred and contained, with a
/// little margin.
class _CropPainter extends CustomPainter {
  _CropPainter(this.image, this.box, this.opacity);
  final ui.Image image;
  final Rect box;
  final double opacity;

  static final _paint = Paint()
    ..filterQuality = kIsWeb ? FilterQuality.low : FilterQuality.medium;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = image.width / 512;
    final margin = box.width * .04;
    final src = Rect.fromLTRB(
      max(0, box.left - margin) * scale,
      max(0, box.top - margin) * scale,
      min(512, box.right + margin) * scale,
      min(512, box.bottom + margin) * scale,
    );
    final fitted = applyBoxFit(BoxFit.contain, src.size, size);
    final dst = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & size,
    );
    canvas.drawImageRect(
      image,
      src,
      dst,
      _paint..color = Color.fromRGBO(255, 255, 255, opacity),
    );
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.image != image || old.box != box || old.opacity != opacity;
}

/// Until a crate has its own picture: the props crate of the stage with a
/// mark in the target's colour (a die, a spanner, a mask).
class CrateFallback extends StatelessWidget {
  const CrateFallback({super.key, required this.target, this.art});
  final CrateTarget target;
  final RunnerArt? art;

  @override
  Widget build(BuildContext context) {
    final accent = CrateMotion.of(target.animation).accent;
    return Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: StageRadius.sheetAll,
              color: Color.alphaBlend(
                accent.withValues(alpha: .18),
                wardrobeInk,
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: ObstacleIcon(ObstacleKind.crate, art: art),
          ),
        ),
        Positioned(
          right: 6,
          bottom: 6,
          child: CircleAvatar(
            radius: 13,
            backgroundColor: accent,
            child: Icon(
              switch (target.kind) {
                CrateTargetKind.random => Icons.casino_outlined,
                CrateTargetKind.tech => Icons.build_outlined,
                CrateTargetKind.play ||
                CrateTargetKind.gala => Icons.theater_comedy_outlined,
                CrateTargetKind.weekly => Icons.emoji_events_outlined,
              },
              size: 16,
              color: Colors.black87,
            ),
          ),
        ),
      ],
    );
  }
}
