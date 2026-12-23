/// The game itself with all its pages. Imported only deferred, by
/// `open_games.dart`: on the web it is a file of its own, so the start does
/// not wait for it. `test/deferred_parts_test.dart` holds that.
library;

import 'admin_skin_viewer.dart' show AdminSkinViewerScreen;
import 'figure_detail.dart' show FigureDetailPage;
import 'runner/runner_ranking.dart' show RunnerRankingScreen;
import 'runner_weekly.dart' show RunnerWeeklyScreen;
import 'stage_runner_screen.dart' show StageRunnerScreen;
import 'wardrobe_screen.dart' show WardrobeScreen;

export 'admin_release_schedule.dart' show openAdminReleaseSchedule;
export 'admin_skin_viewer.dart' show openAdminSkinViewer;
export 'stage_runner_screen.dart' show openStageRunner;

/// The page [openStageRunner] opens.
const Type gamePage = StageRunnerScreen;

/// Goes with `perfScreenNames` in `lib/app/perf_screens.dart`.
const Map<Type, String> gameScreenNames = {
  AdminSkinViewerScreen: 'AdminSkinViewerScreen',
  FigureDetailPage: 'FigureDetailPage',
  RunnerRankingScreen: 'RunnerRankingScreen',
  RunnerWeeklyScreen: 'RunnerWeeklyScreen',
  StageRunnerScreen: 'StageRunnerScreen',
  WardrobeScreen: 'WardrobeScreen',
};
