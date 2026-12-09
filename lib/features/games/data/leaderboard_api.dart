import 'dart:math';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../data/api_client.dart' show ApiException;
import '../domain/stage_runner.dart';
import 'stage_calendar_api.dart';
import 'wardrobe_api.dart';
import 'weekly_api.dart' show WeeklyRunResult;

/// Whether rounds count for the shared leaderboard: the server must offer it,
/// and the demo has no server.
bool leaderboardAvailable(AppController controller) =>
    !controller.isDemo && controller.supports('stageRunner');

class LeaderboardEntry {
  const LeaderboardEntry({
    required this.rank,
    required this.personId,
    required this.name,
    required this.score,
    this.trophy,
  });
  final int rank, personId, score;
  final String name;

  /// The mask of the last Monatsgala, until the next one; null for the others.
  final GalaTrophy? trophy;

  factory LeaderboardEntry.fromJson(JsonMap json) => LeaderboardEntry(
    rank: intValue(json['rank']),
    personId: intValue(json['personId']),
    name: textValue(json['name']),
    score: intValue(json['score']),
    trophy: GalaTrophy.of(json['trophy']),
  );
}

/// The best scores of the ensemble and the member's own placement; of all
/// time, or of one calendar month ([month], from `period=month`).
class Leaderboard {
  const Leaderboard({
    this.top = const [],
    this.own,
    this.players = 0,
    this.month,
    this.endsAt,
  });
  final List<LeaderboardEntry> top;

  /// Null while the member has no score above zero.
  final LeaderboardEntry? own;
  final int players;

  /// The month of a month list as `YYYY-MM`; null for the all-time list.
  final String? month;

  /// When the month ends (Berlin midnight on the next first).
  final DateTime? endsAt;

  factory Leaderboard.fromJson(JsonMap json) => Leaderboard(
    top: [
      for (final e in jsonList(json['top']))
        LeaderboardEntry.fromJson(jsonMap(e)),
    ],
    own: json['own'] == null
        ? null
        : LeaderboardEntry.fromJson(jsonMap(json['own'])),
    players: intValue(json['players']),
    month: json['month'] is String ? json['month'] as String : null,
    endsAt: json['endsAt'] is String
        ? DateTime.tryParse(json['endsAt'] as String)
        : null,
  );
}

/// The result of a submitted run.
class RoundResult {
  const RoundResult({
    required this.improved,
    required this.leaderboard,
    this.progress,
    this.weekly,
  });
  final bool improved;
  final Leaderboard leaderboard;

  /// For a run of the Wochenprobe: its best, place and attempts.
  final WeeklyRunResult? weekly;

  /// The metres towards the next costume crate; only from servers with
  /// `runnerUnlocks`.
  final RunnerProgress? progress;
}

Future<Leaderboard> loadLeaderboard(AppController controller) async =>
    Leaderboard.fromJson(await controller.remote('/games/runner/leaderboard'));

/// Whether the app asks for the Monatsrangliste (`runnerMonthlyLeaderboard`):
/// the best run of each member in the current Berlin calendar month.
bool monthlyBoardAvailable(AppController controller) =>
    leaderboardAvailable(controller) &&
    controller.supports('runnerMonthlyLeaderboard');

/// The Monatsrangliste of the current month, or of [month] (`YYYY-MM`).
/// Failures are thrown; the menu then falls back to the all-time list.
Future<Leaderboard> loadMonthlyLeaderboard(
  AppController controller, {
  String? month,
}) async => Leaderboard.fromJson(
  await controller.remote(
    month == null
        ? '/games/runner/leaderboard?period=month'
        : '/games/runner/leaderboard?period=month&month=$month',
  ),
);

/// Whether the app asks for the collection ranking ("wer hat die
/// kompletteste Sammlung", `runnerCollection`): the server must announce it,
/// and it needs the shared list and the wardrobe. Should a server still
/// answer with 404, [loadCollectionBoard] gives null and the menu leaves it
/// out quietly.
bool collectionBoardAvailable(AppController controller) =>
    leaderboardAvailable(controller) &&
    wardrobeAvailable(controller) &&
    controller.supports('runnerCollection');

/// One member in the collection ranking: [owned] of the board's total
/// collectible items, [shiny] of them in their shiny version.
class CollectionEntry {
  const CollectionEntry({
    required this.rank,
    required this.personId,
    required this.name,
    required this.owned,
    this.shiny = 0,
    this.percent = 0,
    this.me = false,
  });
  final int rank, personId, owned, shiny;
  final String name;
  final double percent;

  /// The signed-in member's own row.
  final bool me;

