import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/layout/breakpoints.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../../shared/widgets/visible_listenable_builder.dart';
import '../../events/admin/event_editor_screen.dart';
import 'attendance_draft.dart';
import 'attendance_view.dart';
import 'responses_view.dart';
import 'scene_planner_screen.dart';
import 'whole_words.dart';

enum EventPeopleTab { responses, attendance }

/// The people of one event on two tabs: how they answered, and who was
/// there. Changing the tab keeps everything as it is, also marks that are
/// not saved yet; the attendance tab then carries a dot.
class EventPeoplePage extends StatefulWidget {
  const EventPeoplePage({
    super.key,
    required this.controller,
    required this.event,
    required this.initialTab,
    this.initialFilter,
  });
  final AppController controller;
  final TheaterEvent event;
  final EventPeopleTab initialTab;

  /// See [ResponsesView.initialFilter].
  final String? initialFilter;

  @override
  State<EventPeoplePage> createState() => _EventPeoplePageState();
}

class _EventPeoplePageState extends State<EventPeoplePage>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(
    length: EventPeopleTab.values.length,
    initialIndex: widget.initialTab.index,
    vsync: this,
  );
  late var _tab = widget.initialTab;

  /// Begun with the first look at the attendance.
  AttendanceDraft? _draft;
  AttendanceDraft get _attendance =>
      _draft ??= AttendanceDraft(widget.controller, widget.event);

  /// What the back and the edit button take of the bar, with their gaps.
  static const _barButtons = 56.0 + 48 + 2 * 16;
  static const _clean = AlwaysStoppedAnimation(false);
  ValueListenable<bool> get _dirty => _draft?.dirty ?? _clean;

  AppController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    if (_tab == EventPeopleTab.attendance) _attendance;
    _tabs.addListener(_tabChanged);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _draft?.dispose();
    super.dispose();
  }

  void _tabChanged() {
    final tab = EventPeopleTab.values[_tabs.index];
    if (tab == _tab) return;
    // The keyboard of a search does not follow to the other list.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _tab = tab;
      if (tab == EventPeopleTab.attendance) _attendance;
    });
  }

  Future<void> _edit(TheaterEvent event) async {
    final route = Navigator.of(context);
    final result = await editEvent(context, _controller, event);
    // A deleted event leaves nobody to show here.
    if (result == EventEditorResult.deleted && mounted) route.pop();
  }

  void _planScenes(TheaterEvent event) => openPage(
    context,
    ScenePlannerScreen(controller: _controller, event: event),
  );

  /// Saves the marks and reports the result. They stay when it fails.
  Future<void> _save({bool openScenes = false}) async {
    final draft = _attendance;
    try {
      final outcome = await draft.save();
      if (!mounted) return;
      if (outcome != null) {
        showDone(
          context,
          outcomeText(
            outcome,
            done: 'Anwesenheit gespeichert.',
            queued: 'Anwesenheit vorgemerkt – wird bei Verbindung gesendet.',
          ),
        );
      }
      if (openScenes) _planScenes(draft.event);
    } catch (e) {
      if (mounted) showProblem(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _dirty,
    builder: (context, dirty, child) =>
        DiscardGuard(dirty: dirty, child: child!),
    child: VisibleListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final event = _controller.eventById(widget.event.id) ?? widget.event;
        final allowed = _controller.user?.can(eventsPermission) == true;
        // A title too long for the bar heads the lists instead, in full.
        final titleInBar = WholeWords.labelsFit(
          context,
          MediaQuery.sizeOf(context).width - _barButtons,
          [event.title],
          Theme.of(context).appBarTheme.titleTextStyle ?? StageText.detail,
        );
        return Scaffold(
          body: AdminScaffold(
            controller: _controller,
            permission: eventsPermission,
            title: titleInBar ? event.title : 'Termin',
            actions: [
              if (allowed && _controller.eventById(event.id) != null)
                IconButton(
                  tooltip: 'Termin bearbeiten',
                  onPressed: () => _edit(event),
                  icon: const Icon(Icons.edit_outlined),
                ),
            ],
            body: (context) => Column(
              children: [
                _TabRow(controller: _tabs, dirty: _dirty),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _KeptTab(
                        active: _tab == EventPeopleTab.responses,
                        builder: (context) => ResponsesView(
                          controller: _controller,
                          event: event,
                          initialFilter: widget.initialFilter,
                          showTitle: !titleInBar,
                          next: [
                            SheetRow(
                              icon: rowsWithoutIcons(context)
                                  ? null
                                  : Icons.auto_stories_outlined,
                              title: 'Szenen planen',
                              onTap: () => _planScenes(event),
                            ),
                          ],
                        ),
                      ),
                      _KeptTab(
                        active: _tab == EventPeopleTab.attendance,
                        builder: (context) => AttendanceView(
                          controller: _controller,
                          draft: _attendance,
                          onScenes: () => _save(openScenes: true),
                          showTitle: !titleInBar,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Nobody attends an event that is called off: there is nothing to
          // save, unless marks were set just before.
          bottomNavigationBar:
              allowed &&
                  _tab == EventPeopleTab.attendance &&
                  (!event.cancelled || _dirty.value)
              ? AttendanceBar(draft: _attendance, onSave: _save)
              : null,
        );
      },
    ),
  );
}

class _TabRow extends StatelessWidget {
  const _TabRow({required this.controller, required this.dirty});
  final TabController controller;

  /// Whether the attendance has marks that are not saved yet.
  final ValueListenable<bool> dirty;

  static const _side = StageSpace.xs, _dot = 7.0;
  static const _responses = 'Rückmeldungen', _attendance = 'Anwesenheit';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Tab tab(String label, [Widget? mark]) => Tab(
      child: WholeWords(
        // Both, so that the two labels keep the same size.
        texts: const [
          (_responses, StageText.button),
          (_attendance, StageText.button),
        ],
        inset: 2 * (_dot + StageSpace.xs),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // As wide as the dot on the other side: the label stays centred
            // and does not move when the dot appears.
            const SizedBox(width: _dot + StageSpace.xs),
            Flexible(child: Text(label, maxLines: 1, softWrap: false)),
            const SizedBox(width: StageSpace.xs),
            SizedBox(width: _dot, child: mark),
          ],
        ),
      ),
    );
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Breakpoints.compact),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: StageSpace.page(context)),
          child: TabBar(
            controller: controller,
            labelStyle: StageText.button,
            unselectedLabelStyle: StageText.button,
            labelPadding: const EdgeInsets.symmetric(horizontal: _side),
            indicatorSize: TabBarIndicatorSize.tab,
            // Straight ends: a rounded one would be a shape of its own.
            indicator: UnderlineTabIndicator(
              borderSide: BorderSide(width: 3, color: scheme.primary),
            ),
            dividerColor: scheme.outlineVariant,
            tabs: [
              tab(_responses),
              tab(
                _attendance,
                ValueListenableBuilder(
                  valueListenable: dirty,
                  builder: (context, dirty, _) => dirty
                      ? Icon(
                          Icons.circle,
                          size: _dot,
                          color: scheme.primary,
                          semanticLabel: 'nicht gespeichert',
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tab's content: built when first shown, then kept with its scroll
/// position and entries. While hidden it is neither rebuilt nor painted.
class _KeptTab extends StatefulWidget {
  const _KeptTab({required this.active, required this.builder});
  final bool active;
  final WidgetBuilder builder;

  @override
  State<_KeptTab> createState() => _KeptTabState();
}

class _KeptTabState extends State<_KeptTab> {
  Widget? _child;

  @override
  Widget build(BuildContext context) {
    if (widget.active) _child = widget.builder(context);
    final child = _child;
    if (child == null) return const SizedBox.shrink();
    return Offstage(
      offstage: !widget.active,
      child: TickerMode(enabled: widget.active, child: child),
    );
  }
}
