import '../data/story_ai_client.dart';
import 'planning/scene_plan.dart' show sceneName;
import 'script_editor.dart';
import 'script_source.dart';
import 'story/story_book.dart';
import 'story/story_edits.dart';
import 'story/story_words.dart';

/// Explicit server limits for non-card script fields (never silently truncate).
const storyAiSceneSummaryLimit = 5000;
const storyAiBlockTextLimit = 20000;
const storyAiSceneDraftLimit = 60000;

/// Strict allowlist for figure card suggestions. Never allows `title`, `text`,
/// `people`, `guest`, or `role` so role names/descriptions cannot be touched.
const allowedFigureAiFields = <String>{
  'age',
  'job',
  'look',
  'traits',
  'want',
  'need',
  'fear',
  'secret',
  'past',
  'voice',
  'arc',
};

/// Outcome of a synchronous, guarded AI adoption attempt.
enum StoryAiApplyStatus {
  applied,
  alreadySame,
  alreadyFilled,
  conflict,
  outdated,
  overlapping,
  tooLong,
  missing,
  notAllowed,
}

/// Recorded UTF-16 delta from an applied proofread replacement, used to adjust
/// later spans on the same target block or free-text draft.
typedef ProofreadDelta = ({int start, int end, int delta});

/// Target identifier for proofread edits on one block or one free-text scene.
String proofreadTargetKey(ProofreadResult result, ProofreadFinding finding) =>
    result.inDraft
        ? 'draft:${result.sceneId}'
        : 'block:${finding.blockId ?? ''}';

/// Result of locating a proofread finding against live editor text.
typedef ProofreadCheck = ({
  StoryAiApplyStatus status,
  int? start,
  int? end,
  String? liveText,
});

final _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);

bool _isWordChar(String text, int index) {
  if (index < 0 || index >= text.length) return false;
  return _wordChar.hasMatch(text[index]);
}

/// Finds all occurrences of [quote] in [text], requiring Unicode word
/// boundaries on any edge where [quote] begins or ends with a word character.
List<({int start, int end})> findBoundedMatches(String text, String quote) {
  if (quote.isEmpty || text.isEmpty) return const [];
  final checkLeft = _wordChar.hasMatch(quote[0]);
  final checkRight = _wordChar.hasMatch(quote[quote.length - 1]);
  final matches = <({int start, int end})>[];
  var from = 0;
  while (from <= text.length - quote.length) {
    final at = text.indexOf(quote, from);
    if (at < 0) break;
    final end = at + quote.length;
    final leftOk = !checkLeft || !_isWordChar(text, at - 1);
    final rightOk = !checkRight || !_isWordChar(text, end);
    if (leftOk && rightOk) matches.add((start: at, end: end));
    from = at + 1;
  }
  return matches;
}

/// Finds the offset of [quote] in free-text [draft] for jump navigation.
int findDraftJumpOffset(String draft, {int? start, String quote = ''}) {
  if (draft.isEmpty) return 0;
  if (start != null && start >= 0 && start <= draft.length) {
    if (quote.isEmpty ||
        (start + quote.length <= draft.length &&
            draft.substring(start, start + quote.length) == quote)) {
      return start;
    }
  }
  if (quote.isNotEmpty) {
    final bounded = findBoundedMatches(draft, quote);
    if (bounded.isNotEmpty) return bounded.first.start;
    final plain = draft.indexOf(quote);
    if (plain >= 0) return plain;
  }
  return start?.clamp(0, draft.length) ?? 0;
}

