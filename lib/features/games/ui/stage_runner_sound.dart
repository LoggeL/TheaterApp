import 'dart:async';

import 'package:audio_session/audio_session.dart'
    show AVAudioSession, AndroidAudioManager;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'stage_runner_web_audio_stub.dart'
    if (dart.library.js_interop) 'stage_runner_web_audio.dart'
    as platform;

/// The short effects of "Bühnenlauf", all synthesized for the game.
enum RunnerSfx {
  /// The flying wire pulls (when holding starts).
  whoosh(.3),
  rose(.7),
  mask(.7),
  star(.8),

  /// Boing, plump and cymbal.
  crash(.9),
  curtain(.6),

  /// Fanfare for a new personal best.
  record(.8),

  /// Applause at a milestone.
  bravo(.6),

  /// A card of the crate reel passes the marker.
  tick(.45),

  /// The crate reel stops on its card.
  reveal(.7),

  /// The crate held a gold item.
  jackpot(.85);

  const RunnerSfx(this.volume);
  final double volume;

  String get asset => 'games/stage_runner/$name.mp3';
}

const _music = 'games/stage_runner/music.mp3';
const _musicVolume = .32;

/// Sound of the game: effects, a quiet looping tune and the mute switch.
abstract class RunnerSound {
  /// The sound of this platform: the Web Audio API in browsers, the
  /// `audioplayers` plugin elsewhere.
  factory RunnerSound() => kIsWeb ? WebRunnerSound() : PluginRunnerSound();

  /// Whether sound is on; remembered on this device.
  ValueListenable<bool> get enabled;
  void setEnabled(bool on);

  /// Gets the sounds ready; called from the tap that starts a run, so web
  /// browsers allow playing them.
  void prepare();
  void play(RunnerSfx sfx);
  void startMusic();
  void stopMusic();
  void dispose();
}

/// The music of the worn backdrop: what a [RunnerSound] of the platform
/// plays besides the game's own tune. Kept apart from [RunnerSound], whose
/// stand-ins in tests then need none of it.
abstract interface class RunnerMusic {
  /// The tune to loop from the next [RunnerSound.startMusic] on (AAC in M4A
  /// or MP3); null for the game's own. A tune that does not play leaves the
  /// game's own in its place. Changed during a run, it takes over at once.
  void useTune(Uint8List? tune);

  /// Gets sounds ready while the intro shows. Native players load after
  /// the saved mute setting is known; browsers fetch and decode, leaving only
  /// their audio context for the starting tap.
  void warmUp();

  /// Holds the music where it is while the app is in the background, and
  /// continues it after.
  void pauseMusic();
  void resumeMusic();
}

/// The volumes of the game's music and its effects ("Ton" in the game's
/// settings): shares from 0 to 1 of the full volume, which is the game's
/// own level ([RunnerSfx.volume], the music's), remembered on this device
/// like the mute switch. They multiply with everything else, the music's
/// fades too; 0 is silent and starts nothing. Mute ([RunnerSound.enabled])
/// stays the quick switch beside them. Kept apart from [RunnerSound] like
/// [RunnerMusic].
abstract interface class RunnerVolumes {
  ValueListenable<double> get musicVolume;
  ValueListenable<double> get effectsVolume;

  /// Changes the music's volume at once, also of the music playing.
  void setMusicVolume(double share);

  /// Changes the effects' volume from their next play on; 0 also ends
  /// those still sounding.
  void setEffectsVolume(double share);

  /// Plays [sfx] at the effects' volume to be heard, called from the
  /// gesture that changed it: gets the sounds ready ([RunnerSound.prepare])
  /// where that needs a gesture (browsers), and while they are still being
  /// decoded (before the first run) plays it once they are, the latest
  /// preview only. Silent while muted or at 0 %.
  void previewEffect(RunnerSfx sfx);
}

/// Optional music preview for the volume settings outside a run, and whether
/// another app's music currently keeps the game's music quiet.
abstract interface class RunnerMusicPreview {
  ValueListenable<bool> get otherMusicActive;
  void refreshOtherMusic();
  void startMusicPreview();
  void stopMusicPreview();
}

/// The gain for a volume [share] (0 to 1) of a slider: its square, as the
/// ear hears loudness about logarithmically. Half way is then about half
/// as loud (-12 dB), not hardly quieter (-6 dB). Exactly 0 and 1 at the
/// ends.
double runnerVolumeGain(double share) {
  if (!(share > 0)) return 0;
  if (share >= 1) return 1;
  return share * share;
}

/// Where the volumes of [RunnerVolumes] are kept on this device, as
/// doubles from 0 to 1.
const runnerMusicVolumeKey = 'stageRunner.musicVolume',
    runnerEffectsVolumeKey = 'stageRunner.effectsVolume';

/// A remembered volume share as it may be used: finite and from 0 to 1;
/// null for anything else.
@visibleForTesting
double? runnerVolumeShare(Object? stored) =>
    stored is num && stored.isFinite ? stored.toDouble().clamp(0.0, 1.0) : null;

/// The music rises from silence when a run starts and fades out when it
/// ends.
@visibleForTesting
const musicFadeIn = Duration(milliseconds: 1200);
@visibleForTesting
const musicFadeOut = Duration(milliseconds: 800);

/// `audio/mp4` for AAC in M4A (an MP4 file starts with its `ftyp` box),
/// else `audio/mpeg`.
@visibleForTesting
String musicMimeType(Uint8List bytes) =>
    bytes.length > 8 && String.fromCharCodes(bytes, 4, 8) == 'ftyp'
    ? 'audio/mp4'
    : 'audio/mpeg';

void _silent(Object e) {
  if (kDebugMode) debugPrint('Bühnenlauf: Ton nicht verfügbar: $e');
}

