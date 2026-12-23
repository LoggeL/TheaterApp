import 'package:flutter/material.dart';

import '../../../../shared/widgets.dart';

/// The common frame of the reader's bottom sheets: a title, an optional
/// subtitle and [header], the scrolling [child] and an optional non-scrolling
/// [footer].
class ReaderSheetFrame extends StatelessWidget {
  const ReaderSheetFrame({
    super.key,
    required this.title,
    this.subtitle = '',
    this.subtitleMaxLines,
    this.header,
    required this.child,
    this.footer,
    this.tall = false,
  });
  final String title, subtitle;
  final int? subtitleMaxLines;
  final Widget? header;
  final Widget child;
  final Widget? footer;

  /// Keeps the full height whatever [child] needs, for sheets whose content
  /// changes while they are open.
  final bool tall;

  /// Around the content of [child].
  static const padding = EdgeInsets.fromLTRB(
    StageSpace.l,
    0,
    StageSpace.l,
    StageSpace.xl,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = MediaQuery.sizeOf(context).height;
    final most = height * (height < 500 ? .95 : .82);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: tall ? most : 0,
          maxHeight: most,
        ),
        child: Column(
          mainAxisSize: tall ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                StageSpace.l,
                0,
                StageSpace.l,
                subtitle.isEmpty ? StageSpace.m : StageSpace.xs,
              ),
              child: Semantics(
                header: true,
                // Large already; grows as little as a page's title does.
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.34,
                  child: Text(title, style: StageText.detail),
                ),
              ),
            ),
            if (subtitle.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  StageSpace.l,
                  0,
                  StageSpace.l,
                  StageSpace.l,
                ),
                child: Text(
                  subtitle,
                  maxLines: subtitleMaxLines,
                  overflow: subtitleMaxLines == null
                      ? null
                      : TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (header case final header?)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  StageSpace.l,
                  0,
                  StageSpace.l,
                  StageSpace.m,
                ),
                child: header,
              ),
            Flexible(
              fit: tall ? FlexFit.tight : FlexFit.loose,
              child: SheetTileTheme(child: child),
            ),
            if (footer case final footer?)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  StageSpace.l,
                  StageSpace.m,
                  StageSpace.l,
                  StageSpace.l,
                ),
                child: footer,
              ),
          ],
        ),
      ),
    );
  }
}

/// Lets switches and checkboxes in [child] look like the other rows of a
/// sheet ([SheetRow]).
class SheetTileTheme extends StatelessWidget {
  const SheetTileTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTileTheme.merge(
      titleTextStyle: theme.textTheme.bodyLarge
          ?.merge(StageText.row)
          .copyWith(color: theme.colorScheme.onSurface),
      subtitleTextStyle: theme.textTheme.bodyMedium
          ?.merge(StageText.note)
          .copyWith(color: theme.colorScheme.onSurfaceVariant),
      child: child,
    );
  }
}
