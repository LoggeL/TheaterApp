import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../domain/cue_category.dart';
import '../../domain/script_document.dart';
import 'reader_style.dart';

String _microphoneLabel(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return '';
  if (value.toLowerCase().startsWith('mikro')) return value;
  return 'Mikro $value';
}

/// One cue in the reader list. Hundreds of these scroll by, so a plain cue is
/// two paragraphs and a coloured edge; everything else is only built when the
/// cue has it.
///
/// Long press and secondary click (right click) open the cue actions. With
/// [showActionsButton] (desktop) a "more" button appears on hover or keyboard
/// focus, so the actions can be found without knowing the gestures.
class CueCard extends StatelessWidget {
  const CueCard({
    super.key,
    required this.cue,
    this.speakerLabel,
    required this.own,
    required this.active,
    required this.bookmarked,
    required this.fontScale,
    required this.dark,
    required this.query,
    required this.onTap,
    required this.onBookmark,
    required this.onActions,
    required this.onNote,
    required this.onComments,
    this.changed = false,
    this.hidden = false,
    this.hasNote = false,
    this.commentCount = 0,
    this.showActionsButton = false,
    this.actionsLabel = 'Aktionen zur Textstelle',
    this.actionsIcon = Icons.more_vert,
    this.minHeight = 0,
  });
  final ScriptCue cue;
  final String? speakerLabel;
  final bool own, active, bookmarked, dark, hidden, hasNote, showActionsButton;

  /// New or different in the latest edition: a line at the right margin, as
  /// revised pages of a script have it.
  final bool changed;
  final int commentCount;
  final double fontScale;
  final String query;

  /// What the button on desktops does.
  final String actionsLabel;
  final IconData actionsIcon;

  /// Of what can be tapped, for pages where a tap opens something.
  final double minHeight;
  final VoidCallback onTap, onBookmark, onActions, onNote, onComments;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final direction = cue.kind == 'direction';
    final speaker = speakerLabel ?? cue.role;
    // Who speaks stands above the text; only a role that is not shown there
    // has to be read out with it.
    final unseenSpeaker = speaker.isNotEmpty && (direction || cue.isTechnical)
        ? speaker
        : null;
    final Widget text = hidden
        ? const _HiddenText()
        : Text.rich(
            highlightedText(
              cue.text,
              query,
              TextStyle(
                fontSize: (direction ? 16 : 19) * fontScale,
                height: 1.6,
                color: direction
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.onSurface,
                fontStyle: direction ? FontStyle.italic : FontStyle.normal,
              ),
            ),
            semanticsLabel: unseenSpeaker == null
                ? null
                : '$unseenSpeaker: ${cue.text}',
          );
    final header = _header(context, theme, direction ? '' : speaker);
    final buttons = _buttons(theme);
    final Widget content = header == null
        ? buttons.isEmpty
              ? text
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: text),
                    ...buttons,
                  ],
                )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (buttons.isEmpty) ...[
                header,
                const SizedBox(height: 7),
              ] else
                Row(
                  children: [
                    Expanded(child: header),
                    ...buttons,
                  ],
                ),
              text,
            ],
          );
    final Widget child = changed
        ? Semantics(label: 'In der neuesten Ausgabe geändert', child: content)
        : content;
    final secondary = theme.colorScheme.secondary;
    final bar = own
        ? readerAccent
        : active
        ? secondary
        : null;
    final fill = active ? secondary.withValues(alpha: .08) : null;
    final edge = changed
        ? theme.colorScheme.onSurfaceVariant.withValues(alpha: .6)
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: showActionsButton
          ? _DesktopCue(
              mark: CueMark(bar: bar, fill: fill, edge: edge),
              onTap: onTap,
              onActions: onActions,
              actionsLabel: actionsLabel,
              actionsIcon: actionsIcon,
              child: child,
            )
          : _TouchCue(
              bar: bar,
              fill: fill,
              edge: edge,
              pressedFill: theme.colorScheme.onSurface.withValues(alpha: .06),
              onTap: onTap,
              onActions: onActions,
              child: minHeight == 0
                  ? child
                  : ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: minHeight - _TouchCue.padding.vertical,
                        minWidth: double.infinity,
                      ),
                      child: child,
                    ),
            ),
    );
  }

  /// The line above the text: speaker or category and microphone. Null for a
  /// plain stage direction.
  Widget? _header(BuildContext context, ThemeData theme, String speaker) {
    final technical = cue.isTechnical;
    final category = cueCategoryInfo(cue.kind);
    final label = technical ? category.label.toUpperCase() : speaker;
    final channel = _microphoneLabel(cue.microphone);
    final micType = cue.micCueType.trim().toUpperCase();
    final automatic = micType.isNotEmpty || cue.isAutoMic;
    if (label.isEmpty && channel.isEmpty && !automatic) return null;

    Color tone(String kind) => StageTheme.tintedLabel(
      cueCategoryInfo(kind).color,
      theme.brightness,
    ).foreground;
    final style = TextStyle(
      fontSize: 12 * fontScale,
      fontWeight: FontWeight.w800,
      letterSpacing: 1,
      color: own
          ? readerAccentText(context)
          : technical
          ? tone(cue.kind)
          : theme.colorScheme.onSurfaceVariant,
    );
    final line = channel.isEmpty
        ? Text(label, style: style)
        : Text.rich(
            TextSpan(
              text: label,
              children: [
                TextSpan(
                  text: label.isEmpty ? channel : '   $channel',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    letterSpacing: .2,
                    color: tone('microphone'),
                  ),
                ),
              ],
            ),
            style: style,
          );
    if (!automatic) return line;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        line,
        if (micType.isNotEmpty) _MicCuePill(micType: micType),
        if (cue.isAutoMic) Text('AUTO', style: theme.textTheme.labelSmall),
      ],
    );
  }

  /// What the member or the ensemble left on this cue.
  List<Widget> _buttons(ThemeData theme) => [
    if (commentCount > 0)
      TextButton.icon(
        onPressed: onComments,
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          foregroundColor: theme.colorScheme.onSurfaceVariant,
        ),
        icon: const Icon(Icons.chat_bubble_outline, size: 16),
        label: Text(
          '$commentCount',
          semanticsLabel: commentCount == 1
              ? '1 Kommentar'
              : '$commentCount Kommentare',
        ),
      ),
    if (bookmarked)
      IconButton(
        tooltip: 'Lesezeichen entfernen',
        onPressed: onBookmark,
        icon: const Icon(Icons.bookmark, size: 17),
        color: readerAccent,
      ),
    if (hasNote)
      IconButton(
        tooltip: 'Notiz zur Textstelle',
        onPressed: onNote,
        icon: const Icon(Icons.edit_note, size: 19),
      ),
  ];
}

