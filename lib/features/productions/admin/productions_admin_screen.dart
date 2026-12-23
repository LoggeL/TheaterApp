import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../casting/domain/casting.dart';
import '../../casting/ui/casting_screen.dart';
import '../../casting/ui/script_roles_screen.dart';
import 'production_editor_screen.dart';

/// "Produktionen & Besetzung": the plays with their casting one tap away,
/// the archive as a filter, and below them all script roles and the import.
class ProductionsAdminScreen extends StatefulWidget {
  const ProductionsAdminScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<ProductionsAdminScreen> createState() => _ProductionsAdminScreenState();
}

class _ProductionsAdminScreenState extends State<ProductionsAdminScreen> {
  bool _busy = false;

  Future<void> _import() async {
    setState(() => _busy = true);
    try {
      final source = await widget.controller.remote('/admin/script-source');
      if (!mounted) return;
      final records = widget.controller.productionRecords;
      final imported = {for (final p in records) textValue(p['id'])};
      // Written in the app by now, so nothing may replace them any more.
      final taken = {
        for (final p in records)
          if (Production.fromJson(p).isAppScript) textValue(p['id']),
      };
      final entries = jsonList(source['productions']).map(jsonMap).toList();
      final selected = await showDialog<JsonMap>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Drehbuch importieren'),
          children: [
            if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: Text('In der Drehbuchquelle ist noch kein Drehbuch.'),
              ),
            for (final p in entries)
              SimpleDialogOption(
                onPressed: taken.contains(textValue(p['id']))
                    ? null
                    : () => Navigator.pop(ctx, p),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(child: Text(textValue(p['title']))),
                      if (imported.contains(textValue(p['id'])))
                        Text(
                          taken.contains(textValue(p['id']))
                              ? 'Wird in der App geschrieben'
                              : 'Bereits importiert',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      final id = textValue(selected['id']);
      if (imported.contains(id)) {
        final overwrite = await confirmDestructive(
          context,
          title: 'Drehbuch erneut importieren?',
          message:
              'Die Fassung von „${textValue(selected['title'])}“ wird durch '
              'den Stand aus der Drehbuchquelle ersetzt. Besetzungen bleiben für '
              'Rollen erhalten, die es weiterhin gibt; Regie und Team bleiben '
              'unverändert. Ein gesetzter gemeinsamer Fokus wird zurückgesetzt.',
          confirmLabel: 'Ersetzen',
        );
        if (!overwrite || !mounted) return;
      }
      await widget.controller.remote(
        '/admin/import-script',
        method: 'POST',
        body: {'productionId': id},
      );
      await widget.controller.refresh();
      await widget.controller.loadScript(id);
      if (mounted) showDone(context, 'Drehbuch importiert.');
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _create() async {
    if (_busy) return;
    final id = await openPage<String>(
      context,
      ProductionEditorScreen(controller: widget.controller),
    );
    if (id == null || !mounted) return;
    // Casting and archive are only available once the production exists.
    final created = widget.controller.productionRecords
        .where((p) => p['id'] == id)
        .firstOrNull;
    if (created == null) return;
    await openPage(
      context,
      ProductionEditorScreen(
        controller: widget.controller,
        production: created,
      ),
    );
  }

  Widget _production(BuildContext context, JsonMap p) {
    final script = Production.fromJson(p);
    final newest =
        p['id'] ==
        widget.controller.activeProductions
            .where((p) => !p.scriptDraft)
            .firstOrNull
            ?.id;
    final roles = jsonList(p['roles']).length;
    return SheetRow(
      key: ValueKey('production-${p['id']}'),
      icon: p['archived'] == true
          ? Icons.inventory_2_outlined
          : Icons.auto_stories_outlined,
      title: textValue(p['title']),
      strong: true,
      subtitle: [
        if (newest) 'Neuestes Stück',
        if (script.scriptDraft)
          'Entwurf'
        else if (script.isUnpublished)
          'Drehbuch noch nicht veröffentlicht',
        Fmt.count(intValue(p['sceneCount']), 'Szene', 'Szenen'),
        roles == 0
            ? '0 Rollen'
            : '${ProductionCast.fromRecord(p).castCount} von $roles '
                  '${roles == 1 ? 'Rolle' : 'Rollen'} besetzt',
      ].join(' · '),
      below: Padding(
        padding: EdgeInsetsDirectional.only(
          start: StageText.isLarge(context)
              ? 0
              : SheetRow.leadingSize + StageSpace.m,
        ),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: ValueKey('production-casting-${p['id']}'),
            icon: const Icon(Icons.groups_outlined, size: 18),
            label: const Text('Besetzung & Team'),
            onPressed: () => openPage(
              context,
              CastingScreen(
                controller: widget.controller,
                productionId: textValue(p['id']),
              ),
            ),
          ),
        ),
      ),
      onTap: () => openPage(
        context,
        ProductionEditorScreen(controller: widget.controller, production: p),
      ),
    );
  }

  /// All script roles of the current productions; the subtitle counts the
  /// ones nobody plays yet, which the list then opens with.
  Widget _scriptRoles(BuildContext context, Iterable<JsonMap> active) {
    final casts = active.map(ProductionCast.fromRecord);
    final open = casts.fold(0, (n, p) => n + p.roles.length - p.castCount);
    return SheetRow(
      key: const ValueKey('productions-script-roles'),
      icon: Icons.theater_comedy_outlined,
      title: 'Drehbuchrollen',
      subtitle: open == 0
          ? 'Alle Rollen der aktuellen Stücke besetzt'
          : '${Fmt.count(open, 'Rolle', 'Rollen')} ohne Besetzung',
      onTap: () => openPage(
        context,
        ScriptRolesScreen(
          controller: widget.controller,
          initialFilter: open > 0 ? 'unassigned' : 'all',
        ),
      ),
    );
  }

  static bool _archived(JsonMap p) => p['archived'] == true;

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final records = widget.controller.productionRecords;
      final active = records.where((p) => !_archived(p));
      return AdminListPage<JsonMap>(
        controller: widget.controller,
        title: 'Produktionen & Besetzung',
        items: records,
        row: _production,
        searchText: (p) =>
            '${textValue(p['title'])} ${textValue(p['subtitle'])}',
        searchHint: 'Stück suchen',
        filters: [
          if (active.length < records.length) ...[
            ListFilter('Aktuell', (p) => !_archived(p)),
            const ListFilter('Archiv', _archived),
          ],
        ],
        createLabel: 'Produktion anlegen',
        onCreate: _create,
        emptyTitle: records.isEmpty
            ? 'Noch keine Produktionen'
            : 'Keine aktuelle Produktion',
        emptyMessage: records.isEmpty
            ? 'Lege eine Produktion an oder importiere ein Drehbuch aus der '
                  'Drehbuchquelle.'
            : 'Frühere Stücke stehen unter „Archiv“.',
        emptyIcon: Icons.auto_stories_outlined,
        footer: [
          RowSheet(
            children: [
              if (active.any((p) => jsonList(p['roles']).isNotEmpty))
                _scriptRoles(context, active),
              SheetRow(
                icon: Icons.cloud_download_outlined,
                title: 'Drehbuch importieren',
                subtitle: 'Neue Fassung aus der Drehbuchquelle holen',
                trailing: _busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : null,
                onTap: _busy ? null : _import,
              ),
            ],
          ),
        ],
      );
    },
  );
}
