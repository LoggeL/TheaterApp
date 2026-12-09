import test from 'node:test';
import assert from 'node:assert/strict';
import { Store } from '../src/store.mjs';
import { Theater, apiFeatures } from '../src/theater.mjs';
import { createHttpServer } from '../src/http.mjs';
import { loadCatalog } from '../src/runner-wardrobe.mjs';
import { bestsOf, checkRunStats, chooseMission, dayMissions, legacyRunnerDebuts, missionOptions, missionRequestPrefix, missionRules, missionSlots, missionText, nice, raiseBest, runnerDebuts, seeded } from '../src/runner-missions.mjs';

// Tagesmissionen: three a day per person, measured on the own best runs.
const rarities = [{ id: 'hell', name: 'Hellblau', color: '#5E98D9', weight: 60, gage: 10 }];
const items = [
  { id: 'c0', kind: 'character', name: 'Engel Logge', rarity: 'hell', default: true },
  { id: 'b0', kind: 'backdrop', name: 'Wand', rarity: 'hell', default: true },
  { id: 'o0', kind: 'obstacles', name: 'Lager', rarity: 'hell', default: true },
  { id: 'f0', kind: 'fx', name: 'Ohne', rarity: 'hell', default: true },
  { id: 'h1', kind: 'character', name: 'Hell 1', rarity: 'hell' },
  { id: 'h2', kind: 'character', name: 'Hell 2', rarity: 'hell' },
];
const catalog = loadCatalog({ rarities, items, dupes: { shinyChance: { costume: 0.03, ensemble: 0.03, mission: 0.05 } }, ensemble: { every: 10, milestones: [{ km: 5 }] } });

function setup(t, { start = '2026-10-24T08:00:00Z', random = 0.5 } = {}) {
  const store = new Store(); t.after(() => store.close());
  const clock = { now: new Date(start) };
  const app = new Theater(store, { bootstrapEmail: 'admin@example.invalid', clock: () => clock.now, runnerCatalog: catalog, random: () => random });
  app.session({ uid: 'admin', name: 'Admin', email: 'admin@example.invalid', email_verified: true });
  let n = 0;
  const action = body => app.action('admin', body, `m-${++n}`);
  const member = (uid, name) => {
    const personId = action({ action: 'member.save', name }).id;
    app.session({ uid, name, email: `${uid}@example.invalid`, email_verified: true });
    action({ action: 'account.approve', uid, personId, version: 1, role: 'member' });
    return personId;
  };
  const sam = member('sam', 'Sam Beispiel');
  /** A run of 10 minutes ending at [at] (or 10 minutes from now); `stats` as the app sends them. */
  const play = (meters, { stats, score, at, uid = 'sam' } = {}) => {
    const pickupPoints = stats ? (stats.rose ?? 0) * 5 + (stats.mask ?? 0) * 10 + (stats.star ?? 0) * 25 : 0;
    const end = at ? Date.parse(at) : +clock.now + 600000;
    clock.now = new Date(end - 600000);
    const { roundId } = app.runnerStart(uid);
    clock.now = new Date(end);
    return app.runnerScore(uid, { roundId, score: score ?? meters + pickupPoints, meters, ...(stats ? { missionStats: stats } : {}) }).progress;
  };
  /** Sets today's missions of [personId] by hand. */
  const give = (personId, missions, extra = {}) => {
    app.runnerMissions('sam');
    const rec = store.get('runnerMissions', personId);
    store.put('runnerMissions', personId, { ...rec, missions: missions.map((m, i) => ({ slot: missionSlots[i], reward: missionRules.slots[missionSlots[i]].reward, unit: 'points', progress: 0, done: false, ...m })), ...extra });
  };
  return { store, app, clock, sam, play, give };
}

/** A window of runs around a typical [median] metres, with statistics. */
const windowOf = (median, n = 30) => Array.from({ length: n }, (_, i) => {
  const m = Math.round(median * (0.4 + 1.2 * i / (n - 1)));
  return { m, s: Math.round(m * 1.4), st: { rose: Math.round(m / 20), mask: Math.round(m / 60), star: Math.round(m / 300), ground: Math.round(m / 4), ceiling: Math.round(m / 14), passed: { crate: Math.round(m / 40), lamp: Math.round(m / 45), border: Math.round(m / 30), drum: m * 1.4 >= 250 ? Math.round(m / 80) : 0 } } };
});
/** The context of a person whose bests come from [window] (and the high score [best]). */
const ctxOf = (window, best = 0, stats = true) => ({ stats, ...bestsOf({ window }, best) });

test('servers announce the Tagesmissionen', t => {
  const { app } = setup(t);
  assert.ok(apiFeatures.includes('runnerMissions'));
  assert.ok(app.snapshot('sam').capabilities.features.includes('runnerMissions'));
});

test('three missions a day, easy to hard, never two of a type, the same for the same person and day', t => {
  const { app } = setup(t);
  const view = app.runnerMissions('sam');
  assert.equal(view.day, '2026-10-24');
  assert.deepEqual(view.missions.map(m => m.slot), ['easy', 'medium', 'hard']);
  assert.equal(new Set(view.missions.map(m => m.type)).size, 3);
  // Crate points: the 300, 600 and 1000 crate metres of before at 1.5 points per metre.
  assert.deepEqual(view.missions.map(m => [m.reward, m.rewardUnit]), [[450, 'points'], [900, 'points'], [1500, 'points']]);
  assert.ok(view.missions.every(m => m.text && m.unit && m.progress === 0 && !m.done));
  assert.equal(view.rerollAvailable, true);
  assert.deepEqual(app.runnerMissions('sam'), view);
  // Deterministic: the same person, day and runs give the same missions, another day others.
  const ctx = ctxOf(windowOf(300), 900);
  assert.deepEqual(dayMissions(7, '2026-10-24', ctx), dayMissions(7, '2026-10-24', ctx));
  const days = Array.from({ length: 20 }, (_, i) => JSON.stringify(dayMissions(7, `2026-11-${String(i + 1).padStart(2, '0')}`, ctx).map(m => [m.type, m.kind])));
  assert.ok(new Set(days).size >= 10, 'days vary');
  const scopes = { easy: [], medium: [], hard: [] };
  for (let d = 1; d <= 200; d++) {
    const made = dayMissions(d, '2026-12-01', ctx);
    assert.equal(new Set(made.map(m => m.type)).size, 3);
    for (const m of made) scopes[m.slot].push(m.type === 'runs' || m.type.startsWith('daily'));
  }
  // Policy 3: medium and hard mostly add up over the day (day totals or the series), easy mostly not.
  const share = slot => scopes[slot].filter(Boolean).length / scopes[slot].length;
  assert.ok(share('medium') > 0.6 && share('hard') > 0.6, JSON.stringify({ medium: share('medium'), hard: share('hard') }));
  assert.ok(share('easy') < 0.5, `easy ${share('easy')}`);
});

