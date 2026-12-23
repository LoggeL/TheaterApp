import 'package:flutter/material.dart';

import '../../../app/deferred_part.dart';
import '../../../core/app_controller.dart';
import '../../../core/telemetry/perf_telemetry.dart';
import 'game_pages.dart' deferred as pages;

final _game = DeferredPart(
  pages.loadLibrary,
  onReady: () {
    final telemetry = PerfTelemetry.instance;
    telemetry.screenNames = {
      ...telemetry.screenNames,
      ...pages.gameScreenNames,
    };
  },
);

/// Loads the game ahead of its first use.
void prepareGame() => _game.prepare();

/// Whether a page of this type is the game's own. Before the game is loaded
/// there is none.
bool isGamePage(Type? type) => _game.ready && type == pages.gamePage;

/// Opens the stage runner, at once if it is loaded.
Future<void> openStageRunner(
  BuildContext context,
  AppController controller,
) async {
  if (_game.ready || await _game.ensure(context)) {
    if (context.mounted) await pages.openStageRunner(context, controller);
  }
}

/// Opens the Skin-Viewer for admins.
Future<void> openAdminSkinViewer(
  BuildContext context,
  AppController controller,
) async {
  if (_game.ready || await _game.ensure(context)) {
    if (context.mounted) await pages.openAdminSkinViewer(context, controller);
  }
}

/// Opens the dates of the drops for admins.
Future<void> openAdminReleaseSchedule(
  BuildContext context,
  AppController controller,
) async {
  if (_game.ready || await _game.ensure(context)) {
    if (context.mounted) {
      await pages.openAdminReleaseSchedule(context, controller);
    }
  }
}
