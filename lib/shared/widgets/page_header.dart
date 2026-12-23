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
  const _DotTitle(this.title, {this.maxLines, this.scale});
  final String title;
  final int? maxLines;

  /// Instead of [scaleOf], where the title has to fit.
  final double? scale;

  /// Three times the body size already: enlarged further it would no longer
  /// fit one word per line on a phone.
  static double scaleOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.5).scale(10) /
      10;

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
        textScaler: TextScaler.linear(scale ?? scaleOf(context)),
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

/// A main section: its [header], a [StageHeader], stays in place and [child]
/// scrolls below it. The list ends at the header instead of running on
/// beneath it and the status bar, so nothing has to cover it, and scrolling
/// neither builds nor paints the header.
class StagePage extends StatelessWidget {
  const StagePage({
    super.key,
    required this.header,
    required this.side,
    required this.child,
  });
  final Widget header;

  /// The side margin of the page, for the header; [child] brings its own.
  final double side;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      // Its own layer: a [LayoutBuilder] around the page lays it out with
      // every frame the list builds something in.
      RepaintBoundary(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: side),
          child: header,
        ),
      ),
      Expanded(
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: RepaintBoundary(child: child),
        ),
      ),
    ],
  );
}

/// The one head of a main section, above its list on a [StagePage]: logo,
/// title with the orange full stop and up to three [actions] of 44 (use
/// [IconButton]s). The shell's own actions follow from [StageHeaderScope].
///
/// It always takes room from the list, so it stays one line of
/// [compactHeight] on phones: a longer title is set smaller, and only where
/// that would hurt it moves below the buttons. What may scroll away, such as
/// a date, is a [StageSubtitle] at the top of the list.
///
/// Brings the inset for the status bar itself, so it needs no app bar and no
/// [SafeArea] above it. Side margins are the page's.
class StageHeader extends StatelessWidget {
  const StageHeader(this.title, {super.key, this.actions = const []});
  final String title;
  final List<Widget> actions;

  static const double logoSize = 30;

  /// Beside the logo on the rail.
  static const double height = 60;
  static const double compactHeight = 52;
  static const double _actionSize = 44;
  static const double _logoRoom = logoSize + StageSpace.m;

  /// The title is never set smaller than this part of its size.
  static const double _smallest = .7;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scope = StageHeaderScope.maybeOf(context);
    final buttons = [...actions, ...?scope?.actions];
    final logo = scope?.showLogo == false
        ? null
        : scope?.logo ?? const BrandLogo(size: logoSize);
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
    final wanted = _DotTitle.scaleOf(context);
    final line = WholeWords.lineWidth(context, title, StageText.page);
    return Padding(
      padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: logo == null ? height : compactHeight,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            Widget text(double width) => _DotTitle(
              title,
              maxLines: 2,
              scale: (width / line).clamp(wanted * _smallest, wanted),
            );
            final room =
                constraints.maxWidth -
                (logo == null ? 0 : _logoRoom) -
                buttons.length * _actionSize;
            if (buttons.isNotEmpty && room < line * wanted * _smallest) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [?logo, const Spacer(), bar]),
                  text(constraints.maxWidth),
                  const SizedBox(height: StageSpace.xs),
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
                  Expanded(child: text(room)),
                  bar,
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// One quiet line below a [StageHeader], in line with its title. It is the
/// first thing of the list and scrolls away with it.
class StageSubtitle extends StatelessWidget {
  const StageSubtitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.only(
      // In large text the title often starts at the edge, and the line needs
      // the width.
      start:
          StageHeaderScope.maybeOf(context)?.showLogo == false ||
              StageText.isLarge(context)
          ? 0
          : StageHeader._logoRoom,
      bottom: StageSpace.s,
    ),
    child: Text(
      text,
      style: StageText.note.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}
