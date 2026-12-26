import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../../../shared/widgets/row_sheet.dart';
import '../../domain/script_source.dart';
import '../../domain/story/scene_order.dart';
import '../desk/writing_desk.dart';
import '../line_look.dart';
import '../planning/planning_parts.dart' show commandKey;
import '../story/capture/capture_dialog.dart';
import '../story/story_desk.dart';
import '../workspace/workbench.dart' show Workbench;
import 'edit_dialogs.dart';

/// Something that can be done, for a menu, a sheet or a bar.
class DeskAction {
  const DeskAction(
    this.icon,
    this.label,
    this.run, {
    this.keys,
    this.checked = false,
    this.color,
    this.destructive = false,
    this.children = const [],
    this.note,
  });
  final IconData icon;
  final String label;

  /// What comes of it, in a sentence below the label.
  final String? note;

  /// Null when it does not apply right now.
  final VoidCallback? run;

  /// The keys that do the same, as text.
  final String? keys;
  final bool checked, destructive;
  final Color? color;

  /// Opens further actions instead.
  final List<DeskAction> children;
}

/// The story behind the manuscript [context] is in; null where that stands
/// alone.
StoryDesk? _storyAt(BuildContext context) {
  StoryDesk? story;
  context.visitAncestorElements((element) {
    if (element case StatefulElement(:final Workbench state)) {
      story = state.story;
    }
    return story == null;
  });
  return story;
}

/// What can be done with [ids], one line or several.
List<DeskAction> lineActions(
  BuildContext context,
  WritingDesk desk,
  List<String> ids,
) {
  final one = ids.length == 1 ? desk.block(ids.single) : null;
  void on(void Function() act) {
    if (one != null && desk.chosen.isEmpty) {
      if (desk.lineId != one.id) desk.write(WritingPlace(one.id));
    }
    act();
  }

  final kinds = {for (final id in ids) desk.block(id)?.kind};
  final story = _storyAt(context);
  final written = ids.any(
    (id) => desk.block(id)?.text.trim().isNotEmpty ?? false,
  );
  return [
    DeskAction(
      Icons.swap_horiz_rounded,
      'Zeilenart',
      null,
      children: [
        for (final kind in lineKinds)
          DeskAction(
            kind.icon,
            kind.label,
            () => on(() => desk.kindOfLines(kind)),
            color: kind.color,
            checked: kinds.length == 1 && kinds.single == kind,
          ),
      ],
    ),
    DeskAction(
      Icons.person_outline_rounded,
      'Rolle ändern …',
      () => pickSpeakers(context, desk, ids),
      keys: 'Alt+Enter',
    ),
    if (one != null && one.kind == BlockKind.dialogue)
      DeskAction(
        Icons.mic_none_rounded,
        'Mikrofon …',
        () => editMicrophone(context, desk, one),
      ),
    if (one != null) ...[
      DeskAction(
        Icons.sticky_note_2_outlined,
        'Randnotiz …',
        () => desk.onNote?.call(one.id),
        keys: '$commandKey+Umschalt+M',
      ),
      DeskAction(
        Icons.vertical_align_top_rounded,
        'Zeile darüber einfügen',
        () => desk.addLineAbove(one.id),
      ),
    ],
    DeskAction(
      Icons.arrow_upward_rounded,
      'Nach oben',
      () => on(() => desk.moveLines(-1)),
      keys: 'Alt+Pfeil hoch',
    ),
    DeskAction(
      Icons.arrow_downward_rounded,
      'Nach unten',
      () => on(() => desk.moveLines(1)),
      keys: 'Alt+Pfeil runter',
    ),
    DeskAction(Icons.copy_rounded, 'Kopieren', () => on(desk.copyLines)),
    if (story != null && story.has(StoryArea.notebook)) ...[
      DeskAction(
        Icons.lightbulb_outline_rounded,
        'Ins Notizbuch …',
        written
            ? () => captureThought(
                context,
                story,
                text: desk.asText(ids),
                sceneId: desk.sceneOf(ids.first),
              )
            : null,
      ),
      DeskAction(
        Icons.drive_file_move_outline,
        'Ins Notizbuch verschieben',
        written ? () => moveToNotebook(context, desk, story, ids) : null,
      ),
    ],
    if (ids.any((id) => !(desk.scene(desk.sceneOf(id) ?? '')?.parked ?? false)))
      DeskAction(
        Icons.inventory_2_outlined,
        'In die Ablage',
        () => desk.shelveLines(ids),
      ),
    DeskAction(
      Icons.delete_outline_rounded,
      'Löschen',
      () => desk.deleteLines(ids),
      destructive: true,
    ),
  ];
}

