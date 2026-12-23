part of 'characters_view.dart';

/// One character on a page of its own, for phones.
class _CharacterPage extends StatelessWidget {
  const _CharacterPage({
    required this.editor,
    required this.roleId,
    this.onOpenBlock,
    this.onOpenScene,
  });
  final ScriptEditor editor;
  final String roleId;
  final ValueChanged<String>? onOpenBlock, onOpenScene;

  @override
  Widget build(BuildContext context) => SourceBuilder(
    editor: editor,
    make: _castOf,
    builder: (context, cast) {
      final character = cast.characters
          .where((c) => c.role.id == roleId)
          .firstOrNull;
      ValueChanged<String>? leaving(ValueChanged<String>? open) => open == null
          ? null
          : (id) {
              Navigator.pop(context);
              open(id);
            };
      return Scaffold(
        appBar: AppBar(
          title: Text(character?.role.name ?? 'Figur'),
          actions: [
            if (character != null)
              _CharacterMenu(
                editor: editor,
                character: character,
                onDeleted: () => Navigator.pop(context),
              ),
          ],
        ),
        body: character == null
            ? const EmptyState(
                icon: Icons.theater_comedy_outlined,
                title: 'Diese Figur gibt es nicht mehr.',
              )
            : _CharacterDetail(
                editor: editor,
                character: character,
                cast: cast,
                headed: false,
                onOpenBlock: leaving(onOpenBlock),
                onOpenScene: leaving(onOpenScene),
              ),
      );
    },
  );
}

class _CharacterMenu extends StatelessWidget {
  const _CharacterMenu({
    required this.editor,
    required this.character,
    this.onDeleted,
  });
  final ScriptEditor editor;
  final Character character;
  final VoidCallback? onDeleted;

  Future<void> _rename(BuildContext context) async {
    final role = character.role;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(name: role.name),
    );
    if (name == null || name == role.name || !context.mounted) return;
    final taken = editor.source.roles.any(
      (r) => r.id != role.id && r.name.toUpperCase() == name.toUpperCase(),
    );
    if (taken) return showProblem(context, '„$name“ gibt es schon.');
    final places = editor.renameRole(role.id, name);
    if (places == 0) return;
    showUndo(
      ScaffoldMessenger.of(context),
      editor,
      '${role.name} heißt jetzt ${roleName(name)}, auch ${atPlaces(places)} '
      'in Regie und Cues',
    );
  }

  void _delete(BuildContext context) {
    final messenger = ScaffoldMessenger.of(context);
    editor.deleteRole(character.role.id);
    onDeleted?.call();
    showUndo(messenger, editor, '${character.role.name} gelöscht');
  }

  /// Lines in the store keep a character as well.
  bool get _used =>
      editor.source.blocks.any((b) => b.roles.contains(character.role.id));

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: 'Mehr zu ${character.role.name}',
    icon: const Icon(Icons.more_vert),
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      PopupMenuItem(
        value: () => _rename(context),
        child: const Text('Umbenennen'),
      ),
      PopupMenuItem(
        value: () => showNoteSheet(
          context,
          editor: editor,
          on: NoteTarget.role,
          target: character.role.id,
        ),
        child: const Text('Notiz anfügen'),
      ),
      if (!_used)
        PopupMenuItem(
          value: () => _delete(context),
          child: const Text('Löschen'),
        ),
    ],
  );
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.name});
  final String name;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _text = TextEditingController(
    text: widget.name,
  )..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final name = _text.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => WrittenGuard(
    fields: [_text],
    child: AlertDialog(
      scrollable: true,
      title: const Text('Figur umbenennen'),
      content: TextField(
        controller: _text,
        autofocus: true,
        onEditingComplete: _save,
        decoration: const InputDecoration(
          labelText: 'Name',
          helperText: 'Gilt sofort in allen Zeilen, auch in Regie und Cues.',
          helperMaxLines: 2,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        FilledButton(onPressed: _save, child: const Text('Umbenennen')),
      ],
    ),
  );
}

class _CharacterDetail extends StatefulWidget {
  const _CharacterDetail({
    super.key,
    required this.editor,
    required this.character,
    required this.cast,
    required this.headed,
    this.onOpenBlock,
    this.onOpenScene,
  });
  final ScriptEditor editor;
  final Character character;
  final _Cast cast;

  /// Whether the name stands on top; a page of its own has it in its bar.
  final bool headed;
  final ValueChanged<String>? onOpenBlock, onOpenScene;

  @override
  State<_CharacterDetail> createState() => _CharacterDetailState();
}

class _CharacterDetailState extends State<_CharacterDetail> {
  /// Kept while looking through one character after the other.
  static bool _cues = false;

  /// Only the scenes with this other role.
  String? _with;

