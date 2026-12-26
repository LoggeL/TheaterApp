import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../actions/line_actions.dart';

/// A „more“ button that opens [actions]: a menu beside it with the mouse, a
/// sheet from below with the finger.
class MoreButton extends StatefulWidget {
  const MoreButton({
    super.key,
    required this.actions,
    required this.title,
    this.touch = false,
    this.icon = Icons.more_vert_rounded,
    this.tooltip = 'Mehr',
    this.button,
    this.fromEnd = false,
  });
  final List<DeskAction> Function() actions;

  /// Heads the sheet.
  final String title;
  final bool touch;
  final IconData icon;
  final String tooltip;

  /// In place of the [icon]: a button that calls [open] and takes [focus].
  final Widget Function(FocusNode focus, VoidCallback open)? button;

  /// The menu ends where the button does, for one at the edge of the window.
  final bool fromEnd;
  static const _endWidth = 340.0;

  @override
  State<MoreButton> createState() => _MoreButtonState();
}

class _MoreButtonState extends State<MoreButton> {
  final _menu = MenuController();
  final _button = FocusNode();
  List<DeskAction> _actions = const [];

  /// Opened with the keyboard: only then the menu takes the focus.
  bool _byKey = false;

  @override
  void dispose() {
    _button.dispose();
    super.dispose();
  }

  void _open() {
    final actions = widget.actions();
    if (widget.touch) {
      showActionSheet(context, widget.title, actions);
      return;
    }
    if (_menu.isOpen) return _menu.close();
    setState(() {
      _actions = actions;
      _byKey = _button.hasFocus;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _menu.open();
    });
  }

  @override
  Widget build(BuildContext context) => MenuAnchor(
    controller: _menu,
    childFocusNode: _byKey ? _button : null,
    style: widget.button == null
        ? menuStyle(context)
        : !widget.fromEnd
        ? menuStyle(
            context,
          ).copyWith(alignment: AlignmentDirectional.bottomStart)
        : menuStyle(context).copyWith(
            alignment: AlignmentDirectional.bottomEnd,
            fixedSize: const WidgetStatePropertyAll(
              Size.fromWidth(MoreButton._endWidth),
            ),
          ),
    alignmentOffset: widget.fromEnd
        ? const Offset(-MoreButton._endWidth, StageSpace.xs)
        : widget.button != null
        ? const Offset(0, StageSpace.xs)
        : null,
    menuChildren: menuButtons(context, _actions, focusFirst: _byKey),
    child:
        widget.button?.call(_button, _open) ??
        IconButton(
          focusNode: _button,
          tooltip: widget.tooltip,
          onPressed: _open,
          icon: Icon(widget.icon, size: 20),
        ),
  );
}

/// The heading of a column beside the manuscript.
class PanelHead extends StatelessWidget {
  const PanelHead(this.title, {super.key, this.note, this.actions = const []});
  final String title;
  final String? note;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      StageSpace.l,
      StageSpace.m,
      StageSpace.xs,
      StageSpace.xs,
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(title, style: StageText.section),
              ),
              if (note != null)
                Text(
                  note!,
                  style: StageText.note.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        ...actions,
      ],
    ),
  );
}

/// Said in place of a list that is empty.
class PanelNote extends StatelessWidget {
  const PanelNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: StageSpace.l,
      vertical: StageSpace.s,
    ),
    child: Text(
      text,
      style: StageText.note.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}
