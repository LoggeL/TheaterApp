// A small invented play in the form of the old table, and a theater to write in. No real script
// text belongs into this repository (docs/script-editor.md).
import assert from 'node:assert/strict';
import { Store } from '../src/store.mjs';
import { Theater } from '../src/theater.mjs';
import { createHttpServer } from '../src/http.mjs';
import { publishScript, restoreScript, saveScriptOps, scriptChanges, scriptEditions, scriptSource } from '../src/script-source.mjs';
import { storyAreas } from '../src/story-access.mjs';

export const row = (Szene, Kategorie, Charakter, text, Mikrofon = '') => ({ Szene, Kategorie, Charakter, Mikrofon, 'Text/Anweisung': text });

/** A table without oddities, as Sebastian writes them. */
export const plainTable = () => [
  row('0', 'Rolle', 'ANNA', 'Mara', '1'), row('0', 'Rolle', 'BRUNO', 'Kim', '2'), row('0', 'Rolle', 'CLARA', ''),
  row('1', 'Szenenbeginn', '', 'Im Garten'), row('1', 'Licht', '', 'Morgenlicht'),
  row('1', 'Anweisung', '', 'Anna kommt mit einer Gießkanne.'), row('1', 'Schauspieler', 'ANNA', 'Die Tomaten sind weg.'),
  row('1', 'Schauspieler', 'BRUNO', 'Schon wieder?'), row('1', 'Anweisung', '', 'Bruno geht ab.'), row('1', 'Einspieler', '', 'Vogelstimmen'),
  row('2', 'Szenenbeginn', '', 'Szene 2'), row('2', 'Schauspieler', 'CLARA', 'Ich war es nicht.'), row('2', 'Requisiten', '', 'Ein leerer Korb'),
  row('2', 'Schauspieler', 'ANNA', 'Und der Korb?'), row('2', 'Technik', '', 'Vorhang'),
];

/** A table with everything that can be odd about one. */
export const oddTable = () => [
  row('0', 'Rolle', 'Anna', 'Mara', '1'), row('0', 'Rolle', 'BRUNO', '', 'HANDMIKRO'), row('0', 'Rolle', 'CLARA', 'Lou'), row('0', 'Rolle', 'ANNA', 'Mara B.', '4'),
  row('0', 'Rolle', 'ANNA UND BRUNO', ''), row('0', 'Anweisung', 'BRUNO', 'Eine Vorbemerkung, die nie zu sehen war.'),
  row('', 'Anweisung', '', 'Der Vorhang ist zu.'),
  // A scene that does not begin with its heading.
  row('1', 'Licht', '', 'Dunkel'), row('1', 'Szenenbeginn', '', 'Im Garten', '7'), row('1', 'Schauspieler', 'ANNA UND BRUNO', 'Guten Morgen!'),
  row('1', 'Schauspieler', 'anna, bruno & clara', 'Alle zusammen.'), row('1', '', '', 'Eine Zeile ohne Kategorie'), row('1', 'Musik', '', 'Eine unbekannte Kategorie'),
  row('1', 'Schauspieler', 'ALLE', 'Hurra!'), row('1', 'Schauspieler', 'DER BOTE', 'Ein Brief für Anna.', '9'), row('1', 'Schauspieler', '', 'Wer spricht das?'),
  row('10', 'Szenenbeginn', '', 'Szene 10'), row('10', 'Schauspieler', 'CLARA', 'Psst.'), row('10', 'Schauspieler', 'CLARA', 'Psst.'), row('10', 'Schauspieler', 'CLARA', 'Psst.'),
  row('10.5', 'Szenenbeginn', 'CLARA', ''), row('10.5', 'Schauspieler', 'CLARA', '  Mit Leerzeichen  '), row('', 'Ton', '', 'Ein Knall ohne Szene'), row('10.5', 'Mikrofon', '', 'Mikro von Hand'),
  // Scene 1 goes on, and one without a heading.
  row('1', 'Anweisung', 'ANNA', 'Anna ab.'), row('1', 'Szenenbeginn', '', 'Wieder im Garten'), row('1', 'Rolle', 'DORA', 'Uli'), row('1', 'Schauspieler', 'DORA', 'Hallo?'),
  row('3', 'Schauspieler', 'BRUNO', 'Ohne Szenenbeginn'), row('3', '', '', ''), row(' 0', 'Anweisung', '', 'Fast Szene 0'),
  row('Zugabe', 'Szenenbeginn', '', 'Zugabe'), row('Zugabe', 'Schauspieler', 'ANNA', 'Zeile eins\nZeile zwei'), row('Zugabe', 'Szenenbeginn', '', 'Zweite Zugabe'),
];

