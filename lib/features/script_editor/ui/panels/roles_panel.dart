import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../../domain/script_source.dart';
import '../../domain/script_statistics.dart';
import '../../domain/script_mentions.dart';
import '../actions/edit_dialogs.dart';
import '../actions/role_dialog.dart' show atPlaces;
import '../actions/line_actions.dart';
import '../dialogs/overview_screen.dart';
import '../watch.dart';
import '../workspace/workbench.dart';
import 'panel_parts.dart';

/// Who is in the play and how much they have to say.
class RolesPanel extends StatefulWidget {
  const RolesPanel({super.key, required this.bench, this.onOpened});
  final Workbench bench;

  /// After a line was opened, for a sheet to close.
  final VoidCallback? onOpened;

  @override
  State<RolesPanel> createState() => _RolesPanelState();
}

class _RolesPanelState extends State<RolesPanel> {
  bool _byText = false;

  Workbench get _bench => widget.bench;
  late final _changes = Listenable.merge([
    _bench.desk.headings,
    _bench.insight,
  ]);

  RoleStatistics _count(SourceRole role) =>
      _bench.insight.role(role.id) ?? RoleStatistics(roleId: role.id);

  /// Of the text of the role that says most, in steps one can see.
  double _share(SourceRole role) {
    final most = _bench.insight.mostWords;
    return most == 0 ? 0 : (_count(role).words / most * 100).round() / 100;
  }

  List<SourceRole> _ordered() {
    final roles = [..._bench.desk.roles];
    return _byText
        ? (roles..sort((a, b) => _count(b).words.compareTo(_count(a).words)))
        : roles;
  }

  List<DeskAction> _actions(SourceRole role) {
    final desk = _bench.desk;
    final lines = _bench.insight.role(role.id)?.lines ?? 0;
    final others = [
      for (final other in desk.roles)
        if (other.id != role.id) other,
    ];
    final spoken = _bench.editor.source.blocks.any(
      (b) => b.roles.contains(role.id),
    );
    return [
      DeskAction(
        Icons.edit_outlined,
        'Bearbeiten …',
        () => editRole(context, desk, role),
      ),
      DeskAction(
        Icons.arrow_downward_rounded,
        'Zur nächsten Zeile',
        lines == 0 ? null : () => _open(role),
      ),
      DeskAction(
        Icons.merge_rounded,
        'Zusammenführen mit',
        null,
        children: [
          for (final other in others)
            DeskAction(
              Icons.person_outline_rounded,
              other.name,
              () => _merge(role, other),
            ),
        ],
      ),
      DeskAction(
        Icons.delete_outline_rounded,
        spoken ? 'Löschen (hat noch Text)' : 'Löschen',
        spoken
            ? null
            : () {
                _bench.editor.deleteRole(role.id);
                desk.onNotice?.call('${role.name} gelöscht', undoable: true);
              },
        destructive: !spoken,
      ),
    ];
  }

  void _merge(SourceRole from, SourceRole into) {
    final editor = _bench.editor;
    final named = editor.together(() {
      final mentions = editor.mentionsOf(from.id);
      editor.mergeRoles(from: from.id, into: into.id);
      return replaceMentions(editor, mentions, into.name);
    });
    _bench.desk.onNotice?.call(
      '${from.name} heißt jetzt überall ${into.name}'
      '${named == 0 ? '' : ', auch ${atPlaces(named)} in Regie und Cues'}',
      undoable: true,
    );
  }

  void _open(SourceRole role) {
    widget.onOpened?.call();
    _bench.openRole(role.id);
  }

  @override
  Widget build(BuildContext context) => Watch(
    on: _changes,
    what: _ordered,
    builder: (context) {
      final roles = _ordered();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              StageSpace.s,
              StageSpace.xs,
              StageSpace.s,
              0,
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: roles.isEmpty
                      ? null
                      : () => setState(() => _byText = !_byText),
                  icon: const Icon(Icons.sort_rounded, size: 18),
                  label: Text(_byText ? 'Nach Textmenge' : 'Wie angelegt'),
                ),
                TextButton.icon(
                  onPressed: roles.isEmpty
                      ? null
                      : () => showOverview(context, _bench),
                  icon: const Icon(Icons.grid_on_rounded, size: 18),
                  label: const Text('Übersicht'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(
                StageSpace.s,
                0,
                StageSpace.s,
                StageSpace.xl,
              ),
              itemCount: roles.length + 1,
              itemBuilder: (context, i) => i == roles.length
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (roles.isEmpty)
                          const PanelNote(
                            'Rollen entstehen beim Schreiben: Tippe einen '
                            'Namen vor den Text.',
                          ),
                        TextButton.icon(
                          onPressed: () => addRole(context, _bench.desk),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Rolle anlegen'),
                        ),
                      ],
                    )
                  : Watch(
                      key: ValueKey(roles[i].id),
                      on: _changes,
                      what: () => [
                        _count(roles[i]).lines,
                        _count(roles[i]).words,
                        _count(roles[i]).sceneIds.length,
                        _share(roles[i]),
                      ],
                      builder: (context) => _RoleRow(
                        role: roles[i],
                        counted: _count(roles[i]),
                        share: _share(roles[i]),
                        onTap: _count(roles[i]).lines == 0
                            ? () => editRole(context, _bench.desk, roles[i])
                            : () => _open(roles[i]),
                        more: MoreButton(
                          title: roles[i].name,
                          touch: _bench.desk.touchKeyboard,
                          tooltip: 'Mehr zu ${roles[i].name}',
                          actions: () => _actions(roles[i]),
                        ),
                      ),
                    ),
            ),
          ),
        ],
      );
    },
  );
}

class _RoleRow extends StatelessWidget {
  const _RoleRow({
    required this.role,
    required this.counted,
    required this.share,
    required this.onTap,
    required this.more,
  });
  final SourceRole role;
  final RoleStatistics counted;
  final double share;
  final VoidCallback onTap;
  final Widget more;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final note = StageText.note.copyWith(
      fontSize: 12,
      color: scheme.onSurfaceVariant,
    );
    final RoleStatistics(:lines, :words, :sceneIds) = counted;
    final about = [
      if (role.actor.isNotEmpty) role.actor,
      if (role.microphone.isNotEmpty) 'Mikro ${role.microphone}',
    ].join(' · ');
    return MergeSemantics(
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 0, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(role.name, style: StageText.button),
                    if (about.isNotEmpty) Text(about, style: note),
                    Text(
                      lines == 0
                          ? 'Kein Text'
                          : '${lines == 1 ? '1 Zeile' : '$lines Zeilen'} · '
                                '${words == 1 ? '1 Wort' : '$words Wörter'} · '
                                '${sceneIds.length == 1 ? '1 Szene' : '${sceneIds.length} Szenen'}',
                      style: note,
                    ),
                    const SizedBox(height: 5),
                    SizedBox(
                      height: 3,
                      child: FractionallySizedBox(
                        widthFactor: share.clamp(0, 1),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: .55),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 44, height: 44, child: more),
            ],
          ),
        ),
      ),
    );
  }
}
