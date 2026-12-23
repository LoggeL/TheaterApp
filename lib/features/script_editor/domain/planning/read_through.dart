import '../script_source.dart';
import 'script_timeline.dart';

/// One stop of a read-through: the beginning of a scene, a spoken line or a
/// direction that is read as well.
class ReadStep {
  const ReadStep({required this.scene, this.block, this.directions = const []});
  final SourceScene scene;

  /// Null at the beginning of a scene.
  final SourceBlock? block;

  /// Directions right before the line that are only shown, not read.
  final List<SourceBlock> directions;

  bool get isHeading => block == null;
  Duration get estimate =>
      block == null ? Duration.zero : estimatedTime(block!);
}

/// The way through the play. With [directions] they are stops of their own,
/// otherwise they stand above the line that follows them.
List<ReadStep> readSteps(ScriptSource played, {bool directions = true}) {
  final blocks = <String, List<SourceBlock>>{};
  for (final block in played.blocks) {
    if (block.text.trim().isEmpty) continue;
    if (block.kind == BlockKind.dialogue || block.kind == BlockKind.direction) {
      (blocks[block.sceneId] ??= []).add(block);
    }
  }
  final steps = <ReadStep>[];
  for (final scene in played.scenes) {
    final lines = blocks[scene.id];
    if (lines == null) continue;
    steps.add(ReadStep(scene: scene));
    var waiting = <SourceBlock>[];
    for (final block in lines) {
      if (!directions && block.kind == BlockKind.direction) {
        waiting.add(block);
        continue;
      }
      steps.add(ReadStep(scene: scene, block: block, directions: waiting));
      waiting = [];
    }
    // What follows the last line still belongs to the scene.
    if (waiting.isNotEmpty) {
      steps.add(
        ReadStep(
          scene: scene,
          block: waiting.last,
          directions: waiting.sublist(0, waiting.length - 1),
        ),
      );
    }
  }
  return steps;
}

/// Where to begin: at a line, else at a scene, else at the start. A line
/// that is no stop itself (a cue) leads to the next one in its scene.
int firstStep(
  List<ReadStep> steps,
  ScriptSource played, {
  String? sceneId,
  String? blockId,
}) {
  if (blockId != null) {
    final from = played.blocks.indexWhere((b) => b.id == blockId);
    if (from >= 0) {
      final scene = played.blocks[from].sceneId;
      final following = {
        for (final b in played.blocks.skip(from))
          if (b.sceneId == scene) b.id,
      };
      final index = steps.indexWhere(
        (s) =>
            following.contains(s.block?.id) ||
            s.directions.any((d) => following.contains(d.id)),
      );
      if (index >= 0) return index;
      sceneId ??= scene;
    }
  }
  if (sceneId == null) return 0;
  final index = steps.indexWhere((s) => s.scene.id == sceneId);
  return index < 0 ? 0 : index;
}

/// Measures how long the reading took, scene by scene. Pauses do not count.
class ReadingClock {
  ReadingClock(this._now);
  final DateTime Function() _now;
  final _times = <String, Duration>{};
  final _estimates = <String, Duration>{};
  final _read = <String>{};
  String? _scene;
  DateTime? _since;

  bool get running => _since != null;

  void start(String sceneId) {
    _take();
    _scene = sceneId;
    _since = _now();
  }

  void pause() {
    _take();
    _since = null;
  }

  /// The reading moved on to [sceneId].
  void enter(String sceneId) {
    if (_scene == sceneId) return;
    if (running) {
      start(sceneId);
    } else {
      _scene = sceneId;
    }
  }

  /// [step] has been read while the clock ran; only the first time counts.
  void finished(ReadStep step) {
    if (!running || step.block == null || !_read.add(step.block!.id)) return;
    _estimates[step.scene.id] =
        (_estimates[step.scene.id] ?? Duration.zero) + step.estimate;
  }

  void _take() {
    final since = _since, scene = _scene;
    if (since == null || scene == null) return;
    _times[scene] = (_times[scene] ?? Duration.zero) + _now().difference(since);
    _since = _now();
  }

  Duration timeOf(String sceneId) =>
      (_times[sceneId] ?? Duration.zero) +
      (_scene == sceneId && _since != null
          ? _now().difference(_since!)
          : Duration.zero);

  /// Estimated for exactly what was read in [sceneId].
  Duration estimateOf(String sceneId) => _estimates[sceneId] ?? Duration.zero;

  Duration get total => {
    ..._times.keys,
    ?_scene,
  }.fold(Duration.zero, (sum, id) => sum + timeOf(id));
  Duration get estimate =>
      _estimates.values.fold(Duration.zero, (sum, time) => sum + time);

  /// [length] at the pace of this reading; null as long as too little was
  /// read to tell.
  Duration? projected(Duration length) {
    final estimate = this.estimate;
    if (estimate < const Duration(minutes: 1)) return null;
    return length * (total.inMilliseconds / estimate.inMilliseconds);
  }
}

/// A piece of a line to be read aloud; [aside] when it is a direction.
class SpokenPart {
  const SpokenPart(this.text, {this.aside = false});
  final String text;
  final bool aside;

  @override
  bool operator ==(Object other) =>
      other is SpokenPart && other.text == text && other.aside == aside;
  @override
  int get hashCode => Object.hash(text, aside);
  @override
  String toString() => aside ? '($text)' : text;
}

final _aside = RegExp(r'\(([^()]*)\)|\[([^\[\]]*)\]');
final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// What of [block] is read aloud. Directions in parentheses are left out
/// unless [directions] are read as well.
List<SpokenPart> spokenParts(SourceBlock block, {bool directions = false}) {
  if (block.kind != BlockKind.dialogue) {
    final text = block.text.replaceAll(RegExp(r'[()\[\]]'), ' ').trim();
    return [if (_letter.hasMatch(text)) SpokenPart(text, aside: true)];
  }
  final parts = <SpokenPart>[];
  void add(String text, {bool aside = false}) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (_letter.hasMatch(clean)) parts.add(SpokenPart(clean, aside: aside));
  }

  var from = 0;
  final spoken = StringBuffer();
  for (final match in _aside.allMatches(block.text)) {
    spoken.write(block.text.substring(from, match.start));
    if (directions) {
      add('$spoken');
      spoken.clear();
      add(match.group(1) ?? match.group(2) ?? '', aside: true);
    } else {
      spoken.write(' ');
    }
    from = match.end;
  }
  spoken.write(block.text.substring(from));
  add('$spoken');
  return parts;
}

/// How a role sounds: one of the voices of the device, higher or lower,
/// faster or slower.
class RoleVoice {
  const RoleVoice(this.voice, {this.pitch = 1, this.rate = 1});
  final int voice;
  final double pitch, rate;

  @override
  bool operator ==(Object other) =>
      other is RoleVoice &&
      other.voice == voice &&
      other.pitch == pitch &&
      other.rate == rate;
  @override
  int get hashCode => Object.hash(voice, pitch, rate);
}

/// The [index]th role's voice out of [voices]: first every voice as it is,
/// then the same ones lower and higher, so that neighbours never sound alike.
RoleVoice voiceFor(int index, int voices) {
  const variants = [
    (pitch: 1.0, rate: 1.0),
    (pitch: .75, rate: .95),
    (pitch: 1.3, rate: 1.05),
    (pitch: .55, rate: 1.05),
    (pitch: 1.6, rate: .95),
  ];
  final variant = variants[(index ~/ voices) % variants.length];
  return RoleVoice(index % voices, pitch: variant.pitch, rate: variant.rate);
}
