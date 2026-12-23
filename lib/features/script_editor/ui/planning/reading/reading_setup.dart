import 'package:flutter/foundation.dart';

import '../../../domain/planning/read_through.dart';
import '../../../domain/script_source.dart';
import 'script_speaker.dart';

/// How a read-through goes. Kept per play while the app is open.
class ReadingSetup {
  ReadingSetup._();
  static final _kept = <String, ReadingSetup>{};
  factory ReadingSetup.of(String productionId) =>
      _kept[productionId] ??= ReadingSetup._();

  @visibleForTesting
  static void forgetAll() => _kept.clear();

  /// Directions are read as well, not only shown above the line.
  bool directions = true;

  /// Read aloud, where the device has a voice for it.
  bool aloud = true;
  double speed = 1;

  /// Roles the readers speak themselves: the voice is silent there and the
  /// reading waits.
  final mine = <String>{};

  /// Voices picked by hand, by role id; [narrator] is the one for directions.
  final voices = <String, RoleVoice>{};
  static const narrator = '';

  /// The voice of [roleId]. The narrator has the first one to itself as long
  /// as there are enough.
  RoleVoice voiceOf(String roleId, List<SourceRole> roles, int voices) {
    final picked = this.voices[roleId];
    if (picked != null && picked.voice < voices) return picked;
    if (roleId == narrator || voices < 3) {
      final index = roles.indexWhere((r) => r.id == roleId) + 1;
      return voiceFor(index, voices);
    }
    final own = voiceFor(roles.indexWhere((r) => r.id == roleId), voices - 1);
    return RoleVoice(own.voice + 1, pitch: own.pitch, rate: own.rate);
  }
}

/// Reads the parts of a line one after the other.
class LineReader {
  LineReader(this.speaker);
  final ScriptSpeaker speaker;
  int _turn = 0;

  /// [onDone] gets false when the device would not read.
  void read(
    List<({String text, RoleVoice voice})> parts, {
    required double speed,
    required ValueChanged<bool> onDone,
  }) {
    final turn = ++_turn;
    void next(int index) {
      if (turn != _turn) return;
      if (index >= parts.length) return onDone(true);
      final part = parts[index], voices = speaker.voices;
      if (part.voice.voice >= voices.length) return onDone(false);
      speaker.speak(
        part.text,
        voice: voices[part.voice.voice],
        pitch: part.voice.pitch,
        rate: part.voice.rate * speed,
        onDone: (ok) {
          if (turn != _turn) return;
          ok ? next(index + 1) : onDone(false);
        },
      );
    }

    next(0);
  }

  void stop() {
    _turn++;
    speaker.stop();
  }
}
