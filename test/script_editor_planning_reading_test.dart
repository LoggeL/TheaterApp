import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/planning/read_through.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/planning/planning.dart';
import 'package:theater_app/features/script_editor/ui/planning/reading/reading_setup.dart';
import 'package:theater_app/features/script_editor/ui/planning/reading/script_speaker.dart';

import 'probentag_fixture.dart';
import 'script_editor_planning_fixture.dart';

/// Writes down what it is asked to read; [finish] ends the current text.
class FakeSpeaker extends ScriptSpeaker {
  FakeSpeaker(this.voices);
  @override
  List<SpeakerVoice> voices;
  @override
  bool get supported => true;
  final said = <({String text, String voice, double pitch, double rate})>[];
  ValueChanged<bool>? _onDone;
  int stops = 0;

  @override
  void speak(
    String text, {
    required SpeakerVoice voice,
    double pitch = 1,
    double rate = 1,
    required ValueChanged<bool> onDone,
  }) {
    said.add((text: text, voice: voice.name, pitch: pitch, rate: rate));
    _onDone = onDone;
  }

  void finish([bool ok = true]) {
    final done = _onDone;
    _onDone = null;
    done?.call(ok);
  }

  @override
  void stop() {
    stops++;
    _onDone = null;
  }
}

const anna = SpeakerVoice(id: 'a', name: 'Anna');
const jonas = SpeakerVoice(id: 'j', name: 'Jonas');
const viktor = SpeakerVoice(id: 'v', name: 'Viktor');

