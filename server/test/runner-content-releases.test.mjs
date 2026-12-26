import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { Store } from '../src/store.mjs';
import { Theater } from '../src/theater.mjs';
import { bundledCatalog, loadCatalog } from '../src/runner-wardrobe.mjs';
import { bundledContentReleases, parseContentReleases } from '../src/runner-content-releases.mjs';

const startsAt = '2026-11-08T17:00:00.000Z';
const fixtures = new URL('./fixtures/wardrobe/', import.meta.url);
const data = {
  roleFigures: true,
  rarities: [{ id: 'blue', name: 'Blau', color: '#0088FF', weight: 1, gage: 10 }],
  ensemble: { every: 2, milestones: [{ km: 1, item: 'future.map', note: 'Secret play' }] },
  items: [
    ...['character', 'backdrop', 'obstacles', 'fx'].map(kind => ({ id: `${kind}.default`, kind, name: 'Default', rarity: 'blue', default: true })),
    { id: 'present', kind: 'character', name: 'Present', role: 'Present', play: 'Present', year: 2025, rarity: 'blue', personId: 901 },
    { id: 'future.a', kind: 'character', name: 'Future A', role: 'A', play: 'Future', year: 2026, rarity: 'blue', personId: 902, variantOf: 'present', image: 'figure.webp' },
    { id: 'future.b', kind: 'character', name: 'Future B', role: 'B', play: 'Future', year: 2026, rarity: 'blue', personId: 903, image: 'figure.webp' },
    { id: 'future.map', kind: 'backdrop', name: 'Secret play', reward: true, image: 'figure.webp' },
    { id: 'free.map', kind: 'backdrop', name: 'Free stage', rarity: 'blue' },
  ],
};
const releases = [{ id: 'new-pack', name: 'Future', startsAt, itemIds: ['future.a', 'future.b'], gatedItemIds: ['future.map'], freeItemIds: ['free.map'], goalMeters: 1000, crateCount: 3 }];
function setup(t) {
  const store = new Store(); t.after(() => store.close());
  const clock = { at: new Date(Date.parse(startsAt) - 1) };
  const options = { bootstrapEmail: 'admin@example.invalid', runnerCatalog: loadCatalog(data, fixtures), runnerReleases: releases, clock: () => clock.at, random: () => 0.9, missionRules: null };
  const app = new Theater(store, options);
  app.session({ uid: 'admin', name: 'Admin', email: 'admin@example.invalid', email_verified: true });
  let actionId = 0;
  const member = uid => {
    const personId = app.action('admin', { action: 'member.save', name: uid }, `member-${++actionId}`).id;
    app.session({ uid, name: uid, email: `${uid}@example.invalid`, email_verified: true });
    app.action('admin', { action: 'account.approve', uid, personId, version: 1, role: 'member' }, `approve-${++actionId}`);
    return personId;
  };
  const sam = member('sam'), kim = member('kim'), lee = member('lee');
  const play = (uid, meters) => { const { roundId } = app.runnerStart(uid); clock.at = new Date(+clock.at + 600000); const body = { roundId, score: meters, meters }; return { body, result: app.runnerScore(uid, body) }; };
  return { app, store, clock, options, sam, kim, lee, play };
}

