import test from 'node:test';
import assert from 'node:assert/strict';
import { ScriptServiceError, createScriptService, toScriptDocument } from '../src/mobile-scripts.mjs';
import { firstDifference, publishedDocument, sameAsImport, sourceFromRows } from '../src/script-document.mjs';
import { saveScriptOps, scriptSource, takeOverScript } from '../src/script-source.mjs';
import { oddTable, plainTable, random, row, serve, writers } from './script-fixture.mjs';

// Rows -> working copy -> published document has to give exactly the document of the import.
const again = taken => publishedDocument('garten', JSON.parse(JSON.stringify(taken.source)), { auto: taken.auto, origin: taken.origin }).document;
function same(rows) {
  const imported = toScriptDocument('garten', rows), taken = sourceFromRows('garten', rows);
  assert.equal(taken.difference, undefined);
  for (const document of [taken.document, again(taken)]) {
    assert.equal(document.revision, imported.revision);
    assert.deepEqual(document.cues.map(({ category, ...c }) => c), imported.cues.map(({ category, ...c }) => c));
    assert.deepEqual(document.cues.map(c => c.category), imported.cues.map(c => c.category));
    assert.deepEqual(document.roles, imported.roles);
    assert.deepEqual(document.scenes.map(({ number, ...x }) => x), imported.scenes);
  }
  return taken;
}

test('an ordinary table gives the same document after the takeover, and nothing to report', () => {
  const { source, notes, document } = same(plainTable());
  assert.deepEqual(notes, []);
  assert.deepEqual(source.scenes.map(s => [s.id, s.number, s.title]), [['1', '1', 'Im Garten'], ['2', '2', '']]);
  assert.deepEqual(source.roles.map(r => [r.id, r.actor, r.microphone]), [['ANNA', 'Mara', '1'], ['BRUNO', 'Kim', '2'], ['CLARA', '', '']]);
  assert.deepEqual([...new Set(source.blocks.map(b => b.kind))].sort(), ['audio', 'dialogue', 'direction', 'lighting', 'props', 'technical']);
  assert.ok(source.blocks.every(b => !b.id.startsWith('cue-a-')), 'automatic microphone cues are not written down');
  assert.ok(document.cues.some(c => c.isAutoMic));
  assert.equal(document.edition, 1);
  assert.deepEqual(document.scenes.map(s => s.number), ['1', '2']);
});

test('a table with every oddity gives the same document, and each is reported', () => {
  const rows = oddTable(), { source, notes } = same(rows), code = c => notes.find(n => n.code === c);
  for (const c of ['duplicate_role', 'scene_zero', 'no_scene', 'late_heading', 'second_heading', 'no_category', 'unknown_category', 'no_speaker', 'unknown_speaker', 'group_speaker', 'split_scene', 'role_in_scene', 'no_heading', 'empty_line']) assert.ok(code(c), c);
  for (const n of notes) { assert.ok(n.text.length > 10 && !n.text.includes('undefined')); assert.ok(n.count > 0); }
  // Rows are counted as in the table, whose first line holds the names of the columns.
  assert.equal(rows[code('late_heading').rows[0] - 2]['Text/Anweisung'], 'Im Garten');
  // Shared speakers are single roles, everything stands in the source.
  assert.deepEqual(source.blocks.find(b => b.text === 'Alle zusammen.').roles, ['ANNA', 'BRUNO', 'CLARA']);
  assert.equal(source.roles.some(r => r.id === 'ANNA UND BRUNO'), false);
  const texts = new Set([...source.blocks.map(b => b.text), ...source.scenes.map(s => s.title), ...source.roles.map(r => r.actor)]);
  for (const r of rows.filter(r => r.Kategorie !== 'Rolle' && r['Text/Anweisung'].trim() && !/^Szene \d/.test(r['Text/Anweisung']))) assert.ok([...texts].some(x => x.includes(r['Text/Anweisung'].trim())), r['Text/Anweisung']);
  const aside = source.scenes.find(s => s.parked);
  assert.deepEqual(source.blocks.filter(b => b.sceneId === aside.id).map(b => b.text), ['BRUNO: Eine Vorbemerkung, die nie zu sehen war.']);
});

