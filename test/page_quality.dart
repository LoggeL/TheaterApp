import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'probentag_fixture.dart';
import 'text_contrast.dart';

/// The largest text size on the smallest phone.
const smallest = (size: Size(320, 6000), scale: 2.0);

/// Lets a page load and its animations run; some never settle.
Future<void> settlePage(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// What is wrong with the page on screen: text without contrast, buttons
/// without a name, headings that can be tapped, and any button smaller than
/// 44. Text fields are left out there, their frame takes the tap as well.
///
/// [contrast] and [targets] leave out a check that a page cannot meet.
Future<List<String>> pageProblems(
  WidgetTester tester, {
  bool contrast = true,
  bool targets = true,
}) async {
  final handle = tester.ensureSemantics();
  await tester.pump();
  final problems = [
    for (final guideline in [
      if (contrast) const SharpTextContrastGuideline(),
      labeledTapTargetGuideline,
    ])
      if (await guideline.evaluate(tester) case final result
          when !result.passed)
        '${result.reason}',
    ..._tappableProblems(tester, sizes: targets),
  ];
  handle.dispose();
  return problems;
}

/// Too small ones, and headings that can be tapped: the web shows a heading
/// as `<h2>`, which a screen reader can neither announce as a button nor press.
List<String> _tappableProblems(WidgetTester tester, {required bool sizes}) {
  final found = <String>[];
  final view = Offset.zero & tester.view.physicalSize;
  void visit(SemanticsNode node, Matrix4 above) {
    final transform = node.transform == null
        ? above
        : above.multiplied(node.transform!);
    final data = node.getSemanticsData();
    final flags = data.flagsCollection;
    if (!flags.isHidden &&
        !node.isMergedIntoParent &&
        !flags.isTextField &&
        !flags.isLink &&
        (data.hasAction(SemanticsAction.tap) ||
            data.hasAction(SemanticsAction.longPress))) {
      final rect = MatrixUtils.transformRect(transform, node.rect);
      if (flags.isHeader) {
        found.add('„${data.label}“ is a heading and a button');
      }
      final inside =
          sizes &&
          rect.left > view.left &&
          rect.top > view.top &&
          rect.right < view.right &&
          rect.bottom < view.bottom;
      if (inside && (rect.width < 43.9 || rect.height < 43.9)) {
        found.add(
          '„${data.label.isEmpty ? data.tooltip : data.label}“ is only '
          '${rect.width.toStringAsFixed(0)} × '
          '${rect.height.toStringAsFixed(0)}',
        );
      }
    }
    node.visitChildren((child) {
      visit(child, transform);
      return true;
    });
  }

  for (final view in tester.binding.renderViews) {
    final root = view.owner?.semanticsOwner?.rootSemanticsNode;
    if (root != null) visit(root, Matrix4.identity());
  }
  return found;
}

/// Checks a page on the smallest phone with the largest text, where nothing
/// may run over and no word may break, and on a usual one in both modes.
/// [pump] shows the page and returns what to do once it is gone.
void testPage(
  String name,
  Future<void Function()> Function(WidgetTester tester, Brightness brightness)
  pump, {
  Future<void> Function(WidgetTester tester) settle = settlePage,
  bool contrast = true,
  bool targets = true,
}) {
  testWidgets('$name fits the smallest phone with the largest text', (
    tester,
  ) async {
    setDevice(tester, smallest.size, textScale: smallest.scale);
    final done = await pump(tester, Brightness.light);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(brokenWords(tester), isEmpty);
    await tester.pumpWidget(const SizedBox());
    done();
  });

  for (final brightness in Brightness.values) {
    testWidgets('$name can be read and pressed in ${brightness.name} mode', (
      tester,
    ) async {
      setDevice(tester, const Size(390, 1800));
      final done = await pump(tester, brightness);
      await settle(tester);
      expect(
        await pageProblems(tester, contrast: contrast, targets: targets),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      done();
    });
  }
}