test('catalog changes at the server-time boundary without restart across all access paths', t => {
  const { app, store, clock, sam } = setup(t);
  app.runnerWardrobe('sam');
  store.put('runnerProgress', sam, { ...store.get('runnerProgress', sam), owned: ['future.a'], selected: { character: 'future.a' }, gage: 1000 });
  store.put('runnerEnsemble', 'total', { meters: 1000, reached: { 1: startsAt } });
  const before = app.runnerWardrobe('sam', { roles: true });
  assert.deepEqual(before.packGoals, []);
  assert.equal(before.selected.character, 'character.default');
  assert.ok(!before.owned.includes('future.a'));
  assert.ok(!before.owned.includes('free.map'));
  assert.ok(!JSON.stringify(before).includes('Secret play'));
  assert.ok(!JSON.stringify(before).includes('future.a'));
  assert.ok(!app.runnerCatalog.crateTargets.some(x => x.play === 'Future'));
  assert.equal(app.runnerCatalog.rolesOf.size, 0);
  assert.throws(() => app.runnerSkin('sam', 'figure.webp'), { status: 404 });
  assert.throws(() => app.runnerBuy('sam', 'buy-before', { itemId: 'future.b' }), { status: 404 });
  assert.throws(() => app.runnerOutfit('sam', { kind: 'character', itemId: 'future.a', roles: true }), { status: 404 });
  assert.throws(() => app.runnerOpenCrate('sam', 'target-before', { target: 'play:future', dupes: true, roles: true }), { code: 'unknown_target' });
  const hidden = before.ensemble.milestones[0];
  assert.deepEqual(hidden, { km: 1, name: '???', hidden: true, reward: null, reached: true });
  clock.at = new Date(startsAt);
  const after = app.runnerWardrobe('sam', { roles: true });
  assert.equal(after.packGoals.length, 1);
  assert.equal(after.packGoals[0].meters, 0);
  assert.ok(after.owned.includes('future.a'));
  assert.ok(after.owned.includes('free.map'));
  assert.equal(after.selected.character, 'future.a');
  assert.ok(after.catalog.rewards.some(x => x.id === 'future.map'));
  assert.ok(app.runnerSkin('sam', 'figure.webp').bytes.length > 0);
  assert.ok(app.runnerCatalog.crateTargets.some(x => x.play === 'Future'));
  assert.ok(app.runnerCatalog.rolesOf.has('present'));
});

test('approved runs award three scoped crates once to contributors, across retry and restart', t => {
  const { app, store, clock, options, sam, kim, play } = setup(t);
  clock.at = new Date(startsAt);
  play('sam', 400);
  const { body, result } = play('kim', 600);
  assert.equal(result.progress.packCrates, 3);
  assert.equal(app.runnerScore('kim', body).progress.packGoals[0].meters, 1000);
  assert.equal(app.runnerWardrobe('sam').packGoals[0].crates, 3);
  assert.equal(app.runnerWardrobe('lee').packGoals[0].crates, 0);
  assert.equal(store.get('runnerPackGoals', 'new-pack').meters, 1000);
  assert.throws(() => app.runnerOpenCrate('sam', 'old', { crate: 'pack', packId: 'new-pack', dupes: true }), { status: 400 });
  assert.throws(() => app.runnerOpenCrate('sam', 'redirect', { crate: 'pack', packId: 'new-pack', target: 'random', dupes: true, roles: true }), { code: 'unknown_target' });
  const open = (owner, id) => app.runnerOpenCrate(owner, id, { crate: 'pack', packId: 'new-pack', dupes: true, roles: true });
  const first = open('sam', 'pack-one');
  assert.ok(['future.a', 'future.b'].includes(first.item.id));
  assert.ok(first.reel.every(id => ['future.a', 'future.b'].includes(id)));
  assert.equal(first.outcome.crate, 'pack');
  assert.equal(first.wardrobe.packGoals[0].crates, 2);
  assert.deepEqual(open('sam', 'pack-one'), first);
  const restarted = new Theater(store, options);
  assert.deepEqual(restarted.runnerOpenCrate('sam', 'pack-one', { crate: 'pack', packId: 'new-pack', dupes: true, roles: true }), first);
  open('sam', 'pack-two'); open('sam', 'pack-three');
  assert.throws(() => open('sam', 'pack-four'), { code: 'no_crate' });
  assert.equal(app.runnerWardrobe('kim').packGoals[0].crates, 3);
  assert.equal(store.get('runnerPackContributions', `new-pack:${sam}`).opened, 3);
  assert.equal(store.get('runnerPackContributions', `new-pack:${kim}`).meters, 600);
});

test('a run begun before launch does not count towards the new goal', t => {
  const { app, play } = setup(t);
  const { result } = play('sam', 1000);
  assert.equal(result.progress.packGoals[0].meters, 0);
  assert.equal(result.progress.packCrates, 0);
  assert.equal(app.runnerWardrobe('sam').packGoals[0].contributionMeters, 0);
});

