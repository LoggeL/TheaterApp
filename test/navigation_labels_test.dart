import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/shell/app_navigation.dart';
import 'package:theater_app/main.dart';

import 'app_controller_test.dart' show TestServer, signIn;

/// The bundled Roboto, so label widths match the real app instead of the
/// square test font.
Future<void> _loadRoboto() async {
  final loader = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    final bytes = File(
      'assets/fonts/roboto/Roboto-$weight.ttf',
    ).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

void _screen(WidgetTester tester, double width, double textScale) {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Finder _inBar(String label) => find.descendant(
  of: find.byType(AppNavigationBar),
  matching: find.text(label),
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await _loadRoboto();
  });

  const labels = ['Heute', 'Termine', 'Drehbuch', 'Post', 'Ich'];

  for (final width in [320.0, 360.0]) {
    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('tab labels stay whole on one line at ${width.toInt()} dp, '
          'text scale $scale', (tester) async {
        _screen(tester, width, scale);
        final c = TestServer().controller();
        await signIn(c);
        await tester.pumpWidget(
          TheaterApp(controller: c, enableDeviceServices: false),
        );
        await tester.pumpAndSettle();
        final slot = width / labels.length;
        for (final label in labels) {
          final paragraph = tester.renderObject<RenderParagraph>(_inBar(label));
          expect(paragraph.maxLines, 1, reason: label);
          expect(paragraph.softWrap, isFalse, reason: label);
          // Fits without an ellipsis.
          expect(paragraph.didExceedMaxLines, isFalse, reason: label);
          expect(paragraph.size.width, lessThanOrEqualTo(slot), reason: label);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        c.dispose();
      });
    }
  }

  testWidgets('screen readers hear the tab, what waits there and its place', (
    tester,
  ) async {
    _screen(tester, 390, 1);
    final semantics = tester.ensureSemantics();
    final server = TestServer();
    server.data['messages'] = [
      {'id': 'm1', 'title': 'Kostüme', 'read': false},
    ];
    server.data['polls'] = <dynamic>[];
    final c = server.controller();
    await signIn(c);
    await tester.pumpWidget(
      TheaterApp(controller: c, enableDeviceServices: false),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(_inBar('Post')),
      isSemantics(
        label: 'Post\n1 ungelesen\nTab 4 von 5',
        isSelected: false,
        isFocusable: true,
        hasTapAction: true,
      ),
    );
    expect(tester.getSemantics(_inBar('Post')).role, SemanticsRole.tab);
    // A long press names what the badge counts.
    expect(find.byTooltip('1 ungelesen'), findsOneWidget);
    // Nothing waits: the label alone.
    expect(
      tester.getSemantics(_inBar('Heute')),
      isSemantics(label: 'Heute\nTab 1 von 5', isSelected: true),
    );
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('the rail keeps labels on one line and says what waits', (
    tester,
  ) async {
    _screen(tester, 1000, 1.3);
    final semantics = tester.ensureSemantics();
    final server = TestServer();
    server.data['messages'] = [
      {'id': 'm1', 'title': 'Kostüme', 'read': false},
    ];
    server.data['polls'] = <dynamic>[];
    final c = server.controller();
    await signIn(c);
    await tester.pumpWidget(
      TheaterApp(controller: c, enableDeviceServices: false),
    );
    await tester.pumpAndSettle();
    Finder rail(String label) => find.descendant(
      of: find.byType(AppNavigationRail),
      matching: find.text(label),
    );
    final paragraph = tester.renderObject<RenderParagraph>(rail('Drehbuch'));
    expect(paragraph.maxLines, 1);
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(
      tester.getSemantics(rail('Post')).label,
      allOf(contains('Post'), contains('1 ungelesen')),
    );
    expect(find.byTooltip('1 ungelesen'), findsOneWidget);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('a label too long for its tab ends with an ellipsis', (
    tester,
  ) async {
    _screen(tester, 320, 1.5);
    const long = 'Mitteilungsübersicht';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: AppNavigationBar(
            selectedIndex: 0,
            onDestinationSelected: (_) {},
            destinations: [
              for (final label in ['Heute', 'Termine', long, 'Post', 'Ich'])
                AppDestination(label, Icons.star, Icons.star),
            ],
          ),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(find.text(long));
    expect(paragraph.maxLines, 1);
    expect(paragraph.didExceedMaxLines, isTrue);
    expect(paragraph.size.width, lessThanOrEqualTo(320 / 5));
    expect(tester.takeException(), isNull);
  });
}
