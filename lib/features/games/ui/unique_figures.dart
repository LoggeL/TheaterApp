import 'package:flutter/material.dart';

import '../../../app/theme/stage_tokens.dart';
import '../../../core/app_controller.dart';
import '../data/wardrobe_api.dart';
import 'ensemble_card.dart' show CurtainPainter;
import 'runner/celebration.dart';
import 'stage_runner_art.dart';
import 'wardrobe_cards.dart';

export '../domain/wardrobe_filter.dart' show uniqueCards;

/// The celebration of newly unlocked unique figures, like the one of an
/// ensemble goal: glints, the curtain opens on the card. Pops `true` to wear
/// the (last) figure.
class UniqueCelebration extends StatefulWidget {
  const UniqueCelebration({
    super.key,
    required this.items,
    required this.wardrobe,
    required this.controller,
    this.art,
  });
  final List<WardrobeItem> items;
  final Wardrobe wardrobe;
  final AppController controller;
  final RunnerArt? art;

  @override
  State<UniqueCelebration> createState() => _UniqueCelebrationState();
}

class _UniqueCelebrationState extends State<UniqueCelebration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _burst.value = 1;
    } else {
      _burst.forward();
    }
  }

  @override
  void dispose() {
    _burst.dispose();
    super.dispose();
  }

  /// What collected it, below its name.
  String _source(WardrobeItem item) {
    final plays = widget.wardrobe.uniqueFigures?.plays ?? const [];
    return switch (plays.where((p) => p.itemId == item.id).firstOrNull) {
      final p? when p.itemSet && p.have < p.total =>
        'Über die Tagesmissionen freigeschaltet',
      final p? when p.itemSet =>
        'Alle ${p.total} ${p.itemNoun!.many} gesammelt',
      final p? when p.allTechnicians => 'Alle ${p.total} Techniker gesammelt',
      final p? => 'Alle ${p.total} Rollen aus ${p.play} gesammelt',
      null => 'Alle Rollen des Stücks gesammelt',
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    return CelebrationDialog(
      key: const ValueKey('unique-celebration'),
      burst: _burst,
      glints: holoColors,
      primary: CelebrationAction(
        key: const ValueKey('unique-wear'),
        label: 'Anlegen',
        onPressed: () => Navigator.pop(context, true),
      ),
      secondary: CelebrationAction(
        key: const ValueKey('celebration-close'),
        label: 'Weiter',
        onPressed: () => Navigator.pop(context, false),
      ),
      children: [
        CelebrationTitle(
          widget.items.length == 1
              ? 'Unique-Figur freigeschaltet!'
              : 'Unique-Figuren freigeschaltet!',
        ),
        const SizedBox(height: StageSpace.l),
        Wrap(
          spacing: StageSpace.m,
          runSpacing: StageSpace.m,
          alignment: WrapAlignment.center,
          children: [
            for (final item in widget.items)
              SizedBox(
                width: 200,
                child: Column(
                  children: [
                    SizedBox(
                      width: 96,
                      height: 130,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          WardrobeCard(
                            item: item,
                            wardrobe: widget.wardrobe,
                            controller: widget.controller,
                            art: widget.art,
                            small: true,
                            animateShine: true,
                          ),
                          // The curtain opens on what was a secret until now.
                          IgnorePointer(
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: CurtainPainter(progress: _burst),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: StageSpace.s),
                    Text(
                      item.name,
                      key: ValueKey('unique-unlocked-${item.id}'),
                      textAlign: TextAlign.center,
                      style: StageText.rowStrong.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                    Text(
                      _source(item),
                      textAlign: TextAlign.center,
                      style: quiet,
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: StageSpace.m),
        Text(
          widget.items.length == 1
              ? 'Sie gehört jetzt dir: kein Glanz nötig, sie ist einzigartig.'
              : 'Sie gehören jetzt dir: kein Glanz nötig, sie sind einzigartig.',
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