test('yesterday’s types are avoided where possible', () => {
  const ctx = ctxOf(windowOf(300), 900);
  let repeats = 0, fresh = 0;
  for (let i = 0; i < 300; i++) {
    const random = seeded('x', i), previous = new Set(['distance', 'points', 'collect']);
    if (previous.has(chooseMission('hard', ctx, new Set(), previous, random).type)) repeats++;
    if (previous.has(chooseMission('hard', ctx, new Set(), new Set(), seeded('x', i)).type)) fresh++;
  }
  assert.ok(repeats < fresh / 2, `${repeats} repeats against ${fresh}`);
});

test('cold starts are conservative record-bounded goals; measured quantiles can adapt both ways', () => {
  const none = ctxOf([]);
  assert.deepEqual(missionSlots.map(slot => missionOptions('distance', slot, none)[0].target), missionRules.types.distance.start);
  assert.deepEqual(missionOptions('collect', 'easy', none).map(o => [o.kind, o.target]), [['rose', 5], ['mask', 2], ['star', 1]]);
  assert.deepEqual(missionOptions('noPickup', 'hard', none), []);
  assert.deepEqual(missionOptions('reach', 'medium', none), []);
  const ctx = ctxOf(windowOf(200));
  assert.deepEqual([ctx.best.m, ctx.best.s, ctx.runs], [320, 448, 30]);
  assert.deepEqual(missionSlots.map(slot => missionOptions('distance', slot, ctx)[0].target), [95, 130, 180]);
  assert.deepEqual(missionOptions('runs', 'medium', ctx), [{ target: 2, min: 80 }]);
  assert.deepEqual([7.4, 47, 183, 812, 1424, 4321].map(nice), [7, 45, 180, 800, 1400, 4300]);
  const huge = { stats: true, best: { m: 90000, s: 99000 }, runs: 100 };
  assert.equal(missionOptions('distance', 'hard', huge)[0].target, 200);
  assert.equal(missionOptions('points', 'hard', huge)[0].target, 300);
  const measured = { ...huge, recent: Array.from({ length: 10 }, () => ({ m: 90000, s: 99000 })) };
  assert.equal(missionOptions('distance', 'hard', measured)[0].target, missionRules.types.distance.max);
  assert.deepEqual(missionOptions('ceiling', 'hard', measured), [], 'unmeasured specialties are not fabricated');
  assert.deepEqual(missionOptions('debut', 'hard', ctx), []);
});

test('the bests only rise, statistics only from plausible runs, without a pickup only exact runs', () => {
  const best = { m: 300, s: 400, rose: 10, ground: 50, passed: { crate: 5 } };
  const worse = raiseBest(best, { meters: 100, score: 120, stats: { rose: 4, mask: 0, star: 0, ground: 20, ceiling: 3, passed: { crate: 1 } } });
  assert.deepEqual([worse.m, worse.s, worse.rose, worse.ground, worse.ceiling, worse.passed.crate, worse.noPickup], [300, 400, 10, 50, 3, 5, undefined]);
  const better = raiseBest(best, { meters: 500, score: 500, stats: { rose: 0, mask: 0, star: 0, ground: 90, ceiling: 0, passed: { crate: 9, lamp: 2 } } });
  assert.deepEqual([better.m, better.s, better.ground, better.passed.crate, better.passed.lamp, better.noPickup], [500, 500, 90, 9, 2, 500]);
  // Without (plausible) statistics only metres and points.
  assert.deepEqual(raiseBest(best, { meters: 600, score: 700, stats: null }), { ...best, m: 600, s: 700 });
  // From the earlier window once: its maxima and the high score.
  const { best: started, runs } = bestsOf({ window: windowOf(200) }, 999);
  assert.deepEqual([started.m, started.s, started.rose, started.passed.drum, runs], [320, 999, 16, 4, 30]);
  assert.equal(bestsOf({ best: { m: 50, s: 60 }, runs: 7 }, 80).best.s, 80);
});

test('records stay intact while sustained lower performance reduces only future targets', t => {
  const { app, store, sam, play, clock } = setup(t);
  store.put('runnerMissions', sam, { personId: sam, best: { m: 1400, s: 2000 }, runs: 40 });
  const today = app.runnerMissions('sam');
  for (let i = 0; i < 10; i++) play(25, { stats: { ground: 25 } });
  play(2000, { stats: { ground: 400 } });
  assert.deepEqual(app.runnerMissions('sam').missions.map(m => [m.type, m.target, m.min]), today.missions.map(m => [m.type, m.target, m.min]));
  assert.equal(store.get('runnerMissions', sam).best.m, 2000);
  clock.now = new Date('2026-10-25T08:00:00Z');
  app.runnerMissions('sam');
  const ctx = store.get('runnerMissions', sam).effortBasis;
  assert.deepEqual(missionSlots.map(slot => missionOptions('distance', slot, ctx)[0].target), [25, 25, 25]);
});

