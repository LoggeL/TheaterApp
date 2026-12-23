import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'text_contrast.dart';

void main() {
  Future<Evaluation> measure(WidgetTester tester, Color color) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.white,
          body: Text('Version', style: TextStyle(fontSize: 12, color: color)),
        ),
      ),
    );
    final result = await const SharpTextContrastGuideline().evaluate(tester);
    handle.dispose();
    return result;
  }

  testWidgets('small text just above the limit passes', (tester) async {
    // 4.54 on white.
    final result = await measure(tester, const Color(0xff767676));
    expect(result.passed, isTrue, reason: result.reason);
  });

  testWidgets('small text just below the limit fails', (tester) async {
    // 4.42 on white.
    final result = await measure(tester, const Color(0xff787878));
    expect(result.passed, isFalse);
    expect(result.reason, contains('contrast 4.4'));
  });
}
