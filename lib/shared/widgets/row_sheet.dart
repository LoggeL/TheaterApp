import 'package:flutter/material.dart';

import '../../app/theme/stage_theme.dart';
import '../../app/theme/stage_tokens.dart';
import 'whole_words.dart';

/// Which corners of a sheet a row touches, so that its ink and selection
/// follow them. The sheet itself is painted as one shape: nothing is clipped.
class _SheetEdges extends InheritedWidget {
  const _SheetEdges({
    required this.first,
    required this.last,
    required super.child,
  });
  final bool first, last;

  static BorderRadius radiusOf(BuildContext context) {
    final edges = context.dependOnInheritedWidgetOfExactType<_SheetEdges>();
    const corner = Radius.circular(StageRadius.sheet);
    return BorderRadius.vertical(
      top: edges?.first ?? false ? corner : Radius.zero,
      bottom: edges?.last ?? false ? corner : Radius.zero,
    );
  }

  @override
  bool updateShouldNotify(_SheetEdges oldWidget) =>
      first != oldWidget.first || last != oldWidget.last;
}

class _Hairline extends StatelessWidget {
  const _Hairline({required this.indent});
  final double indent;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.only(start: indent),
    child: SizedBox(
      height: 1,
      child: ColoredBox(
        color: Theme.of(
          context,
        ).colorScheme.outlineVariant.withValues(alpha: .6),
      ),
    ),
  );
}

Color _sheetColor(BuildContext context) =>
    Theme.of(context).cardTheme.color ?? Theme.of(context).colorScheme.surface;

double _indent(BuildContext context, bool leading) =>
    SheetRow.textEdge(leading: leading && !rowsWithoutIcons(context));

/// Rows on one shared sheet with hairlines from the text edge on: the look of
/// every list. Builds all [children]; for lists that can grow use
/// [SliverRowSheet]. Rows are [SheetRow]s or anything else that brings its
/// own padding.
class RowSheet extends StatelessWidget {
  const RowSheet({
    super.key,
    required this.children,
    this.leading = true,
    this.color,
  });
  final List<Widget> children;

  /// Whether the rows start with an icon, date or picture; the hairlines
  /// begin beside it.
  final bool leading;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final indent = _indent(context, leading);
    return Material(
      color: color ?? _sheetColor(context),
      borderRadius: StageRadius.sheetAll,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) _Hairline(indent: indent),
            _SheetEdges(
              first: i == 0,
              last: i == children.length - 1,
              child: child,
            ),
          ],
        ],
      ),
    );
  }
}

/// The lazily built [RowSheet] for a [CustomScrollView]: only visible rows
/// exist, the sheet behind them is a single rounded rectangle.
class SliverRowSheet extends StatelessWidget {
  const SliverRowSheet.builder({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.indexOfKey,
    this.padding = EdgeInsets.zero,
    this.leading = true,
  });
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  /// Finds a row again by its key after the order changed, so that it keeps
  /// its state.
  final int? Function(Key key)? indexOfKey;
  final EdgeInsetsGeometry padding;

  /// See [RowSheet.leading].
  final bool leading;