/// Checks whether [finding] can still be applied to the live [editor] state.
/// Synchronous with zero `await`s; checks `inDraft` match, open conflicts,
/// overlapping earlier fixes, live quote match, and field length cap.
ProofreadCheck checkProofreadFinding(
  ScriptEditor editor,
  ProofreadResult result,
  ProofreadFinding finding, {
  List<ProofreadDelta> deltas = const [],
}) {
  if (!finding.canSuggestFix || finding.quote.isEmpty) {
    return (
      status: StoryAiApplyStatus.notAllowed,
      start: null,
      end: null,
      liveText: null,
    );
  }
  final source = editor.source;
  final scene = source.scenes.where((s) => s.id == result.sceneId).firstOrNull;
  if (scene == null || scene.parked) {
    return (
      status: StoryAiApplyStatus.missing,
      start: null,
      end: null,
      liveText: null,
    );
  }
  // Never fall back across free-text / structured modes.
  if (scene.isFree != result.inDraft) {
    return (
      status: StoryAiApplyStatus.outdated,
      start: null,
      end: null,
      liveText: null,
    );
  }

  final String liveText;
  final int limit;
  if (result.inDraft) {
    final hasConflict = editor.textConflicts.any(
      (c) =>
          c.type == EntryType.scene &&
          c.entry == result.sceneId &&
          c.field == 'draft',
    );
    if (hasConflict) {
      return (
        status: StoryAiApplyStatus.conflict,
        start: null,
        end: null,
        liveText: null,
      );
    }
    liveText = editor.draft(result.sceneId).value;
    limit = storyAiSceneDraftLimit;
  } else {
    final blockId = finding.blockId;
    if (blockId == null) {
      return (
        status: StoryAiApplyStatus.missing,
        start: null,
        end: null,
        liveText: null,
      );
    }
    final block = editor.block(blockId).value;
    if (block == null || block.sceneId != result.sceneId) {
      return (
        status: StoryAiApplyStatus.missing,
        start: null,
        end: null,
        liveText: null,
      );
    }
    final hasConflict =
        editor.conflicts.any((c) => c.id == blockId) ||
        editor.textConflicts.any(
          (c) =>
              c.type == EntryType.block &&
              c.entry == blockId &&
              c.field == 'text',
        );
    if (hasConflict) {
      return (
        status: StoryAiApplyStatus.conflict,
        start: null,
        end: null,
        liveText: null,
      );
    }
    liveText = block.text;
    limit = storyAiBlockTextLimit;
  }

  final replacement = plainText(finding.replacement!);
  int? resolvedStart, resolvedEnd;

  if (finding.start case final origStart?) {
    final origEnd = finding.end;
    if (origEnd != null && origEnd >= origStart) {
      var shift = 0;
      for (final d in deltas) {
        final overlaps = origStart < d.end && d.start < origEnd;
        if (overlaps) {
          return (
            status: StoryAiApplyStatus.overlapping,
            start: null,
            end: null,
            liveText: liveText,
          );
        }
        if (d.end <= origStart) shift += d.delta;
      }
      final adjStart = origStart + shift;
      final adjEnd = origEnd + shift;
      if (adjStart >= 0 &&
          adjEnd <= liveText.length &&
          liveText.substring(adjStart, adjEnd) == finding.quote) {
        resolvedStart = adjStart;
        resolvedEnd = adjEnd;
      }
    }
  }

  // Fallback: unique word-bounded occurrence when not ambiguous.
  if (resolvedStart == null || resolvedEnd == null) {
    if (replacement.isNotEmpty &&
        findBoundedMatches(liveText, replacement).isNotEmpty) {
      return (
        status: StoryAiApplyStatus.outdated,
        start: null,
        end: null,
        liveText: liveText,
      );
    }
    final matches = findBoundedMatches(liveText, finding.quote);
    if (matches.length == 1) {
      resolvedStart = matches.single.start;
      resolvedEnd = matches.single.end;
    } else {
      return (
        status: StoryAiApplyStatus.outdated,
        start: null,
        end: null,
        liveText: liveText,
      );
    }
  }

  // If replacement contains quote (e.g. "weiß" -> "weiß," or "das" -> "dass"),
  // check whether the live text already has the replacement at this spot so
  // re-applying after reopening the editor or manual fixing never corrupts it.
  if (replacement.isNotEmpty && replacement != finding.quote) {
    for (
      var k = replacement.indexOf(finding.quote);
      k != -1;
      k = replacement.indexOf(finding.quote, k + 1)
    ) {
      final candidate = resolvedStart - k;
      if (candidate >= 0 &&
          candidate + replacement.length <= liveText.length &&
          liveText.startsWith(replacement, candidate)) {
        return (
          status: StoryAiApplyStatus.alreadySame,
          start: candidate,
          end: candidate + replacement.length,
          liveText: liveText,
        );
      }
    }
  }

  if (liveText.substring(resolvedStart, resolvedEnd) == replacement) {
    return (
      status: StoryAiApplyStatus.alreadySame,
      start: resolvedStart,
      end: resolvedEnd,
      liveText: liveText,
    );
  }

  final nextLength =
      liveText.length - (resolvedEnd - resolvedStart) + replacement.length;
  if (nextLength > limit) {
    return (
      status: StoryAiApplyStatus.tooLong,
      start: resolvedStart,
      end: resolvedEnd,
      liveText: liveText,
    );
  }

  return (
    status: StoryAiApplyStatus.applied,
    start: resolvedStart,
    end: resolvedEnd,
    liveText: liveText,
  );
}

