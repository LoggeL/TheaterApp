import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../domain/casting.dart';
import 'casting_screen.dart';

/// "Drehbuchrollen": every script role of the current productions with its
/// casting, so roles nobody plays yet stand out. Each row opens the
/// production's casting.
class ScriptRolesScreen extends StatefulWidget {
  const ScriptRolesScreen({
    super.key,
    required this.controller,
    this.initialFilter = 'all',
  });
  final AppController controller;

  /// `all` or `unassigned` (roles without a cast person).
  final String initialFilter;
  @override
  State<ScriptRolesScreen> createState() => _ScriptRolesScreenState();
}

typedef _Entry = ({ProductionCast production, ScriptRole role, String? person});

class _ScriptRolesScreenState extends State<ScriptRolesScreen> {
  List<_Entry> _entries = const [];
  int? _version;

  /// Read once per data version, so that the list keeps its search index.
  List<_Entry> _roles() {
    final c = widget.controller;
    if (_version == c.dataVersion) return _entries;
    _version = c.dataVersion;
    final names = {
      for (final m in c.memberRecords) intValue(m['id']): textValue(m['name']),
    };
    return _entries = [
      for (final record in c.productionRecords)
        if (record['archived'] != true)
          if (ProductionCast.fromRecord(record) case final production)
            for (final role in production.roles)
              (
                production: production,
                role: role,
                person: switch (production.personFor(role.id)) {
                  final id? => names[id] ?? 'Unbekannte Person',
                  null => null,
                },
              ),
    ];
  }

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final all = _roles();
      final amber = StageTheme.amberTone.of(Theme.of(context).brightness);
      return AdminListPage<_Entry>(
        controller: widget.controller,
        title: 'Drehbuchrollen',
        items: all,
        leadingRows: false,
        row: (context, x) => SheetRow(
          title: x.role.name,
          subtitle:
              x.person ??
              (x.role.actor.isEmpty
                  ? 'Ohne Einzelbesetzung'
                  : 'Besetzung offen · Drehbuch: ${x.role.actor}'),
          subtitleColor: x.person == null ? amber : null,
          onTap: () => openPage(
            context,
            CastingScreen(
              controller: widget.controller,
              productionId: x.production.id,
            ),
          ),
        ),
        searchText: (x) => [
          x.role.name,
          x.role.actor,
          x.production.title,
          ?x.person,
        ].join(' '),
        searchHint: 'Rolle, Stück oder Person suchen',
        filters: [
          const ListFilter('Alle'),
          ListFilter('Ohne Besetzung', (x) => x.person == null),
        ],
        initialFilter: widget.initialFilter == 'unassigned' ? 1 : 0,
        sectionOf: (x) => x.production.title,
        emptyTitle: all.isEmpty
            ? 'Noch keine Drehbuchrollen'
            : 'Alle Rollen besetzt',
        emptyMessage: all.isEmpty
            ? 'Rollen kommen mit dem Drehbuch einer Produktion.'
            : '',
        emptyIcon: Icons.theater_comedy_outlined,
      );
    },
  );
}