test('adaptive samples are bounded, timestamped, ordinary only and frozen until the next day', t => {
  const { app, store, sam, play, clock } = setup(t);
  store.put('runnerMissions', sam, { personId: sam, best: { m: 9000, s: 20000 }, runs: 100 });
  const today = app.runnerMissions('sam');
  for (let i = 0; i < 12; i++) play(80 + i * 5, { stats: { ground: 25, beforePickup: 10, rose: 2 } });
  const rec = store.get('runnerMissions', sam);
  assert.equal(rec.recent.length, 10);
  assert.ok(rec.recent.every(x => Number.isFinite(Date.parse(x.at)) && x.st.beforePickup === 10));
  assert.deepEqual(app.runnerMissions('sam').missions.map(m => [m.type, m.target, m.min]), today.missions.map(m => [m.type, m.target, m.min]));
  const basis = rec.effortBasis;
  assert.equal(basis.recent.length, 0, 'today and its rerolls retain their original basis');
  assert.deepEqual(rec.best.m, 9000, 'records survive independently of adaptive targets');
  clock.now = new Date('2026-10-25T08:00:00Z');
  app.runnerMissions('sam');
  assert.equal(store.get('runnerMissions', sam).effortBasis.recent.length, 10);
  clock.now = new Date('2026-12-01T08:00:00Z');
  app.runnerMissions('sam');
  assert.equal(store.get('runnerMissions', sam).effortBasis.recent.length, 0, 'stale samples are not recent');
});

test('weekly results and retries never contaminate ordinary calibration samples', t => {
  const { app, store, sam, clock } = setup(t);
  const week = app.runnerWeekly('sam').week;
  const { roundId } = app.runnerStart('sam', { weekly: { week, ranked: false } });
  clock.now = new Date(+clock.now + 600000);
  const body = { roundId, score: 500, meters: 500 };
  app.runnerScore('sam', body);
  app.runnerScore('sam', body);
  assert.deepEqual(store.get('runnerMissions', sam).recent, []);
  const normal = app.runnerStart('sam');
  clock.now = new Date(+clock.now + 600000);
  const ordinary = { roundId: normal.roundId, score: 100, meters: 100 };
  app.runnerScore('sam', ordinary);
  app.runnerScore('sam', ordinary);
  assert.equal(store.get('runnerMissions', sam).recent.length, 1);
});

test('texts name the target in German', () => {
  assert.equal(missionText({ type: 'distance', target: 850 }).text, 'Lauf 850 m in einem Durchgang');
  assert.equal(missionText({ type: 'collect', kind: 'rose', target: 25 }).text, 'Sammle 25 Rosen in einem Lauf');
  assert.equal(missionText({ type: 'collect', kind: 'star', target: 1 }).text, 'Sammle 1 Stern in einem Lauf');
  assert.equal(missionText({ type: 'ground', target: 300 }).text, 'Bleib 300 m am Boden in einem Lauf');
  assert.equal(missionText({ type: 'ceiling', target: 150 }).text, 'Flieg 150 m unter der Decke in einem Lauf');
  assert.equal(missionText({ type: 'pass', kind: 'truss', target: 8 }).text, 'Unterquere 8 Traversen in einem Lauf');
  assert.equal(missionText({ type: 'pass', kind: 'drum', target: 3 }).text, 'Komm an 3 Kabeltrommeln vorbei in einem Lauf');
  assert.equal(missionText({ type: 'dailyDistance', target: 1500 }).text, 'Lauf heute insgesamt 1.500 m');
  assert.equal(missionText({ type: 'reach', kind: 'truss', target: 555 }).text, 'Erreiche die Traverse: 555 m in einem Lauf');
  assert.deepEqual(missionText({ type: 'reach', kind: 'drum', target: 185 }), { text: 'Erreiche die Kabeltrommel: 185 m in einem Lauf', unit: 'm' });
  // Made before the debuts went by metres.
  assert.equal(missionText({ type: 'debut', kind: 'truss', target: 750 }).text, 'Erreiche die Traverse: 750 Punkte in einem Lauf');
  assert.equal(missionText({ type: 'runs', target: 3, min: 200 }).text, 'Schaff heute 3 Läufe mit je mindestens 200 m');
  // Day totals (policy 3).
  assert.equal(missionText({ type: 'dailyDistance', target: 2000 }).text, 'Lauf heute insgesamt 2.000 m');
  assert.deepEqual(missionText({ type: 'dailyPoints', target: 3000 }), { text: 'Hol heute insgesamt 3.000 Punkte', unit: 'Punkte' });
  assert.deepEqual(missionText({ type: 'dailyCollect', kind: 'rose', target: 40 }), { text: 'Sammle heute insgesamt 40 Rosen', unit: 'Rosen' });
  assert.equal(missionText({ type: 'dailyCollect', kind: 'star', target: 1 }).text, 'Sammle heute insgesamt 1 Stern');
  assert.deepEqual(missionText({ type: 'dailyPass', kind: 'crate', target: 30 }), { text: 'Spring heute insgesamt über 30 Requisitenkisten', unit: 'Requisitenkisten' });
  assert.equal(missionText({ type: 'dailyPass', kind: 'lamp', target: 20 }).text, 'Flieg heute insgesamt unter 20 Scheinwerfern hindurch');
  assert.equal(missionText({ type: 'dailyPass', kind: 'sandbag', target: 12 }).text, 'Lass heute insgesamt 12 Sandsäcke hinter dir');
  assert.equal(missionText({ type: 'dailyPass', kind: 'drum', target: 5 }).text, 'Komm heute insgesamt an 5 Kabeltrommeln vorbei');
  assert.equal(missionText({ type: 'dailyPass', kind: 'truss', target: 1 }).text, 'Unterquere heute insgesamt 1 Traverse');
  assert.deepEqual(missionText({ type: 'dailyGround', target: 1200 }), { text: 'Bleib heute insgesamt 1.200 m am Boden', unit: 'm' });
  assert.deepEqual(missionText({ type: 'dailyCeiling', target: 250 }), { text: 'Flieg heute insgesamt 250 m unter der Decke', unit: 'm' });
});