test('a delayed reward celebrates once after release even if a later distance was acknowledged', t => {
  const { app, store, clock, options, sam } = setup(t);
  store.put('runnerEnsemble', 'total', { meters: 3000, reached: { 1: startsAt, 3: startsAt } });
  const before = app.runnerWardrobe('sam');
  assert.deepEqual(before.ensemble.unseen, [3], 'the pending reward is never celebrated as ???');
  const acknowledged = app.runnerEnsembleSeen('sam', { km: 3 });
  assert.deepEqual(acknowledged.ensemble.unseen, []);
  assert.equal(store.get('runnerProgress', sam).ensembleSeen, 3);
  assert.deepEqual(store.get('runnerProgress', sam).ensembleReleaseSeen ?? [], []);
  const crates = acknowledged.ensemble.crates;
  clock.at = new Date(startsAt);
  const revealed = app.runnerWardrobe('sam');
  assert.deepEqual(revealed.ensemble.unseen, [1]);
  assert.equal(revealed.ensemble.milestones[0].name, 'Secret play');
  assert.equal(revealed.ensemble.crates, crates, 'the release does not grant another base crate');
  assert.ok(revealed.owned.includes('future.map'));
  const seen = app.runnerEnsembleSeen('sam', { km: 1 });
  assert.deepEqual(seen.ensemble.unseen, []);
  assert.equal(store.get('runnerProgress', sam).ensembleSeen, 3);
  assert.deepEqual(store.get('runnerProgress', sam).ensembleReleaseSeen, ['future.map']);
  const restarted = new Theater(store, options);
  assert.deepEqual(restarted.runnerWardrobe('sam').ensemble.unseen, []);
});

test('a round started before artwork readiness cannot be credited when artwork arrives mid-run', t => {
  const { app, clock } = setup(t);
  clock.at = new Date(startsAt);
  app.runnerCatalog = loadCatalog({ ...data, items: data.items.map(x => x.id === 'future.b' ? { ...x, disabled: true } : x) }, fixtures);
  const { roundId } = app.runnerStart('sam');
  clock.at = new Date(+clock.at + 600000);
  app.runnerCatalog = loadCatalog(data, fixtures);
  const reply = app.runnerScore('sam', { roundId, score: 1000, meters: 1000 });
  assert.equal(reply.progress.packGoals[0].meters, 0);
  const next = app.runnerStart('sam');
  clock.at = new Date(+clock.at + 600000);
  const counted = app.runnerScore('sam', { roundId: next.roundId, score: 1000, meters: 1000 });
  assert.equal(counted.progress.packGoals[0].meters, 1000);
  assert.equal(counted.progress.packCrates, 3);
});

test('older wardrobe clients remain compatible with the scheduled projection', t => {
  const { app, clock } = setup(t);
  const before = app.runnerWardrobe('sam');
  assert.ok(!JSON.stringify(before).includes('future.a'));
  clock.at = new Date(startsAt);
  const after = app.runnerWardrobe('sam');
  assert.equal(after.catalog.items.find(x => x.id === 'present').variants[0].id, 'future.a');
  assert.equal(after.packGoals[0].releaseId, 'new-pack');
});

test('a partially prepared set stays hidden after its date until every sprite is present', t => {
  const { app, clock } = setup(t);
  clock.at = new Date(startsAt);
  app.runnerCatalog = loadCatalog({ ...data, items: data.items.map(x => x.id === 'future.b' ? { ...x, image: 'missing.webp' } : x) }, fixtures);
  const waiting = app.runnerWardrobe('sam', { roles: true });
  assert.deepEqual(waiting.packGoals, []);
  assert.ok(!waiting.catalog.items.some(x => x.id.startsWith('future.')));
  assert.ok(!waiting.crateTargets.some(x => x.play === 'Future'));
  // A later deployment supplies the full set, without changing the promised launch date.
  app.runnerCatalog = loadCatalog(data, fixtures);
  const ready = app.runnerWardrobe('sam', { roles: true });
  assert.equal(ready.packGoals.length, 1);
  assert.equal(ready.packGoals[0].meters, 0);
  assert.ok(ready.catalog.items.some(x => x.id === 'future.b'));
});

