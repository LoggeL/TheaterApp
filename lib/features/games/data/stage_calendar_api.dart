import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../app/shell/server_notices.dart' show ServerNotice;
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import 'wardrobe_api.dart';

/// Whether the server announces the visual daily stage calendar
/// (`runnerCalendar`). Parsing embedded calendar payloads works regardless
/// so forward-compatible responses and tests render cleanly; this flag guards
/// dedicated endpoint calls to avoid 404s on older servers.
bool stageCalendarAvailable(AppController controller) =>
    wardrobeAvailable(controller) && controller.supports('runnerCalendar');

/// State of one day in [StageCalendar].
enum StageCalendarDoorStatus {
  collected('collected'),
  todayCollected('today_collected'),
  todayEarnable('today_earnable'),
  missed('missed'),
  futureLocked('future_locked');

  const StageCalendarDoorStatus(this.wire);
  final String wire;

  bool get isCollected => this == collected || this == todayCollected;
  bool get isToday => this == todayCollected || this == todayEarnable;
  bool get isEarnable => this == todayEarnable;
  bool get isMissed => this == missed;
  bool get isLocked => this == futureLocked;

  /// Parses a server status string; unknown values fail closed to
  /// [futureLocked] so unrecognised states never reveal hidden data.
  static StageCalendarDoorStatus parse(Object? value) {
    for (final status in values) {
      if (status.wire == value) return status;
    }
    return StageCalendarDoorStatus.futureLocked;
  }

  /// Nullable variant for top-level [StageCalendar.todayStatus].
  static StageCalendarDoorStatus? tryParse(Object? value) {
    if (value is! String) return null;
    for (final status in values) {
      if (status.wire == value) return status;
    }
    return null;
  }
}

/// Read-only summary of today's daily missions attached to [StageCalendar].
@immutable
class StageCalendarMissionsSummary {
  const StageCalendarMissionsSummary({
    required this.done,
    required this.total,
    this.allDone = false,
  });

  final int done;
  final int total;
  final bool allDone;

  int get remaining => max(0, total - done);
  double get fraction => total <= 0 ? 0 : (done / total).clamp(0, 1).toDouble();

  static StageCalendarMissionsSummary? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = jsonMap(raw);
    final total = max(0, intValue(json['total']));
    final done = intValue(json['done']).clamp(0, total);
    return StageCalendarMissionsSummary(
      done: done,
      total: total,
      allDone: json['allDone'] == true || (total > 0 && done >= total),
    );
  }
}

String _copyText(JsonMap json, String key, String fallback) {
  final raw = json[key];
  if (raw is String && raw.trim().isNotEmpty) return raw.trim();
  return fallback;
}