test('day totals add up over the day\'s runs; statistics dimensions only from plausible statistics', t => {
  const { app, store, sam, play, give } = setup(t);
  give(sam, [{ type: 'dailyCollect', kind: 'rose', target: 10 }, { type: 'dailyPoints', target: 700 }, { type: 'dailyPass', kind: 'crate', target: 6 }]);
  const view = app.runnerMissions('sam');
  assert.deepEqual(view.missions.map(m => m.scope), ['day', 'day', 'day']);
  assert.equal(view.missions[0].text, 'Sammle heute insgesamt 10 Rosen');
  const first = play(200, { stats: { rose: 4, ground: 50, ceiling: 0, passed: { crate: 3 } } });
  assert.deepEqual(first.missions.missions.map(m => m.progress), [4, 220, 3]);
  assert.deepEqual(first.missions.completed ?? [], []);
  // Without statistics (or implausible ones) a run adds its metres and points, nothing else.
  const plain = play(150);
  assert.deepEqual(plain.missions.missions.map(m => m.progress), [4, 370, 3]);
  const implausible = play(100, { stats: { rose: 2, ground: 500, ceiling: 0, passed: { crate: 2 } } });
  assert.deepEqual(implausible.missions.missions.map(m => m.progress), [4, 480, 3]);
  // Not a single run of these makes any of them; together they do.
  const last = play(300, { stats: { rose: 6, ground: 50, ceiling: 0, passed: { crate: 3 } } });
  assert.deepEqual(last.missions.completed, ['easy', 'medium', 'hard']);
  assert.deepEqual(last.missions.missions.map(m => m.progress), [10, 700, 6], 'progress shows at most the target');
  assert.equal(last.missions.crate.earned, true);
  assert.deepEqual(store.get('runnerMissions', sam).todayTotals, { s: 810, rose: 10, mask: 0, star: 0, ground: 100, ceiling: 0, passed: { crate: 6 } });
  assert.equal(store.get('runnerMissions', sam).todayMeters, 750);
});

test('a day total rerolled in counts today\'s runs so far; a new day starts the sums at zero', t => {
  const { app, store, clock, sam, play, give } = setup(t);
  play(200, { stats: { rose: 3, ground: 20, ceiling: 0, passed: { crate: 2 } } });
  play(100, { stats: { rose: 1, ground: 20, ceiling: 0 } });
  // Only a day total of roses is left to roll in (the day's frozen cold-start basis: 5 roses).
  app.missionRules = { ...missionRules, types: { dailyCollect: { ...missionRules.types.dailyCollect, kinds: { rose: missionRules.types.dailyCollect.kinds.rose } } } };
  give(sam, [{ type: 'collect', kind: 'rose', target: 50 }]);
  const view = app.runnerMissionReroll('sam', 'r-daily', { slot: 'easy' });
  assert.deepEqual([view.missions[0].type, view.missions[0].target, view.missions[0].progress, view.missions[0].done], ['dailyCollect', 5, 4, false]);
  assert.deepEqual(play(50, { stats: { rose: 1, ground: 0, ceiling: 0 } }).missions.completed, ['easy']);
  clock.now = new Date('2026-10-25T09:00:00Z');
  app.runnerMissions('sam');
  assert.deepEqual(store.get('runnerMissions', sam).todayTotals, {});
});

test('the run statistics are checked for plausibility', () => {
  const ok = { rose: 4, mask: 2, star: 1, ground: 80, ceiling: 20, passed: { crate: 5, border: 4, drum: 1 } };
  const run = { meters: 300, score: 300 + 20 + 20 + 25, metersSent: true };
  assert.deepEqual(checkRunStats(ok, run), { rose: 4, mask: 2, star: 1, ground: 80, ceiling: 20, passed: { crate: 5, border: 4, drum: 1 } });
  const bad = [
    [{ ...ok, ground: 290 }, run], // floor and fly loft more than the distance
    [{ ...ok, rose: 5 }, run], // pickups do not add up to the points beyond the metres
    [{ ...ok, rose: -1 }, run], [{ ...ok, mask: 1.5 }, run], [{ ...ok, passed: { dragon: 1 } }, run], [{ ...ok, passed: [] }, run],
    [{ ...ok, passed: { crate: 60 } }, run], // more obstacles than sections fit
    [{ ...ok, passed: { truss: 1 } }, run], // a truss below 555 m (and below 750 points)
    [{ ...ok, passed: { pile: 1 } }, { ...run, course: 2 }], // a pile below 370 m in an app whose obstacles join by metres
    [{ rose: 36, mask: 0, star: 0, ground: 0, ceiling: 0 }, { meters: 50, score: 230, metersSent: true }], // more rows than sections
    [{ ground: 0, ceiling: 0, passed: { border: 1 } }, { meters: 60, score: 60, metersSent: true }], // borders only from 80 m
    [ok, { ...run, metersSent: false }], // without the exact metres nothing can be checked
    ['viel', run], [null, run],
  ];
  for (const [stats, r] of bad) assert.equal(checkRunStats(stats, r), null, JSON.stringify(stats));
});

test('debut obstacles count by metres; runs of older apps also by their points', () => {
  const stats = passed => ({ rose: 0, mask: 0, star: 0, ground: 0, ceiling: 0, passed });
  // 300 m with 520 points: the Kistenstapel joined older apps at 500 points, newer ones at 370 m.
  const old = { meters: 300, score: 520, metersSent: true }, pile = stats({ pile: 1 });
  pile.rose = 44;
  assert.deepEqual(checkRunStats(pile, old)?.passed, { pile: 1 });
  assert.equal(checkRunStats(pile, { ...old, course: 2 }), null);
  // 365 m: the first pile stands at 370 m and is passed a few metres ahead of the runner.
  assert.deepEqual(checkRunStats(stats({ pile: 1 }), { meters: 365, score: 365, metersSent: true, course: 2 })?.passed, { pile: 1 });
  assert.equal(checkRunStats(stats({ pile: 1 }), { meters: 350, score: 350, metersSent: true, course: 2 }), null);
  // Neither rule: 200 m with 400 points.
  const neither = stats({ pile: 1 }); neither.rose = 40;
  assert.equal(checkRunStats(neither, { meters: 200, score: 400, metersSent: true }), null);
  // Metres reached, points not: fine for both kinds of app (the new rule of an older app is not
  // known, it may be an app with metres that sends no `course`).
  assert.deepEqual(checkRunStats(stats({ drop: 1, truss: 2 }), { meters: 750, score: 750, metersSent: true })?.passed, { drop: 1, truss: 2 });
});

