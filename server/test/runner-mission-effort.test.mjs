import test from 'node:test';
import assert from 'node:assert/strict';
import { missionOptions, missionRules, missionSlots, dayMissions, seeded } from '../src/runner-missions.mjs';

const recent = Array.from({ length: 10 }, (_, i) => ({ m: 80 + i * 10, s: 120 + i * 15,
  st: { rose: 4, mask: 2, star: 0, ground: 25, ceiling: 0, beforePickup: 12, passed: { crate: 3 } } }));

// Independent reference evaluator: all three slots progress in parallel, including the
// multi-success and cumulative types. Synthetic fixtures are NOT historical counterfactuals.
// Without statistics ([stats] false) runs add nothing to statistics-based goals, as on the server.
const runValue = (m, x, stats) => {
  const st = stats ? x.st : undefined;
  switch (m.type) {
    case 'distance': case 'reach': case 'dailyDistance': return x.m;
    case 'points': case 'dailyPoints': return x.s;
    case 'collect': case 'dailyCollect': return st?.[m.kind] ?? 0;
    case 'pass': case 'dailyPass': return st?.passed?.[m.kind] ?? 0;
    case 'noPickup': return st?.beforePickup ?? 0;
    case 'ground': case 'dailyGround': return st?.ground ?? 0;
    case 'ceiling': case 'dailyCeiling': return st?.ceiling ?? 0;
    default: return 0;
  }
};
function completionRuns(missions, next, stats = true) {
  const progress = missions.map(() => 0);
  for (let run = 1; run <= 100; run++) {
    const x = next();
    missions.forEach((m, i) => {
      progress[i] = m.type.startsWith('daily') ? progress[i] + runValue(m, x, stats)
        : m.type === 'runs' ? progress[i] + (x.m >= m.min ? 1 : 0) : Math.max(progress[i], runValue(m, x, stats));
    });
    if (missions.length === 3 && missions.every((m, i) => progress[i] >= m.target)) return run;
  }
  return Infinity;
}
const quantileOf = (sorted, q) => { const pos = (sorted.length - 1) * q, lo = Math.floor(pos), hi = Math.ceil(pos); return sorted[lo] + (sorted[hi] - sorted[lo]) * (pos - lo); };

// A player of median run [D] metres, spread [sigma] (log-normal: steady to erratic) and 12 %
// instant exits, with a personal play style for pickups, floor and fly loft; obstacles per metre as
// on the course (debuts only beyond their metres).
function player(D, sigma, random) {
  const normal = () => Math.sqrt(-2 * Math.log(1 - random())) * Math.cos(2 * Math.PI * random());
  const count = mean => { let n = 0; for (let left = mean; left > 0; left -= 1) if (random() < Math.min(1, left)) n++; return n; };
  const style = { rose: (0.3 + 1.2 * random()) / 15, mask: (0.3 + 1.2 * random()) / 50, star: (0.3 + 1.2 * random()) / 250,
    ground: 0.2 + 0.5 * random(), ceiling: random() < 0.4 ? 0 : 0.15 * random() };
  return () => {
    const m = random() < 0.12 ? 5 + Math.floor(15 * random()) : Math.max(20, Math.round(D * Math.exp(sigma * normal())));
    const rose = count(m * style.rose), mask = count(m * style.mask), star = count(m * style.star);
    const passed = { crate: count(m / 35), flat: count(m / 60), lamp: count(m / 40) };
    for (const [at, kind, every] of [[80, 'border', 70], [150, 'sandbag', 90], [185, 'drum', 90], [370, 'pile', 90], [555, 'truss', 90], [740, 'drop', 90]]) if (m > at) passed[kind] = count((m - at) / every);
    const first = Math.round(-Math.log(1 - random()) / (style.rose + style.mask + style.star) * (0.5 + random()));
    return { m, s: m + rose * 5 + mask * 10 + star * 25, st: { rose, mask, star, passed,
      ground: Math.floor(m * style.ground * (0.7 + 0.6 * random())), ceiling: Math.floor(m * style.ceiling * (0.5 + random())),
      beforePickup: rose + mask + star === 0 ? m : Math.min(m, first) } };
  };
}

