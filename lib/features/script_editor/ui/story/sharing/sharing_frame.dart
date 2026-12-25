import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../../data/api_client.dart';
import '../../../../../shared/feedback.dart';
import '../../../../../shared/layout/breakpoints.dart';
import '../../../../../shared/widgets.dart';

/// Opens [page] as a sheet on phones and as a dialog on wider windows. It
/// closes only through its buttons and the way back, which its pages guard:
/// dragging it down would lose what is chosen.
Future<void> openSharing(BuildContext context, Widget page) {
  final size = MediaQuery.sizeOf(context);
  if (size.width < Breakpoints.compact) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      showDragHandle: false,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          top: StageSpace.l,
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(height: size.height * .92, child: page),
      ),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (_) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 560,
        height: math.min(size.height * .85, 760),
        child: Padding(
          padding: const EdgeInsets.only(top: StageSpace.l),
          child: page,
        ),
      ),
    ),
  );
}

/// One page of the sheet: its title with the ways out, what scrolls, and
/// what stays below it.
class SharingFrame extends StatelessWidget {
  const SharingFrame({
    super.key,
    required this.title,
    this.subtitle,
    this.onBack,
    this.header,
    required this.child,
    this.footer,
  });
  final String title;
  final String? subtitle;

  /// To the page before; without it the sheet closes.
  final VoidCallback? onBack;
  final Widget? header;
  final Widget child;
  final Widget? footer;

  static const inset = EdgeInsets.symmetric(horizontal: StageSpace.l);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            onBack == null ? StageSpace.l : StageSpace.xs,
            0,
            StageSpace.xs,
            StageSpace.s,
          ),
          child: Row(
            children: [
              if (onBack != null)
                IconButton(
                  tooltip: 'Zurück',
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              Expanded(
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.34,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: WholeText(
                          title,
                          style: StageText.spotlight.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      if (subtitle case final subtitle?)
                        WholeText(
                          subtitle,
                          style: StageText.note.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (onBack == null)
                IconButton(
                  tooltip: 'Schließen',
                  onPressed: () => Navigator.maybePop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
        ),
        if (header case final header?)
          Padding(
            padding: inset.copyWith(bottom: StageSpace.m),
            child: header,
          ),
        Expanded(child: child),
        ?footer,
      ],
    );
  }
}

/// Why asking for the shares, or with [sent] changing them, has failed.
/// Without an answer nobody can tell whether a change has arrived.
String sharingProblem(Object error, {bool sent = false}) =>
    error is! ApiException || error.statusCode != 0
    ? userMessage(error)
    : sent
    ? 'Keine Antwort vom Server. Ob die Änderung angekommen ist, ist offen. '
          'Versuche es noch einmal, sobald du wieder Verbindung hast.'
    : 'Keine Verbindung zum Server. Freigaben lassen sich nur online ansehen '
          'und ändern.';

/// A page of the sheet that changes something at the server: it waits for the
/// answer, and says above everything else why something did not work.
mixin SharingPage<T extends StatefulWidget> on State<T> {
  /// Of the list of the page.
  final scroll = ScrollController();
  bool busy = false;
  String? error;

  /// The server did not take a change: what is shown may be out of date.
  void refused(String message) {}

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await work();
    } catch (failure) {
      if (!mounted) return;
      final message = sharingProblem(failure, sent: true);
      setState(() => error = message);
      // It stands above everything else, where even the largest text has room.
      if (scroll.hasClients) {
        scroll.animateTo(0, duration: Durations.medium2, curve: Curves.ease);
      }
      if (failure is ApiException && !failure.retryable) refused(message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// The way back to the page before: asks before anything [written] is lost.
  Future<void> leave(VoidCallback go, {required bool written}) async {
    if (busy || written && !await confirmDiscardChanges(context)) return;
    if (mounted) go();
  }

  /// The [error], as the first of the page.
  List<Widget> problem() => [
    if (error case final error?) ...[
      Semantics(
        liveRegion: true,
        child: NoticeBar(
          error,
          key: const ValueKey('share-error'),
          icon: Icons.error_outline_rounded,
          tone: NoticeTone.error,
        ),
      ),
      const SizedBox(height: StageSpace.l),
    ],
  ];
}
