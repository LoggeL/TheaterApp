import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/widgets.dart';

/// Response and attendance counts of the last six months. Members see their
/// own numbers, admins see everyone alphabetically. Deliberately no ranking,
/// scores or colours: a timely decline is reliable behaviour.
class ParticipationScreen extends StatefulWidget {
  const ParticipationScreen({
    super.key,
    required this.controller,
    this.ensemble = false,
  });
  final AppController controller;

  /// Shows every active person instead of only the signed-in member.
  final bool ensemble;
  @override
  State<ParticipationScreen> createState() => _ParticipationScreenState();
}

class _ParticipationScreenState extends State<ParticipationScreen> {
  late Future<JsonMap> _data = _load();
  Future<JsonMap> _load() => widget.controller.remote('/participation');

  void _reload() => setState(() {
    _data = _load();
  });

  /// Pull to refresh keeps the current numbers visible until new ones arrive.
  Future<void> _refresh() async {
    try {
      final next = await _load();
      if (mounted) {
        setState(() {
          _data = Future.value(next);
        });
      }
    } catch (e) {
      if (mounted) showProblem(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.ensemble ? 'Teilnahme im Ensemble' : 'Meine Teilnahme',
      ),
      actions: [
        IconButton(
          tooltip: 'Aktualisieren',
          onPressed: _reload,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<JsonMap>(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (snapshot.hasError || data == null) {
          return PageList(
            children: [
              if (snapshot.hasError)
                LoadError(
                  title: 'Übersicht nicht geladen',
                  message: userMessage(snapshot.error!),
                  onRetry: _reload,
                )
              else
                const LoadingRows(),
            ],
          );
        }
        final since = dateValue(data['since']);
        final people = jsonList(data['people']).map(jsonMap).toList();
        final members = {for (final m in widget.controller.members) m.id: m};
        return PageSlivers(
          onRefresh: _refresh,
          slivers: (margin) => [
            SliverPadding(
              padding: margin,
              sliver: SliverToBoxAdapter(
                child: !widget.ensemble
                    ? _Summary(jsonMap(data['own']), since: since)
                    : people.isEmpty
                    ? const EmptyState(
                        icon: Icons.groups_outlined,
                        title: 'Keine aktiven Personen',
                        message: 'Aktive Personen im Ensemble erscheinen hier.',
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Summary(
                            _total(people),
                            since: since,
                            title: 'Ensemble gesamt',
                          ),
                          SectionHead('Personen', count: people.length),
                        ],
                      ),
              ),
            ),
            if (widget.ensemble)
              SliverRowSheet.builder(
                padding: margin,
                itemCount: people.length,
                itemBuilder: (context, i) => _person(people[i], members),
              ),
            SliverPadding(
              padding: margin + const EdgeInsets.only(top: StageSpace.s),
              sliver: SliverToBoxAdapter(
                child: PageNote(
                  widget.ensemble
                      ? 'Absagen zählen nie negativ. „Ohne Absage gefehlt“ zählt nur Termine, zu denen die Person schon ein App-Konto hatte. Jedes Mitglied sieht unter „Ich“ die eigenen Zahlen.'
                      : 'Absagen zählen nicht negativ – rechtzeitig absagen ist genau richtig, eine Begründung ist nicht nötig. Die Theaterleitung sieht dieselben Zahlen, es gibt keine Rangliste.',
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  /// One person in the admin list: the neutral line and two slim bars.
  Widget _person(JsonMap counts, Map<int, TheaterMember> members) {
    int n(String key) => intValue(counts[key]);
    final member = members[n('personId')];
    final name = textValue(counts['name']);
    final scheme = Theme.of(context).colorScheme;
    return SheetRow(
      leading: MemberAvatar(
        controller: widget.controller,
        avatarId: member?.avatarId,
        initials: member?.initials.isNotEmpty == true
            ? member!.initials
            : name.characters.take(1).toString().toUpperCase(),
      ),
      title: name,
      subtitle: participationLine(counts),
      below: n('answerable') > 0 || n('recorded') > 0
          ? Row(
              children: [
                Expanded(
                  child: _Bar(
                    label: 'Rückmeldung',
                    value: n('answered'),
                    of: n('answerable'),
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: StageSpace.l),
                Expanded(
                  child: _Bar(
                    label: 'Dabei',
                    value: n('attended'),
                    of: n('recorded'),
                    color: scheme.secondary,
                  ),
                ),
              ],
            )
          : null,
    );
  }

  JsonMap _total(List<JsonMap> people) => {
    for (final key in [
      'events',
      'answerable',
      'answered',
      'recorded',
      'attended',
      'missedAfterCommitment',
      'missedUnannounced',
    ])
      key: people.fold<int>(0, (sum, p) => sum + intValue(p[key])),
  };
}

/// One compact, neutral line per person for the admin list.
String participationLine(JsonMap p) {
  final parts = <String>[
    if (intValue(p['answerable']) > 0)
      'Rückmeldung ${intValue(p['answered'])} von ${intValue(p['answerable'])}',
    if (intValue(p['recorded']) > 0)
      'dabei ${intValue(p['attended'])} von ${intValue(p['recorded'])}',
    if (intValue(p['missedAfterCommitment']) > 0)
      '${intValue(p['missedAfterCommitment'])}× trotz Zusage gefehlt',
    if (intValue(p['missedUnannounced']) > 0)
      '${intValue(p['missedUnannounced'])}× ohne Absage gefehlt',
  ];
  return parts.isEmpty
      ? '${intValue(p['events']) == 1 ? '1 Termin' : '${intValue(p['events'])} Termine'}, noch nichts erfasst'
      : parts.join(' · ');
}

String _sinceLabel(DateTime? since) => since == null
    ? 'Verbindliche Termine der letzten sechs Monate'
    : 'Verbindliche Termine seit ${Fmt.dayMonthYear.format(since.toLocal())}';

/// Two rings and a few neutral facts; the ring colours are the app's own
/// accents, never a traffic light.
class _Summary extends StatelessWidget {
  const _Summary(this.counts, {this.since, this.title});
  final JsonMap counts;
  final DateTime? since;
  final String? title;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    int n(String key) => intValue(counts[key]);
    return RowSheet(
      children: [
        Padding(
          padding: const EdgeInsets.all(StageSpace.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title ?? 'Letzte sechs Monate', style: muted),
              Text(
                n('events') == 1 ? '1 Termin' : '${n('events')} Termine',
                style: StageText.detail.copyWith(color: scheme.onSurface),
              ),
              const SizedBox(height: StageSpace.xs),
              Text(
                '${_sinceLabel(since)}. Gesellige Termine zählen nicht mit.',
                style: muted,
              ),
              const SizedBox(height: StageSpace.xl),
              Wrap(
                spacing: StageSpace.xl,
                runSpacing: StageSpace.l,
                children: [
                  _Ring(
                    label: 'Rückmeldung gegeben',
                    value: n('answered'),
                    of: n('answerable'),
                    color: scheme.primary,
                  ),
                  _Ring(
                    label: 'Dabei gewesen',
                    value: n('attended'),
                    of: n('recorded'),
                    color: scheme.secondary,
                    empty: 'noch nicht erfasst',
                  ),
                ],
              ),
              if (n('recorded') == 0) ...[
                const SizedBox(height: StageSpace.l),
                Text(
                  'Für diesen Zeitraum wurde noch keine Anwesenheit erfasst.',
                  style: muted,
                ),
              ],
            ],
          ),
        ),
        if (n('recorded') > 0) ...[
          _fact(
            Icons.event_busy_outlined,
            'Trotz Zusage gefehlt',
            n('missedAfterCommitment'),
          ),
          _fact(
            Icons.help_outline,
            'Ohne Absage gefehlt',
            n('missedUnannounced'),
          ),
        ],
      ],
    );
  }

  Widget _fact(IconData icon, String label, int value) => SheetRow(
    icon: icon,
    title: label,
    trailing: Padding(
      padding: const EdgeInsetsDirectional.only(end: StageSpace.xs),
      child: Text('$value', style: StageText.section),
    ),
  );
}

class _Ring extends StatelessWidget {
  const _Ring({
    required this.label,
    required this.value,
    required this.of,
    required this.color,
    this.empty = 'keine offenen Termine',
  });
  final String label, empty;
  final int value, of;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final size = MediaQuery.textScalerOf(context).scale(84).clamp(84.0, 140.0);
    final large = StageText.isLarge(context);
    return Semantics(
      container: true,
      label: of == 0 ? '$label: $empty' : '$label: $value von $of',
      excludeSemantics: true,
      // Large text needs the width for itself.
      child: Flex(
        direction: large ? Axis.vertical : Axis.horizontal,
        crossAxisAlignment: large
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: size,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: of == 0 ? 0 : value / of,
                  strokeWidth: 8,
                  strokeAlign: CircularProgressIndicator.strokeAlignInside,
                  color: color,
                  backgroundColor: color.withValues(alpha: .14),
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        of == 0 ? '–' : '$value',
                        style: StageText.section.copyWith(
                          fontSize: 20,
                          color: color,
                        ),
                      ),
                      if (of > 0) Text('von $of', style: muted),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: StageSpace.m, height: StageSpace.s),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: StageText.row.copyWith(color: scheme.onSurface),
                ),
                if (of == 0) Text(empty, style: muted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.label,
    required this.value,
    required this.of,
    required this.color,
  });
  final String label;
  final int value, of;
  final Color color;
  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: of == 0 ? '$label: nicht erfasst' : '$label: $value von $of',
    excludeSemantics: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: StageText.small.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: StageSpace.xs),
        LinearProgressIndicator(
          value: of == 0 ? 0 : value / of,
          minHeight: 6,
          borderRadius: BorderRadius.circular(3),
          color: color,
          backgroundColor: color.withValues(alpha: .14),
        ),
      ],
    ),
  );
}
