import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../kit/kit.dart';
import '../kit/kit_menu.dart';
import 'group_head.dart' show FolderNameField;
import 'page_groups.dart';

/// The folder of a page, to put it into another one; a new one is named right
/// here.
class FolderMenu extends StatefulWidget {
  const FolderMenu({
    super.key,
    required this.value,
    required this.folders,
    required this.onChanged,
  });
  final String value;

  /// Asked when the menu opens.
  final List<String> Function() folders;
  final ValueChanged<String> onChanged;

  @override
  State<FolderMenu> createState() => _FolderMenuState();
}

class _FolderMenuState extends State<FolderMenu> {
  TextEditingController? _name;
  final _focus = FocusNode(debugLabel: 'new folder');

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

  void _begin() {
    setState(() => _name = TextEditingController());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _finish({bool keep = true}) {
    final field = _name;
    if (field == null || !mounted) return;
    setState(() => _name = null);
    WidgetsBinding.instance.addPostFrameCallback((_) => field.dispose());
    if (keep && field.text.trim().isNotEmpty) widget.onChanged(field.text);
  }

  @override
  Widget build(BuildContext context) {
    if (_name case final name?) {
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              _finish(keep: false),
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240),
          child: FolderNameField(
            controller: name,
            focusNode: _focus,
            onDone: _finish,
          ),
        ),
      );
    }
    final value = widget.value;
    return KitMenuButton(
      label: 'Mappe',
      value: value.isEmpty ? PageGroup.shelfTitle : value,
      tooltip: 'Mappe',
      entries: () => [
        for (final folder in ['', ...widget.folders()])
          KitMenuEntry(
            folder.isEmpty ? PageGroup.shelfTitle : folder,
            () {
              if (folder != value) widget.onChanged(folder);
            },
            mark: Icon(
              folder.isEmpty ? Icons.inbox_outlined : Icons.folder_outlined,
            ),
            chosen: folder == value,
          ),
        KitMenuEntry(
          'Neue Mappe …',
          _begin,
          mark: const Icon(Icons.create_new_folder_outlined),
        ),
      ],
      child: KitPill(
        text: value.isEmpty ? PageGroup.shelfTitle : value,
        mark: Icon(
          value.isEmpty ? Icons.inbox_outlined : Icons.folder_outlined,
        ),
        chosen: value.isNotEmpty,
      ),
    );
  }
}

/// Asks which folder [page] goes into. Returns its name, '' for none, or null
/// when nothing was decided.
Future<String?> pickFolder(
  BuildContext context, {
  required String page,
  required String current,
  required List<String> folders,
}) {
  final size = MediaQuery.sizeOf(context);
  final picker = _FolderPicker(page: page, current: current, folders: folders);
  if (size.width < Breakpoints.compact) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: picker,
      ),
    );
  }
  return showDialog<String>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 400,
          maxHeight: math.min(size.height * .8, 640),
        ),
        child: Padding(
          padding: const EdgeInsets.only(top: StageSpace.l),
          child: picker,
        ),
      ),
    ),
  );
}

class _FolderPicker extends StatefulWidget {
  const _FolderPicker({
    required this.page,
    required this.current,
    required this.folders,
  });
  final String page, current;
  final List<String> folders;

  @override
  State<_FolderPicker> createState() => _FolderPickerState();
}

class _FolderPickerState extends State<_FolderPicker> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _take() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(
        StageSpace.s,
        0,
        StageSpace.s,
        StageSpace.l,
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            StageSpace.l,
            0,
            StageSpace.l,
            StageSpace.s,
          ),
          child: Semantics(
            header: true,
            child: WholeText(
              'In welche Mappe?',
              style: StageText.section.copyWith(color: scheme.onSurface),
            ),
          ),
        ),
        for (final folder in ['', ...widget.folders])
          _row(context, folder, chosen: folder == widget.current),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            StageSpace.l,
            StageSpace.m,
            StageSpace.l,
            0,
          ),
          child: TextField(
            controller: _name,
            maxLength: 60,
            buildCounter: nearLimitCounter,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.sentences,
            onEditingComplete: _take,
            decoration: InputDecoration(
              hintText: 'Neue Mappe',
              contentPadding: const EdgeInsets.all(StageSpace.m),
              prefixIcon: const Icon(Icons.create_new_folder_outlined),
              suffixIcon: ValueListenableBuilder(
                valueListenable: _name,
                builder: (context, text, _) => text.text.trim().isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: 'In diese Mappe legen',
                        onPressed: _take,
                        icon: const Icon(Icons.check_rounded),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, String folder, {required bool chosen}) {
    final scheme = Theme.of(context).colorScheme;
    final name = folder.isEmpty ? PageGroup.shelfTitle : folder;
    final style = StageText.row.copyWith(
      color: scheme.onSurface,
      fontWeight: chosen ? FontWeight.w700 : null,
    );
    return Semantics(
      container: true,
      button: true,
      selected: chosen,
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: () => Navigator.pop(context, folder),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: StageSpace.l,
            vertical: StageSpace.m,
          ),
          child: Row(
            children: [
              Icon(
                folder.isEmpty ? Icons.inbox_outlined : Icons.folder_outlined,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: StageSpace.m),
              Expanded(child: WholeText(name, style: style)),
              if (chosen) Icon(Icons.check_rounded, color: scheme.primary),
            ],
          ),
        ),
      ),
    );
  }
}