String? _optText(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

/// Server-driven German UI labels for [StageCalendar], with neutral fallbacks
/// when an optional label is omitted.
@immutable
class StageCalendarCopy {
  const StageCalendarCopy({
    this.doorPrefix = 'Tag',
    this.progressSummary = '',
    this.progressShort = '',
    this.todayBadge = 'Heute',
    this.statusCollected = 'Gesammelt',
    this.statusTodayCollected = 'Heute gesammelt',
    this.statusTodayEarnable = 'Heute freischaltbar',
    this.statusMissed = 'Verpasst',
    this.statusFutureLocked = 'Noch verschlossen',
    this.entryTitle = 'Kalender',
    this.entrySubtitle = '',
    this.entryCta = 'Öffnen',
    this.missionsCta = 'Zu den Tagesmissionen',
    this.figureDetailCta = 'Figur ansehen',
    this.rulesCta = 'Regeln ansehen',
    this.todayHint = 'Schaffe heute alle drei Tagesmissionen.',
    this.todayCollectedHint = 'Heute schon gesammelt.',
    this.todayMissionsSummary = '',
    this.missedDetail = '',
    this.futureLockedTitle = 'Noch verschlossen',
    this.futureLockedDetail = 'Öffnet erst an seinem Tag.',
    this.endedBanner = '',
  });

  final String doorPrefix;
  final String progressSummary;
  final String progressShort;
  final String todayBadge;
  final String statusCollected;
  final String statusTodayCollected;
  final String statusTodayEarnable;
  final String statusMissed;
  final String statusFutureLocked;
  final String entryTitle;
  final String entrySubtitle;
  final String entryCta;
  final String missionsCta;
  final String figureDetailCta;
  final String rulesCta;
  final String todayHint;
  final String todayCollectedHint;
  final String todayMissionsSummary;
  final String missedDetail;
  final String futureLockedTitle;
  final String futureLockedDetail;
  final String endedBanner;

  factory StageCalendarCopy.fromJson(Object? raw) {
    if (raw is! Map) return const StageCalendarCopy();
    final json = jsonMap(raw);
    return StageCalendarCopy(
      doorPrefix: _copyText(json, 'doorPrefix', 'Tag'),
      progressSummary: _copyText(json, 'progressSummary', ''),
      progressShort: _copyText(json, 'progressShort', ''),
      todayBadge: _copyText(json, 'todayBadge', 'Heute'),
      statusCollected: _copyText(json, 'statusCollected', 'Gesammelt'),
      statusTodayCollected: _copyText(
        json,
        'statusTodayCollected',
        'Heute gesammelt',
      ),
      statusTodayEarnable: _copyText(
        json,
        'statusTodayEarnable',
        'Heute freischaltbar',
      ),
      statusMissed: _copyText(json, 'statusMissed', 'Verpasst'),
      statusFutureLocked: _copyText(
        json,
        'statusFutureLocked',
        'Noch verschlossen',
      ),
      entryTitle: _copyText(json, 'entryTitle', 'Kalender'),
      entrySubtitle: _copyText(json, 'entrySubtitle', ''),
      entryCta: _copyText(json, 'entryCta', 'Öffnen'),
      missionsCta: _copyText(json, 'missionsCta', 'Zu den Tagesmissionen'),
      figureDetailCta: _copyText(json, 'figureDetailCta', 'Figur ansehen'),
      rulesCta: _copyText(json, 'rulesCta', 'Regeln ansehen'),
      todayHint: _copyText(
        json,
        'todayHint',
        'Schaffe heute alle drei Tagesmissionen.',
      ),
      todayCollectedHint: _copyText(
        json,
        'todayCollectedHint',
        'Heute schon gesammelt.',
      ),
      todayMissionsSummary: _copyText(json, 'todayMissionsSummary', ''),
      missedDetail: _copyText(json, 'missedDetail', ''),
      futureLockedTitle: _copyText(
        json,
        'futureLockedTitle',
        'Noch verschlossen',
      ),
      futureLockedDetail: _copyText(
        json,
        'futureLockedDetail',
        'Öffnet erst an seinem Tag.',
      ),
      endedBanner: _copyText(json, 'endedBanner', ''),
    );
  }
}

/// One numbered day in [StageCalendar], strictly spoiler-gated by [status].
@immutable
class StageCalendarDoor {
  const StageCalendarDoor({
    required this.day,
    required this.date,
    required this.dateLabel,
    required this.label,
    required this.status,
    required this.statusLabel,
    required this.detailTitle,
    required this.detailBody,
    this.opensAt,
    this.isToday = false,
    this.collected = false,
    this.hint,
    this.canOpenMissions = false,
    this.canOpenFigure = false,
    this.canOpenRules = false,
    this.itemId,
    this.itemName,
    this.roleLine,
    this.playLine,
    this.displayName,
    this.rarity,
    this.portrait,
    this.thumb,
  });

  final int day;
  final String date;
  final String dateLabel;
  final DateTime? opensAt;
  final String label;
  final StageCalendarDoorStatus status;
  final bool isToday;
  final bool collected;
  final String statusLabel;
  final String? hint;
  final String detailTitle;
  final String detailBody;
  final bool canOpenMissions;
  final bool canOpenFigure;
  final bool canOpenRules;

  /// Populated for collected doors and (after the calendar has ended) for
  /// missed doors whose figure is now open in the wardrobe; strictly null for
  /// locked and earnable doors.
  final String? itemId;

  /// Spoiler-safe display metadata, populated strictly for collected doors.
  final String? itemName;
  final String? roleLine;
  final String? playLine;
  final String? displayName;
  final String? rarity;
  final String? portrait;
  final String? thumb;

  bool get isCollected => collected && status.isCollected;
  bool get isFutureLocked => status.isLocked;
  bool get isTodayEarnable => status.isEarnable;
  bool get isMissed => status.isMissed;

  /// Best portrait asset path for tile rendering (only on collected doors).
  String? get previewImage => isCollected ? (thumb ?? portrait) : null;

  /// Looks up the corresponding [WardrobeItem] when [itemId] and [wardrobe]
  /// are available.
  WardrobeItem? resolveItem(Wardrobe? wardrobe) =>
      itemId == null || wardrobe == null ? null : wardrobe.catalog.item(itemId!);

  /// Parses one door entry while enforcing client-side spoiler boundaries:
  /// locked and uncollected doors strip any unexpected reward metadata.
  static StageCalendarDoor? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = jsonMap(raw);
    final day = intValue(json['day']);
    final date = textValue(json['date']).trim();
    if (day <= 0 || date.isEmpty) return null;

    final status = StageCalendarDoorStatus.parse(json['status']);
    final isToday = json['isToday'] == true || status.isToday;
    final opensAt = DateTime.tryParse(textValue(json['opensAt']))?.toLocal();
    final dateLabel = _optText(json['dateLabel']) ?? date;
    final label = _optText(json['label']) ?? 'Tag $day';
    final statusLabel = _optText(json['statusLabel']) ?? '';
    final hint = _optText(json['hint']);
    final detailTitle = _optText(json['detailTitle']) ?? label;
    final detailBody = _optText(json['detailBody']) ?? '';
    final canOpenRules = json['canOpenRules'] == true;

    if (status.isCollected) {
      final itemId = _optText(json['itemId']);
      return StageCalendarDoor(
        day: day,
        date: date,
        dateLabel: dateLabel,
        opensAt: opensAt,
        label: label,
        status: status,
        isToday: isToday,
        collected: true,
        statusLabel: statusLabel,
        hint: hint,
        detailTitle: detailTitle,
        detailBody: detailBody,
        canOpenMissions: false,
        canOpenFigure: json['canOpenFigure'] == true && itemId != null,
        canOpenRules: canOpenRules,
        itemId: itemId,
        itemName: _optText(json['itemName']),
        roleLine: _optText(json['roleLine']),
        playLine: _optText(json['playLine']),
        displayName: _optText(json['displayName']),
        rarity: _optText(json['rarity']),
        portrait: _optText(json['portrait']),
        thumb: _optText(json['thumb']),
      );
    }

    if (status.isMissed) {
      final allowWardrobeLink = json['canOpenFigure'] == true;
      final itemId = allowWardrobeLink ? _optText(json['itemId']) : null;
      return StageCalendarDoor(
        day: day,
        date: date,
        dateLabel: dateLabel,
        opensAt: opensAt,
        label: label,
        status: status,
        isToday: false,
        collected: false,
        statusLabel: statusLabel,
        hint: hint,
        detailTitle: detailTitle,
        detailBody: detailBody,
        canOpenMissions: false,
        canOpenFigure: allowWardrobeLink && itemId != null,
        canOpenRules: canOpenRules,
        itemId: itemId,
      );
    }

    if (status.isEarnable) {
      return StageCalendarDoor(
        day: day,
        date: date,
        dateLabel: dateLabel,
        opensAt: opensAt,
        label: label,
        status: status,
        isToday: true,
        collected: false,
        statusLabel: statusLabel,
        hint: hint,
        detailTitle: detailTitle,
        detailBody: detailBody,
        canOpenMissions: json['canOpenMissions'] != false,
        canOpenFigure: false,
        canOpenRules: canOpenRules,
      );
    }

    // Future locked (or unknown): strictly zero reward metadata.
    return StageCalendarDoor(
      day: day,
      date: date,
      dateLabel: dateLabel,
      opensAt: opensAt,
      label: label,
      status: StageCalendarDoorStatus.futureLocked,
      isToday: false,
      collected: false,
      statusLabel: statusLabel,
      hint: hint,
      detailTitle: detailTitle,
      detailBody: detailBody,
      canOpenMissions: false,
      canOpenFigure: false,
      canOpenRules: canOpenRules,
    );
  }
}

