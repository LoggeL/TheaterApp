import 'package:flutter/foundation.dart';

import '../../../core/app_controller.dart';
import '../../../core/json.dart';

/// The five on-demand AI actions available to the story owner.
enum StoryAiAction {
  proofread,
  logic,
  figures,
  strands,
  summary;

  /// Whether this action operates on a single scene instead of the whole play.
  bool get isPerScene => this == proofread;

  static StoryAiAction? parse(Object? value) =>
      values.asNameMap()[value?.toString()];
}

/// Overview returned by `GET /productions/:id/script/ai`.
@immutable
class StoryAiOverview {
  const StoryAiOverview({
    required this.available,
    this.active,
    this.runs = const [],
  });

  final bool available;

  /// Currently running job in this production, if any.
  final StoryAiActiveJob? active;

  /// Completed last runs, newest first.
  final List<StoryAiRunSummary> runs;

  factory StoryAiOverview.fromJson(JsonMap json) {
    final activeMap = readJsonMap(json['active']);
    final active = activeMap.isEmpty
        ? null
        : StoryAiActiveJob.fromJson(activeMap);
    return StoryAiOverview(
      available: json['available'] == true,
      active: active,
      runs: List.unmodifiable([
        for (final item in jsonList(json['runs']).map(jsonMap))
          ?StoryAiRunSummary.tryFromJson(item),
      ]),
    );
  }
}

/// An in-flight job on the server (`POST /script/ai` or `overview.active`).
@immutable
class StoryAiActiveJob {
  const StoryAiActiveJob({
    required this.job,
    required this.action,
    this.sceneId,
    required this.state,
    this.startedAt,
  });

  final String job;
  final StoryAiAction action;
  final String? sceneId;

  /// `'waiting'` or `'running'`.
  final String state;
  final DateTime? startedAt;

  static StoryAiActiveJob? fromJson(JsonMap json) {
    final action = StoryAiAction.parse(json['action']);
    final job = textValue(json['job']);
    if (action == null || job.isEmpty) return null;
    return StoryAiActiveJob(
      job: job,
      action: action,
      sceneId: _optionalText(json['sceneId']),
      state: textValue(json['state'], 'waiting'),
      startedAt: dateValue(json['startedAt'])?.toLocal(),
    );
  }
}

/// Metadata for a saved last run in `GET /script/ai`.
@immutable
class StoryAiRunSummary {
  const StoryAiRunSummary({
    required this.action,
    this.sceneId,
    required this.at,
    required this.seq,
    required this.changed,
    required this.count,
  });

  final StoryAiAction action;
  final String? sceneId;
  final DateTime at;
  final int seq;
  final bool changed;
  final int count;

  StoryAiRunSummary copyWith({bool? changed, int? count}) => StoryAiRunSummary(
    action: action,
    sceneId: sceneId,
    at: at,
    seq: seq,
    changed: changed ?? this.changed,
    count: count ?? this.count,
  );

  static StoryAiRunSummary? tryFromJson(JsonMap json) {
    final action = StoryAiAction.parse(json['action']);
    if (action == null) return null;
    return StoryAiRunSummary(
      action: action,
      sceneId: _optionalText(json['sceneId']),
      at: dateValue(json['at'])?.toLocal() ?? DateTime.now(),
      seq: intValue(json['seq']),
      changed: json['changed'] == true,
      count: intValue(json['count']),
    );
  }
}

/// A full completed run (`GET /script/ai/last` or done `GET /script/ai/jobs/:job`).
@immutable
class StoryAiRun {
  const StoryAiRun({
    required this.action,
    this.sceneId,
    required this.at,
    required this.seq,
    required this.changed,
    required this.result,
  });

  final StoryAiAction action;
  final String? sceneId;
  final DateTime at;
  final int seq;
  final bool changed;
  final StoryAiResult result;

