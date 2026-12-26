import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/state/scene_structure.dart';

import 'script_editor_ui_memory.dart';

/// The lake play whose second scene is written freely: `s2`, [kitchenText].
MemoryEditor freeEditor({String text = kitchenText}) =>
    MemoryEditor(lakeSource())..updateScene('s2', draft: text);

/// Everything in it is invented.
const kitchenText = '''
Die Küche, noch halb dunkel. Auf dem Herd pfeift ein Kessel, den niemand hört.

CLARA: Wer hat die ganze Milch getrunken?

Benno zeigt auf den leeren Napf. Der Hund war es, sagt er.

CLARA: Wir haben keinen Hund.

Tante Lotte: Seit gestern schon. Er schläft in der Badewanne und hört auf den Namen Kapitän, jedenfalls wenn er will.

Eine Tür fällt zu.

Benni: Ich habe nichts gesagt.

Tante Lotte: Dann sag es jetzt.

Benni: Er war so nass. Und er hat mich angesehen.

Clara setzt sich. Sie lacht, obwohl sie nicht will.

CLARA: Und wer geht mit ihm raus?

Alle sehen zu Anna.

ANNA: Ich bin nur zu Besuch.''';

/// [written] is the name as it stands in the text.
StructuredLine says(
  String role,
  String text, {
  String? written,
  bool unclear = false,
}) => StructuredLine(
  kind: BlockKind.dialogue,
  role: role,
  text: text,
  label: (
    kind: BlockKind.dialogue,
    name: role,
    said: text,
    written: '${written ?? role}: $text',
  ),
  unclear: unclear,
);
StructuredLine does(String text, {bool unclear = false}) =>
    StructuredLine(kind: BlockKind.direction, text: text, unclear: unclear);

/// What Codex makes of [kitchenText].
final kitchenPlan = StructurePlan(
  lines: [
    does(
      'Die Küche, noch halb dunkel. Auf dem Herd pfeift ein Kessel, den '
      'niemand hört.',
    ),
    says('CLARA', 'Wer hat die ganze Milch getrunken?'),
    does(
      'Benno zeigt auf den leeren Napf. Der Hund war es, sagt er.',
      unclear: true,
    ),
    says('CLARA', 'Wir haben keinen Hund.'),
    says(
      'TANTE LOTTE',
      'Seit gestern schon. Er schläft in der Badewanne und hört auf den Namen '
          'Kapitän, jedenfalls wenn er will.',
      written: 'Tante Lotte',
    ),
    does('Eine Tür fällt zu.'),
    says('BENNI', 'Ich habe nichts gesagt.', written: 'Benni', unclear: true),
    says('TANTE LOTTE', 'Dann sag es jetzt.', written: 'Tante Lotte'),
    says(
      'BENNI',
      'Er war so nass. Und er hat mich angesehen.',
      written: 'Benni',
    ),
    does('Clara setzt sich. Sie lacht, obwohl sie nicht will.'),
    says('CLARA', 'Und wer geht mit ihm raus?'),
    does('Alle sehen zu Anna.'),
    says('ANNA', 'Ich bin nur zu Besuch.'),
  ],
  newRoles: const ['TANTE LOTTE', 'BENNI'],
);

/// A long scene of [count] lines, as text and as the lines it becomes. Every
/// ninth is a direction, and [unclear] are worth a look.
({String text, StructurePlan plan}) longScene(
  int count, {
  Set<int> unclear = const {},
}) {
  const names = ['ANNA', 'BENNO', 'CLARA'];
  const said = [
    'Noch einer.',
    'Du zählst schon wieder falsch, und du weißt es genau.',
    'Dann zähl du doch. Ich habe mit den Steinen angefangen, bevor du wach '
        'warst, und ich höre erst auf, wenn der See voll ist.',
    'Das dauert.',
  ];
  final lines = [
    for (var i = 0; i < count; i++)
      i % 9 == 4
          ? does(
              'Sie schweigen zum ${i ~/ 9 + 1}. Mal.',
              unclear: unclear.contains(i),
            )
          : says(
              names[i % 3],
              '${said[i % 4]} (${i + 1})',
              unclear: unclear.contains(i),
            ),
  ];
  return (
    text: [
      for (final line in lines)
        line.role == null ? line.text : '${line.role}: ${line.text}',
    ].join('\n\n'),
    plan: StructurePlan(lines: lines, sure: unclear.isEmpty),
  );
}

/// Codex as the tests need it: it answers when they say so.
class FakeStructure extends SceneStructure {
  FakeStructure(super.controller, super.editor);

  @override
  bool allowed = true;
  @override
  bool available = true;

  /// Every text that was sent, and the scenes that were called off.
  final sent = <String>[];
  final cancelled = <String>[];

  /// Until the server has taken it.
  Future<void> taken = Future.value();
  final _runs = <String, StructureRun>{};

  @override
  StructureRun? run(String sceneId) => _runs[sceneId];

  @override
  bool isOutdated(String sceneId) {
    final run = _runs[sceneId];
    return run != null && run.text != editor.draft(sceneId).value;
  }

  @override
  Future<void> start(String sceneId, String text) async {
    sent.add(text);
    _runs[sceneId] = StructureRun(sceneId: sceneId, text: text);
    notifyListeners();
    await taken;
  }

  void finish(String sceneId, StructurePlan plan) {
    _runs[sceneId] = StructureRun(
      sceneId: sceneId,
      text: _runs[sceneId]!.text,
      state: StructureState.done,
      plan: plan,
    );
    notifyListeners();
  }

  void fail(String sceneId, StructureFailure reason) {
    _runs[sceneId] = StructureRun(
      sceneId: sceneId,
      text: _runs[sceneId]?.text ?? editor.draft(sceneId).value,
      state: StructureState.failed,
      reason: reason,
    );
    notifyListeners();
  }

  @override
  void cancel(String sceneId) {
    if (_runs.remove(sceneId) == null) return;
    cancelled.add(sceneId);
    notifyListeners();
  }
}
