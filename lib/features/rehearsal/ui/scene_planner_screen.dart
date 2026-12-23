import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../data/api_client.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/one_line_segmented_button.dart';
import '../../scripts/domain/scene_numbers.dart';
import '../../scripts/ui/script_reader_screen.dart';
import '../domain/implicit_attendance.dart';
import '../domain/scene_planning.dart';
import 'event_line.dart';

class ScenePlannerScreen extends StatefulWidget {
  const ScenePlannerScreen({
    super.key,
    required this.controller,
    required this.event,
  });
  final AppController controller;
  final TheaterEvent event;
  @override
  State<ScenePlannerScreen> createState() => _ScenePlannerScreenState();
}

class _ScenePlannerScreenState extends State<ScenePlannerScreen> {
  String? _production;
  late bool _useCheckins;
  bool _loading = false, _saving = false, _onlyPlayable = false;
  bool _conflict = false;
  late int _version;
  final Set<String> _failedSaves = {};
  late DateTime _at;
  final Set<String> _selected = {};
  final _scroll = ScrollController();

  // Which scenes can be played, remembered until something it depends on
  // changes: ticking a scene rebuilds the page.
  (int, ScriptDocument?, bool, DateTime)? _evaluatedFor;
  List<({ScriptScene scene, SceneAvailability state})> _scenes = const [];
  Map<String, String> _roleNames = const {};

  /// The saved production and scenes; anything else is unsaved input.
  String? _savedProduction;
  Set<String> _savedScenes = {};

  bool get _dirty =>
      !_saving &&
      (_production != _savedProduction || !setEquals(_selected, _savedScenes));

