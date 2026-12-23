import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/core/app_controller.dart';
import 'package:theater_app/shared/widgets.dart';

import 'app_controller_test.dart' show TestServer, signIn;

/// A small editor with a required title and a note further down.
class _Editor extends StatefulWidget {
  const _Editor(this.controller, {this.allowed, this.status, this.onSave});
  final AppController controller;
  final bool? allowed;
  final EditorStatus? status;
  final VoidCallback? onSave;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final title = TextEditingController(), note = TextEditingController();
  final titleFocus = FocusNode();
  int builds = 0;

  @override
  void dispose() {
    title.dispose();
    note.dispose();
    titleFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EditorPage(
    controller: widget.controller,
    title: 'Termin anlegen',
    allowed: widget.allowed,
    listenable: Listenable.merge([title, note]),
    status: () =>
        widget.status ??
        EditorStatus(
          dirty: title.text.isNotEmpty || note.text.isNotEmpty,
          missing: title.text.isEmpty
              ? EditorGap('Titel', focus: titleFocus)
              : null,
        ),
    saveLabel: 'Termin speichern',
    saveKey: const ValueKey('save'),
    onSave: widget.onSave ?? () {},
    aside: (_) => [
      OutlinedButton(onPressed: () {}, child: const Text('Termin absagen')),
    ],
    children: (_) {
      builds++;
      return [
        EditorFields(
          children: [
            TextField(
              controller: title,
              focusNode: titleFocus,
              decoration: const InputDecoration(labelText: 'Titel *'),
            ),
            const SizedBox(height: 900, child: Text('Platz')),
          ],
        ),
        EditorDetails(
          children: [
            EditorDetail(
              icon: Icons.notes,
              title: 'Beschreibung',
              value: () => note.text.isEmpty ? 'Keine' : note.text,
              child: TextField(key: const ValueKey('note'), controller: note),
            ),
            EditorDetail(
              icon: Icons.notifications_outlined,
              title: 'Push',
              value: () => 'Aus',
              open: true,
              child: const Text('Abweichend'),
            ),
          ],
        ),
      ];
    },
  );
}

void main() {
  setUpAll(() => initializeDateFormatting('de'));

  Future<AppController> open(
    WidgetTester tester, {
    bool? allowed,
    EditorStatus? status,
    VoidCallback? onSave,
    Size size = const Size(390, 700),
    double scale = 1,
    Brightness brightness = Brightness.light,
    TestServer? server,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = (server ?? TestServer()).controller();
    await signIn(controller);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => _Editor(
                  controller,
                  allowed: allowed,
                  status: status,
                  onSave: onSave,
                ),
              ),
            ),
            child: const Text('Öffnen'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Öffnen'));
    await tester.pumpAndSettle();
    return controller;
  }

  Future<void> finish(WidgetTester tester, AppController controller) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  }

  FilledButton save(WidgetTester tester) =>
      tester.widget(find.byKey(const ValueKey('save')));

  for (final (name, status, text, enabled, button) in [
    (
      'unchanged',
      const EditorStatus(dirty: false),
      'Keine Änderungen',
      false,
      'Termin speichern',
    ),
    (
      'new',
      const EditorStatus(dirty: false, isNew: true),
      'Bereit zum Speichern',
      true,
      'Termin speichern',
    ),
    (
      'missing',
      const EditorStatus(dirty: true, missing: EditorGap('Titel')),
      'Noch fehlt: Titel',
      false,
      'Termin speichern',
    ),
    (
      'invalid',
      const EditorStatus(
        dirty: true,
        problem: EditorGap('Ende liegt vor dem Beginn'),
      ),
      'Ende liegt vor dem Beginn',
      false,
      'Termin speichern',
    ),
    (
      'ready',
      const EditorStatus(dirty: true),
      'Ungespeicherte Änderungen',
      true,
      'Termin speichern',
    ),
    (
      'saving',
      const EditorStatus(dirty: true, saving: true),
      'Wird gespeichert …',
      false,
      'Termin speichern',
    ),
    (
      'ready to send',
      const EditorStatus(dirty: true, isNew: true, sends: true),
      'Bereit zum Senden',
      true,
      'Termin speichern',
    ),
    (
      'sending',
      const EditorStatus(dirty: true, saving: true, sends: true),
      'Wird gesendet …',
      false,
      'Termin speichern',
    ),
    (
      'refused',
      const EditorStatus(dirty: true, error: 'Der Titel ist zu lang.'),
      'Der Titel ist zu lang.',
      true,
      'Erneut versuchen',
    ),
  ]) {
    testWidgets('the bar of an editor that is $name', (tester) async {
      final controller = await open(tester, status: status);
      expect(find.text(text), findsOneWidget);
      expect(save(tester).onPressed != null, enabled);
      expect(find.widgetWithText(FilledButton, button), findsOneWidget);
      // Nothing keeps ticking while the server is asked.
      expect(tester.binding.hasScheduledFrame, isFalse);
      await finish(tester, controller);
    });
  }