  @override
  Widget build(BuildContext context) {
    if (itemCount == 0) return const SliverToBoxAdapter();
    final indent = _indent(context, leading);
    return SliverPadding(
      padding: padding,
      sliver: DecoratedSliver(
        decoration: BoxDecoration(
          color: _sheetColor(context),
          borderRadius: StageRadius.sheetAll,
        ),
        sliver: SliverList.builder(
          itemCount: itemCount,
          findChildIndexCallback: indexOfKey == null
              ? null
              : (key) => key is _SlotKey ? indexOfKey!(key.value) : null,
          itemBuilder: (context, i) {
            final row = itemBuilder(context, i);
            return Material(
              key: row.key == null ? null : _SlotKey(row.key!),
              type: MaterialType.transparency,
              // The same shape for every row, so that one that moves to or
              // from the top keeps its state.
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (i > 0) _Hairline(indent: indent),
                  _SheetEdges(
                    first: i == 0,
                    last: i == itemCount - 1,
                    child: row,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SlotKey extends ValueKey<Key> {
  const _SlotKey(super.value);
}

/// One row of a [RowSheet]: something 44 wide on the left, a title, an
/// optional second line and something on the right.
///
/// Give either [icon] (a tinted block) or [leading]; without both the text
/// starts at the edge (then pass `leading: false` to the sheet).
///
/// Large text on a phone needs the width: the row then leaves out its [icon]
/// and chevron, and words too long for the rest are not enlarged as far.
class SheetRow extends StatelessWidget {
  const SheetRow({
    super.key,
    this.icon,
    this.iconColor,
    this.leading,
    required this.title,
    this.titleStyle,
    this.titleMaxLines = 2,
    this.strong = false,
    this.subtitle,
    this.subtitleColor,
    this.subtitleWidget,
    this.trailing,
    this.stackTrailing = false,
    this.below,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.expanded,
    this.checked,
  });

  /// Decorates the row; what it means has to be in the text as well.
  final IconData? icon;

  /// Colour of [icon]; the accent when not set.
  final Color? iconColor;
  final Widget? leading;
  final String title;

  /// Merged into the role given by [strong].
  final TextStyle? titleStyle;
  final int? titleMaxLines;

  /// Bold for events and rows that ask for something.
  final bool strong;
  final String? subtitle;
  final Color? subtitleColor;

  /// Shown in place of [subtitle], e.g. a line with an icon. [subtitle] then
  /// only names its text, so that the words stay whole.
  final Widget? subtitleWidget;

  /// The right side; a chevron when the row opens something and this is not
  /// set. Pass a [SizedBox.shrink] for none.
  final Widget? trailing;

  /// Moves [trailing] below the text at large text sizes. For labels and
  /// buttons; icons stay where they are.
  final bool stackTrailing;

  /// Further content across the whole row, below the text.
  final Widget? below;
  final VoidCallback? onTap, onLongPress;
  final bool selected;

  /// Announced state of a row that opens something below it.
  final bool? expanded;

  /// Announced state of a row that ticks something.
  final bool? checked;

  static const double leadingSize = 44;
  static const double _side = StageSpace.m;
  static const double _maxLabelWidth = 140;

  /// Distance of the text from the edge of the sheet.
  static double textEdge({bool leading = true}) =>
      leading ? _side + leadingSize + StageSpace.m : _side + StageSpace.xs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bare = rowsWithoutIcons(context);
    final end =
        trailing ??
        (onTap == null || bare
            ? null
            : Icon(
                Icons.chevron_right,
                size: 22,
                color: scheme.onSurfaceVariant,
              ));
    final large = StageText.isLarge(context);
    final stacked = stackTrailing && end != null && large;
    final clip = titleMaxLines != null && !large;
    final start =
        leading ??
        (icon == null || bare ? null : IconBlock(icon!, color: iconColor));
    final style = (strong ? StageText.rowStrong : StageText.row)
        .copyWith(color: scheme.onSurface)
        .merge(titleStyle);
    final second =
        subtitleWidget ??
        (subtitle == null
            ? null
            : Text(
                subtitle!,
                style: StageText.note.copyWith(
                  color: subtitleColor ?? scheme.onSurfaceVariant,
                  fontWeight: subtitleColor == null ? null : FontWeight.w700,
                ),
              ));
    Widget content = Row(
      children: [
        if (start == null)
          const SizedBox(width: StageSpace.xs)
        else ...[
          SizedBox(
            width: leadingSize,
            child: Center(heightFactor: 1, child: start),
          ),
          const SizedBox(width: StageSpace.m),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              WholeWords(
                texts: [
                  (title, style),
                  if (subtitle != null) (subtitle!, StageText.note),
                ],
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: clip ? titleMaxLines : null,
                      overflow: clip ? TextOverflow.ellipsis : null,
                      style: style,
                    ),
                    if (second != null) ...[const SizedBox(height: 2), second],
                  ],
                ),
              ),
              if (stacked)
                Padding(
                  padding: const EdgeInsets.only(top: StageSpace.s),
                  child: end,
                ),
            ],
          ),
        ),
        if (end != null && !stacked) ...[
          const SizedBox(width: StageSpace.s),
          // A long label wraps rather than taking the title's room.
          if (stackTrailing)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxLabelWidth),
              child: end,
            )
          else
            end,
        ],
      ],
    );
    if (below != null) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          content,
          const SizedBox(height: StageSpace.m),
          below!,
        ],
      );
    }
    content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: _side, vertical: 10),
        child: content,
      ),
    );
    if (onTap == null && onLongPress == null && !selected) return content;
    final radius = _SheetEdges.radiusOf(context);
    Widget row = Semantics(
      container: true,
      button: onTap != null && checked == null,
      selected: selected ? true : null,
      expanded: expanded,
      checked: checked,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        onLongPress: onLongPress,
        child: content,
      ),
    );
    if (selected) {
      row = Material(
        color: StageTheme.selectedTint(theme.brightness),
        borderRadius: radius,
        child: row,
      );
    }
    return row;
  }
}

/// An icon on a tinted block, the usual start of a row.
class IconBlock extends StatelessWidget {
  const IconBlock(
    this.icon, {
    super.key,
    this.color,
    this.size = SheetRow.leadingSize,
  });
  final IconData icon;

  /// The accent when not set.
  final Color? color;
  final double size;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (:fill, :foreground) = StageTheme.tintedLabel(
      color ?? theme.colorScheme.primary,
      theme.brightness,
      alpha: .1,
      minimum: 3,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: StageRadius.controlAll,
      ),
      child: SizedBox.square(
        dimension: size,
        child: Icon(icon, size: size / 2, color: foreground),
      ),
    );
  }
}
