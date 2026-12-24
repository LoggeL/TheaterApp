import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/kit.dart';
import 'notebook.dart';
import 'page_groups.dart';
import 'page_row.dart';

/// The name of a folder above its pages: folds them, takes a page dropped on
/// it, and is written over to rename it.
class GroupHead extends StatefulWidget {
  const GroupHead({
    super.key,
    required this.notebook,
    required this.group,
    required this.count,
    required this.folded,
    this.dragging,
  });
  final Notebook notebook;
  final PageGroup group;
  final int count;
  final bool folded;

  /// See [PageRow.dragging]; without it nothing can be dropped here.
  final ValueNotifier<String?>? dragging;

  @override
  State<GroupHead> createState() => _GroupHeadState();
}

class _GroupHeadState extends State<GroupHead> {
  /// The name being written; null while it only stands there. It is taken
  /// over at the end, as one step for all pages.
  TextEditingController? _name;
  final _focus = FocusNode(debugLabel: 'folder name');

  Notebook get _notebook => widget.notebook;
  PageGroup get _group => widget.group;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _finish();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _name?.dispose();
    super.dispose();
  }

  void _rename() {
    final name = _group.folder!;
    setState(() {
      _name = TextEditingController.fromValue(
        TextEditingValue(
          text: name,
          selection: TextSelection(baseOffset: 0, extentOffset: name.length),
        ),
      );
    });
    // The menu gives the focus back first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _finish({bool keep = true}) {
    final field = _name;
    if (field == null || !mounted) return;
    setState(() => _name = null);
    WidgetsBinding.instance.addPostFrameCallback((_) => field.dispose());
    if (!keep || field.text.trim().isEmpty) return;
    final name = field.text.trim(), was = _group.folder!;
    // The same word written in another way is meant.
    final to = name.toLowerCase() == was.toLowerCase()
        ? name
        : _notebook.folderNamed(name);
    _notebook.moveFolder(was, to);
  }

  void _dissolve() {
    _notebook.moveFolder(_group.folder!, '');
    showUndo(
      ScaffoldMessenger.of(context),
      _notebook.editor,
      'Mappe „${_group.title}“ aufgelöst',
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final head = _name == null ? _title(context) : _field(context);
    final row = Stack(
      children: [
        head,
        if (_group.isFolder && _name == null)
          PositionedDirectional(
            end: 0,
            top: 0,
            bottom: 0,
            width: rowGutter,
            child: MoreMenu(
              tooltip: 'Mehr zur Mappe ${_group.title}',
              icon: Icons.more_horiz_rounded,
              items: () => [
                DeskAction(
                  Icons.add_rounded,
                  'Neue Notiz in dieser Mappe',
                  () => _notebook.begin(folder: _group.folder),
                ),
                DeskAction(
                  Icons.drive_file_rename_outline_rounded,
                  'Umbenennen',
                  _rename,
                ),
                DeskAction(
                  Icons.folder_off_outlined,
                  'Auflösen, Notizen behalten',
                  _dissolve,
                ),
              ],
            ),
          ),
      ],
    );
    final dragging = widget.dragging;
    if (dragging == null) return row;
    return DragTarget<String>(
      onAcceptWithDetails: (details) => _notebook.place(details.data, _group),
      builder: (context, over, _) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: StageRadius.controlAll,
          color: over.isEmpty ? null : scheme.primary.withValues(alpha: .14),
        ),
        child: row,
      ),
    );
  }

  Widget _title(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = scheme.onSurfaceVariant;
    final style = StageText.chip.copyWith(color: quiet);
    return Semantics(
      container: true,
      button: true,
      expanded: !widget.folded,
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: () => _notebook.fold(_group.id, !widget.folded),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              SizedBox(
                width: rowGutter,
                child: Icon(
                  widget.folded
                      ? Icons.chevron_right_rounded
                      : Icons.expand_more_rounded,
                  size: 20,
                  color: quiet,
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: StageSpace.s),
                  child: WholeWords(
                    texts: [(_group.title, style)],
                    child: Text.rich(
                      TextSpan(
                        text: _group.title,
                        children: [
                          if (widget.count > 0)
                            TextSpan(
                              text: '  ${widget.count}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                        ],
                      ),
                      style: style,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: rowGutter),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): () =>
          _finish(keep: false),
    },
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
      child: FolderNameField(
        controller: _name!,
        focusNode: _focus,
        onDone: _finish,
      ),
    ),
  );
}

/// One line for the name of a folder.
class FolderNameField extends StatelessWidget {
  const FolderNameField({
    super.key,
    required this.controller,
    this.focusNode,
    required this.onDone,
    this.autofocus = false,
  });
  final TextEditingController controller;
  final FocusNode? focusNode;
  final VoidCallback onDone;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    focusNode: focusNode,
    autofocus: autofocus,
    maxLength: 60,
    buildCounter: nearLimitCounter,
    textInputAction: TextInputAction.done,
    textCapitalization: TextCapitalization.sentences,
    style: StageText.row.copyWith(fontSize: 15),
    onEditingComplete: onDone,
    decoration: const InputDecoration(
      isDense: true,
      hintText: 'Name der Mappe',
      contentPadding: EdgeInsets.all(StageSpace.m),
    ),
  );
}
