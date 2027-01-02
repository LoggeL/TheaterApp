import 'package:flutter/material.dart';

import '../../../../shared/feedback.dart';
import '../../../../shared/widgets.dart';
import '../../../scripts/data/script_writing.dart' show ScriptWriting;
import '../../domain/free/free_text.dart' show isOnPage, sceneBeginnings;
import '../../domain/planning/scene_plan.dart'
    show sceneLabel, sceneName, sceneNumbers;
import '../../domain/script_checks.dart' show freeScenes;
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../actions/written_guard.dart';
import '../workspace/workbench.dart';
import 'diff_list.dart';
import 'text_conflicts_dialog.dart';

/// Shows what the ensemble will find changed, and publishes it. Resolves to
/// the new edition.
Future<ScriptEdition?> showPublishDialog(
  BuildContext context,
  Workbench bench,
) {
  bench.insight.catchUp();
  return showDialog<ScriptEdition>(
    context: context,
    builder: (_) => _PublishDialog(bench: bench),
  );
}

typedef _SceneGroup = ({
  String key,
  SourceScene lead,
  List<SourceScene> scenes,
  List<String> ids,
});

class _PublishDialog extends StatefulWidget {
  const _PublishDialog({required this.bench});
  final Workbench bench;

  @override
  State<_PublishDialog> createState() => _PublishDialogState();
}

class _PublishDialogState extends State<_PublishDialog> {
  final _note = TextEditingController();
  ({ScriptDiff diff, ScriptSource before, ScriptSource after})? _changes;
  ScriptSource? _lastSource;
  bool _loaded = false;
  bool _initialized = false;
  final Set<String> _chosenKeys = {};
  Object? _error;
  bool _all = false, _busy = false;

  ScriptEditor get _editor => widget.bench.editor;
  bool get _supportsPartial =>
      widget.bench.controller?.canPublishPartial ?? false;