test('scenes out of the order of their numbers and extra columns are reported', () => {
  const rows = [row('2', 'Szenenbeginn', '', 'Zuerst'), row('2', 'Schauspieler', 'ANNA', 'Eins'), row('1', 'Szenenbeginn', '', 'Danach'), row('1', 'Schauspieler', 'ANNA', 'Zwei')].map(r => ({ ...r, Notiz: 'x' }));
  const { notes, source } = same(rows);
  assert.deepEqual(notes.map(n => n.code).sort(), ['extra_columns', 'scene_order', 'unknown_speaker']);
  assert.match(notes.find(n => n.code === 'extra_columns').text, /Notiz/);
  assert.deepEqual(source.scenes.map(s => s.id), ['2', '1'], 'the working copy is in the order of the play');
});

test('any table at all gives the same document', () => {
  // A fixed sequence of random numbers, so a failure can be repeated.
  const next = random(7), pick = list => list[next(list.length)];
  const names = ['', 'ANNA', 'anna', ' BRUNO ', 'CLARA', 'ANNA UND BRUNO', 'ANNA & CLARA', 'ALLE', 'CHOR', 'Bote', 'BOTE, CLARA', 'Straße', 'STRASSE', 'constructor', '__proto__'];
  const texts = ['', 'Hallo.', 'Hallo.', ' Anna kommt. ', 'Bruno und Clara gehen ab.', 'Zeile\nZeile', 'Szene 3', 'Alle ab.'];
  const categories = ['Schauspieler', 'Schauspieler', 'Schauspieler', 'Schauspieler', 'Anweisung', 'Anweisung', 'Licht', 'Ton', 'Einspieler', 'Technik', 'Requisiten', 'Mikrofon', 'Szenenbeginn', 'Rolle', '', 'Musik', ' Schauspieler', 'constructor',
    // The import takes only the exact words, so these are lines of an unknown kind there.
    'schauspieler', 'SCHAUSPIELER', 'schauspieler ', 'anweisung', 'LICHT', 'mikrofon', 'szenenbeginn', 'SZENENBEGINN', 'rolle', 'Rolle ', '__proto__'];
  for (let i = 0; i < 400; i++) {
    let scene = 1;
    const rows = Array.from({ length: next(4) }, () => row('0', pick(['Rolle', 'Rolle', 'Rolle', 'Anweisung']), pick(names), pick(texts), pick(['', '1', 'STANDMIKRO'])));
    for (let k = next(25) + 1; k > 0; k--) {
      if (!next(5)) scene = pick([scene + 1, scene, '10.5', 'Zugabe', 1, '', '0', ' 0', '007']);
      rows.push(row(String(scene), pick(categories), pick(names), pick(texts), pick(['', '', '', '2', ' 3 '])));
    }
    same(rows);
  }
});

test('spoken text with its category written differently looks as before and can be written on', async t => {
  const rows = [...plainTable(), row('2', 'schauspieler', 'BRUNO', 'Klein.'), row('2', 'SCHAUSPIELER', 'anna und bruno', 'Groß.', '3'), row('2', 'schauspieler', 'DER BOTE', 'Fremd.')];
  const { notes, source } = same(rows), block = text => source.blocks.find(b => b.text === text);
  assert.deepEqual(['Klein.', 'Groß.', 'Fremd.'].map(x => [block(x).kind, block(x).roles]), [['dialogue', ['BRUNO']], ['dialogue', ['ANNA', 'BRUNO']], ['dialogue', []]]);
  assert.deepEqual(notes.map(n => [n.code, n.rows]), [['unknown_category', [17, 18, 19]], ['no_speaker', [19]]]);
  const { store, theater, service } = writers(t, { rows }), cue = text => { const { category, role, roles } = store.get('scripts', 'garten').cues.find(c => c.text === text); return [category, role, roles]; };
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, toScriptDocument('garten', rows));
  await takeOverScript(theater, 'admin', 'garten', service);
  assert.deepEqual(cue('Klein.'), ['unknown', 'BRUNO', ['BRUNO']]);
  // Once somebody changes it, the line is what the editor shows.
  let n = 0;
  const save = (text, set, live) => { const { source: now } = scriptSource(theater, 'sam', 'garten'), b = now.blocks.find(x => x.text === text); return saveScriptOps(theater, 'sam', 'garten', { batchId: `b${++n}`, base: now.seq, ops: [{ op: 'block.update', id: b.id, rev: b.rev, set }], live }).rejected.map(x => x.reason); };
  assert.deepEqual(save('Klein.', { text: 'Kleiner.' }, true), []);
  assert.deepEqual(cue('Kleiner.'), ['dialogue', 'BRUNO', ['BRUNO']]);
  assert.deepEqual([save('Fremd.', { text: 'Fremder.' }, true), cue('Fremd.')], [['missing_role'], ['unknown', 'DER BOTE', ['DER BOTE']]]);
});

