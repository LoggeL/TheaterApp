import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/scripts/scripts.dart';

ScriptCue cue(
  String id,
  String scene,
  String kind,
  String text, {
  String role = '',
}) => ScriptCue(
  id: id,
  sceneId: scene,
  ordinal: 0,
  kind: kind,
  role: role,
  text: text,
);

final document = ScriptDocument(
  productionId: 'test',
  revision: '1',
  roles: const [
    ScriptRole(id: 'LENA', name: 'Lena', actor: ' Alex '),
    ScriptRole(id: 'MIRA', name: 'Schwester Mira', actor: 'Sam'),
    ScriptRole(id: 'E1', name: 'Ensemble 1', actor: '  '),
    ScriptRole(id: 'E10', name: 'Ensemble 10'),
  ],
  scenes: const [
    ScriptScene(id: '1', title: 'Mira fehlt', ordinal: 0),
    ScriptScene(id: '2', title: 'Auftritt', ordinal: 1),
    ScriptScene(id: '3', title: 'Zusammen', ordinal: 2),
    ScriptScene(id: '4', title: 'Pause', ordinal: 3, roles: ['MIRA']),
  ],
  cues: [
    cue('title', '1', 'scene', 'MIRA fehlt'),
    cue('mention', '1', 'dialogue', 'Wo ist Mira?', role: 'LENA'),
    cue('other', '1', 'direction', 'Ensemble 10 und Miranda treten auf.'),
    cue('enter', '2', 'direction', 'Mira und ENSEMBLE  1 kommen von rechts.'),
    cue('prop', '2', 'props', 'Koffer', role: 'E10'),
    cue('job', '2', 'technical', 'LENA öffnet den Vorhang.'),
    cue('before', '3', 'direction', 'Lena und Mira tanzen.'),
    ScriptCue.fromJson({
      'id': 'duet',
      'sceneId': '3',
      'category': 'dialogue',
      'role': 'LENA & MIRA',
      'roles': ['LENA', 'MIRA'],
      'text': 'Guten Abend!',
    }),
    cue('empty', '4', 'dialogue', ' ', role: 'E10'),
  ],
);

void main() {
  test('each speaker gets their own actor without changing the script', () {
    final cast = ReaderCast(document, {});
    final duet = document.cues.firstWhere((c) => c.id == 'duet');
    expect(cast.speakerLabel(duet), 'LENA (Alex) & MIRA (Sam)');
    expect(duet.role, 'LENA & MIRA');
    for (final role in ['E1', 'UNKNOWN', '']) {
      expect(
        cast.speakerLabel(cue('x', '1', 'dialogue', 'Hi', role: role)),
        role,
      );
    }
    expect(
      cast.speakerLabel(cue('x', '1', 'lighting', 'Licht', role: 'LENA')),
      'LENA',
    );
    expect(cast.lineCount('2'), isNull);
  });

  test('a stage direction counts, a spoken mention and a summary do not', () {
    final cast = ReaderCast(document, {'mira'});
    expect(cast.lineCount('1'), isNull);
    expect(cast.lineCount('2'), 0);
    expect(cast.lineCount('3'), 1);
    expect(cast.lineCount('4'), 0);
    expect(cast.silentCueIds, {'enter'});
    expect(cast.ownsLine(document.cues[3]), isFalse);
    expect(ReaderCast(document, {'MIRA', 'LENA'}).lineCount('3'), 1);
    expect(ReaderCast(document, {'LENA'}).silentCueIds, {'job'});
  });

  test('numbered roles, prop assignments and empty dialogue stay distinct', () {
    final one = ReaderCast(document, {'E1'});
    expect(one.silentCueIds, {'enter'});
    final ten = ReaderCast(document, {'E10'});
    expect(ten.silentCueIds, {'other', 'prop', 'empty'});
    expect(ten.ownsLine(document.cues.last), isFalse);
  });

  test('Meine Texte includes silent actions, respecting hidden directions', () {
    final cast = ReaderCast(document, {'MIRA'});
    final cues = visibleScriptCues(
      document,
      role: 'MIRA',
      mode: 'actor',
      contextLines: 0,
    );
    expect(cues.map((c) => c.id), ['enter', 'duet']);
    final filtered = visibleScriptCues(
      document,
      role: 'MIRA',
      mode: 'actor',
      contextLines: 0,
      showDirections: false,
    );
    final entries = readerEntries(
      document,
      filtered,
      keepHeadings: document.scenes.where((s) => cast.isSilent(s.id)),
    );
    expect(entries.map((e) => e.scene?.id ?? e.cue!.id), [
      '2',
      '3',
      'duet',
      '4',
    ]);
  });
}
