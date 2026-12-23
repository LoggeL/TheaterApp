import '../script_source.dart';
import '../script_statistics.dart';

final _words = Expando<int>();

/// The spoken words of [block], counted once.
int wordsOf(SourceBlock block) => block.kind == BlockKind.dialogue
    ? _words[block] ??= spokenWords(block.text)
    : 0;

/// How long [block] takes on stage, by the estimate of [ScriptStatistics].
Duration estimatedTime(SourceBlock block) => switch (block.kind) {
  BlockKind.dialogue =>
    Duration(
          milliseconds:
              wordsOf(block) * 60000 ~/ ScriptStatistics.wordsPerMinute,
        ) +
        ScriptStatistics.pausePerLine,
  BlockKind.direction => ScriptStatistics.perDirection,
  _ => Duration.zero,
};

/// When every line begins, counted from the start of the play.
class ScriptTimeline {
  ScriptTimeline._(this._starts, this._ends, this.total);

  factory ScriptTimeline.of(ScriptSource source) {
    final starts = <String, Duration>{}, ends = <String, Duration>{};
    var time = Duration.zero;
    for (final block in source.blocks) {
      starts[block.id] = time;
      time += estimatedTime(block);
      ends[block.id] = time;
    }
    return ScriptTimeline._(starts, ends, time);
  }
  final Map<String, Duration> _starts, _ends;
  final Duration total;

  Duration startOf(String blockId) => _starts[blockId] ?? Duration.zero;
  Duration endOf(String blockId) => _ends[blockId] ?? Duration.zero;
}

/// A playing time in words: 'unter 1 Min.', '12 Min.', '1 Std. 5 Min.'.
String playingTime(Duration time) {
  final minutes = (time.inSeconds / 60).round();
  if (minutes < 1) return 'unter 1 Min.';
  if (minutes < 60) return '$minutes Min.';
  final rest = minutes % 60;
  return '${minutes ~/ 60} Std.${rest == 0 ? '' : ' $rest Min.'}';
}

/// [playingTime] as an estimate: 'etwa 12 Min.', but 'unter 1 Min.'.
String aboutTime(Duration time) {
  final text = playingTime(time);
  return text.startsWith('unter') ? text : 'etwa $text';
}

/// A short time to the second: '45 Sek.', '1:20 Min.'.
String shortTime(Duration time) {
  final seconds = time.inSeconds;
  return seconds < 60
      ? '$seconds Sek.'
      : '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')} Min.';
}

/// A running clock: '4:05', '1:02:09'.
String clockTime(Duration time) {
  String two(int value) => '$value'.padLeft(2, '0');
  final hours = time.inHours, minutes = time.inMinutes % 60;
  final seconds = two(time.inSeconds % 60);
  return hours > 0 ? '$hours:${two(minutes)}:$seconds' : '$minutes:$seconds';
}
