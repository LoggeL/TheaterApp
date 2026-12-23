// A small invented play in the form of the old table, and a theater to write in. No real script
// text belongs into this repository (docs/script-editor.md).
import { Store } from '../src/store.mjs';
import { Theater } from '../src/theater.mjs';
import { createHttpServer } from '../src/http.mjs';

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
