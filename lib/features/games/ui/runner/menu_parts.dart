import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../domain/amounts.dart';

/// The small parts the Bühnenlauf menu and the result of a run are made of.
/// They paint a few plain shapes again and again: no clip, no shadow, no
/// gradient, and a tap lights up its row without a ripple. Every new kind of
/// shape makes WebKit translate a shader, and the page stands still for it.

/// A part of a page that is built again only when one of its [inputs] is
/// another one: the page may rebuild with every reply of the server, the
/// cards the reply does not concern stay as they are.
class MenuPart extends StatefulWidget {
  const MenuPart({super.key, required this.inputs, required this.builder});

  /// Everything [builder] shows, compared with `==`.
  final List<Object?> inputs;
  final WidgetBuilder builder;

  @override
  State<MenuPart> createState() => _MenuPartState();
}

class _MenuPartState extends State<MenuPart> {
  Widget? _built;

  @override
  void didUpdateWidget(MenuPart old) {
    super.didUpdateWidget(old);
    if (!listEquals(old.inputs, widget.inputs)) _built = null;
  }

  /// The theme or the text size changed.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _built = null;
  }

  @override
  void reassemble() {
    super.reassemble();
    _built = null;
  }

  @override
  Widget build(BuildContext context) => _built ??= widget.builder(context);
}

/// A line that changes with the clock, e.g. "noch 4 Std.": looked at once a
/// minute, drawn again only when it reads differently, and not at all while
/// another page covers it.
class RunnerClockText extends StatefulWidget {
  const RunnerClockText(
    this.text, {
    super.key,
    required this.now,
    this.style,
    this.textAlign,
  });
  final String Function(DateTime now) text;
  final DateTime Function() now;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  State<RunnerClockText> createState() => _RunnerClockTextState();
}

class _RunnerClockTextState extends State<RunnerClockText> {
  Timer? _clock;
  ValueListenable<TickerModeData>? _ticking;
  String _shown = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ticking = TickerMode.getValuesNotifier(context);
    if (!identical(ticking, _ticking)) {
      _ticking?.removeListener(_sync);
      _ticking = ticking..addListener(_sync);
    }
    _sync();
  }

  void _sync() {
    if (!(_ticking?.value.enabled ?? true)) {
      _clock?.cancel();
      _clock = null;
      return;
    }
    _clock ??= Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && widget.text(widget.now()) != _shown) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _ticking?.removeListener(_sync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    _shown = widget.text(widget.now()),
    style: widget.style,
    textAlign: widget.textAlign,
  );
}

/// How far something is, as a bar: two plain shapes instead of the clipped
/// and animated ones of a [LinearProgressIndicator].
class RunnerBar extends StatelessWidget {
  const RunnerBar(
    this.value, {
    super.key,
    this.height = 6,
    this.color = StageTheme.orange,
    this.track,
  });
  final double value;
  final double height;
  final Color color;
  final Color? track;

  @override
  Widget build(BuildContext context) => Semantics(
    value: percentText((value.clamp(0, 1) * 100).round()),
    child: CustomPaint(
      size: Size(double.infinity, height),
      painter: _BarPainter(
        value.clamp(0, 1).toDouble(),
        color,
        track ?? color.withValues(alpha: .18),
      ),
    ),
  );
}

class _BarPainter extends CustomPainter {
  const _BarPainter(this.value, this.color, this.track);
  final double value;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final corner = Radius.circular(size.height / 2);
    final paint = Paint()..color = track;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, corner),
      paint,
    );
    if (value <= 0) return;
    // Never shorter than round.
    final width = max(size.height, size.width * value);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, width, size.height), corner),
      paint..color = color,
    );
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.value != value || old.color != color || old.track != track;
}

/// How far a mission is, as a ring; a check mark once it is done.
class RunnerRing extends StatelessWidget {
  const RunnerRing(this.value, {super.key, this.done = false});
  final double value;
  final bool done;
  static const size = 22.0;

