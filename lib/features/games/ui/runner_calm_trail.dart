import '../domain/stage_runner.dart';
import 'runner_trail.dart';
import 'shine.dart';
import 'stage_runner_art.dart';

/// The trail of a run that is drawn calmer (`RunnerQuality`): half of what
/// the worn effect leaves, or none of it. A shiny figure keeps its golden rim,
/// but the rim stands still and no light sweeps over it, for which the figure
/// is drawn into a layer of its own. The run itself knows nothing of it.
class RunnerCalmTrail extends RunnerTrail {
  RunnerCalmTrail({this.trail = true});

  /// Whether half of the trail stays.
  final bool trail;
  bool _rests = false;

  /// Always the same moment between two sweeps.
  @override
  double get time => (sheenSweep + sheenPeriod) / 2;

  /// What is there already moves on; something new comes every other frame.
  @override
  void update(double dt, StageRunner game, RunnerEffectStyle? style) {
    _rests = !_rests;
    super.update(dt, game, trail && !_rests ? style : null);
  }
}