test('if a takeover would change something, it says where', () => {
  const rows = plainTable(), imported = toScriptDocument('garten', rows), at = change => { const document = structuredClone(imported); change(document); return firstDifference(document, imported, rows); };
  const line = text => d => d.cues.find(c => c.text === text);
  assert.equal(at(() => {}), null);
  assert.equal(at(d => { line('Schon wieder?')(d).role = 'ANNA'; }), 'Szene 1, Zeile 9 der Tabelle');
  assert.equal(at(d => { d.cues.splice(d.cues.indexOf(line('Und der Korb?')(d)), 1); }), 'Szene 2, Zeile 15 der Tabelle');
  // Microphone cues are in no row of the table: the one above them is.
  const mic = imported.cues.findLastIndex(c => c.isAutoMic), above = imported.cues.slice(0, mic).findLast(c => !c.isAutoMic);
  assert.equal(at(d => { d.cues[mic].text = 'x'; }), `Szene ${above.sceneId}, bei Zeile ${rows.findIndex(r => r['Text/Anweisung'] === above.text) + 2} der Tabelle`);
  assert.equal(at(d => { d.cues.push({ ...d.cues.at(-1), id: 'x' }); }), 'am Ende des Stücks');
  assert.equal(at(d => { d.roles[1].actor = 'x'; }), 'in der Rolle BRUNO');
  assert.equal(at(d => { d.roles.pop(); }), 'in der Rolle CLARA');
  assert.equal(at(d => { d.scenes[1].title = 'x'; }), 'Szene 2');
});

test('the takeover keeps comments, casting, scenes of events and the mark, and ends the import', async t => {
  const { store, theater, action, people, service } = writers(t), rows = plainTable();
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, toScriptDocument('garten', rows));
  const document = store.get('scripts', 'garten'), line = document.cues.find(c => c.text === 'Schon wieder?');
  action({ action: 'production.save', id: 'garten', version: 1, title: 'Der Garten', casting: { ANNA: people.sam }, directorMemberIds: [people.robin] });
  action({ action: 'comment.save', productionId: 'garten', cueId: line.id, revision: document.revision, text: 'Lauter!' }, 'kim');
  const event = action({ action: 'event.save', title: 'Probe', startsAt: '2026-12-08T17:00:00Z', endsAt: '2026-12-08T19:00:00Z', productionId: 'garten', sceneIds: ['2'] }).id;
  const mark = theater.focus('robin', 'garten', { revision: document.revision, cueId: line.id });
  const before = store.get('productions', 'garten');
  await assert.rejects(takeOverScript(theater, 'sam', 'garten', service), { status: 403 });
  const answer = await takeOverScript(theater, 'admin', 'garten', service);
  assert.deepEqual(answer, { edition: 1, revision: document.revision, scenes: 2, blocks: 10, notes: [] });
  const after = store.get('scripts', 'garten');
  assert.ok(sameAsImport(after, document));
  assert.deepEqual(store.get('productions', 'garten'), { ...before, scriptSource: 'app', scriptEdition: 1 }, 'the version stays, open forms stay valid');
  assert.equal(store.all('comments')[0].cueId, line.id);
  assert.deepEqual(store.get('events', event).sceneIds, ['2']);
  const now = theater.focus('robin', 'garten');
  assert.deepEqual([now.cueId, now.cueOrdinal, now.revision], [line.id, line.ordinal, after.revision]);
  assert.ok(now.sequence > mark.sequence);
  assert.deepEqual(theater.snapshot('kim').productions.map(p => [p.id, p.scriptSource, p.scriptEdition]), [['garten', 'app', 1]]);
  // Only once, and the old service cannot overwrite it any more.
  await assert.rejects(takeOverScript(theater, 'admin', 'garten', service), { status: 409, code: 'already_taken_over' });
  assert.throws(() => theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, document), { status: 409, code: 'already_taken_over' });
  // The table itself is kept.
  const kept = store.db.prepare("SELECT data FROM script_backups WHERE kind='takeover'").all();
  assert.deepEqual(kept.map(x => JSON.parse(x.data)), [rows]);
  assert.deepEqual(store.db.prepare("SELECT action FROM audit WHERE action LIKE 'script.%' ORDER BY id").all().map(x => x.action), ['script.import', 'script.takeover']);
});

