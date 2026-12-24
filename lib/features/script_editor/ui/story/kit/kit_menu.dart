import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../app/theme/stage_tokens.dart';

/// One entry of a [KitMenuButton].
class KitMenuEntry {
  const KitMenuEntry(
    this.label,
    this.onTap, {
    this.mark,
    this.keys,
    this.chosen,
    this.destructive = false,
  });
  final String label;

  /// Null when it does not apply right now.
  final VoidCallback? onTap;

  /// Before the label.
  final Widget? mark;

  /// The keys that do the same.
  final String? keys;

  /// Of a choice: whether it is this one.
  final bool? chosen;
  final bool destructive;
}

/// Opens a small menu below [child]. The menu is a page of its own, so that
/// going back closes it, and the arrow keys lead through it also on the web,
/// where those of Flutter only scroll.
class KitMenuButton extends StatefulWidget {
  const KitMenuButton({
    super.key,
    required this.label,
    this.value,
    this.tooltip,
    required this.entries,
    required this.child,
  });

  /// Read out, with [value] behind it.
  final String label;
  final String? value;

  /// Seen while the mouse rests on the button.
  final String? tooltip;

  /// Asked when the menu opens.
  final List<KitMenuEntry> Function() entries;
  final Widget child;

  @override
  State<KitMenuButton> createState() => _KitMenuButtonState();
}

class _KitMenuButtonState extends State<KitMenuButton> {
  bool _open = false;

  Future<void> _show() async {
    final entries = widget.entries();
    if (entries.isEmpty || _open) return;
    final box = context.findRenderObject()! as RenderBox;
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final place = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
    setState(() => _open = true);
    final chosen = await showMenu<VoidCallback>(
      context: context,
      position: RelativeRect.fromLTRB(
        place.left,
        place.bottom,
        overlay.size.width - place.right,
        overlay.size.height - place.bottom,
      ),
      constraints: BoxConstraints(
        minWidth: 200,
        maxWidth: math.min(360, overlay.size.width - StageSpace.l * 2),
      ),
      shape: const RoundedRectangleBorder(borderRadius: StageRadius.controlAll),
      popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              duration: Duration(milliseconds: 140),
              reverseDuration: Duration(milliseconds: 100),
            ),
      items: [_MenuBody(entries)],
    );
    if (mounted) setState(() => _open = false);
    chosen?.call();
  }

  @override
  Widget build(BuildContext context) {
    final button = Semantics(
      container: true,
      button: true,
      expanded: _open,
      label: widget.label,
      value: widget.value,
      onTap: _show,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: _show,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Align(widthFactor: 1, heightFactor: 1, child: widget.child),
        ),
      ),
    );
    return widget.tooltip == null
        ? button
        : Tooltip(
            message: widget.tooltip,
            excludeFromSemantics: true,
            child: button,
          );
  }
}

class _MenuBody extends PopupMenuEntry<VoidCallback> {
  const _MenuBody(this.entries);
  final List<KitMenuEntry> entries;

  @override
  double get height => 48.0 * entries.length;
  @override
  bool represents(VoidCallback? value) => false;

  @override
  State<_MenuBody> createState() => _MenuBodyState();
}

class _MenuBodyState extends State<_MenuBody> {
  late final _nodes = [for (final _ in widget.entries) FocusNode()];

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  /// To the next entry that can be used, from the last on to the first.
  void _move(int by) {
    final count = _nodes.length;
    var at = _nodes.indexWhere((node) => node.hasFocus);
    if (at < 0 && by < 0) at = count;
    for (var i = 0; i < count; i++) {
      at = (at + by + count) % count;
      if (widget.entries[at].onTap == null) continue;
      _nodes[at].requestFocus();
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.entries.indexWhere((e) => e.chosen ?? false);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
      },
      child: Focus(
        // Holds the keys until one of the entries does.
        autofocus: current < 0,
        skipTraversal: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, entry) in widget.entries.indexed) ...[
              if (i > 0 &&
                  entry.destructive &&
                  !widget.entries[i - 1].destructive)
                const Divider(height: StageSpace.l),
              _row(context, entry, _nodes[i], autofocus: i == current),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    KitMenuEntry entry,
    FocusNode node, {
    required bool autofocus,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final color = entry.onTap == null
        ? scheme.onSurface.withValues(alpha: .38)
        : entry.destructive
        ? scheme.error
        : scheme.onSurface;
    return Semantics(
      container: true,
      button: true,
      enabled: entry.onTap != null,
      selected: entry.chosen,
      child: InkWell(
        focusNode: node,
        autofocus: autofocus,
        onTap: entry.onTap == null
            ? null
            : () => Navigator.pop(context, entry.onTap),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: StageSpace.l,
              vertical: StageSpace.s,
            ),
            child: Row(
              children: [
                if (entry.mark case final mark?) ...[
                  IconTheme.merge(
                    data: IconThemeData(
                      size: 20,
                      color: entry.onTap == null || entry.destructive
                          ? color
                          : scheme.onSurfaceVariant,
                    ),
                    child: SizedBox(width: 20, child: Center(child: mark)),
                  ),
                  const SizedBox(width: StageSpace.m),
                ],
                Expanded(
                  child: Text(
                    entry.label,
                    style: StageText.row.copyWith(fontSize: 15, color: color),
                  ),
                ),
                if (entry.keys case final keys?)
                  Padding(
                    padding: const EdgeInsets.only(left: StageSpace.l),
                    child: Text(
                      keys,
                      style: StageText.note.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (entry.chosen ?? false)
                  Padding(
                    padding: const EdgeInsets.only(left: StageSpace.m),
                    child: Icon(
                      Icons.check_rounded,
                      size: 20,
                      color: scheme.primary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The face of a button that shows a choice: tinted once something is
/// chosen, only outlined before.
class KitPill extends StatelessWidget {
  const KitPill({
    super.key,
    required this.text,
    this.mark,
    required this.chosen,
  });
  final String text;
  final Widget? mark;
  final bool chosen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = chosen ? scheme.onSurface : scheme.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: chosen ? scheme.onSurface.withValues(alpha: .06) : null,
        borderRadius: StageRadius.controlAll,
        border: Border.all(
          color: chosen ? Colors.transparent : scheme.outlineVariant,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (mark != null) ...[
              IconTheme.merge(
                data: IconThemeData(size: 16, color: color),
                child: mark!,
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                text,
                style: StageText.chip.copyWith(
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ),
            Icon(
              Icons.arrow_drop_down_rounded,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
