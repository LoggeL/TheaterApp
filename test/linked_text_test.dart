import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/polls/ui/widgets/linked_text.dart';

void main() {
  List<String> found(String text) => [
    for (final link in webLinksIn(text)) text.substring(link.start, link.end),
  ];

  test('web addresses are found without the punctuation around them', () {
    expect(found('Kein Link, nur z.B. ein Punkt.am Wort'), isEmpty);
    expect(found('Siehe https://example.org/a?b=1&c=2.'), [
      'https://example.org/a?b=1&c=2',
    ]);
    expect(found('Plan (www.example.org/plan), dann „http://example.org“!'), [
      'www.example.org/plan',
      'http://example.org',
    ]);
    expect(found('https://example.org/Stück_(2027) lesen'), [
      'https://example.org/Stück_(2027)',
    ]);
    expect(
      webLinksIn('www.example.org').single.uri.toString(),
      startsWith('https://www.example.org'),
    );
    // Other schemes and hosts without a domain are left alone.
    expect(found('javascript:alert(1) https://intern file:///etc'), isEmpty);
  });

  testWidgets('the text stays selectable and each address can be tapped', (
    tester,
  ) async {
    Future<void> show(String text) =>
        tester.pumpWidget(MaterialApp(home: Scaffold(body: LinkedText(text))));
    List<TextSpan> links() {
      final result = <TextSpan>[];
      tester
          .widget<SelectableText>(find.byType(SelectableText))
          .textSpan
          ?.visitChildren((span) {
            if (span is TextSpan && span.recognizer is TapGestureRecognizer) {
              result.add(span);
            }
            return true;
          });
      return result;
    }

    await show('Erst https://example.org/eins, dann www.example.org/zwei.');
    expect(links().map((span) => span.text), [
      'https://example.org/eins',
      'www.example.org/zwei',
    ]);
    await show('Ohne Adresse');
    expect(links(), isEmpty);
    expect(find.text('Ohne Adresse'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
