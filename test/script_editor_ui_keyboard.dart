import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Types like a browser or a phone: it holds the text of the field itself and
/// sends the whole new value for every character. What the app sets in
/// between it takes over.
class Typist {
  Typist(this.tester);
  final WidgetTester tester;
  int _read = 0;
  TextEditingValue value = TextEditingValue.empty;

  void _sync() {
    final log = tester.testTextInput.log;
    if (_read > log.length) _read = 0;
    for (final call in log.skip(_read)) {
      if (call.method == 'TextInput.setEditingState') {
        value = TextEditingValue.fromJSON(
          (call.arguments as Map).cast<String, dynamic>(),
        );
      }
    }
    _read = log.length;
  }

  /// The field holds [next] from now on.
  Future<void> send(TextEditingValue next) async {
    _sync();
    value = next;
    tester.testTextInput.updateEditingValue(next);
    // Every event of a browser is a task of its own.
    await tester.idle();
    _sync();
  }

  /// With [frames] false all of it arrives before the next frame.
  Future<void> type(String text, {bool frames = true}) async {
    for (final char in text.characters) {
      _sync();
      final TextSelection(:start, :end) = value.selection;
      await send(
        TextEditingValue(
          text: value.text.replaceRange(start, end, char),
          selection: TextSelection.collapsed(offset: start + char.length),
        ),
      );
      if (frames) await tester.pump();
    }
    if (frames) await tester.pump();
  }

  /// Backspace of a keyboard on the screen, which sends no key.
  Future<void> erase() async {
    _sync();
    final TextSelection(:start, :end) = value.selection;
    final from = start == end ? (start > 0 ? start - 1 : 0) : start;
    await send(
      TextEditingValue(
        text: value.text.replaceRange(from, end, ''),
        selection: TextSelection.collapsed(offset: from),
      ),
    );
    await tester.pump();
  }

  Future<void> press(
    LogicalKeyboardKey key, {
    bool shift = false,
    bool alt = false,
    bool control = false,
    bool frame = true,
  }) async {
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.idle();
    if (frame) await tester.pump();
  }
}