/// In place of an own line while learning.
class _HiddenText extends StatelessWidget {
  const _HiddenText();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      label: 'Eigener Text verdeckt. Zum Aufdecken antippen.',
      button: true,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Row(
            children: [
              Icon(Icons.visibility_outlined, size: 18, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Text aufdecken', style: TextStyle(color: color)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A coloured edge on the left and a fill behind a row of the script, both
/// drawn as plain rectangles.
class CueMark extends Decoration {
  const CueMark({this.bar, this.fill, this.edge});
  final Color? bar, fill;

  /// The line at the right margin of a changed cue.
  final Color? edge;

  /// Width of the edge; the text keeps its place without one.
  static const double width = 3;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _CueMarkPainter(this);

  @override
  bool hitTest(Size size, Offset position, {TextDirection? textDirection}) =>
      true;

  @override
  bool operator ==(Object other) =>
      other is CueMark &&
      other.bar == bar &&
      other.fill == fill &&
      other.edge == edge;

  @override
  int get hashCode => Object.hash(bar, fill, edge);
}

class _CueMarkPainter extends BoxPainter {
  _CueMarkPainter(this.mark);
  final CueMark mark;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size!;
    if (mark.fill case final fill?) {
      canvas.drawRect(offset & size, Paint()..color = fill);
    }
    if (mark.bar case final bar?) {
      canvas.drawRect(
        offset & Size(CueMark.width, size.height),
        Paint()..color = bar,
      );
    }
    if (mark.edge case final edge?) {
      canvas.drawRect(
        offset + Offset(size.width - 2, 0) & Size(2, size.height),
        Paint()..color = edge,
      );
    }
  }
}

/// A cue on phones and tablets: one gesture detector and a short tint while
/// pressed instead of a material with ink per cue.
class _TouchCue extends StatefulWidget {
  const _TouchCue({
    required this.bar,
    required this.fill,
    required this.edge,
    required this.pressedFill,
    required this.onTap,
    required this.onActions,
    required this.child,
  });
  final Color? bar, fill, edge;
  final Color pressedFill;
  final VoidCallback onTap, onActions;
  final Widget child;

  static const padding = EdgeInsets.fromLTRB(16 + CueMark.width, 7, 12, 9);

  @override
  State<_TouchCue> createState() => _TouchCueState();
}

class _TouchCueState extends State<_TouchCue> {
  bool _pressed = false;
  Timer? _release;

  @override
  void dispose() {
    _release?.cancel();
    super.dispose();
  }

  void _press(TapDownDetails _) {
    _release?.cancel();
    setState(() => _pressed = true);
  }

  /// A quick tap is over before its first frame, so the tint stays a moment.
  void _tap() {
    _release = Timer(const Duration(milliseconds: 120), _cancel);
    Feedback.forTap(context);
    widget.onTap();
  }

  void _cancel() {
    if (mounted && _pressed) setState(() => _pressed = false);
  }

  void _longPress() {
    _cancel();
    Feedback.forLongPress(context);
    widget.onActions();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapDown: _press,
    onTap: _tap,
    onTapCancel: _cancel,
    onLongPress: _longPress,
    onSecondaryTap: widget.onActions,
    child: DecoratedBox(
      decoration: CueMark(
        bar: widget.bar,
        fill: _pressed ? widget.pressedFill : widget.fill,
        edge: widget.edge,
      ),
      child: Padding(padding: _TouchCue.padding, child: widget.child),
    ),
  );
}

/// A cue on desktops: reachable by keyboard, with a button for its actions
/// while the pointer or the focus is on it.
class _DesktopCue extends StatefulWidget {
  const _DesktopCue({
    required this.mark,
    required this.onTap,
    required this.onActions,
    required this.actionsLabel,
    required this.actionsIcon,
    required this.child,
  });
  final CueMark mark;
  final VoidCallback onTap, onActions;
  final String actionsLabel;
  final IconData actionsIcon;
  final Widget child;

  @override
  State<_DesktopCue> createState() => _DesktopCueState();
}

class _DesktopCueState extends State<_DesktopCue> {
  bool _hovering = false, _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (focused) => setState(() => _focused = focused),
    child: MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          onLongPress: widget.onActions,
          onSecondaryTap: widget.onActions,
          child: DecoratedBox(
            decoration: widget.mark,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16 + CueMark.width, 7, 4, 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: widget.child),
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: _hovering || _focused
                        ? IconButton(
                            tooltip: widget.actionsLabel,
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.onActions,
                            icon: Icon(widget.actionsIcon, size: 20),
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// [text] with every match of [query] highlighted.
TextSpan highlightedText(String text, String query, TextStyle style) {
  if (query.isEmpty) return TextSpan(text: text, style: style);
  final lower = text.toLowerCase();
  final needle = query.toLowerCase();
  final spans = <TextSpan>[];
  var cursor = 0;
  while (cursor < text.length) {
    final index = lower.indexOf(needle, cursor);
    if (index == -1) {
      spans.add(TextSpan(text: text.substring(cursor)));
      break;
    }
    if (index > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, index)));
    }
    spans.add(
      TextSpan(
        text: text.substring(index, index + needle.length),
        style: const TextStyle(
          backgroundColor: Color(0xFFFFD289),
          color: Color(0xFF342111),
        ),
      ),
    );
    cursor = index + needle.length;
  }
  return TextSpan(style: style, children: spans);
}

/// High-contrast EIN/AUS indicator for automatic microphone cues.
class _MicCuePill extends StatelessWidget {
  const _MicCuePill({required this.micType});
  final String micType;

  @override
  Widget build(BuildContext context) {
    final isOn = micType == 'EIN';
    final isOff = micType == 'AUS';
    final accent = isOn
        ? StageTheme.green
        : isOff
        ? const Color(0xFFAA4040)
        : cueCategoryInfo('microphone').color;
    final (:fill, :foreground) = StageTheme.tintedLabel(
      accent,
      Theme.of(context).brightness,
    );
    final semantics = isOn
        ? 'Mikrofon einschalten'
        : isOff
        ? 'Mikrofon ausschalten'
        : 'Mikrofon $micType';
    return Semantics(
      label: semantics,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(50),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isOn
                    ? Icons.mic_rounded
                    : isOff
                    ? Icons.mic_off_rounded
                    : Icons.mic_none_rounded,
                size: 13,
                color: foreground,
              ),
              const SizedBox(width: 4),
              Text(
                micType,
                style: TextStyle(
                  color: foreground,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
