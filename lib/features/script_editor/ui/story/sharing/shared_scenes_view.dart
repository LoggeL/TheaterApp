import 'package:flutter/material.dart';

import '../../../../../shared/widgets.dart';
import '../../../../scripts/domain/reader_entries.dart';
import '../../../../scripts/domain/scene_sharing.dart';
import '../../../../scripts/domain/script_document.dart';
import '../../../../scripts/domain/script_roles.dart';
import '../../../../scripts/ui/annotations/cue_comments_screen.dart'
    show commentTime;
import '../../../../scripts/ui/widgets/cue_card.dart';
import '../../../../scripts/ui/widgets/reader_list.dart';
import '../../../../scripts/ui/widgets/scene_heading.dart';
import '../../planning/planning_parts.dart' show hasKeyboard;

/// Since when a shared scene reads as it does.
String standText(DateTime? at, {DateTime? now}) {
  if (at == null) return 'Wie veröffentlicht';
  final local = at.toLocal();
  final day = local.year == (now ?? DateTime.now()).year
      ? Fmt.dayMonth.format(local)
      : Fmt.dayMonthYear.format(local);
  return 'Stand vom $day, ${Fmt.time(local)}';
}

/// What the scene is called in a list: '3 · An der Haltestelle'.
String sharedSceneName(ScriptScene scene) => [
  if (scene.shownNumber.isNotEmpty) scene.shownNumber,
  if (scene.title.isNotEmpty) scene.title,
].join(' · ');

/// Where a remark is to be written, or which one is to be changed.
typedef RemarkPlace = ({
  ScriptScene scene,
  ScriptCue? cue,
  StoryRemark? remark,
});

/// The shared scenes as the reader shows a script: speakers, directions and
/// cues, the own role marked. With [onRemark] every line takes remarks; the
/// member's own stand below their line.
class SharedScenesView extends StatefulWidget {
  const SharedScenesView({
    super.key,
    required this.scenes,
    this.myRoleIds = const {},
    this.remarks = const [],
    this.head = const [],
    this.onRemark,
    required this.onRefresh,
  });
  final SharedScenes scenes;
  final Set<String> myRoleIds;
  final List<StoryRemark> remarks;

  /// Stands above the first scene.
  final List<Widget> head;
  final ValueChanged<RemarkPlace>? onRemark;
  final Future<void> Function() onRefresh;

  @override
  State<SharedScenesView> createState() => SharedScenesViewState();
}

class SharedScenesViewState extends State<SharedScenesView> {
  final _control = ReaderListController();
  late List<ReaderEntry> _entries;
  late ReaderCast _cast;

  ScriptDocument get _document => widget.scenes.document;

  /// The remarks by line, and by scene those without one.
  late Map<String, List<StoryRemark>> _onLine, _onScene;

  /// Those on scenes the member no longer sees.
  late List<StoryRemark> _elsewhere;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(SharedScenesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _read();
  }

  void _read() {
    _entries = readerEntries(
      _document,
      _document.cues.where((cue) => isReadableCue(cue) && !cue.isAutoMic),
      keepHeadings: _document.scenes,
    );
    _cast = ReaderCast(_document, widget.myRoleIds);
    final lines = {for (final entry in _entries) ?entry.cue?.id};
    final scenes = {for (final scene in _document.scenes) scene.id};
    _onLine = {};
    _onScene = {};
    _elsewhere = [];
    for (final remark in widget.remarks) {
      if (!scenes.contains(remark.sceneId)) {
        _elsewhere.add(remark);
      } else if (remark.blockId case final id? when lines.contains(id)) {
        (_onLine[id] ??= []).add(remark);
      } else {
        (_onScene[remark.sceneId] ??= []).add(remark);
      }
    }
  }

  /// Leads to the heading of a scene.
  void show(String sceneId) =>
      _showAt(_entries.indexWhere((entry) => entry.scene?.id == sceneId));

  /// Leads to a line.
  void showCue(String cueId) =>
      _showAt(_entries.indexWhere((entry) => entry.cue?.id == cueId));