test('whole daily crate median stays within ten runs across seeded synthetic skill fixtures', t => {
  for (const skill of [25, 100, 500, 1500, 6000]) {
    const random = seeded('synthetic-population', skill);
    const population = Array.from({ length: 100 }, (_, i) => {
      // Include 20% instant exits in future effort, even though they cannot calibrate skill.
      const m = i < 20 ? 0 : Math.max(20, Math.round(skill * (0.25 + 1.5 * random())));
      const rose = Math.floor(m / 20 * random()), mask = Math.floor(m / 60 * random()), star = Math.floor(m / 300 * random());
      return { m, s: m + rose * 5 + mask * 10 + star * 25, st: { rose, mask, star,
        ground: Math.floor(m / 3 * random()), ceiling: Math.floor(m / 8 * random()),
        beforePickup: rose + mask + star === 0 ? m : Math.floor(m / 10 * random()), passed: { crate: Math.floor(m / 30 * random()) } } };
    });
    for (const stats of [false, true]) {
      const outcomes = [];
      for (let day = 0; day < 1000; day++) {
        const draw = seeded('synthetic-day', skill, stats, day);
        const attempts = population.filter(x => x.m >= 20);
        const recent = Array.from({ length: 10 }, () => attempts[Math.floor(draw() * attempts.length)]);
        const ctx = { stats, best: { m: skill * 50, s: skill * 100 }, runs: 500, recent };
        const missions = dayMissions(day, '2026-11-11', ctx);
        assert.equal(missions.length, 3);
        outcomes.push(completionRuns(missions, () => population[Math.floor(draw() * population.length)], stats));
      }
      outcomes.sort((a, b) => a - b);
      const median = (outcomes[499] + outcomes[500]) / 2;
      const withinTen = outcomes.filter(n => n <= 10).length;
      t.diagnostic(JSON.stringify({ fixture: 'synthetic', skill, stats, days: outcomes.length, median, withinTen }));
      assert.ok(median <= 10, `skill ${skill}, stats ${stats}: median ${median}`);
      assert.ok(withinTen >= 500, 'denominator includes failures, not only completed crates');
    }
  }
});

test('zero and rare specialties are omitted instead of inflated to a minimum', () => {
  const ctx = { stats: true, runs: 500, best: { m: 9000, noPickup: 9000 }, recent };
  for (const slot of missionSlots) {
    assert.deepEqual(missionOptions('ceiling', slot, ctx), []);
    assert.ok(!missionOptions('collect', slot, ctx).some(o => o.kind === 'star'));
    assert.ok(!missionOptions('pass', slot, ctx).some(o => o.kind === 'drop'));
    assert.ok(missionOptions('noPickup', slot, ctx)[0].target <= 12);
  }
  const rare = { ...ctx, recent: recent.map((x, i) => ({ ...x, st: { ...x.st, beforePickup: i === 0 ? 2000 : 0 } })) };
  assert.deepEqual(missionOptions('noPickup', 'hard', rare), []);
});

test('cold-start goals cap lifetime records; noPickup never borrows normal distance', () => {
  const ctx = { runs: 500, stats: true, best: { m: 9000, s: 20000, noPickup: 40 } };
  for (const slot of missionSlots) {
    assert.ok(missionOptions('distance', slot, ctx)[0].target <= 400);
    assert.ok(missionOptions('noPickup', slot, ctx).every(o => o.target <= 40));
  }
  assert.deepEqual(missionOptions('noPickup', 'hard', { ...ctx, best: { m: 9000 } }), []);
});