/// The mute switch and the volumes ([RunnerVolumes]), remembered on this
/// device.
mixin _RememberedSettings {
  static const _key = 'stageRunner.sound';

  final _enabled = ValueNotifier(true);
  final _musicShare = ValueNotifier(1.0), _effectsShare = ValueNotifier(1.0);
  bool _disposed = false, _switchChanged = false;
  bool _musicChanged = false, _effectsChanged = false;
  late final Future<void> _settingsReady;

  ValueListenable<bool> get enabled => _enabled;
  ValueListenable<double> get musicVolume => _musicShare;
  ValueListenable<double> get effectsVolume => _effectsShare;

  /// The gains the volumes stand for ([runnerVolumeGain]).
  double get _musicGain => runnerVolumeGain(_musicShare.value);
  double get _effectsGain => runnerVolumeGain(_effectsShare.value);

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_disposed) return;
      final on = prefs.get(_key);
      if (on is bool && !_switchChanged) _enabled.value = on;
      final music = runnerVolumeShare(prefs.get(runnerMusicVolumeKey));
      if (music != null && !_musicChanged) _musicShare.value = music;
      final effects = runnerVolumeShare(prefs.get(runnerEffectsVolumeKey));
      if (effects != null && !_effectsChanged) _effectsShare.value = effects;
    } catch (_) {}
  }

  void _remember(bool on) {
    _switchChanged = true;
    _enabled.value = on;
    unawaited(
      SharedPreferences.getInstance()
          .then((p) => p.setBool(_key, on))
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }

  /// Takes the volume [share] (of the music, else the effects); false when
  /// nothing changed. A slider calls this many times a second: the latest
  /// share is written after the one being written, never one per call.
  bool _rememberVolume(double share, {required bool music}) {
    if (_disposed || !share.isFinite) return false;
    final value = share.clamp(0.0, 1.0);
    final notifier = music ? _musicShare : _effectsShare;
    if (music) {
      _musicChanged = true;
    } else {
      _effectsChanged = true;
    }
    if (notifier.value == value) return false;
    notifier.value = value;
    _unsaved[music ? runnerMusicVolumeKey : runnerEffectsVolumeKey] = value;
    if (!_saving) {
      _saving = true;
      unawaited(_saveVolumes());
    }
    return true;
  }

  final _unsaved = <String, double>{};
  bool _saving = false;

  Future<void> _saveVolumes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      while (_unsaved.isNotEmpty) {
        final key = _unsaved.keys.first;
        await prefs.setDouble(key, _unsaved.remove(key)!);
      }
    } catch (_) {
      // Only a convenience: the volume still holds for now.
      _unsaved.clear();
    } finally {
      _saving = false;
    }
  }

  void _disposeSettings() {
    _enabled.dispose();
    _musicShare.dispose();
    _effectsShare.dispose();
  }
}

/// Waits for this platform's saved mute setting and volumes. Stand-ins
/// without saved settings are ready immediately.
Future<void> runnerSoundSettingsReady(RunnerSound sound) =>
    sound is _RememberedSettings
    ? (sound as _RememberedSettings)._settingsReady
    : Future<void>.value();