/// Applies one proofread suggestion in a single discrete undo step (`together`).
({StoryAiApplyStatus status, ProofreadDelta? delta}) applyProofreadFinding(
  ScriptEditor editor,
  ProofreadResult result,
  ProofreadFinding finding, {
  List<ProofreadDelta> deltas = const [],
}) {
  final check = checkProofreadFinding(editor, result, finding, deltas: deltas);
  if (check.status != StoryAiApplyStatus.applied) {
    return (status: check.status, delta: null);
  }
  final live = check.liveText!;
  final start = check.start!, end = check.end!;
  final replacement = plainText(finding.replacement!);
  final updated = live.replaceRange(start, end, replacement);
  editor.together(() {
    if (result.inDraft) {
      editor.updateScene(result.sceneId, draft: updated);
    } else {
      editor.updateBlock(finding.blockId!, text: updated);
    }
  });
  final delta = (
    start: finding.start ?? start,
    end: finding.end ?? end,
    delta: replacement.length - (end - start),
  );
  return (status: StoryAiApplyStatus.applied, delta: delta);
}

/// Applies multiple selected proofread findings back-to-front per target in
/// ONE discrete undo step (`together`), locking overlapping spans.
({
  Map<String, StoryAiApplyStatus> statuses,
  Map<String, List<ProofreadDelta>> deltas,
}) applyProofreadFindings(
  ScriptEditor editor,
  ProofreadResult result,
  List<ProofreadFinding> findings, {
  Map<String, List<ProofreadDelta>> existingDeltas = const {},
}) {
  final statuses = <String, StoryAiApplyStatus>{};
  final newDeltas = <String, List<ProofreadDelta>>{};
  final byTarget = <String, List<ProofreadFinding>>{};
  for (final f in findings) {
    (byTarget[proofreadTargetKey(result, f)] ??= []).add(f);
  }

  final pendingWrites = <({bool inDraft, String id, String text})>[];

  for (final MapEntry(key: target, value: group) in byTarget.entries) {
    final prevDeltas = existingDeltas[target] ?? const [];
    final resolved =
        <({ProofreadFinding finding, int start, int end, String replacement})>[];
    String? liveText;
    for (final f in group) {
      final check = checkProofreadFinding(
        editor,
        result,
        f,
        deltas: prevDeltas,
      );
      if (check.status != StoryAiApplyStatus.applied) {
        statuses[f.id] = check.status;
        continue;
      }
      liveText ??= check.liveText!;
      resolved.add((
        finding: f,
        start: check.start!,
        end: check.end!,
        replacement: plainText(f.replacement!),
      ));
    }
    if (resolved.isEmpty || liveText == null) continue;

    // Sort by start ascending to detect overlaps cleanly.
    resolved.sort((a, b) => a.start.compareTo(b.start));
    final nonOverlapping =
        <({ProofreadFinding finding, int start, int end, String replacement})>[];
    for (final item in resolved) {
      if (nonOverlapping.isNotEmpty && item.start < nonOverlapping.last.end) {
        statuses[item.finding.id] = StoryAiApplyStatus.overlapping;
        continue;
      }
      nonOverlapping.add(item);
    }
    if (nonOverlapping.isEmpty) continue;

    // Compute combined length check before writing anything.
    var nextLength = liveText.length;
    for (final item in nonOverlapping) {
      nextLength += item.replacement.length - (item.end - item.start);
    }
    final limit =
        result.inDraft ? storyAiSceneDraftLimit : storyAiBlockTextLimit;
    if (nextLength > limit) {
      for (final item in nonOverlapping) {
        statuses[item.finding.id] = StoryAiApplyStatus.tooLong;
      }
      continue;
    }

    // Apply back-to-front on the target string.
    var updated = liveText;
    for (final item in nonOverlapping.reversed) {
      updated = updated.replaceRange(item.start, item.end, item.replacement);
      statuses[item.finding.id] = StoryAiApplyStatus.applied;
      (newDeltas[target] ??= []).add((
        start: item.finding.start ?? item.start,
        end: item.finding.end ?? item.end,
        delta: item.replacement.length - (item.end - item.start),
      ));
    }
    pendingWrites.add((
      inDraft: result.inDraft,
      id: result.inDraft ? result.sceneId : nonOverlapping.first.finding.blockId!,
      text: updated,
    ));
  }

  if (pendingWrites.isNotEmpty) {
    editor.together(() {
      for (final write in pendingWrites) {
        if (write.inDraft) {
          editor.updateScene(write.id, draft: write.text);
        } else {
          editor.updateBlock(write.id, text: write.text);
        }
      }
    });
  }

  return (statuses: statuses, deltas: newDeltas);
}