  int get count => switch (result) {
    ProofreadResult(:final findings) => findings.length,
    LogicResult(:final findings) => findings.length,
    FiguresResult(:final figures) => figures.fold(
      0,
      (sum, f) => sum + f.suggestions.length,
    ),
    StrandsResult(:final strands, :final events) =>
      strands.length + events.length,
    SummaryResult(:final scenes) => scenes.length,
  };

  StoryAiRunSummary toSummary() => StoryAiRunSummary(
    action: action,
    sceneId: sceneId,
    at: at,
    seq: seq,
    changed: changed,
    count: count,
  );

  StoryAiRun copyWith({bool? changed}) => StoryAiRun(
    action: action,
    sceneId: sceneId,
    at: at,
    seq: seq,
    changed: changed ?? this.changed,
    result: result,
  );

  static StoryAiRun? tryFromJson(JsonMap json) {
    final action = StoryAiAction.parse(json['action']);
    if (action == null) return null;
    final raw = jsonMap(json['result']);
    final sceneId = _optionalText(json['sceneId']);
    final result = switch (action) {
      StoryAiAction.proofread => ProofreadResult.fromJson(
        raw,
        fallbackSceneId: sceneId,
      ),
      StoryAiAction.logic => LogicResult.fromJson(raw),
      StoryAiAction.figures => FiguresResult.fromJson(raw),
      StoryAiAction.strands => StrandsResult.fromJson(raw),
      StoryAiAction.summary => SummaryResult.fromJson(raw),
    };
    return StoryAiRun(
      action: action,
      sceneId: sceneId,
      at: dateValue(json['at'])?.toLocal() ?? DateTime.now(),
      seq: intValue(json['seq']),
      changed: json['changed'] == true,
      result: result,
    );
  }
}

/// Polling response from `GET /productions/:id/script/ai/jobs/:job`.
sealed class StoryAiJobAnswer {
  const StoryAiJobAnswer();

  factory StoryAiJobAnswer.fromJson(JsonMap json) {
    final state = textValue(json['state']);
    final action = StoryAiAction.parse(json['action']);
    final sceneId = _optionalText(json['sceneId']);
    if (state == 'done') {
      final run = StoryAiRun.tryFromJson(json);
      if (run != null) return StoryAiJobDone(run);
      return StoryAiJobFailed(
        action: action,
        sceneId: sceneId,
        reason: 'failed',
      );
    }
    if (state == 'failed') {
      return StoryAiJobFailed(
        action: action,
        sceneId: sceneId,
        reason: textValue(json['reason'], 'failed'),
      );
    }
    return StoryAiJobWaiting(
      action: action,
      sceneId: sceneId,
      state: state.isEmpty ? 'waiting' : state,
      startedAt: dateValue(json['startedAt'])?.toLocal(),
    );
  }
}

class StoryAiJobWaiting extends StoryAiJobAnswer {
  const StoryAiJobWaiting({
    this.action,
    this.sceneId,
    required this.state,
    this.startedAt,
  });
  final StoryAiAction? action;
  final String? sceneId;
  final String state;
  final DateTime? startedAt;
}

class StoryAiJobDone extends StoryAiJobAnswer {
  const StoryAiJobDone(this.run);
  final StoryAiRun run;
}

class StoryAiJobFailed extends StoryAiJobAnswer {
  const StoryAiJobFailed({this.action, this.sceneId, required this.reason});
  final StoryAiAction? action;
  final String? sceneId;

  /// `'timeout'` or `'failed'`.
  final String reason;
}

// ----------------------------------------------------------------- Results

sealed class StoryAiResult {
  const StoryAiResult();
}

enum ProofreadCategory {
  spelling,
  grammar,
  repetition;

  static ProofreadCategory parse(Object? value) =>
      values.asNameMap()[value?.toString()] ?? spelling;
}

@immutable
class ProofreadFinding {
  const ProofreadFinding({
    required this.id,
    required this.sceneId,
    this.blockId,
    this.blockRev,
    required this.category,
    required this.quote,
    this.start,
    this.end,
    this.replacement,
    required this.explanation,
    this.ambiguous = false,
  });

