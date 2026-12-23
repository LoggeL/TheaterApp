import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../casting/ui/production_overview_screen.dart';
import '../../me/ui/widgets/page_list.dart';
import '../../profile/ui/profile_screen.dart';
import '../data/website_profiles.dart';
import '../domain/website_profile.dart';

/// A short "about" page of one person: own profile picture, roles in the ensemble, a
/// self-written text and what they played, from the app and the public
/// website. Shows no contact data, responses or attendance.
class MemberProfileScreen extends StatefulWidget {
  const MemberProfileScreen({
    super.key,
    required this.controller,
    required this.personId,
  });
  final AppController controller;
  final int personId;
  @override
  State<MemberProfileScreen> createState() => _MemberProfileScreenState();
}

class _MemberProfileScreenState extends State<MemberProfileScreen> {
  late Future<List<WebsiteProfile>> _profiles;

  @override
  void initState() {
    super.initState();
    _profiles = WebsiteProfiles.load(widget.controller);
  }

  Future<void> _refresh() async {
    final next = WebsiteProfiles.load(widget.controller, refresh: true);
    setState(() => _profiles = next);
    await next.catchError((Object _) => const <WebsiteProfile>[]);
  }

  bool get _own => widget.controller.user?.personId == widget.personId;

  Future<void> _editOwn() =>
      openPage(context, ProfileScreen(controller: widget.controller));

