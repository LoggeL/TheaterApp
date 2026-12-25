import 'cue_category.dart';
import 'reader_entries.dart';
import 'script_document.dart';

/// The categories the crew gets cues of, as the lists offer them. What the
/// app works out itself counts apart, so that it never moves the numbers of
/// what the author wrote.
const cueKinds = [
  'lighting',
  'audio',
  'technical',
  'props',
  'microphone',
  'autoMicrophone',
];

/// What stands in front of the number of a cue: 'Licht', 'Ton'.
String cueKindLabel(String kind) => switch (kind) {
  'audio' => 'Ton',
  'autoMicrophone' => 'Auto-Mikro',
  _ => cueCategoryInfo(kind).label,
};

final _inBrackets = RegExp(r'\([^()]*\)|\[[^\[\]]*\]');
final _gaps = RegExp(r'\s+');
final _sentenceEnd = RegExp(r'[.!?…:][»“”"‘’]*$');

/// The last words of [text] to wait for: the end of a longer line, from the
/// beginning of its last sentence if that is not far.
String cueWords(String text, {int words = 10}) {
  final whole = text.replaceAll(_gaps, ' ').trim();
  final spoken = whole
      .replaceAll(_inBrackets, ' ')
      .replaceAll(_gaps, ' ')
      .trim();
  // Nothing but how it is said: then that is all there is to wait for.
  final flat = spoken.isEmpty ? whole : spoken;
  final all = flat.split(' ');
  if (all.length <= words + 2) return flat;
  var start = all.length - words;
  for (var i = start; i <= all.length - 4; i++) {
    if (_sentenceEnd.hasMatch(all[i - 1])) {
      start = i;
      break;
    }
  }
  return '… ${all.sublist(start).join(' ')}';
}

/// What the crew waits for: the last words before a cue and who speaks them,
/// or a direction, which is something to see.
class CueSignal {
  const CueSignal(this.words, {this.speaker = '', this.isDirection = false});
  final String words, speaker;
  final bool isDirection;

  /// Where nothing comes before.
  static const none = 'Am Anfang der Szene';
}

/// One cue for the crew.
class CueEntry {
  const CueEntry({
    required this.id,
    required this.kind,
    required this.number,
    required this.text,
    this.after,
  });

  /// Of the line in the script.
  final String id;

  /// One of [cueKinds].
  final String kind;

  /// Counts the cues of this [kind] through the whole script. It is worked
  /// out anew for every version and stored nowhere.
  final int number;
  final String text;

  /// Null at the beginning of a scene.
  final CueSignal? after;

  /// 'Licht 12'.
  String get name => '${cueKindLabel(kind)} $number';
}

/// The cues of one scene.
class CueScene {
  const CueScene({
    required this.id,
    this.number = '',
    this.title = '',
    this.setting = '',
    required this.cues,
  });
  final String id, number, title, setting;
  final List<CueEntry> cues;

  String get label => number.isEmpty ? 'Szene' : 'Szene $number';

  /// 'Szene 3 · Der Streit'.
  String get name => title.isEmpty ? label : '$label · $title';
}

/// One line of a script as the cue list reads it, whichever script it is.
typedef CueLine = ({
  String id,
  String sceneId,
  String kind,
  String text,
  String speaker,
  String microphone,
});

/// The cues in [lines], which come in playing order, scene by scene; scenes
/// without any are left out. [sceneOf] names a scene, with an empty list.
List<CueScene> listCues(
  Iterable<CueLine> lines,
  CueScene Function(String sceneId) sceneOf,
) {
  final counts = <String, int>{}, scenes = <CueScene>[];
  String? sceneId;
  CueSignal? after;
  for (final line in lines) {
    final text = line.text.trim();
    if (text.isEmpty) continue;
    if (line.sceneId != sceneId) {
      sceneId = line.sceneId;
      after = null;
    }
    if (!cueKinds.contains(line.kind)) {
      after = CueSignal(
        cueWords(text),
        speaker: line.speaker,
        isDirection: line.kind == 'direction',
      );
      continue;
    }
    if (scenes.lastOrNull?.id != sceneId) {
      final CueScene(:id, :number, :title, :setting) = sceneOf(line.sceneId);
      scenes.add(
        CueScene(
          id: id,
          number: number,
          title: title,
          setting: setting,
          cues: [],
        ),
      );
    }
    scenes.last.cues.add(
      CueEntry(
        id: line.id,
        kind: line.kind,
        number: counts.update(line.kind, (n) => n + 1, ifAbsent: () => 1),
        text: [text, ?microphoneLabel(line.microphone)].join(' · '),
        after: after,
      ),
    );
  }
  return scenes;
}

/// [scenes] with the cues of [kinds] only, null for all. They keep their
/// numbers.
List<CueScene> cuesOfKinds(List<CueScene> scenes, Set<String>? kinds) =>
    kinds == null
    ? scenes
    : [
        for (final scene in scenes)
          if (scene.cues.where((cue) => kinds.contains(cue.kind)).toList()
              case final cues when cues.isNotEmpty)
            CueScene(
              id: scene.id,
              number: scene.number,
              title: scene.title,
              setting: scene.setting,
              cues: cues,
            ),
      ];

/// Whether somebody wrote a cue into [document]; the ones for microphones
/// that the app works out itself are in every play.
bool hasWrittenCues(ScriptDocument document) =>
    document.cues.any((cue) => cue.isTechnical && !cue.isAutoMic);

/// The cues of [document], from nothing but what it holds: whoever has only
/// some of the scenes gets their cues, numbered as if there were no others.
/// Without [automatic] those are left out that the app works out itself.
List<CueScene> documentCues(ScriptDocument document, {bool automatic = true}) =>
    listCues(
      [
        for (final cue in document.cues)
          if (isReadableCue(cue) && (automatic || !cue.isAutoMic))
            (
              id: cue.id,
              sceneId: cue.sceneId,
              kind: cueCategory(cue),
              // A name alone does not say what happens to the microphone.
              text: cue.isAutoMic && cue.micCueType.isNotEmpty
                  ? '${cue.micCueType}: ${cue.text}'
                  : cue.text,
              speaker: cue.kind == 'dialogue' ? cue.role : '',
              microphone: cue.microphone,
            ),
      ],
      (sceneId) {
        final scene = sceneOf(document, sceneId);
        final number = scene.shownNumber == '–' ? '' : scene.shownNumber;
        final named = CueScene(id: sceneId, number: number, cues: const []);
        // Untitled scenes are called by their number.
        return scene.title == named.label || scene.title == 'Szene'
            ? named
            : CueScene(
                id: sceneId,
                number: number,
                title: scene.title,
                cues: const [],
              );
      },
    );
