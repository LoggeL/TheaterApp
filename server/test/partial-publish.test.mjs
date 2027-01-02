import test from 'node:test';
import assert from 'node:assert/strict';
import { apiFeatures } from '../src/theater.mjs';
import { toScriptDocument } from '../src/mobile-scripts.mjs';
import { createScript, createScriptTables, publishScenes, publishScript, reopenScript, restoreScript, scriptSource, scriptVersion, takeOverScript } from '../src/script-source.mjs';
import { shareStory, sharedStory, storyShares } from '../src/story-access.mjs';
import { author, desk, oddTable, serve, writers } from './script-fixture.mjs';

let seqId = 0;
const line = (id, sceneId, after, text, extra = {}) => ({ op: 'block.insert', id, sceneId, after, kind: 'dialogue', roles: ['r1'], text, microphone: '', ...extra });

/** Four scenes of an invented play ("Der Leuchtturm") owned by author Sam. */
function play(t) {
  const all = writers(t), { theater, store, action, people } = all;
  for (const [uid, name, permissions] of [['rita', 'Rita', []], ['tech', 'Toni', ['cues']]]) {
    people[uid] = action({ action: 'member.save', name }).id;
    theater.session({ uid, name, email: `${uid}@example.com`, email_verified: true });
    action({ action: 'account.approve', uid, personId: people[uid], version: 1, role: 'member', permissions });
  }
  author(all, 'sam');
  const { id } = createScript(theater, 'sam', { title: 'Der Leuchtturm', requestId: `pp-${++seqId}` });
  const sam = desk(theater, 'sam', id);
  sam.save([
    { op: 'role.insert', id: 'r1', name: 'Nora' },
    { op: 'role.insert', id: 'r2', name: 'Bruno' },
    { op: 'role.insert', id: 'r3', name: 'Greta' },
    { op: 'role.insert', id: 'r4', name: 'Verräter' },
    { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Pier' },
    { op: 'scene.insert', id: 's2', after: 's1', number: '2', title: 'Im Turm' },
    { op: 'scene.insert', id: 's3', after: 's2', number: '3', title: 'Auf dem Deich' },
    { op: 'scene.insert', id: 's4', after: 's3', number: '4', title: 'Am Strand' },
    line('b1', 's1', null, 'Die Lampe flackert.'),
    line('b2', 's1', 'b1', 'Bruno geht ab.', { kind: 'direction', roles: [] }),
    line('b3', 's1', 'b2', 'Ich schaue nach.', { roles: ['r2'] }),
    line('b4', 's2', null, 'Wer war am Funkgerät?', { roles: ['r2'] }),
    line('b5', 's2', 'b4', 'Niemand war hier.', { roles: ['r1'] }),
    line('b6', 's3', null, 'Die Flut steigt.', { roles: ['r3'] }),
    line('b7', 's4', null, 'Der Schlüssel liegt im Sand.', { roles: ['r4'] }),
  ]);
  const publishSome = (sceneIds, note = '', seq = sam.read().source.seq) => publishScenes(theater, 'sam', id, { seq, note, sceneIds });
  const share = (scenes, reviewers = [], rest = {}) => shareStory(theater, 'sam', id, {
    scenes: Object.entries(scenes).map(([scene, readers]) => ({ id: scene, readers })),
    reviewers: reviewers.map(who => ({ id: people[who], reviews: true })),
    ...rest,
  });
  return { ...all, id, sam, publishSome, share, shown: () => store.get('scripts', id) };
}

test('server announces partialPublish feature flag', () => {
  assert.ok(apiFeatures.includes('partialPublish'));
});

test('partial publish publishes only selected scenes and validates inputs', t => {
  const { theater, id, sam, publishSome, shown } = play(t);
  // Leave s3 with a missing speaker and s4 as free text: neither blocks publishing s1 & s2.
  sam.save([
    line('b-silent', 's3', 'b6', 'Noch ohne Sprecher', { roles: [] }),
    { op: 'scene.update', id: 's4', rev: 1, set: { draft: 'Verräter schleicht davon.' } },
    { op: 'scene.insert', id: 's-parked', after: 's4', number: '', title: 'Ablage', parked: true },
  ]);
  assert.throws(() => publishSome([]), { status: 400, code: 'empty_script' });
  assert.throws(() => publishSome(['gibts-nicht']), { status: 400, code: 'unknown_scene' });
  assert.throws(() => publishSome(['s-parked']), { status: 400, code: 'parked_scene' });
  assert.throws(() => publishSome(['s3']), { status: 409, code: 'missing_role' });
  assert.throws(() => publishSome(['s1'], '', 0), { status: 409, code: 'version_conflict' });
  assert.throws(() => publishScenes(theater, 'sam', id, { seq: sam.read().source.seq, sceneIds: 's1' }), { status: 400 });

  // Publish s2 and s1 (out of order in request -> published in play order s1, s2).
  const first = publishSome(['s2', 's1'], 'Erste zwei Szenen');
  assert.equal(first.edition, 1);
  const doc = shown();
  assert.deepEqual(doc.scenes.map(s => [s.id, s.number, s.title]), [['s1', '1', 'Am Pier'], ['s2', '2', 'Im Turm']]);
  assert.deepEqual(doc.roles.map(r => r.id), ['r1', 'r2']);
  assert.ok(doc.cues.every(c => ['s1', 's2'].includes(c.sceneId)));
  assert.ok(doc.cues.every(c => c.changedIn === undefined));

  const state = sam.read();
  assert.deepEqual(state.published, {
    edition: 1, seq: 0, at: '2026-12-01T18:00:00.000Z',
    by: { id: state.published.by.id, name: 'Sam' }, note: 'Erste zwei Szenen',
    partial: true, sceneIds: ['s1', 's2'],
  });
  const [ed1] = sam.editions().editions;
  assert.deepEqual([ed1.edition, ed1.scenes, ed1.partial, ed1.sceneIds], [1, 2, true, ['s1', 's2']]);
  // Re-publishing the exact same unchanged subset is an idempotent no-op.
  assert.deepEqual(publishSome(['s1', 's2'], 'Nochmal'), first);
  assert.equal(sam.editions().editions.length, 1);
});

test('mixing semantics: editing s1 while publishing only s4 keeps s1 at Ed 1 with preserved changedIn and marks new s4 unchanged', t => {
  const { sam, publishSome, shown } = play(t);
  // Ed 1: s1, s2, s3.
  publishSome(['s1', 's2', 's3'], 'Akt 1');
  // Edit s1 and republish s1 so b1 carries changedIn = 2.
  sam.save({ op: 'block.update', id: 'b1', rev: 1, set: { text: 'Die Lampe leuchtet hell.' } });
  const ed2 = publishSome(['s1'], 'Korrektur Szene 1');
  assert.equal(ed2.edition, 2);
  assert.equal(shown().cues.find(c => c.id === 'b1').changedIn, 2);

  // Now half-rewrite s1 (including a missing speaker!) and publish ONLY s4.
  sam.save([
    { op: 'block.update', id: 'b1', rev: 2, set: { text: 'Halbfertiger Entwurf in Szene 1' } },
    line('b1-draft', 's1', 'b3', 'Unfertige Zeile ohne Rolle', { roles: [] }),
  ]);
  const ed3 = publishSome(['s4'], 'Szene 4 dazu');
  assert.equal(ed3.edition, 3);
  const doc = shown();
  assert.deepEqual(doc.scenes.map(s => [s.id, s.number]), [['s1', '1'], ['s2', '2'], ['s3', '3'], ['s4', '4']]);
  // s1 stays at Ed 2 text and keeps its changedIn = 2; unfinished draft line is absent.
  assert.equal(doc.cues.find(c => c.id === 'b1').text, 'Die Lampe leuchtet hell.');
  assert.equal(doc.cues.find(c => c.id === 'b1').changedIn, 2);
  assert.equal(doc.cues.find(c => c.id === 'b1-draft'), undefined);
  // Brand-new scene s4 does NOT mark its lines as changedIn!
  assert.equal(doc.cues.find(c => c.id === 'b7').text, 'Der Schlüssel liegt im Sand.');
  assert.equal(doc.cues.find(c => c.id === 'b7').changedIn, undefined);
  // Still partial because s1 in working copy differs from Ed 3!
  assert.equal(sam.read().published.partial, true);
  assert.equal(sam.read().published.seq, 0);
});

test('carried-over scenes follow role renames and merges cleanly (including mic cues)', t => {
  const { sam, publishSome, shown } = play(t);
  publishSome(['s1', 's2']);
  // Rename Bruno -> Bodo (old direction in carried-over s1 still says "Bruno geht ab.") and merge r3 into r2.
  sam.save([
    { op: 'role.update', id: 'r2', rev: 1, set: { name: 'Bodo' } },
    { op: 'role.merge', from: 'r3', into: 'r2' },
    { op: 'block.update', id: 'b1', rev: 1, set: { text: 'Unveröffentlichte Änderung in s1' } },
  ]);
  const ed2 = publishSome(['s3']);
  assert.equal(ed2.edition, 2);
  const doc = shown();
  assert.equal(doc.cues.find(c => c.id === 'b3').role, 'BODO');
  assert.deepEqual(doc.cues.find(c => c.id === 'b3').roles, ['r2']);
  assert.equal(doc.cues.find(c => c.id === 'b6').role, 'BODO');
  // Auto mic cues for s1 use current name BODO; old "Bruno geht ab." no longer triggers early AUS so AUS sits at end of s1.
  const s1Cues = doc.cues.filter(c => c.sceneId === 's1');
  const bodoAus = s1Cues.find(c => c.isAutoMic && c.micCueType === 'AUS' && c.text.includes('BODO'));
  assert.ok(bodoAus);
  assert.ok(bodoAus.ordinal > s1Cues.find(c => c.id === 'b3').ordinal);
});

test('brand-new scenes added in a full publish also omit changedIn, while edits in existing scenes keep changedIn', t => {
  const { sam, shown } = play(t);
  // Start with only s1 & s2 in a full publish, then add s5 and edit s1, then full publish.
  sam.save([{ op: 'scene.delete', id: 's3' }, { op: 'scene.delete', id: 's4' }]);
  sam.publish('Voll 1');
  sam.save([
    { op: 'block.update', id: 'b1', rev: 1, set: { text: 'Geänderte Zeile' } },
    { op: 'scene.insert', id: 's5', after: 's2', number: '3', title: 'Neu' },
    line('b-new', 's5', null, 'Ganz neue Szene'),
  ]);
  sam.publish('Voll 2');
  const doc = shown();
  assert.equal(doc.cues.find(c => c.id === 'b1').changedIn, 2);
  assert.equal(doc.cues.find(c => c.id === 'b-new').changedIn, undefined);
});

test('full -> partial -> full transitions, idempotent no-op, and parking rest flips partial to full', t => {
  const { theater, id, sam, publishSome, shown, action, people } = play(t);
  // Add a silent role before full publish and cast it.
  sam.save({ op: 'role.insert', id: 'r-silent', name: 'Stumme Wache' });
  sam.publish('Voll 1');
  action({ action: 'production.cast', id, changes: [{ kind: 'role', roleId: 'r-silent', personId: people.kim }] });
  // Full Ed 1 at same seq -> publishSome(['s1']) is a no-op (all scenes still match working copy).
  const seq1 = sam.read().source.seq;
  assert.deepEqual(publishSome(['s1']), { edition: 1, revision: shown().revision });
  assert.equal(sam.read().published.seq, seq1);
  assert.equal(sam.read().published.partial, undefined);

  // Add s5 and edit s2, then publish ONLY s5 -> flips full -> partial while keeping silent role r-silent!
  sam.save([
    { op: 'block.update', id: 'b4', rev: 1, set: { text: 'Noch geheim in s2' } },
    { op: 'scene.insert', id: 's5', after: 's4', number: '5', title: 'Epilog' },
    line('b-epi', 's5', null, 'Alles ruhig.'),
  ]);
  const ed2 = publishSome(['s5'], 'Epilog vorab');
  assert.equal(ed2.edition, 2);
  assert.equal(sam.read().published.partial, true);
  assert.ok(shown().roles.some(r => r.id === 'r-silent'), 'previously known silent role stays in cast list');
  assert.equal(theater.store.get('productions', id).casting['r-silent'], people.kim);

  // Now park s2 (the only out-of-date scene) so the working copy's played scenes match Ed 2 except s2 dropped -> publish s1 updates to full.
  // First test the exact B4 flip: partial Ed 3 has s1; then park s2..s5 so content is identical -> calling publishScript flips partial -> full without a new edition!
  sam.save([
    { op: 'scene.update', id: 's2', rev: 1, set: { parked: true } },
    { op: 'scene.update', id: 's3', rev: 1, set: { parked: true } },
    { op: 'scene.update', id: 's4', rev: 1, set: { parked: true } },
  ]);
  const ed3 = publishSome(['s1'], 'Nur noch s1');
  // s5 is still unparked & carried over & unchanged, so s1 + s5 are now ALL played scenes -> automatically full!
  assert.equal(ed3.edition, 3);
  assert.equal(sam.read().published.partial, undefined);
  assert.equal(sam.read().published.seq, sam.read().source.seq);

  // Now create a genuine partial Ed 4 (s1 published, s6 unpublished), then park s6 so content == Ed 4 -> full publish flips Ed 4 to full without incrementing edition!
  sam.save([
    { op: 'scene.insert', id: 's6', after: 's5', number: '6', title: 'Unfertig' },
    line('b6-new', 's6', null, 'Noch im Entwurf'),
    { op: 'block.update', id: 'b1', rev: 1, set: { text: 'Neu in s1' } },
  ]);
  const ed4 = publishSome(['s1'], 'Teil 4');
  assert.equal(ed4.edition, 4);
  assert.equal(sam.read().published.partial, true);
  assert.equal(sam.read().published.seq, 0);
  // Park s6 -> now played working copy (s1, s5) has identical content to Ed 4!
  sam.save({ op: 'scene.update', id: 's6', rev: 1, set: { parked: true } });
  const flipped = sam.publish();
  assert.equal(flipped.edition, 4, 'flips partial -> full without a redundant edition');
  assert.equal(sam.read().published.partial, undefined);
  assert.equal(sam.read().published.seq, sam.read().source.seq);
});

test('restoring a partial edition keeps unpublished scenes, shares, stands, cards and roles intact', t => {
  const { theater, id, sam, publishSome, share } = play(t);
  sam.save([
    { op: 'card.insert', id: 'c1', kind: 'page', title: 'Geheime Notiz' },
    { op: 'scene.update', id: 's4', rev: 1, set: { draft: 'Freier Entwurf in s4' } },
    { op: 'role.insert', id: 'r-hidden', name: 'Unsichtbar' },
  ]);
  share({ s3: 'review' }, ['rita']);
  publishSome(['s1', 's2'], 'Teil 1');
  // Edit s1, then restore Ed 1.
  sam.save({ op: 'block.update', id: 'b1', rev: 1, set: { text: 'Fehlversuch in s1' } });
  const restored = sam.restore({ edition: 1 });
  assert.equal(restored.source.blocks.find(b => b.id === 'b1').text, 'Die Lampe flackert.');
  // s3 & s4 stay in place (not parked!), with blocks & draft intact.
  assert.deepEqual(restored.source.scenes.map(s => [s.id, s.parked]), [['s1', false], ['s2', false], ['s3', false], ['s4', false]]);
  assert.equal(restored.source.blocks.find(b => b.id === 'b6').text, 'Die Flut steigt.');
  assert.equal(restored.source.scenes.find(s => s.id === 's4').draft, 'Freier Entwurf in s4');
  assert.ok(restored.source.roles.some(r => r.id === 'r-hidden'));
  assert.ok(restored.source.cards.some(c => c.id === 'c1'));
  // Rita's review share & stand on s3 survived!
  assert.deepEqual(sharedStory(theater, 'rita', id).script.scenes.map(s => s.id), ['s3']);
  // Still partial because s3 and s4 are unpublished!
  assert.equal(restored.published.seq, 0);
  assert.equal(restored.published.partial, true);

  // If unpublished scenes are removed and Ed 1 is restored, working copy matches Ed 1 completely -> seq updates & partial clears.
  sam.save([
    { op: 'scene.delete', id: 's3' },
    { op: 'scene.update', id: 's4', rev: 2, set: { draft: '' } },
    { op: 'scene.delete', id: 's4' },
    { op: 'role.delete', id: 'r3' },
    { op: 'role.delete', id: 'r4' },
    { op: 'role.delete', id: 'r-hidden' },
  ]);
  const fullAgain = sam.restore({ edition: 1 });
  assert.equal(fullAgain.published.seq, fullAgain.source.seq);
  assert.equal(fullAgain.published.partial, undefined);
});

test('zero leakage of unpublished scenes, roles, mic cues, counts or secrets across every endpoint and reopen', async t => {
  const secret = 'GEHEIMTOKEN_9472';
  const all = play(t), { theater, store, action, id, sam, publishSome, people } = all;
  sam.save([
    { op: 'role.insert', id: 'r-sec-a', name: `${secret}_A`, actor: `${secret}_Gast`, description: `${secret}_Desc` },
    { op: 'role.insert', id: 'r-sec-b', name: `${secret}_B` },
    { op: 'role.merge', from: 'r-sec-a', into: 'r-sec-b' },
    { op: 'role.insert', id: 'r-unspoken', name: `${secret}_STUMM` },
    { op: 'scene.update', id: 's2', rev: 1, set: { title: `${secret}_TITEL2`, summary: `${secret}_SUM`, setting: `${secret}_ORT` } },
    { op: 'block.update', id: 'b4', rev: 1, set: { text: `${secret}_TEXT2`, microphone: '19' } },
    line('b-sec', 's2', 'b5', `${secret}_B geht ab.`, { kind: 'direction', roles: [] }),
    line('b-sec-2', 's2', 'b-sec', `${secret}_ZEILE`, { roles: ['r-sec-b'], microphone: '18' }),
    { op: 'scene.update', id: 's4', rev: 1, set: { title: `${secret}_TITEL4`, draft: `${secret}_FREI` } },
    { op: 'note.insert', id: 'n-sec', on: 'scene', target: 's1', text: `${secret}_NOTE` },
    { op: 'card.insert', id: 'c-sec', kind: 'page', title: `${secret}_CARD` },
  ]);
  // Publish ONLY s1 and s3 (skipping s2 and s4!). Verify B7 scene numbers stay '1' and '3'!
  publishSome(['s1', 's3'], 'Szene 1 und 3');

  const api = await serve(t, { theater });
  for (const uid of ['admin', 'robin', 'rita', 'tech', 'kim']) {
    for (const path of ['/snapshot', `/productions/${id}/script`, `/productions/${id}/comments`, `/productions/${id}/focus`, '/stories?scenes=1', '/admin/accounts']) {
      const { body } = await api(uid)('GET', path);
      assert.ok(!JSON.stringify(body).includes(secret), `${uid} GET ${path} leaked secret`);
    }
    const script = theater.script(uid, id);
    assert.deepEqual(script.scenes.map(s => [s.id, s.number]), [['s1', '1'], ['s3', '3']]);
    assert.deepEqual(script.roles.map(r => r.id), ['r1', 'r2', 'r3']);
    const prod = theater.snapshot(uid).productions.find(p => p.id === id);
    assert.equal(prod.sceneCount, 2);
    assert.deepEqual(prod.sceneNumbers, { s1: '1', s3: '3' });
  }

  // Event scene assignment rejects unpublished s2.
  assert.throws(() => action({ action: 'event.save', title: 'Probe', startsAt: '2026-12-10T18:00:00Z', endsAt: '2026-12-10T20:00:00Z', productionId: id, sceneIds: ['s2'] }), { status: 400 });
  // Event scene assignment accepts published s1 and s3.
  action({ action: 'event.save', title: 'Probe 1+3', startsAt: '2026-12-10T18:00:00Z', endsAt: '2026-12-10T20:00:00Z', productionId: id, sceneIds: ['s1', 's3'] });

  // cuesOnly live op targeting unpublished s2 gets identical `missing` as nonexistent scene.
  const cueMiss = await api('tech')('POST', `/productions/${id}/script/ops`, {
    batchId: 'cue-s2', base: 0, live: true,
    ops: [{ op: 'block.insert', id: 'c-probe', sceneId: 's2', after: null, kind: 'lighting', roles: [], text: 'Licht', microphone: '' }],
  });
  assert.deepEqual(cueMiss.body, { rejected: [{ index: 0, reason: 'missing', current: null }] });

  // Raw DB artifacts for ensemble & editions contain zero secret tokens.
  const edRow = store.db.prepare('SELECT source, published FROM script_editions WHERE production_id=? AND edition=1').get(id);
  assert.ok(!JSON.stringify([store.get('scripts', id), store.get('productions', id), edRow]).includes(secret));

  // Admin reopens after author loses right: reopened working copy has ONLY published scenes, partial clears, ZERO secret leakage!
  const samAcc = store.account('sam');
  action({ action: 'account.permissions', uid: 'sam', permissions: [], known: ['events', 'script', 'author'], version: samAcc.version });
  reopenScript(theater, 'admin', id);
  const reopened = scriptSource(theater, 'admin', id);
  assert.ok(!JSON.stringify(reopened).includes(secret));
  assert.deepEqual(reopened.source.scenes.map(s => s.id), ['s1', 's3']);
  assert.equal(reopened.published.seq, reopened.source.seq);
  assert.equal(reopened.published.partial, undefined);
  assert.ok(!JSON.stringify(scriptVersion(theater, 'admin', id, { edition: 1 })).includes(secret));
  // Author keeps sealed backup with secret scenes if author right returns.
  action({ action: 'account.permissions', uid: 'sam', permissions: ['script', 'author'], known: ['events', 'script', 'author'], version: store.account('sam').version });
  const sealed = desk(theater, 'sam', id).editions().backups.find(b => b.sealed);
  assert.ok(sealed);
  assert.ok(JSON.stringify(scriptVersion(theater, 'sam', id, { backup: sealed.backup })).includes(secret));
});

test('restart preserves reviewer stands, live edits preserve scene numbers and partial marker, shownTo & formerCasting myRoleIds work', t => {
  const { theater, store, action, id, sam, publishSome, share, shown, people, tick } = play(t);
  // Share s1 & s2 with reviewer Rita before publishing.
  share({ s1: 'review', s2: 'review' }, ['rita']);
  tick(60_000);
  // Publish s1 and s3 (NOT s2!).
  publishSome(['s1', 's3'], 'Szenen 1 und 3');
  // s1 stand cleared (published), s2 stand stays!
  assert.deepEqual(sharedStory(theater, 'rita', id).script.scenes.map(s => s.id), ['s2']);
  // shownTo reports per-scene `published` and `changed` against edition for s1!
  let sh = storyShares(theater, 'sam', id).scenes;
  assert.deepEqual(sh.find(x => x.id === 's1'), { id: 's1', readers: 'review', at: null, changed: false, published: true });
  assert.equal(sh.find(x => x.id === 's2').published, false);
  assert.ok(sh.find(x => x.id === 's2').at !== null);

  // Edit s1 in working copy -> shownTo detects s1 changed against Ed 1 even without a stand!
  sam.save({ op: 'block.update', id: 'b1', rev: 1, set: { text: 'Flackert stark.' } });
  sh = storyShares(theater, 'sam', id).scenes;
  assert.equal(sh.find(x => x.id === 's1').changed, true);

  // Release a new review stand for edited s1, then publish ONLY s4 -> s1 is carried over so Rita's review stand on s1 MUST stay!
  tick(60_000);
  share({}, [], { release: ['s1'] });
  share({ s4: 'review' });
  tick(60_000);
  publishSome(['s4'], 'Szene 4');
  assert.deepEqual(sharedStory(theater, 'rita', id).script.scenes.map(s => s.id), ['s1', 's2']);

  // Simulate server restart (`createScriptTables` -> `tidyScenes`): Rita's stands survive!
  createScriptTables(store);
  assert.deepEqual(sharedStory(theater, 'rita', id).script.scenes.map(s => s.id), ['s1', 's2']);

  // Technician live cue edit on published s3 preserves scene numbers ('1', '3', '4') AND partial metadata!
  const tech = desk(theater, 'tech', id);
  const res = tech.save({ op: 'block.insert', id: 'cue-licht', sceneId: 's3', after: 'b6', kind: 'lighting', roles: [], text: 'Blaues Licht', microphone: '' }, { base: 0, live: true });
  assert.deepEqual(res.rejected, []);
  assert.deepEqual(shown().scenes.map(s => [s.id, s.number]), [['s1', '1'], ['s3', '3'], ['s4', '4']]);
  assert.equal(sam.read().published.partial, true);
  assert.deepEqual(sam.read().published.sceneIds, ['s1', 's3', 's4']);

  // Casting & merge chain in formerCasting + myRoleIds in sharedStory (B9):
  // Cast r3 (Greta) to Rita in published play, then park s3 so r3 moves to formerCasting, then merge r3 -> r-hidden2 (in s2),
  // share s2 -> Rita sees her own role in myRoleIds while Kim does NOT see Rita's name in formerCasting!
  action({ action: 'production.cast', id, changes: [{ kind: 'role', roleId: 'r3', personId: people.rita }] });
  sam.save([
    { op: 'scene.update', id: 's3', rev: 1, set: { parked: true } },
    { op: 'role.insert', id: 'r-hid', name: 'Hanna' },
    line('b-hid', 's2', 'b5', 'Ich bin es.', { roles: ['r-hid'] }),
  ]);
  // Publish s4 so parked s3 drops from edition -> r3 -> Rita moves to formerCasting!
  publishSome(['s4'], 'Ohne s3');
  assert.equal(store.get('productions', id).casting.r3, undefined);
  // Merge hidden r3 -> r-hid (chain via another hidden role too: r3 -> r-mid -> r-hid).
  sam.save([
    { op: 'role.insert', id: 'r-mid', name: 'Mitte' },
    { op: 'role.merge', from: 'r3', into: 'r-mid' },
    { op: 'role.merge', from: 'r-mid', into: 'r-hid' },
  ]);
  share({ s2: 'all' }, [], { release: ['s2'] });
  const ritaView = sharedStory(theater, 'rita', id);
  assert.deepEqual(ritaView.myRoleIds, ['r-hid']);
  const kimView = sharedStory(theater, 'kim', id);
  assert.deepEqual(kimView.myRoleIds, []);
  assert.equal(kimView.script.roles.find(r => r.id === 'r-hid').personId, null);
  // When s2 is later published, recast automatically restores r-hid -> Rita via formerCasting + merge chain!
  publishSome(['s2'], 'Szene 2 dazu');
  assert.equal(store.get('productions', id).casting['r-hid'], people.rita);
});

test('legacy split scenes (`legacy.part`) must be published together and carry pre-scene lines (`~0`) with scene 1', async t => {
  const all = writers(t, { rows: oddTable() }), { theater, service, store } = all;
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, toScriptDocument('garten', oddTable()));
  await takeOverScript(theater, 'admin', 'garten', service);
  const sam = desk(theater, 'sam', 'garten');
  // Fix missing speaker in scene 1 so scene 1 can be published.
  const silent = sam.read().source.blocks.find(b => b.kind === 'dialogue' && !b.roles.length);
  sam.save({ op: 'block.update', id: silent.id, rev: silent.rev, set: { roles: ['ANNA'] } });

  // Publishing only one half of split scene '1' ('1' without '1~2') is rejected!
  assert.throws(() => publishScenes(theater, 'sam', 'garten', { seq: sam.read().source.seq, sceneIds: ['1'] }), { status: 400, code: 'split_scene' });
  assert.throws(() => publishScenes(theater, 'sam', 'garten', { seq: sam.read().source.seq, sceneIds: ['1~2'] }), { status: 400, code: 'split_scene' });

  // Publishing both parts of scene '1' succeeds and brings pre-scene '~0' along.
  const res = publishScenes(theater, 'sam', 'garten', { seq: sam.read().source.seq, sceneIds: ['1', '1~2'] });
  assert.equal(res.edition, 2);
  const doc = store.get('scripts', 'garten');
  assert.ok(doc.cues.some(c => c.text === 'Der Vorhang ist zu.'), 'pre-scene line ~0 stays with scene 1');
});

