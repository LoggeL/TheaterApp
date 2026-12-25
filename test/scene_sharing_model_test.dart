import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/api_client.dart';
import 'package:theater_app/data/local_store.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/state/scene_sharing.dart';
import 'package:theater_app/features/script_editor/ui/story/sharing/sharable_scenes.dart';
import 'package:theater_app/features/scripts/domain/script_roles.dart';

import 'app_controller_test.dart' show signIn;
import 'script_editor_ui_memory.dart' show lakeSource;
import 'story_sharing_fixture.dart';

void main() {
  group('a share', () {
    test('of an older server only reads or writes', () {
      expect(ShareMode.of({'writes': true}), ShareMode.write);
      expect(ShareMode.of({'writes': false}), ShareMode.review);
      expect(ShareMode.of({'writes': false, 'mode': 'cast'}), ShareMode.cast);
      // Of a server that knows more than this app.
      expect(ShareMode.of({'mode': 'director'}), ShareMode.review);
    });

    test('only has what belongs to its kind', () {
      const all = StoryShare(areas: {StoryArea.concept}, scenes: {'1'});
      expect(all.copyWith(mode: ShareMode.cast).fitting.areas, isEmpty);
      expect(all.copyWith(mode: ShareMode.write).fitting.scenes, isEmpty);
      expect(all.fitting, all);
      expect(
        const StoryShare(
          mode: ShareMode.cast,
          areas: {StoryArea.concept},
        ).fitting.isEmpty,
        isTrue,
      );
    });

    test('says in words what there is to see', () {
      expect(sharedPartsText(scenes: 1, areas: {}), '1 Szene');
      expect(
        sharedPartsText(
          scenes: 3,
          areas: {StoryArea.strands, StoryArea.figures},
        ),
        '3 Szenen · Figuren, Stränge',
      );
    });
  });

  test('shared scenes keep who speaks and since when they read like that', () {
    final text = SharedStoryText.fromJson(sharedScenesJson());
    final scenes = text.scenes!;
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
    expect(scenes.newest, DateTime.utc(2026, 12, 24, 17, 30));
    expect(text.story.scenes, 2);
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

  group('what there is to share', () {
    final source = lakeSource();
    String role(String name) =>
        source.roles.firstWhere((r) => r.name == name).id;

    test('are the scenes in the play, by who is in them', () {
      final scenes = SharableScenes.of(source);
      expect(scenes.ids, {'s1', 's2', 's3'});
      expect(scenes.scenesWith(role('BENNO')), {'s1', 's2'});
      expect(scenes.scenesWithAny([role('CLARA'), role('ANNA')]), {
        's1',
        's2',
        's3',
      });
      expect(scenes.namesOf([role('ANNA'), 'gone']), 'ANNA');
    });

    test('is nothing of what lies aside', () {
      final aside = ScriptSource(
        productionId: source.productionId,
        roles: source.roles,
        scenes: [
          for (final s in source.scenes)
            s.id == 's2' ? s.copyWith(parked: true) : s,
        ],
        blocks: source.blocks,
      );
      final scenes = SharableScenes.of(aside);
      expect(scenes.ids, {'s1', 's3'});
      expect(scenes.aside, {'s2'});
      expect(scenes.scenesWith(role('CLARA')), isEmpty);
      expect([for (final r in scenes.roles) r.name], ['ANNA', 'BENNO']);
    });
  });

  group('the copy on the device', () {
    late MemoryLocalStore store;
    late SharingServer server;
    late AppController controller;

    Future<void> begin({bool sceneShares = true}) async {
      store = MemoryLocalStore();
      server = SharingServer(permissions: const [], sceneShares: sceneShares)
        ..stories = [
          sharedScenesJson(areas: ['concept', 'figures']),
        ];
      controller = server.controller(store: store);
      await signIn(controller);
      addTearDown(controller.dispose);
    }

    Future<String> kept() async {
      final found = StringBuffer();
      for (final account in ['1', '${controller.user?.id}']) {
        for (final key in await store.keys(account)) {
          found.write('$key ${await store.read(account, key)}');
        }
      }
      return '$found';
    }

    test('has the scenes and nothing of the story', () async {
      await begin();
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
      expect(text.scenes!.document.cues, hasLength(7));
      expect(text.source.cards, isEmpty);
      expect(await kept(), isNot(contains('Loslassen')));
    });

    test('goes once the list no longer has it', () async {
      await begin();
      await controller.sharedStory('sommer-idee');
      expect(await controller.keptStory('sommer-idee'), isNotNull);
      server.stories = [];
      await controller.sharedStories();
      expect(await controller.keptStory('sommer-idee'), isNull);
      expect(await controller.keptStories(), isEmpty);
    });

    test('goes once the story is refused, or has no scene left', () async {
      await begin();
      await controller.sharedStory('sommer-idee');
      final story = server.stories.single;
      server.stories = [sharedStoryJson()];
      await controller.sharedStory('sommer-idee');
      expect(await controller.keptStory('sommer-idee'), isNull);
      server.stories = [story];
      await controller.sharedStory('sommer-idee');
      server.stories = [];
      await expectLater(
        controller.sharedStory('sommer-idee'),
        throwsA(isA<ApiException>()),
      );
      expect(await controller.keptStory('sommer-idee'), isNull);
    });

    test('does not exist without the feature', () async {
      await begin(sceneShares: false);
      expect((await controller.sharedStories()).single.scenes, 0);
      await controller.sharedStory('sommer-idee');
      expect(await controller.keptStory('sommer-idee'), isNull);
      expect(await kept(), isNot(contains('Der letzte Bus')));
    });

    test('has the own remarks, also changed and deleted', () async {
      await begin();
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
      server = SharingServer(sceneShares: true)
        ..shares[5] = {
          'areas': <String>[],
          'writes': false,
          'mode': 'cast',
          'scenes': ['s1', 's2'],
        }
        ..stands['s1'] = {'at': '2026-12-20T18:00:00.000Z', 'changed': false}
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

    test('knows which scenes are shared, and which have changed', () async {
      await begin();
      expect(sharing.isShared('s1'), isTrue);
      expect(sharing.isShared('s3'), isFalse);
      expect(sharing.isChanged('s1'), isFalse);
      // Something was written and saved: a little later it looks again.
      server.stands['s1'] = {...server.stands['s1']!, 'changed': true};
      editor
        ..savedAt = DateTime(2026, 12, 25, 12)
        ..saveState = SaveState.saved;
      await wait();
      expect(sharing.isChanged('s1'), isTrue);
    });

    test('is asked by nobody but the owner', () async {
      await begin(owner: false);
      expect(sharing.shares, isNull);
      expect(sharing.isShared('s1'), isFalse);
      editor.remarksVersion.value = 1;
      await wait();
      expect(sharing.open, 3);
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
      // Taken away from a co-author.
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
      await expectLater(
        sharing.release(['s1']),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'text_not_saved'),
        ),
      );
      await expectLater(
        sharing.share({
          3: const StoryShare(mode: ShareMode.cast, scenes: {'s3'}),
        }),
        throwsA(isA<ApiException>()),
      );
      expect(server.releases, isEmpty);
      expect(server.changes, isEmpty);
      // Taking something back does not depend on the text.
      await sharing.share({5: StoryShare.none});
      expect(sharing.isShared('s1'), isFalse);
      editor.saveState = SaveState.saved;
      await sharing.share({
        3: const StoryShare(mode: ShareMode.cast, scenes: {'s3'}),
      });
      expect(sharing.isShared('s3'), isTrue);
      expect(editor.flushed, greaterThan(1));
    });
  });
}