/** Whole numbers below `k`, the same ones for the same seed (mulberry32, which does not soon repeat itself). */
export const random = seed => k => {
  let x = seed = (seed + 0x6d2b79f5) | 0;
  x = Math.imul(x ^ (x >>> 15), x | 1); x ^= x + Math.imul(x ^ (x >>> 7), x | 61);
  return ((x ^ (x >>> 14)) >>> 0) % k;
};

/**
 * A theater with an admin, `sam` and `robin` who may write scripts, and `kim` who may not. Its clock
 * stands still until `tick` moves it.
 */
export function writers(t, { tables = {}, productionId = 'garten', rows = plainTable() } = {}) {
  const store = new Store(); t.after(() => store.close());
  let at = Date.parse('2026-12-01T18:00:00Z'), n = 0;
  const theater = new Theater(store, { bootstrapEmail: 'admin@example.com', clock: () => new Date(at) });
  theater.session({ uid: 'admin', name: 'Alex', email: 'admin@example.com', email_verified: true });
  const action = (body, uid = 'admin') => theater.action(uid, body, `fixture-${++n}`);
  const people = {};
  for (const [uid, name, permissions] of [['sam', 'Sam', ['script']], ['robin', 'Robin', ['script']], ['kim', 'Kim', []]]) {
    people[uid] = action({ action: 'member.save', name }).id;
    theater.session({ uid, name, email: `${uid}@example.com`, email_verified: true });
    action({ action: 'account.approve', uid, personId: people[uid], version: 1, role: 'member' });
    if (permissions.length) action({ action: 'account.permissions', uid, permissions, version: 2 });
  }
  people.admin = store.account('admin').personId;
  const service = { configured: true, getRows: async id => structuredClone({ [productionId]: rows, ...tables }[id]) };
  return { store, theater, action, people, service, productionId, tick: ms => { at += ms; } };
}

/** Makes `uid` an author, on top of the rights they have. */
export const author = ({ store, action }, uid) => { const { permissions = [], version } = store.account(uid); action({ action: 'account.permissions', uid, permissions: [...new Set([...permissions, 'author'])], known: ['events', 'script', 'author'], version }); };
/**
 * Sam writes the story of the play `id`, Robin writes along everywhere. As if it had always been so:
 * giving the right would let every device start again.
 */
export function writeTogether({ store }, id) {
  const sam = store.account('sam');
  store.saveAccount({ ...sam, permissions: [...sam.permissions, 'author'] });
  store.db.prepare('INSERT INTO script_stories VALUES(?,?,?)').run(id, 'sam', '2026-12-01T18:00:00.000Z');
  store.db.prepare('INSERT INTO script_shares VALUES(?,?,?,?,?)').run(id, 'robin', JSON.stringify(storyAreas), 1, '2026-12-01T18:00:00.000Z');
}

/** An HTTP client per person: `api('sam')('GET', '/snapshot')` gives `{ status, body }`. */
export async function serve(t, options) {
  const server = createHttpServer({ verifyToken: async uid => ({ uid, email: `${uid}@example.com`, email_verified: true }), ...options });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve)); t.after(() => server.close());
  const base = `http://127.0.0.1:${server.address().port}/api/mobile/v1`;
  return uid => async (method, path, body) => {
    const response = await fetch(base + path, { method, headers: { Authorization: `Bearer ${uid}`, ...(body ? { 'Content-Type': 'application/json' } : {}) }, body: body ? JSON.stringify(body) : undefined });
    return { status: response.status, body: await response.json() };
  };
}

