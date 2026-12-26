import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../desk/line_menu.dart';
import '../desk/writing_desk.dart';
import '../line_look.dart';

/// Above the keyboard of a phone: the kind of line, who speaks and undo. All
/// of it works without the caret leaving the line.
class KeyboardBar extends StatefulWidget {
  const KeyboardBar({super.key, required this.desk});
  final WritingDesk desk;

  @override
  State<KeyboardBar> createState() => _KeyboardBarState();
}

class _KeyboardBarState extends State<KeyboardBar> {
  bool _kinds = false;
  final _scroll = ScrollController();

  WritingDesk get _desk => widget.desk;
  ScriptEditor get _editor => _desk.editor;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The other choices begin at their first one again.
  void _show({required bool kinds}) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _kinds = kinds);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([
        _desk,
        _desk.menu,
        _desk.order,
        _desk.headings,
        _editor,
      ]),
      builder: (context, _) {
        final place = _desk.place;
        if (place == null) return const SizedBox.shrink();
        final menu = _desk.menu.value;
        final kind = _desk.kind;
        return Material(
          color: scheme.surface,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: .6),
                ),
              ),
            ),
            child: SizedBox(
              height: MediaQuery.textScalerOf(context).scale(48).clamp(48, 72),
              child: Row(
                children: [
                  _Key(
                    icon: Icons.undo_rounded,
                    label: 'Rückgängig',
                    onTap: _editor.canUndo ? _desk.undo : null,
                  ),
                  if (kind != null)
                    _Key(
                      icon: _kinds ? Icons.close_rounded : kind.icon,
                      color: _kinds
                          ? null
                          : StageTheme.tintedLabel(
                              kind.color,
                              theme.brightness,
                              minimum: 3,
                            ).foreground,
                      label: _kinds
                          ? 'Zeilenart schließen'
                          : 'Zeilenart: ${kind.label}',
                      onTap: () => _show(kinds: !_kinds),
                    ),
                  Expanded(
                    child: ListView(
                      controller: _scroll,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: StageSpace.xs,
                      ),
                      children: _choices(place, kind, menu),
                    ),
                  ),
                  _Key(
                    icon: Icons.keyboard_hide_outlined,
                    label: 'Fertig',
                    onTap: _desk.rest,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _choices(WritingPlace place, BlockKind? kind, LineMenu? menu) {
    if (_kinds && kind != null || menu is KindMenu) {
      return [
        for (final item in KindChoice.all)
          _Chip(
            icon: item.kind?.icon ?? Icons.movie_creation_outlined,
            label: item.label,
            chosen: item.kind == kind,
            onTap: () {
              _show(kinds: false);
              final wanted = item.kind;
              if (menu is KindMenu) {
                final at = menu.items.indexWhere((i) => i.kind == wanted);
                if (at >= 0) return _desk.choose(at);
              }
              wanted == null ? _desk.newScene() : _desk.setKind(wanted);
            },
          ),
      ];
    }
    if (menu is RoleMenu) {
      return [
        for (final (i, item) in menu.items.indexed)
          _Chip(
            icon: item.direction
                ? BlockKind.direction.icon
                : item.role == null
                ? Icons.person_add_alt_1_outlined
                : null,
            label: item.direction ? 'Regieanweisung' : item.name,
            chosen: item.speaking,
            onTap: () => _desk.choose(i),
          ),
      ];
    }
    if (place.part == LinePart.sheet) {
      return [
        _Chip(
          icon: Icons.movie_creation_outlined,
          label: 'Neue Szene',
          chosen: false,
          onTap: _desk.newScene,
        ),
      ];
    }
    if (kind == null) return const [];
    if (kind != BlockKind.dialogue) {
      return [
        _Chip(
          label: kind.label,
          chosen: false,
          onTap: () => _show(kinds: true),
        ),
      ];
    }
    final id = place.id, now = _desk.block(id);
    if (now == null) return const [];
    final lines = _desk.linesOf(now.sceneId), at = lines.indexOf(id);
    final likely = _editor.suggestRoles(
      sceneId: now.sceneId,
      after: at > 0 ? lines[at - 1] : null,
    );
    return [
      for (final role in likely.take(12))
        _Chip(
          label: role.name,
          chosen: now.roles.contains(role.id),
          onTap: () => _desk.setSpeaker(role),
        ),
      _Chip(
        icon: Icons.person_add_alt_1_outlined,
        label: 'Andere',
        chosen: false,
        onTap: _desk.writeSpeaker,
      ),
    ];
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      canRequestFocus: false,
      onTap: onTap,
      child: SizedBox(
        width: 48,
        height: double.infinity,
        child: Icon(
          icon,
          size: 22,
          color: onTap == null ? Theme.of(context).disabledColor : color,
        ),
      ),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({
    this.icon,
    required this.label,
    required this.chosen,
    required this.onTap,
  });
  final IconData? icon;
  final String label;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    return Semantics(
      button: true,
      selected: chosen,
      child: InkWell(
        canRequestFocus: false,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: chosen
                  ? StageTheme.selectedTint(theme.brightness)
                  : scheme.onSurface.withValues(alpha: .05),
              borderRadius: StageRadius.controlAll,
              border: chosen
                  ? Border.all(color: scheme.primary)
                  : Border.all(color: Colors.transparent),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    maxLines: 1,
                    style: StageText.chip.copyWith(color: scheme.onSurface),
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
