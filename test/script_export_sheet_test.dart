import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:theater_app/features/script_editor/domain/export/script_export.dart';
import 'package:theater_app/features/script_editor/domain/planning/page_format.dart';
import 'package:theater_app/features/script_editor/domain/script_editor.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_access.dart';
import 'package:theater_app/features/script_editor/state/page_format_store.dart';
import 'package:theater_app/features/script_editor/ui/planning/export_options.dart';
import 'package:theater_app/features/script_editor/ui/planning/planning.dart';
import 'package:theater_app/shared/widgets.dart';

import 'page_quality.dart';
import 'probentag_fixture.dart';
import 'script_editor_planning_fixture.dart';
import 'story_fixture.dart' show loadStoryFonts, shoot, storyEditor;

/// The play of the story with two notes in its margin.
MemoryScriptEditor _editor() {
  final plain = storyEditor().source;
  return MemoryScriptEditor(
    ScriptSource(
      productionId: plain.productionId,
      roles: plain.roles,
      scenes: plain.scenes,
      blocks: plain.blocks,
      cards: plain.cards,
      notes: [
        SourceNote(
          id: 'n1',
          on: NoteTarget.block,
          target: plain.blocks[2].id,
          text: 'Pointe schärfen',
          byName: 'Sam Beispiel',
        ),
      ],
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('de'));
  setUpAll(loadStoryFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(
    WidgetTester tester,
    ScriptEditor editor, {
    Brightness brightness = Brightness.light,
    PrintKind? kind,
  }) async {
    await tester.pumpWidget(
      stageApp(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPrintSheet(
                context,
                editor: editor,
                title: 'Der letzte Bus',
                subtitle: 'Ein Ausflug',
                kind: kind,
              ),
              child: const Text('Los'),
            ),
          ),
        ),
        brightness: brightness,
      ),
    );
    await tester.tap(find.text('Los'));
    await settlePage(tester);
  }

  final run = find.byKey(const ValueKey('export-run'));
  final more = find.byKey(const ValueKey('export-more'));

  /// Taps the button and returns the file the share sheet is given.
  Future<(String, Uint8List)> share(WidgetTester tester) async {
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final dir = Directory.systemTemp.createTempSync('export');
    addTearDown(() => dir.deleteSync(recursive: true));
    messenger
      ..setMockMethodCallHandler(paths, (_) async => dir.path)
      ..setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return '';
      });
    addTearDown(
      () => messenger
        ..setMockMethodCallHandler(paths, null)
        ..setMockMethodCallHandler(channel, null),
    );
    await tester.tap(run);
    for (var i = 0; i < 100 && calls.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
    }
    await settlePage(tester);
    final arguments = calls.single.arguments as Map;
    expect(arguments['originWidth'], greaterThan(0));
    final file = File((arguments['paths'] as List).single as String);
    return (file.uri.pathSegments.last, file.readAsBytesSync());
  }

  String partOf(Uint8List file, String name) => utf8.decode(
    ZipDecoder()
        .decodeBytes(file)
        .firstWhere((part) => part.name == name)
        .content,
  );

  testWidgets('the whole play as a Word document with one tap', (tester) async {
    setDevice(tester, const Size(390, 844));
    SharedPreferences.setMockInitialValues({
      PageFormatStore.key: jsonEncode(
        const PageFormat(font: PageFont.serif, size: 12).toJson(),
      ),
    });
    await open(tester, _editor());
    expect(find.text('Als Word-Datei'), findsOneWidget);
    // What hardly anybody needs is not in the way.
    expect(find.text('Markdown'), findsNothing);
    expect(find.text('Randnotizen und Ablage'), findsNothing);
    final (name, file) = await share(tester);
    expect(name, matches(RegExp(r'^Der letzte Bus \d{4}-\d\d-\d\d\.docx$')));
    final body = partOf(file, 'word/document.xml');
    expect(body, contains('LICHT: '));
    for (final secret in ['Pointe', 'Der Traum vom Zug', 'Stoffmappe']) {
      expect(body, isNot(contains(secret)));
    }
    // On the pages the author measures by.
    expect(partOf(file, 'word/styles.xml'), contains('Times New Roman'));
    // The sheet stays, for the PDF perhaps.
    expect(run, findsOneWidget);
    expect(find.text('Wird erstellt …'), findsNothing);
  });

  testWidgets('more goes along when it is asked for', (tester) async {
    setDevice(tester, const Size(390, 844));
    await open(tester, _editor());
    await tester.tap(find.text('Mit Cues'));
    await tester.tap(more);
    await settlePage(tester);
    await tester.tap(find.text('Text'));
    await settlePage(tester);
    expect(find.text('Als Textdatei'), findsOneWidget);
    for (final title in ['Randnotizen und Ablage', 'Stoffmappe']) {
      final row = find.widgetWithText(SwitchListTile, title);
      await tester.ensureVisible(row);
      await settlePage(tester);
      expect(tester.widget<SwitchListTile>(row).value, isFalse);
      await tester.tap(row);
      await settlePage(tester);
    }
    await tester.ensureVisible(more);
    await tester.tap(more);
    await settlePage(tester);
    // Private things do not go along unseen.
    expect(find.text('Mit Randnotizen, Ablage, Stoffmappe'), findsOneWidget);
    final (name, file) = await share(tester);
    expect(name, endsWith('.txt'));
    final text = utf8.decode(file);
    expect(text, contains('Pointe schärfen'));
    expect(text, contains('Der Traum vom Zug'));
    expect(text, contains('Stoffmappe'));
    expect(text, isNot(contains('LICHT: ')));
    expect(text, isNot(contains('Wunschbesetzung')));
  });

  testWidgets('offers only what there is', (tester) async {
    setDevice(tester, const Size(390, 844));
    final editor = MemoryScriptEditor(
      const ScriptSource(
        productionId: 'x',
        roles: [SourceRole(id: 'm', name: 'MARTA')],
        scenes: [SourceScene(id: 's', number: '1', title: 'Anfang')],
        blocks: [
          SourceBlock(
            id: 'b',
            sceneId: 's',
            kind: BlockKind.dialogue,
            roles: ['m'],
            text: 'Los!',
          ),
        ],
      ),
    );
    await open(tester, editor);
    await tester.tap(more);
    await settlePage(tester);
    expect(find.text('Markdown'), findsOneWidget);
    expect(find.text('Randnotizen und Ablage'), findsNothing);
    expect(find.widgetWithText(SwitchListTile, 'Stoffmappe'), findsNothing);
  });

  test('nothing goes along that is kept from somebody', () {
    final source = _editor().source;
    expect(source.cards, isNotEmpty);
    expect(visibleSource(source, StoryAccess.none).cards, isEmpty);
    expect(
      visibleSource(source, StoryAccess.all).cards,
      hasLength(source.cards.where((c) => StoryArea.of(c.kind) != null).length),
    );
  });

  group('of the story of somebody else nothing gets out', () {
    /// Every text on the cards the script itself does not say.
    Set<String> secrets(ScriptSource source) {
      final said = jsonEncode(source.toJson()..remove('cards'));
      Iterable<String> texts(Object? value) => switch (value) {
        final String text => [text],
        final Map<Object?, Object?> map => map.values.expand(texts),
        final List<Object?> list => list.expand(texts),
        _ => const [],
      };
      return {
        for (final card in source.cards)
          for (final text in texts(card.toJson()))
            if (text.contains(' '))
              for (final line in text.split('\n'))
                if (line.length > 8 && !said.contains(line)) line,
      };
    }

    /// The cards are still here, as if they had just been taken away.
    MemoryScriptEditor others() => _editor()..access.value = StoryAccess.none;

    test('in any file, whatever is asked for', () {
      String written(MemoryScriptEditor editor, ExportFormat format) {
        final file = FileExport(editor, title: 'Der letzte Bus', subtitle: '')
          ..format = format
          ..aside = true
          ..dossier = true;
        return [
          for (final line in file.build(cues: true).lines) ...[
            line.text,
            for (final note in line.notes) note.text,
          ],
        ].join('\n');
      }

      final hidden = secrets(_editor().source);
      expect(hidden, hasLength(greaterThan(30)));
      for (final format in ExportFormat.values) {
        final own = written(_editor(), format);
        expect(hidden.where(own.contains), hasLength(greaterThan(30)));
        final text = written(others(), format);
        expect(text, contains('Pointe schärfen'));
        expect(hidden.where(text.contains), isEmpty, reason: '$format');
      }
    });

    testWidgets('on paper', (tester) async {
      setDevice(tester, const Size(390, 844));
      final messenger = tester.binding.defaultBinaryMessenger;
      final copied = <String>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final hidden = secrets(_editor().source);
      for (final mine in [true, false]) {
        copied.clear();
        await open(
          tester,
          mine ? _editor() : others(),
          kind: PrintKind.dossier,
        );
        if (find.text('Als Text kopieren').evaluate().isNotEmpty) {
          await tester.tap(find.text('Als Text kopieren'));
          await settlePage(tester);
        }
        final text = copied.join();
        expect(
          hidden.where(text.contains),
          mine ? hasLength(greaterThan(20)) : isEmpty,
        );
        final wishes = find.text('Wunschbesetzung mitdrucken');
        await tester.scrollUntilVisible(
          mine ? wishes : find.byType(SheetRow).last,
          100,
          scrollable: find.byType(Scrollable).last,
        );
        expect(wishes, mine ? findsOneWidget : findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    test('nor in the overview of who plays what', () {
      final own = _editor(), other = others();
      expect(ensembleReader(own, null)(wishes: true).hasWishes, isTrue);
      expect(ensembleReader(other, null)(wishes: true).hasWishes, isFalse);
    });
  });

  for (final open_ in [false, true]) {
    testPage('Export (${open_ ? 'more' : 'plain'})', (
      tester,
      brightness,
    ) async {
      await open(tester, _editor(), brightness: brightness);
      if (open_) {
        await tester.ensureVisible(more);
        await tester.tap(more);
        await settlePage(tester);
      }
      return () {};
    });
  }

  for (final (name, size, scale, brightness) in const [
    ('gross-hell', Size(1440, 900), 1.0, Brightness.light),
    ('gross-dunkel', Size(1440, 900), 1.0, Brightness.dark),
    ('telefon', Size(390, 844), 1.0, Brightness.light),
    ('telefon-dunkel', Size(390, 844), 1.0, Brightness.dark),
    ('telefon-gross', Size(390, 844), 2.0, Brightness.light),
    ('schmal', Size(320, 640), 1.0, Brightness.light),
    ('klein', Size(320, 640), 2.0, Brightness.light),
  ]) {
    testWidgets('fits $name', (tester) async {
      setDevice(tester, size, textScale: scale);
      await open(tester, _editor(), brightness: brightness);
      expect(tester.takeException(), isNull);
      expect(brokenWords(tester), isEmpty);
      await shoot(tester, 'export-$name');
      await tester.dragUntilVisible(
        more,
        find.byType(ListView),
        const Offset(0, -60),
      );
      await tester.ensureVisible(more);
      await settlePage(tester);
      await tester.tap(more);
      await settlePage(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await settlePage(tester);
      expect(tester.takeException(), isNull);
      expect(brokenWords(tester), isEmpty);
      await shoot(tester, 'export-$name-mehr');
    });
  }
}