/// [RunnerSound] with the `audioplayers` plugin, for the native platforms.
/// Sounds load during the intro; every failure only means silence.
///
/// Every effect has its own player, so a run never loads a sound (on iOS a
/// new AVPlayerItem on the UI thread) while it is played.
class PluginRunnerSound
    with _RememberedSettings
    implements RunnerSound, RunnerMusic, RunnerVolumes, RunnerMusicPreview {
  PluginRunnerSound({
    @visibleForTesting AudioPlayer Function()? newPlayer,
    @visibleForTesting Future<bool> Function()? othersPlaying,
    @visibleForTesting Future<void> Function(AudioContext)? setAudioContext,
  }) : _newPlayer = newPlayer ?? AudioPlayer.new,
       _othersPlaying = othersPlaying ?? _otherMusicPlays,
       // Stand-in players in tests: then no platform call either.
       _setAudioContext =
           setAudioContext ??
           (newPlayer == null
               ? (ctx) => AudioPlayer.global.setAudioContext(ctx)
               : (_) async {}) {
    _settingsReady = _restore();
    _queue = _settingsReady;
  }

  final AudioPlayer Function() _newPlayer;

  /// Sets the plugin's global audio context, which every player created
  /// after it takes.
  final Future<void> Function(AudioContext) _setAudioContext;

  /// Whether [effectsAudioContext] is set (or queued to be).
  bool _contextQueued = false;

  /// How the game sounds next to other apps: it never pauses their music.
  ///
  /// The plugin's defaults take Android's audio focus (`AUDIOFOCUS_GAIN`,
  /// at every play) and iOS's `playback` category without mixing; either
  /// way Spotify & Co. stop at the first effect. So:
  /// - Android: no audio focus at all; the effects are a game's
  ///   sonification. (A player without focus also does not pause when
  ///   another app takes it.)
  /// - iOS: `ambient`, which mixes with other apps and keeps quiet with the
  ///   ring/silent switch on silent.
  ///
  /// Set globally before the first player is created, so every player
  /// (also the music's) starts from it; on iOS there is only the one
  /// session anyway.
  @visibleForTesting
  static final effectsAudioContext = AudioContext(
    android: const AudioContextAndroid(
      contentType: AndroidContentType.sonification,
      usageType: AndroidUsageType.game,
      audioFocus: AndroidAudioFocus.none,
    ),
    iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
  );

  /// Whether another app plays music (Spotify, a podcast) right now.
  final Future<bool> Function() _othersPlaying;

  /// How long after an effect's start Android may still count it as music
  /// playing: the longest effect (the jackpot) lasts 1.6 s.
  @visibleForTesting
  static const ownSoundTail = Duration(milliseconds: 2500);

  /// Runs while an effect of the game may still sound.
  Timer? _ownSound;

  /// The last answer of [_othersPlaying] that the game's own effects did not
  /// spoil.
  bool _othersLast = false;
  final _otherMusicActive = ValueNotifier<bool>(false);
  bool _musicPreviewing = false;

  @override
  ValueListenable<bool> get otherMusicActive => _otherMusicActive;

  void _heardOwnSound() {
    _ownSound?.cancel();
    if (_disposed) return;
    _ownSound = Timer(ownSoundTail, () => _ownSound = null);
  }

  /// [_othersPlaying], but Android's `isMusicActive` also hears the game's
  /// own effects (the crash or the curtain of the last run, the crate's
  /// reel): while one may still sound, the answer from before stands. iOS's
  /// hint only counts other apps.
  Future<bool> _othersPlayingNow() async {
    if (_ownSound != null && defaultTargetPlatform == TargetPlatform.android) {
      return _othersLast;
    }
    final active = _othersLast = await _othersPlaying();
    if (!_disposed && _otherMusicActive.value != active) {
      _otherMusicActive.value = active;
    }
    return active;
  }

  /// Asks the system: Android's `AudioManager.isMusicActive`, iOS's
  /// `secondaryAudioShouldBeSilencedHint`. Unknown counts as no. (Android
  /// also counts the game's own effects; one that still sounds when a run
  /// starts may keep that run quiet.)
  static Future<bool> _otherMusicPlays() async {
    try {
      return switch (defaultTargetPlatform) {
        TargetPlatform.android => await AndroidAudioManager().isMusicActive(),
        TargetPlatform.iOS =>
          await AVAudioSession().secondaryAudioShouldBeSilencedHint,
        _ => false,
      };
    } catch (e) {
      _silent(e);
      return false;
    }
  }

  final Map<RunnerSfx, AudioPlayer> _players = {};
  final Set<RunnerSfx> _loaded = {};

  /// The volume each effect's player was given last.
  final Map<RunnerSfx, double> _volumes = {};

  /// Whether a change of [musicVolume] waits in the queue; it takes the
  /// latest one when its turn comes.
  bool _musicVolumeQueued = false;

  /// Length of the loaded effect, only where it is ended early.
  final Map<RunnerSfx, Duration> _lengths = {};

  /// Counts the plays per effect, so an early end only stops its own play.
  final Map<RunnerSfx, int> _plays = {};
  final Map<RunnerSfx, Timer> _ends = {};
  AudioPlayer? _musicPlayer;
  bool _musicWanted = false;

  /// The worn tune ([useTune]) and the one the music player has loaded.
  Uint8List? _tune, _loadedTune;
  bool _musicLoaded = false;

  /// The share of the music's volume, which a fade moves in steps: the
  /// plugin has no fades of its own.
  double _musicLevel = 0;
  Timer? _fade;

  /// Paused with the app in the background.
  bool _hidden = false;

  /// Plays run one after another, so a quick series never races.
  Future<void> _queue = Future.value();

  @override
  void setEnabled(bool on) {
    _remember(on);
    if (on) {
      prepare();
      if (_musicWanted && !_hidden) {
        _run(_resumeMusic);
      } else if (_musicPreviewing && !_hidden) {
        _run(_startPreviewPlayer);
      }
    } else {
      _run(() async {
        await _musicPlayer?.pause();
        for (final p in _players.values) {
          await p.stop();
        }
      }, needsSound: false);
    }
  }

  bool get _canSound => !_disposed && _enabled.value;

  void _run(Future<void> Function() task, {bool needsSound = true}) {
    // The queue starts with the saved setting. Check again when a task
    // actually runs: mute may have changed while a platform call waited.
    _queue = _queue
        .then<void>((_) async {
          if (_disposed || (needsSound && !_enabled.value)) return;
          if (needsSound && !_contextQueued) {
            _contextQueued = true;
            try {
              await _setAudioContext(effectsAudioContext);
            } catch (e) {
              _silent(e);
            }
          }
          if (_disposed || (needsSound && !_enabled.value)) return;
          await task();
        })
        .catchError((Object e) => _silent(e));
  }

  /// On iOS and macOS, an effect that plays to its natural end costs the main
  /// thread (since Flutter 3.29 also the Dart UI thread) a synchronous
  /// `AVAudioSession.setActive` call: audioplayers_darwin's completion
  /// handler runs it with an onComplete event and a seek. So every effect is
  /// stopped (paused and rewound) a little before its end. All effects end in
  /// at least 40 ms of silence, so nothing audible is cut.
  static bool get _endsEarly =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  /// How long before its end an effect is stopped.
  @visibleForTesting
  static const earlyEnd = Duration(milliseconds: 35);

  /// A new player without the position polling: by default every playing
  /// player asks the platform for its position once per frame, and the game
  /// never needs it.
  AudioPlayer _create() => _newPlayer()..positionUpdater = null;

  Future<AudioPlayer> _player(RunnerSfx sfx) async {
    final existing = _players[sfx];
    if (existing != null) return existing;
    final player = _players[sfx] = _create();
    // Android's SoundPool starts short effects without delay.
    await player.setPlayerMode(PlayerMode.lowLatency);
    await player.setReleaseMode(ReleaseMode.stop);
    return player;
  }

  @override
  void prepare() {
    if (!_enabled.value) return;
    _run(() async {
      // Each effect is loaded once, so the first play starts at once.
      for (final sfx in RunnerSfx.values) {
        if (!_canSound) return;
        if (_loaded.contains(sfx)) continue;
        final player = await _player(sfx);
        if (!_canSound) return;
        await _load(player, sfx);
      }
    });
  }

  Future<void> _load(AudioPlayer player, RunnerSfx sfx) async {
    if (!_canSound) return;
    await player.setSource(AssetSource(sfx.asset));
    if (!_canSound) return;
    final volume = _effectVolume(sfx);
    await player.setVolume(volume);
    _volumes[sfx] = volume;
    _loaded.add(sfx);
    if (_endsEarly) {
      final length = await player.getDuration();
      if (length != null) _lengths[sfx] = length;
    }
  }

  /// The volume of [sfx] at the chosen [effectsVolume].
  double _effectVolume(RunnerSfx sfx) => sfx.volume * _effectsGain;

  /// The music's volume at [level] of its fades and the chosen
  /// [musicVolume].
  double _musicOut(double level) => _musicVolume * level * _musicGain;

  @override
  void play(RunnerSfx sfx) {
    // At 0 % no player starts at all.
    if (!_enabled.value || _effectsGain == 0) return;
    _run(() async {
      final player = await _player(sfx);
      if (!_canSound || _effectsGain == 0) return;
      final count = _plays[sfx] = (_plays[sfx] ?? 0) + 1;
      _ends.remove(sfx)?.cancel();
      if (!_loaded.contains(sfx)) {
        // Before [prepare].
        await _load(player, sfx);
      } else if (player.state == PlayerState.playing) {
        // Still sounding: start it over, as before.
        await player.stop();
      }
      if (!_canSound || _effectsGain == 0) return;
      // The volume changed since this player last played.
      final volume = _effectVolume(sfx);
      if (_volumes[sfx] != volume) {
        await player.setVolume(volume);
        _volumes[sfx] = volume;
      }
      if (!_canSound) return;
      await player.resume();
      _heardOwnSound();
      final length = _lengths[sfx];
      if (length == null || length <= earlyEnd || _disposed) return;
      _ends[sfx] = Timer(length - earlyEnd, () {
        _ends.remove(sfx);
        _run(() async {
          // A later play of the same effect has its own end.
          if (_plays[sfx] == count && player.state == PlayerState.playing) {
            await player.stop();
          }
        }, needsSound: false);
      });
    });
  }

  Future<void> _resumeMusic() async {
    // Stopped again before its turn came; at 0 % it does not start.
    if (!_musicWanted || !_canSound || _hidden || _musicGain == 0) return;
    // Another app's music goes on alone; the game's own never stops it.
    if (_musicPlayer?.state != PlayerState.playing &&
        await _othersPlayingNow()) {
      return;
    }
    if (!_musicWanted || !_canSound || _hidden) return;
    final player = await _readyMusic();
    if (!_musicWanted || !_canSound || _hidden || _musicGain == 0) return;
    await player.setVolume(_musicOut(_musicLevel));
    if (!_musicWanted || !_canSound || _hidden || _musicGain == 0) return;
    await player.resume();
  }

  /// The music player with the worn tune loaded, made on first use.
  Future<AudioPlayer> _readyMusic() async {
    var player = _musicPlayer;
    if (player == null) {
      player = _musicPlayer = _create();
      await player.setReleaseMode(ReleaseMode.loop);
      if (defaultTargetPlatform == TargetPlatform.android) {
        // Without the audio focus, so no other app pauses for the music.
        await player.setAudioContext(
          AudioContext(
            android: const AudioContextAndroid(
              usageType: AndroidUsageType.game,
              audioFocus: AndroidAudioFocus.none,
            ),
          ),
        );
      }
    }
    // First, or the worn tune changed (then it takes over at once).
    if (_canSound && (!_musicLoaded || !identical(_loadedTune, _tune))) {
      await _loadMusic(player);
    }
    return player;
  }

  @override
  void warmUp() {
    if (!_enabled.value) return;
    prepare();
    _run(() async {
      // A run may have started meanwhile; then it loads the music itself.
      if (!_musicWanted) await _readyMusic();
    });
  }

  Future<void> _loadMusic(AudioPlayer player) async {
    final tune = _tune;
    _musicLoaded = false;
    if (tune != null) {
      try {
        await player.setSource(
          BytesSource(tune, mimeType: musicMimeType(tune)),
        );
        _loadedTune = tune;
        _musicLoaded = true;
        return;
      } catch (e) {
        _silent(e);
      }
    }
    if (!_canSound) return;
    await player.setSource(AssetSource(_music));
    _loadedTune = tune;
    _musicLoaded = true;
  }

  /// Moves the music's volume to [to] (a share of its full volume) in small
  /// steps over [over], then runs [then]. A new fade replaces the last one.
  void _fadeMusic(double to, Duration over, {Future<void> Function()? then}) {
    _fade?.cancel();
    const steps = 12;
    final from = _musicLevel;
    var step = 0;
    _fade = Timer.periodic(over ~/ steps, (timer) {
      step++;
      final level = _musicLevel = from + (to - from) * step / steps;
      _run(() async => _musicPlayer?.setVolume(_musicOut(level)));
      if (step < steps) return;
      timer.cancel();
      _fade = null;
      if (then != null) _run(then, needsSound: false);
    });
  }

  Future<void> _startPreviewPlayer() async {
    if (!_musicPreviewing ||
        _musicWanted ||
        !_canSound ||
        _hidden ||
        _musicGain == 0) {
      return;
    }
    if (_musicPlayer?.state != PlayerState.playing &&
        await _othersPlayingNow()) {
      return;
    }
    if (!_musicPreviewing ||
        _musicWanted ||
        !_canSound ||
        _hidden ||
        _musicGain == 0) {
      return;
    }
    final player = await _readyMusic();
    if (!_musicPreviewing ||
        _musicWanted ||
        !_canSound ||
        _hidden ||
        _musicGain == 0) {
      return;
    }
    _musicLevel = 1;
    await player.setVolume(_musicOut(1));
    if (!_musicPreviewing ||
        _musicWanted ||
        !_canSound ||
        _hidden ||
        _musicGain == 0) {
      return;
    }
    await player.resume();
  }

  @override
  void refreshOtherMusic() {
    if (_disposed) return;
    _run(() async {
      await _othersPlayingNow();
    }, needsSound: false);
  }

  @override
  void startMusicPreview() {
    if (_disposed || _musicWanted) return;
    _musicPreviewing = true;
    if (!_enabled.value || _hidden || _musicGain == 0) return;
    _run(_startPreviewPlayer);
  }

  @override
  void stopMusicPreview() {
    if (!_musicPreviewing) return;
    _musicPreviewing = false;
    if (_musicWanted) return;
    _run(() async {
      if (!_musicWanted && !_musicPreviewing) {
        await _musicPlayer?.stop();
      }
    }, needsSound: false);
  }

  @override
  void startMusic() {
    _musicPreviewing = false;
    _musicWanted = true;
    if (!_enabled.value || _hidden) return;
    _musicLevel = 0;
    _run(_resumeMusic);
    _fadeMusic(1, musicFadeIn);
  }

  @override
  void stopMusic() {
    _musicPreviewing = false;
    _musicWanted = false;
    Future<void> stop() async {
      // A new run may have started the music again meanwhile.
      if (!_musicWanted && !_musicPreviewing) await _musicPlayer?.stop();
    }

    if (_enabled.value && !_hidden && _musicPlayer != null) {
      _fadeMusic(0, musicFadeOut, then: stop);
    } else {
      _fade?.cancel();
      _run(stop, needsSound: false);
    }
  }

  @override
  void setMusicVolume(double share) {
    if (!_rememberVolume(share, music: true)) return;
    // Only the music of a run (or an active menu preview) plays.
    if ((!_musicWanted && !_musicPreviewing) ||
        !_enabled.value ||
        _hidden ||
        _musicVolumeQueued) {
      return;
    }
    _musicVolumeQueued = true;
    // Runs even when muted meanwhile (no needsSound), so the flag is always
    // cleared: else every later change would wait for a task that never
    // comes.
    _run(() async {
      _musicVolumeQueued = false;
      if (!_canSound || (!_musicWanted && !_musicPreviewing) || _hidden) return;
      final player = _musicPlayer;
      final playing = player != null && player.state == PlayerState.playing;
      if (_musicGain == 0) {
        // Silent, and the player holds where it is.
        if (playing) await player.pause();
      } else if (playing) {
        await player.setVolume(_musicOut(_musicLevel));
      } else if (_musicWanted) {
        // Up from 0 %: it goes on.
        await _resumeMusic();
      } else if (_musicPreviewing) {
        await _startPreviewPlayer();
      }
    }, needsSound: false);
  }

  @override
  void setEffectsVolume(double share) {
    if (!_rememberVolume(share, music: false) || _effectsGain > 0) return;
    // At 0 % even the effects still sounding end.
    _run(() async {
      for (final p in _players.values) {
        if (p.state == PlayerState.playing) await p.stop();
      }
    }, needsSound: false);
  }

  /// A play queues behind the loads, and loads its own effect if need be:
  /// it sounds also before the first run.
  @override
  void previewEffect(RunnerSfx sfx) => play(sfx);

  @override
  void useTune(Uint8List? tune) {
    if (identical(tune, _tune)) return;
    _tune = tune;
    if (_musicWanted && _enabled.value && !_hidden && _musicPlayer != null) {
      _run(_resumeMusic);
    } else if (!_musicWanted && _enabled.value && _musicPlayer != null) {
      // Warmed up with the game's own tune: the worn one is loaded before
      // the run, not in its first frames.
      _run(() async {
        if (!_musicWanted) await _readyMusic();
      });
    }
  }

  @override
  void pauseMusic() {
    _hidden = true;
    _run(() async => _musicPlayer?.pause(), needsSound: false);
  }

  @override
  void resumeMusic() {
    if (!_hidden) return;
    _hidden = false;
    if (_musicWanted && _enabled.value) _run(_resumeMusic);
  }

  @override
  void dispose() {
    _disposed = true;
    _fade?.cancel();
    _ownSound?.cancel();
    for (final t in _ends.values) {
      t.cancel();
    }
    _ends.clear();
    final players = [..._players.values, ?_musicPlayer];
    _players.clear();
    _musicPlayer = null;
    for (final p in players) {
      unawaited(p.dispose().catchError((Object _) {}));
    }
    _otherMusicActive.dispose();
    _disposeSettings();
  }
}