  @override
  Widget build(BuildContext context) {
    final character = widget.character;
    final partner = character.shared
        .where((s) => s.role.id == _with)
        .firstOrNull;
    final within = partner == null
        ? null
        : {for (final s in partner.scenes) s.id};
    // Headings of the scenes and the lines below them.
    final scenes = {for (final s in widget.cast.scenes) s.id: s};
    final rows = <Object>[];
    String? sceneId;
    var count = 0;
    for (final line in character.lines) {
      final scene = scenes[line.block.sceneId];
      if (scene == null || within != null && !within.contains(scene.id)) {
        continue;
      }
      if (sceneId != scene.id) rows.add(scene);
      sceneId = scene.id;
      rows.add(line);
      count++;
    }
    return LayoutBuilder(
      builder: (context, box) {
        final margin = StageSpace.pageForWidth(box.maxWidth);
        final side = ((box.maxWidth - 720) / 2).clamp(margin, double.infinity);
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, StageSpace.l, side, 0),
              sliver: SliverToBoxAdapter(child: _head(context, count)),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                side - StageSpace.s,
                0,
                side - StageSpace.s,
                StageSpace.xxl,
              ),
              sliver: SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) => switch (rows[i]) {
                  final SourceScene scene => _SceneRow(
                    scene: scene,
                    first: i == 0,
                    onOpen: widget.onOpenScene,
                  ),
                  final CharacterLine line => _LineRow(
                    line: line,
                    roles: widget.cast.roles,
                    self: character.role.id,
                    cue: _cues,
                    onOpen: widget.onOpenBlock,
                  ),
                  _ => null,
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _head(BuildContext context, int shown) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final character = widget.character, role = character.role;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final numbers = [
      Fmt.count(character.lines.length, 'Zeile', 'Zeilen'),
      Fmt.count(character.words, 'Wort', 'Wörter'),
      Fmt.count(character.scenes.length, 'Szene', 'Szenen'),
      '${aboutTime(character.speaking)} Sprechzeit',
    ].join(' · ');
    String numbersOf(List<SourceScene> scenes) =>
        sceneNumbers(scenes, widget.cast.scenes);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.headed)
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: WholeText(
                    role.name,
                    style: StageText.detail.copyWith(color: scheme.onSurface),
                  ),
                ),
              ),
              _CharacterMenu(editor: widget.editor, character: character),
            ],
          ),
        Text(
          character.lines.isEmpty ? 'Noch kein Text' : numbers,
          style: quiet,
        ),
        if (character.silent.isNotEmpty)
          Text(
            'Ohne Text in Szene ${numbersOf(character.silent)}',
            style: quiet,
          ),
        const SizedBox(height: StageSpace.m),
        Material(
          color: theme.cardTheme.color,
          borderRadius: StageRadius.sheetAll,
          child: Padding(
            padding: const EdgeInsets.all(StageSpace.s),
            child: InlineField(
              key: ValueKey('character-note-${role.id}'),
              value: role.description,
              label: 'Notiz zu ${role.name}',
              hint: 'Wer ist das? Ziel, Eigenheiten, Art zu sprechen …',
              lines: true,
              minLines: 2,
              style: StageText.note.copyWith(
                fontSize: 15,
                height: 1.45,
                color: scheme.onSurface,
              ),
              onChanged: (text) =>
                  widget.editor.updateRole(role.id, description: text),
            ),
          ),
        ),
        if (character.shared.isNotEmpty) ...[
          const SectionHead('Gemeinsame Szenen'),
          FilterChips<String?>(
            options: [
              const FilterOption(null, 'Alle'),
              for (final shared in character.shared)
                FilterOption(
                  shared.role.id,
                  '${shared.role.name}: ${numbersOf(shared.scenes)}',
                ),
            ],
            selected: _with,
            onSelected: (id) => setState(() => _with = id),
          ),
        ],
        if (character.apart.isNotEmpty && character.apart.length <= 12)
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.s),
            child: Text(
              'Nie zusammen mit '
              '${character.apart.map((r) => r.name).join(', ')}',
              style: quiet,
            ),
          ),
        if (character.lines.isNotEmpty)
          SectionHead(
            'Alle Zeilen',
            count: _with == null ? null : shown,
            trailing: ChoiceChip(
              label: const Text('Stichworte'),
              tooltip: 'Zeigt, was vor jeder Zeile gesagt wird',
              labelStyle: StageText.chip.copyWith(color: scheme.onSurface),
              selected: _cues,
              onSelected: (value) => setState(() => _cues = value),
            ),
          ),
      ],
    );
  }
}

class _SceneRow extends StatelessWidget {
  const _SceneRow({required this.scene, required this.first, this.onOpen});
  final SourceScene scene;
  final bool first;
  final ValueChanged<String>? onOpen;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: first ? 0 : StageSpace.m),
    child: InkWell(
      borderRadius: StageRadius.controlAll,
      onTap: onOpen == null ? null : () => onOpen!(scene.id),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
            child: Text(
              sceneName(scene),
              style: StageText.chip.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.line,
    required this.roles,
    required this.self,
    required this.cue,
    this.onOpen,
  });
  final CharacterLine line;
  final Map<String, SourceRole> roles;
  final String self;
  final bool cue;
  final ValueChanged<String>? onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final block = line.block, before = cue ? line.cue : null;
    final quiet = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    final others = [
      for (final id in block.roles)
        if (id != self) roles[id]?.name ?? id,
    ];
    return MergeSemantics(
      child: Semantics(
        button: onOpen != null,
        child: InkWell(
          borderRadius: StageRadius.controlAll,
          onTap: onOpen == null ? null : () => onOpen!(block.id),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: StageSpace.s,
                vertical: 9,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (before != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        '${speakersOf(before, roles)}: ${cueWords(before.text)}',
                        style: quiet,
                      ),
                    ),
                  if (others.isNotEmpty)
                    Text('mit ${others.join(', ')}', style: quiet),
                  Text.rich(
                    spokenSpan(
                      block.text,
                      aside: TextStyle(
                        fontStyle: FontStyle.italic,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.5,
                      letterSpacing: 0,
                      color: scheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
