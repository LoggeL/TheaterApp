import test from 'node:test';
import assert from 'node:assert/strict';
import { Store } from '../src/store.mjs';
import { Theater, apiFeatures } from '../src/theater.mjs';
import { createHttpServer } from '../src/http.mjs';
import { bundledCatalog, crateMilestone, loadCatalog } from '../src/runner-wardrobe.mjs';
import { missionRules, missionSlots } from '../src/runner-missions.mjs';

// Advent Calendar unlock & wardrobe rules:
// - 24 skins released in catalog.json's `adventCalendar` order, Dec 1..24 2026 (Europe/Berlin).
// - Before Day D: completely hidden (catalog, collection, 404 assets, crates, trades, Gage, outfit).
// - On Day D: visible in wardrobe with server lock hint (darkened preview if unowned, full once
//   earned); exclusively unlocked by completing all three Tagesmissionen (replacing Missionskiste).
// - Missed Days D+1..24: stays visible & locked until Dec 25 00:00 Europe/Berlin.
// - Dec 25 00:00 Europe/Berlin+: the first 23 enter general random crate & standard Gage economy
//   (Hellblau–Rot directly buyable; Gold via random crate / 50-Gage random crate / Tauschvertrag;
//   the last door is a Unique for collecting the other skins), while staying OUT of play-specific crates (`play:*`),
//   play-unique requirements, and starter gifts.

const fixtures = new URL('./fixtures/wardrobe/', import.meta.url);
const bundledOrder = [
  'character.yunus--explosion',
  'character.nele--mumie',
  'character.sophie--waisenhaus',
  'character.elena--ritterin',
  'character.marcella--dienerin',
  'character.carina--anno-mathilde',
  'character.logge--creepshow',
  'character.louis--schlafanzug',
  'character.hendrik--partygast',
  'character.maren--creepshow',
  'character.nela--gauklerin',
  'character.lina--gauklerin',
  'character.theresa--falkenstein',
  'character.jakob--partygast',
  'character.julian--partygast',
  'character.jule--partygast',
  'character.nele--ballkleid',
  'character.theresa--isets-ballkleid',
  'character.till--creepshow',
  'character.logge--partygast',
  'character.niko--butlerpraktikant',
  'character.elena--bademantel',
  'character.lena--anno',
  'character.kuschel--weihnachten',
];

function setupBundled(t, { start = '2026-11-30T22:59:59.000Z', random = () => 0.5 } = {}) {
  const store = new Store(); t.after(() => store.close());
  const clock = { at: new Date(start) };
  const app = new Theater(store, { bootstrapEmail: 'admin@example.invalid', clock: () => clock.at, random });
  app.session({ uid: 'admin', name: 'Admin', email: 'admin@example.invalid', email_verified: true });
  let n = 0;
  const member = (uid, name) => {
    const personId = app.action('admin', { action: 'member.save', name }, `m-${++n}`).id;
    app.session({ uid, name, email: `${uid}@example.invalid`, email_verified: true });
    app.action('admin', { action: 'account.approve', uid, personId, version: 1, role: 'member' }, `m-${++n}`);
    return personId;
  };
  const sam = member('sam', 'Sam Beispiel');
  const giveMissions = (personId, missions, extra = {}) => {
    app.runnerMissions('sam');
    const rec = store.get('runnerMissions', personId);
    store.put('runnerMissions', personId, {
      ...rec,
      missions: missions.map((m, i) => ({ slot: missionSlots[i], reward: missionRules.slots[missionSlots[i]].reward, unit: 'points', progress: 0, done: false, ...m })),
      ...extra,
    });
  };
  const play = (meters, { uid = 'sam', score = meters, stats } = {}) => {
    const startAt = +clock.at;
    const { roundId } = app.runnerStart(uid);
    clock.at = new Date(startAt + 600000);
    return app.runnerScore(uid, { roundId, score, meters, ...(stats ? { missionStats: stats } : {}) }).progress;
  };
  const patchProgress = (personId, change) => {
    app.runnerWardrobe('sam', { roles: true, unique: true });
    const p = store.get('runnerProgress', personId);
    store.put('runnerProgress', personId, { ...p, ...change(p) });
  };
  return { store, app, clock, sam, member, giveMissions, play, patchProgress };
}

const fileOf = link => link.match(/\/skins\/([^?]+)/)[1];

test('progressive reveal follows Europe/Berlin midnight without restart across Dec 1..25', t => {
  const { app, clock } = setupBundled(t, { start: '2026-11-30T22:59:59.999Z' }); // 23:59:59.999 CET Nov 30
  const base = bundledCatalog();
  assert.deepEqual(base.adventCalendar.entries.map(e => e.item), bundledOrder);

  // Before Dec 1 00:00 Berlin: none of the 24 appear anywhere and all their assets return 404.
  const pre = app.runnerWardrobe('sam', { roles: true, unique: true });
  for (const id of bundledOrder) {
    assert.ok(!pre.catalog.items.some(x => x.id === id), `hidden before Dec 1: ${id}`);
    const full = base.byId.get(id);
    for (const key of ['image', 'portrait', 'thumb']) {
      assert.throws(() => app.runnerSkin('sam', fileOf(full[key])), { status: 404 }, `${id} ${key}`);
    }
  }
  const preTotal = pre.collection.total;

  // Exact Dec 1 00:00:00.000 CET (= Nov 30 23:00:00.000 UTC): Day 1 reveals, Days 2..24 stay hidden!
  clock.at = new Date('2026-11-30T23:00:00.000Z');
  const day1View = app.runnerWardrobe('sam', { roles: true, unique: true });
  const day1 = day1View.catalog.items.find(x => x.id === bundledOrder[0]);
  assert.ok(day1, 'Day 1 revealed at Berlin midnight');
  assert.equal(day1.generalCrateOnly, true);
  assert.equal(day1.lockHint, 'Heute über Tagesmissionen');
  assert.match(day1.lockDetail, /Tagesmissionen/);
  assert.equal(day1View.collection.total, preTotal + 1);
  // Day 1 assets are served for darkened preview portrait; Day 2 assets stay 404.
  assert.equal(app.runnerSkin('sam', fileOf(day1.portrait)).mime, 'image/webp');
  assert.equal(app.runnerSkin('sam', fileOf(day1.thumb)).mime, 'image/webp');
  for (const id of bundledOrder.slice(1)) {
    assert.ok(!day1View.catalog.items.some(x => x.id === id), `still hidden on Dec 1: ${id}`);
    assert.throws(() => app.runnerSkin('sam', fileOf(base.byId.get(id).portrait)), { status: 404 }, id);
  }

  // Dec 2 00:00 Berlin: Day 1 becomes missed-locked, Day 2 gets today's lock hint, Days 3..24 hidden.
  clock.at = new Date('2026-12-01T23:00:00.000Z');
  const day2View = app.runnerWardrobe('sam', { roles: true, unique: true });
  const missed1 = day2View.catalog.items.find(x => x.id === bundledOrder[0]);
  const today2 = day2View.catalog.items.find(x => x.id === bundledOrder[1]);
  assert.equal(missed1.lockHint, 'Ab 25.12. in der Zufallskiste');
  assert.match(missed1.lockDetail, /25\. Dezember/);
  assert.equal(today2.lockHint, 'Heute über Tagesmissionen');
  assert.ok(!day2View.catalog.items.some(x => x.id === bundledOrder[2]));

  // Dec 24 23:59:59.999 CET (= Dec 24 22:59:59.999 UTC): 23 previews, the Unique remains a secret.
  clock.at = new Date('2026-12-24T22:59:59.999Z');
  const dec24End = app.runnerWardrobe('sam', { roles: true, unique: true });
  for (const id of bundledOrder.slice(0, 23)) {
    const it = dec24End.catalog.items.find(x => x.id === id);
    assert.ok(it, `visible on Dec 24: ${id}`);
    assert.ok(it.lockHint, `still locked before Dec 25: ${id}`);
  }
  assert.ok(!JSON.stringify(dec24End).includes(bundledOrder[23]));
  assert.equal(app.runnerMissions('sam').dailyReward.itemId, undefined);
  assert.throws(() => app.runnerSkin('sam', 'character-advent-24.webp'), { status: 404 });
  assert.equal(dec24End.collection.total, preTotal + 24);

  // Dec 25 00:00:00.000 CET (= Dec 24 23:00:00.000 UTC): the first 23 enter the draw without restart.
  clock.at = new Date('2026-12-24T23:00:00.000Z');
  const dec25 = app.runnerWardrobe('sam', { roles: true, unique: true });
  for (const id of bundledOrder.slice(0, 23)) {
    const it = dec25.catalog.items.find(x => x.id === id);
    assert.ok(it, `visible on Dec 25: ${id}`);
    assert.equal(it.lockHint, undefined, `unlocked on Dec 25: ${id}`);
    assert.equal(it.lockDetail, undefined);
    assert.equal(it.generalCrateOnly, true);
  }
});