// ----------------------------------------------------------------- Figures

/// Finds the existing figure matching [proposal] by `roleId`, existing role
/// name (`roleCalled`), or existing idea card name — preventing duplicates.
Figure? resolveFigureForProposal(ScriptEditor editor, FigureProposal proposal) {
  final book = StoryBook.of(editor.source);
  if (proposal.roleId case final roleId?) {
    if (book.figure(roleRef(roleId)) case final figure?) return figure;
  }
  final cleanName = proposal.name.trim();
  if (cleanName.isEmpty) return null;
  if (editor.roleCalled(cleanName) case final role?) {
    if (book.figure(roleRef(role.id)) case final figure?) return figure;
  }
  final key = roleName(cleanName);
  for (final figure in book.figures) {
    if (roleName(figure.name) == key) return figure;
  }
  return null;
}

/// Whether [field] supports appending (`CardFieldKind.text` in allowlist).
bool canAppendFigureField(String field) =>
    allowedFigureAiFields.contains(field) &&
    cardFields[field] == CardFieldKind.text;

/// Live synchronous check for adopting one figure field suggestion.
StoryAiApplyStatus checkFigureSuggestion(
  ScriptEditor editor,
  FigureProposal proposal,
  FigureFieldSuggestion suggestion, {
  bool append = false,
}) {
  final field = suggestion.field;
  if (!allowedFigureAiFields.contains(field)) {
    return StoryAiApplyStatus.notAllowed;
  }
  if (append && !canAppendFigureField(field)) {
    return StoryAiApplyStatus.notAllowed;
  }
  final kind = cardFields[field];
  final limit = cardFieldLimit(field);
  if (kind == null || limit <= 0) return StoryAiApplyStatus.notAllowed;

  final value = plainText(
    suggestion.value,
    line: kind == CardFieldKind.line,
  ).trim();
  if (value.isEmpty) return StoryAiApplyStatus.missing;

  final figure = resolveFigureForProposal(editor, proposal);
  if (figure == null) {
    final name = plainText(proposal.name, line: true).trim();
    if (name.isEmpty) return StoryAiApplyStatus.missing;
    if (name.length > cardFieldLimit('title') || value.length > limit) {
      return StoryAiApplyStatus.tooLong;
    }
    return StoryAiApplyStatus.applied;
  }

  if (figure.card case final card?) {
    final hasConflict = editor.textConflicts.any(
      (c) =>
          c.type == EntryType.card &&
          c.entry == card.id &&
          c.field == field,
    );
    if (hasConflict) return StoryAiApplyStatus.conflict;
  }

  final current = figure[field].trim();
  if (current == value) return StoryAiApplyStatus.alreadySame;
  if (append && current.isNotEmpty) {
    if (current.contains(value)) return StoryAiApplyStatus.alreadySame;
    final combined = '$current\n\n$value';
    if (combined.length > limit) return StoryAiApplyStatus.tooLong;
    return StoryAiApplyStatus.applied;
  }
  if (value.length > limit) return StoryAiApplyStatus.tooLong;
  return StoryAiApplyStatus.applied;
}

