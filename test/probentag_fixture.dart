import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/demo_data.dart';

import 'app_controller_test.dart' show TestServer, fixedNow;

/// The bundled Roboto, so that text is as wide as in the app instead of in
/// the square test font.
Future<void> loadRoboto() async {
  final loader = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
    final bytes = File(
      'assets/fonts/roboto/Roboto-$weight.ttf',
    ).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

/// Size and text size of the device, reset after the test.
void setDevice(WidgetTester tester, Size size, {double textScale = 1}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Widget stageApp(Widget home, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: StageTheme.build(brightness),
      home: home,
    );

const _first = [
  'Anna', 'Ben', 'Clara', 'David', 'Emilia', 'Felix', 'Greta', 'Hannes', //
  'Ida', 'Jakob', 'Katharina', 'Lukas', 'Mira', 'Nils', 'Olivia', 'Paul',
  'Rosa', 'Simon', 'Theresa', 'Viktor',
];
const _last = [
  'Ackermann', 'Dietrich', 'Obermaier', 'Köhler', 'Lindenschmidt', //
  'Brandstetter', 'Vogel',
];

String personName(int id) =>
    '${_first[(id - 1) % _first.length]} ${_last[(id - 1) % _last.length]}';

String _iso(DateTime time) => time.toUtc().toIso8601String();

/// An event [fromNow] on; two hours long, a rehearsal with a play.
JsonMap eventJson(
  String id,
  String title,
  Duration fromNow, {
  String kind = 'rehearsal',
  bool play = true,
  JsonMap more = const {},
}) {
  final start = fixedNow.add(fromNow);
  return {
    'id': id,
    'title': title,
    'type': kind,
    'startsAt': _iso(start),
    'endsAt': _iso(start.add(const Duration(hours: 2))),
    'place': 'Kolpingheim · Großer Saal',
    if (play) 'productionId': DemoData.mainProductionId,
    ...more,
  };
}

/// A theatre with [people] invented members: a rehearsal tomorrow with
/// answers of every kind and something waiting in every corner of the hub.
TestServer ensembleServer({
  int people = 40,
  Duration next = const Duration(hours: 31),
}) {
  final server = TestServer();
  const roles = ['role-1', 'role-3', 'role-2'];
  server.data['members'] = [
    for (var id = 1; id <= people; id++)
      {
        'id': id,
        'name': personName(id),
        'roleIds': [roles[id % 7 == 0 ? 1 : (id % 11 == 0 ? 2 : 0)]],
        'initials': personName(id).split(' ').map((w) => w[0]).join(),
      },
  ];
  server.data['events'] = [
    eventJson('gestern', 'Kostümanprobe', const Duration(hours: -17)),
    eventJson(
      'naechste',
      'Szenenprobe · Der Brief',
      next,
      more: {
        'sceneIds': ['1'],
      },
    ),
    eventJson(
      'treffen',
      'Ensembletreffen',
      const Duration(days: 4),
      kind: 'meeting',
      play: false,
    ),
  ];
  String status(int id) => switch (id % 10) {
    0 => 'no',
    3 => 'late',
    7 => 'open',
    _ => 'yes',
  };
  server.data['memberAttendanceByEvent'] = {
    'gestern': {for (var id = 1; id <= people; id++) '$id': 'yes'},
    'naechste': {
      for (var id = 1; id <= people; id++)
        if (status(id) != 'open') '$id': status(id),
    },
    'treffen': {
      for (var id = 1; id <= people; id++)
        if (id % 4 != 0) '$id': 'yes',
    },
  };
  server.data['arrivalsByEvent'] = {
    'naechste': {
      for (var id = 3; id <= people; id += 10)
        '$id': _iso(fixedNow.add(next + Duration(minutes: 15 + id))),
    },
  };
  server.data['implicitAttendanceByEvent'] = <String, dynamic>{};
  server.data['pendingAccounts'] = [
    for (final uid in ['neu-1', 'neu-2'])
      {'uid': uid, 'status': 'pending', 'identityReady': true},
  ];
  server.data['polls'] = [
    {
      'id': 'poll',
      'title': 'Wann passt die Generalprobe?',
      'options': [
        {'id': 'a', 'label': 'Freitag'},
        {'id': 'b', 'label': 'Samstag'},
      ],
      'closesAt': _iso(fixedNow.add(const Duration(hours: 30))),
      'eligibleCount': people,
      'eligibleVotes': people - 9,
    },
  ];
  server.data['capabilities'] = {
    'pushConfigured': true,
    'features': ['nudges', 'forms', 'feedback', 'feedbackTickets'],
  };
  return server;
}

/// Every text on screen of which a word runs over from one line to the next.
List<String> brokenWords(WidgetTester tester) {
  final separator = RegExp(r'[\s\-–/\u00ad]');
  final found = <String>{};
  void check(RenderObject object) {
    if (object is RenderParagraph && object.softWrap) {
      final text = object.text.toPlainText();
      for (var i = 1; i < text.length; i++) {
        if (separator.hasMatch(text[i - 1]) || separator.hasMatch(text[i])) {
          continue;
        }
        double? lineOf(int offset) => object
            .getBoxesForSelection(
              TextSelection(baseOffset: offset, extentOffset: offset + 1),
            )
            .firstOrNull
            ?.top;
        final before = lineOf(i - 1), after = lineOf(i);
        if (before != null && after != null && after > before + 8) {
          found.add(text);
        }
      }
    }
    object.visitChildren(check);
  }

  check(tester.binding.rootElement!.renderObject!);
  return found.toList();
}
