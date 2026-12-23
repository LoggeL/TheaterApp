import 'package:flutter/material.dart';

import '../../../../shared/feedback.dart';
import '../../../../shared/navigation.dart';
import '../../../../shared/widgets.dart';
import '../../domain/planning/characters.dart';
import '../../domain/planning/printouts.dart';
import '../../domain/planning/scene_plan.dart';
import '../../domain/planning/script_timeline.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_mentions.dart';
import '../../domain/script_source.dart';
import '../actions/role_dialog.dart' show atPlaces;
import '../actions/written_guard.dart';
import '../undo_message.dart';
import 'notes_panel.dart';
import 'planning_parts.dart';

part 'character_detail.dart';

typedef _Cast = ({
  List<Character> characters,
  Map<String, SourceRole> roles,
  List<SourceScene> scenes,
});

_Cast _castOf(ScriptSource source) {
  final played = source.played;
  return (
    characters: charactersOf(played),
    roles: {for (final r in source.roles) r.id: r},
    scenes: played.scenes,
  );
}

/// The characters of the play: what they are like, who they meet, and all
/// their lines in a row, to hear whether they keep their tone.
class CharactersView extends StatefulWidget {
  const CharactersView({
    super.key,
    required this.editor,
    this.onOpenBlock,
    this.onOpenScene,
    this.initialRoleId,
  });
  final ScriptEditor editor;
  final ValueChanged<String>? onOpenBlock, onOpenScene;

  /// The character to begin with, instead of the one with the most text.
  final String? initialRoleId;

  /// From here on the lines stand beside the list.
  static const _split = 760.0;

  @override
  State<CharactersView> createState() => _CharactersViewState();
}

class _CharactersViewState extends State<CharactersView> {
  late String? _selected = widget.initialRoleId;
  bool _opened = false;

  void _openPage(String roleId) => openPage<void>(
    context,
    _CharacterPage(
      editor: widget.editor,
      roleId: roleId,
      onOpenBlock: widget.onOpenBlock,
      onOpenScene: widget.onOpenScene,
    ),
  );

  void _add(String name, {required bool wide}) {
    final id = widget.editor.roleNamed(name);
    if (wide) {
      setState(() => _selected = id);
    } else {
      _openPage(id);
    }
  }

  @override
  Widget build(BuildContext context) => SourceBuilder(
    editor: widget.editor,
    make: _castOf,
    builder: (context, cast) => LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= CharactersView._split;
        if (!wide) {
          if (widget.initialRoleId case final id? when !_opened) {
            _opened = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _openPage(id);
            });
          }
          return _CharacterList(
            cast: cast,
            onSelect: _openPage,
            onAdd: (name) => _add(name, wide: false),
          );
        }
        _opened = true;
        final shown =
            cast.characters.where((c) => c.role.id == _selected).firstOrNull ??
            cast.characters.firstOrNull;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: MediaQuery.textScalerOf(
                context,
              ).scale(280).clamp(280, box.maxWidth * .4),
              child: FocusTraversalGroup(
                child: _CharacterList(
                  cast: cast,
                  selected: shown?.role.id,
                  onSelect: (id) => setState(() => _selected = id),
                  onAdd: (name) => _add(name, wide: true),
                ),
              ),
            ),
            VerticalDivider(
              width: 1,
              color: Theme.of(context).dividerTheme.color,
            ),
            Expanded(
              child: shown == null
                  ? const EmptyState(
                      icon: Icons.theater_comedy_outlined,
                      title: 'Noch keine Figuren',
                      message:
                          'Leg links die erste an, oder schreib im Manuskript '
                          'einfach drauflos: Neue Namen kommen von selbst dazu.',
                    )
                  : FocusTraversalGroup(
                      child: _CharacterDetail(
                        key: ValueKey(shown.role.id),
                        editor: widget.editor,
                        character: shown,
                        cast: cast,
                        headed: true,
                        onOpenBlock: widget.onOpenBlock,
                        onOpenScene: widget.onOpenScene,
                      ),
                    ),
            ),
          ],
        );
      },
    ),
  );
}

class _CharacterList extends StatefulWidget {
  const _CharacterList({
    required this.cast,
    this.selected,
    required this.onSelect,
    required this.onAdd,
  });
  final _Cast cast;
  final String? selected;
  final ValueChanged<String> onSelect, onAdd;

  @override
  State<_CharacterList> createState() => _CharacterListState();
}

class _CharacterListState extends State<_CharacterList> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    _name.clear();
    widget.onAdd(name);
  }

  static String _facts(Character character) => character.lines.isEmpty
      ? character.silent.isEmpty
            ? 'Noch kein Text'
            : 'Ohne Text'
      : '${Fmt.count(character.lines.length, 'Zeile', 'Zeilen')} · '
            '${Fmt.count(character.scenes.length, 'Szene', 'Szenen')}';

  @override
  Widget build(BuildContext context) {
    final characters = widget.cast.characters;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(StageSpace.l),
          sliver: SliverToBoxAdapter(
            child: TextField(
              key: const ValueKey('character-new'),
              controller: _name,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onEditingComplete: _add,
              decoration: InputDecoration(
                hintText: 'Neue Figur',
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: StageSpace.m,
                  vertical: StageSpace.m,
                ),
                suffixIcon: IconButton(
                  tooltip: 'Figur anlegen',
                  icon: const Icon(Icons.add_rounded),
                  onPressed: _add,
                ),
              ),
            ),
          ),
        ),
        SliverRowSheet.builder(
          leading: false,
          padding: const EdgeInsets.fromLTRB(
            StageSpace.l,
            0,
            StageSpace.l,
            StageSpace.xl,
          ),
          itemCount: characters.length,
          itemBuilder: (context, i) {
            final character = characters[i];
            return SheetRow(
              key: ValueKey('character-${character.role.id}'),
              title: character.role.name,
              subtitle: _facts(character),
              selected: character.role.id == widget.selected,
              // Beside the lines nothing opens, the choice only moves.
              trailing: widget.selected == null
                  ? null
                  : const SizedBox.shrink(),
              onTap: () => widget.onSelect(character.role.id),
            );
          },
        ),
      ],
    );
  }
}
