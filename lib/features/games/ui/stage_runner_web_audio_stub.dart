import 'dart:typed_data';

import 'stage_runner_sound.dart';

/// Only browsers have the Web Audio API; elsewhere [PluginRunnerSound] plays.
WebAudio openWebAudio() =>
    throw UnsupportedError('Web Audio is only available in browsers');

/// See the browser's.
Future<Object> decodeWebAudioAhead(Uint8List bytes) =>
    throw UnsupportedError('Web Audio is only available in browsers');