test('the debut metres meet a typical run where the points of before did', () => {
  // Where runs first got to each obstacle under the points of apps up to 0.14, as the app's course
  // test simulates it (test/runner_course_test.dart, which also checks that the app has these
  // metres): a careful player who ignores the pickups and one who takes every pickup. A typical run
  // is halfway; the first obstacle stands a few metres past its debut (the section the runner gets to).
  const careful = [202.9, 399.4, 598.7, 797.7], greedy = [174.7, 344.4, 520.1, 698.9];
  for (const [i, [meters, kind]] of runnerDebuts.entries()) {
    assert.equal(kind, legacyRunnerDebuts[i][1]);
    const typical = (careful[i] + greedy[i]) / 2;
    assert.ok(meters <= typical && meters >= typical * 0.97, `${kind}: ${meters} m against ${Math.round(typical)} m`);
  }
});

test('implausible statistics count for no mission, the run counts as before', t => {
  const { app, store, sam, play, give } = setup(t);
  give(sam, [{ type: 'distance', target: 100 }, { type: 'collect', kind: 'rose', target: 3 }, { type: 'ground', target: 50 }]);
  // Four roses but points as if there were none: not plausible.
  const run = play(300, { stats: { rose: 4, ground: 120, ceiling: 0 }, score: 300 });
  assert.deepEqual(run.missions.missions.map(m => [m.type, m.progress, m.done]), [['distance', 100, true], ['collect', 0, false], ['ground', 0, false]]);
  assert.equal(run.gained, 300);
  assert.equal(store.get('runnerScores', sam).rounds, 1);
  // The bests take its metres but not its statistics.
  assert.deepEqual([store.get('runnerMissions', sam).best.m, store.get('runnerMissions', sam).best.rose], [300, undefined]);
  // Plausible ones count.
  const next = play(300, { stats: { rose: 4, ground: 120, ceiling: 0 } });
  assert.deepEqual(next.missions.missions.map(m => m.done), [true, true, true]);
});

test('without a pickup: what is collected after the target does not take the mission back', t => {
  const { app, store, sam, play, give } = setup(t);
  give(sam, [{ type: 'noPickup', target: 100 }, { type: 'collect', kind: 'rose', target: 3 }, { type: 'distance', target: 5000 }]);
  // The reported run: 120 m without a pickup, then four roses until the end at 300 m.
  const run = play(300, { stats: { rose: 4, ground: 0, ceiling: 0, beforePickup: 120 } });
  assert.deepEqual(run.missions.missions.map(m => [m.type, m.progress, m.done]), [['noPickup', 100, true], ['collect', 3, true], ['distance', 300, false]]);
  assert.deepEqual(run.missions.completed, ['easy', 'medium']);
  assert.equal(run.missionBonus, 450 + 900);
  // The pickups after the target still count: for the points and the bests.
  assert.equal(run.gainedPoints.run, 320);
  assert.deepEqual([store.get('runnerScores', sam).best, store.get('runnerMissions', sam).best.rose], [320, 4]);
  // A made mission stays made, also with a later run that collects from the start.
  const next = play(300, { stats: { rose: 4, ground: 0, ceiling: 0, beforePickup: 0 } });
  assert.deepEqual([next.missions.missions[0].progress, next.missions.missions[0].done, next.missionBonus], [100, true, 0]);
  assert.equal(app.runnerMissions('sam').missions[0].done, true);
});

test('without a pickup: the longest stretch of the day counts, not reaching the target counts nothing', t => {
  const { sam, play, give } = setup(t);
  give(sam, [{ type: 'noPickup', target: 100 }]);
  // The first pickup at 80 m: not made, whatever follows, and the run shows how far it got.
  const short = play(300, { stats: { rose: 4, ground: 0, ceiling: 0, beforePickup: 80 } });
  assert.deepEqual([short.missions.missions[0].progress, short.missions.missions[0].done], [80, false]);
  const worse = play(300, { stats: { rose: 4, ground: 0, ceiling: 0, beforePickup: 30 } });
  assert.equal(worse.missions.missions[0].progress, 80);
  // Exactly the target, and a pickup right there, is enough.
  const exact = play(100, { stats: { rose: 1, ground: 0, ceiling: 0, beforePickup: 100 } });
  assert.deepEqual([exact.missions.missions[0].progress, exact.missions.missions[0].done], [100, true]);
});

test('without a pickup: a whole run without pickups makes it with the new app, too', t => {
  const { sam, play, give } = setup(t);
  give(sam, [{ type: 'noPickup', target: 100 }]);
  const run = play(150, { stats: { ground: 0, ceiling: 0, beforePickup: 150 } });
  assert.deepEqual([run.missions.missions[0].progress, run.missions.missions[0].done], [100, true]);
});

test('without a pickup: apps that do not send the metres before it keep the old measure', t => {
  const { store, sam, play, give } = setup(t);
  give(sam, [{ type: 'noPickup', target: 100 }, { type: 'distance', target: 5000 }]);
  // Statistics without the new field, with pickups: the whole run is broken, as before.
  const broken = play(300, { stats: { rose: 4, ground: 0, ceiling: 0 } });
  assert.deepEqual([broken.missions.missions[0].progress, broken.missions.missions[0].done, broken.missionBonus], [0, false, 0]);
  assert.equal(store.get('runnerMissions', sam).best.noPickup, undefined);
  // No statistics at all: nothing changes.
  assert.equal(play(300).missions.missions[0].progress, 0);
  // Statistics without the new field and without pickups: made, as before.
  const clean = play(150, { stats: { ground: 0, ceiling: 0 } });
  assert.deepEqual([clean.missions.missions[0].progress, clean.missions.missions[0].done], [100, true]);
  assert.equal(store.get('runnerMissions', sam).best.noPickup, 150);
});

