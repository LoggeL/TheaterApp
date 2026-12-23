import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/content_width.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../ensemble/ui/member_profile_screen.dart';
import '../../galleries/ui/gallery_screen.dart';
import '../../scripts/ui/line_learning_screen.dart';
import '../../scripts/ui/script_reader_screen.dart';
import '../domain/casting.dart';
import 'casting_screen.dart';

/// Read-only page of one production for everyone in the ensemble: title,
/// premiere, who plays which role, direction and team, with links to the
/// people's profiles, the script and the production's photo albums.
/// Archived productions open as well. Admins can switch to the editor.
class ProductionOverviewScreen extends StatefulWidget {
  const ProductionOverviewScreen({
    super.key,
    required this.controller,
    required this.productionId,
  });
  final AppController controller;
  final String productionId;
  @override
  State<ProductionOverviewScreen> createState() =>
      _ProductionOverviewScreenState();
}

class _ProductionOverviewScreenState extends State<ProductionOverviewScreen> {
  // Albums linked to this production; null in the demo or without access.
  Future<List<JsonMap>>? _galleries;

  AppController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    if (!_controller.isDemo && _controller.hasAccess) {
      _galleries = _controller
          .remote('/galleries')
          .then(
            (data) => jsonList(data['galleries'])
                .map(jsonMap)
                .where((g) => g['productionId'] == widget.productionId)
                .toList(),
          );
    }
  }

  JsonMap? get _record => _controller.productionRecords
      .where((p) => p['id'] == widget.productionId)
      .firstOrNull;

  TheaterMember? _member(int id) => _controller.memberById(id);

  // Cast and role order, read once per change of the data or the script.
  _View? _view;
  (int, ScriptDocument?)? _viewFor;

  _View? _currentView() {
    final key = (
      _controller.dataVersion,
      _controller.scripts[widget.productionId],
    );
    if (_viewFor == key) return _view;
    _viewFor = key;
    final record = _record;
    if (record == null) return _view = null;
    final cast = ProductionCast.fromRecord(record);
    final activeIds = {
      for (final m in _controller.members)
        if (m.active) m.id,
    };
    cast.casting.removeWhere((_, id) => !activeIds.contains(id));
    cast.directors.removeWhere((id) => !activeIds.contains(id));
    cast.team.removeWhere((id) => !activeIds.contains(id));
    return _view = (
      cast: cast,
      production: Production.fromJson(record),
      roles: rolesByImportance(cast.roles, roleLineCounts(key.$2)),
    );
  }

  String _name(int id) => _member(id)?.name ?? 'Unbekannte Person';

  Widget _avatar(int id) {
    final member = _member(id);
    return MemberAvatar(
      controller: _controller,
      avatarId: member?.avatarId,
      initials: member?.initials.isNotEmpty == true
          ? member!.initials
          : (member?.name.isNotEmpty == true ? member!.name[0] : '?'),
    );
  }

  void _openProfile(int id) => openPage(
    context,
    MemberProfileScreen(controller: _controller, personId: id),
  );

  void _openScript() => openPage(
    context,
    ScriptReaderScreen(
      controller: _controller,
      productionId: widget.productionId,
    ),
  );

  void _openLearning() => openPage(
    context,
    LineLearningScreen(
      controller: _controller,
      productionId: widget.productionId,
    ),
  );

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: _controller,
    builder: (context, _) {
      final view = _currentView();
      final admin = _controller.user?.isAdmin == true;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Produktion'),
          actions: [
            if (admin && view != null)
              IconButton(
                key: const ValueKey('production-overview-edit'),
                tooltip: 'Besetzung bearbeiten',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => openPage(
                  context,
                  CastingScreen(
                    controller: _controller,
                    productionId: widget.productionId,
                  ),
                ),
              ),
          ],
        ),
        body: view == null
            ? const Center(
                child: SingleChildScrollView(
                  child: EmptyState(
                    icon: Icons.theater_comedy_outlined,
                    title: 'Produktion nicht verfügbar',
                    message: 'Diese Produktion gibt es nicht mehr.',
                  ),
                ),
              )
            : _content(context, view),
      );
    },
  );

  Widget _content(BuildContext context, _View view) {
    final cast = view.cast, production = view.production, roles = view.roles;
    final me = _controller.user?.personId;
    final hasScript =
        production.revision.isNotEmpty ||
        production.roles.isNotEmpty ||
        _controller.scripts.containsKey(cast.id);
    final nobody =
        cast.roles.isEmpty && cast.directors.isEmpty && cast.team.isEmpty;
    return RefreshIndicator(
      onRefresh: () => refreshWithFeedback(context, _controller),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: pagePadding(
              context,
              top: StageSpace.s,
              bottom: StageSpace.xxl + MediaQuery.paddingOf(context).bottom,
            ),
            sliver: SliverMainAxisGroup(
              slivers: [
                _box(_header(context, production, cast)),
                if (me != null && cast.dutiesOf(me).isNotEmpty)
                  _box(_mine(context, cast, me, hasScript)),
                if (nobody || cast.awaitsRoles)
                  _box(
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.l),
                      child: EmptyRow(
                        cast.awaitsRoles
                            ? 'Das Drehbuch wird gerade geschrieben. Die Rollen '
                                  'stehen hier, sobald es veröffentlicht ist.'
                            : 'Für diese Produktion ist noch niemand '
                                  'eingetragen.',
                      ),
                    ),
                  ),
                if (roles.isNotEmpty) ...[
                  _box(const SectionHead('Besetzung')),
                  SliverRowSheet.builder(
                    itemCount: roles.length,
                    itemBuilder: (context, i) =>
                        _roleRow(context, cast, roles[i]),
                  ),
                ],
                if (cast.directors.isNotEmpty) ...[
                  _box(const SectionHead('Regie')),
                  SliverRowSheet.builder(
                    itemCount: cast.directors.length,
                    itemBuilder: (_, i) => _personRow(
                      key: ValueKey(
                        'production-overview-director-${cast.directors[i]}',
                      ),
                      personId: cast.directors[i],
                      subtitle: 'Regie',
                    ),
                  ),
                ],
                if (cast.team.isNotEmpty) ...[
                  _box(const SectionHead('Team')),
                  SliverRowSheet.builder(
                    itemCount: cast.team.length,
                    itemBuilder: (_, i) => _personRow(
                      key: ValueKey('production-overview-team-${cast.team[i]}'),
                      personId: cast.team[i],
                      subtitle: cast.functions[cast.team[i]] ?? 'Team',
                    ),
                  ),
                ],
                _box(_links(hasScript)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget _box(Widget child) => SliverToBoxAdapter(child: child);

  Widget _header(
    BuildContext context,
    Production production,
    ProductionCast cast,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final premiere = production.premiereAt;
    final open = cast.roles.length - cast.castCount;
    return RowSheet(
      leading: false,
      children: [
        Padding(
          padding: const EdgeInsets.all(StageSpace.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              WholeText(
                production.title,
                key: const ValueKey('production-overview-title'),
                style: Theme.of(context).textTheme.headlineSmall!,
              ),
              if (production.subtitle.isNotEmpty) ...[
                const SizedBox(height: StageSpace.xs),
                Text(production.subtitle),
              ],
              if (premiere != null ||
                  cast.roles.isNotEmpty ||
                  production.archived) ...[
                const SizedBox(height: StageSpace.m),
                Wrap(
                  spacing: StageSpace.s,
                  runSpacing: StageSpace.s,
                  children: [
                    if (premiere != null)
                      StatePill(
                        'Premiere: ${Fmt.dayMonthYear.format(premiere.toLocal())}',
                        key: const ValueKey('production-overview-premiere'),
                        color: scheme.primary,
                        icon: Icons.celebration_outlined,
                      ),
                    if (cast.roles.isNotEmpty)
                      StatePill(
                        Fmt.count(cast.roles.length, 'Rolle', 'Rollen'),
                        color: scheme.secondary,
                        icon: Icons.theater_comedy_outlined,
                      ),
                    if (open > 0)
                      StatePill(
                        '$open noch offen',
                        color: scheme.onSurfaceVariant,
                        icon: Icons.person_search_outlined,
                      ),
                    if (production.archived)
                      StatePill(
                        'Archiviert',
                        color: scheme.onSurfaceVariant,
                        icon: Icons.inventory_2_outlined,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// What the signed-in person does here, with the way to the script.
  Widget _mine(
    BuildContext context,
    ProductionCast cast,
    int me,
    bool hasScript,
  ) {
    final roles = cast.rolesOf(me).map((r) => r.name).toList();
    final other = cast.dutiesOf(me).skip(roles.length).toList();
    return Padding(
      padding: const EdgeInsets.only(top: StageSpace.m),
      child: RowSheet(
        key: const ValueKey('production-overview-mine'),
        leading: false,
        color: StageTheme.selectedTint(Theme.of(context).brightness),
        children: [
          Padding(
            padding: const EdgeInsets.all(StageSpace.l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(switch (roles.length) {
                  0 => 'Deine Aufgabe: ${other.join(' · ')}',
                  1 => 'Deine Rolle: ${roles.single}',
                  _ => 'Deine Rollen: ${roles.join(', ')}',
                }, style: StageText.section),
                if (roles.isNotEmpty && other.isNotEmpty) ...[
                  const SizedBox(height: StageSpace.xs),
                  Text(other.join(' · ')),
                ],
                if (roles.isNotEmpty && hasScript) ...[
                  const SizedBox(height: StageSpace.m),
                  Wrap(
                    spacing: StageSpace.s,
                    runSpacing: StageSpace.s,
                    children: [
                      FilledButton.icon(
                        key: const ValueKey('production-overview-learn'),
                        onPressed: _openLearning,
                        icon: const Icon(Icons.record_voice_over_outlined),
                        label: const Text('Text lernen'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('production-overview-open-script'),
                        onPressed: _openScript,
                        icon: const Icon(Icons.menu_book_outlined),
                        label: const Text('Drehbuch öffnen'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The name as others see it, marked for the signed-in person.
  String _shownName(int id) =>
      id == _controller.user?.personId ? '${_name(id)} (du)' : _name(id);

  Widget _roleRow(BuildContext context, ProductionCast cast, ScriptRole role) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final personId = cast.personFor(role.id);
    // A person with several roles (e.g. a double role) names the others.
    final also = [
      if (personId != null)
        for (final r in cast.rolesOf(personId))
          if (r.id != role.id) r.name,
    ];
    return SheetRow(
      key: ValueKey('production-overview-role-${role.id}'),
      leading: personId == null
          ? IconBlock(Icons.person_outline, color: muted)
          : _avatar(personId),
      title: role.name.isEmpty ? role.id : role.name,
      strong: true,
      subtitleWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            personId == null ? 'Noch nicht besetzt' : _shownName(personId),
            style: personId == null ? TextStyle(color: muted) : null,
          ),
          if (also.isNotEmpty)
            Text(
              'Spielt auch: ${also.join(', ')}',
              style: StageText.note.copyWith(color: muted),
            ),
        ],
      ),
      onTap: personId == null || _member(personId) == null
          ? null
          : () => _openProfile(personId),
    );
  }

  Widget _personRow({
    required Key key,
    required int personId,
    required String subtitle,
  }) => SheetRow(
    key: key,
    leading: _avatar(personId),
    title: _shownName(personId),
    subtitle: subtitle,
    onTap: _member(personId) == null ? null : () => _openProfile(personId),
  );

  /// The script and photo albums, when there are any.
  Widget _links(bool hasScript) => FutureBuilder<List<JsonMap>>(
    future: _galleries,
    builder: (context, state) {
      // Albums are optional here: a failed request just leaves them out.
      final galleries = state.data ?? const <JsonMap>[];
      if (!hasScript && galleries.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHead('Mehr dazu'),
          RowSheet(
            children: [
              if (hasScript)
                SheetRow(
                  key: const ValueKey('production-overview-script'),
                  icon: Icons.menu_book_outlined,
                  title: 'Drehbuch',
                  subtitle: _controller.scripts.containsKey(widget.productionId)
                      ? 'Lesen und Text lernen · offline verfügbar'
                      : 'Lesen und Text lernen',
                  onTap: _openScript,
                ),
              for (final gallery in galleries)
                SheetRow(
                  key: ValueKey('production-overview-gallery-${gallery['id']}'),
                  icon: Icons.photo_library_outlined,
                  title: textValue(gallery['title']),
                  subtitle:
                      'Galerie · '
                      '${Fmt.count(intValue(gallery['count']), 'Aufnahme', 'Aufnahmen')}',
                  onTap: () => openPage(
                    context,
                    GalleryScreen(controller: _controller, gallery: gallery),
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );
}

typedef _View = ({
  ProductionCast cast,
  Production production,

  /// The roles, those with the most lines first.
  List<ScriptRole> roles,
});