/// Live server-driven visual calendar state for the stage runner.
@immutable
class StageCalendar {
  StageCalendar({
    required this.year,
    required this.month,
    required this.title,
    required this.eyebrow,
    required this.subtitle,
    required this.heading,
    required this.firstDate,
    required this.lastDate,
    required this.generalDate,
    required this.todayDate,
    required List<StageCalendarDoor> doors,
    this.todayDay,
    this.serverNow,
    this.active = false,
    this.ended = false,
    this.visibleInMenu = false,
    int? totalDays,
    this.openedCount = 0,
    int? collectedCount,
    int? missedCount,
    this.todayStatus,
    this.todayMissions,
    this.notice,
    this.copy = const StageCalendarCopy(),
  }) : doors = List<StageCalendarDoor>.unmodifiable(doors),
       totalDays = totalDays ?? doors.length,
       collectedCount =
           collectedCount ?? doors.where((d) => d.isCollected).length,
       missedCount = missedCount ?? doors.where((d) => d.isMissed).length;

  final int year;
  final int month;
  final String title;
  final String eyebrow;
  final String subtitle;
  final String heading;
  final String firstDate;
  final String lastDate;
  final String generalDate;
  final String todayDate;
  final int? todayDay;
  final DateTime? serverNow;
  final bool active;
  final bool ended;
  final bool visibleInMenu;
  final int totalDays;
  final int openedCount;
  final int collectedCount;
  final int missedCount;
  final StageCalendarDoorStatus? todayStatus;
  final StageCalendarMissionsSummary? todayMissions;

