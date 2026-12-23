import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../domain/script_mentions.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../desk/writing_desk.dart';
import 'written_guard.dart';

/// Name, player and microphone of a role. A new name also goes into the
/// directions and cues that name the role, unless one does not want that.
Future<void> editRole(
  BuildContext context,
  WritingDesk desk,
  SourceRole role,
) => showDialog<void>(
  context: context,
  builder: (_) => _RoleDialog(desk: desk, role: role),
);

/// 'an einer Stelle', 'an 3 Stellen'.
String atPlaces(int count) =>
    count == 1 ? 'an einer Stelle' : 'an $count Stellen';

class _RoleDialog extends StatefulWidget {
  const _RoleDialog({required this.desk, required this.role});
  final WritingDesk desk;
  final SourceRole role;

  @override
  State<_RoleDialog> createState() => _RoleDialogState();
}

class _RoleDialogState extends State<_RoleDialog> {
  late final _name = TextEditingController(text: widget.role.name)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.role.name.length,
    );
  late final _actor = TextEditingController(text: widget.role.actor);
  late final _microphone = TextEditingController(text: widget.role.microphone);

  /// Where directions and cues name the role, and not already as [_newName].
  List<Mention> _mentions = const [];
  String? _newName;
  List<Mention> _mentionsFor(String name) {
    if (name == _newName) return _mentions;
    _newName = name;
    return _mentions = widget.desk.editor.mentionsOf(
      widget.role.id,
      newName: name,
    );
  }

  bool _everywhere = true;

  @override
  void dispose() {
    _name.dispose();
    _actor.dispose();
    _microphone.dispose();
    super.dispose();
  }

  bool get _renamed =>
      roleName(_name.text).isNotEmpty &&
      roleName(_name.text) != roleName(widget.role.name);

  /// The other role that is called like this already.
  SourceRole? get _taken {
    final name = roleName(_name.text);
    return widget.desk.roles
        .where((r) => r.id != widget.role.id && roleName(r.name) == name)
        .firstOrNull;
  }

  bool get _valid => roleName(_name.text).isNotEmpty && _taken == null;

  void _save() {
    if (!_valid) return;
    final editor = widget.desk.editor, id = widget.role.id;
    final renamed = _renamed, name = _name.text.trim();
    final replaced = editor.together(() {
      final count = name == widget.role.name
          ? 0
          : editor.renameRole(id, name, mentions: renamed && _everywhere);
      void write(String field, TextEditingController text, String from) =>
          editor.writeText(
            EntryType.role,
            id,
            field,
            text.text.trim(),
            from: from,
          );
      write('actor', _actor, widget.role.actor);
      write('microphone', _microphone, widget.role.microphone);
      return count;
    });
    Navigator.pop(context);
    if (replaced > 0) {
      widget.desk.onNotice?.call(
        '${widget.role.name} heißt jetzt ${roleName(name)}, auch '
        '${atPlaces(replaced)} in Regie und Cues',
        undoable: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) => WrittenGuard(
    fields: [_name, _actor, _microphone],
    child: AlertDialog(
      title: const Text('Rolle bearbeiten'),
      scrollable: true,
      content: SizedBox(
        width: 420,
        child: ListenableBuilder(
          listenable: _name,
          builder: (context, _) {
            final taken = _taken;
            final mentions = _renamed && taken == null
                ? _mentionsFor(roleName(_name.text))
                : const <Mention>[];
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: StageSpace.s),
                TextField(
                  controller: _name,
                  autofocus: true,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: 'Name im Drehbuch',
                    errorText: taken == null
                        ? null
                        : '${taken.name} gibt es schon. Zwei Rollen vereint '
                              '„Zusammenführen“ im Menü der Rolle.',
                    errorMaxLines: 3,
                  ),
                  onSubmitted: (_) => _save(),
                ),
                if (mentions.isNotEmpty)
                  _Mentions(
                    desk: widget.desk,
                    hits: mentions,
                    replace: _everywhere,
                    onReplace: (on) => setState(() => _everywhere = on),
                  ),
                const SizedBox(height: StageSpace.m),
                TextField(
                  controller: _actor,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Gespielt von'),
                  onSubmitted: (_) => _save(),
                ),
                const SizedBox(height: StageSpace.m),
                TextField(
                  controller: _microphone,
                  decoration: const InputDecoration(
                    labelText: 'Mikrofon',
                    hintText: 'z. B. 3',
                  ),
                  onSubmitted: (_) => _save(),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Abbrechen'),
        ),
        ListenableBuilder(
          listenable: _name,
          builder: (context, _) => FilledButton(
            onPressed: _valid ? _save : null,
            child: const Text('Übernehmen'),
          ),
        ),
      ],
    ),
  );
}

/// Asks whether the name changes in directions and cues too, and shows where.
class _Mentions extends StatelessWidget {
  const _Mentions({
    required this.desk,
    required this.hits,
    required this.replace,
    required this.onReplace,
  });
  final WritingDesk desk;
  final List<Mention> hits;
  final bool replace;
  final ValueChanged<bool> onReplace;

  static const _most = 3;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final note = StageText.note.copyWith(color: scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(top: StageSpace.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckboxListTile(
            value: replace,
            onChanged: (on) => onReplace(on ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Auch in Regie und Cues ersetzen, ${atPlaces(hits.length)}',
              style: StageText.row,
            ),
          ),
          for (final hit in hits.take(_most))
            Padding(
              padding: const EdgeInsets.fromLTRB(StageSpace.m, 3, 0, 3),
              child: Text.rich(
                _around(hit, theme),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: note,
              ),
            ),
          if (hits.length > _most)
            Padding(
              padding: const EdgeInsets.fromLTRB(StageSpace.m, 3, 0, 3),
              child: Text('und ${hits.length - _most} weitere', style: note),
            ),
        ],
      ),
    );
  }

  /// The words around a mention, with the name marked.
  TextSpan _around(Mention hit, ThemeData theme) {
    final text = desk.block(hit.blockId)?.text ?? '';
    final end = hit.end + hit.ending;
    if (end > text.length) return const TextSpan();
    var start = 0;
    if (hit.start > 24) {
      final space = text.indexOf(' ', hit.start - 24);
      start = space < 0 || space > hit.start ? hit.start : space + 1;
    }
    String plain(int from, int to) =>
        text.substring(from, to).replaceAll('\n', ' ');
    return TextSpan(
      children: [
        TextSpan(text: '${start > 0 ? '… ' : ''}${plain(start, hit.start)}'),
        TextSpan(
          text: plain(hit.start, end),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: StageTheme.accentText(
              theme.colorScheme.primary,
              theme.brightness,
            ),
          ),
        ),
        TextSpan(text: plain(end, text.length)),
      ],
    );
  }
}
