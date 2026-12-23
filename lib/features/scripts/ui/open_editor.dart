import 'package:flutter/material.dart';

import '../../../app/deferred_part.dart';
import '../../../core/app_controller.dart';
import '../../../core/telemetry/perf_telemetry.dart';
import '../../../shared/navigation.dart';
import 'editor_pages.dart' deferred as pages;

final _editor = DeferredPart(
  pages.loadLibrary,
  onReady: () {
    final telemetry = PerfTelemetry.instance;
    telemetry.screenNames = {
      ...telemetry.screenNames,
      ...pages.editorScreenNames,
    };
  },
);

/// Sends what waits in `AppController.unsentScripts` without opening a page.
/// False when a play was open and left to its page. Throws when the editor
/// could not be loaded.
Future<bool> sendUnsentScripts(AppController controller) async {
  if (!_editor.ready) await _editor.load();
  return pages.sendWaitingScripts(controller);
}

/// Opens the editor of the script, at the line [blockId] when given, and
/// completes when it is closed again.
Future<void> openScriptEditor(
  BuildContext context,
  AppController controller,
  String productionId, {
  String? blockId,
}) async {
  if (!_editor.ready && !await _editor.ensure(context)) return;
  if (!context.mounted) return;
  await openPage<void>(
    context,
    pages.ScriptEditorScreen(
      controller: controller,
      productionId: productionId,
      blockId: blockId,
    ),
    fullscreen: true,
  );
}