  final String id;
  final String sceneId;

  /// Null strictly means free text (`scene.draft`).
  final String? blockId;
  final int? blockRev;
  final ProofreadCategory category;
  final String quote;
  final int? start;
  final int? end;
  final String? replacement;
  final String explanation;
  final bool ambiguous;

  bool get canSuggestFix =>
      !ambiguous &&
      category != ProofreadCategory.repetition &&
      replacement != null &&
      replacement!.isNotEmpty;

  factory ProofreadFinding.fromJson(
    JsonMap json, {
    required String fallbackSceneId,
    required int index,
  }) {
    final category = ProofreadCategory.parse(json['category']);
    final ambiguous = json['ambiguous'] == true;
    final rawReplacement = _optionalText(json['replacement']);
    final replacement =
        ambiguous || category == ProofreadCategory.repetition
            ? null
            : rawReplacement;
    return ProofreadFinding(
      id: textValue(json['id'], 'p-$index'),
      sceneId: textValue(json['sceneId'], fallbackSceneId),
      blockId: _optionalText(json['blockId']),
      blockRev: _optionalInt(json['blockRev']),
      category: category,
      quote: textValue(json['quote']),
      start: ambiguous ? null : _optionalInt(json['start']),
      end: ambiguous ? null : _optionalInt(json['end']),
      replacement: replacement,
      explanation: textValue(json['explanation']),
      ambiguous: ambiguous,
    );
  }
}

@immutable
class ProofreadResult extends StoryAiResult {
  const ProofreadResult({
    required this.sceneId,
    required this.inDraft,
    required this.findings,
  });

  final String sceneId;
  final bool inDraft;
  final List<ProofreadFinding> findings;

  factory ProofreadResult.fromJson(JsonMap json, {String? fallbackSceneId}) {
    final sceneId = textValue(json['sceneId'], fallbackSceneId ?? '');
    final items = jsonList(json['findings']).map(jsonMap).toList();
    return ProofreadResult(
      sceneId: sceneId,
      inDraft: json['inDraft'] == true,
      findings: List.unmodifiable([
        for (final (i, item) in items.indexed)
          ProofreadFinding.fromJson(item, fallbackSceneId: sceneId, index: i),
      ]),
    );
  }
}

enum LogicKind {
  stage,
  prop,
  thread,
  contradiction;

  static LogicKind parse(Object? value) =>
      values.asNameMap()[value?.toString()] ?? contradiction;
}

@immutable
class StoryAiPlace {
  const StoryAiPlace({
    required this.sceneId,
    this.blockId,
    required this.quote,
  });

  final String sceneId;

  /// Null strictly means free text (`scene.draft`).
  final String? blockId;
  final String quote;

  factory StoryAiPlace.fromJson(JsonMap json) => StoryAiPlace(
    sceneId: textValue(json['sceneId']),
    blockId: _optionalText(json['blockId']),
    quote: textValue(json['quote']),
  );
}

@immutable
class LogicFinding {
  const LogicFinding({
    required this.id,
    required this.kind,
    required this.title,
    required this.detail,
    required this.places,
  });

  final String id;
  final LogicKind kind;
  final String title;
  final String detail;
  final List<StoryAiPlace> places;

  factory LogicFinding.fromJson(JsonMap json, {required int index}) =>
      LogicFinding(
        id: textValue(json['id'], 'l-$index'),
        kind: LogicKind.parse(json['kind']),
        title: textValue(json['title']),
        detail: textValue(json['detail']),
        places: List.unmodifiable([
          for (final item in jsonList(json['places']).map(jsonMap))
            StoryAiPlace.fromJson(item),
        ]),
      );
}

@immutable
class LogicResult extends StoryAiResult {
  const LogicResult({required this.findings});
  final List<LogicFinding> findings;

