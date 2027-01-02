import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/one_line_segmented_button.dart';
import '../data/learn_preferences.dart';
import '../data/reader_preferences.dart';
import '../domain/line_learning.dart';
import '../domain/reader_entries.dart';
import '../domain/script_roles.dart';
import 'widgets/learning_blocks.dart';
import 'widgets/reader_sheet_frame.dart';

/// Learning one's own lines with cue cards: the line before is shown, the
/// own line stays hidden until the member asks for the first letters or the
/// whole line, then rates it. Works on the script stored on the device;
/// the progress stays on this device.
class LineLearningScreen extends StatefulWidget {
  const LineLearningScreen({
    super.key,
    required this.controller,
    required this.productionId,
  });
  final AppController controller;
  final String productionId;

  @override
  State<LineLearningScreen> createState() => _LineLearningScreenState();
}

class _LineLearningScreenState extends State<LineLearningScreen> {
  ScriptDocument? _document, _pendingDocument;
  String? _stamp, _readerId;
  bool _loading = false;
  String? _loadError;
  Set<String> _roles = {};
  Set<String>? _scenes;
  LearnOrder _order = LearnOrder.script;
  bool _skipMastered = false, _groups = true, _directions = true;
  LearnProgress _progress = const LearnProgress();
  double _fontScale = 1;
  LearnSession? _session;
  LearnHint _hint = LearnHint.hidden;

  AppController get _controller => widget.controller;
  bool get _sameMember => _controller.user?.id == _readerId;

  String get _title =>
      _controller.productions
          .where((p) => p.id == widget.productionId)
          .firstOrNull
          ?.title ??
      'Drehbuch';

