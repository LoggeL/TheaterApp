// Effort budget: the whole three-mission crate should have median completion <= 10 runs,
// not a ten-run history mistaken for that outcome. Sample quantiles are estimates, not guarantees.
//
// Policy 3 (30.11.2026): the crate was full after a median of 1–3 runs (mission-report 16.–29.11.,
// 20 players, 367 missions), single-run missions advance in parallel and a good run ticks off
// several. "Today in total" missions (`dayMissionTypes`) now exist in every slot and sum a
// dimension over the day's runs: the person's median run times `dayFactor`. Halved on request
// ("entspannter", 30.11.2026, before going live): 1 / 2 / 3.5 median runs instead of 2 / 4 / 7, the
// series two runs in every slot. The crate targets a median of about four runs, at most ten
// (docs/daily-mission-effort.md).
export const missionEffort = Object.freeze({ version: 3, window: 10, minSamples: 5, maxAgeDays: 30,
  completionRuns: 10, quantile: { easy: 0.4, medium: 0.6, hard: 0.8 }, median: 0.5,
  // Qualifying runs at the median run a series needs, by slot (two at least: one would be no series).
  seriesCount: Object.freeze({ easy: 2, medium: 2, hard: 2 }),
  // Day totals: this many median runs, by slot (`nice`-rounded).
  dayFactor: Object.freeze({ easy: 1, medium: 2, hard: 3.5 }) });
// The slots are spread (11.11.2026): of ten recent runs about seven reach the easy target, five the
// medium and three the hard one (0.5/0.6/0.7 before: six, five and four, so hard was hardly harder
// than easy). Series and day totals stay on the median run (`median`), whatever their slot.

/** Missions whose progress adds up over the day's runs (`scope: 'day'`), besides the series `runs`. */
export const dayMissionTypes = Object.freeze(['dailyDistance', 'dailyPoints', 'dailyCollect', 'dailyPass', 'dailyGround', 'dailyCeiling']);
export const isDayMission = type => type === 'runs' || dayMissionTypes.includes(type);

/** The qualifying runs of a series in [slot]: the type's `count` (a number or by slot), else the policy's. */
export const seriesCount = (r, slot) => typeof r?.count === 'number' ? r.count : r?.count?.[slot] ?? missionEffort.seriesCount[slot] ?? missionEffort.seriesCount.easy;

const quantile = (values, q) => [...values].sort((a, b) => a - b)[Math.floor((values.length - 1) * q)];

/**
 * What a run adds to a day-total mission of [type] (and [kind]), from a recent sample `{ m, s, st }`;
 * undefined if the sample cannot tell (no statistics).
 */
export function daySampleValue(type, kind, x) {
  switch (type) {
    case 'dailyDistance': return x.m;
    case 'dailyPoints': return x.s;
    case 'dailyCollect': return x.st?.[kind];
    case 'dailyPass': return x.st ? x.st.passed?.[kind] ?? 0 : undefined;
    case 'dailyGround': return x.st?.ground;
    case 'dailyCeiling': return x.st?.ceiling;
    default: return undefined;
  }
}

/** null means cold start; [] means measured but not offered (including zero specialty values). */
export function recentMissionOptions(type, slot, ctx, nice, debuts) {
  const recent = ctx.recent ?? [], r = ctx.rules.types[type];
  if (recent.length < missionEffort.minSamples) return null;
  // A type may ask more of its single runs than the slot does (`quantile` in its rules).
  const q = r.quantile?.[slot] ?? missionEffort.quantile[slot];
  const values = fn => recent.map(fn).filter(v => Number.isFinite(v) && v >= 0);
  // Never round upward across the empirical success quantile.
  const target = (vs, min, max, percentile = q) => {
    if (vs.length < missionEffort.minSamples) return null;
    const v = quantile(vs, percentile);
    return v < min ? null : Math.min(max, Math.floor(v), nice(v));
  };
  const option = (vs, min, max) => { const t = target(vs, min, max); return t === null ? [] : [{ target: t }]; };
  // Day totals: the median run times the slot's factor, a round figure. A dimension whose median
  // run is 0 is not offered (most runs add nothing to it).
  const total = (vs, min, max) => {
    if (vs.length < missionEffort.minSamples) return [];
    const base = quantile(vs, missionEffort.median);
    if (!(base > 0)) return [];
    const goal = Math.min(max, nice(base * (r.dayFactor ?? missionEffort.dayFactor)[slot]));
    return goal < min ? [] : [{ target: goal }];
  };
  const metres = values(x => x.m);
  const obstacles = ['crate', 'flat', 'lamp', 'border', 'sandbag', ...debuts.map(([, k]) => k)];
  switch (type) {
    case 'distance': return option(metres, r.min, r.max);
    case 'points': return option(values(x => x.s), r.min, r.max);
    case 'ground': case 'ceiling': return option(values(x => x.st?.[type]), r.min, r.max);
    case 'noPickup': return option(values(x => x.st ? x.st.beforePickup ?? (x.m === x.s ? x.m : 0) : undefined), r.min, r.max);
    case 'collect': return Object.entries(r.kinds).flatMap(([kind, k]) => option(values(x => x.st?.[kind]), k.min, r.max).map(o => ({ kind, ...o })));
    case 'pass': return obstacles
      .flatMap(kind => option(values(x => x.st ? x.st.passed?.[kind] ?? 0 : undefined), debuts.some(([, k]) => k === kind) ? r.debutMin : r.min, r.max).map(o => ({ kind, ...o })));
    case 'runs': {
      const min = target(metres, r.min, r.max, missionEffort.median);
      return min === null ? [] : [{ target: seriesCount(r, slot), min }];
    }
    case 'dailyDistance': case 'dailyPoints': case 'dailyGround': case 'dailyCeiling':
      return total(values(x => daySampleValue(type, undefined, x)), r.min, r.max);
    case 'dailyCollect': return Object.entries(r.kinds).flatMap(([kind, k]) => total(values(x => daySampleValue(type, kind, x)), k.min, r.max).map(o => ({ kind, ...o })));
    case 'dailyPass': return obstacles.flatMap(kind => total(values(x => daySampleValue(type, kind, x)), r.min, r.max).map(o => ({ kind, ...o })));
    case 'reach': {
      const distance = target(metres, 1, Infinity);
      const hit = debuts.findLast(([m]) => m <= distance);
      return hit ? [{ kind: hit[1], target: hit[0] }] : [];
    }
    default: return [];
  }
}