  factory LogicResult.fromJson(JsonMap json) {
    final items = jsonList(json['findings']).map(jsonMap).toList();
    return LogicResult(
      findings: List.unmodifiable([
        for (final (i, item) in items.indexed)
          LogicFinding.fromJson(item, index: i),
      ]),
    );
  }
}

@immutable
class FigureFieldSuggestion {
  const FigureFieldSuggestion({
    required this.field,
    required this.value,
    required this.evidence,
  });

  final String field;
  final String value;
  final List<StoryAiPlace> evidence;

  factory FigureFieldSuggestion.fromJson(JsonMap json) => FigureFieldSuggestion(
    field: textValue(json['field']),
    value: textValue(json['value']),
    evidence: List.unmodifiable([
      for (final item in jsonList(json['evidence']).map(jsonMap))
        StoryAiPlace.fromJson(item),
    ]),
  );
}

@immutable
class FigureProposal {
  const FigureProposal({
    this.roleId,
    required this.name,
    required this.suggestions,
  });

  final String? roleId;
  final String name;
  final List<FigureFieldSuggestion> suggestions;

  factory FigureProposal.fromJson(JsonMap json) => FigureProposal(
    roleId: _optionalText(json['roleId']),
    name: textValue(json['name']),
    suggestions: List.unmodifiable([
      for (final item in jsonList(json['suggestions']).map(jsonMap))
        FigureFieldSuggestion.fromJson(item),
    ]),
  );
}

@immutable
class FiguresResult extends StoryAiResult {
  const FiguresResult({required this.figures});
  final List<FigureProposal> figures;

  factory FiguresResult.fromJson(JsonMap json) => FiguresResult(
    figures: List.unmodifiable([
      for (final item in jsonList(json['figures']).map(jsonMap))
        FigureProposal.fromJson(item),
    ]),
  );
}

@immutable
class BeatProposal {
  const BeatProposal({
    required this.id,
    required this.title,
    required this.text,
    this.sceneId,
    required this.step,
  });

  final String id;
  final String title;
  final String text;
  final String? sceneId;
  final String step;

  factory BeatProposal.fromJson(JsonMap json, {required int index}) =>
      BeatProposal(
        id: textValue(json['id'], 'b-$index'),
        title: textValue(json['title']),
        text: textValue(json['text']),
        sceneId: _optionalText(json['sceneId']),
        step: textValue(json['step']),
      );
}

@immutable
class StrandProposal {
  const StrandProposal({
    required this.id,
    required this.title,
    required this.question,
    required this.stakes,
    required this.conflict,
    required this.outcome,
    required this.text,
    required this.beats,
  });

  final String id;
  final String title;
  final String question;
  final String stakes;
  final String conflict;
  final String outcome;
  final String text;
  final List<BeatProposal> beats;

  factory StrandProposal.fromJson(JsonMap json, {required int index}) {
    final beatItems = jsonList(json['beats']).map(jsonMap).toList();
    return StrandProposal(
      id: textValue(json['id'], 's-$index'),
      title: textValue(json['title']),
      question: textValue(json['question']),
      stakes: textValue(json['stakes']),
      conflict: textValue(json['conflict']),
      outcome: textValue(json['outcome']),
      text: textValue(json['text']),
      beats: List.unmodifiable([
        for (final (i, item) in beatItems.indexed)
          BeatProposal.fromJson(item, index: i),
      ]),
    );
  }
}

@immutable
class EventProposal {
  const EventProposal({
    required this.id,
    required this.title,
    required this.when,
    required this.text,
    this.sceneId,
  });

  final String id;
  final String title;
  final String when;
  final String text;
  final String? sceneId;

  factory EventProposal.fromJson(JsonMap json, {required int index}) =>
      EventProposal(
        id: textValue(json['id'], 'e-$index'),
        title: textValue(json['title']),
        when: textValue(json['when']),
        text: textValue(json['text']),
        sceneId: _optionalText(json['sceneId']),
      );
}

@immutable
class StrandsResult extends StoryAiResult {
  const StrandsResult({required this.strands, required this.events});
  final List<StrandProposal> strands;
  final List<EventProposal> events;