test('without a pickup: claims no run can reach count for no mission, the run counts', t => {
  const { sam, store, play, give } = setup(t);
  give(sam, [{ type: 'noPickup', target: 100 }, { type: 'distance', target: 100 }, { type: 'collect', kind: 'rose', target: 3 }]);
  // All of the 40 roses (over 13 rows) from the last 30 m on: they do not fit the way.
  const run = play(300, { stats: { rose: 40, ground: 0, ceiling: 0, beforePickup: 270 } });
  assert.deepEqual(run.missions.missions.map(m => [m.type, m.progress, m.done]), [['noPickup', 0, false], ['distance', 100, true], ['collect', 0, false]]);
  assert.equal(run.gained, 300);
  assert.deepEqual([store.get('runnerScores', sam).rounds, store.get('runnerMissions', sam).best.noPickup], [1, undefined]);
  const base = { meters: 300, score: 320, metersSent: true }, stats = { rose: 4, ground: 0, ceiling: 0 };
  assert.equal(checkRunStats({ ...stats, beforePickup: 200 }, base).beforePickup, 200);
  // The whole way is possible: the last pickup row in the very last metres.
  assert.equal(checkRunStats({ ...stats, beforePickup: 300 }, base).beforePickup, 300);
  for (const beforePickup of [301, -1, 1.5, '120', null]) assert.equal(checkRunStats({ ...stats, beforePickup }, base), null, String(beforePickup));
  // Without pickups the answer can only be the whole way.
  const clean = { meters: 300, score: 300, metersSent: true };
  assert.equal(checkRunStats({ ground: 0, ceiling: 0, beforePickup: 300 }, clean).beforePickup, 300);
  assert.equal(checkRunStats({ ground: 0, ceiling: 0, beforePickup: 299 }, clean), null);
  assert.equal('beforePickup' in checkRunStats(stats, base), false, 'absent stays absent');
});

test('without a pickup: the bests take the longest stretch, also of runs that collect later', () => {
  const stats = { rose: 4, mask: 0, star: 0, ground: 0, ceiling: 0, passed: {} };
  const best = { m: 300, s: 400, noPickup: 200 };
  assert.equal(raiseBest(best, { meters: 500, score: 520, stats: { ...stats, beforePickup: 350 } }).noPickup, 350);
  assert.equal(raiseBest(best, { meters: 500, score: 520, stats: { ...stats, beforePickup: 50 } }).noPickup, 200);
  assert.equal(raiseBest({ m: 300, s: 400 }, { meters: 500, score: 520, stats: { ...stats, beforePickup: 0 } }).noPickup, undefined);
  // Above the share of the best distance it raises the targets of the coming days.
  const ctx = { stats: true, runs: 10, best: { m: 500, s: 500, noPickup: 400 } };
  assert.deepEqual(missionOptions('noPickup', 'hard', ctx), [{ target: 20 }]);
});

test('without a pickup: a result sent again counts once and gets the first answer', t => {
  const { app, clock, sam, give } = setup(t);
  give(sam, [{ type: 'noPickup', target: 100 }]);
  const { roundId } = app.runnerStart('sam');
  clock.now = new Date(+clock.now + 600000);
  const body = { roundId, score: 320, meters: 300, missionStats: { rose: 4, ground: 0, ceiling: 0, beforePickup: 120 } };
  const first = app.runnerScore('sam', body), again = app.runnerScore('sam', body);
  assert.equal(first.progress.missionBonus, 450);
  assert.deepEqual(again.progress, first.progress);
  assert.equal(app.runnerWardrobe('sam').stats.missionPoints, 450);
});

test('rewards: crate points once per mission, the Missionskiste for all three, not for the ensemble', t => {
  const { app, store, sam, play, give } = setup(t);
  give(sam, [{ type: 'distance', target: 100 }, { type: 'dailyDistance', target: 500 }, { type: 'collect', kind: 'star', target: 1 }]);
  const first = play(300);
  assert.equal(first.missionBonus, 450);
  assert.deepEqual(first.gainedPoints, { run: 300, bonus: 300, missions: 450 });
  assert.deepEqual(first.missions.completed, ['easy']);
  assert.equal(first.missions.missions[0].justDone, true);
  assert.equal(first.missions.missions[1].progress, 300);
  // Again over 100 m: no second reward.
  const second = play(250);
  assert.equal(second.missionBonus, 900);
  assert.deepEqual(second.missions.completed, ['medium']);
  assert.equal(second.points.missions, 1350);
  assert.equal(second.missionMeters, 0, 'no more crate metres');
  assert.equal(second.missionCrates, 0);
  const third = play(200, { stats: { star: 1, ground: 0, ceiling: 0 } });
  assert.equal(third.missionBonus, 1500);
  assert.equal(third.missions.allDone, true);
  assert.equal(third.missions.crate.earned, true);
  assert.equal(third.missionCrates, 1);
  assert.equal(third.missions.crate.shinyChance, 0.05);
  // More runs today bring neither points nor a second crate.
  const more = play(900, { stats: { star: 2, ground: 0, ceiling: 0 } });
  assert.deepEqual([more.missionBonus, more.points.missions, more.missionCrates], [0, 2850, 1]);
  // Crate points: the runs' points + Tagesbonus (300) + missions; statistics and ensemble: real metres only.
  const w = app.runnerWardrobe('sam');
  assert.equal(w.progress.meters, (300 + 250 + 225 + 950) + 300 + 2850);
  assert.deepEqual([w.stats.meters, w.stats.missionPoints], [1650, 2850]);
  assert.equal(w.ensemble.meters, 1650);
  assert.equal(store.get('runnerProgress', sam).missionPoints, 2850);
});

test('a mission made before crate points pays its metres at 1.5 points per metre', t => {
  const { app, sam, play, give } = setup(t);
  // Made on the day of the update, before it: the reward was crate metres and has no unit.
  give(sam, [{ type: 'distance', target: 100, reward: 300, unit: undefined }, { type: 'distance', target: 5000, reward: 600, unit: undefined }]);
  assert.deepEqual(app.runnerMissions('sam').missions.map(m => m.reward), [450, 900]);
  assert.equal(play(300).missionBonus, 450);
  assert.equal(app.runnerWardrobe('sam').progress.points.missions, 450);
});