/// Adopts one figure field suggestion in a single discrete undo step.
StoryAiApplyStatus applyFigureSuggestion(
  ScriptEditor editor,
  FigureProposal proposal,
  FigureFieldSuggestion suggestion, {
  bool append = false,
}) {
  final status = checkFigureSuggestion(
    editor,
    proposal,
    suggestion,
    append: append,
  );
  if (status != StoryAiApplyStatus.applied) return status;

  final field = suggestion.field;
  final value = plainText(
    suggestion.value,
    line: cardFields[field] == CardFieldKind.line,
  ).trim();
  final figure = resolveFigureForProposal(editor, proposal);

  editor.together(() {
    if (figure != null) {
      final current = figure[field].trim();
      final next = append && current.isNotEmpty ? '$current\n\n$value' : value;
      // Verify ref exists in StoryBook before writing.
      if (editor.story.figure(figure.ref) != null) {
        editor.writeFigure(figure.ref, {field: next});
      }
    } else {
      final name = plainText(proposal.name, line: true).trim();
      editor.addFigure(name, fields: {field: value});
    }
  });
  return StoryAiApplyStatus.applied;
}

// ------------------------------------------------------ Strands & Timeline

String _validPlayedScene(ScriptSource source, String? sceneId) {
  if (sceneId == null || sceneId.isEmpty) return '';
  final scene = source.scenes.where((s) => s.id == sceneId).firstOrNull;
  if (scene == null || scene.parked) return '';
  return scene.id;
}

String _validBeatStep(String step) => beatSteps.containsKey(step) ? step : '';

String _cleanCardField(String field, String value) =>
    plainText(value, line: cardFields[field] == CardFieldKind.line).trim();

bool _fitsCardField(String field, String cleanValue) {
  if (cleanValue.isEmpty) return true;
  final limit = cardFieldLimit(field);
  return limit > 0 && cleanValue.length <= limit;
}

