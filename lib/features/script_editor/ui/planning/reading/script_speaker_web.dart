import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'script_speaker.dart';

ScriptSpeaker openSpeaker() => _BrowserSpeaker();

class _BrowserSpeaker extends ScriptSpeaker {
  _BrowserSpeaker() {
    if (!supported) return;
    _read();
    // As a property: older versions of Safari know no listeners here.
    _synthesis.onvoiceschanged = ((JSAny? _) => _read()).toJS;
  }

  @override
  final bool supported =
      web.window.has('speechSynthesis') &&
      web.window.has('SpeechSynthesisUtterance');

  web.SpeechSynthesis get _synthesis => web.window.speechSynthesis;
  var _local = <SpeakerVoice, web.SpeechSynthesisVoice>{};
  bool _closed = false;

  /// Kept until it is over: browsers drop one nobody holds, and its end is
  /// never told.
  web.SpeechSynthesisUtterance? _current;

  @override
  List<SpeakerVoice> get voices => _local.keys.toList();

  void _read() {
    if (_closed) return;
    final found = <SpeakerVoice, web.SpeechSynthesisVoice>{};
    for (final voice in _synthesis.getVoices().toDart) {
      // Any other voice sends the script to somebody's server.
      if (!voice.localService) continue;
      if (!voice.lang.toLowerCase().startsWith('de')) continue;
      final name = voice.name.split(' (').first.trim();
      found[SpeakerVoice(id: voice.voiceURI, name: name)] = voice;
    }
    if (listEquals(found.keys.toList(), voices)) return;
    _local = found;
    notifyListeners();
  }

  @override
  void speak(
    String text, {
    required SpeakerVoice voice,
    double pitch = 1,
    double rate = 1,
    required ValueChanged<bool> onDone,
  }) {
    stop();
    // Never without a voice: the browser would take its own, which may not
    // be one of the device.
    final local = _local[voice];
    if (local == null) return onDone(false);
    final utterance = web.SpeechSynthesisUtterance(text)
      ..voice = local
      ..lang = local.lang
      ..pitch = pitch
      ..rate = rate;
    void done(bool ok) {
      if (_current != utterance) return;
      _current = null;
      onDone(ok);
    }

    utterance
      ..onend = ((JSAny? _) => done(true)).toJS
      ..onerror = ((JSAny? _) => done(false)).toJS;
    _current = utterance;
    _synthesis.speak(utterance);
  }

  @override
  void stop() {
    _current = null;
    if (supported) _synthesis.cancel();
  }

  @override
  void dispose() {
    _closed = true;
    stop();
    if (supported) _synthesis.onvoiceschanged = null;
    super.dispose();
  }
}