test('the Missionskiste opens like a crate, with the shine chance of its kind', t => {
  for (const [random, shiny] of [[0.04, true], [0.06, false]]) {
    const { app, sam, play, give } = setup(t, { random });
    give(sam, [{ type: 'distance', target: 100 }, { type: 'points', target: 100 }, { type: 'dailyDistance', target: 100 }]);
    play(150);
    assert.throws(() => app.runnerOpenCrate('sam', 'mk', { crate: 'mission' }), { status: 400 });
    const opening = app.runnerOpenCrate('sam', `mk-${random}`, { dupes: true, crate: 'mission' });
    assert.equal(opening.outcome.crate, 'mission');
    // 0.04 is below the mission chance (5 %) but above the costume chance (3 %).
    assert.equal(opening.outcome.shiny, shiny);
    assert.equal(opening.wardrobe.progress.missionCrates, 0);
    assert.deepEqual(app.runnerOpenCrate('sam', `mk-${random}`, { dupes: true, crate: 'mission' }), opening);
    assert.throws(() => app.runnerOpenCrate('sam', 'again', { dupes: true, crate: 'mission' }), { status: 409, code: 'no_crate' });
  }
});

test('a new Berlin day brings new missions, also across the change to winter time', t => {
  const { app, store, sam, play } = setup(t, { start: '2026-10-24T12:00:00Z' });
  const first = app.runnerMissions('sam');
  assert.equal(first.day, '2026-10-24');
  // 23:30 CET on 25 October is still the 25th; the 26th begins at 23:00 UTC.
  assert.equal(play(100, { at: '2026-10-24T22:30:00Z' }).missions.day, '2026-10-25');
  assert.deepEqual(store.get('runnerMissions', sam).previousTypes, first.missions.map(m => m.type));
  assert.equal(play(100, { at: '2026-10-25T22:30:00Z' }).missions.day, '2026-10-25');
  assert.equal(play(100, { at: '2026-10-25T23:05:00Z' }).missions.day, '2026-10-26');
  // A day was skipped: nothing to avoid from the day before.
  assert.equal(play(100, { at: '2026-10-28T10:00:00Z' }).missions.day, '2026-10-28');
  assert.deepEqual(store.get('runnerMissions', sam).previousTypes, []);
});

test('one free reroll a day, once per key, never onto a done mission or a type of the day', t => {
  const { app, clock, sam, play, give } = setup(t);
  give(sam, [{ type: 'distance', target: 100 }, { type: 'points', target: 5000 }, { type: 'ground', target: 50 }]);
  play(150);
  assert.throws(() => app.runnerMissionReroll('sam', 'r1', { slot: 'easy' }), { status: 409, code: 'mission_done' });
  assert.throws(() => app.runnerMissionReroll('sam', 'r1', { slot: 'nope' }), { status: 400 });
  const view = app.runnerMissionReroll('sam', 'r2', { slot: 'medium' });
  const medium = view.missions[1];
  assert.equal(medium.rerolled, true);
  assert.ok(!['distance', 'points', 'ground'].includes(medium.type));
  assert.equal(view.rerollAvailable, false);
  assert.deepEqual(app.runnerMissionReroll('sam', 'r2', { slot: 'medium' }), view);
  assert.throws(() => app.runnerMissionReroll('sam', 'r3', { slot: 'hard' }), { status: 409, code: 'reroll_used' });
  // The next day it is there again.
  clock.now = new Date('2026-10-25T09:00:00Z');
  assert.equal(app.runnerMissions('sam').rerollAvailable, true);
});

test('rerolling into an already-met dailyDistance completes immediately and credits points and crate once', t => {
  const { app, store, sam, play, give } = setup(t);
  // Play enough today so todayMeters >= cold-start dailyDistance target (150 m), short of the first crate.
  play(160);
  assert.equal(store.get('runnerMissions', sam).crate ?? false, false);
  // With stats: false only basic types apply; excluding distance/runs/points leaves only dailyDistance for easy.
  give(
    sam,
    [
      { type: 'distance', target: 5000, done: false, progress: 0 },
      { type: 'runs', target: 2, min: 60, done: true, progress: 2 },
      { type: 'points', target: 100, done: true, progress: 100 },
    ],
    { stats: false, todayMeters: 400 },
  );
  const pointsBefore = store.get('runnerProgress', sam)?.missionPoints ?? 0;
  const cratesBefore = store.get('runnerProgress', sam)?.missionCrates ?? 0;
  const view = app.runnerMissionReroll('sam', 'reroll-daily-done', { slot: 'easy' });
  const easy = view.missions[0];
  assert.equal(easy.type, 'dailyDistance');
  assert.equal(easy.done, true);
  assert.equal(easy.justDone, true);
  assert.deepEqual(view.completed, ['easy']);
  assert.equal(view.allDone, true);
  assert.equal(view.crate.earned, true);
  assert.equal(store.get('runnerProgress', sam).missionPoints, pointsBefore + missionRules.slots.easy.reward);
  assert.equal(store.get('runnerProgress', sam).missionCrates, cratesBefore + 1);
  // Repeating the same idempotency key does not credit a second time.
  assert.deepEqual(app.runnerMissionReroll('sam', 'reroll-daily-done', { slot: 'easy' }), view);
  assert.equal(store.get('runnerProgress', sam).missionPoints, pointsBefore + missionRules.slots.easy.reward);
  assert.equal(store.get('runnerProgress', sam).missionCrates, cratesBefore + 1);
  // A subsequent run does not credit points or crate again either.
  const after = play(100);
  assert.equal(after.missionBonus, 0);
  assert.equal(store.get('runnerProgress', sam).missionCrates, cratesBefore + 1);
});

test('older apps only get missions the server can check without statistics', t => {
  const { app, store, sam, play } = setup(t);
  // Enough history for every type (a record of the earlier version, with its window).
  store.put('runnerMissions', sam, { personId: sam, window: windowOf(300), day: '2026-10-23', missions: [] });
  const old = play(200);
  const basic = Object.entries(missionRules.types).filter(([, d]) => d.basic).map(([type]) => type);
  assert.ok(old.missions.missions.every(m => basic.includes(m.type)), JSON.stringify(old.missions.missions.map(m => m.type)));
  assert.equal(store.get('runnerMissions', sam).stats, false);
  // The next day the new app asks first and gets all types.
  const days = [];
  for (let d = 25; d <= 31; d++) {
    play(200, { at: `2026-10-${d}T06:00:00Z`, stats: { ground: 50, ceiling: 0 } });
    days.push(...store.get('runnerMissions', sam).missions.map(m => m.type));
    assert.equal(store.get('runnerMissions', sam).stats, true);
  }
  assert.ok(days.some(type => !basic.includes(type)));
});