test('carrying over an auto-numbered (number: "") scene from a full edition keeps its number and promotes cleanly, and idempotent publishScenes clears stale stands', t => {
  const all = writers(t), { theater, store, action, people } = all;
  people.rita = action({ action: 'member.save', name: 'Rita' }).id;
  theater.session({ uid: 'rita', name: 'Rita', email: 'rita@example.com', email_verified: true });
  action({ action: 'account.approve', uid: 'rita', personId: people.rita, version: 1, role: 'member', permissions: [] });
  author(all, 'sam');
  const { id } = createScript(theater, 'sam', { title: 'Auto-Nummern', requestId: 'auto-1' });
  const sam = desk(theater, 'sam', id);
  sam.save([
    { op: 'role.insert', id: 'r1', name: 'Mina' },
    { op: 'scene.insert', id: 's1', after: null, number: '', title: '' },
    line('b1', 's1', null, 'Erster Satz.', { roles: ['r1'] }),
    { op: 'scene.insert', id: 's2', after: 's1', number: '', title: 'Zweite' },
    line('b2', 's2', null, 'Zweiter Satz.', { roles: ['r1'] }),
  ]);

  // Full edition 1: publishScript omits numbers in published meta; s1 is auto-numbered '1'.
  const ed1 = publishScript(theater, 'sam', id, { seq: sam.read().source.seq, note: 'Voll 1' });
  assert.equal(ed1.edition, 1);
  assert.equal(store.get('scripts', id).scenes[0].number, '1');
  assert.equal(store.get('scripts', id).scenes[0].title, 'Szene 1');

  // Edit only s2 and publish only s2 via publishScenes -> s1 is carried over from full Ed 1.
  sam.save({ op: 'block.update', id: 'b2', rev: 1, set: { text: 'Zweiter Satz neu.' } });
  const ed2 = publishScenes(theater, 'sam', id, { seq: sam.read().source.seq, note: 'Szene 2', sceneIds: ['s2'] });
  assert.equal(ed2.edition, 2);
  // Both s1 (carried over with computed number '1') and s2 match working copy -> auto-promotes to full!
  assert.equal(ed2.partial, undefined);
  assert.equal(sam.read().published.partial, undefined);
  const doc2 = store.get('scripts', id);
  assert.deepEqual(doc2.scenes.map(s => [s.id, s.number, s.title]), [
    ['s1', '1', 'Szene 1'],
    ['s2', '2', 'Zweite'],
  ]);

  // Add unpublished s3 so partial stays partial, share s1 with a review stand, revert s1 to match edition,
  // and explicitly re-publish s1 (idempotent early return) -> stale review stand on s1 must be cleared!
  sam.save([
    { op: 'scene.insert', id: 's3', after: 's2', number: '', title: 'Dritte' },
    line('b3', 's3', null, 'Geheim.', { roles: ['r1'] }),
    { op: 'block.update', id: 'b1', rev: 1, set: { text: 'Vorübergehend geändert.' } },
  ]);
  shareStory(theater, 'sam', id, {
    scenes: [{ id: 's1', readers: 'review' }],
    reviewers: [{ id: people.rita, reviews: true }],
    release: ['s1'],
    seq: sam.read().source.seq,
  });
  assert.ok(storyShares(theater, 'sam', id).scenes.find(x => x.id === 's1').at !== null);
  sam.save({ op: 'block.update', id: 'b1', rev: 2, set: { text: 'Erster Satz.' } });
  const edSame = publishScenes(theater, 'sam', id, { seq: sam.read().source.seq, sceneIds: ['s1'] });
  assert.equal(edSame.edition, 2);
  assert.equal(storyShares(theater, 'sam', id).scenes.find(x => x.id === 's1').at, null);
});