  testWidgets('typing builds the bar again, not the fields', (tester) async {
    var saved = 0;
    final controller = await open(tester, onSave: () => saved++);
    final state = tester.state<_EditorState>(find.byType(_Editor));
    final before = state.builds;
    expect(save(tester).onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, 'Probe');
    await tester.pump();
    expect(find.text('Ungespeicherte Änderungen'), findsOneWidget);
    expect(state.builds, before);
    await tester.tap(find.byKey(const ValueKey('save')));
    expect(saved, 1);
    await finish(tester, controller);
  });

  testWidgets('the bar stays above the keyboard, messages above the bar', (
    tester,
  ) async {
    final controller = await open(tester);
    final bar = find.byType(BottomActionBar);
    ScaffoldMessenger.of(
      tester.element(bar),
    ).showSnackBar(const SnackBar(content: Text('Nicht gespeichert.')));
    await tester.pumpAndSettle();
    double message() => tester
        .getBottomLeft(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.byType(Material),
          ),
        )
        .dy;
    expect(tester.getBottomLeft(bar).dy, 700);
    expect(message(), lessThanOrEqualTo(tester.getTopLeft(bar).dy));

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(bar).dy, 400);
    expect(message(), lessThanOrEqualTo(tester.getTopLeft(bar).dy));
    expect(
      tester.getBottomLeft(find.byType(SingleChildScrollView)).dy,
      tester.getTopLeft(bar).dy,
    );
    await finish(tester, controller);
  });

  testWidgets('a missing field is one tap away', (tester) async {
    final controller = await open(tester);
    final page = find.byType(SingleChildScrollView),
        title = find.byType(TextField);
    await tester.drag(page, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(title.first).dy, lessThan(0));
    await tester.tap(find.text('Noch fehlt: Titel'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(title.first).dy,
      greaterThanOrEqualTo(tester.getTopLeft(page).dy),
    );
    final state = tester.state<_EditorState>(find.byType(_Editor));
    expect(state.titleFocus.hasFocus, isTrue);
    await finish(tester, controller);
  });

  testWidgets('leaving with input asks first', (tester) async {
    final controller = await open(tester);
    await tester.enterText(find.byType(TextField).first, 'Probe');
    await tester.pump();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Änderungen verwerfen?'), findsOneWidget);
    await tester.tap(find.text('Weiter bearbeiten'));
    await tester.pumpAndSettle();
    expect(find.byType(_Editor), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Verwerfen'));
    await tester.pumpAndSettle();
    expect(find.byType(_Editor), findsNothing);
    await finish(tester, controller);
  });

  testWidgets('leaving without input does not ask', (tester) async {
    final controller = await open(tester);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(_Editor), findsNothing);
    await finish(tester, controller);
  });

  testWidgets('details show their value and open on a tap', (tester) async {
    final semantics = tester.ensureSemantics();
    final controller = await open(tester, size: const Size(390, 1800));
    expect(find.text('Keine'), findsOneWidget);
    expect(find.byKey(const ValueKey('note')), findsNothing);
    // A value that differs from the default is open from the start.
    expect(find.text('Abweichend'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Beschreibung')),
      isSemantics(hasExpandedState: true, isExpanded: false, isButton: true),
    );
    await tester.tap(find.text('Beschreibung'));
    await tester.pump();
    expect(
      tester.getSemantics(find.text('Beschreibung')),
      isSemantics(hasExpandedState: true, isExpanded: true),
    );
    await tester.enterText(find.byKey(const ValueKey('note')), 'Bitte Text');
    await tester.tap(find.text('Beschreibung'));
    await tester.pump();
    expect(find.text('Bitte Text'), findsOneWidget);
    expect(find.byKey(const ValueKey('note')), findsNothing);
    semantics.dispose();
    await finish(tester, controller);
  });

  testWidgets('the bar stays above the keyboard', (tester) async {
    final controller = await open(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(
      tester.getBottomLeft(find.byType(BottomActionBar)).dy,
      lessThanOrEqualTo(400),
    );
    await finish(tester, controller);
  });

  testWidgets('the side column stands beside the fields on wide screens', (
    tester,
  ) async {
    final controller = await open(tester, size: const Size(1360, 1000));
    final field = tester.getRect(find.byType(TextField).first);
    final danger = tester.getRect(find.byType(OutlinedButton));
    expect(danger.left, greaterThan(field.right));
    expect(danger.top, lessThan(200));
    await finish(tester, controller);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'an editor fits 320 at double text in ${brightness.name} mode',
      (tester) async {
        final controller = await open(
          tester,
          size: const Size(320, 640),
          scale: 2,
          brightness: brightness,
        );
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -2000),
        );
        await tester.pumpAndSettle();
        await finish(tester, controller);
      },
    );
  }

  testWidgets('without the right there is no form', (tester) async {
    final controller = await open(tester, allowed: false);
    expect(find.text('Admin-Zugang erforderlich.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(BottomActionBar), findsNothing);
    await finish(tester, controller);
  });
}