String _norm(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Finds an existing strand card with the same normalized title.
StoryCard? findMatchingStrand(StoryBook book, String title) {
  final target = _norm(title);
  if (target.isEmpty) return null;
  for (final strand in book.strands) {
    if (_norm(strand.title) == target) return strand;
  }
  return null;
}

/// Finds an existing beat in [strandId] with the same normalized title (and
/// matching scene if specified).
StoryCard? findMatchingBeat(
  StoryBook book,
  String strandId,
  BeatProposal beat,
) {
  final target = _norm(beat.title);
  if (target.isEmpty) return null;
  final scene = _validPlayedScene(book.source, beat.sceneId);
  for (final existing in book.beatsOf(strandId)) {
    if (_norm(existing.title) == target &&
        (scene.isEmpty || existing.scene.isEmpty || existing.scene == scene)) {
      return existing;
    }
  }
  return null;
}

/// Finds an existing timeline event with the same normalized title and `when`.
StoryCard? findMatchingEvent(StoryBook book, EventProposal event) {
  final title = _norm(event.title), when = _norm(event.when);
  if (title.isEmpty) return null;
  for (final existing in book.events) {
    if (_norm(existing.title) == title &&
        (when.isEmpty || _norm(existing['when']) == when)) {
      return existing;
    }
  }
  return null;
}

/// Adopts a suggested strand (and optionally its un-adopted beats) in ONE
/// discrete undo step (`together`). Validates all card field limits first.
({
  StoryAiApplyStatus status,
  String? strandId,
  Map<String, String> beatIds,
}) applyStrandProposal(
  ScriptEditor editor,
  StrandProposal strand, {
  bool withBeats = true,
  Set<String> skipBeatIds = const {},
}) {
  final title = _cleanCardField('title', strand.title);
  if (title.isEmpty) {
    return (status: StoryAiApplyStatus.missing, strandId: null, beatIds: {});
  }
  final extras = <String, String>{
    'text': _cleanCardField('text', strand.text),
    'question': _cleanCardField('question', strand.question),
    'stakes': _cleanCardField('stakes', strand.stakes),
    'conflict': _cleanCardField('conflict', strand.conflict),
    'outcome': _cleanCardField('outcome', strand.outcome),
  };
  if (!_fitsCardField('title', title) ||
      extras.entries.any((e) => !_fitsCardField(e.key, e.value))) {
    return (status: StoryAiApplyStatus.tooLong, strandId: null, beatIds: {});
  }

  final beatsToAdd = withBeats
      ? [
          for (final beat in strand.beats)
            if (!skipBeatIds.contains(beat.id)) beat,
        ]
      : const <BeatProposal>[];

  for (final beat in beatsToAdd) {
    final bTitle = _cleanCardField('title', beat.title);
    final bText = _cleanCardField('text', beat.text);
    if (!_fitsCardField('title', bTitle) || !_fitsCardField('text', bText)) {
      return (status: StoryAiApplyStatus.tooLong, strandId: null, beatIds: {});
    }
  }

  late String strandId;
  final beatIds = <String, String>{};
  editor.together(() {
    strandId = editor.addStrand(title: title);
    final nonEmpty = {
      for (final e in extras.entries)
        if (e.value.isNotEmpty) e.key: e.value,
    };
    if (nonEmpty.isNotEmpty) editor.updateCard(strandId, nonEmpty);
    for (final beat in beatsToAdd) {
      final bTitle = _cleanCardField('title', beat.title);
      final bText = _cleanCardField('text', beat.text);
      if (bTitle.isEmpty && bText.isEmpty) continue;
      final scene = _validPlayedScene(editor.source, beat.sceneId);
      final step = _validBeatStep(beat.step);
      final id = editor.addBeat(
        strand: strandId,
        scene: scene,
        title: bTitle,
        text: bText,
      );
      if (step.isNotEmpty) editor.updateCard(id, {'step': step});
      beatIds[beat.id] = id;
    }
  });
  return (
    status: StoryAiApplyStatus.applied,
    strandId: strandId,
    beatIds: beatIds,
  );
}

/// Adopts a single beat into an existing strand (or creates its parent strand
/// in the same `together` step if not yet present).
({StoryAiApplyStatus status, String? strandId, String? beatId})
applyBeatProposal(
  ScriptEditor editor,
  StrandProposal strand,
  BeatProposal beat, {
  String? existingStrandId,
}) {
  final bTitle = _cleanCardField('title', beat.title);
  final bText = _cleanCardField('text', beat.text);
  if (bTitle.isEmpty && bText.isEmpty) {
    return (status: StoryAiApplyStatus.missing, strandId: null, beatId: null);
  }
  if (!_fitsCardField('title', bTitle) || !_fitsCardField('text', bText)) {
    return (status: StoryAiApplyStatus.tooLong, strandId: null, beatId: null);
  }

  final book = StoryBook.of(editor.source);
  String? targetStrand;
  if (existingStrandId != null &&
      editor.card(existingStrandId)?.kind == CardKind.strand) {
    targetStrand = existingStrandId;
  } else {
    targetStrand = findMatchingStrand(book, strand.title)?.id;
  }

  final sTitle = _cleanCardField('title', strand.title);
  final sExtras = <String, String>{
    'text': _cleanCardField('text', strand.text),
    'question': _cleanCardField('question', strand.question),
    'stakes': _cleanCardField('stakes', strand.stakes),
    'conflict': _cleanCardField('conflict', strand.conflict),
    'outcome': _cleanCardField('outcome', strand.outcome),
  };
  if (targetStrand == null) {
    if (sTitle.isEmpty) {
      return (status: StoryAiApplyStatus.missing, strandId: null, beatId: null);
    }
    if (!_fitsCardField('title', sTitle) ||
        sExtras.entries.any((e) => !_fitsCardField(e.key, e.value))) {
      return (status: StoryAiApplyStatus.tooLong, strandId: null, beatId: null);
    }
  }

  late String usedStrandId, beatId;
  editor.together(() {
    if (targetStrand != null) {
      usedStrandId = targetStrand;
    } else {
      usedStrandId = editor.addStrand(title: sTitle);
      final nonEmpty = {
        for (final e in sExtras.entries)
          if (e.value.isNotEmpty) e.key: e.value,
      };
      if (nonEmpty.isNotEmpty) editor.updateCard(usedStrandId, nonEmpty);
    }
    final scene = _validPlayedScene(editor.source, beat.sceneId);
    final step = _validBeatStep(beat.step);
    beatId = editor.addBeat(
      strand: usedStrandId,
      scene: scene,
      title: bTitle,
      text: bText,
    );
    if (step.isNotEmpty) editor.updateCard(beatId, {'step': step});
  });
  return (
    status: StoryAiApplyStatus.applied,
    strandId: usedStrandId,
    beatId: beatId,
  );
}

/// Adopts one timeline event (`title`, `when`, `text`, valid played `scene`) in
/// ONE discrete undo step (`together`).
({StoryAiApplyStatus status, String? eventId}) applyEventProposal(
  ScriptEditor editor,
  EventProposal event,
) {
  final title = _cleanCardField('title', event.title);
  final when = _cleanCardField('when', event.when);
  final text = _cleanCardField('text', event.text);
  if (title.isEmpty && text.isEmpty) {
    return (status: StoryAiApplyStatus.missing, eventId: null);
  }
  if (!_fitsCardField('title', title) ||
      !_fitsCardField('when', when) ||
      !_fitsCardField('text', text)) {
    return (status: StoryAiApplyStatus.tooLong, eventId: null);
  }
  late String id;
  editor.together(() {
    final scene = _validPlayedScene(editor.source, event.sceneId);
    id = editor.addEvent(title: title, when: when);
    final more = <String, Object?>{
      if (text.isNotEmpty) 'text': text,
      if (scene.isNotEmpty) 'scene': scene,
    };
    if (more.isNotEmpty) editor.updateCard(id, more);
  });
  return (status: StoryAiApplyStatus.applied, eventId: id);
}

// ----------------------------------------------------------------- Summary

StoryAiApplyStatus checkConceptField(
  ScriptEditor editor,
  String field,
  String value, {
  bool append = false,
}) {
  if (field != 'logline' && field != 'text') {
    return StoryAiApplyStatus.notAllowed;
  }
  final clean = _cleanCardField(field, value);
  if (clean.isEmpty) return StoryAiApplyStatus.missing;
  final hasConflict = editor.textConflicts.any(
    (c) =>
        c.type == EntryType.card &&
        c.entry == conceptId &&
        c.field == field,
  );
  if (hasConflict) return StoryAiApplyStatus.conflict;
  final current = (editor.card(conceptId)?[field] ?? '').trim();
  if (current == clean) return StoryAiApplyStatus.alreadySame;
  final next = append && current.isNotEmpty ? '$current\n\n$clean' : clean;
  if (append && current.isNotEmpty && current.contains(clean)) {
    return StoryAiApplyStatus.alreadySame;
  }
  final limit = cardFieldLimit(field);
  if (limit <= 0 || next.length > limit) return StoryAiApplyStatus.tooLong;
  return StoryAiApplyStatus.applied;
}

/// Adopts [logline] into the concept card's `logline` field (undoable).
StoryAiApplyStatus applyConceptLogline(ScriptEditor editor, String logline) {
  final status = checkConceptField(editor, 'logline', logline);
  if (status != StoryAiApplyStatus.applied) return status;
  final clean = _cleanCardField('logline', logline);
  editor.together(() => editor.writeConcept({'logline': clean}));
  return StoryAiApplyStatus.applied;
}

/// Adopts [synopsis] into the concept card's `text` ("Exposé") field (undoable).
/// Never writes to a nonexistent `synopsis` field.
StoryAiApplyStatus applyConceptSynopsis(
  ScriptEditor editor,
  String synopsis, {
  bool append = false,
}) {
  final status = checkConceptField(editor, 'text', synopsis, append: append);
  if (status != StoryAiApplyStatus.applied) return status;
  final clean = _cleanCardField('text', synopsis);
  final current = (editor.card(conceptId)?['text'] ?? '').trim();
  final next = append && current.isNotEmpty ? '$current\n\n$clean' : clean;
  editor.together(() => editor.writeConcept({'text': next}));
  return StoryAiApplyStatus.applied;
}

/// Checks whether [summary] can be adopted onto [sceneId]. Never overwrites a
/// non-empty `scene.summary`.
StoryAiApplyStatus checkSceneSummary(
  ScriptEditor editor,
  String sceneId,
  String summary,
) {
  final scene =
      editor.source.scenes.where((s) => s.id == sceneId).firstOrNull;
  if (scene == null || scene.parked) return StoryAiApplyStatus.missing;
  final clean = plainText(summary).trim();
  if (clean.isEmpty) return StoryAiApplyStatus.missing;
  final hasConflict = editor.textConflicts.any(
    (c) =>
        c.type == EntryType.scene &&
        c.entry == sceneId &&
        c.field == 'summary',
  );
  if (hasConflict) return StoryAiApplyStatus.conflict;
  final current = scene.summary.trim();
  if (current == clean) return StoryAiApplyStatus.alreadySame;
  if (current.isNotEmpty) return StoryAiApplyStatus.alreadyFilled;
  if (clean.length > storyAiSceneSummaryLimit) {
    return StoryAiApplyStatus.tooLong;
  }
  return StoryAiApplyStatus.applied;
}

/// Adopts [summary] into an empty played scene's `summary` (undoable).
StoryAiApplyStatus applySceneSummary(
  ScriptEditor editor,
  String sceneId,
  String summary,
) {
  final status = checkSceneSummary(editor, sceneId, summary);
  if (status != StoryAiApplyStatus.applied) return status;
  final clean = plainText(summary).trim();
  editor.together(() => editor.updateScene(sceneId, summary: clean));
  return StoryAiApplyStatus.applied;
}

/// Fills all currently empty, non-parked, non-conflicted scene summaries in ONE
/// discrete undo step (`together`). Never overwrites existing summaries.
int applyEmptySceneSummaries(
  ScriptEditor editor,
  List<SceneSummaryProposal> proposals,
) {
  final ready = <({String sceneId, String summary})>[];
  for (final item in proposals) {
    if (checkSceneSummary(editor, item.sceneId, item.summary) ==
        StoryAiApplyStatus.applied) {
      ready.add((
        sceneId: item.sceneId,
        summary: plainText(item.summary).trim(),
      ));
    }
  }
  if (ready.isEmpty) return 0;
  editor.together(() {
    for (final item in ready) {
      editor.updateScene(item.sceneId, summary: item.summary);
    }
  });
  return ready.length;
}

/// Formats a [SummaryResult] as clean plain text for copying as raw material.
String formatSummaryAsText(ScriptSource source, SummaryResult result) {
  final scenesById = {for (final s in source.scenes) s.id: s};
  final parts = <String>[];
  if (result.logline.trim().isNotEmpty) {
    parts.add('In einem Satz\n${result.logline.trim()}');
  }
  if (result.synopsis.trim().isNotEmpty) {
    parts.add('Exposé\n${result.synopsis.trim()}');
  }
  final sceneLines = <String>[];
  for (final item in result.scenes) {
    final text = item.summary.trim();
    if (text.isEmpty) continue;
    final scene = scenesById[item.sceneId];
    final heading = scene == null ? 'Szene' : sceneName(scene);
    sceneLines.add('$heading\n$text');
  }
  if (sceneLines.isNotEmpty) {
    parts.add('Szenen\n\n${sceneLines.join('\n\n')}');
  }
  return parts.join('\n\n');
}

/// Human-friendly German explanation when an apply guard blocks an edit.
String storyAiApplyMessage(StoryAiApplyStatus status) => switch (status) {
  StoryAiApplyStatus.applied => 'Übernommen.',
  StoryAiApplyStatus.alreadySame => 'Steht schon genau so da.',
  StoryAiApplyStatus.alreadyFilled =>
    'Hier steht schon eigener Text. Kopiere den Vorschlag bei Bedarf.',
  StoryAiApplyStatus.conflict =>
    'Hier ist noch eine gleichzeitige Änderung offen — erst dort entscheiden.',
  StoryAiApplyStatus.outdated =>
    'Der Text hat sich seitdem geändert — nicht übernommen.',
  StoryAiApplyStatus.overlapping =>
    'Überschneidet sich mit einer schon übernommenen Änderung.',
  StoryAiApplyStatus.tooLong => 'Der Text wäre zu lang für dieses Feld.',
  StoryAiApplyStatus.missing => 'Die Stelle gibt es im Stück nicht mehr.',
  StoryAiApplyStatus.notAllowed =>
    'Für diese Stelle gibt es keinen direkten Vorschlag.',
};
