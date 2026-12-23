import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../core/app_controller.dart';
import '../../../../core/models.dart';
import '../../../../shared/navigation.dart';
import '../../../../shared/widgets.dart';
import '../../../casting/domain/casting.dart';
import '../../../casting/ui/casting_screen.dart';
import '../../domain/planning/casting_check.dart';
import '../../domain/planning/scene_plan.dart';
import '../../domain/planning/script_timeline.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import 'planning_parts.dart';

/// Whether the play can be put on with the people it is cast with: two roles
/// at once, changes of costume, and who has how much to learn.
class CastingPanel extends StatefulWidget {
  const CastingPanel({
    super.key,
    required this.editor,
    required this.controller,
    this.onOpenBlock,
    this.onOpenScene,
  });
  final ScriptEditor editor;
  final AppController controller;
  final ValueChanged<String>? onOpenBlock, onOpenScene;

  @override
  State<CastingPanel> createState() => _CastingPanelState();
}

class _CastingPanelState extends State<CastingPanel> {
  bool _allChanges = false;
  static const _shownChanges = 5;

  int? _version;
  Map<String, int> _casting = const {};

  /// Goes up with every change of the casting, for the check to run again.
  int _castings = 0;

  @override
  void initState() {
    super.initState();
    _readCasting();
    widget.controller.addListener(_castingChanged);
  }

