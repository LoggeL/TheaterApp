import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../shared/feedback.dart';
import '../../../../shared/widgets.dart';
import '../../../scripts/ui/annotations/cue_comments_screen.dart'
    show commentTime;
import '../../domain/planning/note_list.dart';
import '../../domain/planning/printouts.dart';
import '../../domain/planning/scene_plan.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../../state/scene_sharing.dart';
import '../actions/written_guard.dart';
import '../story/sharing/sharing_frame.dart' show sharingProblem;
import '../undo_message.dart';
import 'planning_parts.dart';

/// Asks for a note on a line, scene or role; returns its id, or null when
/// nothing was written.
Future<String?> showNoteSheet(
  BuildContext context, {
  required ScriptEditor editor,
  required NoteTarget on,
  required String target,
}) async {
  final place = _Place.find(editor.source, on, target);
  final text = await showDialog<String>(
    context: context,
    builder: (_) => _NoteDialog(place: place?.label ?? ''),
  );
  return text == null
      ? null
      : editor.addNote(on: on, target: target, text: text);
}

/// Something a note can be pinned to, and how the lists call it.
class _Place {
  const _Place(this.on, this.id, this.label);
  final NoteTarget on;
  final String id, label;

  static _Place? find(ScriptSource source, NoteTarget on, String id) {
    switch (on) {
      case NoteTarget.scene:
        for (final scene in source.scenes) {
          if (scene.id == id) return _Place(on, id, sceneName(scene));
        }
      case NoteTarget.role:
        for (final role in source.roles) {
          if (role.id == id) return _Place(on, id, role.name);
        }
      case NoteTarget.block:
        for (final block in source.blocks) {
          if (block.id != id) continue;
          final roles = {for (final r in source.roles) r.id: r};
          return _Place(on, id, lineLabel(block, roles, length: 40));
        }
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is _Place && other.on == on && other.id == id;
  @override
  int get hashCode => Object.hash(on, id);
}

/// The beginning of a line with who speaks it: 'MARTA: Halt lieber …'.
String lineLabel(
  SourceBlock block,
  Map<String, SourceRole> roles, {
  int length = 60,
}) {
  final text = excerpt(block.text, empty: 'Leere Zeile', length: length);
  final speaker = speakersOf(block, roles);
  return speaker.isEmpty ? text : '$speaker: $text';
}

/// What is written about a script but not taken over yet. The column on the
/// right shows one tab at a time; a note begun there waits for its return.
class _Drafts {
  static final _of = Expando<_Drafts>();
  static _Drafts of(ScriptEditor editor) => _of[editor] ??= _Drafts();

  String note = '';
  _Place? place;

  /// Notes being changed: what they said, and what is written now.
  final changes = <String, ({String from, String text})>{};
}

/// A remark of a reviewer, and what is still there of its place.
class _PlacedRemark {
  const _PlacedRemark(this.remark, this.scene, this.block);
  final StoryRemark remark;
  final SourceScene? scene;
  final SourceBlock? block;
}

/// The open or done remarks in the order of the play: per scene first those on
/// all of it, then those on its lines, the oldest first. Last come those whose
/// scene is gone.
List<_PlacedRemark> _arrangeRemarks(
  ScriptSource source,
  List<StoryRemark> remarks, {
  required bool done,
}) {
  final wanted = remarks.where((r) => r.done == done).toList();
  if (wanted.isEmpty) return const [];
  final scenes = {for (final (i, s) in source.scenes.indexed) s.id: (i, s)};
  final blocks = {for (final (i, b) in source.blocks.indexed) b.id: (i, b)};
  final placed = [
    for (final (i, remark) in wanted.indexed)
      (
        scene: scenes[remark.sceneId]?.$1 ?? scenes.length,
        line: blocks[remark.blockId]?.$1 ?? -1,
        nth: i,
        remark: _PlacedRemark(
          remark,
          scenes[remark.sceneId]?.$2,
          blocks[remark.blockId]?.$2,
        ),
      ),
  ];
  placed.sort((a, b) {
    if (a.scene != b.scene) return a.scene - b.scene;
    if (a.line != b.line) return a.line - b.line;
    return a.nth - b.nth;
  });
  return [for (final at in placed) at.remark];
}

/// The notes in the margin: open or done, in the order of the play, with the
/// way to where they belong.
class NotesPanel extends StatefulWidget {
  const NotesPanel({
    super.key,
    required this.editor,
    this.onOpenBlock,
    this.onOpenScene,
    this.currentBlockId,
    this.sharing,
  });
  final ScriptEditor editor;

  /// Brings the remarks of reviewers, which stand above the notes.
  final SceneSharing? sharing;
  final ValueChanged<String>? onOpenBlock, onOpenScene;

  /// Where one is writing; new notes go there unless another place is chosen.
  final String? currentBlockId;

  @override
  State<NotesPanel> createState() => _NotesPanelState();
}

class _NotesPanelState extends State<NotesPanel> {
  bool _done = false;
  late final _drafts = _Drafts.of(widget.editor);
  late final _text = TextEditingController(text: _drafts.note);
  final _field = FocusNode();
  late _Place? _chosen = _drafts.place;

  @override
  void initState() {
    super.initState();
    _drafts;
  }

  @override
  void dispose() {
    _drafts
      ..note = _text.text
      ..place = _text.text.trim().isEmpty ? null : _chosen;
    _text.dispose();
    _field.dispose();
    super.dispose();
  }

  void _add(_Place place) {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    widget.editor.addNote(on: place.on, target: place.id, text: text);
    _text.clear();
    announce(context, 'Randnotiz angelegt');
    if (_done) setState(() => _done = false);
  }

  void _delete(SourceNote note) {
    widget.editor.deleteNote(note.id);
    showUndo(
      ScaffoldMessenger.of(context),
      widget.editor,
      'Randnotiz gelöscht',
    );
  }

  void _open(PlacedNote note) {
    if (note.block != null) {
      widget.onOpenBlock?.call(note.block!.id);
    } else if (note.scene != null) {
      widget.onOpenScene?.call(note.scene!.id);
    }
  }

  /// Where the remark belongs: its line, or else its scene.
  VoidCallback? _way(_PlacedRemark at) => switch (at) {
    _PlacedRemark(:final block?) when widget.onOpenBlock != null =>
      () => widget.onOpenBlock!(block.id),
    _PlacedRemark(:final scene?) when widget.onOpenScene != null =>
      () => widget.onOpenScene!(scene.id),
    _ => null,
  };

  Future<void> _settle(StoryRemark remark, bool done) async {
    try {
      await widget.sharing!.settle(remark.id, done: done);
    } catch (error) {
      if (mounted) showProblem(context, sharingProblem(error, sent: true));
    }
  }

  bool _canOpen(PlacedNote note) =>
      note.block != null && widget.onOpenBlock != null ||
      note.scene != null && widget.onOpenScene != null;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.sharing]),
    builder: (context, _) => SourceBuilder(
      editor: widget.editor,
      notes: true,
      make: (source) => (
        source: source,
        open: arrangeNotes(source),
        done: arrangeNotes(source, done: true),
        roles: {for (final r in source.roles) r.id: r},
      ),
      builder: (context, view) {
        int count(List<NoteGroup> groups) =>
            groups.fold(0, (sum, g) => sum + g.notes.length);
        final all = widget.sharing?.remarks ?? const <StoryRemark>[];
        final waiting = widget.sharing?.open ?? 0;
        final open = count(view.open) + waiting;
        final done = count(view.done) + all.length - waiting;
        final showDone = _done && done > 0;
        final groups = showDone ? view.done : view.open;
        final remarks = _arrangeRemarks(view.source, all, done: showDone);
        final rows = <Object>[
          if (remarks.isNotEmpty) ...['Von Reviewern', ...remarks],
          if (remarks.isNotEmpty && groups.isNotEmpty) 'Eure Randnotizen',
          for (final group in groups) ...[group, ...group.notes],
        ];
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                StageSpace.l,
                StageSpace.m,
                StageSpace.l,
                0,
              ),
              sliver: SliverList.list(
                children: [
                  _composer(context, view.source),
                  if (done > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.m),
                      child: FilterChips<bool>(
                        options: [
                          FilterOption(false, 'Offen', count: open),
                          FilterOption(true, 'Erledigt', count: done),
                        ],
                        selected: showDone,
                        onSelected: (value) => setState(() => _done = value),
                      ),
                    ),
                  if (rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: StageSpace.m),
                      child: EmptyRow(
                        done > 0
                            ? 'Alles abgehakt.'
                            : 'Noch keine Randnotizen. Das Ensemble sieht sie nicht.',
                      ),
                    ),
                ],
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                StageSpace.l,
                0,
                StageSpace.l,
                StageSpace.xl,
              ),
              sliver: SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) => switch (rows[i]) {
                  final String title => SectionHead(title),
                  final _PlacedRemark at => _RemarkTile(
                    key: ValueKey('remark-${at.remark.id}'),
                    at: at,
                    onOpen: _way(at),
                    onDone: (done) => _settle(at.remark, done),
                  ),
                  final NoteGroup group => _GroupHead(group: group),
                  final PlacedNote note => _NoteTile(
                    key: ValueKey(note.note.id),
                    note: note,
                    drafts: _drafts,
                    place: switch (note) {
                      PlacedNote(:final block?) => lineLabel(block, view.roles),
                      PlacedNote(:final role?) => role.name,
                      _ => null,
                    },
                    onOpen: _canOpen(note) ? () => _open(note) : null,
                    onDone: (value) =>
                        widget.editor.updateNote(note.note.id, done: value),
                    onText: (text, {required from}) => widget.editor.writeText(
                      EntryType.note,
                      note.note.id,
                      'text',
                      text,
                      from: from,
                    ),
                    exists: () => widget.editor.source.notes.any(
                      (n) => n.id == note.note.id,
                    ),
                    onDelete: () => _delete(note.note),
                  ),
                  _ => null,
                },
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _composer(BuildContext context, ScriptSource source) {
    final scheme = Theme.of(context).colorScheme;
    final chosen = _chosen, current = widget.currentBlockId;
    final here = current == null
        ? null
        : _Place.find(source, NoteTarget.block, current);
    final place =
        (chosen == null ? null : _Place.find(source, chosen.on, chosen.id)) ??
        here ??
        (source.scenes.isEmpty
            ? null
            : _Place.find(source, NoteTarget.scene, source.scenes.first.id));
    if (place == null) return const SizedBox.shrink();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () =>
            _add(place),
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): () =>
            _add(place),
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('note-text'),
            controller: _text,
            focusNode: _field,
            minLines: 2,
            maxLines: 8,
            maxLength: 2000,
            buildCounter: nearLimitCounter,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'Neue Randnotiz, nur für euch Schreibende',
              contentPadding: EdgeInsets.all(StageSpace.m),
            ),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              PopupMenuButton<_Place>(
                tooltip: 'Wozu die Randnotiz gehört',
                onSelected: (value) {
                  setState(() => _chosen = value == here ? null : value);
                  _field.requestFocus();
                },
                itemBuilder: (_) => [
                  if (here != null) ...[
                    PopupMenuItem(value: here, child: Text(here.label)),
                    const PopupMenuDivider(),
                  ],
                  for (final scene in source.scenes)
                    PopupMenuItem(
                      value: _Place(
                        NoteTarget.scene,
                        scene.id,
                        sceneName(scene),
                      ),
                      child: Text(sceneName(scene)),
                    ),
                  if (source.roles.isNotEmpty) const PopupMenuDivider(),
                  for (final role in source.roles)
                    PopupMenuItem(
                      value: _Place(NoteTarget.role, role.id, role.name),
                      child: Text(role.name),
                    ),
                ],
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 44,
                    maxWidth: 240,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.push_pin_outlined,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          place.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: StageText.note.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.arrow_drop_down_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
              ValueListenableBuilder(
                valueListenable: _text,
                builder: (context, text, _) => TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  onPressed: text.text.trim().isEmpty
                      ? null
                      : () => _add(place),
                  child: const Text('Anlegen'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _GroupHead extends StatelessWidget {
  const _GroupHead({required this.group});
  final NoteGroup group;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: StageSpace.l, bottom: StageSpace.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              group.title,
              style: StageText.chip.copyWith(color: scheme.onSurface),
            ),
          ),
          if (group.lost)
            Text(
              'Was hier stand, wurde gelöscht.',
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

/// What a reviewer wrote, with the words it is about: they may read
/// differently by now.
class _RemarkTile extends StatelessWidget {
  const _RemarkTile({
    super.key,
    required this.at,
    required this.onOpen,
    required this.onDone,
  });
  final _PlacedRemark at;
  final VoidCallback? onOpen;
  final ValueChanged<bool> onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final _PlacedRemark(:remark, :scene, :block) = at;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final place = [
      scene == null ? 'Szene gelöscht' : sceneName(scene),
      if (scene != null && remark.blockId != null && block == null)
        'Zeile gelöscht',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: StageSpace.s),
      child: Material(
        color: theme.cardTheme.color,
        borderRadius: StageRadius.controlAll,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              label: remark.done ? 'Wieder öffnen' : 'Abhaken',
              child: SizedBox.square(
                dimension: 44,
                child: Checkbox(
                  value: remark.done,
                  onChanged: (value) => onDone(value ?? false),
                ),
              ),
            ),
            Expanded(
              child: Semantics(
                container: true,
                button: onOpen != null,
                hint: onOpen == null ? null : 'Zur Stelle',
                child: InkWell(
                  borderRadius: StageRadius.controlAll,
                  onTap: onOpen,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: 44,
                      minWidth: double.infinity,
                    ),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(
                        top: 11,
                        bottom: 11,
                        end: StageSpace.m,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(place, style: quiet),
                          if (remark.quote.isNotEmpty)
                            Text(
                              '„${remark.quote}“',
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: quiet.copyWith(
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                          const SizedBox(height: 2),
                          Text(
                            remark.text,
                            style: StageText.row.copyWith(
                              fontSize: 15,
                              height: 1.4,
                              fontWeight: FontWeight.w400,
                              color: remark.done
                                  ? scheme.onSurfaceVariant
                                  : scheme.onSurface,
                              decoration: remark.done
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (remark.by.isNotEmpty) remark.by,
                              if (remark.at case final at?)
                                commentTime(at, DateTime.now()),
                            ].join(' · '),
                            style: quiet.copyWith(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoteTile extends StatefulWidget {
  const _NoteTile({
    super.key,
    required this.note,
    required this.drafts,
    required this.place,
    required this.onOpen,
    required this.onDone,
    required this.onText,
    required this.exists,
    required this.onDelete,
  });
  final PlacedNote note;
  final _Drafts drafts;

  /// The line or role; a note on the scene stands right below its heading.
  final String? place;
  final VoidCallback? onOpen;
  final ValueChanged<bool> onDone;
  final void Function(String text, {required String from}) onText;

  /// Whether nobody has deleted the note.
  final bool Function() exists;
  final VoidCallback onDelete;

  @override
  State<_NoteTile> createState() => _NoteTileState();
}

class _NoteTileState extends State<_NoteTile> {
  TextEditingController? _editing;

  /// What the note said when writing began.
  String _from = '';

  @override
  void initState() {
    super.initState();
    final id = widget.note.note.id;
    if (widget.drafts.changes.remove(id) case (:final from, :final text)) {
      _from = from;
      _editing = TextEditingController(text: text);
    }
  }

  @override
  void dispose() {
    if (_editing case final editing?) {
      final text = editing.text.trim(), from = _from, tile = widget;
      if (text != from) {
        tile.drafts.changes[tile.note.note.id] = (
          from: from,
          text: editing.text,
        );
      }
      editing.dispose();
      // Deleted by somebody else in the middle of writing.
      if (text.isNotEmpty && text != from) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (tile.exists()) return;
          tile.drafts.changes.remove(tile.note.note.id);
          tile.onText(text, from: from);
        });
      }
    }
    super.dispose();
  }

  void _edit() => setState(() {
    _from = widget.note.note.text;
    _editing = TextEditingController(text: _from);
  });

  void _close({bool save = false}) {
    final text = _editing!.text.trim();
    if (save && text.isNotEmpty && text != _from) {
      widget.onText(text, from: _from);
    }
    final old = _editing!;
    setState(() => _editing = null);
    // The field still shows it until this frame is over.
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final note = widget.note.note;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final when = [
      if (note.byName.isNotEmpty) note.byName,
      if (note.at case final at?) commentTime(at, DateTime.now()),
    ].join(' · ');
    final editing = _editing;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.place case final place?)
          Text(
            place,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: quiet.copyWith(fontStyle: FontStyle.italic),
          ),
        Text(
          note.text,
          style: StageText.row.copyWith(
            fontSize: 15,
            height: 1.4,
            fontWeight: FontWeight.w400,
            color: note.done ? scheme.onSurfaceVariant : scheme.onSurface,
            decoration: note.done ? TextDecoration.lineThrough : null,
          ),
        ),
        if (when.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(when, style: quiet.copyWith(fontSize: 12)),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: StageSpace.s),
      child: Material(
        color: theme.cardTheme.color,
        borderRadius: StageRadius.controlAll,
        child: editing != null
            ? _editor(editing)
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    label: note.done ? 'Wieder öffnen' : 'Abhaken',
                    child: SizedBox.square(
                      dimension: 44,
                      child: Checkbox(
                        value: note.done,
                        onChanged: (value) => widget.onDone(value ?? false),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Semantics(
                      container: true,
                      button: widget.onOpen != null,
                      hint: widget.onOpen == null ? null : 'Zur Stelle',
                      child: InkWell(
                        borderRadius: StageRadius.controlAll,
                        onTap: widget.onOpen,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: 44,
                            minWidth: double.infinity,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            child: text,
                          ),
                        ),
                      ),
                    ),
                  ),
                  PopupMenuButton<VoidCallback>(
                    tooltip: 'Randnotiz bearbeiten oder löschen',
                    icon: Icon(
                      Icons.more_vert,
                      size: 20,
                      color: scheme.onSurfaceVariant,
                    ),
                    onSelected: (action) => action(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: _edit,
                        child: const Text('Bearbeiten'),
                      ),
                      if (widget.onOpen case final open?)
                        PopupMenuItem(
                          value: open,
                          child: const Text('Zur Stelle'),
                        ),
                      PopupMenuItem(
                        value: widget.onDelete,
                        child: const Text('Löschen'),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  Widget _editor(TextEditingController text) => CallbackShortcuts(
    bindings: {
      // Only „Abbrechen“ gives up what was written.
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          _close(save: true),
      const SingleActivator(LogicalKeyboardKey.enter, control: true): () =>
          _close(save: true),
      const SingleActivator(LogicalKeyboardKey.enter, meta: true): () =>
          _close(save: true),
    },
    child: Padding(
      padding: const EdgeInsets.all(StageSpace.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: text,
            autofocus: true,
            minLines: 2,
            maxLines: 8,
            maxLength: 2000,
            buildCounter: nearLimitCounter,
            decoration: const InputDecoration(
              hintText: 'Randnotiz',
              contentPadding: EdgeInsets.all(StageSpace.m),
            ),
          ),
          const SizedBox(height: StageSpace.xs),
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              TextButton(onPressed: _close, child: const Text('Abbrechen')),
              TextButton(
                onPressed: () => _close(save: true),
                child: const Text('Übernehmen'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.place});
  final String place;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final text = _text.text.trim();
    if (text.isNotEmpty) Navigator.pop(context, text);
  }

  @override
  Widget build(BuildContext context) => WrittenGuard(
    fields: [_text],
    child: AlertDialog(
      scrollable: true,
      title: const Text('Randnotiz'),
      content: SizedBox(
        width: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.place.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: StageSpace.m),
                child: Text(
                  widget.place,
                  style: StageText.note.copyWith(
                    fontStyle: FontStyle.italic,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter, control: true):
                    _save,
                const SingleActivator(LogicalKeyboardKey.enter, meta: true):
                    _save,
              },
              child: TextField(
                controller: _text,
                autofocus: true,
                minLines: 3,
                maxLines: 8,
                maxLength: 2000,
                buildCounter: nearLimitCounter,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Das Ensemble sieht sie nicht',
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        ValueListenableBuilder(
          valueListenable: _text,
          builder: (context, text, _) => FilledButton(
            onPressed: text.text.trim().isEmpty ? null : _save,
            child: const Text('Anfügen'),
          ),
        ),
      ],
    ),
  );
}