void main() {
  setUpAll(loadRoboto);
  setUp(ReadingSetup.forgetAll);

  late MemoryScriptEditor editor;
  late DateTime clock;
  final run = find.byKey(const ValueKey('read-run'));
  final next = find.byKey(const ValueKey('read-next'));
  Finder big(String text) => find.byWidgetPredicate(
    (w) => w is RichText && w.text.toPlainText() == text,
  );

  Future<void> open(
    WidgetTester tester, {
    FakeSpeaker? speaker,
    String? scene,
    String? block,
    ValueChanged<String>? onOpenBlock,
    ScriptSource? source,
  }) async {
    setDevice(tester, const Size(1000, 900));
    editor = MemoryScriptEditor(source ?? readPlay(busPlay));
    clock = DateTime(2026, 12, 23, 19);
    await tester.pumpWidget(
      stageApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => ReadThroughScreen(
                  editor: editor,
                  fromSceneId: scene,
                  fromBlockId: block,
                  onOpenBlock: onOpenBlock,
                  speaker: speaker ?? FakeSpeaker(const []),
                  now: () => clock,
                ),
              ),
            ),
            child: const Text('Los'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Los'));
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
  }

  testWidgets('it begins where asked and goes on by key and tap', (
    tester,
  ) async {
    await open(tester, scene: 's4');
    expect(find.text('SZENE 4'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(find.text('KIND'), findsOneWidget);
    expect(big('Suchen Sie den hier?'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(find.text('BUSFAHRER'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(find.text('KIND'), findsOneWidget);
    // Anywhere on the page, too.
    await tester.tapAt(const Offset(500, 700));
    await tester.pump();
    expect(find.text('BUSFAHRER'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Los'), findsOneWidget);
    await close(tester);
  });

  testWidgets('it measures and compares with the estimate', (tester) async {
    await open(tester, scene: 's4');
    await tester.tap(next);
    await tester.pump();
    clock = clock.add(const Duration(seconds: 75));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1:15'), findsOneWidget);
    // Held, the time stands still.
    await tester.tap(find.byTooltip('Zeit anhalten'));
    await tester.pump();
    clock = clock.add(const Duration(minutes: 9));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1:15'), findsOneWidget);
    await tester.tap(find.byTooltip('Zeit laufen lassen'));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(find.textContaining('Geschafft'), findsOneWidget);
    expect(find.text('Zusammen'), findsOneWidget);
    expect(find.text('1:15'), findsWidgets);
    await close(tester);
  });

  testWidgets('voices differ by role, directions have their own', (
    tester,
  ) async {
    final speaker = FakeSpeaker(const [anna, jonas, viktor]);
    await open(tester, speaker: speaker);
    expect(speaker.said, isEmpty);
    await tester.tap(run);
    await tester.pump();
    while (speaker.said.length < 6) {
      speaker.finish();
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(speaker.said.map((s) => s.text), [
      'Szene 1. Der Aushang',
      'MARTA steht auf einem Stuhl und hängt einen Zettel an die Wand.',
      'Fällst du da gleich runter oder soll ich noch kurz warten?',
      'Halt lieber den Stuhl fest.',
      'sie schwankt',
      'Und lies vor, was draufsteht.',
    ]);
    final voices = [for (final s in speaker.said) (s.voice, s.pitch)];
    // Narrator, PAUL and MARTA.
    expect({voices[0], voices[1], voices[4]}, {('Anna', 1.0)});
    expect(voices[3], voices[5]);
    expect({voices[0], voices[2], voices[3]}, hasLength(3));

    // Stopping falls silent at once.
    final stops = speaker.stops;
    await tester.tap(run);
    await tester.pump();
    expect(speaker.stops, greaterThan(stops));
    await tester.pump(const Duration(minutes: 5));
    expect(speaker.said, hasLength(6));
    await close(tester);
  });

  testWidgets('without directions they are only shown', (tester) async {
    ReadingSetup.of('bus').directions = false;
    final speaker = FakeSpeaker(const [anna]);
    await open(tester, speaker: speaker);
    await tester.tap(run);
    await tester.pump(const Duration(milliseconds: 400));
    while (speaker.said.length < 3) {
      speaker.finish();
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(speaker.said.map((s) => s.text), [
      'Fällst du da gleich runter oder soll ich noch kurz warten?',
      'Halt lieber den Stuhl fest. Und lies vor, was draufsteht.',
      startsWith('„Samstag, 18 Uhr: Fahrt ins Blaue.'),
    ]);
    await close(tester);
  });

  testWidgets('it waits where somebody reads', (tester) async {
    ReadingSetup.of('bus').mine.add('PAUL');
    final speaker = FakeSpeaker(const [anna, jonas]);
    await open(tester, speaker: speaker, block: 'b2');
    await tester.tap(run);
    await tester.pump();
    speaker.finish();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Du bist dran'), findsOneWidget);
    await tester.pump(const Duration(minutes: 2));
    expect(speaker.said, hasLength(1));
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(find.text('Du bist dran'), findsNothing);
    expect(speaker.said.last.text, 'Halt lieber den Stuhl fest.');
    await close(tester);
  });

  testWidgets('without a voice of the device it says so and goes on silently', (
    tester,
  ) async {
    final speaker = FakeSpeaker(const []);
    await open(tester, speaker: speaker);
    expect(find.text('Von selbst weiter'), findsOneWidget);
    await tester.tap(run);
    await tester.pump();
    expect(find.textContaining('keine eigene deutsche Stimme'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('MARTA steht auf'), findsOneWidget);
    expect(find.text('SZENE 1'), findsNothing);
    expect(speaker.said, isEmpty);
    await close(tester);
  });

  testWidgets('a device that refuses to read does not stop the reading', (
    tester,
  ) async {
    final speaker = FakeSpeaker(const [anna]);
    await open(tester, speaker: speaker);
    await tester.tap(run);
    await tester.pump();
    speaker.finish(false);
    await tester.pump();
    expect(find.textContaining('hat nicht geklappt'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('SZENE 1'), findsNothing);
    expect(speaker.said, hasLength(1));
    await close(tester);
  });

  testWidgets('it stays with its line while others write', (tester) async {
    String? opened;
    await open(tester, block: 'b4', onOpenBlock: (id) => opened = id);
    editor.insertBlock(
      sceneId: 's1',
      after: 'b2',
      kind: BlockKind.dialogue,
      roles: const ['WIRT'],
      text: 'Vorsicht!',
    );
    editor.updateBlock('b4', text: 'Halt den Stuhl.');
    await tester.pump(const Duration(seconds: 1));
    expect(big('Halt den Stuhl.'), findsOneWidget);
    await tester.tap(find.byTooltip('Im Manuskript zeigen'));
    await tester.pumpAndSettle();
    expect(opened, 'b4');
    await close(tester);
  });

  testWidgets('voices are chosen per role and tried out', (tester) async {
    final speaker = FakeSpeaker(const [anna, jonas, viktor]);
    await open(tester, speaker: speaker);
    await tester.tap(find.byTooltip('Stimmen und Einstellungen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Stimme für PAUL'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Viktor, tief').last);
    await tester.pumpAndSettle();
    expect(speaker.said.single.voice, 'Viktor');
    expect(speaker.said.single.pitch, .75);
    final setup = ReadingSetup.of('bus');
    expect(
      setup.voiceOf('PAUL', editor.source.roles, 3),
      const RoleVoice(2, pitch: .75),
    );
    await tester.tap(find.byTooltip('Stimme für MARTA'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lese ich selbst'));
    await tester.pumpAndSettle();
    expect(setup.mine, {'MARTA'});
    await close(tester);
  });

  testWidgets('an empty play says what is missing', (tester) async {
    await open(tester, source: readPlay('# 1 | Anfang | | | '));
    expect(find.text('Noch nichts zu lesen'), findsOneWidget);
    await close(tester);
  });
}
