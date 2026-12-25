import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import '../layout/breakpoints.dart';
import 'whole_words.dart';

/// Keeps [child] above the keyboard as `Scaffold.bottomNavigationBar`, which
/// the keyboard covers otherwise. Snack bars then float above it, whereas they
/// cover a bar at the end of the page's body.
class AboveKeyboard extends StatelessWidget {
  const AboveKeyboard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: child,
  );
}

/// The bar at the bottom of a page: its state on the left, the page's main
/// [action] on the right; below each other when the text is large or the
/// screen small. Without a [message] the actions share the whole width.
///
/// Use it as `Scaffold.bottomNavigationBar`, within [AboveKeyboard] where it
/// has to stay above the keyboard (an editor).
class BottomActionBar extends StatelessWidget {
  const BottomActionBar({
    super.key,
    this.message,
    this.detail,
    this.icon,
    this.onMessageTap,
    this.secondary,
    this.above,
    required this.action,
    this.maxWidth = Breakpoints.readablePage,
  });
  final String? message, detail;
  final IconData? icon;

  /// Makes the message a button, e.g. to jump to a missing field.
  final VoidCallback? onMessageTap;

  /// Usually an [OutlinedButton] or [TextButton], left of [action].
  final Widget? secondary;

  /// Belongs to the [action] and stands above it across the whole width, such
  /// as the choice it carries out.
  final Widget? above;

  /// Usually a [FilledButton].
  final Widget action;

  /// Width of the page's column with its margins, which the bar lines up
  /// with.
  final double maxWidth;

  /// Buttons do not grow beyond this on wide screens.
  static const double _maxButtonWidth = 320;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: theme.cardTheme.color ?? scheme.surface,
      shape: Border(
        top: BorderSide(color: scheme.outlineVariant.withValues(alpha: .6)),
      ),
      child: SafeArea(
        top: false,
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: StageSpace.page(context),
                vertical: StageSpace.m,
              ),
              child: above == null
                  ? LayoutBuilder(builder: _content)
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        above!,
                        const SizedBox(height: StageSpace.m),
                        LayoutBuilder(builder: _content),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, BoxConstraints constraints) {
    final stacked = StageText.isLarge(context) || constraints.maxWidth < 300;
    final buttons = [?secondary, action];
    if (stacked) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message != null) ...[
            _message(context),
            const SizedBox(height: StageSpace.s),
          ],
          for (final (i, button) in buttons.reversed.indexed) ...[
            if (i > 0) const SizedBox(height: StageSpace.s),
            button,
          ],
        ],
      );
    }
    if (message == null) {
      final fill = constraints.maxWidth < Breakpoints.compact;
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          for (final (i, button) in buttons.indexed) ...[
            if (i > 0) const SizedBox(width: StageSpace.m),
            if (fill)
              Expanded(child: button)
            else
              Flexible(
                child: SizedBox(width: _maxButtonWidth, child: button),
              ),
          ],
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: _message(context)),
        const SizedBox(width: StageSpace.m),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: (constraints.maxWidth * .62).clamp(0, _maxButtonWidth),
          ),
          child: secondary == null
              ? action
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: secondary!),
                    const SizedBox(width: StageSpace.s),
                    Flexible(child: action),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _message(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final content = Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 20, color: scheme.onSurfaceVariant),
          const SizedBox(width: StageSpace.s),
        ],
        Expanded(
          child: WholeWords(
            texts: [
              (message!, StageText.chip),
              if (detail != null) (detail!, StageText.note),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message!,
                  style: StageText.chip.copyWith(color: scheme.onSurface),
                ),
                if (detail != null)
                  Text(
                    detail!,
                    style: StageText.note.copyWith(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    // The page's state is announced when it changes.
    if (onMessageTap == null) {
      return Semantics(container: true, liveRegion: true, child: content);
    }
    return Semantics(
      container: true,
      liveRegion: true,
      button: true,
      child: InkWell(
        borderRadius: StageRadius.controlAll,
        onTap: onMessageTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Align(
            heightFactor: 1,
            alignment: AlignmentDirectional.centerStart,
            child: content,
          ),
        ),
      ),
    );
  }
}
