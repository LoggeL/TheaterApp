import 'package:flutter/foundation.dart';

import 'script_speaker_stub.dart'
    if (dart.library.js_interop) 'script_speaker_web.dart'
    as platform;

/// A German voice that runs on this device.
@immutable
class SpeakerVoice {
  const SpeakerVoice({required this.id, required this.name});
  final String id, name;

  @override
  bool operator ==(Object other) => other is SpeakerVoice && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

/// Reads text aloud with voices that run on the device itself: a browser also
/// offers ones that send the text to a server, and those are never used.
///
/// Listeners hear when [voices] change; browsers load them after the page.
abstract class ScriptSpeaker extends ChangeNotifier {
  ScriptSpeaker();

  /// The one of this platform; only browsers can read aloud.
  factory ScriptSpeaker.ofPlatform() => platform.openSpeaker();

  bool get supported;
  List<SpeakerVoice> get voices;

  /// Reads [text] in place of anything still being read. [onDone] comes when
  /// it is over, with false when the device would not read it, and not at all
  /// after [stop].
  void speak(
    String text, {
    required SpeakerVoice voice,
    double pitch = 1,
    double rate = 1,
    required ValueChanged<bool> onDone,
  });
  void stop();
}
