import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../data/forms_api.dart';
import '../domain/form_presets.dart';
import 'form_editor_screen.dart';

/// Reusable forms, also used as the message composer's form selector.
class FormsAdminScreen extends StatefulWidget {
  const FormsAdminScreen({
    super.key,
    required this.controller,
    this.selectMode = false,
  });
  final AppController controller;
  final bool selectMode;

  @override
  State<FormsAdminScreen> createState() => _FormsAdminScreenState();
}

class _FormsAdminScreenState extends State<FormsAdminScreen> {
  /// Null until loaded; while selecting only those in use.
  List<JsonMap>? _templates;
  bool _loading = true, _busy = false;
  bool _sessionEnded = false;
  late final String? _owner;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _owner = widget.controller.user?.id;
    widget.controller.addListener(_sessionChanged);
    _load();
  }

  void _sessionChanged() {
    if (_sessionEnded ||
        (widget.controller.user?.id == _owner &&
            widget.controller.hasAccess &&
            widget.controller.user?.isAdmin == true)) {
      return;
    }
    setState(() {
      _sessionEnded = true;
      _templates = null;
    });
  }

  static bool _archived(JsonMap template) => template['archived'] == true;

  static final _filters = [
    ListFilter<JsonMap>('Aktiv', (template) => !_archived(template)),
    const ListFilter<JsonMap>('Archiviert', _archived),
  ];

  @override
  void dispose() {
    widget.controller.removeListener(_sessionChanged);
    super.dispose();
  }

  Future<void> _load() async {
    if (_sessionEnded || widget.controller.user?.isAdmin != true) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final templates = await FormsApi(widget.controller).templates();
      if (mounted && !_sessionEnded) {
        setState(
          () => _templates = widget.selectMode
              ? [
                  for (final template in templates)
                    if (!_archived(template)) template,
                ]
              : templates,
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit([JsonMap? template]) async {
    String? starter;
    if (template == null) {
      starter = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.note_add_outlined),
                title: const Text('Leeres Formular'),
                subtitle: const Text('Eigene Fragen zusammenstellen'),
                onTap: () => Navigator.pop(sheetContext, 'blank'),
              ),
              ListTile(
                leading: const Icon(Icons.groups_outlined),
                title: const Text('Probenfreizeit'),
                subtitle: const Text(
                  'Anmeldung mit Unterschrift als Startvorlage',
                ),
                onTap: () => Navigator.pop(sheetContext, 'rehearsal'),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      );
      if (!mounted || _sessionEnded || starter == null) return;
    }
    final saved = await openPage<JsonMap>(
      context,
      FormEditorScreen(
        controller: widget.controller,
        template: template,
        initialDefinition: starter == 'rehearsal'
            ? rehearsalWeekendPreset()
            : null,
        requireDescription: starter == 'rehearsal',
        requireDeleteAfter: starter == 'rehearsal',
      ),
    );
    if (!mounted || _sessionEnded || saved == null) return;
    if (widget.selectMode && saved['archived'] != true) {
      Navigator.pop(context, saved);
    } else {
      await _load();
    }
  }

  Future<void> _archive(JsonMap template) async {
    final archived = template['archived'] == true;
    final confirmed = await confirmAction(
      context,
      title: archived ? 'Formular wieder verwenden?' : 'Formular archivieren?',
      message: archived
          ? 'Das Formular kann danach wieder an neue Mitteilungen angehängt werden.'
          : 'Das Formular verschwindet aus der Auswahl für neue Mitteilungen. Bereits verschickte Formulare und Antworten bleiben erhalten.',
      confirmLabel: archived ? 'Wieder verwenden' : 'Archivieren',
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await FormsApi(widget.controller).archive(template, !archived);
      if (!mounted) return;
      showDone(
        context,
        archived ? 'Formular wieder verfügbar.' : 'Formular archiviert.',
      );
      await _load();
    } catch (error) {
      if (mounted) showProblem(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_sessionEnded) {
      return Scaffold(
        appBar: AppBar(title: const Text('Formulare')),
        body: const Center(child: Text('Bitte die Formulare erneut öffnen.')),
      );
    }
    final templates = _templates;
    return AdminListPage<JsonMap>(
      controller: widget.controller,
      title: widget.selectMode ? 'Formular auswählen' : 'Formulare',
      onRefresh: _load,
      header: [
        Text(
          widget.selectMode
              ? 'Mitglieder füllen das Formular direkt in der Mitteilung aus.'
              : 'Formulare hängst du an Mitteilungen an. Die Antworten findest '
                    'du bei der jeweiligen Mitteilung.',
          style: StageText.note.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
      items: templates,
      row: (context, template) => _row(template),
      searchText: (template) => textValue(template['title']),
      searchHint: 'Formular suchen',
      filters: widget.selectMode ? const [] : _filters,
      createLabel: 'Formular erstellen',
      onCreate: () {
        if (!_busy) _edit();
      },
      loading: _loading,
      error: _error == null
          ? null
          : 'Zum Laden und Bearbeiten der Formulare brauchst du eine '
                'Verbindung.',
      onRetry: _load,
      emptyTitle: templates == null || templates.isEmpty
          ? 'Noch keine Formulare'
          : 'Keine aktiven Formulare',
      emptyMessage:
          'Ein Formular besteht aus deinen Fragen und einer Bestätigung bei '
          'der Abgabe. Eine Unterschrift kannst du ergänzen.',
      emptyIcon: Icons.description_outlined,
    );
  }

  Widget _row(JsonMap template) {
    final archived = _archived(template);
    return SheetRow(
      key: ValueKey(textValue(template['id'])),
      icon: archived ? Icons.archive_outlined : Icons.description_outlined,
      iconColor: archived
          ? Theme.of(context).colorScheme.onSurfaceVariant
          : null,
      title: textValue(template['title']),
      subtitle: [
        Fmt.count(jsonList(template['fields']).length, 'Feld', 'Felder'),
        if (template['signatureRequired'] == true) 'mit Unterschrift',
        if (archived) 'Archiviert',
      ].join(' · '),
      onTap: _busy
          ? null
          : () => widget.selectMode
                ? Navigator.pop(context, template)
                : _edit(template),
      trailing: PopupMenuButton<String>(
        enabled: !_busy,
        tooltip: 'Formular verwalten',
        onSelected: (action) =>
            action == 'edit' ? _edit(template) : _archive(template),
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'edit', child: Text('Bearbeiten')),
          PopupMenuItem(
            value: 'archive',
            child: Text(archived ? 'Wieder verwenden' : 'Archivieren'),
          ),
        ],
      ),
    );
  }
}
