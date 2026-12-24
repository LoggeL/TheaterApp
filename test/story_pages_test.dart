import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';

import 'story_fixture.dart';

void main() {
  setUpAll(loadStoryFonts);

  testWidgets('every view opens, wide and narrow', (tester) async {
    for (final (size, name) in [
      (const Size(1440, 900), 'wide'),
      (const Size(390, 844), 'phone'),
    ]) {
      setDevice(tester, size);
      await tester.pumpWidget(
        stageApp(
          EditorWorkspace(
            key: ValueKey(name),
            editor: storyEditor(),
            title: 'Der letzte Bus',
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final view in [
        'Szenen',
        'Figuren',
        'Stränge',
        'Notizbuch',
        'Stoff',
      ]) {
        await tester.ensureVisible(find.text(view).first);
        await tester.tap(find.text(view).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$view, $name');
        await shoot(tester, 'workspace-$name-$view');
      }
    }
    await tester.pumpWidget(const SizedBox());
  });
}