/// The two sums of the game's sounds, each with a volume of its own
/// ([RunnerVolumes]).
enum WebAudioChannel { music, effects }

/// The few calls of the Web Audio API that [WebRunnerSound] makes.
abstract class WebAudio {
  /// Starts the output, or continues it after [suspend]. Safari starts it
  /// only within a user gesture.
  void resume();

  /// Holds everything that sounds where it is.
  void suspend();

  /// Decodes a compressed sound, to be played at [volume] through
  /// [channel].
  Future<WebAudioClip> decode(
    Uint8List bytes,
    double volume,
    WebAudioChannel channel,
  );

  /// Sets the volume (a gain) of everything through [channel]: what sounds
  /// now and what plays later, without decoding anything again. 1 until
  /// set.
  void setVolume(WebAudioChannel channel, double gain);
  void close();
}

/// A [WebAudio] that takes sounds decoded before it was opened
/// ([WebRunnerSound.warmUp]). Kept apart from it, so stand-ins in tests need
/// none of it.
abstract interface class WebAudioAhead {
  /// Like [WebAudio.decode], at once; null when [decoded] does not suit this
  /// output.
  WebAudioClip? ready(Object decoded, double volume, WebAudioChannel channel);
}

/// A decoded sound.
abstract class WebAudioClip {
  /// Starts the sound from its beginning; with [loop] it never ends. With
  /// [fadeIn] it rises from silence.
  WebAudioVoice play({bool loop = false, Duration fadeIn = Duration.zero});
}

