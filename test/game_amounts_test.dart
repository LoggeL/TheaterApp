import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/games/domain/amounts.dart';
import 'package:theater_app/features/games/ui/crate_choice.dart';

void main() {
  test('an amount and its unit belong together', () {
    expect(gageText(1240), '1.240\u00A0Gage');
    expect(percentText('1,5'), '1,5\u00A0%');
    expect(crateChanceText(.03), '3\u00A0%');
  });

  testWidgets('no line of a narrow card begins with the unit', (tester) async {
    // Room for "Glanz 3", not for "Glanz 3 %".
    const style = TextStyle(fontSize: 10, height: 1);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 75,
            child: Text('Glanz ${crateChanceText(.03)}', style: style),
          ),
        ),
      ),
    );
    final text = tester.renderObject<RenderBox>(find.byType(RichText));
    expect(text.size.height, 20);
    final paragraph = tester.widget<RichText>(find.byType(RichText));
    final painter = TextPainter(
      text: paragraph.text,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 75);
    final second = painter.getPositionForOffset(const Offset(0, 15)).offset;
    expect(paragraph.text.toPlainText().substring(second), '3\u00A0%');
  });
}