test('instant crashes count for nothing; an earlier window starts the bests once and is dropped', t => {
  const { store, sam, play } = setup(t);
  play(10);
  assert.deepEqual([store.get('runnerMissions', sam).best, store.get('runnerMissions', sam).runs], [{}, 0]);
  for (let i = 0; i < 5; i++) play(100 + i);
  assert.deepEqual([store.get('runnerMissions', sam).best.m, store.get('runnerMissions', sam).runs], [104, 5]);
  store.put('runnerMissions', sam, { personId: sam, window: windowOf(300), day: '2026-10-23', missions: [] });
  play(50);
  const rec = store.get('runnerMissions', sam);
  assert.equal(rec.window, undefined);
  assert.deepEqual([rec.best.m, rec.runs], [480, 31]);
});

test('the HTTP API lists and rerolls missions', async t => {
  const { app } = setup(t);
  const server = createHttpServer({ theater: app, verifyToken: async token => ({ uid: token }) });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  const base = `http://127.0.0.1:${server.address().port}/api/mobile/v1`;
  const call = async (method, path, body, key) => {
    const response = await fetch(`${base}${path}`, { method, headers: { Authorization: 'Bearer sam', 'Content-Type': 'application/json', ...(key ? { 'Idempotency-Key': key } : {}) }, ...(body === undefined ? {} : { body: JSON.stringify(body) }) });
    return { status: response.status, body: await response.json() };
  };
  const view = await call('GET', '/games/runner/missions');
  assert.equal(view.status, 200);
  assert.equal(view.body.missions.length, 3);
  assert.equal((await call('POST', '/games/runner/missions/reroll', { slot: 'hard' })).status, 400);
  const rerolled = await call('POST', '/games/runner/missions/reroll', { slot: 'hard' }, 'k1');
  assert.equal(rerolled.status, 200);
  assert.equal(rerolled.body.rerollAvailable, false);
  assert.deepEqual((await call('POST', '/games/runner/missions/reroll', { slot: 'hard' }, 'k1')).body, rerolled.body);
  assert.equal((await call('POST', '/games/runner/missions/reroll', { slot: 'easy' }, 'k2')).body.code, 'reroll_used');
});

test('deleting a person removes their missions', async t => {
  const { app, store, sam, play } = setup(t);
  play(200);
  assert.ok(store.get('runnerMissions', sam));
  await app.deleteAccount('admin', 'sam', store.account('sam').version);
  app.action('admin', { action: 'member.delete', id: sam, version: store.get('members', sam).version }, 'del-1');
  assert.equal(store.get('runnerMissions', sam), null);
});

test('rerollMission strips stageCalendar from persisted requests and re-attaches it on idempotent replay', t => {
  const calendarCatalog = loadCatalog({
    rarities,
    items,
    adventSchedule: { year: 2026, month: 12 },
    adventCalendar: [{ item: 'h1' }, { item: 'h2' }],
  });
  const make = start => {
    const store = new Store(); t.after(() => store.close());
    const clock = { now: new Date(start) };
    const app = new Theater(store, { bootstrapEmail: 'admin@example.invalid', clock: () => clock.now, runnerCatalog: calendarCatalog, random: () => 0.5 });
    app.session({ uid: 'admin', name: 'Admin', email: 'admin@example.invalid', email_verified: true });
    const sam = app.action('admin', { action: 'member.save', name: 'Sam Beispiel' }, 'm-1').id;
    app.session({ uid: 'sam', name: 'Sam Beispiel', email: 'sam@example.invalid', email_verified: true });
    app.action('admin', { action: 'account.approve', uid: 'sam', personId: sam, version: 1, role: 'member' }, 'm-2');
    return { store, app, clock };
  };

  // Active calendar day (Dec 1): live result carries stageCalendar, persisted request strips it, replay re-attaches it.
  const active = make('2026-12-01T10:00:00+01:00');
  const first = active.app.runnerMissionReroll('sam', 'compact-reroll-1', { slot: 'easy' });
  assert.equal(first.stageCalendar?.todayDay, 1);
  assert.equal(first.stageCalendar?.doors.length, 2);
  const row = active.store.db.prepare('SELECT result FROM requests WHERE uid=? AND request_id=?').get('sam', `${missionRequestPrefix}compact-reroll-1`);
  assert.ok(row);
  assert.equal(Object.hasOwn(JSON.parse(row.result), 'stageCalendar'), false);
  assert.ok(!row.result.includes('stageCalendar'));
  const replay = active.app.runnerMissionReroll('sam', 'compact-reroll-1', { slot: 'easy' });
  assert.deepEqual(replay, first);
  assert.equal(replay.stageCalendar?.todayDay, 1);
  const rowAfter = active.store.db.prepare('SELECT result FROM requests WHERE uid=? AND request_id=?').get('sam', `${missionRequestPrefix}compact-reroll-1`);
  assert.equal(Object.hasOwn(JSON.parse(rowAfter.result), 'stageCalendar'), false);

  // Before Day 1 (Nov 30 23:59 CET): omitted on both initial reroll and idempotent replay.
  const pre = make('2026-11-30T22:59:00.000Z');
  const preFirst = pre.app.runnerMissionReroll('sam', 'compact-reroll-pre', { slot: 'easy' });
  assert.equal(preFirst.stageCalendar, undefined);
  const preRow = pre.store.db.prepare('SELECT result FROM requests WHERE uid=? AND request_id=?').get('sam', `${missionRequestPrefix}compact-reroll-pre`);
  assert.equal(Object.hasOwn(JSON.parse(preRow.result), 'stageCalendar'), false);
  const preReplay = pre.app.runnerMissionReroll('sam', 'compact-reroll-pre', { slot: 'easy' });
  assert.deepEqual(preReplay, preFirst);
  assert.equal(preReplay.stageCalendar, undefined);
});