test('prepared atlas files never publish disabled roles or activate their scheduled pack', t => {
  const { app, store, clock, sam, play } = setup(t);
  const prepared = {
    ...data,
    items: data.items.map(x => releases[0].itemIds.includes(x.id)
      ? { ...x, disabled: true, image: 'figure.webp', portrait: 'figure.webp' }
      // Only the disabled roles reference this existing fixture file in this test.
      : x.id === 'future.map' ? { ...x, image: undefined } : x),
  };
  // Prove that both prepared image references resolve. Keeping them disabled is the only reason
  // they stay out of the published catalog; this must also hold after the scheduled date passes.
  const enabledControl = loadCatalog({ ...prepared, items: prepared.items.map(x => ({ ...x, disabled: false })) }, fixtures);
  assert.ok(releases[0].itemIds.every(id => enabledControl.byId.get(id).image && enabledControl.byId.get(id).portrait));
  assert.ok(enabledControl.files.has('figure.webp'));
  app.runnerCatalog = loadCatalog(prepared, fixtures);
  app.runnerWardrobe('sam');
  store.put('runnerProgress', sam, { ...store.get('runnerProgress', sam), owned: ['future.a'], selected: { character: 'future.a' } });
  for (const offset of [-1, 0, 1]) {
    clock.at = new Date(Date.parse(startsAt) + offset);
    for (const roles of [false, true]) {
      const view = app.runnerWardrobe('sam', { roles });
      assert.deepEqual(view.packGoals, []);
      assert.equal(view.progress.packCrates, 0);
      assert.ok(!JSON.stringify(view).includes('future.a'));
      assert.ok(!JSON.stringify(view).includes('future.b'));
      assert.equal(view.selected.character, 'character.default');
      assert.ok(!view.crateTargets.some(x => x.play === 'Future'));
    }
    assert.ok(releases[0].itemIds.every(id => !app.runnerCatalog.byId.has(id)));
    assert.ok(app.runnerCatalog.collectible.every(x => !releases[0].itemIds.includes(x.id)));
    assert.throws(() => app.runnerSkin('sam', 'figure.webp'), { status: 404 });
    assert.throws(() => app.runnerOutfit('sam', { kind: 'character', itemId: 'future.a', roles: true }), { status: 404 });
    assert.throws(() => app.runnerOpenCrate('sam', `disabled-target-${offset}`, { target: 'play:future', dupes: true, roles: true }), { code: 'unknown_target' });
  }
  const { result } = play('sam', 1000);
  assert.deepEqual(result.progress.packGoals, []);
  assert.equal(result.progress.packCrates, 0);
  assert.equal(store.get('runnerPackGoals', 'new-pack'), null);
});

test('a new unique waits for its full scheduled pack instead of unlocking from historical roles alone', t => {
  const { app, clock, store, sam } = setup(t);
  clock.at = new Date(startsAt);
  const unique = { id: 'future.unique', kind: 'character', name: 'Secret puppet', role: 'Puppet', play: 'Future', year: 2026, rarity: 'unique', unlock: { play: 'Future' }, image: 'figure.webp' };
  const oldRole = { id: 'old.future', kind: 'character', name: 'Historical', role: 'Historical', play: 'Future', year: 2026, rarity: 'blue', personId: 904, image: 'figure.webp' };
  const withUnique = { ...data, items: [...data.items, oldRole, unique] };
  app.runnerReleases = parseContentReleases([{ ...releases[0], gatedItemIds: [...releases[0].gatedItemIds, unique.id] }]);
  app.runnerCatalog = loadCatalog({ ...withUnique, items: withUnique.items.map(x => x.id === 'future.b' ? { ...x, disabled: true } : x) }, fixtures);
  app.runnerWardrobe('sam');
  store.put('runnerProgress', sam, { ...store.get('runnerProgress', sam), owned: ['old.future'] });
  const incomplete = app.runnerWardrobe('sam', { roles: true, unique: true });
  assert.ok(!incomplete.owned.includes(unique.id));
  assert.ok(!app.runnerCatalog.byId.has(unique.id));
  assert.ok(!(store.get('runnerProgress', sam).uniques ?? []).includes(unique.id));
  app.runnerCatalog = loadCatalog(withUnique, fixtures);
  assert.ok(!app.runnerWardrobe('sam', { roles: true, unique: true }).owned.includes(unique.id));
  store.put('runnerProgress', sam, { ...store.get('runnerProgress', sam), owned: ['old.future', 'future.a', 'future.b'] });
  assert.ok(app.runnerWardrobe('sam', { roles: true, unique: true }).owned.includes(unique.id));
});