  factory StrandsResult.fromJson(JsonMap json) {
    final strandItems = jsonList(json['strands']).map(jsonMap).toList();
    final eventItems = jsonList(json['events']).map(jsonMap).toList();
    return StrandsResult(
      strands: List.unmodifiable([
        for (final (i, item) in strandItems.indexed)
          StrandProposal.fromJson(item, index: i),
      ]),
      events: List.unmodifiable([
        for (final (i, item) in eventItems.indexed)
          EventProposal.fromJson(item, index: i),
      ]),
    );
  }
}

@immutable
class SceneSummaryProposal {
  const SceneSummaryProposal({required this.sceneId, required this.summary});
  final String sceneId;
  final String summary;

  factory SceneSummaryProposal.fromJson(JsonMap json) => SceneSummaryProposal(
    sceneId: textValue(json['sceneId']),
    summary: textValue(json['summary']),
  );
}

@immutable
class SummaryResult extends StoryAiResult {
  const SummaryResult({
    required this.logline,
    required this.synopsis,
    required this.scenes,
  });

  final String logline;
  final String synopsis;
  final List<SceneSummaryProposal> scenes;

  factory SummaryResult.fromJson(JsonMap json) => SummaryResult(
    logline: textValue(json['logline']),
    synopsis: textValue(json['synopsis']),
    scenes: List.unmodifiable([
      for (final item in jsonList(json['scenes']).map(jsonMap))
        SceneSummaryProposal.fromJson(item),
    ]),
  );
}

// ----------------------------------------------------------------- Client

/// On-demand AI assistant endpoints for the story owner.
extension StoryAiApi on AppController {
  /// Whether the server supports the on-demand story AI assistant.
  bool get hasStoryAi => supports('storyAi');

  String _storyAiPath(String productionId, [String suffix = '']) =>
      '/productions/${Uri.encodeComponent(productionId)}/script/ai$suffix';

  Future<StoryAiOverview> fetchStoryAiOverview(String productionId) async =>
      StoryAiOverview.fromJson(await remote(_storyAiPath(productionId)));

  Future<StoryAiRun?> fetchStoryAiLast(
    String productionId,
    StoryAiAction action, {
    String? sceneId,
  }) async {
    final query = [
      'action=${Uri.encodeQueryComponent(action.name)}',
      if (sceneId != null && sceneId.isNotEmpty)
        'sceneId=${Uri.encodeQueryComponent(sceneId)}',
    ].join('&');
    return StoryAiRun.tryFromJson(
      await remote(_storyAiPath(productionId, '/last?$query')),
    );
  }

  Future<StoryAiActiveJob> startStoryAi(
    String productionId,
    StoryAiAction action, {
    String? sceneId,
    int? seq,
  }) async {
    final answer = await remote(
      _storyAiPath(productionId),
      method: 'POST',
      body: {
        'action': action.name,
        if (sceneId != null && sceneId.isNotEmpty) 'sceneId': sceneId,
        'seq': ?seq,
      },
    );
    return StoryAiActiveJob.fromJson(answer) ??
        StoryAiActiveJob(
          job: textValue(answer['job']),
          action: action,
          sceneId: sceneId,
          state: textValue(answer['state'], 'waiting'),
          startedAt: dateValue(answer['startedAt'])?.toLocal(),
        );
  }

  Future<StoryAiJobAnswer> pollStoryAiJob(
    String productionId,
    String job,
  ) async => StoryAiJobAnswer.fromJson(
    await remote(_storyAiPath(productionId, '/jobs/${Uri.encodeComponent(job)}')),
  );

  Future<void> cancelStoryAiJob(String productionId, String job) async {
    await remote(
      _storyAiPath(productionId, '/jobs/${Uri.encodeComponent(job)}'),
      method: 'DELETE',
    );
  }
}

String? _optionalText(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return value;
}

int? _optionalInt(Object? value) => value is num ? value.toInt() : null;
