import 'package:flutter_test/flutter_test.dart';

/// Real time after which a condition counts as never coming true. Only a
/// broken test waits this long, so it may be far more than a busy machine
/// needs.
const _patience = Duration(seconds: 25);

/// Waits until [done]: for work in real time (a file, a picture decoded),
/// however long the machine takes for it. A fixed wait is too short under
/// load and too long otherwise. Fails naming [what] when it never comes.
Future<void> until(bool Function() done, String what) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > _patience) fail('Nicht eingetreten: $what');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

/// [until] in a widget test. Draws a picture after each look, [frame] after
/// the last one: what waits for the test's own clock goes on only with it.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() done,
  String what, {
  Duration frame = Duration.zero,
}) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > _patience) fail('Nicht eingetreten: $what');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(frame);
  }
}
