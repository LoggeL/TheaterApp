import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/state/scene_sharing.dart';
import 'package:theater_app/features/scripts/domain/script_roles.dart';

import 'app_controller_test.dart' show signIn;
import 'story_sharing_fixture.dart';

void main() {
  test('a scene nobody else reads is the author\'s', () {
    final shares = StoryShares.fromJson({
      'people': [
        {'id': 5, 'name': 'Clara Obermaier'},
        {'id': 3, 'name': 'Jörg Köhler'},
      ],
      'reviewers': [
        {'id': 3, 'name': 'Jörg Köhler'},
      ],
      'scenes': [
        {'id': 's1', 'readers': 'review', 'at': null, 'changed': false},
        {
          'id': 's2',
          'readers': 'all',
          'at': SharingServer.now,
          'changed': true,
        },
      ],
    });
    expect(
      [
        for (final id in ['s1', 's2', 's3']) shares.readersOf(id),
      ],
      [SceneReaders.review, SceneReaders.all, SceneReaders.author],
    );
    expect(shares.scenes['s1']!.at, isNull);
    expect(shares.scenes['s2']!.changed, isTrue);
    expect([for (final p in shares.others) p.name], ['Clara Obermaier']);
  });

  test('shared scenes keep who speaks and since when they read like that', () {
    final text = SharedStoryText.fromJson(sharedScenesJson());
    final scenes = text.scenes;
    expect([for (final s in scenes.document.scenes) s.id], ['s-3', 's-5']);
    final cast = ReaderCast(scenes.document, {'r-2'});
    expect(
      [
        for (final cue in scenes.document.cues)
          if (cast.ownsLine(cue)) cue.id,
      ],
      ['c-3', 'c-4'],
    );
    expect(scenes.releasedAt('s-5'), DateTime.utc(2026, 12, 20, 9));
    expect(text.story.scenes, 2);
    expect(text.story.reviewer, isTrue);
    expect(text.myRoleIds, {'r-1'});
  });

  test('a remark comes back as it was kept', () {
    final remark = StoryRemark(
      id: 'a',
      sceneId: 's-3',
      quote: 'Hier hing er',
      text: 'Schön.',
      at: DateTime.utc(2026, 12, 24, 18),
      done: true,
      by: 'Clara Obermaier',
    );
    final again = StoryRemark.fromJson(cloneJson(remark.toJson()));
    expect(again.toJson(), remark.toJson());
    expect(again.blockId, isNull);
  });

  group('the copy on the device', () {
    late MemoryLocalStore store;
    late SharingServer server;
    late AppController controller;

    setUp(() async {
      store = MemoryLocalStore();
      server = SharingServer(permissions: const [])
        ..stories = [sharedScenesJson()];
      controller = server.controller(store: store);
      await signIn(controller);
      addTearDown(controller.dispose);
    });

    test('has the scenes', () async {
      await controller.sharedStories();
      await controller.sharedStory('sommer-idee');
      server.offline = true;
      await expectLater(
        controller.sharedStory('sommer-idee'),
        throwsA(isA<ApiException>()),
      );
      final story = (await controller.keptStories()).single;
      expect((story.title, story.scenes), ('Der letzte Bus', 2));
      final text = (await controller.keptStory('sommer-idee'))!;
      expect(text.isKept, isTrue);
      expect(text.scenes.document.cues, hasLength(7));
    });

    test('goes once the list no longer has it', () async {
      await controller.sharedStory('sommer-idee');
      expect(await controller.keptStory('sommer-idee'), isNotNull);
      server.stories = [];
      await controller.sharedStories();
      expect(await controller.keptStory('sommer-idee'), isNull);
      expect(await controller.keptStories(), isEmpty);
    });

    test('goes once the play is refused', () async {
      await controller.sharedStory('sommer-idee');
      server.stories = [];
      await expectLater(
        controller.sharedStory('sommer-idee'),
        throwsA(isA<ApiException>()),
      );
      expect(await controller.keptStory('sommer-idee'), isNull);
      expect(await controller.keptStories(), isEmpty);
    });

    test('has the own remarks, also changed and deleted', () async {
      await controller.sharedStory('sommer-idee');
      const remark = StoryRemark(
        id: 'a',
        sceneId: 's-3',
        blockId: 'c-2',
        text: 'Zu lang?',
      );
      final saved = await controller.saveRemark('sommer-idee', remark);
      expect(saved.quote, 'Hier hing er doch gestern noch.');
      Future<List<String>> texts() async => [
        for (final r in (await controller.keptStory('sommer-idee'))!.remarks)
          r.text,
      ];
      expect(await texts(), ['Zu lang?']);
      await controller.saveRemark(
        'sommer-idee',
        const StoryRemark(id: 'a', sceneId: 's-3', text: 'Doch gut.'),
      );
      expect(await texts(), ['Doch gut.']);
      await controller.deleteRemark('sommer-idee', 'a');
      expect(await texts(), isEmpty);
    });
  });

  group('beside the open script', () {
    late SharingServer server;
    late AppController controller;
    late ReviewedEditor editor;
    late SceneSharing sharing;
    const pause = Duration(milliseconds: 20);

    Future<void> wait([int pauses = 3]) => Future<void>.delayed(pause * pauses);

    Future<void> begin({bool owner = true}) async {
      server = SharingServer()
        ..reviewers.add(5)
        ..show('s1', 'review', at: '2026-12-20T18:00:00.000Z')
        ..show('s2', 'all')
        ..remarks = [
          remarkJson('a', 's1', line: 'b3', by: 'Clara Obermaier'),
          remarkJson('b', 's1', by: 'Clara Obermaier'),
          remarkJson('c', 's2', line: 'weg', by: 'Jörg Köhler'),
          remarkJson('d', 's2', by: 'Jörg Köhler', done: true),
        ];
      controller = server.controller();
      await signIn(controller);
      editor = ReviewedEditor(owner: owner);
      sharing = SceneSharing(controller, editor, pause: pause);
      addTearDown(() {
        sharing.dispose();
        editor.dispose();
        controller.dispose();
      });
      await wait();
    }

    test('knows who reads a scene, and which have changed', () async {
      await begin();
      expect(sharing.readersOf('s1'), SceneReaders.review);
      expect(sharing.readersOf('s2'), SceneReaders.all);
      expect(sharing.readersOf('s3'), SceneReaders.author);
      expect(sharing.isChanged('s1'), isFalse);
      // Something was written and saved: a little later it looks again.
      server.show('s1', 'review', at: SharingServer.now, changed: true);
      editor
        ..savedAt = DateTime(2026, 12, 25, 12)
        ..saveState = SaveState.saved;
      await wait();
      expect(sharing.isChanged('s1'), isTrue);
    });

    test('is asked by nobody but the owner', () async {
      await begin(owner: false);
      expect(sharing.shares, isNull);
      expect(sharing.readersOf('s1'), SceneReaders.author);
    });

    test('fetches remarks only when there is something new', () async {
      await begin();
      expect(sharing.remarks, isEmpty);
      editor.remarksVersion.value = 4;
      await wait();
      expect(sharing.remarks, hasLength(4));
      expect(sharing.open, 3);
      expect(sharing.remarksOn('b3'), 1);
      // On the whole scene, or on a line that is gone.
      expect(sharing.remarksOn('s1'), 1);
      expect(sharing.remarksOn('s2'), 1);
      editor.deleteBlocks(['b3']);
      expect(sharing.remarksOn('b3'), 0);
      expect(sharing.remarksOn('s1'), 2);
      // The right to be an author was taken away.
      editor.remarksVersion.value = null;
      await wait();
      expect(sharing.remarks, isEmpty);
    });

    test('asks for them again when that did not work', () async {
      await begin();
      server.offline = true;
      editor.remarksVersion.value = 1;
      await wait();
      expect(sharing.remarks, isEmpty);
      server.offline = false;
      await wait();
      expect(sharing.remarks, hasLength(4));
    });

    test('takes a tick back that did not arrive', () async {
      await begin();
      editor.remarksVersion.value = 1;
      await wait();
      final work = sharing.settle('a', done: true);
      expect(sharing.open, 2);
      await work;
      expect(server.remarks.first['done'], isTrue);
      server.offline = true;
      final failed = sharing.settle('b', done: true);
      expect(sharing.open, 1);
      await expectLater(failed, throwsA(isA<ApiException>()));
      expect(sharing.open, 2);
    });

    test('shares no scene while the text is not saved', () async {
      await begin();
      editor.saveState = SaveState.offline;
      for (final share in [
        () => sharing.share({'s3': SceneReaders.all}),
        () => sharing.share({'s1': SceneReaders.review}, release: {'s1'}),
      ]) {
        await expectLater(
          share(),
          throwsA(
            isA<ApiException>().having((e) => e.code, 'code', 'text_not_saved'),
          ),
        );
      }
      expect(server.changes, isEmpty);
      // Taking something back does not depend on the text.
      await sharing.share({'s1': SceneReaders.author});
      expect(sharing.readersOf('s1'), SceneReaders.author);
      expect(server.changes.single, isNot(contains('seq')));
      editor.saveState = SaveState.saved;
      await sharing.share({'s3': SceneReaders.all});
      expect(sharing.readersOf('s3'), SceneReaders.all);
      expect(server.changes.last['seq'], editor.seq);
      expect(editor.flushed, greaterThan(1));
    });

    test('names reviewers without touching the scenes', () async {
      await begin();
      final before = {...server.shown};
      final shares = await sharing.review({9: true, 5: false});
      expect([for (final p in shares.reviewers) p.id], [9]);
      expect(server.shown, before);
    });
  });
}
