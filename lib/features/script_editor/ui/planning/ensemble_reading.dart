import 'package:flutter/material.dart';

import '../../../../core/app_controller.dart';
import '../../../casting/domain/casting.dart';
import '../../domain/planning/ensemble_plan.dart';
import '../../domain/script_editor.dart';
import '../../domain/story/story_access.dart';
import '../../domain/story/story_edits.dart';
import 'planning_parts.dart';

/// Who plays what, with the members and the casting of the app where they are
/// known. The wishes of the author are only in it with [wishes], and for
/// whoever may see them.
EnsembleCast readEnsembleCast(
  ScriptEditor editor,
  AppController? controller, {
  bool wishes = true,
}) {
  final record = controller?.productionRecords
      .where((p) => p['id'] == editor.productionId)
      .firstOrNull;
  return EnsembleCast(
    members: controller?.members ?? const [],
    casting: record == null
        ? const {}
        : ProductionCast.fromRecord(record).casting,
    figures: wishes && editor.access.value.sees(StoryArea.wishes)
        ? editor.story.figures
        : const [],
  );
}

/// Reads the plan for the print sheet, with the wishes or without.
typedef ReadEnsemble = EnsemblePlan Function({required bool wishes});

ReadEnsemble ensembleReader(ScriptEditor editor, AppController? controller) =>
    ({required wishes}) => EnsemblePlan.of(
      editor.source.played,
      readEnsembleCast(editor, controller, wishes: wishes),
    );

/// Who plays what in which scene, read again after a change of the script, of
/// the members or of the casting.
class EnsemblePlanBuilder extends StatefulWidget {
  const EnsemblePlanBuilder({
    super.key,
    required this.editor,
    this.controller,
    required this.builder,
  });
  final ScriptEditor editor;
  final AppController? controller;
  final Widget Function(BuildContext context, EnsemblePlan plan) builder;

  @override
  State<EnsemblePlanBuilder> createState() => _EnsemblePlanBuilderState();
}

class _EnsemblePlanBuilderState extends State<EnsemblePlanBuilder> {
  int? _version;

  /// Goes up with every change of the casting, for the plan to be made again.
  int _castings = 0;

  @override
  void initState() {
    super.initState();
    _version = widget.controller?.dataVersion;
    widget.controller?.addListener(_synced);
    widget.editor.access.addListener(_again);
  }

  @override
  void didUpdateWidget(EnsemblePlanBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_synced);
      widget.controller?.addListener(_synced);
      _castings++;
    }
    if (oldWidget.editor != widget.editor) {
      oldWidget.editor.access.removeListener(_again);
      widget.editor.access.addListener(_again);
      _castings++;
    }
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_synced);
    widget.editor.access.removeListener(_again);
    super.dispose();
  }

  void _again() => setState(() => _castings++);
  void _synced() {
    if (_version == widget.controller?.dataVersion) return;
    _version = widget.controller?.dataVersion;
    _again();
  }

  @override
  Widget build(BuildContext context) => SourceBuilder(
    key: ValueKey(_castings),
    editor: widget.editor,
    // The wishes are on cards.
    cards: true,
    make: (source) => EnsemblePlan.of(
      source.played,
      readEnsembleCast(widget.editor, widget.controller),
    ),
    builder: widget.builder,
  );
}