test('a table changed since the last import has to be imported and looked at first', async t => {
  const { store, theater, service } = writers(t), now = toScriptDocument('garten', plainTable());
  const old = toScriptDocument('garten', plainTable().slice(0, -1));
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, old);
  const before = store.get('productions', 'garten');
  await assert.rejects(takeOverScript(theater, 'admin', 'garten', service), { status: 409, code: 'changed_since_import' });
  assert.deepEqual(store.get('productions', 'garten'), before);
  assert.equal(store.get('scripts', 'garten').revision, old.revision);
  assert.equal(store.db.prepare('SELECT count(*) AS n FROM script_sources').get().n, 0);
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, now);
  const { notes, revision } = await takeOverScript(theater, 'admin', 'garten', service);
  assert.deepEqual([notes, revision], [[], now.revision]);
});

test('without an answer of the old service nothing changes, and nothing else depends on it', async t => {
  const { store, theater } = writers(t), document = toScriptDocument('garten', plainTable());
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, document);
  const before = store.get('productions', 'garten');
  const failing = error => ({ configured: true, getRows: async () => { throw error; } });
  await assert.rejects(takeOverScript(theater, 'admin', 'garten', failing(new ScriptServiceError('script_unavailable', 'x', 503))), { status: 503, code: 'script_unavailable' });
  await assert.rejects(takeOverScript(theater, 'admin', 'garten', { configured: true, getRows: async () => [] }), { status: 409 });
  for (const none of [undefined, null, { configured: false }, { configured: true }]) await assert.rejects(takeOverScript(theater, 'admin', 'garten', none), { status: 409, code: 'script_not_configured' });
  await assert.rejects(takeOverScript(theater, 'admin', 'nirgends', failing(new Error('never asked'))), { status: 404 });
  assert.deepEqual(store.get('productions', 'garten'), before);
  assert.equal(store.db.prepare('SELECT count(*) AS n FROM script_sources').get().n, 0);
  // The app without the old service at all.
  const api = await serve(t, { theater, scriptService: createScriptService({ baseUrl: '', cacheDir: false }) });
  assert.equal((await api('admin')('POST', '/productions/garten/script/takeover', {})).status, 409);
  assert.equal((await api('kim')('GET', '/productions/garten/script')).body.revision, document.revision);
  assert.equal((await api('admin')('GET', '/productions/garten/focus')).status, 200);
  assert.deepEqual((await api('kim')('GET', '/snapshot')).body.productions.map(p => p.scriptSource), ['legacy']);
  const created = await api('sam')('POST', '/scripts', { title: 'Neu', subtitle: '', requestId: 'a' });
  assert.equal(created.status, 200);
});

test('the rows come fresh from the service, not from its cache', async () => {
  let rows = plainTable(), asked = 0;
  // The clock stands still: both fetches may fall into the same millisecond.
  const service = createScriptService({ baseUrl: 'https://skript.example', cacheDir: false, now: () => 1766500000000, fetch: async url => { asked++; return Response.json(url.pathname.endsWith('/plays') ? [{ id: 'garten', name: 'Garten' }] : rows); } });
  await service.getScript('garten');
  rows = rows.slice(0, -1);
  assert.equal((await service.getScript('garten')).revision, toScriptDocument('garten', plainTable()).revision, 'the reader gets the cached version');
  const before = asked;
  assert.equal((await service.getRows('garten')).length, rows.length);
  assert.equal(asked, before + 1);
  assert.equal((await service.getScript('garten')).revision, toScriptDocument('garten', rows).revision, 'the next import brings what the takeover saw');
  await assert.rejects(service.getRows('../x'), { status: 404 });
});