test('every low-performance day still has all three distinct missions', () => {
  const ctx = { stats: false, runs: 100, best: { m: 9000, s: 20000 }, recent: Array.from({ length: 10 }, () => ({ m: 25, s: 25 })) };
  for (let person = 0; person < 500; person++) {
    const missions = dayMissions(person, '2026-11-11', ctx);
    assert.equal(missions.length, 3, `person ${person}`);
    assert.equal(new Set(missions.map(m => m.type)).size, 3);
  }
});

test('recent ordinary performance bounds every distance tier despite a lifetime outlier', () => {
  const ctx = { runs: 500, stats: true, best: { m: 9000, s: 20000 }, recent };
  for (const slot of missionSlots) {
    assert.ok(missionOptions('distance', slot, ctx)[0].target <= 150);
    assert.ok(missionOptions('points', slot, ctx)[0].target <= 225);
  }
});

test('policy 3: the crate takes a median of about three to five runs on realistic run distributions', t => {
  // 5 skills × 3 spreads × 2 client modes × 200 person-days; every attempt counts, also failures.
  const all = [];
  for (const D of [60, 150, 400, 1000, 2500]) for (const sigma of [0.3, 0.6, 0.9]) for (const stats of [true, false]) {
    const outcomes = [];
    for (let day = 0; day < 200; day++) {
      const random = seeded('policy-3', D, sigma, stats, day), next = player(D, sigma, random);
      const recent = [];
      while (recent.length < 10) { const x = next(); if (x.m >= 20) recent.push(x); }
      const best = { m: Math.max(...recent.map(x => x.m)) * 1.5, s: Math.max(...recent.map(x => x.s)) * 1.5 };
      const missions = dayMissions(`p${day}`, `2026-12-${String(1 + day % 28).padStart(2, '0')}`, { stats, best, runs: 200, recent });
      assert.equal(missions.length, 3);
      outcomes.push(completionRuns(missions, next, stats));
    }
    outcomes.sort((a, b) => a - b);
    const median = quantileOf(outcomes, 0.5);
    assert.ok(median >= 2 && median <= 10, `D ${D}, sigma ${sigma}, stats ${stats}: median ${median}`);
    all.push(...outcomes);
  }
  all.sort((a, b) => a - b);
  const summary = { days: all.length, p25: quantileOf(all, 0.25), median: quantileOf(all, 0.5), p75: quantileOf(all, 0.75), withinTen: all.filter(n => n <= 10).length };
  t.diagnostic(JSON.stringify({ fixture: 'log-normal', ...summary }));
  // Halved day totals (30.11.2026, on request "entspannter"): p25 3, median 4, p75 5, 95 % by run 10.
  assert.ok(summary.median >= 3 && summary.median <= 5, JSON.stringify(summary));
  assert.ok(summary.p75 <= 10, JSON.stringify(summary));
  assert.ok(summary.withinTen >= 0.9 * all.length, JSON.stringify(summary));
});

const sample = (m, st) => ({ m, s: Math.round(m * 1.5), st });
const steady = Array.from({ length: 10 }, (_, i) => sample(900 + i * 25, { rose: 18 + i, mask: 5, star: 0, ground: 300, ceiling: 0, beforePickup: 30 + i, passed: { crate: 25, drum: 6 } }));