  @override
  void didUpdateWidget(CastingPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.removeListener(_castingChanged);
    widget.controller.addListener(_castingChanged);
    _version = null;
    _readCasting();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_castingChanged);
    super.dispose();
  }

  void _castingChanged() {
    if (_readCasting()) setState(() {});
  }

  bool _readCasting() {
    final controller = widget.controller;
    if (_version == controller.dataVersion) return false;
    _version = controller.dataVersion;
    final record = controller.productionRecords
        .where((p) => p['id'] == widget.editor.productionId)
        .firstOrNull;
    _casting = record == null
        ? const {}
        : ProductionCast.fromRecord(record).casting;
    _castings++;
    return true;
  }

  /// The person the app casts the role with, else the name in the cast list
  /// of the script: a draft has no casting in the app yet.
  Player? _playerOf(SourceRole role) {
    TheaterMember? member;
    if (_casting[role.id] case final id?) {
      member = widget.controller.memberById(id);
      if (member == null) {
        return Player(key: '$id', name: 'Unbekannte Person', personId: id);
      }
    }
    final actor = role.actor.trim();
    if (member == null) {
      final name = normalizeName(actor);
      if (name.isEmpty) return null;
      final same = widget.controller.members.where(
        (m) => normalizeName(m.name) == name,
      );
      if (same.length != 1) return Player(key: 'name:$name', name: actor);
      member = same.single;
    }
    return Player(key: '${member.id}', name: member.name, personId: member.id);
  }

  void _openCasting() => openPage<void>(
    context,
    CastingScreen(
      controller: widget.controller,
      productionId: widget.editor.productionId,
    ),
  );

  @override
  Widget build(BuildContext context) => SourceBuilder(
    key: ValueKey(_castings),
    editor: widget.editor,
    make: (source) => checkCasting(source.played, _playerOf),
    builder: _list,
  );

  Widget _list(BuildContext context, CastingCheck check) {
    final canCast =
        widget.controller.user?.isAdmin == true &&
        widget.controller.productionRecords.any(
          (p) => p['id'] == widget.editor.productionId,
        );
    final cast = check.loads.isNotEmpty;
    final changes = _allChanges
        ? check.changes
        : check.changes.take(_shownChanges).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.l,
        StageSpace.m,
        StageSpace.l,
        StageSpace.xl,
      ),
      children: [
        if (!cast && check.open.isEmpty)
          const EmptyRow('Noch spricht keine Rolle.')
        else if (!cast)
          const EmptyRow(
            'Noch ist niemand besetzt. Danach stehen hier Doppelbesetzungen '
            'und Umzüge.',
          ),
        if (cast) ...[
          SectionHead('Doppelt besetzt', count: _some(check.doubles), top: 0),
          if (check.doubles.isEmpty)
            const EmptyRow(
              'Niemand spielt zwei Rollen in einer Szene.',
              icon: Icons.check_rounded,
            )
          else
            RowSheet(
              leading: false,
              children: [for (final d in check.doubles) _double(context, d)],
            ),
          SectionHead('Schnelle Umzüge', count: _some(check.changes)),
          if (check.changes.isEmpty)
            const EmptyRow(
              'Niemand wechselt zwischen zwei Szenen die Rolle.',
              icon: Icons.check_rounded,
            )
          else ...[
            RowSheet(
              leading: false,
              children: [for (final c in changes) _change(context, c)],
            ),
            if (check.changes.length > _shownChanges)
              TextButton(
                onPressed: () => setState(() => _allChanges = !_allChanges),
                child: Text(
                  _allChanges
                      ? 'Weniger zeigen'
                      : 'Alle ${check.changes.length} zeigen',
                ),
              ),
            _hint(
              context,
              'Zeit zwischen dem letzten Auftritt in der einen und dem ersten '
              'in der anderen Rolle, geschätzt und ohne Umbau.',
            ),
          ],
          const SectionHead('Text je Person'),
          RowSheet(
            leading: false,
            children: [
              for (final load in check.loads)
                _LoadRow(load: load, most: check.loads.first.words),
            ],
          ),
        ],
        if (check.open.isNotEmpty) ...[
          SectionHead('Noch unbesetzt', count: check.open.length),
          RowSheet(
            leading: false,
            children: [
              for (final open in check.open)
                SheetRow(
                  title: open.role.name,
                  subtitle:
                      '${Fmt.count(open.lines, 'Zeile', 'Zeilen')} · '
                      '${Fmt.count(open.words, 'Wort', 'Wörter')}',
                ),
            ],
          ),
        ],
        if (canCast)
          Padding(
            padding: const EdgeInsets.only(top: StageSpace.l),
            child: OutlinedButton(
              onPressed: _openCasting,
              child: const Text('Besetzung ändern'),
            ),
          ),
      ],
    );
  }

  static int? _some(List<Object> list) => list.isEmpty ? null : list.length;

  Widget _hint(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: StageSpace.s),
    child: Text(
      text,
      style: StageText.note.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  Widget _double(BuildContext context, DoubleRole double) {
    final silent = [
      for (final r in double.roles)
        if (double.silent.contains(r.id)) r.name,
    ];
    return SheetRow(
      title: double.player.name,
      strong: true,
      subtitle:
          '${double.roles.map((r) => r.name).join(' und ')}\n'
          '${sceneName(double.scene)}'
          '${silent.isEmpty ? '' : '\n${silent.join(', ')} kommt dort nur in einer Regieanweisung vor'}',
      trailing: StatePill(
        double.certain ? 'Geht nicht' : 'Prüfen',
        color: double.certain
            ? StageTheme.redTone.of(Theme.of(context).brightness)
            : StageTheme.amber,
      ),
      stackTrailing: true,
      onTap: widget.onOpenBlock == null
          ? null
          : () => widget.onOpenBlock!(double.blockId),
    );
  }

  Widget _change(BuildContext context, QuickChange change) => SheetRow(
    title: change.player.name,
    strong: true,
    subtitle:
        '${change.from.name}, dann ${change.to.name}\n'
        '${_scenes(change)}',
    trailing: StatePill(
      change.time <= Duration.zero ? 'Keine Zeit' : shortTime(change.time),
      color: change.tight ? StageTheme.amber : StageTheme.green,
      icon: Icons.schedule_rounded,
    ),
    stackTrailing: true,
    onTap: widget.onOpenBlock == null
        ? null
        : () => widget.onOpenBlock!(change.toBlockId),
  );

  static String _scenes(QuickChange change) {
    final from = change.fromScene.number, to = change.toScene.number;
    return 'Von Szene $from zu Szene $to';
  }
}

/// A person, their roles and how much text that is beside the others.
class _LoadRow extends StatelessWidget {
  const _LoadRow({required this.load, required this.most});
  final PlayerLoad load;
  final int most;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SheetRow(
      title: load.player.name,
      titleMaxLines: null,
      subtitle: load.roles.map((r) => r.name).join(', '),
      trailing: Text(
        '${(load.share * 100).round()} %',
        style: StageText.rowStrong.copyWith(color: scheme.onSurface),
      ),
      below: Padding(
        padding: const EdgeInsets.only(left: StageSpace.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: SizedBox(
                  height: 6,
                  child: ColoredBox(
                    color: scheme.onSurface.withValues(alpha: .08),
                    child: FractionallySizedBox(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: most == 0 ? 0 : load.words / most,
                      child: ColoredBox(
                        color: scheme.secondary,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${Fmt.count(load.lines, 'Zeile', 'Zeilen')} · '
              '${Fmt.count(load.words, 'Wort', 'Wörter')} · '
              '${Fmt.count(load.scenes, 'Szene', 'Szenen')}',
              style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
