import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/app_controller.dart';
import '../../../../shared/feedback.dart';
import '../../../../shared/widgets.dart';
import '../../../../shared/widgets/one_line_segmented_button.dart';
import '../../../script_editor/domain/script_source.dart';
import '../../data/script_writing.dart';
import '../../domain/cue_category.dart';
import '../../domain/production.dart';
import '../../domain/script_document.dart';
import '../../domain/script_roles.dart';

/// Changes a line of the published script or adds a cue beside one, for
/// everybody at once. Pops with the id of the line once it is saved.
class LiveLineScreen extends StatefulWidget {
  const LiveLineScreen({
    super.key,
    required this.controller,
    required this.document,
    required this.cue,
    this.adding = false,
    this.covered = false,
  });
  final AppController controller;
  final ScriptDocument document;

  /// The line to change, or the one the new cue goes beside.
  final ScriptCue cue;
  final bool adding;

  /// The member is learning [cue], so it is not quoted.
  final bool covered;

  @override
  State<LiveLineScreen> createState() => _LiveLineScreenState();
}

class _LiveLineScreenState extends State<LiveLineScreen> {
  late final _live = LiveScript(
    widget.controller,
    widget.document.productionId,
  );
  late final _text = TextEditingController(
    text: widget.adding ? '' : widget.cue.text,
  );
  final _textFocus = FocusNode();
  final _textKey = GlobalKey(),
      _rolesKey = GlobalKey(),
      _otherKey = GlobalKey();
  bool get _cuesOnly => _live.cuesOnly;
  late final _id = widget.adding ? newScriptId() : widget.cue.id;
  late BlockKind _kind = widget.adding
      ? BlockKind.lighting
      : BlockKind.parse(widget.cue.kind);
  late BlockKind _firstKind = _kind;
  late Set<String> _roles = widget.adding ? {} : widget.cue.roles.toSet();
  bool _before = false;

  /// The line in the script that is being written; in [_cuesOnly] as it is
  /// read.
  SourceBlock? _base;

  /// The roles of that script; the published one may lack some of them.
  List<SourceRole> _written = const [];

  /// Another text for the same line: written but not published yet, or, as a
  /// [_conflict], saved by somebody else in the meantime.
  SourceBlock? _other;
  bool _conflict = false;

  /// The member decided for their text over [_other]: it is sent as it
  /// stands, changed or not.
  bool _decided = false;

  /// The line is gone from the script that is being written.
  bool _gone = false;
  bool _saving = false;
  String? _error;

  bool get _spoken => !widget.adding && _kind == BlockKind.dialogue;
  bool get _rolesChanged =>
      _spoken && (_decided || !setEquals(_roles, widget.cue.roles.toSet()));
  bool get _kindChanged => !widget.adding && (_decided || _kind != _firstKind);
  bool get _textChanged =>
      _decided || _text.text.trim() != widget.cue.text.trim();
  bool get _dirty =>
      !_saving &&
      (widget.adding
          ? _text.text.trim().isNotEmpty
          : _textChanged || _rolesChanged || _kindChanged);

  @override
  void initState() {
    super.initState();
    if (_cuesOnly) {
      if (!widget.adding) _base = LiveScript.asRead(widget.cue);
      return;
    }
    // Loads while one is writing; if it fails, saving asks again.
    _load().ignore();
  }

  @override
  void dispose() {
    _text.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final block = await _live.block(widget.cue.id);
    final roles = (await _live.source()).roles;
    if (!mounted || widget.adding || _base != null) return;
    setState(() {
      _base = block;
      _written = roles;
      _gone = block == null;
      if (block == null) return;
      // Lines of the old table may have a category of their own.
      final known = BlockKind.values.asNameMap().containsKey(widget.cue.kind);
      if (!known && !_kindChanged) _kind = _firstKind = block.kind;
      if (!_asRead(block)) _other = block;
    });
  }

  static final _space = RegExp(r'\s+');