  /// Nobody else knows of the script but whoever reads scenes of it.
  bool get _isOwnSecret {
    final play = widget.bench.controller?.productionById(_editor.productionId);
    return _editor.access.value.isOwner && (play?.scriptSecret ?? false);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  List<_SceneGroup> _groupsOf(ScriptSource source) {
    final order = <String>[];
    final byKey = <String, List<SourceScene>>{};
    for (final scene in source.played.scenes) {
      if (isPreSceneId(scene.id)) continue;
      final key = sceneGroupKey(scene.id);
      if (!byKey.containsKey(key)) order.add(key);
      (byKey[key] ??= []).add(scene);
    }
    return [
      for (final key in order)
        (
          key: key,
          lead: byKey[key]!.first,
          scenes: byKey[key]!,
          ids: [for (final s in byKey[key]!) s.id],
        ),
    ];
  }

  bool _groupChanged(
    _SceneGroup group,
    ScriptSource now,
    ScriptSource? last, {
    required bool isFirst,
  }) {
    if (last == null) return true;
    final prev = last.played;
    final prevScenes = {for (final s in prev.scenes) s.id: s};
    final prevRoles = {for (final r in prev.roles) r.id: r};
    final nowRoles = {for (final r in now.roles) r.id: r};
    final sceneIds = [
      ...group.ids,
      if (isFirst)
        for (final s in now.played.scenes)
          if (isPreSceneId(s.id)) s.id,
    ];
    final nowScenes = {for (final s in now.played.scenes) s.id: s};
    for (final id in sceneIds) {
      final s = nowScenes[id];
      final old = prevScenes[id];
      if (s == null || old == null) return true;
      if (old.number != s.number || old.title != s.title) return true;
      final oldBlocks = [
        for (final b in prev.blocks)
          if (b.sceneId == id) b,
      ];
      final nowBlocks = [
        for (final b in now.played.blocks)
          if (b.sceneId == id) b,
      ];
      if (oldBlocks.length != nowBlocks.length) return true;
      for (var i = 0; i < oldBlocks.length; i++) {
        final a = oldBlocks[i], b = nowBlocks[i];
        if (a.id != b.id ||
            a.kind != b.kind ||
            a.text != b.text ||
            a.microphone != b.microphone ||
            a.roles.length != b.roles.length) {
          return true;
        }
        for (var j = 0; j < a.roles.length; j++) {
          if (a.roles[j] != b.roles[j]) return true;
        }
        for (final roleId in b.roles) {
          final ra = prevRoles[roleId], rb = nowRoles[roleId];
          if (ra == null ||
              rb == null ||
              ra.name != rb.name ||
              ra.actor != rb.actor ||
              ra.microphone != rb.microphone) {
            return true;
          }
        }
      }
    }
    return false;
  }

  /// With [keep] the last error stays: what one sees was out of date.
  Future<void> _load({bool keep = false}) async {
    if (!keep) setState(() => _error = null);
    try {
      await _editor.flush();
      if (_supportsPartial) {
        ScriptSource? last;
        if (!_editor.isDraft) {
          var editionNumber = _editor.publishedEdition;
          if (editionNumber == null) {
            final list = await _editor.editions();
            if (list.isNotEmpty) {
              editionNumber = list
                  .map((e) => e.edition)
                  .reduce((a, b) => a > b ? a : b);
            }
          }
          if (editionNumber != null) {
            last = await _editor.edition(editionNumber);
          }
        }
        if (!mounted) return;
        final now = _editor.source;
        final groups = _groupsOf(now);
        final choosable = [
          for (final g in groups)
            if (!g.scenes.any((s) => s.isFree)) g,
        ];
        final choosableKeys = {for (final g in choosable) g.key};
        if (!_initialized) {
          _initialized = true;
          _chosenKeys.clear();
          if (!_editor.isDraft && last != null) {
            final lastIds = {for (final s in last.played.scenes) s.id};
            final silentScenes = {
              for (final b in now.played.blocks)
                if (b.kind == BlockKind.dialogue && b.roles.isEmpty) b.sceneId,
            };
            for (final (i, group) in groups.indexed) {
              if (!choosableKeys.contains(group.key)) continue;
              final published = group.ids.any(lastIds.contains);
              if (!published) continue;
              final changed = _groupChanged(group, now, last, isFirst: i == 0);
              final missingRole = group.ids.any(silentScenes.contains);
              if (changed && !missingRole) _chosenKeys.add(group.key);
            }
            // If only a published scene was removed/parked, or all remaining
            // scenes already match a partial edition, pre-select clean
            // published scenes so one tap publishes the update.
            final nowIds = {for (final s in now.played.scenes) s.id};
            final removedPublished = last.played.scenes.any(
              (s) => !isPreSceneId(s.id) && !nowIds.contains(s.id),
            );
            if (_chosenKeys.isEmpty &&
                (removedPublished || _editor.isPartiallyPublished)) {
              for (final group in choosable) {
                final published = group.ids.any(lastIds.contains);
                final missingRole = group.ids.any(silentScenes.contains);
                if (published && !missingRole) _chosenKeys.add(group.key);
              }
            }
          }
        } else {
          _chosenKeys.removeWhere((k) => !choosableKeys.contains(k));
        }
        setState(() {
          _lastSource = last;
          _loaded = true;
        });
        return;
      }

      final diff = await _editor.unpublishedChanges();
      if (!mounted) return;
      final now = _editor.source;
      // Gone lines are only known to the diff; its own entries say enough.
      final gone = [
        for (final change in diff.scenes)
          if (change.after == null) change.before!,
      ];
      setState(() {
        _loaded = true;
        _changes = (
          diff: diff,
          before: ScriptSource(
            productionId: now.productionId,
            roles: [
              for (final change in diff.roles)
                if (change.after == null) change.before!,
            ],
            scenes: gone,
            blocks: diff.removed,
          ),
          after: now.played,
        );
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  void _chooseGroups(Iterable<String> keys, bool on) => setState(() {
    on ? _chosenKeys.addAll(keys) : _chosenKeys.removeAll(keys);
  });

  Future<void> _publish({
    required bool usePartialEndpoint,
    required List<String> sceneIds,
  }) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final edition = usePartialEndpoint
          ? await _editor.publish(note: _note.text.trim(), sceneIds: sceneIds)
          : await _editor.publish(note: _note.text.trim());
      if (mounted) Navigator.pop(context, edition);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error;
        });
        await _load(keep: true);
      }
    }
  }