test('completing all three daily missions on Dec 1..24 awards that day\'s skin instead of a Missionskiste', t => {
  const { app, clock, sam, giveMissions, play } = setupBundled(t, { start: '2026-12-01T10:00:00+01:00' });

  // Before completion: dailyReward hides the skin name/role.
  const before = app.runnerMissions('sam');
  assert.equal(before.day, '2026-12-01');
  assert.equal(before.crate.earned, false);
  assert.equal(before.dailyReward.kind, 'item');
  assert.equal(before.dailyReward.earned, false);
  assert.equal(before.dailyReward.itemId, 'character.yunus--explosion');
  assert.equal(before.dailyReward.name, undefined, 'do not spoil name before unlock');
  assert.equal(before.dailyReward.role, undefined);
  assert.equal(before.dailyReward.earnedSummary, undefined, 'do not leak display name before unlock');
  assert.equal(before.dailyReward.runNote, undefined, 'do not leak runNote before unlock');
  assert.ok(before.dailyReward.summary);

  giveMissions(sam, [
    { type: 'distance', target: 50 },
    { type: 'points', target: 50 },
    { type: 'dailyDistance', target: 50 },
  ]);
  const done = play(100);
  // Individual mission crate points still credit; missionCrates stays 0!
  assert.equal(done.missionBonus, 450 + 900 + 1500);
  assert.equal(done.missionCrates, 0);
  assert.equal(done.missions.allDone, true);
  assert.equal(done.missions.crate.earned, false);
  assert.equal(done.missions.dailyReward.earned, true);
  assert.equal(done.missions.dailyReward.name, 'Yunus');
  assert.match(done.missions.dailyReward.runNote, /Yunus als Dr\. Adrian von Düsterwald \(Explosion\)/);
  assert.match(done.missions.dailyReward.earnedSummary, /Yunus als Dr\. Adrian von Düsterwald \(Explosion\)/);

  // Skin is owned immediately, has no lockHint any more, and can be worn right away!
  const w = app.runnerWardrobe('sam', { roles: true, unique: true });
  assert.ok(w.owned.includes('character.yunus--explosion'));
  assert.equal(w.catalog.items.find(x => x.id === 'character.yunus--explosion').lockHint, undefined);
  assert.equal(app.runnerOutfit('sam', { kind: 'character', itemId: 'character.yunus--explosion', roles: true, unique: true }).selected.character, 'character.yunus--explosion');

  // Further runs on the same day never grant a second copy or a crate.
  const more = play(200);
  assert.equal(more.missionCrates, 0);
  assert.equal(app.runnerWardrobe('sam', { roles: true, unique: true }).owned.filter(id => id === 'character.yunus--explosion').length, 1);

  for (const [date, itemId] of [
    ['2026-12-08', 'character.louis--schlafanzug'],
    ['2026-12-17', 'character.nele--ballkleid'],
  ]) {
    const midnight = new Date(`${date}T00:00:00+01:00`);
    clock.at = new Date(midnight.getTime() - 1);
    assert.ok(!app.runnerWardrobe('sam', { roles: true }).catalog.items.some(item => item.id === itemId));
    clock.at = midnight;
    assert.equal(app.runnerMissions('sam').dailyReward.itemId, itemId);
    giveMissions(sam, [
      { type: 'distance', target: 50 },
      { type: 'points', target: 50 },
      { type: 'dailyDistance', target: 50 },
    ]);
    const reward = play(100);
    assert.equal(reward.missionCrates, 0);
    assert.equal(reward.missions.dailyReward.itemId, itemId);
    assert.ok(app.runnerWardrobe('sam', { roles: true }).owned.includes(itemId));
  }

  // Day 24 (Captain Kuschel Weihnachtsedition, rarity: unique) unlocks directly via Dec 24 missions!
  clock.at = new Date('2026-12-24T10:00:00+01:00');
  giveMissions(sam, [
    { type: 'distance', target: 50 },
    { type: 'points', target: 50 },
    { type: 'dailyDistance', target: 50 },
  ]);
  const day24 = play(100);
  assert.equal(day24.missionCrates, 0);
  assert.equal(day24.missions.dailyReward.itemId, 'character.kuschel--weihnachten');
  assert.match(day24.missions.dailyReward.runNote, /Captain Kuschel \(Weihnachtsedition\)/);
  assert.equal(day24.missions.dailyReward.rarity, 'unique');
  const wardrobe = app.runnerWardrobe('sam', { roles: true, unique: true });
  assert.ok(wardrobe.owned.includes(bundledOrder[23]));
  assert.ok(wardrobe.uniqueFigures.unseen.includes(bundledOrder[23]));
  assert.ok(wardrobe.catalog.uniques.some(x => x.id === bundledOrder[23]));
  assert.equal(app.runnerSkin('sam', 'character-advent-24.webp').mime, 'image/webp');
  assert.equal(app.runnerCalendar('sam').calendar.doors[23].rarity, 'unique');

  // Dec 25 reverts back to awarding a normal Missionskiste!
  clock.at = new Date('2026-12-25T10:00:00+01:00');
  assert.equal(app.runnerMissions('sam').dailyReward, undefined);
  giveMissions(sam, [
    { type: 'distance', target: 50 },
    { type: 'points', target: 50 },
    { type: 'dailyDistance', target: 50 },
  ]);
  const dec25 = play(100);
  assert.equal(dec25.missionCrates, 1);
  assert.equal(dec25.missions.crate.earned, true);
  assert.equal(dec25.missions.dailyReward, undefined);
});

test('an already owned Louis costume is still owned and equipped when door 8 opens', t => {
  const { app, clock, sam, patchProgress, play } = setupBundled(t, { start: '2026-12-07T22:00:00+01:00' });
  const id = 'character.louis--schlafanzug';
  patchProgress(sam, p => ({ owned: [...p.owned, id], selected: { ...p.selected, character: id } }));
  play(300);
  clock.at = new Date('2026-12-08T00:00:00+01:00');
  const wardrobe = app.runnerWardrobe('sam', { roles: true });
  assert.ok(wardrobe.owned.includes(id));
  assert.equal(wardrobe.selected.character, id);
  assert.equal(wardrobe.catalog.items.find(item => item.id === id).lockHint, undefined);
});

test('completing all three missions via reroll on an Advent day awards that day\'s skin once', t => {
  const { app, store, sam, giveMissions, play } = setupBundled(t, { start: '2026-12-02T10:00:00+01:00' });
  play(400);
  giveMissions(sam, [
    { type: 'distance', target: 5000, done: false, progress: 0 },
    { type: 'runs', target: 2, min: 60, done: true, progress: 2 },
    { type: 'points', target: 100, done: true, progress: 100 },
  ], { stats: false, todayMeters: 400 });
  const rerolled = app.runnerMissionReroll('sam', 'reroll-dec2', { slot: 'easy' });
  assert.equal(rerolled.allDone, true);
  assert.equal(rerolled.crate.earned, false);
  assert.equal(rerolled.dailyReward.earned, true);
  assert.equal(rerolled.dailyReward.itemId, 'character.nele--mumie');
  assert.equal(store.get('runnerProgress', sam).missionCrates ?? 0, 0);
  assert.ok(app.runnerWardrobe('sam', { roles: true, unique: true }).owned.includes('character.nele--mumie'));
  // Idempotent retry
  assert.deepEqual(app.runnerMissionReroll('sam', 'reroll-dec2', { slot: 'easy' }), rerolled);
  assert.equal(app.runnerWardrobe('sam', { roles: true, unique: true }).owned.filter(id => id === 'character.nele--mumie').length, 1);
});

