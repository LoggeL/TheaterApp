import 'package:flutter/foundation.dart';

import 'script_speaker.dart';

/// Outside of browsers nothing is read aloud.
ScriptSpeaker openSpeaker() => _SilentSpeaker();

class _SilentSpeaker extends ScriptSpeaker {
  @override
  bool get supported => false;
  @override
  List<SpeakerVoice> get voices => const [];
  @override
  void speak(
    String text, {
    required SpeakerVoice voice,
    double pitch = 1,
    double rate = 1,
    required ValueChanged<bool> onDone,
  }) => onDone(false);
  @override
  void stop() {}
}
