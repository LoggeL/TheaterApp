import 'package:intl/intl.dart';

import '../../data/wardrobe_api.dart';
import '../wardrobe_cards.dart' show kmText;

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

/// "+1.240 Punkte · Tagesbonus +1.240 · noch 376 Punkte bis zur nächsten
/// Kiste", after a run; the bonus only with [showBonus] (`runnerDailyBonus`).
/// Older servers count metres: "+812 m · Tagesbonus +812 m · …".
String runProgressText(RunnerProgress p, {bool showBonus = false}) {
  final g = p.gainedPoints;
  if (p.inPoints && g != null) {
    return [
      '+${pointsText(g.run)}',
      if (showBonus && g.bonus > 0) 'Tagesbonus +${_number.format(g.bonus)}',
      if (g.missions > 0) 'Missionen +${_number.format(g.missions)}',
      nextCrateText(p),
    ].join(' · ');
  }
  return [
    '+${metersText(p.gained)}',
    if (showBonus && p.bonus > 0) 'Tagesbonus +${metersText(p.bonus)}',
    // Only servers with `runnerMissions` send it.
    if (p.missionBonus > 0) 'Missionen +${metersText(p.missionBonus)}',
    nextCrateText(p),
  ].join(' · ');
}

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

/// "+1,2 km fürs Ensemble · noch 18 km bis zur nächsten Überraschung", after
/// a run; a milestone with only the crate by its name.
String ensembleRunText(EnsembleRun e) =>
    '+${kmText(e.gained)} fürs Ensemble · noch ${kmText(e.remaining)} bis ${e.next.hidden ? 'zur nächsten Überraschung' : e.next.name}';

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

/// "Gage" with a figure, "1 Gage".
String gageText(int gage) => '${_number.format(gage)} Gage';