/// One playing of a [WebAudioClip].
abstract class WebAudioVoice {
  /// Ends the playing; with [fadeOut] (only for loops) after fading it to
  /// silence.
  void stop({Duration fadeOut = Duration.zero});
}

/// [RunnerSound] for browsers, on the Web Audio API: one audio context for
/// all sounds. The tap starts the context; the sounds are fetched, and while
/// the menu rests decoded, before it ([warmUp]), so the music sets in with the
/// run. What is not decoded by then follows after the tap, the music first. A
/// play only starts a buffer source on the decoded sound. That needs no media
/// element, loads nothing and sends no events back, so a pickup costs the
/// browser's single thread next to nothing.
///
/// (audioplayers_web gives every player its own audio context and media
/// element, sets the element's source anew as a data URI whenever a player
/// changes its sound, and seeks and restarts the element for every play.)
class WebRunnerSound
    with _RememberedSettings
    implements RunnerSound, RunnerMusic, RunnerVolumes, RunnerMusicPreview {
  WebRunnerSound({
    @visibleForTesting WebAudio Function()? open,
    @visibleForTesting AssetBundle? bundle,
    @visibleForTesting Future<Object> Function(Uint8List bytes)? decodeAhead,
  }) : _open = open ?? platform.openWebAudio,
       // A stand-in for the browser's audio: then nothing of the browser.
       _decodeAhead =
           decodeAhead ?? (open == null ? platform.decodeWebAudioAhead : null),
       _bundle = bundle ?? rootBundle {
    // A context opened before the volumes were known gets them now.
    _settingsReady = _restore().then((_) {
      _musicVolumeChanged();
      _effectsVolumeChanged();
    });
  }

  final WebAudio Function() _open;
  final Future<Object> Function(Uint8List bytes)? _decodeAhead;
  final AssetBundle _bundle;
  final Map<String, Future<Uint8List?>> _bytes = {};
  final Map<(Uint8List, double, WebAudioChannel), Future<WebAudioClip?>>
  _decoding = {};
  WebAudio? _audio;
  Future<void>? _loading;
  final Map<RunnerSfx, WebAudioClip> _clips = {};

  /// The last play of each effect, so a new one starts it over.
  final Map<RunnerSfx, WebAudioVoice> _voices = {};
  WebAudioClip? _musicClip;
  WebAudioVoice? _musicVoice;
  bool _musicWanted = false;

  /// The worn tune ([useTune]); the game's own tune stays decoded for when
  /// no backdrop brings one. Up to two custom backdrop tunes also stay decoded
  /// so toggling backdrops in the wardrobe does not re-decode them.
  Uint8List? _tune;
  WebAudioClip? _ownTune;
  final Map<Uint8List, WebAudioClip> _customTunes = Map.identity();
  Uint8List? _musicTune;
  bool _musicReady = false;

  /// Counts the tunes asked for, so a late decode of an older one is
  /// dropped.
  int _tunes = 0;

  /// Paused with the app in the background.
  bool _hidden = false;
  bool _musicPreviewing = false;
  final _otherMusicActive = ValueNotifier<bool>(false);

  @override
  ValueListenable<bool> get otherMusicActive => _otherMusicActive;

  @override
  void refreshOtherMusic() {}

  @override
  void startMusicPreview() {
    if (_disposed || _musicWanted) return;
    _musicPreviewing = true;
    if (!_enabled.value || _hidden || _musicGain == 0) return;
    prepare();
    _startMusic();
  }

  @override
  void stopMusicPreview() {
    if (!_musicPreviewing) return;
    _musicPreviewing = false;
    if (_musicWanted) return;
    final voice = _musicVoice;
    _musicVoice = null;
    if (voice != null) _safely(() => voice.stop(fadeOut: _silenceFade));
  }

  void _safely(void Function() call) {
    try {
      call();
    } catch (e) {
      _silent(e);
    }
  }

  @override
  void setEnabled(bool on) {
    _remember(on);
    if (on) {
      prepare();
      if ((_musicWanted || _musicPreviewing) && !_hidden) _startMusic();
    } else {
      _safely(() {
        for (final voice in _voices.values) {
          voice.stop();
        }
        _voices.clear();
        // The music waits where it is.
        _audio?.suspend();
      });
    }
  }

  bool get _allLoaded =>
      _clips.length == RunnerSfx.values.length &&
      _musicReady &&
      identical(_musicTune, _tune);

  @override
  void prepare() {
    if (!_enabled.value || _disposed) return;
    try {
      _aheadTimer?.cancel();
      final audio = _audio ??= _openAudio();
      // Still within the tap: Safari only starts audio in a user gesture.
      audio.resume();
      if (_allLoaded) return;
      _loading ??= _settingsReady
          .then((_) async {
            if (_disposed || !_enabled.value) return;
            await _load(audio);
          })
          .whenComplete(() => _loading = null);
    } catch (e) {
      _silent(e);
    }
  }

  /// The audio context, at the chosen volumes.
  WebAudio _openAudio() => _open()
    ..setVolume(WebAudioChannel.music, _musicGain)
    ..setVolume(WebAudioChannel.effects, _effectsGain);

  /// Fetches and decodes all sounds side by side, the music first; one that
  /// fails stays silent.
  Future<void> _load(WebAudio audio) => Future.wait([
    _loadMusic(audio),
    for (final sfx in RunnerSfx.values)
      if (!_clips.containsKey(sfx))
        _decode(audio, sfx.asset, sfx.volume, WebAudioChannel.effects).then((
          clip,
        ) {
          if (clip != null) _clips[sfx] = clip;
        }),
  ]);

  /// Decodes the worn tune, else the game's own, and plays it in place of
  /// the one before if the music is on.
  Future<void> _loadMusic(WebAudio audio) async {
    if (_disposed || !_enabled.value) return;
    final asked = ++_tunes, tune = _tune;
    if (_musicReady && identical(_musicTune, tune)) return;
    const channel = WebAudioChannel.music;
    WebAudioClip? clip;
    if (tune != null) {
      clip = _customTunes[tune];
      if (clip == null) {
        clip = await _decodeBytes(audio, tune, _musicVolume, channel);
        if (clip != null && !_disposed) {
          if (_customTunes.length >= 2) {
            _customTunes.remove(_customTunes.keys.first);
          }
          _customTunes[tune] = clip;
        }
      }
    }
    if (asked != _tunes || _disposed || !_enabled.value) return;
    clip ??= _ownTune ??= await _decode(audio, _music, _musicVolume, channel);
    if (asked != _tunes || _disposed) return;
    _musicReady = clip != null;
    _musicTune = tune;
    if (identical(clip, _musicClip)) return;
    _musicClip = clip;
    final before = _musicVoice;
    if (before != null) {
      _musicVoice = null;
      _safely(() => before.stop(fadeOut: musicFadeOut));
    }
    if ((_musicWanted || _musicPreviewing) && _enabled.value && !_hidden) {
      _startMusic();
    }
  }

  /// The bytes come from Flutter's asset bundle, which knows the versioned
  /// asset path.
  Future<WebAudioClip?> _decode(
    WebAudio audio,
    String asset,
    double volume,
    WebAudioChannel channel,
  ) async {
    try {
      final bytes = await _fetch(asset);
      if (bytes == null || _disposed || !_enabled.value) return null;
      final clip = await _decodeBytes(audio, bytes, volume, channel);
      // Decoded clips are retained, compressed copies no longer needed.
      if (clip != null) _bytes.remove(asset);
      return clip;
    } catch (e) {
      _silent(e);
      return null;
    }
  }

  /// A new run may prepare while a wardrobe tune is still decoding.
  /// Share that work; each caller still checks its own tune generation.
  Future<WebAudioClip?> _decodeBytes(
    WebAudio audio,
    Uint8List bytes,
    double volume,
    WebAudioChannel channel,
  ) {
    if (_disposed || !_enabled.value) return Future.value();
    final key = (bytes, volume, channel);
    return _decoding.putIfAbsent(key, () {
      return _decodeNow(audio, bytes, volume, channel).whenComplete(() {
        _decoding.remove(key);
      });
    });
  }

  Future<WebAudioClip?> _decodeNow(
    WebAudio audio,
    Uint8List bytes,
    double volume,
    WebAudioChannel channel,
  ) async {
    try {
      if (_ahead.remove(bytes) case final early? when audio is WebAudioAhead) {
        // One still being decoded is nearly there; stuck, it is not waited for.
        final decoded = await early.timeout(_aheadLimit, onTimeout: () => null);
        if (_disposed) return null;
        if (decoded != null) {
          final clip = (audio as WebAudioAhead).ready(decoded, volume, channel);
          if (clip != null) return clip;
        }
      }
      final clip = await audio.decode(bytes, volume, channel);
      return _disposed ? null : clip;
    } catch (e) {
      // E.g. a browser without an AAC decoder.
      _silent(e);
      return null;
    }
  }

  @override
  void play(RunnerSfx sfx) {
    // At 0 % nothing starts at all.
    if (!_enabled.value || _disposed || _effectsGain == 0) return;
    // Not decoded (yet): silence rather than loading during a run.
    final clip = _clips[sfx];
    if (clip == null) return;
    try {
      // Still sounding: start it over, as on the other platforms.
      _voices.remove(sfx)?.stop();
      _voices[sfx] = clip.play();
    } catch (e) {
      _silent(e);
    }
  }

  void _startMusic() {
    final clip = _musicClip;
    if (clip == null || _musicVoice != null || _disposed) return;
    // At 0 % it does not start; turned up, it rises from silence.
    if (_musicGain == 0) return;
    _safely(() => _musicVoice = clip.play(loop: true, fadeIn: musicFadeIn));
  }

  /// How quickly the music ends when turned down to 0 % (the channel is
  /// silent before already).
  static const _silenceFade = Duration(milliseconds: 60);

  @override
  void setMusicVolume(double share) {
    if (_rememberVolume(share, music: true)) _musicVolumeChanged();
  }

  void _musicVolumeChanged() {
    final audio = _audio;
    if (audio == null || _disposed) return;
    _safely(() => audio.setVolume(WebAudioChannel.music, _musicGain));
    if (_musicGain == 0) {
      final voice = _musicVoice;
      _musicVoice = null;
      if (voice != null) _safely(() => voice.stop(fadeOut: _silenceFade));
    } else if ((_musicWanted || _musicPreviewing) &&
        _enabled.value &&
        !_hidden) {
      _startMusic();
    }
  }

  @override
  void setEffectsVolume(double share) {
    if (_rememberVolume(share, music: false)) _effectsVolumeChanged();
  }

  /// Counts the previews, so one that waits for decoding plays only if it
  /// is still the latest.
  int _previews = 0;

  @override
  void previewEffect(RunnerSfx sfx) {
    if (!_enabled.value || _disposed || _effectsGain == 0) return;
    // Within the gesture: Safari only starts audio so.
    prepare();
    final asked = ++_previews;
    if (_clips.containsKey(sfx)) return play(sfx);
    // Still decoding (prepare only started it): heard once it is there.
    // Without loading (it failed, or nothing to load) it stays silent.
    _loading?.then((_) {
      if (asked == _previews) play(sfx);
    }, onError: (Object _) {});
  }

  void _effectsVolumeChanged() {
    final audio = _audio;
    if (audio == null || _disposed) return;
    _safely(() {
      audio.setVolume(WebAudioChannel.effects, _effectsGain);
      if (_effectsGain > 0) return;
      // At 0 % even the effects still sounding end.
      for (final voice in _voices.values) {
        voice.stop();
      }
      _voices.clear();
    });
  }

  @override
  void startMusic() {
    _musicPreviewing = false;
    _musicWanted = true;
    if (_enabled.value && !_hidden) _startMusic();
  }

  @override
  void stopMusic() {
    _musicPreviewing = false;
    _musicWanted = false;
    final voice = _musicVoice;
    _musicVoice = null;
    if (voice != null) _safely(() => voice.stop(fadeOut: musicFadeOut));
  }

  /// Fetches the compressed bytes and, once the menu has rested for
  /// [aheadPause], decodes them without the context: opening or resuming that
  /// must remain synchronous in [prepare], inside the user's starting tap.
  @override
  void warmUp() {
    unawaited(
      _settingsReady.then((_) async {
        if (_disposed || !_enabled.value) return;
        await Future.wait([
          for (final sfx in RunnerSfx.values)
            if (!_clips.containsKey(sfx)) _fetch(sfx.asset),
          if (_ownTune == null) _fetch(_music),
        ]);
        _warm = true;
        _aheadSoon();
      }),
    );
  }

  /// How long after the downloads the decoding ahead starts: by then the worn
  /// backdrop's music is usually known, and the menu has settled.
  @visibleForTesting
  static const aheadPause = Duration(seconds: 1);

  /// How long a run waits for a sound still being decoded ahead.
  static const _aheadLimit = Duration(seconds: 2);

  /// The sounds decoded ahead, or being so, by their compressed bytes; null
  /// for one that failed. At most one custom tune: they are large.
  final Map<Uint8List, Future<Object?>> _ahead = Map.identity();
  Timer? _aheadTimer;
  bool _warm = false, _decodingAhead = false;

  void _aheadSoon() {
    if (_decodeAhead == null || !_warm || _audio != null || _disposed) return;
    _aheadTimer?.cancel();
    _aheadTimer = Timer(aheadPause, () => unawaited(_runAhead()));
  }

  /// Decodes one sound after the other, the music first, until all are done
  /// or a tap opens the context, which takes over the rest.
  Future<void> _runAhead() async {
    if (_decodingAhead) return;
    _decodingAhead = true;
    try {
      while (_audio == null && !_disposed && _enabled.value) {
        final next = await _nextAhead();
        if (next == null || _audio != null || _disposed) return;
        await (_ahead[next] = _decodeEarly(next));
      }
    } finally {
      _decodingAhead = false;
    }
  }

  Future<Uint8List?> _nextAhead() async {
    if (_tune case final tune? when !_ahead.containsKey(tune)) return tune;
    for (final asset in [
      if (_tune == null) _music,
      for (final sfx in RunnerSfx.values) sfx.asset,
    ]) {
      // One that could not be fetched waits for the tap.
      final bytes = await _bytes[asset];
      if (bytes != null && !_ahead.containsKey(bytes)) return bytes;
    }
    return null;
  }

  Future<Object?> _decodeEarly(Uint8List bytes) async {
    try {
      return await _decodeAhead!(bytes);
    } catch (e) {
      // E.g. an older Safari: decoded after the tap then, as before.
      _silent(e);
      return null;
    }
  }

  /// Shares preloads with the first decode; a failed request can be tried
  /// again on the next starting tap.
  Future<Uint8List?> _fetch(String asset) => _bytes.putIfAbsent(asset, () {
    return _bundle
        .load('assets/$asset')
        .then<Uint8List?>(
          (data) {
            return _disposed ? null : Uint8List.sublistView(data);
          },
          onError: (Object e) {
            _bytes.remove(asset);
            _silent(e);
            return null;
          },
        );
  });

  @override
  void useTune(Uint8List? tune) {
    if (identical(tune, _tune)) return;
    final audio = _audio;
    if (audio == null) _ahead.remove(_tune);
    _tune = tune;
    // Before the first [prepare] it is decoded with the other sounds.
    if (audio == null) {
      _aheadSoon();
    } else if (_enabled.value && !_disposed) {
      unawaited(_loadMusic(audio));
    }
  }

  @override
  void pauseMusic() {
    _hidden = true;
    final audio = _audio;
    if (audio != null) _safely(audio.suspend);
  }

  /// Back from the background, or rescuing an AudioContext Safari suspended
  /// during a system interruption (call, Siri, lock screen) without firing
  /// [pauseMusic].
  @override
  void resumeMusic() {
    final wasHidden = _hidden;
    _hidden = false;
    final audio = _audio;
    if (audio != null && _enabled.value) {
      try {
        audio.resume();
      } catch (e) {
        _silent(e);
      }
      if (wasHidden &&
          (_musicWanted || _musicPreviewing) &&
          _musicVoice == null) {
        _startMusic();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _musicPreviewing = false;
    _aheadTimer?.cancel();
    _ahead.clear();
    final audio = _audio;
    _audio = null;
    _clips.clear();
    _bytes.clear();
    _decoding.clear();
    _voices.clear();
    _customTunes.clear();
    _musicClip = null;
    _ownTune = null;
    _musicVoice = null;
    // Closing the context ends everything that still sounds.
    if (audio != null) _safely(audio.close);
    _otherMusicActive.dispose();
    _disposeSettings();
  }
}
