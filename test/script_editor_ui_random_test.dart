import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:theater_app/app/theme/stage_theme.dart';
import 'package:theater_app/features/script_editor/domain/script_ops.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/ui/desk/line_menu.dart';
import 'package:theater_app/features/script_editor/ui/desk/writing_desk.dart';
import 'package:theater_app/features/script_editor/ui/line_look.dart';
import 'package:theater_app/features/script_editor/ui/manuscript/manuscript_view.dart';
import 'package:theater_app/features/script_editor/ui/workspace/editor_workspace.dart';

import 'probentag_fixture.dart' show loadRoboto, setDevice;
import 'script_editor_session_fixture.dart';
import 'script_editor_ui_keyboard.dart';

/// Writing at random on the real session: with pauses of any length, so that
/// steps are joined, saved and answered in between, with the focus lost and
/// with others writing. What the line shows is always what the script says,
/// the keys never go nowhere, and undo and redo lose nothing.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadRoboto();
  });

  // More of them for a thorough look: --dart-define=courses=400
  const courses = int.fromEnvironment('courses', defaultValue: 8);
  for (var seed = 0; seed < courses; seed++) {
    testWidgets(
      'course $seed',
      (tester) => _Course(tester, seed).run(),
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );
  }
}

/// The parts that must come back; the server trims titles.
String _content(ScriptSource source) => [
  for (final r in source.roles) (r.id, r.name),
  for (final s in source.scenes) (s.id, s.number, s.title.trim()),
  for (final b in source.blocks) (b.id, b.sceneId, b.kind, b.roles, b.text),
].join('\n');

class _Course {
  _Course(this.tester, this.seed)
    : _random = Random(seed),
      _typist = Typist(tester);
  final WidgetTester tester;
  final int seed;
  final Random _random;
  final Typist _typist;

  /// Every other course is written together with somebody else.
  bool get _alone => seed.isEven;
  late final server = ScriptServer(teaPlay(), draft: _random.nextBool());
  late final device = Device(server, 'Ida');

  /// What was done, for the message of a failure.
  final _trail = <String>[];
  String get _story => 'course $seed: ${_trail.join(' | ')}';

  T _any<T>(List<T> of) => of[_random.nextInt(of.length)];

  WritingDesk get _desk =>
      tester.widget<ManuscriptView>(find.byType(ManuscriptView)).desk;

  Future<void> _wait() =>
      tester.pump(Duration(milliseconds: _any([0, 0, 20, 400, 1100, 5200])));

  Future<void> _press(
    LogicalKeyboardKey key, {
    bool control = false,
    bool shift = false,
    bool alt = false,
  }) => _typist.press(
    key,
    control: control,
    shift: shift,
    alt: alt,
    frame: _random.nextInt(3) > 0,
  );
  Future<void> _undo() => _press(LogicalKeyboardKey.keyZ, control: true);
  Future<void> _redo() =>
      _press(LogicalKeyboardKey.keyZ, control: true, shift: true);

  void _check({bool settled = false}) {
    expect(tester.takeException(), isNull, reason: _story);
    final desk = _desk, place = desk.place;
    if (place == null) return;
    if (settled) expect(desk.field.hasFocus, isTrue, reason: _story);
    if (place.part == LinePart.text && desk.menu.value is! KindMenu) {
      expect(desk.block(place.id)?.text, desk.text.line, reason: _story);
    }
  }