test('already-owned Day D skin stays idempotent and rebalanceToday awards Day D skin instead of a crate', t => {
  // Case A: player already owns Day 3 skin before finishing Dec 3 missions.
  const { app, store, sam, giveMissions, play, patchProgress } = setupBundled(t, { start: '2026-12-03T10:00:00+01:00' });
  patchProgress(sam, p => ({ owned: [...(p.owned ?? []), 'character.sophie--waisenhaus'] }));
  giveMissions(sam, [
    { type: 'distance', target: 50 },
    { type: 'points', target: 50 },
    { type: 'dailyDistance', target: 50 },
  ]);
  const done = play(100);
  assert.equal(done.missionCrates, 0);
  assert.equal(done.missions.crate.earned, false);
  assert.equal(done.missions.dailyReward.earned, true);
  assert.equal(store.get('runnerProgress', sam).owned.filter(id => id === 'character.sophie--waisenhaus').length, 1);

  // Case B: legacy effortVersion < current triggers rebalanceToday on Dec 4, lowering an open goal
  // below current progress and completing all three missions -> awards Day 4 skin, not a crate!
  const { app: app2, store: store2, sam: sam2 } = setupBundled(t, { start: '2026-12-04T10:00:00+01:00' });
  app2.runnerWardrobe('sam', { roles: true, unique: true });
  store2.put('runnerMissions', sam2, {
    personId: sam2,
    day: '2026-12-04',
    stats: true,
    effortVersion: 0,
    rerolled: false,
    crate: false,
    todayMeters: 150,
    missions: [
      { slot: 'easy', type: 'distance', target: 100, reward: 450, unit: 'points', progress: 100, done: true },
      { slot: 'medium', type: 'points', target: 150, reward: 900, unit: 'points', progress: 150, done: true },
      // Cold-start hard distance cap is 200 m -> lowering 500 -> 200 completes it with progress 250!
      { slot: 'hard', type: 'distance', target: 500, reward: 1500, unit: 'points', progress: 250, done: false },
    ],
  });
  const view = app2.runnerMissions('sam');
  assert.equal(view.allDone, true);
  assert.equal(view.crate.earned, false);
  assert.equal(view.dailyReward.earned, true);
  assert.equal(view.dailyReward.itemId, 'character.elena--ritterin');
  assert.equal(store2.get('runnerProgress', sam2).missionCrates ?? 0, 0);
  assert.ok(app2.runnerWardrobe('sam', { roles: true, unique: true }).owned.includes('character.elena--ritterin'));
});

test('during Dec 1..24 Advent skins cannot be drawn from crates, traded, or bought; from Dec 25 random crate & standard Gage apply', t => {
  const dice = [];
  const { app, clock, sam, patchProgress } = setupBundled(t, { start: '2026-12-24T12:00:00+01:00', random: () => dice.length ? dice.shift() : 0.99 });

  // Own every non-Advent collectible item so ANY crate or trade would be forced to pick an Advent skin if it were in the pool!
  const dec24Cat = app.runnerCatalog;
  assert.equal(dec24Cat.byId.has('character.theo--dorfbewohner'), false);
  const nonAdventIds = dec24Cat.items.filter(x => !x.default && !x.reward && !x.unique && !bundledOrder.includes(x.id)).map(x => x.id);
  patchProgress(sam, () => ({ owned: nonAdventIds, points: crateMilestone(20), missionCrates: 2, gage: 5000 }));

  // Purchases are locked during the event. The Unique is never for sale.
  assert.throws(() => app.runnerBuy('sam', 'buy-dec24-unique', { itemId: bundledOrder[23] }), { status: 404 });
  for (const id of ['character.yunus--explosion', 'character.elena--ritterin']) {
    assert.throws(() => app.runnerBuy('sam', `buy-dec24-${id}`, { itemId: id, roles: true, unique: true }), { status: 409, code: 'locked' }, id);
  }
  // Trades offer nothing (every non-Advent item is owned, and Advent skins are excluded!).
  assert.deepEqual(app.runnerWardrobe('sam', { roles: true, unique: true }).trades, []);
  // Opening random crate, mission crate, and 50-Gage crate during Dec 1..24 NEVER draws an Advent skin (every draw is a duplicate of a non-Advent item!).
  for (const [key, body] of [
    ['c-rand', { dupes: true, roles: true, unique: true }],
    ['c-miss', { dupes: true, crate: 'mission', roles: true, unique: true }],
    ['c-gage', { dupes: true, crate: 'gage', roles: true, unique: true }],
  ]) {
    const opened = app.runnerOpenCrate('sam', key, body);
    assert.ok(!bundledOrder.includes(opened.item.id), `${key} must not draw Advent skin: ${opened.item.id}`);
    assert.ok(opened.reel.every(id => !bundledOrder.includes(id)), `${key} reel must not tease Advent skins`);
    assert.equal(opened.outcome.duplicate, true);
  }

  // Cross into Dec 25 00:00 Europe/Berlin!
  clock.at = new Date('2026-12-25T00:00:00+01:00');
  const dec25View = app.runnerWardrobe('sam', { roles: true, unique: true });
  assert.ok(dec25View.trades.length > 0, 'Advent skins now open trades');

  // 1. Direct Gage purchase works for regular buyable Advent rarities.
  const boughtPink = app.runnerBuy('sam', 'buy-dec25-pink', { itemId: 'character.yunus--explosion', roles: true, unique: true });
  assert.deepEqual(boughtPink.outcome, { type: 'buy', rarity: 'pink', cost: 400 });
  const boughtBlue = app.runnerBuy('sam', 'buy-dec25-blue', { itemId: 'character.nele--ballkleid', roles: true, unique: true });
  assert.deepEqual(boughtBlue.outcome, { type: 'buy', rarity: 'blau', cost: 200 });
  const boughtTheo = app.runnerBuy('sam', 'buy-dec25-theo', { itemId: 'character.theo--dorfbewohner', roles: true, unique: true });
  assert.deepEqual(boughtTheo.outcome, { type: 'buy', rarity: 'hellblau', cost: 100 });

  // 2. Gold Advent skins keep standard Gold economy (`not_buyable`, obtainable via random crate & Gold Tauschvertrag).
  assert.throws(() => app.runnerBuy('sam', 'buy-dec25-gold', { itemId: 'character.elena--ritterin', roles: true, unique: true }), { status: 409, code: 'not_buyable' });
  assert.throws(() => app.runnerBuy('sam', 'buy-dec25-kuschel', { itemId: 'character.kuschel--weihnachten', roles: true, unique: true }), { status: 404 });

  // 3. Random crate & 50-Gage random crate now draw missing Advent skins!
  const randOpen = app.runnerOpenCrate('sam', 'open-dec25-rand', { dupes: true, roles: true, unique: true });
  assert.ok(bundledOrder.includes(randOpen.item.id), `expected Advent skin from random crate, got ${randOpen.item.id}`);
  assert.equal(randOpen.outcome.type, 'new');
  const gageOpen = app.runnerOpenCrate('sam', 'open-dec25-gage', { dupes: true, crate: 'gage', roles: true, unique: true });
  assert.ok(bundledOrder.includes(gageOpen.item.id), `expected Advent skin from 50-Gage random crate, got ${gageOpen.item.id}`);
  assert.equal(gageOpen.outcome.type, 'new');

  // 4. Gold Tauschvertrag (from rot) can draw Gold Advent skins.
  const tradedGold = app.runnerTrade('sam', 'trade-dec25-gold', { rarity: 'rot', roles: true, unique: true });
  assert.equal(tradedGold.outcome.rarity, 'gold');
  assert.ok(bundledOrder.includes(tradedGold.item.id), `expected Gold Advent skin from trade, got ${tradedGold.item.id}`);

  // 5. Play-specific crates (`play:creepshow`, `play:anno-1146`) STILL NEVER include Advent skins!
  for (const target of ['play:creepshow', 'play:anno-1146']) {
    const pool = app.runnerCatalog.targetItems.get(target);
    assert.ok(pool.length > 0);
    assert.deepEqual(pool.filter(x => bundledOrder.includes(x.id)), [], `${target} must never include Advent skins`);
    const opened = app.runnerOpenCrate('sam', `open-dec25-${target}`, { dupes: true, target, roles: true, unique: true });
    assert.ok(!bundledOrder.includes(opened.item.id), `${target} drew Advent skin ${opened.item.id}`);
    assert.equal(opened.outcome.duplicate, true, `${target} stays complete without Advent skins`);
  }
});

