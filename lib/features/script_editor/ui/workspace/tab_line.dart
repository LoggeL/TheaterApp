import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../actions/line_actions.dart';

/// One of the tabs of a [TabLine].
class LineTab<T> {
  const LineTab(this.value, this.label, {this.icon, this.keys, this.badge});
  final T value;
  final String label;

  /// Stands before the label where all tabs are listed.
  final IconData? icon;

  /// The keys that do the same, as text.
  final String? keys;

  /// How much there is of something, and its colour.
  final (String, Color)? badge;
}

/// Tabs on one line. They move closer together before the last of them runs
/// out of the line; then they scroll, the chosen one is in view, and a button
/// at the end lists them all.
class TabLine<T> extends StatefulWidget {
  const TabLine({
    super.key,
    required this.tabs,
    required this.chosen,
    required this.onChosen,
    required this.all,
    this.height = 44,
    this.spread = _most,
  });
  final List<LineTab<T>> tabs;
  final T chosen;
  final ValueChanged<T> onChosen;

  /// What the button at the end is called: „Alle Ansichten“.
  final String all;
  final double height;

  /// The room on either side of a label where there is enough.
  final double spread;

  static const _least = 5.0, _most = 10.0, _gap = 4.0;

  /// The width the tabs need, with [spread] beside each label.
  static double widthOf<T>(
    BuildContext context,
    List<LineTab<T>> tabs, {
    double spread = _least,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    final font = DefaultTextStyle.of(context).style.fontFamily;
    var width = 0.0;
    for (final tab in tabs) {
      var label = 0.0;
      for (final (text, style) in [
        (tab.label, StageText.chip),
        if (tab.badge case (final text, _)?) (text, StageText.small),
      ]) {
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: style.copyWith(fontFamily: font),
          ),
          textDirection: Directionality.of(context),
          textScaler: scaler,
        )..layout();
        label += painter.width.ceilToDouble() + (label > 0 ? _gap : 0);
        painter.dispose();
      }
      width += math.max(44, label + 2 * spread);
    }
    return width;
  }

  @override
  State<TabLine<T>> createState() => _TabLineState<T>();
}

class _TabLineState<T> extends State<TabLine<T>> {
  final _scroll = ScrollController();
  final _shown = GlobalKey();
  final _menu = MenuController();

  @override
  void initState() {
    super.initState();
    _showSoon();
  }

  @override
  void didUpdateWidget(TabLine<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chosen != widget.chosen) _showSoon();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Brings the chosen tab into view, with a piece of the next one.
  void _showSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final tab = _shown.currentContext?.findRenderObject();
    if (!mounted || tab == null || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.maxScrollExtent <= 0) return;
    position.ensureVisible(
      tab,
      alignment: .5,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
    );
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final count = widget.tabs.length;
      final least = TabLine.widthOf(context, widget.tabs);
      final fits = least <= box.maxWidth;
      final spread = !fits
          ? TabLine._most
          : math.min(
              widget.spread,
              TabLine._least + (box.maxWidth - least) / count / 2,
            );
      final row = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final tab in widget.tabs)
            _Tab(
              key: tab.value == widget.chosen ? _shown : null,
              tab: tab,
              chosen: tab.value == widget.chosen,
              height: widget.height,
              spread: spread,
              onTap: () => widget.onChosen(tab.value),
            ),
        ],
      );
      if (fits) return row;
      return Row(
        children: [
          Expanded(
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              // Says that there is more.
              shaderCallback: (bounds) => LinearGradient(
                colors: const [Colors.black, Colors.black, Colors.transparent],
                stops: [0, 1 - math.min(.5, 24 / bounds.width), 1],
              ).createShader(bounds),
              child: SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(right: 24),
                child: row,
              ),
            ),
          ),
          _all(context),
        ],
      );
    },
  );

  Widget _all(BuildContext context) => MenuAnchor(
    controller: _menu,
    style: menuStyle(context),
    menuChildren: menuButtons(context, [
      for (final tab in widget.tabs)
        DeskAction(
          tab.icon ?? Icons.chevron_right_rounded,
          tab.label,
          () => widget.onChosen(tab.value),
          keys: tab.keys,
          checked: tab.value == widget.chosen,
        ),
    ]),
    child: IconButton(
      tooltip: widget.all,
      onPressed: () => _menu.isOpen ? _menu.close() : _menu.open(),
      icon: const Icon(Icons.expand_more_rounded),
    ),
  );
}

class _Tab extends StatelessWidget {
  const _Tab({
    super.key,
    required this.tab,
    required this.chosen,
    required this.height,
    required this.spread,
    required this.onTap,
  });
  final LineTab<Object?> tab;
  final bool chosen;
  final double height, spread;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final face = Semantics(
      container: true,
      button: true,
      selected: chosen,
      child: InkWell(
        onTap: onTap,
        borderRadius: StageRadius.controlAll,
        child: Container(
          constraints: BoxConstraints(minHeight: height, minWidth: 44),
          padding: EdgeInsets.symmetric(horizontal: spread),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                width: 2,
                color: chosen ? scheme.primary : Colors.transparent,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                tab.label,
                maxLines: 1,
                softWrap: false,
                style: StageText.chip.copyWith(
                  color: chosen ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
              if (tab.badge case (final text, final color)?) ...[
                const SizedBox(width: TabLine._gap),
                Text(text, style: StageText.small.copyWith(color: color)),
              ],
            ],
          ),
        ),
      ),
    );
    return tab.keys == null
        ? face
        : Tooltip(
            message: tab.keys,
            excludeFromSemantics: true,
            waitDuration: const Duration(milliseconds: 500),
            child: face,
          );
  }
}