/// What can be done with a scene.
List<DeskAction> sceneActions(
  BuildContext context,
  WritingDesk desk,
  String id,
) {
  final scene = desk.scene(id);
  if (scene == null) return const [];
  final played = [
    for (final s in desk.scenes)
      if (!s.parked) s.id,
  ];
  final at = played.indexOf(id);
  return [
    DeskAction(
      Icons.edit_outlined,
      scene.parked ? 'Umbenennen …' : 'Titel und Nummer …',
      () => editScene(context, desk, scene),
    ),
    DeskAction(
      Icons.sticky_note_2_outlined,
      'Randnotiz …',
      () => desk.onNote?.call(id),
    ),
    if (!scene.parked) ...[
      if (desk.onShare case final share?)
        DeskAction(
          Icons.group_add_outlined,
          'Szene freigeben …',
          () => share(id),
        ),
      DeskAction(
        Icons.add_rounded,
        'Neue Szene darunter',
        () => desk.addScene(after: id),
      ),
      DeskAction(
        Icons.arrow_upward_rounded,
        'Nach oben',
        at <= 0
            ? null
            : () => desk.editor.orderScene(
                id,
                after: at == 1 ? null : played[at - 2],
              ),
      ),
      DeskAction(
        Icons.arrow_downward_rounded,
        'Nach unten',
        at < 0 || at == played.length - 1
            ? null
            : () => desk.editor.orderScene(id, after: played[at + 1]),
      ),
      DeskAction(
        Icons.inventory_2_outlined,
        'In die Ablage',
        () => desk.shelveScene(id),
      ),
    ] else
      DeskAction(
        Icons.unarchive_outlined,
        'Zurück ins Stück',
        () => desk.editor.orderScene(id, after: played.lastOrNull),
      ),
    DeskAction(
      Icons.delete_outline_rounded,
      'Löschen',
      () => desk.deleteScene(id),
      destructive: true,
    ),
  ];
}

/// The look of a menu of [menuButtons], as that of the app's popup menus.
MenuStyle menuStyle(BuildContext context) => MenuStyle(
  backgroundColor: WidgetStatePropertyAll(
    Theme.of(context).popupMenuTheme.color,
  ),
  surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
  shape: const WidgetStatePropertyAll(
    RoundedRectangleBorder(borderRadius: StageRadius.controlAll),
  ),
);

/// [actions] as the entries of a [MenuAnchor]. With [focusFirst] the first of
/// them that can be chosen takes the focus.
List<Widget> menuButtons(
  BuildContext context,
  List<DeskAction> actions, {
  bool focusFirst = false,
}) {
  final first = focusFirst
      ? actions.where((a) => a.run != null && a.children.isEmpty).firstOrNull
      : null;
  final theme = Theme.of(context), scheme = theme.colorScheme;
  final style = MenuItemButton.styleFrom(
    minimumSize: const Size(220, 44),
    // The font comes from the theme; the menu does not pass it on.
    textStyle: theme.textTheme.labelLarge!
        .merge(StageText.button)
        .copyWith(fontWeight: FontWeight.w500),
  );
  Widget icon(DeskAction action) => Icon(
    action.icon,
    size: 18,
    color: action.destructive
        ? scheme.error
        : action.color == null
        ? scheme.onSurfaceVariant
        : StageTheme.tintedLabel(
            action.color!,
            theme.brightness,
            minimum: 3,
          ).foreground,
  );
  return [
    for (final action in actions)
      if (action.children.isNotEmpty)
        SubmenuButton(
          style: style,
          menuStyle: menuStyle(context),
          leadingIcon: icon(action),
          menuChildren: menuButtons(context, action.children),
          child: Text(action.label),
        )
      else
        MenuItemButton(
          autofocus: identical(action, first),
          style: action.destructive
              ? style.copyWith(
                  foregroundColor: WidgetStatePropertyAll(scheme.error),
                )
              : style,
          leadingIcon: icon(action),
          trailingIcon: action.checked
              ? Icon(Icons.check_rounded, size: 18, color: scheme.primary)
              : action.keys == null
              ? null
              : Text(
                  action.keys!,
                  style: StageText.note.copyWith(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
          onPressed: action.run,
          child: action.note == null
              ? Text(action.label)
              : _Noted(action.label, action.note!),
        ),
  ];
}

/// An entry of a menu that says below its [label] what comes of it.
class _Noted extends StatelessWidget {
  const _Noted(this.label, this.note);
  final String label, note;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 300),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(
            note,
            style: StageText.note.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    ),
  );
}

/// The same as a sheet from below, for the finger.
Future<void> showActionSheet(
  BuildContext context,
  String title,
  List<DeskAction> actions,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) {
    final scheme = Theme.of(context).colorScheme;
    Widget row(DeskAction action) => SheetRow(
      icon: action.icon,
      iconColor: action.destructive ? scheme.error : action.color,
      title: action.label,
      titleStyle: action.destructive
          ? TextStyle(color: scheme.error)
          : action.run == null && action.children.isEmpty
          ? TextStyle(color: scheme.onSurfaceVariant)
          : null,
      subtitle: action.note,
      trailing: action.checked
          ? Icon(Icons.check_rounded, color: scheme.primary)
          : action.children.isNotEmpty
          ? null
          : const SizedBox.shrink(),
      onTap: action.children.isNotEmpty
          ? () {
              Navigator.pop(context);
              showActionSheet(context, action.label, action.children);
            }
          : action.run == null
          ? null
          : () {
              Navigator.pop(context);
              action.run!();
            },
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        StageSpace.l,
        0,
        StageSpace.l,
        StageSpace.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: StageSpace.m),
            child: Text(title, style: StageText.section),
          ),
          RowSheet(children: [for (final action in actions) row(action)]),
        ],
      ),
    );
  },
);
