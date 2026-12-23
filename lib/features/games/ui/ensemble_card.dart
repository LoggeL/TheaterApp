import 'dart:math';

import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../app/theme/stage_tokens.dart';
import '../../../core/app_controller.dart';
import '../data/wardrobe_api.dart';
import 'runner/celebration.dart';
import 'runner/menu_parts.dart';
import 'stage_runner_art.dart';
import 'stage_runner_look.dart' show shineColors;
import 'wardrobe_cards.dart';

/// "Ensemble-Strecke": the metres of all players together, the way to the
/// next milestone and what it unlocks for everybody. The content of a section
/// that names it, so without a card or a title of its own.
class EnsembleCard extends StatelessWidget {
  const EnsembleCard({
    super.key,
    required this.wardrobe,
    required this.controller,
    this.art,
    this.onOpen,
    this.onReward,
  });
  final Wardrobe wardrobe;
  final AppController controller;
  final RunnerArt? art;

  /// Opens an Ensemble-Kiste.
  final VoidCallback? onOpen;

  /// Shows a reward's card.
  final ValueChanged<WardrobeItem>? onReward;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = wardrobe.ensemble!;
    final next = e.next;
    final reward = next.rewardId == null
        ? null
        : wardrobe.catalog.item(next.rewardId!);
    final quiet = StageText.note.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final picture = next.hidden
        ? const EnsembleSurprise(width: 72, height: 92)
        : reward != null
        ? SizedBox(
            width: 72,
            height: 92,
            child: WardrobeCard(
              item: reward,
              wardrobe: wardrobe,
              controller: controller,
              art: art,
              small: true,
              onTap: onReward == null ? null : () => onReward!(reward),
            ),
          )
        : const SizedBox(
            width: 72,
            height: 72,
            child: Icon(Icons.inventory_2, size: 48, color: Color(0xFFB07A45)),
          );
    final goal = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Bei ${kmText(next.meters)} für alle:', style: StageText.button),
        Text(
          next.hidden
              ? 'Eine Überraschung + 1 Ensemble-Kiste für jede:n'
              : reward == null
              ? '1 Ensemble-Kiste für jede:n'
              : '${reward.kind.singular} „${reward.name}“ + 1 Ensemble-Kiste für jede:n',
          key: const ValueKey('ensemble-next-reward'),
        ),
        if (next.hidden)
          Text(
            'Was es ist, zeigt sich erst, wenn ihr dort seid.',
            style: quiet,
          ),
        if (next.note != null)
          Text(
            next.note!,
            style: quiet.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        if (reward != null && !next.ready)
          Text('Belohnung wird vorbereitet', style: quiet),
      ],
    );
    return Column(
      key: const ValueKey('ensemble-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: StageSpace.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    kmText(e.meters),
                    key: const ValueKey('ensemble-total'),
                    style: StageText.section.copyWith(
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  Text('gemeinsam: alle Läufe aller Spieler', style: quiet),
                ],
              ),
              const SizedBox(height: StageSpace.s),
              RunnerBar(e.fraction, height: 10),
              const SizedBox(height: StageSpace.xs),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: StageSpace.s,
                  children: [
                    Text(kmText((e.previousKm * 1000).round()), style: quiet),
                    Text(kmText(next.meters), style: quiet),
                  ],
                ),
              ),
              const SizedBox(height: StageSpace.s),
              Text(
                next.hidden
                    ? 'noch ${kmText(e.remaining)} bis zur nächsten Überraschung'
                    : 'noch ${kmText(e.remaining)} bis ${next.name}',
                key: const ValueKey('ensemble-next'),
                style: StageText.rowStrong,
              ),
              const SizedBox(height: StageSpace.m),
              // Beside the picture large text would break within its words.
              if (StageText.isLarge(context)) ...[
                picture,
                const SizedBox(height: StageSpace.s),
                goal,
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    picture,
                    const SizedBox(width: StageSpace.m),
                    Expanded(child: goal),
                  ],
                ),
              const SizedBox(height: StageSpace.m),
              Text(
                e.sectionOwn > 0
                    ? 'Dein Beitrag in diesem Abschnitt: ${kmText(e.sectionOwn)} · ${_players(e.sectionPlayers)}'
                    : e.sectionPlayers == 0
                    ? 'Neuer Abschnitt – lauf als Erste:r los!'
                    : 'In diesem Abschnitt: ${_players(e.sectionPlayers)} – lauf mit!',
                key: const ValueKey('ensemble-section'),
                style: quiet,
              ),
              const SizedBox(height: 2),
              Text(
                'Jedes aktive Mitglied erhält die Ensemble-Kiste bei jedem Ziel – auch ohne eigenen Beitrag im Abschnitt.',
                key: const ValueKey('ensemble-eligibility-note'),
                style: quiet,
              ),
              const SizedBox(height: StageSpace.s),
            ],
          ),
        ),
        if (e.crates > 0)
          MenuRow(
            key: const ValueKey('ensemble-open'),
            icon: Icons.inventory_2_outlined,
            strong: true,
            title: e.crates == 1
                ? 'Ensemble-Kiste bereit'
                : '${e.crates} Ensemble-Kisten bereit',
            value: 'Öffnen',
            accent: true,
            onTap: onOpen,
          ),
        ExpansionTile(
          // Its own PageStorageKey: without one the tile stores its
          // open state (a bool) under the id of the wardrobe's
          // scroll view, which keeps its offset (a double) there; back
          // from the Statistik tab either read failed and the card
          // turned into an error box (a white block in release).
          key: const PageStorageKey('ensemble-goals'),
          shape: const Border(),
          collapsedShape: const Border(),
          childrenPadding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
          title: const Text('Alle Ziele', style: StageText.row),
          children: [for (final m in e.milestones) _goalTile(context, m)],
        ),
      ],
    );
  }

  Widget _goalTile(BuildContext context, EnsembleMilestone m) {
    final rewardItem = !m.hidden && m.reached && m.rewardId != null
        ? wardrobe.catalog.item(m.rewardId!)
        : null;
    final canOpen = rewardItem != null && onReward != null;
    final Widget leading;
    if (rewardItem != null) {
      leading = SizedBox(
        width: 36,
        height: 36,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: DecoratedBox(
            decoration: const BoxDecoration(color: wardrobeInk),
            child: Stack(
              fit: StackFit.expand,
              children: [
                WardrobeItemArt(
                  item: rewardItem,
                  controller: controller,
                  art: art,
                  small: true,
                ),
                const Positioned(
                  right: 1,
                  bottom: 1,
                  child: Icon(
                    Icons.check_circle,
                    size: 13,
                    color: StageTheme.green,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else {
      leading = Icon(
        m.reached
            ? Icons.check_circle
            : m.hidden
            ? Icons.help_outline
            : Icons.flag_outlined,
        color: m.reached ? StageTheme.green : null,
      );
    }
    return ListTile(
      key: ValueKey('ensemble-goal-${m.km}'),
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: leading,
      title: Text('${kmText(m.meters)} · ${m.name}'),
      subtitle: _goalNote(m) == null ? null : Text(_goalNote(m)!),
      trailing: canOpen
          ? Icon(Icons.chevron_right, color: Theme.of(context).hintColor)
          : null,
      onTap: canOpen ? () => onReward!(rewardItem) : null,
    );
  }

  static String _players(int n) =>
      n == 1 ? '1 Mitspieler:in' : '$n Mitspielende';

  /// The line under a goal: a surprise, what it unlocked, or its note.
  String? _goalNote(EnsembleMilestone m) {
    if (m.hidden) {
      return m.reached
          ? 'Ziel erreicht · Überraschung wird später freigeschaltet'
          : 'Überraschung + Ensemble-Kiste';
    }
    final unlocked = m.rewardId == null
        ? null
        : wardrobe.catalog.item(m.rewardId!);
    final kind = unlocked?.kind ?? m.rewardKind;
    final reachedDate = m.reachedAt == null
        ? null
        : 'erreicht am ${m.reachedAt!.day.toString().padLeft(2, '0')}.${m.reachedAt!.month.toString().padLeft(2, '0')}.${m.reachedAt!.year}';
    return [
      ?m.note,
      if (m.reached && m.rewardId != null)
        m.ready
            ? kind == null
                  ? 'Für alle freigeschaltet'
                  : '${kind.singular} · für alle freigeschaltet'
            : 'Belohnung wird vorbereitet',
      ?reachedDate,
    ].join(' · ').nullIfEmpty;
  }
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}

/// The Ensemble-Strecke for the Bühnenlauf menu: how far it is to the next
/// goal of all players, in words and as a bar. A run's reply ([run]) is newer
/// than the wardrobe's [ensemble] and wins. The full card with every goal
/// lives in the wardrobe ([onOpen]).
class EnsembleStrip extends StatelessWidget {
  const EnsembleStrip({
    super.key,
    required this.ensemble,
    this.run,
    this.onOpen,
  });
  final EnsembleProgress ensemble;
  final EnsembleRun? run;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final meters = run?.meters ?? ensemble.meters;
    final next = run?.next ?? ensemble.next;
    final left = kmText(max(0, next.meters - meters));
    final crates = ensemble.crates;
    return MenuRow(
      key: const ValueKey('ensemble-strip'),
      icon: Icons.groups_outlined,
      titleKey: const ValueKey('ensemble-strip-next'),
      title: next.hidden
          ? 'Ensemble: noch $left bis zur nächsten Überraschung'
          : next.rewardId == null
          ? 'Ensemble: noch $left bis zur Kiste'
          : 'Ensemble: noch $left bis ${next.name}',
      note: crates == 0
          ? null
          : crates == 1
          ? '1 Ensemble-Kiste wartet'
          : '$crates Ensemble-Kisten warten',
      onTap: onOpen,
      below: Padding(
        padding: const EdgeInsets.fromLTRB(
          MenuBlock.textEdge,
          2,
          StageSpace.l,
          StageSpace.m,
        ),
        child: RunnerBar(
          ensemble.fractionTo(next, meters),
          key: const ValueKey('ensemble-strip-bar'),
        ),
      ),
    );
  }
}

/// A reward that is still a surprise: a closed curtain with a question
/// mark, never its name or picture.
class EnsembleSurprise extends StatelessWidget {
  const EnsembleSurprise({super.key, this.width = 72, this.height = 92});
  final double width, height;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Überraschung, noch verborgen',
    child: SizedBox(
      key: const ValueKey('ensemble-surprise'),
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: CustomPaint(
          painter: const CurtainPainter(),
          child: Center(
            child: Text(
              '?',
              style: TextStyle(
                color: const Color(0xFFFFE7A3),
                fontSize: height * .38,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A stage curtain in folds; [open] from 0 (closed) to 1 pulls both halves
/// aside, for the reveal. Passing [progress] drives the opening directly on
/// repaint without rebuilding widgets.
class CurtainPainter extends CustomPainter {
  const CurtainPainter({this.open = 0, this.progress})
    : super(repaint: progress);
  final double open;
  final Animation<double>? progress;

  static const _folds = 3, _strips = 6;

  /// The strips of a half from its outer edge to the middle of the stage: the
  /// folds go from dark to light and back, and all of it darkens inwards.
  /// Plain strips: a gradient would make WebKit translate a shader just
  /// before the curtain opens.
  static final _tones = [
    for (var i = 0; i < _folds * _strips; i++)
      Paint()
        ..isAntiAlias = false
        ..color = Color.lerp(
          Color.lerp(
            const Color(0xFF5A0F18),
            const Color(0xFFB3263A),
            1 - ((i % _strips + .5) / _strips * 2 - 1).abs(),
          ),
          const Color(0xFF000000),
          i / (_folds * _strips - 1) / 3,
        )!,
  ];
  static final _fringePaint = Paint()..color = const Color(0xFFE4AE39);

  @override
  void paint(Canvas canvas, Size size) {
    final openValue = progress == null
        ? open
        : Curves.easeInOut.transform((progress!.value / .6).clamp(0.0, 1.0));
    if (openValue >= 1) return;
    final half = size.width / 2, shift = half * openValue;
    final width = half / _tones.length;
    for (var i = 0; i < _tones.length; i++) {
      // Both halves slide out at their edge, so no clip is needed.
      final from = max(0.0, i * width - shift), to = (i + 1) * width - shift;
      if (to <= 0) continue;
      canvas
        ..drawRect(Rect.fromLTRB(from, 0, to, size.height), _tones[i])
        ..drawRect(
          Rect.fromLTRB(size.width - to, 0, size.width - from, size.height),
          _tones[i],
        );
    }
    // The gold fringe on top.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height * .07),
      _fringePaint,
    );
  }

  @override
  bool shouldRepaint(CurtainPainter old) =>
      old.open != open || old.progress != progress;
}

/// The celebration of reached milestones, shown once when the wardrobe opens
/// after them: one curtain after the other, each with what it unlocked. Pops
/// `true` to open an Ensemble-Kiste right away.
class EnsembleCelebration extends StatefulWidget {
  const EnsembleCelebration({
    super.key,
    required this.reached,
    required this.wardrobe,
    required this.controller,
    this.art,
  });
  final List<EnsembleMilestone> reached;
  final Wardrobe wardrobe;
  final AppController controller;
  final RunnerArt? art;

  @override
  State<EnsembleCelebration> createState() => _EnsembleCelebrationState();
}

class _EnsembleCelebrationState extends State<EnsembleCelebration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  bool _started = false;

  /// The milestones that unlocked something, and which one is shown.
  late final _rewards = [
    for (final m in widget.reached)
      if (m.rewardId != null)
        if (widget.wardrobe.catalog.item(m.rewardId!) case final item?)
          (m, item),
  ];
  int _step = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _raise();
  }

  void _raise() {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _burst.value = 1;
    } else {
      _burst.forward(from: 0);
    }
  }

  void _next() {
    setState(() => _step++);
    _raise();
  }

  @override
  void dispose() {
    _burst.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final crates = widget.wardrobe.ensemble?.crates ?? 0;
    final more = _step + 1 < _rewards.length;
    final shown = _rewards.isEmpty ? null : _rewards[_step];
    final reached = more || widget.reached.isEmpty
        ? shown?.$1
        : widget.reached.last;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    void leave({bool open = false}) => Navigator.pop(context, open);
    return CelebrationDialog(
      key: const ValueKey('ensemble-celebration'),
      burst: _burst,
      glints: shineColors,
      primary: more
          ? CelebrationAction(
              key: const ValueKey('celebration-next'),
              label: 'Weiter (${_step + 1} von ${_rewards.length})',
              onPressed: _next,
            )
          : crates > 0
          ? CelebrationAction(
              key: const ValueKey('celebration-open'),
              label: 'Kiste öffnen',
              onPressed: () => leave(open: true),
            )
          : CelebrationAction(
              key: const ValueKey('celebration-close'),
              label: 'Weiter',
              onPressed: leave,
            ),
      secondary: more
          ? CelebrationAction(
              key: const ValueKey('celebration-skip'),
              label: 'Alle überspringen',
              onPressed: leave,
            )
          : crates > 0
          ? CelebrationAction(
              key: const ValueKey('celebration-close'),
              label: 'Weiter',
              onPressed: leave,
            )
          : null,
      children: [
        CelebrationTitle(
          'Ensemble-Ziel erreicht!',
          over: reached == null
              ? null
              : 'Gemeinsam ${kmText(reached.meters)} gelaufen',
        ),
        if (shown case (final m, final item)) ...[
          const SizedBox(height: StageSpace.l),
          Center(
            child: SizedBox(
              width: 96,
              height: 120,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  WardrobeCard(
                    // Each step shows its own picture from the start.
                    key: ValueKey(item.id),
                    item: item,
                    wardrobe: widget.wardrobe,
                    controller: widget.controller,
                    art: widget.art,
                    small: true,
                  ),
                  // The curtain opens on what was a surprise until now.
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
          ),
          const SizedBox(height: StageSpace.s),
          Text(
            'Freigeschaltet: ${item.kind.singular} „${item.name}“',
            key: ValueKey('ensemble-unlocked-${m.km}'),
            textAlign: TextAlign.center,
            style: StageText.rowStrong.copyWith(color: scheme.onSurface),
          ),
          Text(
            m.ready
                ? 'Für alle in der Garderobe'
                : 'Belohnung wird vorbereitet',
            textAlign: TextAlign.center,
            style: quiet,
          ),
        ],
        if (!more && crates > 0) ...[
          const SizedBox(height: StageSpace.m),
          Text(
            crates == 1
                ? 'Für dich wartet 1 Ensemble-Kiste.'
                : 'Für dich warten $crates Ensemble-Kisten.',
            textAlign: TextAlign.center,
            style: StageText.button.copyWith(color: scheme.onSurface),
          ),
        ],
      ],
    );
  }
}