  Future<void> run() async {
    setDevice(tester, const Size(1440, 900));
    final session = await tester.open(device);
    await tester.pumpWidget(
      MaterialApp(
        theme: StageTheme.build(Brightness.light),
        home: EditorWorkspace(editor: session, title: 'Tee'),
      ),
    );
    await tester.pumpAndSettle();
    _desk.write(const WritingPlace('b2'));
    await tester.pump();
    final first = _content(session.source);

    for (var i = 0; i < 45; i++) {
      _trail.add('');
      final what = _random.nextInt(_alone ? 12 : 15);
      switch (what) {
        case 0 || 1 || 2 || 3:
          final text = _any([
            ...['Kalt.', ' Und wie.', 'ä é', ' (leise) ', 'x', 'Kalt. '],
            ...['IDA: ', 'OTTO: Ja.', 'NEU: ', 'LICHT: Aus', '/', '/li', '('],
          ]);
          _trail.last = '„$text“';
          for (final char in text.characters) {
            await _typist.type(char, frames: _random.nextBool());
            if (_random.nextInt(6) == 0) await _wait();
          }
        case 4 || 5:
          final (key, control, alt) = _any([
            (LogicalKeyboardKey.enter, false, false),
            (LogicalKeyboardKey.enter, false, false),
            (LogicalKeyboardKey.enter, true, false),
            (LogicalKeyboardKey.enter, false, true),
            (LogicalKeyboardKey.arrowUp, false, false),
            (LogicalKeyboardKey.arrowDown, false, false),
            (LogicalKeyboardKey.home, false, false),
            (LogicalKeyboardKey.tab, false, false),
          ]);
          _trail.last = '${key.keyLabel} $control $alt';
          await _press(key, control: control, alt: alt);
        case 6:
          _trail.last = 'erase';
          for (var n = _random.nextInt(4); n >= 0; n--) {
            await _typist.erase();
          }
        case 7:
          _trail.last = 'focus lost';
          _desk.field.unfocus();
        case 8:
          final id = _any([for (final b in session.source.blocks) b.id]);
          _trail.last = 'click $id';
          _desk.write(WritingPlace(id));
        case 9:
          _trail.last = 'undo';
          await _undo();
        case 10:
          _trail.last = 'redo';
          await _redo();
        case 11 when !session.canRedo:
          final before = _content(session.source);
          final steps = 1 + _random.nextInt(12);
          _trail.last = 'back and forth $steps';
          for (var n = 0; n < steps && session.canUndo; n++) {
            await _undo();
            _check();
            await _wait();
          }
          await _redoAll(() => session.canRedo);
          if (_alone) {
            expect(_content(session.source), before, reason: _story);
          }
        case 12:
          final id = _any([for (final b in server.model.blocks) b.id]);
          _trail.last = 'somebody writes $id';
          server.changeText(id, 'Fremd ${_random.nextInt(100)}.');
        case 13 when server.model.blocks.length > 3:
          final id = _any([for (final b in server.model.blocks) b.id]);
          _trail.last = 'somebody deletes $id';
          server.change([
            BlockDelete([id]),
          ]);
        case 14:
          device.trouble = _any(Trouble.values);
          _trail.last = '${device.trouble}';
      }
      await tester.idle();
      _check();
      await _wait();
      await tester.pump();
      _check(settled: true);
    }

    // All of it back, and all of it again.
    device.trouble = Trouble.none;
    _trail.add('all back');
    await _redoAll(() => session.canRedo);
    final last = _content(session.source);
    for (var n = 0; n < 400 && session.canUndo; n++) {
      await _undo();
      _check();
    }
    expect(session.canUndo, isFalse, reason: _story);
    if (_alone) expect(_content(session.source), first, reason: _story);
    await _redoAll(() => session.canRedo);
    if (_alone) expect(_content(session.source), last, reason: _story);

    // And the others get what is on the page, with the caret still in it.
    await tester.pass(40);
    if (session.conflicts.isEmpty) {
      expect(
        [for (final b in server.model.source.blocks) (b.id, b.text.trim())],
        [for (final b in session.source.blocks) (b.id, b.text.trim())],
        reason: _story,
      );
    }
    await tester.pumpWidget(const SizedBox());
    await tester.close(session);
    await tester.pump(const Duration(seconds: 10));
  }

  Future<void> _redoAll(bool Function() more) async {
    for (var n = 0; n < 400 && more(); n++) {
      await _redo();
      _check();
      if (_random.nextInt(4) == 0) await _wait();
    }
    expect(more(), isFalse, reason: _story);
  }
}
