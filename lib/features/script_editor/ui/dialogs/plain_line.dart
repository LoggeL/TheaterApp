import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../domain/script_source.dart';
import '../line_look.dart';

/// Colours for what is new and what is gone. Neither is told by colour alone:
/// what is gone is struck through as well.
({Color fill, Color foreground}) addedTone(Brightness brightness) =>
    StageTheme.tintedLabel(StageTheme.green, brightness);
({Color fill, Color foreground}) removedTone(Brightness brightness) =>
    StageTheme.tintedLabel(StageTheme.redTone.of(brightness), brightness);

/// A line of a script outside the manuscript: in a preview, an old edition or
/// a list of changes.
class PlainLine extends StatelessWidget {
  const PlainLine({
    super.key,
    required this.kind,
    required this.speakers,
    required this.text,
    this.spans,
    this.struck = false,
    this.maxLines,
  });
  final BlockKind kind;
  final String speakers, text;

  /// In place of [text], with parts of it marked.
  final List<TextSpan>? spans;
  final bool struck;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final cue = kind.isCue;
    final quiet = scheme.onSurfaceVariant;
    final style = TextStyle(
      fontSize: 15,
      height: 1.45,
      letterSpacing: 0,
      fontStyle: kind == BlockKind.direction ? FontStyle.italic : null,
      color: kind == BlockKind.direction ? quiet : scheme.onSurface,
      decoration: struck ? TextDecoration.lineThrough : null,
    );
    final body = Text.rich(
      TextSpan(
        children: [
          if (cue)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: Icon(
                  kind.icon,
                  size: 16,
                  color: StageTheme.tintedLabel(
                    kind.color,
                    theme.brightness,
                    minimum: 3,
                  ).foreground,
                ),
              ),
            ),
          if (cue)
            TextSpan(
              text: '${kind.label}: ',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          if (kind == BlockKind.dialogue)
            TextSpan(
              text: speakers.isEmpty ? 'Rolle fehlt: ' : '$speakers: ',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: .3,
                color: speakers.isEmpty
                    ? StageTheme.amberTone.of(theme.brightness)
                    : null,
              ),
            ),
          if (spans != null)
            ...spans!
          else if (text.isEmpty)
            TextSpan(
              text: 'Leere Zeile',
              style: TextStyle(color: quiet),
            )
          else
            TextSpan(text: text),
        ],
      ),
      style: style,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
    return struck ? Semantics(label: 'Gestrichen', child: body) : body;
  }
}
