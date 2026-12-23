import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer, signIn;
import 'stage_blocks_test.dart' show pumpBlock;

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/'
  'ScLbtAAAAABJRU5ErkJggg==',
);

void main() {
  testWidgets('initials stand in until the photo is there', (tester) async {
    final gate = Completer<http.Response>();
    final server = TestServer()
      ..override = (r) => r.url.path.contains('/media/') ? gate.future : null;
    final controller = server.controller();
    await signIn(controller);
    await pumpBlock(
      tester,
      Center(
        child: MemberAvatar(
          controller: controller,
          avatarId: 'maria',
          initials: 'MW',
        ),
      ),
    );
    expect(find.text('MW'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    gate.complete(
      http.Response.bytes(_pixel, 200, headers: {'content-type': 'image/png'}),
    );
    // The answer is read outside of the test's own clock.
    await tester.runAsync(() => controller.mediaBytes('/media/maria'));
    await tester.pumpAndSettle();
    expect(find.text('MW'), findsNothing);
    expect(
      find.ancestor(of: find.byType(Image), matching: find.byType(ClipOval)),
      findsOneWidget,
    );
    expect(tester.getSize(find.byType(Image)), const Size(44, 44));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('initials stay when there is no photo to be had', (tester) async {
    final server = TestServer()
      ..override = (r) => r.url.path.contains('/media/')
          ? Future.value(http.Response('{}', 404))
          : null;
    final controller = server.controller();
    await signIn(controller);
    await pumpBlock(
      tester,
      Center(
        child: MemberAvatar(
          controller: controller,
          avatarId: 'fehlt',
          initials: 'MW',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('MW'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}