  @override
  Widget build(BuildContext context) => done
      ? Icon(
          Icons.check_circle,
          size: size + 2,
          color: StageTheme.accentText(
            StageTheme.green,
            Theme.of(context).brightness,
          ),
        )
      : CustomPaint(
          size: const Size.square(size),
          painter: _RingPainter(value.clamp(0, 1).toDouble()),
        );
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.value);
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    const width = 3.0;
    final circle = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: size.shortestSide / 2 - width / 2,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = StageTheme.orange.withValues(alpha: .22);
    canvas.drawArc(circle, 0, 2 * pi, false, paint);
    if (value > 0) {
      canvas.drawArc(
        circle,
        -pi / 2,
        2 * pi * value,
        false,
        paint..color = StageTheme.orange,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value;
}

/// A card of the menu: an icon and a title, something short on the right
/// ([value]) and its rows below. With [onTap] the head leads somewhere.
class MenuBlock extends StatelessWidget {
  const MenuBlock({
    super.key,
    required this.icon,
    required this.title,
    this.note,
    this.value,
    this.headKey,
    this.onTap,
    this.children = const [],
  });
  final IconData icon;
  final String title;

  /// A quiet line below the title.
  final Widget? note;

  /// Right of the title, or below it where the room is missing.
  final Widget? value;
  final Key? headKey;
  final VoidCallback? onTap;
  final List<Widget> children;

  /// Where the text of a block starts, below its icon.
  static const textEdge = StageSpace.l + _iconWidth + StageSpace.m;
  static const _iconWidth = 24.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget? quiet(Widget? child) => child == null
        ? null
        : DefaultTextStyle.merge(
            style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
            child: child,
          );
    Widget head = Padding(
      padding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(
          children: [
            SizedBox(
              width: _iconWidth,
              child: Icon(
                icon,
                size: 22,
                color: StageTheme.accentText(
                  StageTheme.orange,
                  theme.brightness,
                ),
              ),
            ),
            const SizedBox(width: StageSpace.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Without room beside the title the value goes below it.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: StageSpace.s,
                    children: [
                      // The web cannot show a heading that is a button too.
                      Semantics(
                        header: onTap == null,
                        child: FitWord(
                          title,
                          style: StageText.section.copyWith(
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      ?quiet(value),
                    ],
                  ),
                  ?quiet(note),
                ],
              ),
            ),
            if (onTap != null) const _Chevron(),
          ],
        ),
      ),
    );
    if (onTap != null) {
      head = Semantics(
        container: true,
        button: true,
        child: InkWell(
          key: headKey,
          splashFactory: NoSplash.splashFactory,
          borderRadius: StageRadius.sheetAll,
          onTap: onTap,
          child: head,
        ),
      );
    }
    return Material(
      color: theme.cardTheme.color ?? scheme.surface,
      borderRadius: StageRadius.sheetAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: StageSpace.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [head, ...children],
        ),
      ),
    );
  }
}

/// While shown, going back (the arrow, the system's key or gesture) calls
/// [onBack] instead of leaving the page. An entry in the page's own history:
/// unlike a [PopScope] it does not wake the page's other ones, which ask
/// before a run is abandoned.
class BackStep extends StatefulWidget {
  const BackStep({super.key, required this.onBack, required this.child});
  final VoidCallback onBack;
  final Widget child;

  @override
  State<BackStep> createState() => _BackStepState();
}

class _BackStepState extends State<BackStep> {
  LocalHistoryEntry? _entry;

  @override
  void initState() {
    super.initState();
    // The page's history may not change while it is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final entry = _entry = LocalHistoryEntry(
        onRemove: () {
          // Gone with this widget: nobody went back.
          if (_entry == null) return;
          _entry = null;
          widget.onBack();
        },
      );
      ModalRoute.of(context)?.addLocalHistoryEntry(entry);
    });
  }

  @override
  void dispose() {
    final entry = _entry;
    _entry = null;
    entry?.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A short text that gets smaller rather than break in the middle of a word:
/// large text on a small phone. Texts of several words may still wrap, unless
/// [line] keeps them on one.
class FitWord extends StatelessWidget {
  const FitWord(
    this.text, {
    super.key,
    required this.style,
    this.textAlign,
    this.line = false,
  });
  final String text;
  final TextStyle style;
  final TextAlign? textAlign;
  final bool line;

  @override
  Widget build(BuildContext context) {
    final label = Text(text, style: style, textAlign: textAlign);
    if (!StageText.isLarge(context)) return label;
    if (line || !text.contains(' ')) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: label,
      );
    }
    // Several words may wrap, but only between them.
    return LayoutBuilder(
      builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        final full = DefaultTextStyle.of(context).style.merge(style);
        var widest = 0.0;
        for (final word in text.split(' ')) {
          final painter = TextPainter(
            text: TextSpan(text: word, style: full),
            textDirection: Directionality.of(context),
            textScaler: scaler,
          )..layout();
          widest = max(widest, painter.width);
          painter.dispose();
        }
        if (widest <= constraints.maxWidth) return label;
        final size = full.fontSize ?? 14;
        return Text(
          text,
          style: style,
          textAlign: textAlign,
          textScaler: TextScaler.linear(
            scaler.scale(size) / size * constraints.maxWidth / widest * .98,
          ),
        );
      },
    );
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron();
  @override
  Widget build(BuildContext context) => Icon(
    Icons.chevron_right,
    size: 20,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
  );
}

/// One line of a [MenuBlock]: something small on the left, a text and a word
/// or number on the right.
class MenuRow extends StatelessWidget {
  const MenuRow({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    this.titleKey,
    this.note,
    this.value,
    this.accent = false,
    this.valueColor,
    this.strong = false,
    this.expanded,
    this.leads = true,
    this.onTap,
    this.below,
  });
  final IconData? icon;