test('the calendar Unique stays exclusive on day 24, catches up with the other 23, and keeps old owners', t => {
  const { app, clock, sam, patchProgress, member, store } = setupBundled(t, { start: '2026-12-24T18:00:00+01:00' });
  const id = bundledOrder[23];
  const view = uid => app.runnerWardrobe(uid, { roles: true, unique: true });
  patchProgress(sam, () => ({ owned: bundledOrder.slice(0, 23) }));
  assert.ok(!view('sam').owned.includes(id));
  assert.equal(app.runnerCalendar('sam').calendar.doors[23].status, 'today_earnable');
  clock.at = new Date('2026-12-25T00:00:00+01:00');
  assert.equal(app.runnerCalendar('sam').calendar.collectedCount, 24, 'calendar first, before wardrobe');
  assert.equal(app.runnerSkin('sam', 'character-advent-24.webp').mime, 'image/webp');
  assert.ok(view('sam').catalog.uniques.some(x => x.id === id));
  assert.equal(view('sam').uniqueFigures.plays.find(p => p.itemId === id).have, 23);
  assert.equal(view('sam').owned.filter(x => x === id).length, 1);
  assert.ok(!app.runnerCatalog.collectible.some(x => x.id === id));
  assert.equal(app.runnerCalendar('sam').calendar.collectedCount, 24);
  const kim = member('kim', 'Kim Beispiel');
  view('kim');
  store.put('runnerProgress', kim, { ...store.get('runnerProgress', kim), owned: [id], selected: { character: id } });
  assert.equal(view('kim').selected.character, id);
  assert.ok(view('kim').catalog.uniques.some(x => x.id === id));
  assert.ok(!app.runnerWardrobe('kim', { roles: true }).owned.includes(id));
  assert.ok(!view('kim').owned.includes('character.unique-captain-kuschel'));
});

test('Theo follows regular Hellblau rules outside the calendar; play Uniques and starter gifts exclude Advent skins', t => {
  const { app, clock, member } = setupBundled(t, { start: '2026-11-25T12:00:00+01:00' });
  const preUniques = app.runnerWardrobe('sam', { roles: true, unique: true }).uniqueFigures.plays.map(p => [p.play, p.total]);

  // On Dec 25, Beatrice / Captain Kuschel / Ritterpuppe required counts are unchanged!
  clock.at = new Date('2026-12-25T12:00:00+01:00');
  const postUniques = app.runnerWardrobe('sam', { roles: true, unique: true }).uniqueFigures.plays.map(p => [p.play, p.total]);
  assert.deepEqual(postUniques.filter(([name]) => name === 'Adventskalender'), [['Adventskalender', 23]]);
  assert.deepEqual(postUniques.filter(([name]) => name !== 'Adventskalender'), preUniques, 'Advent skins must not change play unique requirements');

  // Theo keeps his December 25 general availability without the old gate.
  assert.ok(app.runnerCatalog.targetItems.get('random').some(item => item.id === 'character.theo--dorfbewohner'));
  assert.ok(!app.runnerCatalog.targetItems.get('play:anno-1146').some(item => item.id === 'character.theo--dorfbewohner'));
  const kimId = member('kim', 'Kim Beispiel');
  app.runnerWardrobe('kim', { roles: true, unique: true });
  app.store.put('runnerProgress', kimId, { ...app.store.get('runnerProgress', kimId), gage: 1000 });
  assert.equal(app.runnerBuy('kim', 'kim-theo', { itemId: 'character.theo--dorfbewohner', roles: true, unique: true }).outcome.cost, 100);

  // Starter gift for a member whose personId has a low-rarity Advent skin (e.g. personId 1 = Logge, who has hellblau Advent skins) never picks an Advent skin!
  const synthetic = loadCatalog({
    roleFigures: true,
    rarities: [
      { id: 'hellblau', name: 'Hellblau', color: '#5E98D9', weight: 60, gage: 10 },
      { id: 'gold', name: 'Gold', color: '#E4AE39', weight: 10, gage: 200, buyable: false },
    ],
    adventSchedule: { year: 2026, month: 12 },
    adventCalendar: [{ item: 'character.adv-hell', title: 'Adv' }],
    items: [
      { id: 'c0', kind: 'character', name: 'Engel', rarity: 'hellblau', default: true },
      { id: 'b0', kind: 'backdrop', name: 'Wand', rarity: 'hellblau', default: true },
      { id: 'o0', kind: 'obstacles', name: 'Lager', rarity: 'hellblau', default: true },
      { id: 'f0', kind: 'fx', name: 'Ohne', rarity: 'hellblau', default: true },
      // Regular role is gold; Advent role is hellblau (lower rank) -> gift MUST pick regular gold role, NEVER the Advent role!
      { id: 'character.reg-gold', kind: 'character', name: 'Alex', role: 'Held', play: 'Spuk', year: 2026, rarity: 'gold', personId: 500, image: 'figure.webp' },
      { id: 'character.adv-hell', kind: 'character', name: 'Alex', role: 'Gast', play: 'Spuk', year: 2026, rarity: 'hellblau', personId: 500, image: 'figure.webp' },
    ],
  }, fixtures);
  const store2 = new Store(); t.after(() => store2.close());
  const app2 = new Theater(store2, { bootstrapEmail: 'admin@example.invalid', clock: () => new Date('2026-12-26T12:00:00Z'), runnerCatalog: synthetic, missionRules: null });
  app2.session({ uid: 'admin', name: 'Admin', email: 'admin@example.invalid', email_verified: true });
  store2.put('members', 500, { id: 500, name: 'Alex', active: true });
  app2.session({ uid: 'alex', name: 'Alex', email: 'alex@example.invalid', email_verified: true });
  app2.action('admin', { action: 'account.approve', uid: 'alex', personId: 500, version: 1, role: 'member' }, 'approve-alex');
  const alexW = app2.runnerWardrobe('alex', { roles: true });
  assert.equal(alexW.gift, 'character.reg-gold');
  assert.ok(!alexW.owned.includes('character.adv-hell'));
});

test('over HTTP: Advent assets and daily missions switch cleanly across Berlin midnight', async t => {
  const { app, clock } = setupBundled(t, { start: '2026-11-30T22:59:59.000Z' });
  const server = createHttpServer({ theater: app, verifyToken: async token => ({ uid: token }) });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  const baseUrl = `http://127.0.0.1:${server.address().port}/api/mobile/v1`;
  const get = path => fetch(`${baseUrl}${path}`, { headers: { Authorization: 'Bearer sam' } });

  const day1Thumb = fileOf(bundledCatalog().byId.get('character.yunus--explosion').thumb);
  assert.equal((await get(`/games/runner/skins/${day1Thumb}`)).status, 404);
  assert.equal((await (await get('/games/runner/missions')).json()).dailyReward, undefined);

  clock.at = new Date('2026-11-30T23:00:00.000Z'); // Dec 1 00:00 Berlin
  assert.equal((await get(`/games/runner/skins/${day1Thumb}`)).status, 200);
  const missions = await (await get('/games/runner/missions')).json();
  assert.equal(missions.dailyReward.kind, 'item');
  assert.equal(missions.dailyReward.itemId, 'character.yunus--explosion');
  assert.equal(missions.dailyReward.earned, false);
});

test('Day 16 is Motte im Partyoutfit; Johanna im Strohkleid is disabled and reaches no member', t => {
  const { app, clock, sam, giveMissions, play } = setupBundled(t, { start: '2026-12-15T23:30:00+01:00' });
  const base = bundledCatalog();
  assert.equal(base.adventCalendar.byDate.get('2026-12-16').item, 'character.jule--partygast');
  assert.equal(base.byId.get('character.jule--partygast').rarity, 'blau');
  assert.equal(base.byId.has('character.elena--strohkleid'), false, 'disabled: not in the catalog at all');
  assert.equal(base.adventCalendar.byItem.has('character.elena--strohkleid'), false);
  const strawFiles = ['character-advent-16.webp', 'character-advent-16-portrait.webp', 'character-advent-16-thumb.webp'];
  const shown = () => JSON.stringify(app.runnerWardrobe('sam', { roles: true, unique: true }));

  // Dec 15, 23:30 Berlin: Motte still hidden.
  assert.ok(!shown().includes('character.jule--partygast'));
  // Dec 16, 00:00 Berlin: Motte appears and is today's reward of the three missions.
  clock.at = new Date('2026-12-16T00:00:00+01:00');
  const day16 = app.runnerWardrobe('sam', { roles: true, unique: true }).catalog.items.find(x => x.id === 'character.jule--partygast');
  assert.equal(day16?.lockHint, 'Heute über Tagesmissionen');
  clock.at = new Date('2026-12-16T10:00:00+01:00');
  giveMissions(sam, [
    { type: 'distance', target: 50 },
    { type: 'points', target: 50 },
    { type: 'dailyDistance', target: 50 },
  ]);
  const done = play(100);
  assert.equal(done.missionCrates, 0);
  assert.equal(done.missions.dailyReward.itemId, 'character.jule--partygast');
  assert.match(done.missions.dailyReward.runNote, /Jule als Motte \(Partyoutfit\)/);
  assert.ok(app.runnerWardrobe('sam', { roles: true, unique: true }).owned.includes('character.jule--partygast'));

  // The Strohkleid never shows, on its former day or after the calendar, and its pictures stay 404.
  for (const at of ['2026-12-16T10:00:00+01:00', '2026-12-25T10:00:00+01:00', '2027-06-01T10:00:00+02:00']) {
    clock.at = new Date(at);
    assert.ok(!shown().includes('elena--strohkleid'), at);
    for (const file of strawFiles) assert.throws(() => app.runnerSkin('sam', file), { status: 404 }, `${at} ${file}`);
  }
  // From Dec 25 Motte joins the general random crate like the other calendar skins.
  clock.at = new Date('2026-12-25T10:00:00+01:00');
  assert.ok(app.runnerCatalog.collectible.some(x => x.id === 'character.jule--partygast'));
  // The admins' Skin-Viewer still lists the Strohkleid as a disabled entry without a calendar date.
  const strawAdmin = app.runnerAdminCatalog('admin').items.find(x => x.id === 'character.elena--strohkleid');
  assert.equal(strawAdmin?.admin.disabled, true);
  assert.equal(strawAdmin.admin.release, null);
});