test('bundled manifest pins the approved Berlin dates and known role pools', () => {
  const releases = bundledContentReleases(), c = bundledCatalog();
  // The play packs start at 18:00 Berlin; Traum von Freiheit moved from 22 November 2026 to 17 January 2027
  // and everything from that day on moved two weeks later (summer time from 28 March 2027).
  assert.deepEqual(releases.map(x => [x.id, x.startsAt]), [
    ['halloween-2026', '2026-10-30T17:00:00.000Z'], ['hell-2026', '2026-11-08T17:00:00.000Z'],
    ['advent-2026', '2026-11-29T17:00:00.000Z'], ['goldfieber-2026', '2026-12-06T17:00:00.000Z'],
    ['malleus-2026', '2026-12-20T17:00:00.000Z'], ['theo-dorfbewohner-2026', '2026-12-24T23:00:00.000Z'],
    ['romeo-julia-2026', '2026-12-30T17:00:00.000Z'],
    ['traum-2026', '2027-01-17T17:00:00.000Z'], ['kristall-2027', '2027-01-31T17:00:00.000Z'],
    ['dystopia-2027', '2027-02-14T17:00:00.000Z'], ['bluttribut-2027', '2027-02-28T17:00:00.000Z'],
    ['verrat-2027', '2027-03-14T17:00:00.000Z'], ['sagenhaft-2027', '2027-03-28T16:00:00.000Z'],
    ['black-swan-2027', '2027-04-11T16:00:00.000Z'], ['anno-2027', '2027-04-25T16:00:00.000Z'],
    ['probenfreizeit-falkenstein-2027', '2027-05-07T16:00:00.000Z'],
    ['nexus-2027', '2027-05-23T16:00:00.000Z'],
  ]);
  assert.deepEqual(releases.find(x => x.id === 'anno-2027').itemIds, ['character.logge--anno']);
  assert.ok(!releases.some(x => x.startsAt.startsWith('2026-11-22')), 'nothing releases on 22 November 2026');
  assert.equal(releases.find(x => x.id === 'hell-2026').itemIds.length, 11);
  const romeoJulia = releases.find(x => x.id === 'romeo-julia-2026');
  assert.equal(romeoJulia.itemIds.length, 13);
  assert.ok(romeoJulia.itemIds.includes('character.maren--romeo-julia'));
  assert.ok(c.byId.has('backdrop.creepshow'));
  assert.throws(() => parseContentReleases([{ id: 'bad', name: 'Bad', startsAt: '2026-11-08' }]), /Invalid/);
  assert.throws(() => parseContentReleases([releases[1], { ...releases[1], id: 'duplicate-pool' }]), /scheduled twice/);
});

test('Traum von Freiheit enters regular crates at the play date and stays out of role crates', t => {
  const { app, clock } = setup(t);
  app.runnerCatalog = bundledCatalog();
  app.runnerReleases = bundledContentReleases();
  const release = app.runnerReleases.find(r => r.id === 'traum-2026');
  const id = 'backdrop.freiheit';
  const files = ['backdrop-freiheit.webp', 'backdrop-freiheit-portrait.webp', 'collectibles-freiheit.webp', 'obstacles-freiheit.webp'];
  assert.ok(release.gatedItemIds.includes(id));
  assert.ok(!release.itemIds.includes(id), 'the set crate contains roles only');
  const start = Date.parse(release.startsAt);
  clock.at = new Date(start - 1);
  assert.ok(!JSON.stringify(app.runnerWardrobe('sam', { roles: true })).includes(id));
  assert.ok(!app.runnerCatalog.collectible.some(x => x.id === id));
  assert.throws(() => app.runnerOutfit('sam', { kind: 'backdrop', itemId: id }), { status: 404 });
  const preview = app.runnerAdminCatalog('admin').items.find(x => x.id === id);
  assert.equal(preview.admin.release.id, release.id);
  for (const name of files) {
    assert.throws(() => app.runnerSkin('sam', name), { status: 404 });
    assert.equal(app.runnerAdminSkin('admin', name).mime, 'image/webp');
  }
  clock.at = new Date(start);
  const wardrobe = app.runnerWardrobe('sam', { roles: true });
  const stage = wardrobe.catalog.items.find(x => x.id === id);
  assert.equal(stage.rarity, 'rot');
  assert.deepEqual(stage.collectibleNames, { rose: 'Rumflasche', mask: 'Goldmünze', star: 'Piratentotenkopf' });
  assert.ok(app.runnerCatalog.collectible.some(x => x.id === id));
  assert.ok(!wardrobe.owned.includes(id), 'the stage unlocks through normal crates');
  for (const name of files) assert.equal(app.runnerSkin('sam', name).mime, 'image/webp');
});

