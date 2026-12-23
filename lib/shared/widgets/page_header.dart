import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import 'brand_logo.dart';
import 'whole_words.dart';

class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    style: TextStyle(
      fontSize: 12,
      letterSpacing: .8,
      fontWeight: FontWeight.w700,
      color: color ?? Theme.of(context).colorScheme.primary,
    ),
  );
}

/// Heading of a section: title, an optional [count] in grey and at most one
/// link ([action] with [onAction]) or a [trailing] widget.
class SectionHead extends StatelessWidget {
  const SectionHead(
    this.title, {
    super.key,
    this.count,
    this.action,
    this.onAction,
    this.trailing,
    this.top = StageSpace.xl,
  }) : assert(
         action == null || trailing == null,
         'A section head has one link at most.',
       );
  final String title;
  final int? count;
  final String? action;
  final VoidCallback? onAction;
  final Widget? trailing;

  /// Space above; 0 for the first section of a page.
  final double top;

  static const _buttonHeight = 44.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final heading = Semantics(
      header: true,
      child: WholeWords(
        texts: [(title, StageText.section)],
        child: Text.rich(
          TextSpan(
            text: title,
            children: [
              if (count != null)
                TextSpan(
                  text: ' $count',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
          style: StageText.section.copyWith(color: scheme.onSurface),
        ),
      ),
    );
    final link =
        trailing ??
        (action == null
            ? null
            : TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(_buttonHeight, _buttonHeight),
                  padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
                ),
                onPressed: onAction,
                child: Text(action!),
              ));
    if (link == null) {
      return Padding(
        padding: EdgeInsets.only(top: top, bottom: StageSpace.s),
        child: heading,
      );
    }
    // With very large text the link no longer fits beside the title.
    if (MediaQuery.textScalerOf(context).scale(10) > 15) {
      return Padding(
        padding: EdgeInsets.only(top: top),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [heading, link],
        ),
      );
    }
    // The link is taller than the title: it takes part of the space around.
    return Padding(
      padding: EdgeInsets.only(top: top > 12 ? top - 12 : 0),
      child: Row(
        children: [
          Expanded(child: heading),
          link,
        ],
      ),
    );
  }
}

/// The former name of [SectionHead].
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => SectionHead(title, trailing: trailing);
}

/// A page title whose closing full stop takes the accent colour. The text
/// stays the plain [title].
class _DotTitle extends StatelessWidget {
  const _DotTitle(this.title, {this.maxLines});
  final String title;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dot = title.endsWith('.');
    return Semantics(
      header: true,
      child: Text.rich(
        TextSpan(
          text: dot ? title.substring(0, title.length - 1) : title,
          children: [
            if (dot)
              TextSpan(
                text: '.',
                style: TextStyle(color: scheme.primary),
              ),
          ],
        ),
        style: StageText.page.copyWith(color: scheme.onSurface),
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        // Three times the body size already: enlarged further it would no
        // longer fit one word per line on a phone.
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5),
      ),
    );
  }
}

/// Large page title in the style of the main sections: optional eyebrow,
/// headline and a short subtitle.
class PageHeader extends StatelessWidget {
  const PageHeader(
    this.title, {
    super.key,
    this.eyebrow,
    this.subtitle,
    this.trailing,
  });
  final String title;
  final String? eyebrow, subtitle;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: StageSpace.l),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (eyebrow != null) ...[
                  Eyebrow(eyebrow!),
                  const SizedBox(height: StageSpace.s),
                ],
                _DotTitle(title),
                if (subtitle != null) ...[
                  const SizedBox(height: StageSpace.xs),
                  Text(
                    subtitle!,
                    style: StageText.note.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// What the app shell adds to every [StageHeader] below it: its [logo]
/// (e.g. one that reacts to taps) and [actions] such as sync and admin.
class StageHeaderScope extends InheritedWidget {
  const StageHeaderScope({
    super.key,
    this.logo,
    this.showLogo = true,
    this.actions = const [],
    required super.child,
  });
  final Widget? logo;

  /// Without it, e.g. where the logo stands beside the section, the title
  /// starts in line with the content below.
  final bool showLogo;
  final List<Widget> actions;

  static StageHeaderScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StageHeaderScope>();

  @override
  bool updateShouldNotify(StageHeaderScope oldWidget) =>
      logo != oldWidget.logo ||
      showLogo != oldWidget.showLogo ||
      actions != oldWidget.actions;
}

/// The one head of a main section, 60 high: logo, title with the orange full
/// stop, an optional [subtitle] and up to three [actions] of 44 (use
/// [IconButton]s). The shell's own actions follow from [StageHeaderScope].
///
/// Brings the inset for the status bar itself, so it needs no app bar and no
/// [SafeArea] above it. Side margins are the page's.
class StageHeader extends StatelessWidget {
  const StageHeader(
    this.title, {
    super.key,
    this.subtitle,
    this.actions = const [],
  });
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  static const double logoSize = 30;
  static const double height = 60;
  static const double _actionSize = 44;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scope = StageHeaderScope.maybeOf(context);
    final buttons = [...actions, ...?scope?.actions];
    final logo = scope?.showLogo == false
        ? null
        : scope?.logo ?? const BrandLogo(size: logoSize);
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DotTitle(title, maxLines: 2),
        if (subtitle != null)
          Text(
            subtitle!,
            style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
          ),
      ],
    );
    final bar = IconButtonTheme(
      data: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: scheme.onSurface,
          fixedSize: const Size.square(_actionSize),
          minimumSize: const Size.square(_actionSize),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: buttons),
    );
    return Padding(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: height),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final room =
                constraints.maxWidth -
                (logo == null ? 0 : logoSize + StageSpace.m) -
                buttons.length * _actionSize;
            // With large text on a small phone the title gets its own line
            // instead of breaking inside a word.
            if (buttons.isNotEmpty && room < _longestWord(context)) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [?logo, const Spacer(), bar]),
                  text,
                  const SizedBox(height: StageSpace.s),
                ],
              );
            }
            return Align(
              alignment: AlignmentDirectional.centerStart,
              heightFactor: 1,
              child: Row(
                children: [
                  if (logo != null) ...[
                    logo,
                    const SizedBox(width: StageSpace.m),
                  ],
                  Expanded(child: text),
                  bar,
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// Rough width of the title's longest word; measuring would lay the text
  /// out twice.
  double _longestWord(BuildContext context) {
    var longest = 0;
    for (final word in title.split(' ')) {
      if (word.length > longest) longest = word.length;
    }
    final size = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.5).scale(StageText.page.fontSize!);
    return longest * size * .56;
  }
}