const clientForbiddenKey = /advent|türchen|weihnachtsedition|2\.\s*kostüm|zweites\s+kostüm|kuschel--weihnachten/i;

function collectKeys(value, out = []) {
  if (Array.isArray(value)) {
    for (const item of value) collectKeys(item, out);
  } else if (value && typeof value === 'object') {
    for (const [k, v] of Object.entries(value)) {
      out.push(k);
      collectKeys(v, out);
    }
  }
  return out;
}

const spoilerFields = ['itemId', 'itemName', 'roleLine', 'playLine', 'displayName', 'rarity', 'portrait', 'thumb'];

test('stageCalendar obeys exact Europe/Berlin date boundaries and strict spoiler protection', t => {
  const { app, clock, sam, patchProgress } = setupBundled(t, { start: '2026-11-30T22:59:59.999Z' }); // Nov 30 23:59:59.999 Berlin
  const base = bundledCatalog();

  // Feature flag announced on server and snapshot.
  assert.ok(apiFeatures.includes('runnerCalendar'));
  assert.ok(app.snapshot('sam').capabilities.features.includes('runnerCalendar'));

  // 1. Before start (Nov 30 23:59:59.999 Berlin): omitted everywhere, zero calendar leak.
  const preWardrobe = app.runnerWardrobe('sam', { roles: true, unique: true });
  const preMissions = app.runnerMissions('sam');
  const preEndpoint = app.runnerCalendar('sam');
  assert.equal(preWardrobe.stageCalendar, undefined);
  assert.equal(preMissions.stageCalendar, undefined);
  assert.deepEqual(preEndpoint, { calendar: null, now: '2026-11-30T22:59:59.999Z' });
  assert.ok(!JSON.stringify(preEndpoint).match(clientForbiddenKey));

  // Even if a player record already contains a future skin id (e.g. Day 8 Louis), pre-start still reveals nothing.
  patchProgress(sam, p => ({ owned: [...(p.owned ?? []), 'character.louis--schlafanzug'] }));
  assert.equal(app.runnerWardrobe('sam', { roles: true, unique: true }).stageCalendar, undefined);

  // 2. Exact Day 1 (Dec 1 00:00:00.000 Berlin): active, 24 doors, Day 1 earnable, Days 2..24 future_locked with ZERO spoilers.
  clock.at = new Date('2026-11-30T23:00:00.000Z');
  const d1 = app.runnerWardrobe('sam', { roles: true, unique: true }).stageCalendar;
  assert.ok(d1);
  assert.equal(d1.active, true);
  assert.equal(d1.ended, false);
  assert.equal(d1.visibleInMenu, true);
  assert.equal(d1.year, 2026);
  assert.equal(d1.month, 12);
  assert.equal(d1.firstDate, '2026-12-01');
  assert.equal(d1.lastDate, '2026-12-24');
  assert.equal(d1.generalDate, '2026-12-25');
  assert.equal(d1.todayDate, '2026-12-01');
  assert.equal(d1.todayDay, 1);
  assert.equal(d1.totalDays, 24);
  assert.equal(d1.openedCount, 1);
  assert.equal(d1.collectedCount, 0, 'future pre-owned Day 8 must not inflate collectedCount');
  assert.equal(d1.missedCount, 0);
  assert.equal(d1.todayStatus, 'today_earnable');
  assert.deepEqual(d1.todayMissions, { done: 0, total: 3, allDone: false });
  assert.equal(d1.notice?.id, base.adventCalendar.notice.id);
  assert.equal(d1.doors.length, 24);

  // Day 1 is today_earnable and spoiler-safe (no unowned skin name/id/portrait).
  const door1 = d1.doors[0];
  assert.equal(door1.day, 1);
  assert.equal(door1.date, '2026-12-01');
  assert.equal(door1.dateLabel, '1. Dezember');
  assert.equal(door1.label, 'Türchen 1');
  assert.equal(door1.status, 'today_earnable');
  assert.equal(door1.isToday, true);
  assert.equal(door1.collected, false);
  assert.equal(door1.canOpenMissions, true);
  assert.equal(door1.canOpenFigure, false);
  assert.equal(door1.canOpenRules, true);
  for (const f of spoilerFields) assert.equal(door1[f], undefined, `today_earnable must not expose ${f}`);

  // Days 2..24 are future_locked: ZERO skin IDs, names, roles, calendar titles, descriptions, or asset filenames!
  const futureDoors = d1.doors.slice(1);
  assert.equal(futureDoors.length, 23);
  const futureJson = JSON.stringify(futureDoors);
  for (const door of futureDoors) {
    assert.equal(door.status, 'future_locked');
    assert.equal(door.isToday, false);
    assert.equal(door.collected, false);
    assert.equal(door.canOpenMissions, false);
    assert.equal(door.canOpenFigure, false);
    assert.equal(door.canOpenRules, true);
    for (const f of spoilerFields) assert.equal(door[f], undefined, `day ${door.day} future_locked must not expose ${f}`);
  }
  for (const entry of base.adventCalendar.entries.slice(1)) {
    const item = base.byId.get(entry.item);
    for (const secret of [item.id, item.name, item.role, entry.title, item.rarityReason, fileOf(item.image), fileOf(item.portrait), fileOf(item.thumb)].filter(Boolean)) {
      assert.ok(!futureJson.includes(secret), `future_locked doors leaked "${secret}"`);
    }
  }

  // Every JSON key and status value stays 100% clean of client-forbidden terms.
  for (const key of collectKeys(d1)) {
    assert.ok(!clientForbiddenKey.test(key), `JSON key "${key}" matches client_bundle_terms_test.dart forbidden regex`);
  }
  for (const status of new Set(d1.doors.map(x => x.status))) {
    assert.ok(!clientForbiddenKey.test(status), `status "${status}" matches forbidden regex`);
  }

  // 3. Midnight rollover across Dec 7 23:59:59.999 CET -> Dec 8 00:00:00.000 CET (with pre-owned Louis on Day 8!).
  clock.at = new Date('2026-12-07T22:59:59.999Z'); // Dec 7 23:59:59.999 CET
  const dec7 = app.runnerCalendar('sam').calendar;
  assert.equal(dec7.todayDay, 7);
  assert.equal(dec7.collectedCount, 0);
  assert.equal(dec7.doors[6].status, 'today_earnable');
  assert.equal(dec7.doors[7].status, 'future_locked');
  assert.equal(dec7.doors[7].itemId, undefined);

  clock.at = new Date('2026-12-07T23:00:00.000Z'); // Dec 8 00:00:00.000 CET
  const dec8 = app.runnerCalendar('sam').calendar;
  assert.equal(dec8.todayDay, 8);
  assert.equal(dec8.doors[6].status, 'missed');
  assert.equal(dec8.doors[7].status, 'today_collected');
  assert.equal(dec8.doors[7].itemId, 'character.louis--schlafanzug');
  assert.equal(dec8.doors[7].itemName, 'Louis');
  assert.ok(dec8.doors[7].portrait?.startsWith('/games/runner/skins/'));
  assert.ok(dec8.doors[7].thumb?.startsWith('/games/runner/skins/'));
  assert.equal(dec8.collectedCount, 1);
  assert.equal(dec8.todayStatus, 'today_collected');
  assert.match(dec8.copy.todayMissionsSummary, /bereits in deiner Garderobe/);

  // 4. Last day (Dec 24 23:59:59.999 CET): still active, zero future_locked doors, notice still present.
  clock.at = new Date('2026-12-24T22:59:59.999Z');
  const dec24 = app.runnerCalendar('sam').calendar;
  assert.equal(dec24.active, true);
  assert.equal(dec24.ended, false);
  assert.equal(dec24.visibleInMenu, true);
  assert.equal(dec24.todayDay, 24);
  assert.equal(dec24.openedCount, 24);
  assert.ok(dec24.doors.every(d => d.status !== 'future_locked'));
  assert.equal(dec24.doors[23].status, 'today_earnable');
  assert.ok(dec24.notice);

  // 5. After end (Dec 25 00:00:00.000 CET): ended recap, visibleInMenu true through Dec 31, missed doors link to wardrobe.
  clock.at = new Date('2026-12-24T23:00:00.000Z');
  const dec25 = app.runnerCalendar('sam').calendar;
  assert.equal(dec25.active, false);
  assert.equal(dec25.ended, true);
  assert.equal(dec25.visibleInMenu, true);
  assert.equal(dec25.todayDate, '2026-12-25');
  assert.equal(dec25.todayDay, null);
  assert.equal(dec25.todayStatus, null);
  assert.equal(dec25.todayMissions, null);
  assert.equal(dec25.notice, null);
  assert.equal(dec25.doors[0].status, 'missed');
  assert.equal(dec25.doors[0].itemId, 'character.yunus--explosion');
  assert.equal(dec25.doors[0].canOpenFigure, true);
  assert.equal(dec25.doors[0].canOpenRules, false);
  assert.match(dec25.doors[0].detailBody, /Zufallskiste oder mit Gage/);
  // Gold missed door (Day 4 Elena Ritterin) gives honest crate/trade copy, not Gage buy.
  assert.equal(dec25.doors[3].itemId, 'character.elena--ritterin');
  assert.match(dec25.doors[3].detailBody, /Tauschvertrag/);
  assert.equal(dec25.doors[23].itemId, undefined);
  assert.equal(dec25.doors[23].canOpenFigure, false);
  assert.match(dec25.doors[23].detailBody, /23 Kalender-Skins/);
  assert.doesNotMatch(dec25.doors[23].detailBody, /Gage|Kiste|Tausch/);
  assert.equal(dec25.doors[7].status, 'collected');

  // 6. Jan 1 00:00:00.000 CET: visibleInMenu flips to false.
  clock.at = new Date('2026-12-31T23:00:00.000Z');
  const jan1 = app.runnerCalendar('sam').calendar;
  assert.equal(jan1.active, false);
  assert.equal(jan1.ended, true);
  assert.equal(jan1.visibleInMenu, false);
});

