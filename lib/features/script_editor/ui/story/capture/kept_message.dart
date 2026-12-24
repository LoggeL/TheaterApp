import 'package:flutter/material.dart';

import '../../../domain/script_editor.dart';
import '../kit/kit.dart';

/// Tells that something was put into the story, with the way to it and the
/// way back. Like [showUndo] it goes with the next change and with the page.
void showKept(
  BuildContext context,
  ScaffoldMessengerState messenger,
  ScriptEditor editor,
  String message, {
  required VoidCallback onView,
  VoidCallback? undo,
}) {
  final after = editor.source;
  final assisted = MediaQuery.accessibleNavigationOf(messenger.context);
  final route = ModalRoute.of(context);
  late final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> shown;
  var gone = false;
  void act(VoidCallback run) {
    if (gone) return;
    gone = true;
    shown.close();
    run();
  }

  shown = (messenger..removeCurrentSnackBar()).showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 10),
      persist: assisted,
      showCloseIcon: assisted,
      padding: const EdgeInsets.fromLTRB(StageSpace.l, 2, StageSpace.xs, 2),
      content: _KeptMessage(
        message,
        onView: () => act(onView),
        onUndo: () => act(undo ?? editor.undo),
      ),
    ),
  );
  void look() {
    // Another page has come, or this one is on its way out.
    final left =
        route != null &&
        (route.animation?.status == AnimationStatus.reverse ||
            route.secondaryAnimation?.status == AnimationStatus.forward);
    if (gone || !left && identical(editor.source, after)) return;
    gone = true;
    shown.close();
  }

  final moves = Listenable.merge([
    editor,
    route?.animation,
    route?.secondaryAnimation,
  ])..addListener(look);
  shown.closed.whenComplete(() {
    gone = true;
    moves.removeListener(look);
  });
}

class _KeptMessage extends StatelessWidget {
  const _KeptMessage(this.text, {required this.onView, required this.onUndo});
  final String text;
  final VoidCallback onView, onUndo;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.inversePrimary;
    Widget button(String label, VoidCallback onTap) => TextButton(
      style: TextButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: StageSpace.m),
      ),
      onPressed: onTap,
      child: Text(label),
    );
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: StageSpace.s),
          child: Text(text),
        ),
        Wrap(
          children: [button('Ansehen', onView), button('Rückgängig', onUndo)],
        ),
      ],
    );
  }
}