  @override
  void initState() {
    super.initState();
    final event =
        widget.controller.events
            .where((e) => e.id == widget.event.id)
            .firstOrNull ??
        widget.event;
    _version = event.version;
    _production = event.productionId;
    // Once attendance was recorded, plan with who is actually there.
    _useCheckins = jsonMap(
      widget.controller.checkinsByEvent[event.id],
    ).isNotEmpty;
    _at = event.startsAt ?? widget.controller.now;
    _selected.addAll(event.sceneIds);
    _savedProduction = event.productionId;
    _savedScenes = event.sceneIds.toSet();
    if (_production != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    await widget.controller.loadScript(_production!);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    if (_saving) return;
    final previous = widget.controller.outbox.map((a) => a.id).toSet();
    setState(() => _saving = true);
    try {
      await widget.controller.linkEventScript(
        widget.event.id,
        _production,
        _selected.toList(),
        expectedVersion: _version,
      );
      if (!mounted) return;
      final queued = widget.controller.outbox.any(
        (a) => !a.failed && !previous.contains(a.id),
      );
      showDone(
        context,
        queued
            ? 'Szenenauswahl vorgemerkt – wird bei Verbindung gesendet.'
            : 'Szenenauswahl gespeichert.',
      );
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        if (e is ApiException && e.statusCode == 409) {
          setState(() {
            _conflict = true;
            _failedSaves.addAll(
              widget.controller.outbox
                  .where((a) => a.failed && !previous.contains(a.id))
                  .map((a) => a.id),
            );
          });
          _showTop();
        }
        showProblem(context, e);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _resolveConflict({required bool keepDraft}) async {
    setState(() => _saving = true);
    try {
      await widget.controller.refresh();
      if (widget.controller.isOffline) {
        throw const ApiException(
          'Der aktuelle Stand ist offline nicht verfügbar. Dein Entwurf bleibt erhalten.',
        );
      }
      if (widget.controller.error != null) {
        throw const ApiException(
          'Der aktuelle Stand konnte nicht geladen werden. Dein Entwurf bleibt erhalten.',
        );
      }
      final latest = widget.controller.events
          .where((e) => e.id == widget.event.id)
          .firstOrNull;
      if (latest == null) {
        throw const ApiException('Der Termin ist nicht mehr verfügbar.');
      }
      for (final id in _failedSaves) {
        await widget.controller.discardAction(id);
      }
      if (!mounted) return;
      setState(() {
        _version = latest.version;
        _conflict = false;
        _failedSaves.clear();
        _savedProduction = latest.productionId;
        _savedScenes = latest.sceneIds.toSet();
        if (!keepDraft) {
          _production = latest.productionId;
          _selected
            ..clear()
            ..addAll(latest.sceneIds);
        }
      });
      if (_production != null) await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              keepDraft
                  ? 'Aktueller Stand geladen. Prüfe deinen Entwurf und speichere erneut.'
                  : 'Aktuelle Szenenauswahl übernommen.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Active productions plus the one currently chosen, even if archived.
  List<Production> get _productionChoices => [
    ...widget.controller.activeProductions.where(
      (p) => !p.scriptDraft || p.id == _production,
    ),
    ...widget.controller.productions.where(
      (p) => p.archived && p.id == _production,
    ),
  ];

  /// The card about the newer state stands above the scenes.
  void _showTop() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  void _evaluate(ScriptDocument? doc, TheaterEvent event) {
    final controller = widget.controller;
    final key = (controller.dataVersion, doc, _useCheckins, _at);
    if (key == _evaluatedFor) return;
    _evaluatedFor = key;
    final production = controller.productionRecords
        .where((p) => p['id'] == _production)
        .firstOrNull;
    final casting = readJsonMap(production?['casting']);
    final checkins = readJsonMap(controller.checkinsByEvent[event.id]);
    // Implicit attendees of an auto-accepted event are planned in.
    final responses = plannedResponses(controller, event);
    final arrivals = readJsonMap(controller.arrivalsByEvent[event.id]);
    _roleNames = {
      for (final role in doc?.roles ?? const <ScriptRole>[])
        if (role.name.isNotEmpty) role.id: role.name,
    };
    _scenes = [
      for (final scene in doc?.scenes ?? const <ScriptScene>[])
        (
          scene: scene,
          state: evaluateScene(
            scene: scene,
            casting: casting,
            checkins: checkins,
            responses: responses,
            arrivals: arrivals,
            useCheckins: _useCheckins,
            at: _at,
            roleNames: _roleNames,
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final manager = widget.controller.user?.canManageEvents == true;
    final count = _selected.length;
    final page = Scaffold(
      body: AdminScaffold(
        controller: widget.controller,
        permission: eventsPermission,
        title: 'Szenen planen',
        body: (context) => Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: Breakpoints.readablePage,
            ),
            child: RefreshIndicator(
              onRefresh: () => refreshWithFeedback(context, widget.controller),
              child: CustomScrollView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: _slivers(context),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: manager
          ? BottomActionBar(
              message: count == 1
                  ? '1 Szene ausgewählt'
                  : '$count Szenen ausgewählt',
              detail: _conflict ? 'Erst den aktuellen Stand prüfen' : null,
              onMessageTap: _conflict ? _showTop : null,
              action: FilledButton(
                onPressed:
                    _saving || _loading || _conflict || _production == null
                    ? null
                    : _save,
                child: const Text('Für diese Probe speichern'),
              ),
            )
          : null,
    );
    return DiscardGuard(dirty: manager && _dirty, child: page);
  }

  List<Widget> _slivers(BuildContext context) {
    final doc = _production == null
        ? null
        : widget.controller.scripts[_production];
    final event = widget.controller.eventById(widget.event.id) ?? widget.event;
    _evaluate(doc, event);
    final playable = _scenes.where((s) => s.state.playable).length;
    final visible = [
      for (final s in _scenes)
        if (!_onlyPlayable || s.state.playable) s,
    ];
    final side = EdgeInsets.symmetric(horizontal: StageSpace.page(context));
    Widget box(Widget child, {double bottom = StageSpace.m}) => SliverPadding(
      padding: side.copyWith(bottom: bottom),
      sliver: SliverToBoxAdapter(child: child),
    );
    return [
      const SliverToBoxAdapter(child: SizedBox(height: StageSpace.s)),
      box(_head(context, event), bottom: StageSpace.l),
      if (_conflict) box(_conflictCard(context, event), bottom: StageSpace.l),
      box(_productionField()),
      box(
        OneLineSegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Nach Anwesenheit')),
            ButtonSegment(value: false, label: Text('Nach Rückmeldungen')),
          ],
          selected: {_useCheckins},
          onSelectionChanged: (v) => setState(() => _useCheckins = v.single),
        ),
      ),
      box(_tools(context, doc)),
      if (_scenes.isNotEmpty)
        box(
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilterChip(
              label: Text('Nur spielbare ($playable)'),
              selected: _onlyPlayable,
              onSelected: (v) => setState(() => _onlyPlayable = v),
            ),
          ),
          bottom: StageSpace.s,
        ),
      if (_loading) box(const LoadingRows(leading: false)),
      if (_production == null)
        box(
          const EmptyState(
            icon: Icons.theater_comedy_outlined,
            title: 'Keine Produktion gewählt',
            message: 'Wähle oben die Produktion, deren Szenen geprobt werden.',
          ),
        )
      else if (!_loading && doc == null)
        box(
          EmptyState(
            icon: Icons.menu_book_outlined,
            title: 'Noch kein Drehbuch',
            message:
                widget.controller.error ??
                'Bitte zuerst ein Drehbuch zur Produktion übernehmen.',
          ),
        ),
      if (_onlyPlayable && _scenes.isNotEmpty && playable == 0)
        box(const EmptyRow('Gerade ist keine Szene vollständig spielbar.')),
      SliverRowSheet.builder(
        padding: side,
        leading: false,
        itemCount: visible.length,
        itemBuilder: (context, i) => _sceneRow(visible[i]),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: StageSpace.xl)),
    ];
  }

  Widget _head(BuildContext context, TheaterEvent event) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WholeText(
          event.title,
          style: StageText.detail.copyWith(color: scheme.onSurface),
        ),
        const SizedBox(height: StageSpace.xs),
        Text(
          eventMomentLong(event, widget.controller.now),
          style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _productionField() => DropdownButtonFormField<String>(
    key: ValueKey(_production),
    initialValue: _production,
    isExpanded: true,
    decoration: const InputDecoration(labelText: 'Produktion'),
    hint: const Text('Produktion wählen'),
    items: [
      for (final p in _productionChoices)
        DropdownMenuItem(
          value: p.id,
          child: Text(p.title, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: _saving || _loading
        ? null
        : (v) {
            setState(() {
              _production = v;
              _selected.clear();
            });
            if (v != null) _load();
          },
  );

  /// From when on is planned, and the script at the first chosen scene.
  Widget _tools(BuildContext context, ScriptDocument? doc) {
    final icons = !rowsWithoutIcons(context);
    final first =
        doc?.scenes.where((s) => _selected.contains(s.id)).firstOrNull?.id ??
        _selected.firstOrNull;
    final from = 'Planen ab ${Fmt.shortDate.format(_at)} · ${Fmt.time(_at)}';
    return RowSheet(
      leading: icons,
      children: [
        if (!_useCheckins)
          SheetRow(
            icon: icons ? Icons.schedule : null,
            title: from,
            trailing: Icon(
              Icons.edit_outlined,
              size: 22,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            onTap: _pickTime,
          ),
        SheetRow(
          icon: icons ? Icons.auto_stories_outlined : null,
          title: switch (first == null ? null : sceneNumber(doc, first)) {
            null => 'Drehbuch öffnen',
            final number => 'Drehbuch ab Szene $number öffnen',
          },
          subtitle: first == null ? 'Erst eine Szene auswählen' : null,
          onTap: first == null || _production == null
              ? null
              : () => openPage(
                  context,
                  ScriptReaderScreen(
                    controller: widget.controller,
                    productionId: _production!,
                    initialSceneId: first,
                  ),
                ),
        ),
      ],
    );
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
    );
    if (time == null || !mounted) return;
    setState(
      () => _at = scenePlanningTime(
        startsAt: widget.event.startsAt ?? _at,
        endsAt: widget.event.endsAt,
        hour: time.hour,
        minute: time.minute,
      ),
    );
  }

  Widget _sceneRow(({ScriptScene scene, SceneAvailability state}) item) {
    final (:scene, :state) = item;
    final title = 'Szene ${scene.shownNumber} · ${scene.title}';
    final details = state.details.isEmpty
        ? scene.roles.map((id) => _roleNames[id] ?? id).join(' · ')
        : state.details.join('\n');
    return WholeWords(
      texts: [(title, StageText.rowStrong), (details, StageText.note)],
      inset: 96,
      child: CheckboxListTile(
        value: _selected.contains(scene.id),
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(title, style: StageText.rowStrong),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 2),
            Text(details, style: StageText.note),
            const SizedBox(height: StageSpace.s),
            StatePill(
              state.playable
                  ? 'Spielbar'
                  : state.status == 'unknown'
                  ? 'Ungeklärt'
                  : 'Unvollständig',
              color: state.playable
                  ? StageTheme.green
                  : state.status == 'unknown'
                  ? StageTheme.amber
                  : StageTheme.orange,
            ),
          ],
        ),
        onChanged: _saving
            ? null
            : (v) => setState(() {
                if (v == true) {
                  _selected.add(scene.id);
                } else {
                  _selected.remove(scene.id);
                }
              }),
      ),
    );
  }

  Widget _conflictCard(BuildContext context, TheaterEvent event) => Card(
    child: Padding(
      padding: const EdgeInsets.all(StageSpace.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Szenenauswahl prüfen', style: StageText.section),
          const SizedBox(height: StageSpace.s),
          const Text(
            'Die Zuordnung wurde inzwischen geändert oder abgelehnt. Dein Entwurf bleibt erhalten. Lade den aktuellen Stand, bevor du erneut speicherst.',
          ),
          const SizedBox(height: StageSpace.s),
          Text(
            event.sceneIds.isEmpty
                ? 'Aktuell gespeichert: keine Szenen ausgewählt.'
                : 'Aktuell gespeichert: ${scenesLabel(widget.controller.scripts[event.productionId], event.sceneIds, numbers: widget.controller.productionById(event.productionId ?? '')?.sceneNumbers)}.',
          ),
          const SizedBox(height: StageSpace.m),
          OutlinedButton(
            onPressed: _saving ? null : () => _resolveConflict(keepDraft: true),
            child: const Text('Entwurf behalten und Stand prüfen'),
          ),
          TextButton(
            onPressed: _saving
                ? null
                : () => _resolveConflict(keepDraft: false),
            child: const Text('Aktuelle Auswahl übernehmen'),
          ),
        ],
      ),
    ),
  );
}