test('stageCalendar reflects mixed ownership and refreshes live across mission runs, rerolls, Gage buys, and notices', t => {
  const { app, clock, sam, giveMissions, play, patchProgress } = setupBundled(t, { start: '2026-12-12T10:00:00+01:00' });
  const base = bundledCatalog();

  // Mixed ownership on Dec 12: Days 1, 4, 7 collected; Days 2, 3, 5, 6, 8..11 missed; Day 12 today_earnable; Days 13..24 future_locked.
  const collectedIds = [bundledOrder[0], bundledOrder[3], bundledOrder[6]];
  patchProgress(sam, p => ({ owned: [...(p.owned ?? []), ...collectedIds], gage: 2000 }));

  // Confirm startup rules notice via PUT /notices/seen -> GET /notices becomes empty,
  // while stageCalendar.notice stays available so players can re-open rules inside the calendar!
  assert.equal(app.notices('sam').notices.length, 1);
  assert.deepEqual(app.noticeSeen('sam', { id: base.adventCalendar.notice.id }), { notices: [] });
  assert.deepEqual(app.notices('sam'), { notices: [] });

  giveMissions(sam, [
    { type: 'distance', target: 50, done: true, progress: 50 },
    { type: 'points', target: 50, done: false, progress: 0 },
    { type: 'dailyDistance', target: 50, done: false, progress: 0 },
  ]);

  const beforeWardrobe = app.runnerWardrobe('sam', { roles: true, unique: true }).stageCalendar;
  const beforeMissions = app.runnerMissions('sam').stageCalendar;
  const beforeEndpoint = app.runnerCalendar('sam').calendar;
  assert.deepEqual(beforeMissions, beforeWardrobe);
  assert.deepEqual(beforeEndpoint, beforeWardrobe);

  assert.equal(beforeWardrobe.todayDay, 12);
  assert.equal(beforeWardrobe.openedCount, 12);
  assert.equal(beforeWardrobe.collectedCount, 3);
  assert.equal(beforeWardrobe.missedCount, 8);
  assert.deepEqual(beforeWardrobe.todayMissions, { done: 1, total: 3, allDone: false });
  assert.match(beforeWardrobe.copy.entrySubtitle, /1 von 3 Tagesmissionen/);
  assert.equal(beforeWardrobe.notice?.id, base.adventCalendar.notice.id);
  assert.deepEqual(beforeWardrobe.notice?.points, [...base.adventCalendar.notice.points]);

  // Verify each of the 4 states before completing Day 12:
  // Past collected (Day 4: Elena als Johanna als Ritterin, Gold)
  const day4 = beforeWardrobe.doors[3];
  assert.equal(day4.status, 'collected');
  assert.equal(day4.collected, true);
  assert.equal(day4.canOpenFigure, true);
  assert.equal(day4.canOpenMissions, false);
  assert.equal(day4.itemId, 'character.elena--ritterin');
  assert.equal(day4.itemName, 'Elena');
  assert.equal(day4.roleLine, 'Johanna als Ritterin');
  assert.equal(day4.playLine, 'Anno 1146 · 2025');
  assert.equal(day4.displayName, 'Elena als Johanna als Ritterin');
  assert.equal(day4.rarity, 'gold');
  assert.ok(day4.portrait?.startsWith('/games/runner/skins/'));
  assert.ok(day4.thumb?.startsWith('/games/runner/skins/'));

  // Past missed during active calendar (Day 2): zero unowned item leak, canOpenRules true, canOpenFigure false.
  const day2 = beforeWardrobe.doors[1];
  assert.equal(day2.status, 'missed');
  assert.equal(day2.collected, false);
  assert.equal(day2.canOpenRules, true);
  assert.equal(day2.canOpenFigure, false);
  assert.equal(day2.canOpenMissions, false);
  for (const f of spoilerFields) assert.equal(day2[f], undefined, `active missed door must not expose ${f}`);

  // Today earnable (Day 12): canOpenMissions true, zero item leak.
  assert.equal(beforeWardrobe.doors[11].status, 'today_earnable');
  assert.equal(beforeWardrobe.doors[11].canOpenMissions, true);
  for (const f of spoilerFields) assert.equal(beforeWardrobe.doors[11][f], undefined);

  // Complete remaining daily missions via run -> progress.missions.stageCalendar updates immediately!
  const runProgress = play(100);
  const afterRun = runProgress.missions.stageCalendar;
  assert.equal(afterRun.collectedCount, 4);
  assert.equal(afterRun.todayStatus, 'today_collected');
  assert.deepEqual(afterRun.todayMissions, { done: 3, total: 3, allDone: true });
  assert.equal(afterRun.doors[11].status, 'today_collected');
  assert.equal(afterRun.doors[11].collected, true);
  assert.equal(afterRun.doors[11].canOpenMissions, false);
  assert.equal(afterRun.doors[11].canOpenFigure, true);
  assert.equal(afterRun.doors[11].itemId, bundledOrder[11]);
  assert.equal(afterRun.doors[11].itemName, 'Lina R.');
  assert.ok(afterRun.doors[11].portrait?.startsWith('/games/runner/skins/'));
  assert.equal(app.runnerWardrobe('sam', { roles: true, unique: true }).stageCalendar.doors[11].status, 'today_collected');
  assert.equal(app.runnerCalendar('sam').calendar.doors[11].status, 'today_collected');

  // Next day (Dec 13): completing via reroll also updates reroll.stageCalendar immediately!
  clock.at = new Date('2026-12-13T10:00:00+01:00');
  play(400);
  giveMissions(sam, [
    { type: 'distance', target: 5000, done: false, progress: 0 },
    { type: 'runs', target: 2, min: 60, done: true, progress: 2 },
    { type: 'points', target: 100, done: true, progress: 100 },
  ], { stats: false, todayMeters: 400 });
  const rerolled = app.runnerMissionReroll('sam', 'cal-reroll-dec13', { slot: 'easy' });
  assert.equal(rerolled.stageCalendar.doors[12].status, 'today_collected');
  assert.equal(rerolled.stageCalendar.doors[12].itemId, bundledOrder[12]);
  assert.equal(rerolled.stageCalendar.collectedCount, 5);

  // On Dec 25: buying a missed skin (Day 2 Nele Mumie) with Gage updates buy.wardrobe.stageCalendar immediately,
  // and idempotent replay returns live stageCalendar without storing stale calendar blobs.
  clock.at = new Date('2026-12-25T10:00:00+01:00');
  const bought = app.runnerBuy('sam', 'cal-buy-day2', { itemId: bundledOrder[1], roles: true, unique: true });
  assert.equal(bought.wardrobe.stageCalendar.ended, true);
  assert.equal(bought.wardrobe.stageCalendar.doors[1].status, 'collected');
  assert.equal(bought.wardrobe.stageCalendar.doors[1].itemId, bundledOrder[1]);
  assert.equal(bought.wardrobe.stageCalendar.collectedCount, 6);
  const replayed = app.runnerBuy('sam', 'cal-buy-day2', { itemId: bundledOrder[1], roles: true, unique: true });
  assert.equal(replayed.wardrobe.stageCalendar.doors[1].status, 'collected');
  assert.equal(replayed.wardrobe.stageCalendar.collectedCount, 6);
});