  /// Server-driven rules notice while [active]; null once [ended].
  final ServerNotice? notice;
  final StageCalendarCopy copy;
  final List<StageCalendarDoor> doors;

  /// Today's door when within the active calendar window; null otherwise.
  StageCalendarDoor? get todayDoor {
    for (final door in doors) {
      if (door.isToday) return door;
    }
    if (todayDay case final day?) {
      for (final door in doors) {
        if (door.day == day) return door;
      }
    }
    return null;
  }

  /// Fraction of collected doors out of [totalDays] in `[0, 1]`.
  double get progressFraction =>
      totalDays <= 0 ? 0 : (collectedCount / totalDays).clamp(0, 1).toDouble();

  bool get isComplete => totalDays > 0 && collectedCount >= totalDays;
  bool get hasRules => notice != null;

  static StageCalendar? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = jsonMap(raw);
    final doors = [
      for (final entry in jsonList(json['doors']))
        ?StageCalendarDoor.fromJson(entry),
    ];
    if (doors.isEmpty) return null;

    final copy = StageCalendarCopy.fromJson(json['copy']);
    final totalDays = max(doors.length, intValue(json['totalDays']));
    final collectedCount = json['collectedCount'] is num
        ? intValue(json['collectedCount']).clamp(0, totalDays)
        : doors.where((d) => d.isCollected).length;
    final openedCount = json['openedCount'] is num
        ? intValue(json['openedCount']).clamp(0, totalDays)
        : doors.where((d) => !d.isFutureLocked).length;
    final missedCount = json['missedCount'] is num
        ? intValue(json['missedCount']).clamp(0, totalDays)
        : doors.where((d) => d.isMissed).length;

    return StageCalendar(
      year: intValue(json['year']),
      month: intValue(json['month']),
      title: _optText(json['title']) ?? copy.entryTitle,
      eyebrow: _optText(json['eyebrow']) ?? '',
      subtitle: _optText(json['subtitle']) ?? '',
      heading: _optText(json['heading']) ?? '',
      firstDate: textValue(json['firstDate']).trim(),
      lastDate: textValue(json['lastDate']).trim(),
      generalDate: textValue(json['generalDate']).trim(),
      todayDate: textValue(json['todayDate']).trim(),
      todayDay: json['todayDay'] is num ? intValue(json['todayDay']) : null,
      serverNow: DateTime.tryParse(textValue(json['serverNow']))?.toLocal(),
      active: json['active'] == true,
      ended: json['ended'] == true,
      visibleInMenu: json['visibleInMenu'] == true,
      totalDays: totalDays,
      openedCount: openedCount,
      collectedCount: collectedCount,
      missedCount: missedCount,
      todayStatus: StageCalendarDoorStatus.tryParse(json['todayStatus']),
      todayMissions: StageCalendarMissionsSummary.fromJson(
        json['todayMissions'],
      ),
      notice: ServerNotice.fromJson(json['notice']),
      copy: copy,
      doors: doors,
    );
  }
}

class _StageCalendarNotifier extends ValueNotifier<StageCalendar?> {
  _StageCalendarNotifier() : super(null);

  StageCalendar? _current;
  bool _retired = false;
  bool _disposed = false;
  int _notifying = 0;

  @override
  StageCalendar? get value => _current;

  @override
  set value(StageCalendar? newValue) {
    if (_retired || _current == newValue) return;
    _current = newValue;
    _notifying++;
    try {
      notifyListeners();
    } finally {
      _notifying--;
      if (_retired && !_disposed && _notifying == 0) {
        _disposed = true;
        super.dispose();
      }
    }
  }

  void retire() {
    if (_retired) return;
    _retired = true;
    _current = null;
    if (_notifying == 0 && !_disposed) {
      _disposed = true;
      super.dispose();
    }
  }
}

