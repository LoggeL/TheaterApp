import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/app_controller.dart';
import '../../domain/free/free_text.dart';
import '../../domain/script_editor.dart';
import '../../state/scene_structure.dart';
import 'structure_consent.dart';
import 'structure_preview.dart';
import 'structure_status.dart';

/// Puts the free text of a scene in order: shows the lines it is to become,
/// and changes nothing before somebody takes them over.
///
/// What this device is sure about never leaves it. For the rest [structure]
/// asks Codex, the first time with the [consent] of the member; meanwhile one
/// goes on writing, and the scene says how far it is. Where nobody can be
/// asked, or with [byHand], one puts the rest right in the preview.
///
/// The preview only opens by itself as long as somebody waits for it: nothing
/// was written since, and [isHere] agrees. Otherwise it waits at the scene.
/// [onDone] hears of it once the scene is in order.
Future<void> structureScene(
  BuildContext context,
  ScriptEditor editor,
  String sceneId, {
  SceneStructure? structure,
  StructureConsent consent = const StructureConsent(null),
  bool byHand = false,
  bool Function()? isHere,
  VoidCallback? onDone,
}) async {
  while (true) {
    if (!context.mounted) return;
    final text = editor.draft(sceneId).value;
    if (text.trim().isEmpty) return;
    final found = await _planFor(
      context,
      editor,
      sceneId,
      text,
      structure: structure,
      consent: consent,
      byHand: byHand,
      isHere: isHere,
    );
    if (found == null || !context.mounted) return;
    final choice = await showStructurePreview(
      context,
      editor,
      sceneId,
      text: text,
      plan: found.plan,
      note: found.note,
    );
    switch (choice) {
      // Closed by the way: what was found stays at the scene.
      case null:
        return;
      case StructureLeft():
        structure?.cancel(sceneId);
        return;
      case StructureAgain():
        structure?.cancel(sceneId);
      case StructureTaken(:final plan):
        // What is taken over replaces the free text: nothing may come between
        // this question and the next line, or words would be lost.
        if (editor.draft(sceneId).value != text) {
          // The scene offers to try again; without a run the preview does.
          if (structure?.run(sceneId) != null) return;
          continue;
        }
        applyStructure(editor, sceneId, plan);
        structure?.cancel(sceneId);
        onDone?.call();
        return;
    }
  }
}

const _asDirection =
    'Was nicht eindeutig war, steht als Regie da. Sag dort, wer spricht.';

/// Null when there is nothing to show, or not now.
Future<({StructurePlan plan, String? note})?> _planFor(
  BuildContext context,
  ScriptEditor editor,
  String sceneId,
  String text, {
  required SceneStructure? structure,
  required StructureConsent consent,
  required bool byHand,
  required bool Function()? isHere,
}) async {
  final run = structure?.run(sceneId);
  if (run != null && !byHand) {
    if (run.state == StructureState.running) return null;
    final plan = run.plan;
    if (plan != null && !structure!.isOutdated(sceneId) && run.text == text) {
      return (plan: plan, note: null);
    }
  }
  if (run != null) structure!.cancel(sceneId);

  final here = planLocally(text, editor.source);
  if (here.sure) return (plan: here, note: null);
  if (byHand || structure == null || !structure.allowed) {
    return (plan: here, note: _asDirection);
  }
  final alone = (
    plan: here,
    // Nobody there, or enough for today: the server says no more.
    note: 'Codex hilft gerade nicht. $_asDirection',
  );
  if (!structure.available) return alone;

  final given = await consent.isGiven;
  if (!context.mounted) return null;
  if (!given) {
    final answer = await askStructureConsent(context);
    switch (answer) {
      case null:
        return null;
      case ConsentAnswer.byHand:
        return (plan: here, note: _asDirection);
      case ConsentAnswer.agreed:
        await consent.give();
    }
  }
  final before = _written(editor);
  // Not after the answer to the first question: called off and begun again
  // meanwhile, it would be the run of somebody else.
  unawaited(structure.start(sceneId, text));
  await _finished(structure, sceneId);
  final now = structure.run(sceneId);
  // The scene itself says the rest.
  if (!context.mounted || now == null) return null;
  final waits =
      (ModalRoute.isCurrentOf(context) ?? true) &&
      (isHere?.call() ?? true) &&
      _written(editor) == before;
  if (!waits) return null;
  if (now.reason == StructureFailure.unavailable) {
    structure.cancel(sceneId);
    return alone;
  }
  final plan = now.plan;
  return plan == null ? null : (plan: plan, note: null);
}

/// Completes when nothing is going on with the scene any more.
Future<void> _finished(SceneStructure structure, String sceneId) {
  final done = Completer<void>();
  void look() {
    if (structure.run(sceneId)?.state == StructureState.running) return;
    structure.removeListener(look);
    if (!done.isCompleted) done.complete();
  }

  structure.addListener(look);
  look();
  return done.future;
}

/// Another number once somebody has written anything in the script.
int _written(ScriptEditor editor) {
  final source = editor.source;
  return Object.hash(
    Object.hashAll([
      for (final block in source.blocks) ...[
        block.id,
        block.kind,
        block.text,
        ...block.roles,
      ],
    ]),
    Object.hashAll([
      for (final scene in source.scenes) ...[
        scene.id,
        scene.title,
        scene.draft,
      ],
    ]),
  );
}

/// Puts the scenes of one editor in order, as long as its page is open: what
/// the page of a scene needs for it.
class SceneStructuring {
  /// [page] is that of the editor. A button in the scene would not do, it is
  /// gone as soon as the scene shows how far it is.
  SceneStructuring(
    this.page,
    this.editor, {
    AppController? controller,
    this.isHere,
    this.onDone,
    @visibleForTesting SceneStructure? runs,
  }) : runs =
           runs ??
           (controller == null ? null : SceneStructure(controller, editor)),
       _consent = StructureConsent(controller?.scriptBackend);

  final BuildContext page;
  final ScriptEditor editor;

  /// Null where nobody can be asked.
  final SceneStructure? runs;
  final StructureConsent _consent;

  /// Whether the scenes are in front at the moment.
  final bool Function()? isHere;
  final VoidCallback? onDone;

  Future<void> start(String sceneId, {bool byHand = false}) => structureScene(
    page,
    editor,
    sceneId,
    structure: runs,
    consent: _consent,
    byHand: byHand,
    isHere: isHere,
    onDone: onDone,
  );

  /// What the head of the scene says about it; null when nothing is going on.
  Widget? headOf(String sceneId) => runs?.run(sceneId) == null
      ? null
      : StructureStatus(
          structure: runs,
          sceneId: sceneId,
          onStructure: ({byHand = false}) =>
              unawaited(start(sceneId, byHand: byHand)),
        );

  void dispose() => runs?.dispose();
}