test('day totals are the median run times the slot factor, rounded to an even figure', () => {
  const ctx = { stats: true, runs: 100, best: { m: 9000, s: 9000 }, recent: steady };
  // Median run (lower order statistic) 1000 m: 1000, 2000 and 3500 m today.
  assert.deepEqual(missionSlots.map(slot => missionOptions('dailyDistance', slot, ctx)[0].target), [1000, 2000, 3500]);
  // 1500 points: 5250 rounds to 5300 (steps of 100 from 3000 on).
  assert.deepEqual(missionSlots.map(slot => missionOptions('dailyPoints', slot, ctx)[0].target), [1500, 3000, 5300]);
  // Roses: median 22 per run (77 at hard, rounded to 75); stars are never collected, so there is no star total.
  assert.deepEqual(missionOptions('dailyCollect', 'easy', ctx).map(o => [o.kind, o.target]), [['rose', 22], ['mask', 5]]);
  assert.deepEqual(missionOptions('dailyCollect', 'hard', ctx).map(o => [o.kind, o.target]), [['rose', 75], ['mask', 18]]);
  assert.deepEqual(missionOptions('dailyPass', 'medium', ctx).map(o => [o.kind, o.target]), [['crate', 50], ['drum', 12]]);
  assert.deepEqual(missionOptions('dailyGround', 'medium', ctx), [{ target: 600 }]);
  assert.deepEqual(missionOptions('dailyCeiling', 'hard', ctx), [], 'a dimension with median 0 is not offered');
  // The series: two qualifying runs at the median run in every slot (a single one would be no series).
  assert.deepEqual(missionSlots.map(slot => missionOptions('runs', slot, ctx)[0]), [{ target: 2, min: 1000 }, { target: 2, min: 1000 }, { target: 2, min: 1000 }]);
});

test('day totals need statistics for statistics dimensions and start conservatively', () => {
  // Measured runs without statistics: metres and points only.
  const plain = { stats: true, runs: 100, best: { m: 2000, s: 2000 }, recent: steady.map(({ m, s }) => ({ m, s })) };
  assert.equal(missionOptions('dailyDistance', 'hard', plain)[0].target, 3500);
  for (const type of ['dailyCollect', 'dailyPass', 'dailyGround', 'dailyCeiling']) assert.deepEqual(missionOptions(type, 'hard', plain), [], type);
  // Older apps never get them at all.
  for (let person = 0; person < 200; person++) {
    for (const m of dayMissions(person, '2026-12-03', { ...plain, stats: false })) assert.ok(missionRules.types[m.type].basic, m.type);
  }
  // Cold start: a share of the record per run, capped by conservative start values.
  const none = { stats: true, runs: 0, best: {} };
  assert.deepEqual(missionSlots.map(slot => missionOptions('dailyDistance', slot, none)[0].target), [150, 250, 400]);
  const record = { stats: true, runs: 3, best: { m: 120, s: 150, rose: 4, ceiling: 0, passed: { crate: 3 } } };
  assert.deepEqual(missionSlots.map(slot => missionOptions('dailyDistance', slot, record)[0].target), [60, 90, 150]);
  assert.deepEqual(missionOptions('dailyCollect', 'hard', record).map(o => [o.kind, o.target]), [['rose', 5], ['mask', 6], ['star', 3]]);
  assert.deepEqual(missionOptions('dailyCeiling', 'hard', record), [], 'a measured zero is not offered');
  const huge = { stats: true, runs: 3, best: { m: 90000, s: 90000 } };
  assert.deepEqual(missionSlots.map(slot => missionOptions('dailyPoints', slot, huge)[0].target), missionRules.types.dailyPoints.start);
});

test('the single-run missions done in the first run ask more and come up less often', () => {
  const ctx = { stats: true, runs: 100, best: { m: 9000, s: 9000 },
    recent: Array.from({ length: 10 }, (_, i) => sample(500, { rose: 3, mask: 0, star: 0, ground: 100, ceiling: 10 + i * 10, beforePickup: 10 + i * 10, passed: {} })) };
  // p60/p80/p90 for no pickup (p40/p60/p80 before), p60/p75 for the fly loft at easy/medium.
  assert.deepEqual(missionSlots.map(slot => missionOptions('noPickup', slot, ctx)[0].target), [60, 80, 90]);
  assert.deepEqual(missionSlots.map(slot => missionOptions('ceiling', slot, ctx)[0].target), [60, 70, 80]);
  const weight = (type, slot) => { const w = missionRules.types[type].weight; return typeof w === 'number' ? w : w[slot]; };
  for (const slot of missionSlots) assert.ok(weight('noPickup', slot) <= 0.5 && weight('ceiling', slot) < 1.5, slot);
});
