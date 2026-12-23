import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/core/models.dart';
import 'package:theater_app/data/demo_data.dart';
import 'package:theater_app/features/events/events.dart';
import 'package:theater_app/features/galleries/ui/gallery_editor_screen.dart';
import 'package:theater_app/features/messages/ui/message_composer_screen.dart';
import 'package:theater_app/features/messages/ui/push_admin_screen.dart';
import 'package:theater_app/features/polls/polls.dart';
import 'package:theater_app/features/productions/productions.dart';
import 'package:theater_app/features/slots/slots.dart';
import 'package:theater_app/shared/audience/audience_picker_screen.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show jsonResponse, TestServer;
import 'editor_requests_test.dart' show openEditor;

const _play = 'Wenn das Licht angeht', _draft = 'Der letzte Bus';

/// The newest play is a draft: only those who write scripts know of it.
TestServer _server() {
  final server = TestServer();
  server.data['capabilities'] = {'pushConfigured': true, 'features': []};
  server.data['productions'] = [
    {
      'id': 'winter2099',
      'title': _draft,
      'scriptSource': 'app',
      'scriptDraft': true,
      'version': 1,
    },
    ...jsonList(server.data['productions']),
  ];
  server.override = (request) => request.url.path.contains('/admin/push')
      ? Future.value(
          jsonResponse({'configured': true, 'devices': [], 'jobs': []}),
        )
      : null;
  return server;
}

Future<void> _finish(WidgetTester tester, AppController controller) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  controller.dispose();
}

/// The server refuses drafts wherever others would see them.
void main() {
  setUpAll(() => initializeDateFormatting('de'));

  for (final (what, page) in <(String, Widget Function(AppController))>[
    ('an event', (c) => EventEditorScreen(controller: c)),
    ('a poll', (c) => PollEditorScreen(controller: c)),
    ('a slot pool', (c) => SlotPoolEditorScreen(controller: c)),
    ('a message', (c) => MessageComposerScreen(controller: c)),
    ('a push', (c) => PushAdminScreen(controller: c)),
  ]) {
    testWidgets('$what is not offered a draft as audience', (tester) async {
      final controller = await openEditor(tester, _server(), page);
      expect(controller.productionById('winter2099')!.scriptDraft, isTrue);
      final field = find.byType(AudienceField);
      await tester.ensureVisible(field);
      await tester.tap(
        find.descendant(of: field, matching: find.text('Auswahl')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hinzufügen'));
      await tester.pumpAndSettle();
      Finder offered(String title) => find.descendant(
        of: find.byType(AudiencePickerScreen),
        matching: find.text(title),
      );
      expect(offered(_play), findsOneWidget);
      expect(offered(_draft), findsNothing);
      await _finish(tester, controller);
    });
  }

  testWidgets('an album cannot belong to a draft', (tester) async {
    final controller = await openEditor(
      tester,
      _server(),
      (c) => GalleryEditor(controller: c),
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text(_play), findsWidgets);
    expect(find.text(_draft), findsNothing);
    await _finish(tester, controller);
  });

  testWidgets('ensembles begin with a play, drafts are marked', (tester) async {
    final controller = await openEditor(
      tester,
      _server(),
      (c) => EnsemblesAdminScreen(controller: c),
    );
    FilterChips<Object?> chips() =>
        tester.widget(find.byWidgetPredicate((w) => w is FilterChips));
    expect(chips().selected, DemoData.mainProductionId);
    await tester.tap(find.textContaining('$_draft (Entwurf)'));
    await tester.pumpAndSettle();
    expect(chips().selected, 'winter2099');
    await _finish(tester, controller);
  });
}