  factory CollectionEntry.fromJson(JsonMap json) => CollectionEntry(
    rank: intValue(json['rank']),
    personId: intValue(json['personId']),
    name: textValue(json['name']),
    owned: intValue(json['owned']),
    shiny: intValue(json['shiny']),
    percent: json['percent'] is num ? (json['percent'] as num).toDouble() : 0,
    me: json['me'] == true,
  );
}

/// "Wer hat die kompletteste Sammlung": everybody's collection, best first.
/// Equal collections share their rank.
class CollectionBoard {
  const CollectionBoard({required this.total, this.entries = const []});

  /// Collectible items in all.
  final int total;
  final List<CollectionEntry> entries;

  /// The own row, if the member is listed.
  CollectionEntry? get own => entries.where((e) => e.me).firstOrNull;

  factory CollectionBoard.fromJson(JsonMap json) {
    final entries = [
      for (final e in jsonList(json['entries']))
        if (e is Map) CollectionEntry.fromJson(jsonMap(e)),
    ];
    // A server that lists only the best may still name the own row apart.
    if (json['own'] is Map && !entries.any((e) => e.me)) {
      final own = CollectionEntry.fromJson(jsonMap(json['own']));
      entries.add(
        CollectionEntry(
          rank: own.rank,
          personId: own.personId,
          name: own.name,
          owned: own.owned,
          shiny: own.shiny,
          percent: own.percent,
          me: true,
        ),
      );
    }
    return CollectionBoard(total: intValue(json['total']), entries: entries);
  }
}

/// The collection ranking; null where the server does not know it yet (404),
/// so the app leaves it out quietly. Other failures are thrown as usual.
Future<CollectionBoard?> loadCollectionBoard(AppController controller) async {
  try {
    return CollectionBoard.fromJson(
      await controller.remote('/games/runner/collection'),
    );
  } on ApiException catch (e) {
    if (e.statusCode == 404) return null;
    rethrow;
  }
}

/// The order in which this app session started its runs (`order` with a
/// start): a random name for the session and a number that grows with every
/// start. A new start ends the measured time of the runs before it; a start
/// whose request arrives late (after the one of the next run) must not end
/// that later run, so the server needs to know which came first here.
/// Older servers ignore it.
class RunOrder {
  RunOrder([Random? random])
    : client = [
        for (var i = 0, r = random ?? _secure(); i < 16; i++)
          r.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ].join();

  static Random _secure() {
    try {
      return Random.secure();
    } on UnsupportedError {
      return Random();
    }
  }

  final String client;
  int _seq = 0;

  /// For the start made now; call it when the run starts, not when its
  /// request is sent.
  JsonMap next() => {'client': client, 'seq': ++_seq};
}

final _orders = Expando<RunOrder>();

/// The run order of [controller]'s app session.
RunOrder runOrder(AppController controller) =>
    _orders[controller] ??= RunOrder();

/// Starts a run on the server; returns its id.
Future<String> startRound(AppController controller) async {
  final data = await controller.remote(
    '/games/runner/rounds',
    method: 'POST',
    body: {'order': runOrder(controller).next()},
  );
  return textValue(data['roundId']);
}

Future<RoundResult> submitRound(
  AppController controller, {
  required String roundId,
  required int score,
  required int meters,
  ObstacleKind? hitBy,
  Map<String, Object>? missionStats,
  String? ghost,
  String? character,
}) async {
  final data = await controller.remote(
    '/games/runner/scores',
    method: 'POST',
    // Older servers ignore metres and the obstacle.
    body: {
      'roundId': roundId,
      'score': score,
      'meters': meters,
      if (hitBy != null) 'hitBy': hitBy.name,
      // For the Tagesmissionen (`runnerMissions`); older servers ignore it.
      'missionStats': ?missionStats,
      // The obstacles of this course join by metres; older servers ignore
      // it.
      'course': StageRunner.courseVersion,
      // A ranked run of the Wochenprobe: its heights, for its ghost.
      'ghost': ?ghost,
      // The figure of that ghost (`runnerGhostFigures`); older servers
      // ignore it, and an unowned one counts as the selected figure.
      'character': ?character,
    },
  );
  final progress = data['progress'] is Map
      ? RunnerProgress.fromJson(jsonMap(data['progress']))
      : null;
  if (progress?.missions?.stageCalendar case final calendar?) {
    recordStageCalendar(controller, calendar);
  }
  return RoundResult(
    improved: data['improved'] == true,
    leaderboard: Leaderboard.fromJson(jsonMap(data['leaderboard'])),
    progress: progress,
    weekly: data['weekly'] is Map
        ? WeeklyRunResult.fromJson(jsonMap(data['weekly']))
        : null,
  );
}