  @override
  void initState() {
    super.initState();
    _readerId = _controller.user?.id;
    _stamp = _controller.scriptStamp(widget.productionId);
    _controller.addListener(_stampChanged);
    _document = _controller.scripts[widget.productionId];
    _readPreferences();
    if (_document == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _checkForUpdate();
      });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_stampChanged);
    super.dispose();
  }

  /// Drops scenes that are no longer in [doc] from an explicit selection, only
  /// in memory. Keeps `{}` ("Keine") empty and `null` ("Alle") intact.
  Set<String>? _sanitizeScenes(Set<String>? scenes, ScriptDocument? doc) {
    if (scenes == null || scenes.isEmpty || doc == null) return scenes;
    final known = {for (final s in doc.scenes) s.id};
    final kept = scenes.where(known.contains).toSet();
    return kept.isEmpty ? null : kept;
  }

  void _readPreferences() {
    final production = _controller.productions
        .where((p) => p.id == widget.productionId)
        .firstOrNull;
    final saved = LearnPreferences.read(
      _controller.preferences,
      widget.productionId,
      roles: _document?.roles ?? production?.roles ?? const [],
      personId: _controller.user?.personId,
    );
    _roles = saved.roles;
    _scenes = _sanitizeScenes(saved.scenes, _document);
    _order = saved.order;
    _skipMastered = saved.skipMastered;
    _groups = saved.groups;
    _directions = saved.directions;
    _progress = saved.progress;
    _fontScale = ReaderPreferences.read(
      _controller.preferences,
      widget.productionId,
    ).fontScale;
  }

  void _stampChanged() {
    if (!mounted || !_sameMember) return;
    final loaded = _controller.scripts[widget.productionId];
    if (loaded != null && !identical(loaded, _document)) {
      _adoptDocument(loaded);
    }
    final stamp = _controller.scriptStamp(widget.productionId);
    if (stamp == null || stamp == _stamp) return;
    _stamp = stamp;
    if (_document != null) _checkForUpdate();
  }

  Future<void> _checkForUpdate() async {
    try {
      await _controller.loadScript(widget.productionId, ifChanged: true);
    } catch (_) {
      return;
    }
    if (!mounted || !_sameMember) return;
    _adoptDocument(_controller.scripts[widget.productionId]);
  }

  void _adoptDocument(ScriptDocument? loaded) {
    if (loaded == null || identical(loaded, _document)) return;
    if (_session != null) {
      _pendingDocument = loaded;
      return;
    }
    setState(() {
      _pendingDocument = null;
      _document = loaded;
      _lines = null;
      _readPreferences();
    });
  }

  /// Loads the script once when it is not on the device yet.
  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      await _controller.loadScript(widget.productionId);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _loading = false;
      _stamp = _controller.scriptStamp(widget.productionId);
      _document = _controller.scripts[widget.productionId];
      _lines = null;
      if (_document == null) {
        _loadError =
            _controller.error ?? 'Das Drehbuch konnte nicht geladen werden.';
      } else {
        _readPreferences();
      }
    });
  }

  Future<void> _save(String name, Object? value) async {
    try {
      // Only this screen shows these: the app below need not rebuild.
      await _controller.setPreference(
        LearnPreferences.key(widget.productionId, name),
        value,
        notify: false,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Der Lernstand konnte nicht gespeichert werden.'),
          ),
        );
    }
  }

  /// The own lines by scene, kept until what they were read from changes.
  ({
    ScriptDocument document,
    Set<String> roles,
    bool groups,
    List<LearnCard> cards,
    Map<String, List<LearnCard>> byScene,
  })?
  _lines;

  /// All own lines of the chosen roles, before the scene filter.
  Map<String, List<LearnCard>> get _cardsByScene {
    final document = _document, last = _lines;
    if (document == null) return const {};
    if (last != null &&
        identical(last.document, document) &&
        identical(last.roles, _roles) &&
        last.groups == _groups) {
      return last.byScene;
    }
    final cards = learnCards(document, _roles, includeGroups: _groups);
    final byScene = <String, List<LearnCard>>{};
    for (final card in cards) {
      byScene.putIfAbsent(card.sceneId, () => []).add(card);
    }
    _lines = (
      document: document,
      roles: _roles,
      groups: _groups,
      cards: cards,
      byScene: byScene,
    );
    return byScene;
  }

  /// The own lines in the chosen scenes.
  List<LearnCard> get _cards => _cardsByScene.isEmpty
      ? const []
      : [
          for (final card in _lines!.cards)
            if (_scenes == null || _scenes!.contains(card.sceneId)) card,
        ];

  void _start(List<LearnCard> queue) {
    if (queue.isEmpty) return;
    setState(() {
      _session = LearnSession(queue);
      _hint = LearnHint.hidden;
    });
  }

  void _stop() => setState(() {
    _session = null;
    if (_pendingDocument case final next?) {
      _pendingDocument = null;
      _document = next;
      _lines = null;
      _readPreferences();
    }
  });

  void _showMore() {
    if (_session?.current == null) return;
    HapticFeedback.selectionClick();
    setState(() {
      _hint = switch (_hint) {
        LearnHint.hidden => LearnHint.initials,
        _ => LearnHint.full,
      };
    });
  }

  void _reveal() {
    if (_session?.current == null) return;
    HapticFeedback.selectionClick();
    setState(() => _hint = LearnHint.full);
  }

  void _answer(bool known) {
    final session = _session, card = session?.current;
    if (session == null || card == null || _hint != LearnHint.full) return;
    HapticFeedback.lightImpact();
    setState(() {
      _progress = _progress.rate(card.line, known: known);
      session.answer(known: known);
      _hint = LearnHint.hidden;
    });
    _save('progress', _progress.toJson());
  }

  Future<void> _resetProgress() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Lernstand zurücksetzen?'),
        content: const Text(
          'Alle Repliken dieses Stücks gelten danach wieder als neu. Das betrifft nur dieses Gerät.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Zurücksetzen'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _progress = const LearnProgress());
    await _save('progress', null);
  }

  String _names(Iterable<String> ids) {
    final names = roleNames(ids, _document?.roles ?? const []);
    return names.join(' & ');
  }

  Future<void> _chooseRoles() async {
    final doc = _document;
    if (doc == null) return;
    final assigned = assignedRoleIds(doc.roles, _controller.user?.personId);
    final chosen = {
      for (final role in doc.roles)
        if (_roles.any(
          (id) =>
              id.toUpperCase() == role.id.toUpperCase() ||
              id.toUpperCase() == role.name.toUpperCase(),
        ))
          role.id,
    };
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, update) => ReaderSheetFrame(
          title: 'Rolle wählen',
          subtitle: 'Du lernst die Repliken der gewählten Rollen.',
          footer: FilledButton(
            onPressed: () => Navigator.pop(sheet, chosen),
            child: const Text('Übernehmen'),
          ),
          child: ListView(
            shrinkWrap: true,
            padding: ReaderSheetFrame.padding.copyWith(bottom: 0),
            children: [
              RowSheet(
                leading: false,
                children: [
                  for (final role in doc.roles)
                    if (!isGroupSpeaker(role.id))
                      CheckboxListTile(
                        key: ValueKey('learn-role-${role.id}'),
                        value: chosen.contains(role.id),
                        onChanged: (value) => update(() {
                          if (value == true) {
                            chosen.add(role.id);
                          } else {
                            chosen.remove(role.id);
                          }
                        }),
                        title: Text(role.name.isEmpty ? role.id : role.name),
                        subtitle: assigned.contains(role.id)
                            ? const Text('Dir zugewiesen')
                            : role.actor.isEmpty
                            ? null
                            : Text(role.actor),
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _roles = result);
    await _save('roles', result.toList());
  }

  void _setScenes(Set<String>? scenes) {
    setState(() => _scenes = scenes);
    _save('scenes', scenes?.toList());
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return PopScope(
      canPop: session == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _stop();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: session == null ? null : 0,
          leading: session == null
              ? null
              : IconButton(
                  tooltip: 'Durchgang beenden',
                  onPressed: _stop,
                  icon: const Icon(Icons.close_rounded),
                ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Text lernen',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              Text(
                _title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          actions: [
            if (session == null && _document != null)
              PopupMenuButton<String>(
                tooltip: 'Weitere Aktionen',
                onSelected: (value) {
                  if (value == 'reset') _resetProgress();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'reset',
                    child: Text('Lernstand zurücksetzen'),
                  ),
                ],
              ),
          ],
        ),
        body: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_document == null) {
      if (_loading) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        child: SingleChildScrollView(
          child: EmptyState(
            icon: Icons.cloud_off_rounded,
            title: 'Noch kein Drehbuch auf dem Gerät.',
            message:
                _loadError ??
                'Öffne dieses Stück einmal mit Internetverbindung, um offline zu lernen.',
            action: FilledButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh),
              label: const Text('Erneut versuchen'),
            ),
          ),
        ),
      );
    }
    final session = _session;
    if (session == null) return _buildSetup(context);
    if (session.finished) return _buildFinished(context, session);
    return _buildCard(context, session);
  }

  /// The scrolling part of the page above its [bar].
  /// A new [scrollKey] starts at the top again.
  Widget _page({
    Key? scrollKey,
    required List<Widget> slivers,
    required Widget bar,
  }) {
    final side = StageSpace.page(context);
    return Column(
      children: [
        Expanded(
          child: SafeArea(
            top: false,
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: Breakpoints.readablePage,
                ),
                child: CustomScrollView(
                  key: scrollKey,
                  slivers: [
                    for (final sliver in slivers)
                      SliverPadding(
                        padding: EdgeInsets.symmetric(horizontal: side),
                        sliver: sliver,
                      ),
                    const SliverPadding(
                      padding: EdgeInsets.only(bottom: StageSpace.xl),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        bar,
      ],
    );
  }

  // ---------------------------------------------------------------- setup

  Widget _buildSetup(BuildContext context) {
    final byScene = _cardsByScene;
    final cards = _cards;
    final queue = learnQueue(
      cards,
      _progress,
      order: _order,
      skipMastered: _skipMastered,
    );
    final summary = _progress.summary(cards);
    final roleText = _names(_roles);
    return _page(
      slivers: [
        SliverList.list(
          children: [
            const SizedBox(height: StageSpace.s),
            RowSheet(
              children: [
                SheetRow(
                  key: const ValueKey('learn-roles'),
                  icon: Icons.person_outline_rounded,
                  title: roleText.isEmpty ? 'Keine Rolle gewählt' : roleText,
                  subtitle: _roles.isEmpty
                      ? 'Wähle die Rolle, deren Text du lernst.'
                      : _roles.length == 1
                      ? 'Deine Rolle · ändern'
                      : 'Deine Rollen · ändern',
                  onTap: _chooseRoles,
                ),
              ],
            ),
            if (_roles.isNotEmpty && byScene.isEmpty)
              const EmptyState(
                icon: Icons.speaker_notes_off_outlined,
                title: 'Keine Repliken gefunden.',
                message:
                    'Diese Rolle hat in der gespeicherten Fassung keinen Text.',
              ),
            if (byScene.isNotEmpty) ...[
              const SizedBox(height: StageSpace.m),
              LearnSummary(
                total: cards.length,
                fresh: summary.fresh,
                weak: summary.weak,
                mastered: summary.mastered,
              ),
              ..._buildOptions(),
              SectionHead(
                'Szenen',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: _scenes == null
                          ? null
                          : () => _setScenes(null),
                      child: const Text('Alle'),
                    ),
                    TextButton(
                      onPressed: _scenes?.isEmpty == true
                          ? null
                          : () => _setScenes({}),
                      child: const Text('Keine'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        if (byScene.isNotEmpty) SheetTileTheme(child: _buildScenes(byScene)),
      ],
      bar: BottomActionBar(
        message: _roles.isEmpty
            ? null
            : queue.isEmpty
            ? 'Keine Repliken in dieser Auswahl'
            : Fmt.count(queue.length, 'Replik', 'Repliken'),
        action: FilledButton.icon(
          key: const ValueKey('learn-start'),
          style: _bigButton,
          onPressed: _roles.isEmpty
              ? _chooseRoles
              : queue.isEmpty
              ? null
              : () => _start(queue),
          icon: Icon(
            _roles.isEmpty
                ? Icons.person_search_outlined
                : Icons.play_arrow_rounded,
          ),
          label: Text(_roles.isEmpty ? 'Rolle wählen' : 'Lernen'),
        ),
      ),
    );
  }

  Widget _buildScenes(Map<String, List<LearnCard>> byScene) {
    final scenes = [
      for (final scene in _document!.scenes)
        if (byScene.containsKey(scene.id)) scene,
    ];
    return SliverRowSheet.builder(
      leading: false,
      itemCount: scenes.length,
      itemBuilder: (context, index) {
        final scene = scenes[index];
        return CheckboxListTile(
          key: ValueKey('learn-scene-${scene.id}'),
          minTileHeight: 60,
          value: _scenes?.contains(scene.id) ?? true,
          onChanged: (value) {
            final next = {
              ..._scenes ?? {for (final s in scenes) s.id},
            };
            if (value == true) {
              next.add(scene.id);
            } else {
              next.remove(scene.id);
            }
            // Every scene again means all, new ones included.
            _setScenes(scenes.every((s) => next.contains(s.id)) ? null : next);
          },
          title: Text(scene.title),
          subtitle: Text(_sceneProgress(byScene[scene.id]!)),
        );
      },
    );
  }

  /// How the lines are asked.
  List<Widget> _buildOptions() {
    final groups = hasGroupLines(_document!);
    return [
      const SectionHead('Abfrage'),
      OneLineSegmentedButton<LearnOrder>(
        segments: [
          for (final order in LearnOrder.values)
            ButtonSegment(value: order, label: Text(order.label)),
        ],
        selected: {_order},
        onSelectionChanged: (value) {
          setState(() => _order = value.single);
          _save('order', _order.code);
        },
      ),
      const SizedBox(height: StageSpace.m),
      RowSheet(
        leading: false,
        children: [
          SwitchRow(
            first: true,
            title: 'Sichere Repliken auslassen',
            subtitle: 'Was du dreimal in Folge konntest',
            value: _skipMastered,
            onChanged: (value) {
              setState(() => _skipMastered = value);
              _save('skipMastered', value);
            },
          ),
          SwitchRow(
            last: !groups,
            title: 'Regieanweisungen zeigen',
            subtitle: 'Als Hinweis zwischen Stichwort und Text',
            value: _directions,
            onChanged: (value) {
              setState(() => _directions = value);
              _save('directions', value);
            },
          ),
          if (groups)
            SwitchRow(
              last: true,
              title: 'Gruppenrepliken mitlernen',
              subtitle: 'Zum Beispiel „ALLE“ oder „CHOR“',
              value: _groups,
              onChanged: (value) {
                setState(() => _groups = value);
                _save('groups', value);
              },
            ),
        ],
      ),
    ];
  }

  String _sceneProgress(List<LearnCard> cards) {
    final summary = _progress.summary(cards);
    final lines = Fmt.count(cards.length, 'Replik', 'Repliken');
    return summary.mastered == 0
        ? lines
        : '$lines · ${summary.mastered} sicher';
  }

  // ----------------------------------------------------------------- card

  Widget _buildCard(BuildContext context, LearnSession session) {
    final card = session.current!;
    final doc = _document!;
    final quiet = StageText.note.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final prompt = card.prompt;
    final textSize = 19 * _fontScale;
    final ownLabel = card.group
        ? card.line.role
        : _names(
            card.line.roles.where((r) => _roles.any((id) => _same(id, r))),
          );
    final partners = [
      for (final role in card.line.roles)
        if (!card.group && !_roles.any((id) => _same(id, role))) role,
    ];
    final progress = _progress.of(card.line);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _showMore,
        const SingleActivator(LogicalKeyboardKey.enter): _reveal,
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _answer(true),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _answer(false),
      },
      child: Focus(
        autofocus: true,
        child: Column(
          children: [
            LinearProgressIndicator(
              value: session.length == 0
                  ? 0
                  : session.position / session.length,
              minHeight: 3,
            ),
            Expanded(
              child: _page(
                scrollKey: ValueKey(session.position),
                slivers: [
                  SliverList.list(
                    children: [
                      const SizedBox(height: StageSpace.l),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              sceneTitle(doc, card.sceneId),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: quiet,
                            ),
                          ),
                          const SizedBox(width: StageSpace.m),
                          Text(
                            '${session.position + 1} / ${session.length}',
                            semanticsLabel:
                                'Karte ${session.position + 1} von ${session.length}',
                            style: quiet,
                          ),
                        ],
                      ),
                      const SizedBox(height: StageSpace.m),
                      CuePanel(
                        label: prompt == null
                            ? 'SZENENBEGINN'
                            : card.promptIsOwn
                            ? 'DEIN VORHERIGER SATZ · ${_speaker(prompt)}'
                            : 'STICHWORT · ${_speaker(prompt)}',
                        text: prompt?.text ?? sceneTitle(doc, card.sceneId),
                        directions: [
                          if (_directions)
                            for (final direction in card.directions)
                              direction.text,
                        ],
                        textSize: textSize,
                      ),
                      const SizedBox(height: StageSpace.m),
                      OwnLinePanel(
                        label: [
                          'DEIN TEXT · ${ownLabel.isEmpty ? card.line.role : ownLabel}',
                          if (partners.isNotEmpty) 'mit ${_names(partners)}',
                        ].join(' '),
                        hint: _hint,
                        text: card.line.text,
                        textSize: textSize,
                        onTap: _hint == LearnHint.full ? null : _showMore,
                      ),
                      const SizedBox(height: StageSpace.m),
                      Text(
                        [
                          if (doc.isChanged(card.line))
                            'Text in der neuesten Ausgabe geändert',
                          if (progress.isNew)
                            'Neu'
                          else ...[
                            if (progress.mastered) 'Sitzt',
                            '${progress.known} von ${progress.seen} gekonnt',
                          ],
                        ].join(' · '),
                        textAlign: TextAlign.center,
                        style: quiet,
                      ),
                    ],
                  ),
                ],
                bar: _hint == LearnHint.full
                    ? _choice(
                        secondary: OutlinedButton.icon(
                          key: const ValueKey('learn-again'),
                          style: _bigButton,
                          onPressed: () => _answer(false),
                          icon: const Icon(Icons.replay_rounded),
                          label: const Text('Nochmal'),
                        ),
                        action: FilledButton.icon(
                          key: const ValueKey('learn-known'),
                          style: _bigButton.merge(
                            FilledButton.styleFrom(
                              backgroundColor: StageTheme.green,
                              foregroundColor: Colors.white,
                            ),
                          ),
                          onPressed: () => _answer(true),
                          icon: const Icon(Icons.check_rounded),
                          label: const Text('Konnte ich'),
                        ),
                      )
                    : _choice(
                        secondary: OutlinedButton.icon(
                          key: const ValueKey('learn-hint'),
                          style: _bigButton,
                          onPressed: _hint == LearnHint.hidden
                              ? _showMore
                              : null,
                          icon: const Icon(Icons.lightbulb_outline_rounded),
                          label: const Text('Hinweis'),
                        ),
                        action: FilledButton.icon(
                          key: const ValueKey('learn-reveal'),
                          style: _bigButton,
                          onPressed: _reveal,
                          icon: const Icon(Icons.visibility_outlined),
                          label: const Text('Aufdecken'),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The two buttons of a card. They stay side by side where large text would
  /// stack them although the screen is wide and the height is needed.
  Widget _choice({required Widget secondary, required Widget action}) {
    final size = MediaQuery.sizeOf(context);
    if (!StageText.isLarge(context) || size.width < 480 || size.height > 600) {
      return BottomActionBar(secondary: secondary, action: action);
    }
    return BottomActionBar(
      action: Row(
        children: [
          Expanded(child: secondary),
          const SizedBox(width: StageSpace.m),
          Expanded(child: action),
        ],
      ),
    );
  }

  /// Large buttons for the thumb zone.
  static const _bigButton = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, 56)),
  );

  static bool _same(String a, String b) =>
      a.trim().toUpperCase() == b.trim().toUpperCase();

  String _speaker(ScriptCue cue) {
    if (cue.roles.isEmpty) return cue.role;
    final names = _names(cue.roles);
    return names.isEmpty ? cue.role : names;
  }

  // ------------------------------------------------------------- finished

  Widget _buildFinished(BuildContext context, LearnSession session) {
    final summary = _progress.summary(_cards);
    final missed = session.missed;
    final overview = OutlinedButton(
      key: const ValueKey('learn-overview'),
      onPressed: _stop,
      child: const Text('Zur Übersicht'),
    );
    return Column(
      children: [
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              child: EmptyState(
                icon: Icons.emoji_events_outlined,
                title: 'Durchgang geschafft.',
                message: [
                  '${session.known} gekonnt · ${session.again}× nochmal',
                  '${summary.mastered} von ${_cards.length} Repliken sitzen.',
                ].join('\n'),
                action: overview,
              ),
            ),
          ),
        ),
        if (missed.isNotEmpty)
          BottomActionBar(
            message: Fmt.count(
              missed.length,
              'schwache Replik',
              'schwache Repliken',
            ),
            action: FilledButton.icon(
              key: const ValueKey('learn-repeat-missed'),
              style: _bigButton,
              onPressed: () => _start(List.of(missed)),
              icon: const Icon(Icons.replay_rounded),
              label: const Text('Wiederholen'),
            ),
          ),
      ],
    );
  }
}