  /// Whether the reader shows [block] as it is being written.
  bool _asRead(SourceBlock block) {
    String plain(String text) => text.trim().replaceAll(_space, ' ');
    return block.kind == _firstKind &&
        plain(block.text) == plain(widget.cue.text) &&
        (block.kind != BlockKind.dialogue ||
            setEquals(block.roles.toSet(), widget.cue.roles.toSet()));
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final outcome = widget.adding ? await _insert() : await _change();
      if (!mounted || outcome == null) return;
      switch (outcome) {
        case LiveOutcome.saved:
          Navigator.pop(context, _id);
        case LiveOutcome.conflict:
          setState(() {
            _other = _live.theirs;
            _conflict = true;
          });
        case LiveOutcome.missing:
          setState(() => _gone = true);
      }
    } catch (e) {
      if (mounted) setState(() => _error = userMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<LiveOutcome> _insert() => _live.insert(
    SourceBlock(
      id: _id,
      sceneId: widget.cue.sceneId,
      kind: _kind,
      text: _text.text.trim(),
      rev: 0,
    ),
    beside: widget.cue.id,
    before: _before,
  );

  /// Null when there is something to look at first.
  Future<LiveOutcome?> _change() async {
    if (_base == null) {
      await _load();
      if (_gone) return LiveOutcome.missing;
      if (_other != null) return null;
    }
    return _live.change(_base!, {
      if (_textChanged) 'text': _text.text.trim(),
      if (_kindChanged) 'kind': _kind.name,
      if (_rolesChanged) 'roles': _roles.toList(),
    });
  }

  void _keepMine() {
    final conflict = _conflict;
    setState(() {
      _base = _other;
      _other = null;
      _conflict = false;
      _decided = true;
    });
    if (conflict) _save();
  }

  void _takeOther() => setState(() {
    final other = _other!;
    _base = other;
    _text.text = other.text;
    _kind = other.kind;
    _roles = other.roles.toSet();
    _other = null;
    _conflict = false;
    _decided = true;
  });

  @override
  Widget build(BuildContext context) => EditorPage(
    controller: widget.controller,
    title: widget.adding
        ? 'Cue eintragen'
        : _cuesOnly
        ? 'Cue ändern'
        : 'Zeile bearbeiten',
    allowed:
        widget.controller.canEditScripts ||
        widget.controller.canEditCues(widget.document.productionId),
    listenable: _text,
    status: () => EditorStatus(
      dirty: _dirty,
      saving: _saving,
      missing: _text.text.trim().isEmpty
          ? EditorGap('Text', field: _textKey, focus: _textFocus)
          : null,
      problem: _gone
          ? EditorGap(
              widget.adding
                  ? 'Die Szene gibt es nicht mehr.'
                  : _cuesOnly
                  ? 'Den Cue gibt es nicht mehr.'
                  : 'Die Zeile gibt es nicht mehr.',
            )
          : _other != null
          ? EditorGap('Welcher Text soll gelten?', field: _otherKey)
          : _spoken && _roles.isEmpty
          ? EditorGap('Wer spricht die Zeile?', field: _rolesKey)
          : null,
      error: _error,
    ),
    saveLabel: widget.adding ? 'Eintragen' : 'Speichern',
    onSave: _save,
    children: (context) => [
      if (_gone) ...[
        NoticeBar(
          switch ((_cuesOnly, widget.adding)) {
            (true, true) => 'Diese Szene gibt es nicht mehr.',
            (true, false) => 'Diesen Cue gibt es nicht mehr.',
            (false, true) =>
              'Diese Szene steht nicht mehr in der Arbeitsfassung.',
            (false, false) =>
              'Diese Zeile steht nicht mehr in der Arbeitsfassung.',
          },
          detail:
              '${_cuesOnly ? '' : 'Sie fällt mit der nächsten Ausgabe weg. '}'
              'Dein Text bleibt hier stehen, damit du ihn kopieren kannst.',
          icon: Icons.link_off,
          tone: NoticeTone.error,
        ),
        const SizedBox(height: StageSpace.l),
      ],
      if (_other case final other?) ...[
        _choice(context, other),
        const SizedBox(height: StageSpace.l),
      ],
      EditorFields(
        children: [
          if (widget.adding) _place(context),
          if (_spoken) _speakers() else _categories(),
          TextField(
            key: _textKey,
            controller: _text,
            focusNode: _textFocus,
            autofocus: true,
            minLines: 3,
            maxLines: null,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: widget.adding ? 'Was passiert hier?' : 'Text',
              alignLabelWithHint: true,
            ),
          ),
        ],
      ),
      const SizedBox(height: StageSpace.m),
      const Text(
        'Gilt gleich für alle, ohne Veröffentlichen. Es geht keine '
        'Mitteilung raus.',
        style: StageText.note,
      ),
    ],
  );

  /// The roles to choose from, and whoever else speaks the line.
  List<ScriptRole> get _cast => [
    ...widget.document.roles,
    for (final role in _written)
      if ((_roles.contains(role.id) ||
              _other?.roles.contains(role.id) == true) &&
          widget.document.roles.every((r) => r.id != role.id))
        ScriptRole(id: role.id, name: role.name),
  ];

  /// A line in one of two versions; [named] says what it is if they differ
  /// in that.
  String _quoted(
    BlockKind kind,
    Iterable<String> roles,
    String text, {
    required bool named,
  }) {
    final before = kind == BlockKind.dialogue
        ? roleNames(roles, _cast).join(' & ')
        : named
        ? cueCategoryInfo(kind.name).label
        : '';
    return before.isEmpty ? text : '$before: $text';
  }

  /// Both texts, and which one goes on.
  Widget _choice(BuildContext context, SourceBlock other) => RowSheet(
    key: _otherKey,
    leading: false,
    children: [
      Padding(
        padding: const EdgeInsets.all(StageSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _conflict
                  ? '${_cuesOnly ? 'Diesen Cue' : 'Diese Zeile'} hat gerade '
                        'noch jemand geändert.'
                  : 'In der Arbeitsfassung steht hier schon etwas anderes.',
              style: StageText.rowStrong,
            ),
            const SizedBox(height: StageSpace.m),
            const Text('Dein Text', style: StageText.note),
            ListenableBuilder(
              listenable: _text,
              builder: (_, _) => Text(
                _quoted(_kind, _roles, _text.text, named: _kind != other.kind),
              ),
            ),
            const SizedBox(height: StageSpace.m),
            Text(
              _conflict ? 'Der andere Text' : 'Noch nicht veröffentlicht',
              style: StageText.note,
            ),
            Text(
              _quoted(
                other.kind,
                other.roles,
                other.text,
                named: _kind != other.kind,
              ),
            ),
            const SizedBox(height: StageSpace.m),
            OutlinedButton(
              onPressed: _saving ? null : _keepMine,
              child: const Text('Meinen Text nehmen'),
            ),
            TextButton(
              onPressed: _saving ? null : _takeOther,
              child: const Text('Den anderen Text nehmen'),
            ),
          ],
        ),
      ),
    ],
  );

  /// Beside which line the cue goes.
  Widget _place(BuildContext context) {
    final cue = widget.cue;
    final label = cue.role.isEmpty ? cueCategoryInfo(cue.kind).label : cue.role;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OneLineSegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: true, label: Text('Davor')),
            ButtonSegment(value: false, label: Text('Danach')),
          ],
          selected: {_before},
          onSelectionChanged: _saving
              ? null
              : (selected) => setState(() => _before = selected.single),
        ),
        const SizedBox(height: StageSpace.s),
        Text(
          widget.covered ? '$label: Text verdeckt' : '$label: ${cue.text}',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: StageText.note.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _categories() => Wrap(
    spacing: StageSpace.s,
    runSpacing: StageSpace.s,
    children: [
      for (final kind in BlockKind.values)
        if (cueCategories[kind.name] case final info?
            when !_cuesOnly || kind != BlockKind.direction)
          ChoiceChip(
            key: ValueKey('live-category-${kind.name}'),
            avatar: Icon(info.icon, size: 18),
            label: Text(info.label),
            selected: _kind == kind,
            showCheckmark: false,
            onSelected: _saving ? null : (_) => setState(() => _kind = kind),
          ),
    ],
  );

  Widget _speakers() => RowSheet(
    key: _rolesKey,
    children: [
      EditorDetail(
        icon: Icons.person_outline,
        title: 'Sprecher',
        value: () =>
            _roles.isEmpty ? 'Niemand' : roleNames(_roles, _cast).join(', '),
        invalid: _roles.isEmpty,
        child: Wrap(
          spacing: StageSpace.s,
          children: [
            for (final role in _cast)
              FilterChip(
                label: Text(role.name.isEmpty ? role.id : role.name),
                selected: _roles.contains(role.id),
                onSelected: _saving
                    ? null
                    : (selected) => setState(
                        () => _roles = {
                          ..._roles.where((id) => id != role.id),
                          if (selected) role.id,
                        },
                      ),
              ),
          ],
        ),
      ),
    ],
  );
}