let n = 0;
/** Working with one play as `uid`, always from its present state unless `base` says otherwise. */
export function desk(theater, uid, id) {
  const read = () => scriptSource(theater, uid, id);
  return {
    read, id,
    block: text => read().source.blocks.find(b => b.text === text),
    save: (ops, { base = read().source.seq, live, batchId = `batch-${++n}` } = {}) => saveScriptOps(theater, uid, id, { batchId, base, ops: [ops].flat(), ...(live === undefined ? {} : { live }) }),
    publish: (note, seq = read().source.seq) => publishScript(theater, uid, id, { seq, note }),
    editions: () => scriptEditions(theater, uid, id),
    restore: (which, seq = read().source.seq) => restoreScript(theater, uid, id, { ...which, seq }),
    changes: (since, editing) => scriptChanges(theater, uid, id, { since: String(since), editing }),
  };
}

/** Another device: it knows nothing but the script it loaded and the changes as the server tells them. */
export function device(source) {
  const all = structuredClone(source), of = { role: all.roles, scene: all.scenes, note: all.notes, card: all.cards }, blocks = new Map(all.blocks.map(b => [b.id, b])), lines = new Map(all.scenes.map(x => [x.id, all.blocks.filter(b => b.sceneId === x.id).map(b => b.id)]));
  const behind = (list, id, after) => { const i = after === null ? -1 : list.indexOf(after); assert.ok(after === null || i >= 0, 'the anchor is there'); list.splice(i + 1, 0, ...[id].flat()); };
  const out = (list, id) => { const i = list.indexOf(id); assert.ok(i >= 0, 'what goes away was there'); return list.splice(i, 1)[0]; };
  const drop = ids => { for (const id of ids) out(lines.get(blocks.get(id).sceneId), id); };
  const order = () => all.scenes.map(x => x.id);
  const sort = ids => all.scenes.sort((a, b) => ids.indexOf(a.id) - ids.indexOf(b.id));
  return {
    follow({ op, ...fields }) {
      const [type, what] = op.split('.'), { after, ...entry } = fields;
      if (op === 'block.insert') { assert.ok(!blocks.has(entry.id)); blocks.set(entry.id, entry); return behind(lines.get(entry.sceneId), entry.id, after); }
      if (op === 'block.delete') { drop(entry.ids); for (const id of entry.ids) blocks.delete(id); return; }
      if (op === 'block.move') { drop(entry.ids); behind(lines.get(entry.sceneId), entry.ids, after); for (const id of entry.ids) blocks.get(id).sceneId = entry.sceneId; return; }
      if (op === 'scene.renumber') { let i = 0; for (const x of all.scenes) if (!x.parked && x.number !== String(++i)) { x.number = String(i); x.rev++; } return; }
      if (op === 'role.merge') { for (const b of blocks.values()) if (b.roles.includes(entry.from)) { b.roles = [...new Set(b.roles.map(r => r === entry.from ? entry.into : r))]; b.rev++; } return void of.role.splice(of.role.findIndex(r => r.id === entry.from), 1); }
      if (what === 'update') {
        const there = Object.assign(type === 'block' ? blocks.get(entry.id) : of[type].find(x => x.id === entry.id), entry.set, { rev: entry.rev });
        // A card goes without what is empty.
        if (type === 'card') for (const [field, value] of Object.entries(entry.set)) if (!value || value.length === 0) delete there[field];
        return;
      }
      if (what === 'insert') { of[type].push(entry); if (type !== 'scene') return; lines.set(entry.id, []); const ids = order().slice(0, -1); behind(ids, entry.id, after); return void sort(ids); }
      if (op === 'scene.move') { const ids = order(); out(ids, entry.id); behind(ids, entry.id, after); return void sort(ids); }
      if (what === 'delete') { if (type === 'scene') { for (const id of lines.get(entry.id)) blocks.delete(id); lines.delete(entry.id); } of[type].splice(of[type].findIndex(x => x.id === entry.id), 1); return; }
      assert.fail(op);
    },
    get source() { return { ...all, blocks: all.scenes.flatMap(x => lines.get(x.id).map(id => blocks.get(id))) }; },
  };
}
/** A script for comparing: roles, notes and cards stand in no particular order. */
export const sorted = ({ seq, roles, notes, cards, ...x }) => { const by = (a, b) => (a.id < b.id ? -1 : 1); return { ...x, roles: [...roles].sort(by), notes: [...notes].sort(by), cards: [...cards].sort(by) }; };
