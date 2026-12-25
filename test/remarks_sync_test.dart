import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/core/json.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';

import 'script_editor_session_fixture.dart';

/// A server that also says how far the remarks of the reviewers are.
class _Reviewed extends Device {
  _Reviewed(super.server, super.member);
  int? remarks;

  @override
  Future<JsonMap> request(
    String path, {
    String method = 'GET',
    JsonMap? body,
  }) async => {
    ...await super.request(path, method: method, body: body),
    if (path.contains('/source') || path.contains('/changes'))
      'remarks': ?remarks,
  };
}

const _owner = StoryAccess(isOwner: true, hasStory: true);

void main() {
  late ScriptServer server;
  late _Reviewed device;
  setUp(() {
    server = ScriptServer(teaPlay());
    device = _Reviewed(server, 'Leo');
  });

  testWidgets('the editor hears of new remarks with what it asks for anyway', (
    tester,
  ) async {
    server.share('Leo', _owner);
    device.remarks = 2;
    final editor = await tester.open(device);
    expect(editor.remarksVersion.value, 2);
    var told = 0;
    editor.remarksVersion.addListener(() => told++);
    await tester.pass(8);
    expect(told, 0);
    device.remarks = 3;
    await tester.pass(8);
    expect(editor.remarksVersion.value, 3);
    expect(told, 1);
    // The answer to a change says nothing about them: they are still there.
    editor.updateBlock('b1', text: 'Tee?');
    await tester.pass(1);
    expect(device.sent, isNotEmpty);
    expect(editor.remarksVersion.value, 3);
    await tester.close(editor);
  });

  testWidgets('nobody but the author hears anything of them', (tester) async {
    server.share('Leo', _owner);
    device.remarks = 2;
    final editor = await tester.open(device);
    server.share('Leo', StoryAccess.none);
    device.remarks = null;
    await tester.pass(8);
    expect(editor.remarksVersion.value, isNull);
    await tester.close(editor);
  });

  testWidgets('an older server says nothing about it', (tester) async {
    final editor = await tester.open(device);
    await tester.pass(8);
    expect(editor.remarksVersion.value, isNull);
    expect(editor.saveState, SaveState.saved);
    await tester.close(editor);
  });
}
