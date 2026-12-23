import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../events/admin/event_editor_screen.dart';
import '../../events/domain/event_dates.dart';
import '../../events/domain/rsvp_status.dart';
import '../../events/ui/event_detail_screen.dart';
import '../../rehearsal/data/response_groups.dart';
import '../../rehearsal/ui/attendance_screen.dart';
import '../../rehearsal/ui/event_line.dart';
import '../../rehearsal/ui/responses_screen.dart';
import '../../rehearsal/ui/scene_planner_screen.dart';
import '../domain/admin_digest.dart';

/// The dark card of the hub: the next event, how its invitees answered and
/// what the leaders do next. Days ahead that is the answers, from shortly
/// before the start on recording who is there.
class NextEventCard extends StatelessWidget {
  const NextEventCard({
    super.key,
    required this.controller,
    required this.digest,
  });
  final AppController controller;
  final AdminDigest digest;

  @override
  Widget build(BuildContext context) {
    final event = digest.next, groups = digest.groups;
    if (event == null || groups == null) {
      return SpotlightCard(
        title: 'Kein Termin geplant',
        child: _CardButton(
          'Termin anlegen',
          primary: true,
          onTap: () =>
              openPage(context, EventEditorScreen(controller: controller)),
        ),
      );
    }
    void open(Widget screen) => openPage(context, screen);
    void responses([String? filter]) => open(
      ResponsesAdminScreen(
        controller: controller,
        event: event,
        initialFilter: filter,
      ),
    );
    void scenes() =>
        open(ScenePlannerScreen(controller: controller, event: event));
    void details() =>
        open(EventDetailScreen(controller: controller, eventId: event.id));
    final ahead = digest.phase == EventPhase.ahead;
    return LayoutBuilder(
      builder: (context, constraints) => SpotlightCard(
        eyebrow: switch (digest.phase) {
          EventPhase.running => 'Läuft gerade',
          // Three hours ahead can still be the evening before.
          EventPhase.today when eventOnDay(event, controller.now) => 'Heute',
          _ => 'Nächster Termin',
        },
        title: event.title,
        titleStyle: WholeWords.fit(
          context,
          // Beside the title: the card's padding and the chevron.
          constraints.maxWidth - StageSpace.l - StageSpace.m - 24,
          event.title,
          StageText.spotlight,
        ),
        subtitle: [
          eventMomentLong(event, controller.now),
          if (event.place.isNotEmpty) event.place,
        ].join('\n'),
        onTap: details,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Numbers(event: event, groups: groups, onTap: responses),
            // Nobody has to look at it, but "38 dabei" are not 38 answers.
            if (groups.automatic.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: StageSpace.xs),
                child: Text(
                  'davon ${groups.automatic.length} automatisch dabei',
                  style: StageText.note.copyWith(color: SpotlightCard.muted),
                ),
              ),
            const SizedBox(height: StageSpace.m),
            if (ahead)
              _ButtonPair(
                _CardButton('Rückmeldungen', primary: true, onTap: responses),
                plansScenes(event)
                    ? _CardButton('Szenen planen', onTap: scenes)
                    : _CardButton('Termin ansehen', onTap: details),
              )
            else ...[
              _CardButton(
                'Anwesenheit erfassen',
                icon: Icons.fact_check_outlined,
                primary: true,
                onTap: () => open(
                  AttendanceEditorScreen(controller: controller, event: event),
                ),
              ),
              const SizedBox(height: StageSpace.s),
              _ButtonPair(
                _CardButton('Rückmeldungen', onTap: responses),
                plansScenes(event)
                    ? _CardButton('Szenen', onTap: scenes)
                    : _CardButton('Termin ansehen', onTap: details),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// How many said what; each number opens the people behind it.
class _Numbers extends StatelessWidget {
  const _Numbers({
    required this.event,
    required this.groups,
    required this.onTap,
  });
  final TheaterEvent event;
  final ResponseGroups groups;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    // Nobody owes an answer on auto-accepted events.
    final statuses = [
      for (final s in ResponseGroups.statuses)
        if (s != 'open' || !event.autoAccept) s,
    ];
    Widget number(String status) => _Number(
      groups.count(status),
      RsvpStatus.fromWire(status).label,
      loud: status == 'open' && groups.count(status) > 0,
      onTap: () => onTap(status),
    );
    Widget row(List<String> statuses) => Row(
      children: [
        for (final (i, s) in statuses.indexed) ...[
          if (i > 0) const SizedBox(width: StageSpace.s),
          Expanded(child: number(s)),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final cell =
            (constraints.maxWidth - (statuses.length - 1) * StageSpace.s) /
            statuses.length;
        if (WholeWords.labelsFit(context, cell - 2 * _Number.side, [
          for (final s in statuses) RsvpStatus.fromWire(s).label,
        ], StageText.small)) {
          return row(statuses);
        }
        return Column(
          children: [
            row(statuses.sublist(0, 2)),
            const SizedBox(height: StageSpace.s),
            row(statuses.sublist(2)),
          ],
        );
      },
    );
  }
}

class _Number extends StatelessWidget {
  const _Number(
    this.count,
    this.label, {
    required this.loud,
    required this.onTap,
  });
  final int count;
  final String label;

  /// Answers that are still missing stand out.
  final bool loud;
  final VoidCallback onTap;

  static const side = 10.0;

  @override
  Widget build(BuildContext context) {
    final color = loud ? StageTheme.ink : Colors.white;
    return Semantics(
      container: true,
      button: true,
      label: '$count $label',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: loud ? StageTheme.onInkAccent : const Color(0x1AFFFFFF),
        borderRadius: StageRadius.controlAll,
        child: InkWell(
          borderRadius: StageRadius.controlAll,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: side,
              vertical: StageSpace.s,
            ),
            child: WholeWords(
              texts: [(label, StageText.small)],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$count',
                    style: StageText.section.copyWith(color: color),
                  ),
                  Text(label, style: StageText.small.copyWith(color: color)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two buttons side by side, below each other where a label would wrap.
class _ButtonPair extends StatelessWidget {
  const _ButtonPair(this.first, this.second);
  final _CardButton first, second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        WholeWords.labelsFit(
          context,
          (constraints.maxWidth - StageSpace.s) / 2 - 2 * _CardButton.side,
          [first.label, second.label],
          StageText.button,
        )
        ? Row(
            children: [
              Expanded(child: first),
              const SizedBox(width: StageSpace.s),
              Expanded(child: second),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              first,
              const SizedBox(height: StageSpace.s),
              second,
            ],
          ),
  );
}

class _CardButton extends StatelessWidget {
  const _CardButton(
    this.label, {
    this.icon,
    this.primary = false,
    required this.onTap,
  });
  final String label;
  final IconData? icon;
  final bool primary;
  final VoidCallback onTap;

  static const side = StageSpace.m;

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.symmetric(horizontal: side, vertical: 12);
    final large = StageText.isLarge(context);
    final child = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null && !large) ...[
          Icon(icon, size: 20),
          const SizedBox(width: StageSpace.s),
        ],
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    );
    return WholeWords(
      texts: [(label, StageText.button)],
      inset: 2 * side + 2,
      child: primary
          ? FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: StageTheme.orangeDeep,
                foregroundColor: Colors.white,
                padding: padding,
              ),
              onPressed: onTap,
              child: child,
            )
          : OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: SpotlightCard.outline),
                padding: padding,
              ),
              onPressed: onTap,
              child: child,
            ),
    );
  }
}
