import 'package:intl/intl.dart';

import '../../data/wardrobe_api.dart';

final _number = NumberFormat.decimalPattern('de');

/// "1.234 m".
String metersText(int meters) => '${_number.format(meters)} m';

/// "1.234 Punkte", "1 Punkt".
String pointsText(int points) =>
    '${_number.format(points)} ${points == 1 ? 'Punkt' : 'Punkte'}';

/// [value] in the unit the crates of [p] count: points
/// (`runnerCratePoints`), else metres (older servers).
String crateUnitText(RunnerProgress p, int value) =>
    p.inPoints ? pointsText(value) : metersText(value);

/// "noch 1.234 Punkte bis zur nächsten Kiste". With duplicates a complete
/// collection still gets crates.
String nextCrateText(RunnerProgress p) => p.complete && !p.dupes
    ? 'Fundus komplett – neue Kostüme kommen bald.'
    : 'noch ${crateUnitText(p, p.remaining)} bis zur nächsten Kiste';

/// Before a run while today's Tagesbonus is open (`runnerDailyBonus`).
const dailyBonusHint =
    'Tagesbonus: Dein erster Lauf heute zählt doppelt für die nächste Kiste.';

/// "12.400 Punkte erspielt + 1.240 Tagesbonus + 2.850 Missionen · noch …":
/// the crate points of [p] and where they come from, the Tagesbonus part
/// when [showBonus] and there is one. Older servers: the Kistenstrecke,
/// "2.888 m gelaufen + 812 m Tagesbonus · noch …".
String crateDistanceText(RunnerProgress p, {bool showBonus = false}) {
  if (p.points case final points?) {
    final bonus = showBonus ? points.bonus : 0;
    // What is not listed apart counts as played: the parts add up to the total.
    final played = points.total - bonus - points.missions;
    final parts = [
      '${pointsText(played)} erspielt',
      if (bonus > 0) '${_number.format(bonus)} Tagesbonus',
      if (points.missions > 0) '${_number.format(points.missions)} Missionen',
    ];
    return '${parts.join(' + ')} · ${nextCrateText(p)}';
  }
  final extra = [
    if (showBonus && p.bonusMeters > 0)
      '${metersText(p.bonusMeters)} Tagesbonus',
    if (p.missionMeters > 0) '${metersText(p.missionMeters)} Missionen',
  ];
  return extra.isEmpty
      ? '${metersText(p.meters)} gelaufen · ${nextCrateText(p)}'
      : '${[metersText(p.runMeters), ...extra].join(' + ').replaceFirst(' + ', ' gelaufen + ')} · ${nextCrateText(p)}';
}

/// "Ensemble-Ziel erreicht – freigeschaltet: Bühnenbild „Anno 1146“!": the
/// moment a reward stops being a surprise.
String ensembleReachedText(EnsembleMilestone m) {
  final what = m.rewardId == null
      ? m.name
      : m.rewardKind == null
      ? '„${m.name}“'
      : '${m.rewardKind!.singular} „${m.name}“';
  return m.rewardId == null
      ? 'Ensemble-Ziel erreicht: $what! Eine Ensemble-Kiste wartet in der Garderobe.'
      : 'Ensemble-Ziel erreicht – freigeschaltet: $what! Eine Ensemble-Kiste wartet in der Garderobe.';
}