  /// In place of [icon].
  final Widget? leading;
  final String title;
  final Key? titleKey;

  /// A quiet second line.
  final String? note;

  /// The word on the right; in the accent colour with [accent], since then it
  /// names what a tap does.
  final String? value;
  final bool accent;
  final Color? valueColor;
  final bool strong;

  /// Whether a tap opens ([below]) or closes something; null when it leads
  /// elsewhere.
  final bool? expanded;

  /// Whether a tap leads to another page, which a chevron shows.
  final bool leads;
  final VoidCallback? onTap;

  /// More, below the text and inside the tapped area.
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final large = StageText.isLarge(context);
    final right = value == null
        ? null
        : Text(
            value!,
            style: StageText.chip.copyWith(
              fontSize: 14,
              color:
                  valueColor ??
                  (accent ? scheme.primary : scheme.onSurfaceVariant),
            ),
          );
    Widget row = Padding(
      padding: const EdgeInsets.fromLTRB(StageSpace.l, 6, StageSpace.l, 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 32),
        child: Row(
          children: [
            SizedBox(
              width: MenuBlock._iconWidth,
              child: Center(
                heightFactor: 1,
                child:
                    leading ??
                    Icon(
                      icon,
                      size: 20,
                      color: strong ? scheme.primary : scheme.onSurfaceVariant,
                    ),
              ),
            ),
            const SizedBox(width: StageSpace.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  FitWord(
                    title,
                    key: titleKey,
                    style: (strong ? StageText.rowStrong : StageText.row)
                        .copyWith(fontSize: 15, color: scheme.onSurface),
                  ),
                  if (note != null)
                    FitWord(
                      note!,
                      style: StageText.note.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  if (large) ?right,
                ],
              ),
            ),
            if (!large && right != null) ...[
              const SizedBox(width: StageSpace.s),
              right,
            ],
            if (expanded != null)
              Icon(
                expanded! ? Icons.expand_less : Icons.expand_more,
                size: 20,
                color: scheme.onSurfaceVariant,
              )
            else if (onTap != null && leads)
              const _Chevron(),
          ],
        ),
      ),
    );
    if (below != null) {
      row = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [row, below!],
      );
    }
    if (onTap == null) return row;
    return Semantics(
      container: true,
      button: true,
      expanded: expanded,
      child: InkWell(
        splashFactory: NoSplash.splashFactory,
        borderRadius: StageRadius.sheetAll,
        onTap: onTap,
        child: row,
      ),
    );
  }
}

/// Shows [child] for as long as something may still arrive, and nothing once
/// that took longer than [giveUpAfter] (no connection).
class MenuWait extends StatefulWidget {
  const MenuWait({
    super.key,
    this.giveUpAfter = const Duration(seconds: 12),
    required this.child,
  });
  final Duration giveUpAfter;
  final Widget child;

  @override
  State<MenuWait> createState() => _MenuWaitState();
}

class _MenuWaitState extends State<MenuWait> {
  late final Timer _giveUp;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _giveUp = Timer(widget.giveUpAfter, () => setState(() => _gone = true));
  }

  @override
  void dispose() {
    _giveUp.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _gone ? const SizedBox.shrink() : widget.child;
}

/// Grey lines in the height of the [rows] still on their way. Stands still:
/// waiting costs no frames.
class MenuPlaceholder extends StatelessWidget {
  const MenuPlaceholder({super.key, required this.rows, this.sheet = false});
  final int rows;

  /// Whether it brings the card behind the lines.
  final bool sheet;

  static const rowHeight = 44.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: 'Wird geladen',
      child: CustomPaint(
        size: Size(double.infinity, rowHeight * rows),
        painter: _PlaceholderPainter(
          rows,
          theme.colorScheme.onSurface.withValues(alpha: .08),
          sheet ? theme.cardTheme.color ?? theme.colorScheme.surface : null,
        ),
      ),
    );
  }
}

class _PlaceholderPainter extends CustomPainter {
  const _PlaceholderPainter(this.rows, this.bar, this.sheet);
  final int rows;
  final Color bar;
  final Color? sheet;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    if (sheet case final color?) {
      canvas.drawRRect(
        StageRadius.sheetAll.toRRect(Offset.zero & size),
        paint..color = color,
      );
    }
    paint.color = bar;
    void line(double x, double y, double width, double height) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y - height / 2, width, height),
            Radius.circular(height / 2),
          ),
          paint,
        );
    final room = size.width - MenuBlock.textEdge - StageSpace.l;
    if (room <= 0) return;
    for (var i = 0; i < rows; i++) {
      final y = (i + .5) * MenuPlaceholder.rowHeight;
      line(StageSpace.l + 2, y, 20, 20);
      line(MenuBlock.textEdge, y, room * (i.isEven ? .62 : .48), 12);
    }
  }

  @override
  bool shouldRepaint(_PlaceholderPainter old) =>
      old.rows != rows || old.bar != bar || old.sheet != sheet;
}