class _StageCalendarSessionCache {
  _StageCalendarSessionCache(AppController controller)
    : epoch = controller.sessionEpoch,
      notifier = _StageCalendarNotifier() {
    final controllerRef = WeakReference(controller);
    late final VoidCallback listener;
    listener = () {
      final current = controllerRef.target;
      if (current == null || current.sessionEpoch != epoch) {
        dispose(current);
      }
    };
    _controllerListener = listener;
    controller.addListener(listener);
  }

  final int epoch;
  final _StageCalendarNotifier notifier;
  late final VoidCallback _controllerListener;
  DateTime? latestServerNow;
  bool _disposed = false;

  void dispose(AppController? controller) {
    if (_disposed) return;
    _disposed = true;
    if (controller != null) {
      if (identical(_calendarCaches[controller], this)) {
        _calendarCaches[controller] = null;
      }
      controller.removeListener(_controllerListener);
    }
    notifier.retire();
  }
}

final _calendarCaches = Expando<_StageCalendarSessionCache>(
  'stageCalendarState',
);

DateTime? _parseCalendarServerNow(Object? raw) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  return DateTime.tryParse(trimmed)?.toUtc();
}

DateTime? _effectiveCalendarServerNow(DateTime? tracked, DateTime? current) {
  if (tracked == null) return current;
  if (current == null) return tracked;
  return current.isAfter(tracked) ? current : tracked;
}

void _evictStaleCalendarCache(AppController controller) {
  final existing = _calendarCaches[controller];
  if (existing != null && existing.epoch != controller.sessionEpoch) {
    existing.dispose(controller);
  }
}

_StageCalendarSessionCache _calendarCache(AppController controller) {
  _evictStaleCalendarCache(controller);
  return _calendarCaches[controller] ??= _StageCalendarSessionCache(controller);
}

/// Shared live calendar state for [controller], scoped to
/// [AppController.sessionEpoch] and updated whenever wardrobe, missions, run
/// results or `/games/runner/calendar` return fresh data.
ValueNotifier<StageCalendar?> stageCalendarNotifier(AppController controller) =>
    _calendarCache(controller).notifier;

StageCalendar? _recordStageCalendar(
  AppController controller,
  StageCalendar? calendar, {
  required bool allowClear,
  DateTime? fallbackServerNow,
}) {
  _evictStaleCalendarCache(controller);
  if (calendar == null && !allowClear) {
    return _calendarCaches[controller]?.notifier.value;
  }
  final cache = _calendarCache(controller);
  final incomingServerNow =
      calendar?.serverNow?.toUtc() ?? fallbackServerNow?.toUtc();
  final latest = _effectiveCalendarServerNow(
    cache.latestServerNow,
    cache.notifier.value?.serverNow?.toUtc(),
  );
  if (incomingServerNow != null &&
      latest != null &&
      incomingServerNow.isBefore(latest)) {
    return cache.notifier.value;
  }
  if (incomingServerNow != null) {
    cache.latestServerNow = incomingServerNow;
  }
  cache.notifier.value = calendar;
  return cache.notifier.value;
}

/// Publishes a fresh [calendar] snapshot for [controller]. When [calendar] is
/// null, existing state is only cleared if [allowClear] is true (e.g. a server
/// announcing `runnerCalendar` explicitly returned no active calendar).
/// Snapshots whose `serverNow` is strictly older than the latest snapshot in
/// the current session epoch are ignored.
void recordStageCalendar(
  AppController controller,
  StageCalendar? calendar, {
  bool allowClear = false,
}) {
  _recordStageCalendar(controller, calendar, allowClear: allowClear);
}

/// Fetches the live calendar payload from `GET /games/runner/calendar` and
/// updates [stageCalendarNotifier]. Returns null before Day 1 or when the
/// server does not announce `runnerCalendar`.
Future<StageCalendar?> loadStageCalendar(AppController controller) async {
  if (!stageCalendarAvailable(controller)) return null;
  final epoch = controller.sessionEpoch;
  final data = await controller.remote('/games/runner/calendar');
  final calendar = StageCalendar.fromJson(data['calendar']);
  if (controller.sessionEpoch != epoch) {
    _evictStaleCalendarCache(controller);
    return null;
  }
  return _recordStageCalendar(
    controller,
    calendar,
    allowClear: true,
    fallbackServerNow: _parseCalendarServerNow(data['now']),
  );
}