  void _goTo(String blockId, {bool speaker = false}) {
    Navigator.pop(context);
    widget.bench.openBlock(blockId);
    if (speaker) widget.bench.desk.writeSpeaker(blockId);
  }

  void _goToScene(String id) {
    Navigator.pop(context);
    widget.bench.openScene(id);
  }

  Future<void> _decide() async {
    await showTextConflicts(context, _editor);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final source = _editor.source;
    final groups = _groupsOf(source);
    final canPick =
        _supportsPartial && (groups.length > 1 || _editor.isPartiallyPublished);
    final choosable = [
      for (final g in groups)
        if (!g.scenes.any((s) => s.isFree)) g,
    ];
    final choosableKeys = [for (final g in choosable) g.key];
    final chosenGroups = [
      for (final g in choosable)
        if (_chosenKeys.contains(g.key)) g,
    ];
    final chosenIds = <String>{
      for (final g in chosenGroups) ...g.ids,
    };
    final firstReal = source.played.scenes
        .where((s) => !isPreSceneId(s.id))
        .firstOrNull;
    final effectiveChosenIds = {
      ...chosenIds,
      if (firstReal != null && chosenIds.contains(firstReal.id))
        for (final s in source.played.scenes)
          if (isPreSceneId(s.id)) s.id,
    };

    final allSilent = [
      for (final b in source.played.blocks)
        if (b.kind == BlockKind.dialogue && b.roles.isEmpty) b,
    ];
    final silentByScene = {for (final b in allSilent) b.sceneId};
    final free = freeScenes(source), freeIds = {for (final s in free) s.id};
    final silentBlocks = canPick
        ? [
            for (final b in allSilent)
              if (effectiveChosenIds.contains(b.sceneId)) b,
          ]
        : [
            for (final b in allSilent)
              if (!freeIds.contains(b.sceneId)) b,
          ];
    // The check leaves out the lines beneath a free text, the server does not:
    // they are what would be published when publishing the whole script.
    final silentBelow = canPick
        ? const <String>{}
        : {
            for (final b in allSilent)
              if (freeIds.contains(b.sceneId)) b.sceneId,
          };

    final conflicts = _editor.conflicts;
    final texts = [
      for (final text in _editor.textConflicts)
        // The story is never published, so its open choices can wait.
        if (text.theirs != null && text.type != EntryType.card) text,
    ];
    final offline = switch (_editor.saveState) {
      SaveState.offline || SaveState.failed => true,
      _ => false,
    };
    final first = _editor.isDraft;
    final names = {
      for (final role in widget.bench.desk.roles) role.id: role.name,
    };
    // Somebody who only writes along sees what the ensemble will.
    final begins = _editor.access.value.isOwner
        ? sceneBeginnings(source)
        : const <String, String>{};

    final lastIds = {
      for (final s in _lastSource?.played.scenes ?? const <SourceScene>[]) s.id,
    };
    final nowPlayedIds = {for (final s in source.played.scenes) s.id};
    final removedPublished = canPick
        ? [
            for (final s in _lastSource?.played.scenes ?? const <SourceScene>[])
              if (!isPreSceneId(s.id) && !nowPlayedIds.contains(s.id)) s,
          ]
        : const <SourceScene>[];

    ScriptDiff? diff;
    ScriptSource? before, after;
    if (_loaded) {
      if (_supportsPartial) {
        before =
            _lastSource?.played ?? ScriptSource(productionId: source.productionId);
        after = canPick
            ? source.mixedForPublish(_lastSource, chosenIds)
            : source.played;
        diff = _editor.compare(before, after);
      } else if (_changes case final changes?) {
        diff = changes.diff;
        before = changes.before;
        after = changes.after;
      }
    }

    // Without a line of any scene there is nothing to read.
    final nothing = canPick
        ? free.isNotEmpty && choosable.isEmpty
        : free.isNotEmpty &&
              source.played.blocks.every((b) => b.text.trim().isEmpty);

    // Every played non-pre scene is chosen and no free scenes are excluded.
    final isFullSelection =
        !canPick ||
        (free.isEmpty &&
            groups.isNotEmpty &&
            chosenGroups.length == groups.length);
    final promotesPartial =
        canPick &&
        !first &&
        _editor.isPartiallyPublished &&
        isFullSelection &&
        diff != null &&
        diff.isEmpty;

    final summary = diff == null ? const <String>[] : diffSummary(diff);
    final hasSelection = !canPick || chosenIds.isNotEmpty;
    final ready =
        diff != null &&
        !_busy &&
        hasSelection &&
        silentBlocks.isEmpty &&
        silentBelow.isEmpty &&
        conflicts.isEmpty &&
        texts.isEmpty &&
        !offline &&
        !nothing &&
        (first || !diff.isEmpty || promotesPartial);

    final showNoteField =
        diff != null &&
        hasSelection &&
        (first || !diff.isEmpty || promotesPartial);

    return WrittenGuard(
      fields: [_note],
      child: AlertDialog(
        title: Text(
          first ? 'Zum ersten Mal veröffentlichen?' : 'Veröffentlichen',
        ),
        contentPadding: const EdgeInsets.fromLTRB(
          StageSpace.xl,
          StageSpace.m,
          StageSpace.xl,
          0,
        ),
        content: SizedBox(
          width: 560,
          child: CustomScrollView(
            shrinkWrap: true,
            slivers: [
              SliverList.list(
                children: [
                  if (offline)
                    const NoticeBar(
                      'Gerade fehlt die Verbindung. Dein Text ist auf diesem '
                      'Gerät sicher; veröffentlichen geht, sobald alles '
                      'gespeichert ist.',
                      icon: Icons.cloud_off_outlined,
                      tone: NoticeTone.neutral,
                    ),
                  if (silentBlocks.isNotEmpty)
                    NoticeBar(
                      silentBlocks.length == 1
                          ? 'Bei einer Zeile fehlt die Rolle.'
                          : 'Bei ${silentBlocks.length} Zeilen fehlt die Rolle.',
                      detail: 'Erst dann weiß das Ensemble, wer spricht.',
                      icon: Icons.person_off_outlined,
                      actionLabel: 'Zeigen',
                      onAction: () =>
                          _goTo(silentBlocks.first.id, speaker: true),
                    ),
                  if (silentBelow.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.s),
                      child: NoticeBar(
                        'In ${_named(free.firstWhere((s) => silentBelow.contains(s.id)), begins)} '
                        'fehlt unter dem freien Text noch eine Rolle.',
                        key: const ValueKey('publish-free-silent'),
                        detail: 'Gliedere die Szene zuerst.',
                        icon: Icons.person_off_outlined,
                        actionLabel: 'Zeigen',
                        onAction: () => _goToScene(silentBelow.first),
                      ),
                    ),
                  if (conflicts.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.s),
                      child: NoticeBar(
                        conflicts.length == 1
                            ? 'Eine Zeile wurde gleichzeitig geändert.'
                            : '${conflicts.length} Zeilen wurden gleichzeitig '
                                  'geändert.',
                        detail: 'Wähle zuerst, welche Fassung bleibt.',
                        icon: Icons.call_split_rounded,
                        actionLabel: 'Zeigen',
                        onAction: () => _goTo(conflicts.first.id),
                      ),
                    ),
                  if (texts.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.s),
                      child: TextConflictsBar(
                        texts: texts,
                        detail: 'Wähle zuerst, welche Fassung bleibt.',
                        onOpen: _decide,
                      ),
                    ),
                  if (free.isNotEmpty && (!canPick || nothing))
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.s),
                      child: _FreeScenes(
                        free: free,
                        order: source.scenes,
                        begins: begins,
                        lines: {
                          for (final b in source.blocks)
                            if (isOnPage(b)) b.sceneId,
                        },
                        nothing: nothing,
                        onOpen: _goToScene,
                      ),
                    ),
                  if (removedPublished.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.s),
                      child: NoticeBar(
                        removedPublished.length == 1
                            ? '${sceneLabel(removedPublished.single)} wurde '
                                  'entfernt oder abgelegt und entfällt mit der '
                                  'nächsten Ausgabe.'
                            : '${removedPublished.length} veröffentlichte '
                                  'Szenen wurden entfernt oder abgelegt und '
                                  'entfallen mit der nächsten Ausgabe.',
                        key: const ValueKey('publish-removed-scenes'),
                        icon: Icons.info_outline_rounded,
                        tone: NoticeTone.neutral,
                      ),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.s),
                      child: NoticeBar(
                        userMessage(_error!),
                        icon: Icons.error_outline_rounded,
                        tone: NoticeTone.error,
                        actionLabel: diff == null ? 'Erneut laden' : null,
                        onAction: diff == null ? _load : null,
                      ),
                    ),
                  if (diff == null && _error == null)
                    const Padding(
                      padding: EdgeInsets.all(StageSpace.xl),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (diff != null) ...[
                    const SizedBox(height: StageSpace.m),
                    if (canPick) ...[
                      Text(
                        _partialLeadText(
                          first: first,
                          selectedCount: chosenGroups.length,
                          totalCount: groups.length,
                          diff: diff,
                          summary: summary,
                          promotesPartial: promotesPartial,
                        ),
                        style: first || !hasSelection || promotesPartial
                            ? null
                            : StageText.button.copyWith(
                                color: scheme.onSurface,
                              ),
                      ),
                      if (!first && diff.roleIds.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: StageSpace.xs),
                          child: Text(
                            'Neuer Text für: '
                            '${diff.roleIds.map((id) => names[id] ?? id).join(', ')}',
                            style: StageText.note.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      const SizedBox(height: StageSpace.m),
                      _scenePicker(
                        context,
                        groups: groups,
                        choosableKeys: choosableKeys,
                        source: source,
                        lastIds: lastIds,
                        silentByScene: silentByScene,
                        begins: begins,
                      ),
                    ] else ...[
                      Text(
                        first
                            ? 'Danach liest das ganze Ensemble das Stück in der '
                                  'App. Bis dahin '
                                  '${_isOwnSecret ? 'sehen andere nur Szenen, die du freigibst' : 'sehen es nur alle, die Drehbücher bearbeiten'}.'
                            : diff.isEmpty
                            ? 'Das Ensemble liest schon diese Fassung.'
                            : summary.join(', '),
                        style: first
                            ? null
                            : StageText.button.copyWith(
                                color: scheme.onSurface,
                              ),
                      ),
                      if (!first && diff.roleIds.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: StageSpace.xs),
                          child: Text(
                            'Neuer Text für: '
                            '${diff.roleIds.map((id) => names[id] ?? id).join(', ')}',
                            style: StageText.note.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                    if (showNoteField) ...[
                      const SizedBox(height: StageSpace.l),
                      TextField(
                        controller: _note,
                        maxLength: 200,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Notiz zu dieser Ausgabe',
                          hintText: 'z. B. Szene 3 gekürzt',
                          helperText: 'Freiwillig, steht im Verlauf',
                        ),
                      ),
                      const SizedBox(height: StageSpace.m),
                      Text(
                        'Das Ensemble bekommt keine Benachrichtigung.',
                        style: StageText.note.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (!first && !diff.isEmpty && !_all)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          onPressed: () => setState(() => _all = true),
                          icon: const Icon(Icons.expand_more_rounded, size: 18),
                          label: const Text('Änderungen ansehen'),
                        ),
                      ),
                  ],
                ],
              ),
              if (!first && _all && diff != null && before != null && after != null)
                DiffList(
                  diff: diff,
                  before: before,
                  after: after,
                  begins: begins,
                  onOpenBlock: _goTo,
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(
              diff != null && diff.isEmpty && !first && !promotesPartial
                  ? 'Schließen'
                  : 'Abbrechen',
            ),
          ),
          FilledButton(
            onPressed: ready
                ? () => _publish(
                    usePartialEndpoint: !isFullSelection,
                    sceneIds: chosenIds.toList(),
                  )
                : null,
            child: Text(_busy ? 'Wird veröffentlicht' : 'Veröffentlichen'),
          ),
        ],
      ),
    );
  }

  String _partialLeadText({
    required bool first,
    required int selectedCount,
    required int totalCount,
    required ScriptDiff diff,
    required List<String> summary,
    required bool promotesPartial,
  }) {
    if (first) {
      if (selectedCount == 0) {
        return 'Wähle die Szenen aus, die das Ensemble als Drehbuch lesen '
            'soll – inkl. Text lernen und Besetzung. Nicht gewählte Szenen '
            'bleiben nur in deiner Arbeitsfassung.';
      }
      if (selectedCount == totalCount) {
        return 'Danach liest das ganze Ensemble alle $totalCount Szenen in '
            'der App – inkl. Text lernen und Besetzung.';
      }
      final rest = totalCount - selectedCount;
      return 'Danach liest das Ensemble '
          '${Fmt.count(selectedCount, 'Szene', 'Szenen')} als Drehbuch – '
          'inkl. Text lernen und Besetzung. '
          '${rest == 1 ? 'Die übrige Szene bleibt' : 'Die übrigen $rest Szenen bleiben'} '
          'nur in deiner Arbeitsfassung.';
    }
    if (promotesPartial) {
      return 'Alle Szenen entsprechen schon der veröffentlichten Ausgabe. '
          'Mit „Veröffentlichen“ gilt sie als vollständig.';
    }
    if (selectedCount == 0 && diff.isEmpty) {
      return 'Wähle die Szenen aus, die du neu veröffentlichen möchtest.';
    }
    if (diff.isEmpty) {
      return 'Das Ensemble liest die gewählten Szenen schon so.';
    }
    return summary.join(', ');
  }

  Widget _scenePicker(
    BuildContext context, {
    required List<_SceneGroup> groups,
    required List<String> choosableKeys,
    required ScriptSource source,
    required Set<String> lastIds,
    required Set<String> silentByScene,
    required Map<String, String> begins,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final allChosen =
        choosableKeys.isNotEmpty && _chosenKeys.length == choosableKeys.length;
    return RowSheet(
      children: [
        if (choosableKeys.length > 1)
          SheetRow(
            key: const ValueKey('publish-scenes-all'),
            leading: _Tick(
              _chosenKeys.isEmpty ? false : (allChosen ? true : null),
            ),
            title: 'Alle Szenen',
            titleStyle: StageText.rowStrong,
            trailing: const SizedBox.shrink(),
            checked: allChosen,
            onTap: _busy
                ? null
                : () => _chooseGroups(choosableKeys, !allChosen),
          ),
        for (final (i, group) in groups.indexed)
          _sceneRow(
            context,
            group: group,
            isFirst: i == 0,
            source: source,
            lastIds: lastIds,
            silentByScene: silentByScene,
            begins: begins,
            scheme: scheme,
          ),
      ],
    );
  }

  Widget _sceneRow(
    BuildContext context, {
    required _SceneGroup group,
    required bool isFirst,
    required ScriptSource source,
    required Set<String> lastIds,
    required Set<String> silentByScene,
    required Map<String, String> begins,
    required ColorScheme scheme,
  }) {
    final title = [
      sceneName(group.lead),
      ?begins[group.lead.id],
    ].join(' · ');
    final published = group.ids.any(lastIds.contains);
    final free = group.scenes.any((s) => s.isFree);
    if (free) {
      return SheetRow(
        key: ValueKey('publish-scene-${group.key}'),
        leading: Icon(Icons.edit_note_rounded, color: scheme.onSurfaceVariant),
        title: title,
        subtitle: published
            ? 'Bleibt wie veröffentlicht · Frei geschrieben, erst gliedern'
            : 'Frei geschrieben · Erst gliedern',
        trailing: Text(
          'Zur Szene',
          textAlign: TextAlign.end,
          style: StageText.chip.copyWith(color: scheme.primary),
        ),
        stackTrailing: true,
        onTap: _busy ? null : () => _goToScene(group.lead.id),
      );
    }
    final chosen = _chosenKeys.contains(group.key);
    final changed =
        !_editor.isDraft &&
        published &&
        _groupChanged(group, source, _lastSource, isFirst: isFirst);
    final missingRole = group.ids.any(silentByScene.contains);
    final subtitle = switch ((published, chosen, changed, missingRole)) {
      (true, false, _, true) => 'Bleibt wie veröffentlicht · Rolle fehlt',
      (true, false, true, false) => 'Bleibt wie veröffentlicht · geändert',
      (true, false, false, false) => 'Bereits veröffentlicht',
      (true, true, _, true) => 'Rolle fehlt',
      (true, true, true, false) => 'Geändert',
      (true, true, false, false) => 'Bereits veröffentlicht',
      (false, _, _, true) => 'Rolle fehlt',
      (false, true, _, false) => 'Wird neu veröffentlicht',
      (false, false, _, false) => null,
    };
    return SheetRow(
      key: ValueKey('publish-scene-${group.key}'),
      leading: _Tick(chosen),
      title: title,
      subtitle: subtitle,
      trailing: const SizedBox.shrink(),
      checked: chosen,
      onTap: _busy ? null : () => _chooseGroups([group.key], !chosen),
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick(this.on);
  final bool? on;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Icon(switch (on) {
      true => Icons.check_box_rounded,
      false => Icons.check_box_outline_blank_rounded,
      null => Icons.indeterminate_check_box_rounded,
    }, color: on == false ? scheme.onSurfaceVariant : scheme.primary);
  }
}

/// 'Szene 3', with its first words if it is one of [begins].
String _named(SourceScene scene, Map<String, String> begins) =>
    switch (begins[scene.id]) {
      null => sceneLabel(scene),
      final words => '${sceneLabel(scene)} („$words“)',
    };

/// Which scenes are written freely and so do not come along, or only as they
/// were when last put in order.
class _FreeScenes extends StatelessWidget {
  const _FreeScenes({
    required this.free,
    required this.order,
    required this.begins,
    required this.lines,
    required this.nothing,
    required this.onOpen,
  });
  final List<SourceScene> free, order;

  /// The first words of those without a title.
  final Map<String, String> begins;

  /// The scenes that have lines.
  final Set<String> lines;

  /// There is nothing else to publish.
  final bool nothing;
  final ValueChanged<String> onOpen;

  String _name(List<SourceScene> scenes) => scenes.length == 1
      ? sceneLabel(scenes.single)
      : 'Szenen ${sceneNumbers(scenes, order)}';

  @override
  Widget build(BuildContext context) {
    final old = free.where((s) => lines.contains(s.id)).toList();
    final bare = free.where((s) => !lines.contains(s.id)).toList();
    String goes(List<SourceScene> scenes, String how) =>
        '${_name(scenes)} ${scenes.length == 1 ? 'erscheint' : 'erscheinen'} '
        '$how.';
    final name = free.length == 1 ? _named(free.single, begins) : _name(free);
    return NoticeBar(
      '$name ${free.length == 1 ? 'ist' : 'sind'} noch frei '
      'geschrieben.',
      key: const ValueKey('publish-free'),
      detail: nothing
          ? 'Erst nach dem Gliedern gibt es etwas zu lesen.'
          : [
              'Der freie Text geht nicht mit.',
              if (old.isNotEmpty)
                goes(old, 'mit dem letzten gegliederten Stand'),
              if (bare.isNotEmpty) goes(bare, 'nur als Überschrift'),
            ].join(' '),
      icon: Icons.edit_note_rounded,
      tone: nothing ? NoticeTone.accent : NoticeTone.neutral,
      actionLabel: 'Zeigen',
      onAction: () => onOpen(free.first.id),
    );
  }
}