/// One button of a [RunnerActionBar].
class RunnerBarAction {
  const RunnerBarAction({
    this.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.count = 0,
    this.countLabel,
    this.autofocus = false,
    this.focusNode,
    this.busy = false,
  });
  final Key? key;
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  /// A number beside the label, e.g. of waiting crates, and what a screen
  /// reader says for it.
  final int count;
  final String? countLabel;
  final bool autofocus;
  final FocusNode? focusNode;

  /// Waits for an answer: a turning circle in place of [icon].
  final bool busy;
}

/// The actions of the game that stay under the thumb: the main one in full
/// colour, one more beside it. On a small screen and at large text sizes the
/// second one keeps only its icon (and its number).
class RunnerActionBar extends StatelessWidget {
  const RunnerActionBar({
    super.key,
    required this.primary,
    this.secondary,
    this.note,
    this.edge = true,
  });
  final RunnerBarAction primary;
  final RunnerBarAction? secondary;

  /// A line above the buttons.
  final Widget? note;

  /// Whether it closes a page at the bottom, with a line above it and the
  /// room of the system's bar below; else it stands among other things.
  final bool edge;

  /// Below this width the second button shows no text.
  static const _roomForBoth = 300.0;

  /// White on this reaches 4.5:1; on the brand orange it is 3.4:1.
  static final ButtonStyle primaryStyle = FilledButton.styleFrom(
    backgroundColor: StageTheme.orangeDeep,
    foregroundColor: Colors.white,
    minimumSize: const Size(48, 56),
    padding: const EdgeInsets.symmetric(horizontal: StageSpace.m),
    splashFactory: NoSplash.splashFactory,
  );

  static final ButtonStyle _secondaryStyle = OutlinedButton.styleFrom(
    minimumSize: const Size(56, 56),
    padding: const EdgeInsets.symmetric(horizontal: StageSpace.m),
    splashFactory: NoSplash.splashFactory,
  );

  // The label brings its own size; the font comes from the button's theme.
  Widget _content(
    RunnerBarAction action,
    TextStyle style, {
    bool iconOnly = false,
  }) => Row(
    mainAxisSize: MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      if (action.busy)
        const SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        )
      else
        Icon(
          action.icon,
          size: 24,
          semanticLabel: iconOnly ? action.label : null,
        ),
      if (!iconOnly) ...[
        const SizedBox(width: StageSpace.s),
        Flexible(
          child: FitWord(
            action.label,
            textAlign: TextAlign.center,
            style: style,
          ),
        ),
      ],
      if (action.count > 0) ...[
        SizedBox(width: iconOnly ? StageSpace.xs : StageSpace.s),
        _Count(action.count, label: action.countLabel),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bar = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (note != null) ...[note!, const SizedBox(height: StageSpace.s)],
        LayoutBuilder(
          builder: (context, constraints) {
            final iconOnly =
                constraints.maxWidth < _roomForBoth ||
                StageText.isLarge(context);
            final second = secondary;
            return Row(
              children: [
                if (second != null) ...[
                  OutlinedButton(
                    key: second.key,
                    style: _secondaryStyle,
                    focusNode: second.focusNode,
                    autofocus: second.autofocus,
                    onPressed: second.onPressed,
                    child: _content(
                      second,
                      StageText.button,
                      iconOnly: iconOnly,
                    ),
                  ),
                  const SizedBox(width: StageSpace.m),
                ],
                Expanded(
                  child: FilledButton(
                    key: primary.key,
                    style: primaryStyle,
                    focusNode: primary.focusNode,
                    autofocus: primary.autofocus,
                    onPressed: primary.onPressed,
                    child: _content(primary, StageText.rowStrong),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
    if (!edge) return bar;
    final safe = MediaQuery.paddingOf(context);
    final side = StageSpace.page(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(
          top: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: .6),
          ),
        ),
      ),
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              max(side, safe.left),
              StageSpace.s,
              max(side, safe.right),
              StageSpace.s + safe.bottom,
            ),
            child: bar,
          ),
        ),
      ),
    );
  }
}

/// A number on a small plate; it takes its own room instead of covering what
/// it belongs to.
class _Count extends StatelessWidget {
  const _Count(this.count, {this.label});
  final int count;
  final String? label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: StageTheme.orangeDeep,
      borderRadius: BorderRadius.all(Radius.circular(10)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(
        '$count',
        semanticsLabel: label,
        style: StageText.small.copyWith(color: Colors.white),
      ),
    ),
  );
}
