import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How much of the picture a run draws. It changes nothing but the picture:
/// course, speed, hitboxes, warnings, points and the ghosts' places are the
/// game's and never ask for it.
enum RunnerQuality {
  /// Everything.
  full,

  /// The shine of a figure stands still, the worn effect leaves half the
  /// trail.
  calm,

  /// Without a trail, before a stage that stands still, with plain ghosts.
  sparse,
}

/// What the settings offer.
enum RunnerQualityChoice {
  auto('Automatisch'),
  full('Voll'),
  calm('Ruhig'),
  sparse('Sparsam');

  const RunnerQualityChoice(this.label);
  final String label;
}

/// How evenly the pictures of one run came. Counts them by the millisecond,
/// so a frame costs one addition.
class RunnerPace {
  /// The first pictures of a run are its start, longer gaps are pauses.
  static const skipped = 60, longest = 100, enough = 120;

  /// From here on a picture is late to the eye, whatever the display could.
  static const _late = 25;

  final _ms = Uint32List(longest + 1);
  int _seen = 0, _counted = 0;

  void frame(double milliseconds) {
    if (_seen < skipped) {
      _seen++;
      return;
    }
    if (!(milliseconds > 0) || milliseconds > longest) return;
    _ms[milliseconds.round()]++;
    _counted++;
  }

  /// Whether the run was long enough to say anything.
  bool get known => _counted >= enough;

  int get median {
    var left = _counted ~/ 2;
    for (var ms = 0; ms <= longest; ms++) {
      left -= _ms[ms];
      if (left < 0) return ms;
    }
    return 0;
  }

  /// The share of pictures later than one and a half times [median].
  double get late {
    if (_counted == 0) return 0;
    var count = 0;
    for (var ms = max(_late, (median * 1.5).floor()) + 1; ms <= longest; ms++) {
      count += _ms[ms];
    }
    return count / _counted;
  }

  /// The display shows 30 pictures a second: the phone saves its battery or
  /// is warm.
  bool get halved => median >= 28 && median <= 36;
}

/// The chosen [RunnerQuality], remembered on this device like the scenery's
/// motion. By default it follows the runs themselves ([ran]): full, until a
/// phone is warm or saves its battery. Only between runs: whoever starts one
/// keeps its [quality] to the end.
class RunnerQualityPreferences extends ChangeNotifier {
  RunnerQualityPreferences({
    @visibleForTesting Future<SharedPreferences> Function()? loadPreferences,
  }) : _loadPreferences = loadPreferences ?? SharedPreferences.getInstance {
    loaded = _restore();
  }

  @visibleForTesting
  static const choiceKey = 'stageRunner.quality',
      calmKey = 'stageRunner.qualityCalm';

  final Future<SharedPreferences> Function() _loadPreferences;
  RunnerQualityChoice _choice = RunnerQualityChoice.auto;

  /// What "Automatisch" has come to, and the runs in a row that speak
  /// against it.
  bool _calm = false;
  int _streak = 0;
  bool _changed = false, _disposed = false;

  RunnerQualityChoice get choice => _choice;

  /// How the next run is drawn.
  RunnerQuality get quality => switch (_choice) {
    // Never sparse by itself: that takes away what was earned.
    RunnerQualityChoice.auto => _calm ? RunnerQuality.calm : RunnerQuality.full,
    RunnerQualityChoice.full => RunnerQuality.full,
    RunnerQualityChoice.calm => RunnerQuality.calm,
    RunnerQualityChoice.sparse => RunnerQuality.sparse,
  };

  /// Completes even when storage is unavailable, using the default then.
  late final Future<void> loaded;

  Future<void> _restore() async {
    try {
      final preferences = await _loadPreferences();
      final choice = preferences.getString(choiceKey);
      final calm = preferences.getBool(calmKey);
      if (_disposed || _changed) return;
      _choice =
          RunnerQualityChoice.values.asNameMap()[choice] ??
          RunnerQualityChoice.auto;
      _calm = calm ?? false;
      if (quality != RunnerQuality.full) notifyListeners();
    } catch (_) {
      // Storage can be unavailable; the default draws everything.
    }
  }

  void setChoice(RunnerQualityChoice choice) {
    if (_disposed || _choice == choice) return;
    _changed = true;
    _choice = choice;
    notifyListeners();
    _save((preferences) => preferences.setString(choiceKey, choice.name));
  }

  /// A run is over: calm after one at half the display's rate or two uneven
  /// ones in a row, full again after three even ones in a row.
  void ran(RunnerPace pace) {
    if (_disposed || _choice != RunnerQualityChoice.auto || !pace.known) return;
    final uneven = pace.halved || pace.late > .05;
    if (uneven == _calm) {
      _streak = 0;
      return;
    }
    _streak++;
    if (_streak < (_calm ? 3 : 2) && !pace.halved) return;
    _streak = 0;
    _changed = true;
    _calm = !_calm;
    notifyListeners();
    _save((preferences) => preferences.setBool(calmKey, _calm));
  }

  /// Kept for this visit also where nothing can be stored.
  Future<void> _save(Future<bool> Function(SharedPreferences) write) async {
    try {
      await write(await _loadPreferences());
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
