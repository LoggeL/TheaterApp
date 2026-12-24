import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'script_editor_ui_keyboard.dart';
import 'story_fixture.dart';
import 'story_look.dart';

/// Where the focus is, for a reader of the log.
String _named(FocusNode node, Rect at) {
  final words = <String>[];
  void look(Element element) {
    final widget = element.widget;
    if (widget is Tooltip && widget.message != null) words.add(widget.message!);
    if (widget is Text && widget.data != null) words.add(widget.data!);
    if (widget is EditableText) words.add('[${widget.controller.text}]');
    if (words.length < 2) element.visitChildElements(look);
  }

  final context = node.context! as Element;
  context.visitAncestorElements((element) {
    if (element.widget case Tooltip(:final message?)) words.add(message);
    return words.isEmpty &&
        element.renderObject?.semanticBounds.size == at.size;
  });
  look(context);
  return '${at.left.round()},${at.top.round()} '
      '${at.width.round()}×${at.height.round()} ${words.take(2).join(' | ')}';
}

/// With the keyboard alone one gets through every page: on to the next thing,
/// always to something one can see, and out of it again.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadStoryFonts();
  });

  final log = Platform.environment['STORY_KEYS'];

  for (final MapEntry(key: page, value: go) in {
    ...lookViews,
    ...lookChosen,
  }.entries) {
    testWidgets(
      'Tab goes through $page',
      (tester) async {
        final screen = lookScreens.first;
        setDevice(tester, screen.size);
        final script = fullStory();
        await openWorkspace(tester, script, screen);
        await go(tester);
        await tester.pumpAndSettle();
        final typist = Typist(tester);
        final way = <String>[];
        final seen = <FocusNode>[];
        final hidden = <String>[];
        for (var i = 0; i < 150; i++) {
          await typist.press(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          final node = FocusManager.instance.primaryFocus!;
          if (seen.contains(node)) break;
          seen.add(node);
          final box = node.context?.findRenderObject();
          if (box is! RenderBox || !box.attached || !box.hasSize) {
            hidden.add('$i: $node');
            continue;
          }
          final at = box.localToGlobal(Offset.zero) & box.size;
          final name = _named(node, at);
          way.add(name);
          // Flutter does not scroll up to what the very first Tab finds.
          final above = i == 0 && at.bottom <= 0;
          if (at.isEmpty || !above && !at.overlaps(Offset.zero & screen.size)) {
            hidden.add('$i: $name');
          }
        }
        if (log != null) {
          File('$log/$page.txt')
            ..createSync(recursive: true)
            ..writeAsStringSync(way.join('\n'));
        }
        expect(tester.takeException(), isNull);
        expect(hidden, isEmpty);
        // The manuscript takes Tab for the kind of a line.
        if (page != 'write') expect(way.length, greaterThan(5));
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 6));
        script.dispose();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );
  }
}