test('over HTTP: GET /games/runner/calendar enforces auth, stays null before Day 1, and rolls over at Berlin midnight', async t => {
  const { app, clock } = setupBundled(t, { start: '2026-11-30T22:59:59.000Z' });
  app.session({ uid: 'pending-user', name: 'Pending', email: 'pending@example.invalid', email_verified: true });
  const server = createHttpServer({ theater: app, verifyToken: async token => ({ uid: token }) });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise(resolve => server.close(resolve)));
  const baseUrl = `http://127.0.0.1:${server.address().port}/api/mobile/v1`;
  const get = (path, token = 'sam') => fetch(`${baseUrl}${path}`, token ? { headers: { Authorization: `Bearer ${token}` } } : {});

  assert.equal((await get('/games/runner/calendar', null)).status, 401);
  assert.equal((await get('/games/runner/calendar', 'pending-user')).status, 403);

  const preRes = await get('/games/runner/calendar');
  assert.equal(preRes.status, 200);
  const preBody = await preRes.json();
  assert.equal(preBody.calendar, null);
  assert.equal(preBody.now, '2026-11-30T22:59:59.000Z');
  assert.equal((await (await get('/games/runner/wardrobe?roles=1&unique=1')).json()).stageCalendar, undefined);

  clock.at = new Date('2026-11-30T23:00:00.000Z'); // Dec 1 00:00 Berlin
  const day1Body = await (await get('/games/runner/calendar')).json();
  assert.equal(day1Body.calendar.todayDay, 1);
  assert.equal(day1Body.calendar.doors.length, 24);
  assert.equal(day1Body.calendar.doors[0].status, 'today_earnable');
  assert.equal(day1Body.calendar.doors[1].status, 'future_locked');
  assert.equal(day1Body.calendar.doors[1].itemId, undefined);
  assert.equal((await (await get('/games/runner/wardrobe?roles=1&unique=1')).json()).stageCalendar.todayDay, 1);
  assert.equal((await (await get('/games/runner/missions')).json()).stageCalendar.todayDay, 1);
});

test('synthetic catalogs without adventSchedule omit stageCalendar and custom-length calendars without notice work dynamically', t => {
  const plainCatalog = loadCatalog({
    roleFigures: true,
    rarities: [{ id: 'hellblau', name: 'Hellblau', color: '#5E98D9', weight: 100, gage: 10 }],
    items: [
      { id: 'c0', kind: 'character', name: 'Engel', rarity: 'hellblau', default: true },
      { id: 'b0', kind: 'backdrop', name: 'Wand', rarity: 'hellblau', default: true },
      { id: 'o0', kind: 'obstacles', name: 'Lager', rarity: 'hellblau', default: true },
      { id: 'f0', kind: 'fx', name: 'Ohne', rarity: 'hellblau', default: true },
    ],
  }, fixtures);
  const store1 = new Store(); t.after(() => store1.close());
  const app1 = new Theater(store1, { bootstrapEmail: 'admin@example.invalid', clock: () => new Date('2026-12-12T10:00:00+01:00'), runnerCatalog: plainCatalog });
  app1.session({ uid: 'admin', name: 'Admin', email: 'admin@example.invalid', email_verified: true });
  assert.equal(app1.runnerWardrobe('admin', { roles: true }).stageCalendar, undefined);
  assert.equal(app1.runnerMissions('admin').stageCalendar, undefined);
  assert.equal(app1.runnerCalendar('admin').calendar, null);

  // Custom 3-day calendar without adventNotice.
  const shortCatalog = loadCatalog({
    roleFigures: true,
    rarities: [{ id: 'hellblau', name: 'Hellblau', color: '#5E98D9', weight: 100, gage: 10 }],
    adventSchedule: { year: 2026, month: 12 },
    adventCalendar: [{ item: 'character.d1' }, { item: 'character.d2' }, { item: 'character.d3' }],
    items: [
      { id: 'c0', kind: 'character', name: 'Engel', rarity: 'hellblau', default: true },
      { id: 'b0', kind: 'backdrop', name: 'Wand', rarity: 'hellblau', default: true },
      { id: 'o0', kind: 'obstacles', name: 'Lager', rarity: 'hellblau', default: true },
      { id: 'f0', kind: 'fx', name: 'Ohne', rarity: 'hellblau', default: true },
      { id: 'character.d1', kind: 'character', name: 'D1', role: 'R1', play: 'P', year: 2026, rarity: 'hellblau', image: 'figure.webp' },
      { id: 'character.d2', kind: 'character', name: 'D2', role: 'R2', play: 'P', year: 2026, rarity: 'hellblau', image: 'figure.webp' },
      { id: 'character.d3', kind: 'character', name: 'D3', role: 'R3', play: 'P', year: 2026, rarity: 'hellblau', image: 'figure.webp' },
    ],
  }, fixtures);
  const store2 = new Store(); t.after(() => store2.close());
  const app2 = new Theater(store2, { bootstrapEmail: 'admin@example.invalid', clock: () => new Date('2026-12-02T10:00:00+01:00'), runnerCatalog: shortCatalog });
  app2.session({ uid: 'admin', name: 'Admin', email: 'admin@example.invalid', email_verified: true });
  const cal = app2.runnerCalendar('admin').calendar;
  assert.equal(cal.totalDays, 3);
  assert.equal(cal.generalDate, '2026-12-04');
  assert.equal(cal.notice, null);
  assert.deepEqual(cal.doors.map(d => d.status), ['missed', 'today_earnable', 'future_locked']);
  assert.ok(cal.doors.every(d => d.canOpenRules === false));
});

