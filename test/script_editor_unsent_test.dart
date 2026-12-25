import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/app/script_delivery.dart';
import 'package:theater_app/app/theater_app.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/script_editor/domain/script_model.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/unsent_text.dart';
import 'package:theater_app/features/script_editor/state/script_editor_session.dart';
import 'package:theater_app/features/scripts/scripts.dart';

import 'app_controller_test.dart' show signIn;
import 'script_editor_open_test.dart' show AppServer;
import 'script_editor_session_fixture.dart' as fixture;
import 'script_editor_session_fixture.dart' show SessionTester, line, teaPlay;
import 'script_server_fixture.dart' show playId;

/// Where the store keeps what the member has not sent.
final _space =
    '${base64Url.encode(utf8.encode('https://theater.example.invalid\nmember-a'))}'
    '#unsent';

const _waiting = {
  'pending': [
    {'op': 'scene.renumber'},
  ],
};

void main() {
  late AppServer server;
  late MemoryLocalStore store;
  late MemoryCredentialStore credentials;
  late AppController controller;

  String text(String id) => server.script.model.block(id)!.text;
  Iterable<String> sent() => server.asked.where((a) => a.startsWith('POST'));

  AppController device() =>
      controller = server.controller(store: store, credentials: credentials);

  setUp(() {
    final play = teaPlay();
    server = AppServer(
      fixture.ScriptServer(
        ScriptSource(
          productionId: playId,
          roles: play.roles,
          scenes: play.scenes,
          blocks: play.blocks,
        ),
      ),
    );
    store = MemoryLocalStore();
    credentials = MemoryCredentialStore();
  });

  /// Somebody signed in changes a line without a connection and leaves.
  Future<void> writeOffline(WidgetTester tester) async {
    await signIn(device());
    final editor = await tester.during(
      ScriptEditorSession.open(controller, playId),
    );
    await tester.pass(1);
    server.cut = true;
    editor.updateBlock('b2', text: 'Aus dem Funkloch');
    await tester.pass(2);
    await tester.close(editor);
    expect(controller.unsentScripts.value.waiting, {playId});
    server.asked.clear();
  }

  /// The app as it starts on the same device.
  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    await tester.pumpWidget(
      TheaterApp(controller: device(), enableDeviceServices: false),
    );
    await tester.pass(2);
  }

  Future<void> quit(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  group('Was wartet, geht von selbst hinaus', () {
    testWidgets('beim nächsten Start', (tester) async {
      await writeOffline(tester);
      server.cut = false;
      await start(tester);
      expect(text('b2'), 'Aus dem Funkloch');
      expect(find.byType(ProductionsScreen), findsNothing);
      expect(controller.unsentScripts.value.waiting, isEmpty);
      expect(await store.keys(_space), isEmpty);
      // Once is enough.
      server.asked.clear();
      await tester.pass(100);
      expect(server.asked, isEmpty);
      await quit(tester);
    });

    testWidgets('sobald die Verbindung zurück ist', (tester) async {
      await writeOffline(tester);
      server.offline = true;
      await start(tester);
      await tester.pass(50);
      expect(controller.isOffline, isTrue);
      expect(server.asked, isEmpty, reason: 'without a connection no attempt');
      server.offline = server.cut = false;
      await tester.pass(50);
      expect(text('b2'), 'Aus dem Funkloch');
      await quit(tester);
    });

    testWidgets('auch wenn die App von der Lücke nichts gemerkt hat', (
      tester,
    ) async {
      await signIn(device());
      await start(tester);
      final editor = await tester.during(
        ScriptEditorSession.open(controller, playId),
      );
      await tester.pass(1);
      server.cut = true;
      editor.updateBlock('b2', text: 'Im Tunnel');
      await tester.pass(2);
      await tester.close(editor);
      server.cut = false;
      expect(controller.isOffline, isFalse);
      await tester.pass(46);
      expect(text('b2'), 'Im Tunnel');
      await quit(tester);
    });

    testWidgets('nach dem Abmelden nur mit demselben Konto', (tester) async {
      await writeOffline(tester);
      await controller.logout();
      expect(controller.unsentScripts.value.waiting, isEmpty);
      server
        ..cut = false
        ..userId = 'member-b';
      await signIn(controller);
      await start(tester);
      expect(server.asked, isEmpty);
      expect(controller.unsentScripts.value.waiting, isEmpty);
      await controller.logout();
      server.userId = 'member-a';
      await signIn(controller);
      await tester.pass(2);
      expect(text('b2'), 'Aus dem Funkloch');
      await quit(tester);
    });

    testWidgets('aber nicht ohne das Recht', (tester) async {
      final play = server.script;
      await writeOffline(tester);
      server = _Reader(play);
      await start(tester);
      await tester.pass(50);
      expect(controller.canEditScripts, isFalse);
      expect(server.asked, isEmpty);
      expect(
        (await store.keys(_space)).single,
        startsWith('script_open:$playId/'),
      );
      await quit(tester);
    });

    testWidgets('und nicht an einem offenen Editor vorbei', (tester) async {
      await signIn(device());
      await start(tester);
      final editor = await tester.during(
        ScriptEditorSession.open(controller, playId),
      );
      await tester.pass(1);
      server.cut = true;
      editor.updateBlock('b2', text: 'Offen');
      await tester.pass(1);
      expect(controller.unsentScripts.value.waiting, {playId});
      expect(
        await tester.during(ScriptEditorSession.sendWaiting(controller)),
        isFalse,
      );
      server
        ..cut = false
        ..asked.clear();
      await tester.pass(60);
      expect(text('b2'), 'Offen');
      expect(sent(), hasLength(1));
      await tester.close(editor);
      await quit(tester);
    });
  });

  testWidgets('Im Hintergrund nicht übernommen: die Liste nennt es, der Editor '
      'fragt', (tester) async {
    await signIn(device());
    final editor = await tester.during(
      ScriptEditorSession.open(controller, playId),
    );
    await tester.pass(1);
    server.cut = true;
    editor.updateScene('s2', summary: 'Kuchen');
    await tester.pass(2);
    await tester.close(editor);
    server.cut = false;
    server.script.change([
      const UpdateOp(EntryType.scene, 's2', rev: 1, set: {'summary': 'Torte'}),
    ]);
    await start(tester);
    // Nothing is left to send, only something to decide.
    expect(controller.unsentScripts.value.waiting, isEmpty);
    expect(controller.unsentScripts.value.undecided, {playId});
    await start(tester);
    expect(sent().length, lessThan(3), reason: 'only once by itself');
    await tester.tap(find.text('Drehbuch').last);
    await tester.pumpAndSettle();
    expect(find.text('Dein Text wurde nicht übernommen'), findsOneWidget);

    final again = await tester.during(
      ScriptEditorSession.open(controller, playId),
    );
    final conflict = again.textConflicts.single;
    expect((conflict.mine, conflict.theirs), ('Kuchen', 'Torte'));
    again.resolveText(conflict.id, keepMine: true);
    await tester.pass(3);
    expect(server.script.model.scene('s2')!.summary, 'Kuchen');
    await tester.close(again);
    await tester.pumpAndSettle();
    expect(find.text('Dein Text wurde nicht übernommen'), findsNothing);
    expect(await store.keys(_space), isEmpty);
    await quit(tester);
  });

  testWidgets('Was zu entscheiden war, bleibt zum Kopieren, wenn das Stück '
      'weg ist', (tester) async {
    await signIn(device());
    final editor = await tester.during(
      ScriptEditorSession.open(controller, playId),
    );
    await tester.pass(1);
    server.cut = true;
    editor.updateScene('s2', summary: 'Kuchen');
    await tester.pass(2);
    await tester.close(editor);
    server.cut = false;
    server.script.change([
      const UpdateOp(EntryType.scene, 's2', rev: 1, set: {'summary': 'Torte'}),
    ]);
    await start(tester);
    expect(controller.unsentScripts.value.undecided, {playId});
    server.delete();
    await start(tester);
    expect(controller.unsentScripts.value.undecided, isEmpty);
    expect(
      controller.unsentScripts.value.lost[playId]!.text,
      contains('Kuchen'),
    );
    // And nothing of the script is left beside it.
    final account = _space.replaceFirst('#unsent', '');
    expect(
      (await store.keys(account)).where((key) => key.startsWith('script_')),
      isEmpty,
    );
    await quit(tester);
  });

  group('Der Versand', () {
    late ScriptDelivery delivery;
    late List<bool Function()> answers;
    var starting = false, tries = 0;

    Future<void> begin(WidgetTester tester, {bool waiting = true}) async {
      if (waiting) {
        await store.write(_space, 'script_open:$playId/1', _waiting);
      }
      tries = 0;
      starting = false;
      answers = [];
      device();
      delivery = ScriptDelivery(
        controller,
        isStarting: () => starting,
        send: (_) async {
          tries++;
          return answers.isEmpty || answers.removeAt(0)();
        },
      );
      addTearDown(() {
        delivery.dispose();
        controller.dispose();
      });
      await signIn(controller);
      await tester.pump();
    }

    testWidgets('lädt nichts nach, wenn nichts wartet', (tester) async {
      await begin(tester, waiting: false);
      await controller.refresh();
      delivery
        ..again()
        ..check();
      await tester.pump();
      expect(tries, 0);
    });

    testWidgets('versucht es nach einem Fehler nicht von allein wieder', (
      tester,
    ) async {
      await store.write(_space, 'script_open:$playId/1', _waiting);
      await begin(tester);
      expect(tries, 1);
      answers.add(() => throw StateError('nicht geladen'));
      delivery
        ..again()
        ..check();
      await tester.pump();
      expect(tries, 2);
      for (var i = 0; i < 5; i++) {
        await controller.refresh();
        delivery.check();
        await tester.pump();
      }
      expect(tries, 2);
      // The connection was gone and is back.
      server.offline = true;
      await controller.refresh();
      expect(tries, 2);
      server.offline = false;
      await controller.refresh();
      await tester.pump();
      expect(tries, 3);
    });

    testWidgets('kommt auf ein offenes Stück zurück', (tester) async {
      await begin(tester);
      expect(tries, 1);
      answers.add(() => false);
      delivery
        ..again()
        ..check();
      await tester.pump();
      expect(tries, 2);
      delivery.check();
      await tester.pump();
      expect(tries, 3);
      delivery.check();
      await tester.pump();
      expect(tries, 3);
    });

    testWidgets('wartet, bis die App gestartet ist', (tester) async {
      await begin(tester, waiting: false);
      await store.write(_space, 'script_open:$playId/1', _waiting);
      starting = true;
      await controller.logout();
      await signIn(controller);
      await tester.pump();
      expect(controller.unsentScripts.value.waiting, isEmpty);
      starting = false;
      delivery.check();
      await tester.pump();
      expect(tries, 1);
    });
  });

  group('Text aus einem gelöschten Entwurf', () {
    final row = find.byKey(const ValueKey('lost-script.$playId'));
    const hint = 'Ungesendeter Text aus einem gelöschten Entwurf';

    Future<void> openScripts(WidgetTester tester) async {
      await tester.tap(find.text('Drehbuch').last);
      await tester.pumpAndSettle();
      expect(find.byType(ProductionsScreen), findsOneWidget);
    }

    /// What is copied from now on.
    List<String> clipboard(WidgetTester tester) {
      final copied = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add('${(call.arguments as Map)['text']}');
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      return copied;
    }

    testWidgets('gibt es nicht, solange nichts verloren ist', (tester) async {
      await writeOffline(tester);
      await start(tester);
      await openScripts(tester);
      expect(find.text(hint), findsNothing);
      await quit(tester);
    });

    for (final loggedOut in [false, true]) {
      testWidgets('bleibt nach dem Neustart erreichbar'
          '${loggedOut ? ', auch nach dem Abmelden' : ''}', (tester) async {
        await writeOffline(tester);
        final title = controller.productionById(playId)!.title;
        if (loggedOut) await controller.logout();
        server
          ..cut = false
          ..delete();
        if (loggedOut) await signIn(controller);
        await start(tester);
        expect(controller.productionById(playId), isNull);
        await openScripts(tester);
        expect(row, findsOneWidget);
        expect(find.text(hint), findsOneWidget);
        expect(
          find.descendant(of: row, matching: find.text(title)),
          findsOneWidget,
        );
        // Nobody asks the server for it any more, and it needs none.
        server
          ..offline = true
          ..asked.clear();
        await start(tester);
        await openScripts(tester);
        expect(server.asked, isEmpty);

        final copied = clipboard(tester);
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(find.textContaining('Aus dem Funkloch'), findsOneWidget);
        await tester.tap(find.text('Kopieren'));
        await tester.pump();
        expect(copied, [
          loggedOut
              ? 'Aus dem Funkloch'
              : 'Szene 1 – Teestunde\nIDA: Aus dem Funkloch',
        ]);

        await tester.tap(find.text('Verwerfen'));
        await tester.pumpAndSettle();
        expect(find.text('Text verwerfen?'), findsOneWidget);
        await tester.tap(find.text('Abbrechen'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Aus dem Funkloch'), findsOneWidget);
        await tester.tap(find.text('Verwerfen'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Verwerfen').last);
        await tester.pumpAndSettle();
        expect(find.byType(ProductionsScreen), findsOneWidget);
        expect(row, findsNothing);
        expect(await store.keys(_space), isEmpty);
        await quit(tester);
      });
    }

    testWidgets('kommt nicht in ein neues Drehbuch desselben Stücks', (
      tester,
    ) async {
      await writeOffline(tester);
      server
        ..cut = false
        ..deleted = true;
      await start(tester);
      expect(
        (await store.keys(_space)).single,
        startsWith('script_lost:$playId/'),
      );
      server.deleted = false;
      final editor = await tester.during(
        ScriptEditorSession.open(controller, playId),
      );
      await tester.pass(3);
      expect(editor.block('b2').value!.text, 'Der Tee ist kalt.');
      expect(text('b2'), 'Der Tee ist kalt.');
      await tester.close(editor);
      expect(controller.unsentScripts.value.lost.keys, [playId]);
      await quit(tester);
    });
  });

  group('Der Text', () {
    const cellar = SourceScene(
      id: 'neu',
      number: '4',
      title: 'Der Keller',
      summary: 'Ida sucht Kohlen.',
    );
    final ops = <ScriptOp>[
      const UpdateOp(EntryType.block, 'b4', set: {'text': 'Oder doch.'}),
      const SceneInsert(cellar, 's3'),
      const RoleInsert(
        SourceRole(id: 'r9', name: 'KOHLENMANN', description: 'Rußig'),
      ),
      BlockInsert(line('n1', 'neu', 'Es ist dunkel.'), null),
      BlockInsert(line('n3', 'neu', 'Wer da?', ['r9']), 'n1'),
      BlockInsert(line('n2', 'neu', 'Hallo?', ['ida']), 'n1'),
      BlockInsert(line('n4', 'neu', 'Weg damit'), 'n3'),
      const BlockDelete(['n4']),
      const UpdateOp(EntryType.block, 'b1', set: {'microphone': 'M1'}),
      const NoteInsert(
        SourceNote(
          id: 'z1',
          on: NoteTarget.block,
          target: 'b2',
          text: 'Tee wärmer?',
        ),
      ),
      const SceneMove('s1', 's2'),
    ];

    test('steht in der Ordnung des Drehbuchs', () {
      final script = ScriptModel.of(teaPlay());
      for (final op in ops) {
        expect(script.apply(op).op, isNotNull, reason: '${op.toJson()}');
      }
      expect(
        unsentText(ops, script: script),
        'Szene 1 – Teestunde\n'
        'IDA: Oder doch.\n\n'
        'Szene 4 – Der Keller\n'
        'Ida sucht Kohlen.\n'
        '(Es ist dunkel.)\n'
        'IDA: Hallo?\n'
        'KOHLENMANN: Wer da?\n\n'
        'Rolle KOHLENMANN: Rußig\n\n'
        'Notiz: Tee wärmer?',
      );
    });

    test('ist auch ohne das Drehbuch zu lesen', () {
      expect(
        unsentText(
          ops,
          held: [
            line('b6', 's2', 'Darf ich?', ['gast']),
          ],
        ),
        'Szene 4 – Der Keller\n'
        'Ida sucht Kohlen.\n'
        '(Es ist dunkel.)\n'
        'Hallo?\n'
        'KOHLENMANN: Wer da?\n\n'
        'Oder doch.\n\n'
        'Darf ich?\n\n'
        'Rolle KOHLENMANN: Rußig\n\n'
        'Notiz: Tee wärmer?',
      );
    });

    test('ist leer, wenn nichts geschrieben wurde', () {
      expect(
        unsentText(const [
          BlockMove(['b2'], 's2', null),
          BlockDelete(['b1']),
          SceneRenumber(),
          UpdateOp(EntryType.scene, 's1', set: {'status': 'done'}),
          UpdateOp(EntryType.block, 'b2', set: {'text': ' '}),
        ]),
        isEmpty,
      );
    });
  });

  test('Der Speicher im Browser nennt die Namen eines Kontos', () async {
    SharedPreferences.setMockInitialValues({});
    final store = PreferencesLocalStore();
    await store.initialize();
    await store.write('a#unsent', 'script_open:x.y/1', _waiting);
    await store.write('a', 'state', const {});
    await store.write('b#unsent', 'script_open:z/1', const {});
    expect(await store.keys('a#unsent'), ['script_open:x.y/1']);
    expect(await store.keys('a'), ['state']);
    await store.clearAccount('a');
    expect(await store.keys('a'), isEmpty);
    expect(await store.keys('a#unsent'), hasLength(1));
  });
}

/// The same server for somebody without the right to write.
class _Reader extends AppServer {
  _Reader(super.script);
  @override
  JsonMap get user => {...super.user, 'permissions': const <String>[]};
}