test('Falkenstein enters the red stage pool only when the rehearsal weekend starts', t => {
  const { app, clock } = setup(t);
  const id = 'backdrop.falkenstein';
  const files = ['backdrop-falkenstein.webp', 'backdrop-falkenstein-portrait.webp', 'collectibles-falkenstein.webp', 'obstacles-falkenstein.webp'];
  app.runnerCatalog = bundledCatalog();
  app.runnerReleases = bundledContentReleases();
  const start = Date.parse('2027-05-07T18:00:00+02:00');
  clock.at = new Date(start - 1);
  assert.ok(!JSON.stringify(app.runnerWardrobe('sam', { roles: true })).includes(id));
  assert.ok(!app.runnerCatalog.collectible.some(x => x.id === id));
  assert.throws(() => app.runnerOutfit('sam', { kind: 'backdrop', itemId: id }), { status: 404 });
  for (const name of files) assert.throws(() => app.runnerSkin('sam', name), { status: 404 });
  clock.at = new Date(start);
  const wardrobe = app.runnerWardrobe('sam', { roles: true });
  assert.equal(wardrobe.catalog.items.find(x => x.id === id).rarity, 'rot');
  assert.ok(app.runnerCatalog.collectible.some(x => x.id === id));
  assert.ok(!wardrobe.owned.includes(id), 'the stage keeps its normal unlock requirements');
  for (const name of files) assert.equal(app.runnerSkin('sam', name).mime, 'image/webp');
});

test('Sagenhaft is free to wear together with its complete March role pack', t => {
  const release = bundledContentReleases().find(r => r.id === 'sagenhaft-2027');
  const id = 'backdrop.sagenhaft', files = ['backdrop-sagenhaft.webp', 'backdrop-sagenhaft-portrait.webp', 'collectibles-sagenhaft.webp', 'obstacles-sagenhaft.webp'];
  assert.equal(release.startsAt, '2027-03-28T16:00:00.000Z');
  assert.deepEqual(release.gatedItemIds, [id]);
  assert.deepEqual(release.freeItemIds, [id]);
  assert.ok(!release.itemIds.includes(id), 'set crates still contain roles only');
  const { app, clock } = setup(t);
  const source = JSON.parse(readFileSync(new URL('../src/wardrobe/catalog.json', import.meta.url)));
  const roles = source.items.filter(x => x.kind === 'character' && x.play === 'Sagenhaft');
  assert.equal(roles.length, 13);
  assert.deepEqual(new Set(release.itemIds), new Set(roles.map(x => x.id)));
  for (const role of roles) files.push(role.image, role.portrait, role.portrait.replace('-portrait.', '-thumb.'));
  files.push('crate-play-sagenhaft.webp', 'crate-play-sagenhaft-open.webp', 'crate-play-sagenhaft-fx.webp');
  const complete = bundledCatalog();
  const incomplete = loadCatalog({ ...source, items: source.items.map(x =>
    x.id === release.itemIds[0] ? { ...x, disabled: true } : x) },
    new URL('../src/wardrobe/images/', import.meta.url), new URL('../src/wardrobe/music/', import.meta.url));
  app.runnerReleases = [release];
  function expectHidden() {
    assert.ok(!JSON.stringify(app.runnerWardrobe('sam', { roles: true })).includes(id));
    assert.throws(() => app.runnerOutfit('sam', { kind: 'backdrop', itemId: id }), { status: 404 });
    for (const name of files) assert.throws(() => app.runnerSkin('sam', name), { status: 404 });
  }
  clock.at = new Date(Date.parse(release.startsAt) - 1);
  app.runnerCatalog = complete;
  expectHidden();
  clock.at = new Date(release.startsAt);
  app.runnerCatalog = incomplete;
  expectHidden();
  app.runnerCatalog = complete;
  const wardrobe = app.runnerWardrobe('sam', { roles: true });
  assert.ok(wardrobe.owned.includes(id));
  assert.deepEqual(wardrobe.catalog.items.find(x => x.id === id).collectibleNames, {
    rose: 'Pergamentrolle', mask: 'Blumenstrauß', star: 'Ritterhelm',
  });
  app.runnerOutfit('sam', { kind: 'backdrop', itemId: id });
  assert.equal(app.runnerWardrobe('sam').selected.backdrop, id);
  for (const name of files) assert.equal(app.runnerSkin('sam', name).mime, 'image/webp');
});