  void _showAt(int at) {
    if (at < 0) return;
    MediaQuery.disableAnimationsOf(context)
        ? _control.jumpTo(at + 1)
        : _control.scrollTo(
            at + 1,
            duration: Durations.medium4,
            curve: Curves.easeInOutCubic,
          );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final side = pageSide(constraints.maxWidth);
      return RefreshIndicator(
        onRefresh: widget.onRefresh,
        child: ReaderList(
          controller: _control,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            side,
            StageSpace.s,
            side,
            StageSpace.xxl + MediaQuery.paddingOf(context).bottom,
          ),
          itemCount: _entries.length + (_elsewhere.isEmpty ? 1 : 2),
          itemBuilder: (context, i) => i == 0
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.head,
                )
              : i > _entries.length
              ? _rest()
              : switch (_entries[i - 1]) {
                  ReaderEntry(:final scene?) => _scene(context, scene),
                  final entry => _line(context, entry.cue!),
                },
        ),
      );
    },
  );

  Widget _scene(BuildContext context, ScriptScene scene) {
    final empty = !_entries.any((entry) => entry.cue?.sceneId == scene.id);
    final quiet = StageText.note.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SceneHeading(scene: scene, silent: _cast.isSilent(scene.id)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, StageSpace.s),
          child: Text(
            standText(widget.scenes.releasedAt(scene.id)),
            style: quiet,
          ),
        ),
        for (final remark in _onScene[scene.id] ?? const <StoryRemark>[])
          _remark(remark, scene, showQuote: remark.blockId != null),
        if (widget.onRemark case final onRemark?)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: TextButton.icon(
                key: ValueKey('remark-scene-${scene.id}'),
                style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                onPressed: () =>
                    onRemark((scene: scene, cue: null, remark: null)),
                icon: const Icon(Icons.add_comment_outlined, size: 18),
                label: const Text('Anmerkung zur Szene'),
              ),
            ),
          ),
        if (empty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, StageSpace.s, 16, 0),
            child: Text('In dieser Szene steht noch kein Text.', style: quiet),
          ),
      ],
    );
  }

  Widget _line(BuildContext context, ScriptCue cue) {
    final onRemark = widget.onRemark;
    void write() => onRemark?.call((
      scene: sceneOf(_document, cue.sceneId),
      cue: cue,
      remark: null,
    ));
    final card = CueCard(
      key: ValueKey('line-${cue.id}'),
      cue: cue,
      own:
          _cast.ownsLine(cue) ||
          _cast.silentCueIds.contains(cue.id) ||
          _cast.directionCueIds.contains(cue.id),
      active: false,
      bookmarked: false,
      fontScale: 1,
      dark: false,
      query: '',
      showActionsButton: onRemark != null && hasKeyboard,
      actionsLabel: 'Anmerkung schreiben',
      actionsIcon: Icons.add_comment_outlined,
      minHeight: 44,
      onTap: write,
      onActions: write,
      onBookmark: () {},
      onNote: () {},
      onComments: () {},
    );
    // Whoever only reads has nothing to tap.
    final line = onRemark == null
        ? IgnorePointer(child: card)
        : Semantics(onTapHint: 'Anmerkung schreiben', child: card);
    final remarks = _onLine[cue.id];
    if (remarks == null) return line;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        line,
        for (final remark in remarks)
          _remark(remark, sceneOf(_document, cue.sceneId), cue: cue),
      ],
    );
  }

  Widget _remark(
    StoryRemark remark,
    ScriptScene scene, {
    ScriptCue? cue,
    bool showQuote = false,
  }) => _RemarkCard(
    key: ValueKey('remark-${remark.id}'),
    remark: remark,
    showQuote: showQuote,
    onTap: widget.onRemark == null
        ? null
        : () => widget.onRemark!((scene: scene, cue: cue, remark: remark)),
  );

  Widget _rest() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionHead('Zu Szenen, die du nicht mehr siehst'),
      for (final remark in _elsewhere)
        _RemarkCard(
          key: ValueKey('remark-${remark.id}'),
          remark: remark,
          showQuote: true,
        ),
    ],
  );
}

/// One of the member's own remarks, below what it is about.
class _RemarkCard extends StatelessWidget {
  const _RemarkCard({
    super.key,
    required this.remark,
    this.showQuote = false,
    this.onTap,
  });
  final StoryRemark remark;

  /// The line it was about is not above it.
  final bool showQuote;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final facts = [
      remark.done ? 'Erledigt' : 'Deine Anmerkung',
      if (remark.at case final at?) commentTime(at, DateTime.now()),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: 16 + CueMark.width,
        bottom: StageSpace.m,
      ),
      child: Material(
        color: theme.cardTheme.color,
        borderRadius: StageRadius.controlAll,
        child: Semantics(
          container: true,
          button: onTap != null,
          onTapHint: onTap == null ? null : 'Anmerkung bearbeiten',
          child: InkWell(
            borderRadius: StageRadius.controlAll,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.all(StageSpace.m),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      remark.done
                          ? Icons.check_circle_outline_rounded
                          : Icons.mode_comment_outlined,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: StageSpace.s),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (showQuote && remark.quote.isNotEmpty)
                            Text(
                              '„${remark.quote}“',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: quiet.copyWith(
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          Text(
                            remark.text,
                            style: StageText.row.copyWith(
                              fontSize: 15,
                              height: 1.4,
                              fontWeight: FontWeight.w400,
                              color: remark.done
                                  ? scheme.onSurfaceVariant
                                  : scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(facts, style: quiet),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