  @override
  Widget build(BuildContext context) {
    final member = widget.controller.members
        .where((m) => m.active && m.id == widget.personId)
        .firstOrNull;
    if (member == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Profil')),
        body: const EmptyState(
          icon: Icons.person_off_outlined,
          title: 'Person nicht gefunden',
          message: 'Diese Person gehört nicht mehr zum Ensemble.',
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Profil'),
        actions: [
          if (_own)
            IconButton(
              tooltip: 'Profil bearbeiten',
              onPressed: _editOwn,
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: FutureBuilder<List<WebsiteProfile>>(
        future: _profiles,
        builder: (context, state) {
          final profiles =
              state.data ?? WebsiteProfiles.peek(widget.controller) ?? const [];
          final website = member.websiteHidden
              ? null
              : websiteProfileOf(profiles, member.id);
          final credits = mergeProfileCredits(
            personId: member.id,
            productionRecords: widget.controller.productionRecords,
            website: website,
          );
          return PageList(
            onRefresh: _refresh,
            children: [
              _header(context, member, website, credits.length),
              ..._season(website),
              ..._about(context, member),
              ..._credits(context, credits),
              ..._jobs(website),
              if (state.hasError && profiles.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: StageSpace.l),
                  child: NoticeBar(
                    'Die Angaben der Website sind gerade nicht erreichbar. '
                    'Zum erneuten Laden nach unten ziehen.',
                    icon: Icons.cloud_off_outlined,
                    tone: NoticeTone.neutral,
                  ),
                ),
              if (website != null) _source(context, website),
              if (_own && member.websiteHidden)
                const Padding(
                  padding: EdgeInsets.only(top: StageSpace.l),
                  child: PageNote(
                    'Du hast die Angaben der Website in deinem Profil '
                    'ausgeblendet.',
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _header(
    BuildContext context,
    TheaterMember member,
    WebsiteProfile? website,
    int count,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final note = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final roles = widget.controller.roleNames(member.roleIds);
    return Column(
      children: [
        // Only an own profile picture; website photos are not used.
        MemberAvatar(
          controller: widget.controller,
          avatarId: member.avatarId,
          initials: member.initials.isEmpty
              ? _initialsOf(member.name)
              : member.initials,
          radius: 48,
        ),
        const SizedBox(height: StageSpace.m),
        WholeText(
          member.name,
          textAlign: TextAlign.center,
          style: StageText.detail.copyWith(color: scheme.onSurface),
        ),
        if (roles.isNotEmpty)
          Text(roles, textAlign: TextAlign.center, style: note),
        if (count > 0 || website?.since != null)
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.m),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: StageSpace.s,
              runSpacing: StageSpace.s,
              children: [
                if (count > 0)
                  StatePill(
                    count == 1 ? '1 Produktion' : '$count Produktionen',
                    icon: Icons.theater_comedy_outlined,
                    color: scheme.primary,
                  ),
                if (website?.since != null)
                  StatePill(
                    'Dabei seit ${website!.since}',
                    icon: Icons.event_outlined,
                    color: scheme.onSurfaceVariant,
                  ),
              ],
            ),
          ),
      ],
    );
  }

  /// What the person plays this season, according to the website.
  List<Widget> _season(WebsiteProfile? website) {
    final current = website?.current;
    if (current == null) return const [];
    return [
      const SizedBox(height: StageSpace.l),
      RowSheet(
        children: [
          SheetRow(
            icon: Icons.theater_comedy_outlined,
            title: current.role,
            strong: true,
            subtitle: [
              current.year == null
                  ? 'Diese Saison'
                  : 'Diese Saison · ${current.year}',
              [current.title, ?current.location].join(' · '),
            ].join('\n'),
          ),
        ],
      ),
    ];
  }

  List<Widget> _about(BuildContext context, TheaterMember member) {
    final text = member.about.trim();
    if (text.isEmpty && !_own) return const [];
    return [
      const SectionHead('Über mich'),
      RowSheet(
        children: [
          Padding(
            padding: const EdgeInsets.all(StageSpace.l),
            child: text.isNotEmpty
                ? SelectableText(
                    text,
                    style: Theme.of(context).textTheme.bodyLarge,
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Noch kein Text. Erzähl dem Ensemble in ein paar Sätzen, '
                        'wer du bist und was du am Theater magst.',
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            vertical: StageSpace.s,
                          ),
                        ),
                        onPressed: _editOwn,
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Text schreiben'),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _credits(BuildContext context, List<ProfileCredit> credits) {
    final known = widget.controller.productions.map((p) => p.id).toSet();
    return [
      const SectionHead('Rollen und Mitwirkung'),
      if (credits.isEmpty)
        const EmptyRow('Noch keine Rollen eingetragen.')
      else
        RowSheet(
          children: [
            for (final credit in credits) _credit(context, credit, known),
          ],
        ),
    ];
  }

  Widget _credit(
    BuildContext context,
    ProfileCredit credit,
    Set<String> known,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final productionId = credit.productionId;
    final opens = productionId != null && known.contains(productionId);
    return SheetRow(
      key: ValueKey('profile-credit-${credit.title}'),
      leading: FittedBox(
        child: Text(
          credit.year?.toString() ?? 'Neu',
          style: StageText.rowStrong.copyWith(color: scheme.primary),
        ),
      ),
      title: credit.title,
      subtitle: [
        credit.duties.join(' · '),
        if (credit.location != null) credit.location!,
      ].join('\n'),
      onTap: opens
          ? () => openPage(
              context,
              ProductionOverviewScreen(
                controller: widget.controller,
                productionId: productionId,
              ),
            )
          : null,
    );
  }

  List<Widget> _jobs(WebsiteProfile? website) {
    final jobs = website?.jobs ?? const <WebsiteJob>[];
    if (jobs.isEmpty) return const [];
    return [
      const SectionHead('Hinter den Kulissen'),
      RowSheet(
        children: [
          for (final job in jobs)
            SheetRow(
              icon: Icons.handyman_outlined,
              title: job.job,
              subtitle: job.description.isEmpty ? null : job.description,
            ),
        ],
      ),
    ];
  }

  Widget _source(BuildContext context, WebsiteProfile website) {
    final uri = website.url == null ? null : Uri.tryParse(website.url!);
    return Padding(
      padding: const EdgeInsets.only(top: StageSpace.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageNote(
            'Rollen und Aufgaben stammen von der öffentlichen Website '
            'kolpingtheater-ramsen.de.${_own ? ' Du kannst sie unter „Profil bearbeiten“ in der App ausblenden.' : ''}',
          ),
          if (uri != null)
            TextButton.icon(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 2,
                  vertical: StageSpace.s,
                ),
              ),
              onPressed: () async {
                final opened = await launchUrl(
                  uri,
                  mode: LaunchMode.externalApplication,
                );
                if (!opened && context.mounted) {
                  showProblem(
                    context,
                    'Der Link konnte nicht geöffnet werden.',
                  );
                }
              },
              icon: const Icon(Icons.open_in_new),
              label: const Text('Profil auf der Website'),
            ),
        ],
      ),
    );
  }
}

String _initialsOf(String name) => name
    .trim()
    .split(RegExp(r'\s+'))
    .where((e) => e.isNotEmpty)
    .take(2)
    .map((e) => e[0])
    .join()
    .toUpperCase();
