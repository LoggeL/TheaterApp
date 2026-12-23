import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import '../layout/breakpoints.dart';
import 'whole_words.dart';

/// What creates an entry of the list on a page, in the same place on every
/// page: in the app bar of wide windows, floating above the list on phones.
/// Hand [actions] to the app bar and [button] to the scaffold.
class CreateAction {
  const CreateAction(this.label, {this.icon = Icons.add, this.onPressed});
  final String label;
  final IconData icon;

  /// None while it cannot be used.
  final VoidCallback? onPressed;

  static bool _wide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= Breakpoints.rail;

  List<Widget> actions(BuildContext context) => [
    if (_wide(context))
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
        child: FilledButton.icon(
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label),
        ),
      ),
  ];

  /// With its label as long as that leaves part of the list beside it free.
  Widget? button(BuildContext context) {
    if (_wide(context)) return null;
    const around = 72.0;
    final room = MediaQuery.sizeOf(context).width * .75 - around;
    return StageText.isLarge(context) &&
            !WholeWords.labelsFit(context, room, [label], StageText.button)
        ? FloatingActionButton(
            onPressed: onPressed,
            child: Icon(icon, semanticLabel: label),
          )
        : FloatingActionButton.extended(
            onPressed: onPressed,
            icon: Icon(icon),
            label: Text(label),
          );
  }
}