test('stageCalendar copy stays honest for pre-owned Day 8, regular 3/3 mission completion, and post-calendar Gage purchases', t => {
  const { app, clock, sam, giveMissions, play, patchProgress } = setupBundled(t, { start: '2026-12-07T23:59:00+01:00' });
  const day8Id = 'character.louis--schlafanzug';
  patchProgress(sam, p => ({ owned: [...(p.owned ?? []), day8Id], gage: 2000 }));

  // 1. Pre-owned Day 8 directly at Europe/Berlin midnight with 0/3 missions done.
  clock.at = new Date('2026-12-08T00:00:00+01:00');
  const dec8Cal = app.runnerCalendar('sam').calendar;
  const dec8Wardrobe = app.runnerWardrobe('sam', { roles: true, unique: true }).stageCalendar;
  const dec8Missions = app.runnerMissions('sam').stageCalendar;
  assert.deepEqual(dec8Wardrobe, dec8Cal);
  assert.deepEqual(dec8Missions, dec8Cal);

  assert.equal(dec8Cal.todayDay, 8);
  assert.equal(dec8Cal.todayStatus, 'today_collected');
  assert.deepEqual(dec8Cal.todayMissions, { done: 0, total: 3, allDone: false });
  assert.equal(dec8Cal.doors[7].status, 'today_collected');
  assert.equal(dec8Cal.doors[7].collected, true);
  assert.equal(dec8Cal.doors[7].statusLabel, 'Bereits im Besitz');
  assert.equal(dec8Cal.doors[7].hint, 'Bereits in deiner Garderobe');
  assert.equal(dec8Cal.doors[7].detailTitle, 'Türchen 8 · Bereits im Besitz');
  assert.equal(dec8Cal.doors[7].detailBody, 'Du hast den Skin des heutigen Türchens bereits in deiner Garderobe.');
  assert.equal(dec8Cal.copy.statusTodayCollected, 'Bereits im Besitz');
  assert.equal(dec8Cal.copy.todayCollectedHint, 'Du hast den heutigen Skin bereits in deiner Garderobe.');
  assert.equal(dec8Cal.copy.entrySubtitle, 'Türchen 8 bereits im Besitz · 1 von 24 gesammelt');
  assert.equal(dec8Cal.copy.todayMissionsSummary, 'Heutiger Skin bereits in deiner Garderobe · 0 von 3 Tagesmissionen');
  assert.doesNotMatch(dec8Cal.copy.todayCollectedHint, /Tagesmissionen geschafft|geschafft/i);
  assert.doesNotMatch(dec8Cal.copy.entrySubtitle, /heute geschafft/i);
  assert.doesNotMatch(dec8Cal.doors[7].detailBody, /Tagesmissionen geschafft/i);

  // 2. Pre-owned Day 8 with partial mission progress (1/3 done): still Vorbesitz copy with exact mission count.
  giveMissions(sam, [
    { type: 'distance', target: 50, done: true, progress: 50 },
    { type: 'points', target: 500, done: false, progress: 0 },
    { type: 'dailyDistance', target: 500, done: false, progress: 0 },
  ]);
  const dec8Partial = app.runnerCalendar('sam').calendar;
  assert.equal(dec8Partial.todayStatus, 'today_collected');
  assert.deepEqual(dec8Partial.todayMissions, { done: 1, total: 3, allDone: false });
  assert.equal(dec8Partial.doors[7].statusLabel, 'Bereits im Besitz');
  assert.equal(dec8Partial.copy.statusTodayCollected, 'Bereits im Besitz');
  assert.equal(dec8Partial.copy.todayCollectedHint, 'Du hast den heutigen Skin bereits in deiner Garderobe.');
  assert.equal(dec8Partial.copy.entrySubtitle, 'Türchen 8 bereits im Besitz · 1 von 24 gesammelt');
  assert.equal(dec8Partial.copy.todayMissionsSummary, 'Heutiger Skin bereits in deiner Garderobe · 1 von 3 Tagesmissionen');

  // 3. Next day (Dec 9): yesterday's pre-owned Day 8 door does not claim calendar unlock;
  //    completing 3/3 missions on Day 9 gives full mission-success copy.
  clock.at = new Date('2026-12-09T10:00:00+01:00');
  const dec9Before = app.runnerCalendar('sam').calendar;
  assert.equal(dec9Before.doors[7].status, 'collected');
  assert.equal(dec9Before.doors[7].statusLabel, 'Gesammelt');
  assert.equal(dec9Before.doors[7].hint, 'In deiner Garderobe');
  assert.equal(dec9Before.doors[7].detailTitle, 'Türchen 8 · 8. Dezember');
  assert.equal(dec9Before.doors[7].detailBody, 'Dieser Skin ist in deiner Garderobe und wartet auf seinen Auftritt.');
  assert.doesNotMatch(dec9Before.doors[7].detailBody, /im Adventskalender freigeschaltet|Tagesmissionen/i);
  // Active missed door (incl. Gold Day 4) gives spoiler-free crate/trade/Gage copy without promising direct Gage buy alone.
  assert.match(dec9Before.doors[3].detailBody, /Zufallskiste, Tauschverträge oder mit Gage/);
  assert.match(dec9Before.copy.missedDetail, /Zufallskiste, Tauschverträge oder mit Gage/);

  giveMissions(sam, [
    { type: 'distance', target: 50 },
    { type: 'points', target: 50 },
    { type: 'dailyDistance', target: 50 },
  ]);
  const dec9Earned = play(100).missions.stageCalendar;
  assert.equal(dec9Earned.todayDay, 9);
  assert.equal(dec9Earned.todayStatus, 'today_collected');
  assert.deepEqual(dec9Earned.todayMissions, { done: 3, total: 3, allDone: true });
  assert.equal(dec9Earned.doors[8].status, 'today_collected');
  assert.equal(dec9Earned.doors[8].statusLabel, 'Heute geschafft');
  assert.equal(dec9Earned.doors[8].hint, 'Heute freigeschaltet');
  assert.equal(dec9Earned.doors[8].detailTitle, 'Türchen 9 · Heute geschafft');
  assert.equal(dec9Earned.doors[8].detailBody, 'Stark! Du hast heute alle drei Tagesmissionen geschafft – der Skin ist in deiner Garderobe.');
  assert.equal(dec9Earned.copy.statusTodayCollected, 'Heute geschafft');
  assert.equal(dec9Earned.copy.todayCollectedHint, 'Alle drei Tagesmissionen geschafft – das heutige Türchen gehört dir!');
  assert.equal(dec9Earned.copy.entrySubtitle, 'Türchen 9 heute geschafft · 2 von 24 gesammelt');
  assert.equal(dec9Earned.copy.todayMissionsSummary, 'Alle 3 Tagesmissionen geschafft');

  // 4. Later ownership (Dec 25): buying missed Day 1 with Gage marks it collected without claiming calendar/mission unlock.
  clock.at = new Date('2026-12-25T10:00:00+01:00');
  const bought = app.runnerBuy('sam', 'honest-copy-buy-day1', { itemId: bundledOrder[0], roles: true, unique: true });
  const dec25 = bought.wardrobe.stageCalendar;
  assert.equal(dec25.ended, true);
  assert.equal(dec25.collectedCount, 3);
  assert.equal(dec25.doors[0].status, 'collected');
  assert.equal(dec25.doors[0].collected, true);
  assert.equal(dec25.doors[0].statusLabel, 'Gesammelt');
  assert.equal(dec25.doors[0].hint, 'In deiner Garderobe');
  assert.equal(dec25.doors[0].detailTitle, 'Türchen 1 · 1. Dezember');
  assert.equal(dec25.doors[0].detailBody, 'Dieser Skin ist in deiner Garderobe und wartet auf seinen Auftritt.');
  assert.doesNotMatch(dec25.doors[0].detailBody, /Adventskalender freigeschaltet|Tagesmissionen/i);
  assert.equal(dec25.copy.entrySubtitle, 'Beendet · 3 von 24 Türchen gesammelt');
  assert.equal(dec25.copy.progressSummary, '3 von 24 Türchen gesammelt');
  assert.match(dec25.copy.endedBanner, /Fehlende Skins/);

  // 5. Complete collection after calendar end (24/24 owned): ended banner/subtitle do not talk about missing skins.
  patchProgress(sam, p => ({ owned: [...new Set([...(p.owned ?? []), ...bundledOrder])] }));
  const dec25Complete = app.runnerCalendar('sam').calendar;
  assert.equal(dec25Complete.collectedCount, 24);
  assert.equal(dec25Complete.missedCount, 0);
  assert.equal(dec25Complete.subtitle, 'Der Adventskalender 2026 ist beendet – alle 24 Skins sind in deiner Garderobe.');
  assert.equal(dec25Complete.copy.endedBanner, 'Der Adventskalender 2026 ist beendet – alle 24 Skins sind in deiner Garderobe.');
  assert.doesNotMatch(dec25Complete.copy.endedBanner, /Fehlende Skins/i);

  // 6. Pre-owned today door with missions disabled (`missionRules: null`) also avoids mission-completion claims.
  const noMissionsStore = new Store(); t.after(() => noMissionsStore.close());
  const noMissionsApp = new Theater(noMissionsStore, {
    bootstrapEmail: 'admin@example.invalid',
    clock: () => new Date('2026-12-08T00:00:00+01:00'),
    missionRules: null,
  });
  noMissionsApp.session({ uid: 'admin', name: 'Admin', email: 'admin@example.invalid', email_verified: true });
  noMissionsApp.runnerWardrobe('admin', { roles: true });
  const adminPerson = noMissionsApp.account('admin').personId;
  const adminProg = noMissionsStore.get('runnerProgress', adminPerson);
  noMissionsStore.put('runnerProgress', adminPerson, { ...adminProg, owned: [...(adminProg.owned ?? []), day8Id] });
  const noMissionsCal = noMissionsApp.runnerCalendar('admin').calendar;
  assert.equal(noMissionsCal.todayStatus, 'today_collected');
  assert.equal(noMissionsCal.todayMissions, null);
  assert.equal(noMissionsCal.doors[7].statusLabel, 'Bereits im Besitz');
  assert.equal(noMissionsCal.copy.statusTodayCollected, 'Bereits im Besitz');
  assert.equal(noMissionsCal.copy.todayCollectedHint, 'Du hast den heutigen Skin bereits in deiner Garderobe.');
  assert.equal(noMissionsCal.copy.todayMissionsSummary, '');
});