test('B1: promoted full publish via publishScenes never leaks parked-only secret roles', t => {
  const { id, sam, store, shown, publishSome } = play(t);
  // Park s3 and s4 so r4 (Verräter, actor secret) speaks ONLY in parked s4.
  sam.save([
    { op: 'role.update', id: 'r4', rev: 1, set: { actor: 'Geheimer Gast' } },
    { op: 'scene.update', id: 's3', rev: 1, set: { parked: true } },
    { op: 'scene.update', id: 's4', rev: 1, set: { parked: true } },
  ]);
  const ed1 = sam.publish('Voll ohne Ablage');
  assert.equal(ed1.edition, 1);
  assert.ok(!shown().roles.some(r => r.id === 'r4'));
  assert.ok(!store.get('productions', id).roles.some(r => r.id === 'r4'));

  // Edit s2 and publish only s2 -> s1 carried over, all played scenes match working copy -> promotes to full!
  sam.save({ op: 'block.update', id: 'b4', rev: 1, set: { text: 'Im Turm weht der Wind.' } });
  const ed2 = publishSome(['s2'], 'Nur s2 geändert');
  assert.equal(ed2.edition, 2);
  assert.equal(ed2.partial, undefined);
  assert.ok(!shown().roles.some(r => r.id === 'r4'), 'parked-only secret role must stay absent from published document');
  assert.ok(!store.get('productions', id).roles.some(r => r.id === 'r4'), 'parked-only secret role must stay absent from production roles');
  assert.ok(!JSON.stringify([shown(), store.get('productions', id)]).includes('Geheimer Gast'));
});

