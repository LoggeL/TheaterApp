import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../shared/feedback.dart';

/// Opens a web address outside the app and says so when that fails.
Future<void> openWebLink(BuildContext context, Uri uri) async {
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // Reported below like a refused address.
  }
  if (!opened && context.mounted) {
    showProblem(context, 'Der Link konnte nicht geöffnet werden.');
  }
}

/// The web addresses in [text] with their place in it. Punctuation that ends
/// the sentence does not belong to the address.
List<({int start, int end, Uri uri})> webLinksIn(String text) {
  final links = <({int start, int end, Uri uri})>[];
  for (final match in _address.allMatches(text)) {
    var end = match.end;
    while (end > match.start) {
      final last = text[end - 1];
      final closing =
          last == ')' && text.substring(match.start, end).contains('(');
      if (closing || !_sentenceEnd.contains(last)) break;
      end--;
    }
    final address = text.substring(match.start, end);
    final uri = Uri.tryParse(
      address.toLowerCase().startsWith('www.') ? 'https://$address' : address,
    );
    if (uri == null || !uri.host.contains('.')) continue;
    links.add((start: match.start, end: end, uri: uri));
  }
  return links;
}

final _address = RegExp(
  r'''(?:https?://|\bwww\.)[^\s<>"„“”]+''',
  caseSensitive: false,
);
const _sentenceEnd = '.,;:!?)]}\'’‘«»…';

/// Selectable text of a message, poll or form whose web addresses can be
/// tapped. The text is searched once, not on every build.
class LinkedText extends StatefulWidget {
  const LinkedText(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;

  @override
  State<LinkedText> createState() => _LinkedTextState();
}

class _LinkedTextState extends State<LinkedText> {
  var _links = <({int start, int end, TapGestureRecognizer tap})>[];

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void didUpdateWidget(LinkedText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text == widget.text) return;
    _disposeLinks();
    _search();
  }

  @override
  void dispose() {
    _disposeLinks();
    super.dispose();
  }

  void _search() => _links = [
    for (final (:start, :end, :uri) in webLinksIn(widget.text))
      (
        start: start,
        end: end,
        tap: TapGestureRecognizer()..onTap = () => openWebLink(context, uri),
      ),
  ];

  void _disposeLinks() {
    for (final link in _links) {
      link.tap.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    if (_links.isEmpty) return SelectableText(text, style: widget.style);
    final color = Theme.of(context).colorScheme.primary;
    var at = 0;
    final spans = <TextSpan>[];
    for (final (:start, :end, :tap) in _links) {
      if (start > at) spans.add(TextSpan(text: text.substring(at, start)));
      spans.add(
        TextSpan(
          text: text.substring(start, end),
          recognizer: tap,
          mouseCursor: SystemMouseCursors.click,
          style: TextStyle(
            color: color,
            decoration: TextDecoration.underline,
            decorationColor: color,
          ),
        ),
      );
      at = end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return SelectableText.rich(TextSpan(children: spans), style: widget.style);
  }
}
