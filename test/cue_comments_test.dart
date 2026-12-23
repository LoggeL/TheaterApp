import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/features/scripts/data/comments_repository.dart';

import 'app_controller_test.dart' show TestServer, jsonResponse, signIn;

void main() {
  test('the comments per cue follow every change of the list', () async {
    final server = TestServer();
    var comments = [
      for (final (i, cue) in ['a', 'b', 'a'].indexed)
        {'id': '$i', 'cueId': cue, 'text': 'Kommentar $i'},
    ];
    server.override = (request) => request.url.path.contains('/comments')
        ? Future.value(jsonResponse({'comments': comments}))
        : null;
    final controller = server.controller();
    addTearDown(controller.dispose);
    await signIn(controller);
    final repository = CommentsRepository(
      controller: controller,
      productionId: DemoData.mainProductionId,
    );
    addTearDown(repository.dispose);
    expect(repository.countFor('a'), 0);

    await repository.ensureLoaded();
    expect(repository.countFor('a'), 2);
    expect(repository.countFor('b'), 1);
    expect(repository.countFor('c'), 0);

    comments = comments.sublist(1);
    await repository.delete('0');
    expect(repository.countFor('a'), 1);

    comments = [
      ...comments,
      {'id': '3', 'cueId': 'c', 'text': 'Neu'},
    ];
    await repository.reload();
    expect(repository.countFor('c'), 1);
    expect(repository.countFor('a'), repository.forCue('a').length);
  });
}