test('B2: moving or splitting a block into a selected scene never duplicates cue/block IDs across carried-over scenes or restore', t => {
  const { theater, id, sam, shown, publishSome } = play(t);
  // Full Ed 1 with s1..s4.
  sam.publish('Voll 1');

  // Move b2 from s1 into s2, split b3 from s1 into a new scene s5, and leave an unpublished edit in s1.
  sam.save([
    { op: 'block.update', id: 'b1', rev: 1, set: { text: 'Unveröffentlichter Text in s1.' } },
    { op: 'block.move', ids: ['b2'], sceneId: 's2', after: 'b5' },
    { op: 'scene.insert', id: 's5', after: 's1', number: '1.5', title: 'Nachklang' },
    { op: 'block.move', ids: ['b3'], sceneId: 's5', after: null },
  ]);

  // Publish ONLY s2 and s5 (leaving s1 carried over from Ed 1): b2 & b3 must NOT be duplicated!
  const ed2 = publishSome(['s2', 's5'], 'Verschobene Zeilen');
  assert.equal(ed2.edition, 2);
  assert.equal(ed2.partial, true);
  const doc = shown();
  const cueIds = doc.cues.map(c => c.id);
  assert.equal(new Set(cueIds).size, cueIds.length, 'published cues must have unique IDs');
  assert.equal(doc.cues.find(c => c.id === 'b1').text, 'Die Lampe flackert.');
  assert.equal(doc.cues.filter(c => c.id === 'b2').length, 1);
  assert.equal(doc.cues.find(c => c.id === 'b2').sceneId, 's2');
  assert.equal(doc.cues.filter(c => c.id === 'b3').length, 1);
  assert.equal(doc.cues.find(c => c.id === 'b3').sceneId, 's5');

  const ed2Src = scriptVersion(theater, 'sam', id, { edition: 2 }).source;
  const ed2BlockIds = ed2Src.blocks.map(b => b.id);
  assert.equal(new Set(ed2BlockIds).size, ed2BlockIds.length, 'edition source blocks must have unique IDs');

  // Restoring partial edition 2 also keeps block IDs unique in working copy.
  restoreScript(theater, 'sam', id, { edition: 2, seq: sam.read().source.seq });
  const restoredIds = sam.read().source.blocks.map(b => b.id);
  assert.equal(new Set(restoredIds).size, restoredIds.length, 'restored working copy blocks must have unique IDs');
});
