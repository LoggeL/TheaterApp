import { AppError, can } from './theater.mjs';

// Who gets to see the story of a play (docs/story-writer.md): its cards, and the play itself as long
// as it is a draft. A story belongs to the account that began it. Nobody else sees any of it, admins
// included, unless the owner shares single areas with them. Everything here goes by the account, not
// by the person: linking another login to that person opens nothing.
//
//   script_stories   whose story it is; an empty owner is nobody's any more
//   script_shares    what the owner shares with whom: areas, and whether they write or only read

/** The areas that can be shared, like `StoryArea` in the app. */
export const storyAreas = Object.freeze(['concept', 'notebook', 'figures', 'relations', 'wishes', 'scenes', 'strands', 'structure', 'timeline']);
const areaOfKind = Object.freeze({ concept: 'concept', page: 'notebook', figure: 'figures', relation: 'relations', scene: 'scenes', strand: 'strands', beat: 'strands', act: 'structure', event: 'timeline' });
/** Who somebody wishes for a part stands on the card of the character, but is an area of its own. */
const wishFields = Object.freeze(['people', 'guest']);
/** These say something about characters and are nothing without them. */
const needsFigures = Object.freeze(['relations', 'wishes']);

const fail = (status, message, code) => { throw new AppError(status, message, code); };
const isCard = op => op.op.startsWith('card.');

export const createStoryTables = db => db.exec(`
  CREATE TABLE IF NOT EXISTS script_stories(production_id TEXT PRIMARY KEY, owner_uid TEXT NOT NULL, created_at TEXT NOT NULL);
  CREATE TABLE IF NOT EXISTS script_shares(production_id TEXT NOT NULL, uid TEXT NOT NULL, areas TEXT NOT NULL, writes INTEGER NOT NULL, at TEXT NOT NULL, PRIMARY KEY(production_id, uid));
  CREATE INDEX IF NOT EXISTS script_shares_uid ON script_shares(uid);
`);

export const storyOwner = (s, productionId) => s.db.prepare('SELECT owner_uid FROM script_stories WHERE production_id=?').get(productionId)?.owner_uid ?? null;
export const ownsStory = (s, a, productionId) => can(a, 'author') && storyOwner(s, productionId) === a.uid;
const shareOf = (s, productionId, uid) => { const row = s.db.prepare('SELECT areas, writes FROM script_shares WHERE production_id=? AND uid=?').get(productionId, uid); return row ? { areas: JSON.parse(row.areas), writes: row.writes === 1 } : null; };

/**
 * What `a` may see of the story: `{ owner, writes, areas }`. A story nobody has begun is open to
 * every author; it belongs to whoever writes the first card.
 */
export function storyAccess(s, a, productionId) {
  const owner = storyOwner(s, productionId);
  if (can(a, 'author') && (owner === null || owner === a.uid)) return { owner: owner !== null, writes: true, areas: new Set(storyAreas) };
  const share = owner === null ? null : shareOf(s, productionId, a.uid);
  return { owner: false, writes: share?.writes === true, areas: new Set(share?.areas ?? []) };
}
/** The same for the editor, which shows only what one may write. */
export const writingAccess = (s, a, productionId) => { const access = storyAccess(s, a, productionId); return access.writes ? access : { ...access, areas: new Set() }; };
export const publicAccess = ({ owner, writes, areas }) => ({ owner, writes, areas: storyAreas.filter(x => areas.has(x)) });
const seesAll = access => access.areas.size === storyAreas.length;

/** Whether `a` sees a play nobody has published: one with a story only its owner and who writes along. */
export function seesDraft(s, a, productionId) {
  if (!can(a, 'script')) return false;
  const owner = storyOwner(s, productionId);
  return owner === null || ownsStory(s, a, productionId) || shareOf(s, productionId, a.uid)?.writes === true;
}

/** The card as somebody with this access sees it, or null. */
export function visibleCard(access, card) {
  if (!card || !access.areas.has(areaOfKind[card.kind])) return null;
  return access.areas.has('wishes') ? card : Object.fromEntries(Object.entries(card).filter(([field]) => !wishFields.includes(field)));
}

/**
 * Applied changes without what is none of the reader's business; `kindOf` knows the cards, deleted
 * ones too. Null if one cannot be told: then the device has to start again from the whole script.
 */
export function visibleOps(access, ops, kindOf) {
  if (seesAll(access)) return ops;
  if (!access.areas.size) return ops.filter(op => !isCard(op));
  const seen = [];
  for (const op of ops) {
    if (!isCard(op)) { seen.push(op); continue; }
    const kind = op.kind ?? kindOf(op.id);
    if (!kind) return null;
    if (!access.areas.has(areaOfKind[kind])) continue;
    if (op.op === 'card.insert') seen.push(visibleCard(access, op));
    else if (op.op === 'card.delete' || access.areas.has('wishes')) seen.push(op);
    else {
      const set = Object.fromEntries(Object.entries(op.set).filter(([field]) => !wishFields.includes(field)));
      if (Object.keys(set).length) seen.push({ ...op, set });
    }
  }
  return seen;
}

/**
 * Whether somebody with this access may send `op`; `known` is the card as it is or was before it was
 * deleted. An insert that brings such a card back keeps what the sender cannot see of it.
 */
export function mayWriteCard(access, op, known) {
  if (!isCard(op) || seesAll(access)) return true;
  const kinds = [known?.kind, op.op === 'card.insert' ? op.kind : undefined].filter(Boolean);
  if (!kinds.length || !kinds.every(kind => access.areas.has(areaOfKind[kind]))) return false;
  if (access.areas.has('wishes')) return true;
  if (op.op === 'card.update') return !wishFields.some(field => Object.hasOwn(op.values, field));
  if (op.op === 'card.insert') { op.values.people = known?.people ?? []; op.values.guest = known?.guest ?? ''; }
  return true;
}

/** Makes `a` the owner of a story that has none. */
export const beginStory = (s, a, productionId, at) => s.db.prepare('INSERT INTO script_stories VALUES(?,?,?) ON CONFLICT(production_id) DO NOTHING').run(productionId, a.uid, at);

/**
 * Lets every device load the script again: after a change of who sees what, the copy it has holds too
 * much or too little. Nothing is lost by it, what was not sent yet goes on top of the new copy.
 */
function startAgain(s, productionId) {
  const row = s.db.prepare('SELECT seq FROM script_sources WHERE production_id=?').get(productionId);
  if (!row) return;
  s.db.prepare('UPDATE script_sources SET seq=?, reset_seq=? WHERE production_id=?').run(row.seq + 1, row.seq + 1, productionId);
  // Nothing the ensemble could see: what was published is still up to date.
  s.db.prepare('UPDATE script_editions SET seq=? WHERE production_id=? AND seq=? AND edition=(SELECT max(edition) FROM script_editions WHERE production_id=?)').run(row.seq + 1, productionId, row.seq, productionId);
}
/** The right to be an author came or went: the account's own stories open or close with it. */
export function authorChanged(s, uid) {
  for (const row of s.db.prepare('SELECT production_id FROM script_stories WHERE owner_uid=?').all(uid)) startAgain(s, row.production_id);
}
/** What is shared with an account goes with it. Its own stories stay closed: nobody inherits them. */
export const forgetShares = (s, uid) => s.db.prepare('DELETE FROM script_shares WHERE uid=?').run(uid);
export const forgetStory = (s, productionId) => { for (const table of ['script_stories', 'script_shares']) s.db.prepare(`DELETE FROM ${table} WHERE production_id=?`).run(productionId); };
export const storiesOwned = (s, uid) => s.db.prepare('SELECT count(*) AS n FROM script_stories WHERE owner_uid=?').get(uid).n;
/** Whether taking over the login would open somebody's story. */
export const guardsStory = (s, a) => can(a, 'author') || storiesOwned(s, a.uid) > 0 || s.db.prepare('SELECT 1 FROM script_shares WHERE uid=?').get(a.uid) !== undefined;

/**
 * Stories from before they belonged to anybody (0.20.0): to whoever wrote the first card, by the
 * changes still kept. If that cannot be told, the story stays closed instead of open to all.
 */
export function assignStories(s) {
  for (const { production_id: id, head } of s.db.prepare('SELECT production_id, head FROM script_sources WHERE production_id NOT IN (SELECT production_id FROM script_stories)').all()) {
    const gone = s.db.prepare("SELECT 1 FROM script_gone WHERE production_id=? AND type='card' LIMIT 1").get(id);
    if (!JSON.parse(head).cards?.length && !gone) continue;
    const first = s.db.prepare(`SELECT person_id FROM script_batches WHERE production_id=? AND person_id IS NOT NULL AND instr(ops, '"card.insert"') ORDER BY seq LIMIT 1`).get(id);
    const owner = first && s.accounts().find(x => x.personId === first.person_id);
    s.db.prepare('INSERT INTO script_stories VALUES(?,?,?)').run(id, owner?.uid ?? '', new Date().toISOString());
    startAgain(s, id);
  }
}

// --- the routes ---

const person = (s, id) => { const m = id == null ? null : s.get('members', id); return m ? { id: m.id, name: m.name } : { id: null, name: 'Ehemaliges Mitglied' }; };
const byName = (a, b) => a.name.localeCompare(b.name, 'de');
function ownStory(theater, uid, productionId) {
  const s = theater.store, a = theater.account(uid);
  // The same answer whether there is no story or somebody else's.
  if (!ownsStory(s, a, productionId)) fail(404, 'Freigeben kann eine Story nur, wem sie gehört.', 'not_your_story');
  return a;
}
const approved = (s, x) => x.status === 'approved' && x.personId != null && s.get('members', x.personId)?.active === true;

/** With whom the owner shares what, and who there is to share with. `editor` says who can write along. */
export function storyShares(theater, uid, productionId) {
  const s = theater.store, a = ownStory(theater, uid, productionId), accounts = new Map(s.accounts().filter(x => x.uid !== a.uid && approved(s, x)).map(x => [x.uid, x]));
  return {
    people: [...accounts.values()].map(x => ({ ...person(s, x.personId), editor: can(x, 'script') })).sort(byName),
    shares: s.db.prepare('SELECT uid, areas, writes FROM script_shares WHERE production_id=?').all(productionId).filter(x => accounts.has(x.uid))
      .map(x => ({ ...person(s, accounts.get(x.uid).personId), areas: JSON.parse(x.areas), writes: x.writes === 1 })).sort(byName),
  };
}

/** Shares `areas` with a person, or with none of them nothing any more. Answers like `storyShares`. */
export function shareStory(theater, uid, productionId, { personId, areas, writes }) {
  const s = theater.store;
  ownStory(theater, uid, productionId);
  if (!Array.isArray(areas) || areas.some(x => !storyAreas.includes(x))) fail(400, 'Unbekannter Bereich der Story.');
  if (typeof writes !== 'boolean') fail(400, 'Ungültige Angabe, ob die Person mitschreibt.');
  s.transaction(() => {
    const a = ownStory(theater, uid, productionId), to = s.accounts().find(x => x.personId === personId && approved(s, x));
    if (!to || to.uid === a.uid) fail(400, 'Diese Person hat keinen freigegebenen Zugang zur App.');
    const chosen = storyAreas.filter(x => areas.includes(x)), before = shareOf(s, productionId, to.uid);
    if (chosen.some(x => needsFigures.includes(x)) && !chosen.includes('figures')) fail(400, 'Beziehungen und Wunschbesetzung lassen sich nur zusammen mit den Figuren freigeben.');
    if (writes && chosen.length && !can(to, 'script')) fail(409, 'Mitschreiben kann nur, wer Drehbücher bearbeiten darf. Lesen geht auch ohne dieses Recht.', 'not_an_editor');
    const after = chosen.length ? { areas: chosen, writes } : null;
    if (JSON.stringify(before) === JSON.stringify(after)) return;
    if (after) s.db.prepare('INSERT INTO script_shares VALUES(?,?,?,?,?) ON CONFLICT(production_id, uid) DO UPDATE SET areas=excluded.areas, writes=excluded.writes, at=excluded.at').run(productionId, to.uid, JSON.stringify(chosen), writes ? 1 : 0, new Date(+theater.clock()).toISOString());
    else s.db.prepare('DELETE FROM script_shares WHERE production_id=? AND uid=?').run(productionId, to.uid);
    if (before?.writes || after?.writes) startAgain(s, productionId);
    s.audit(uid, 'story.share', productionId);
    // Admins can look into the list of notifications, so it does not say which play.
    if (!before) theater.enqueuePush({ title: 'Story freigegeben', body: `${person(s, a.personId).name} hat dir etwas aus einem Stück freigegeben.`, data: {}, recipientPersonIds: [to.personId] });
  });
  return storyShares(theater, uid, productionId);
}

const present = (s, a, productionId) => {
  const p = s.get('productions', productionId), owner = storyOwner(s, productionId), access = storyAccess(s, a, productionId);
  if (!p || !owner || owner === a.uid || !access.areas.size) return null;
  return { p, access, head: { productionId, title: p.title, subtitle: p.subtitle ?? '', by: person(s, s.account(owner)?.personId), ...publicAccess(access) } };
};
/** The stories others share with the caller. */
export function sharedStories(theater, uid) {
  const s = theater.store, a = theater.account(uid);
  return { stories: s.db.prepare('SELECT production_id FROM script_shares WHERE uid=?').all(uid).map(x => present(s, a, x.production_id)?.head).filter(Boolean).sort((x, y) => x.title.localeCompare(y.title, 'de')) };
}
/** A shared story to read: its cards, and the names of the roles, scenes and members they speak of. */
export function sharedStory(theater, uid, productionId) {
  const s = theater.store, a = theater.account(uid), shared = present(s, a, productionId);
  if (!shared) fail(404, 'Diese Story ist nicht (mehr) für dich freigegeben.', 'not_shared');
  const { cards = [], roles = [], scenes = [] } = JSON.parse(s.db.prepare('SELECT head FROM script_sources WHERE production_id=?').get(productionId)?.head ?? '{}');
  const seen = cards.map(({ fields, ...card }) => visibleCard(shared.access, card)).filter(Boolean);
  const named = new Set(seen.flatMap(c => [...c.links ?? [], ...(c.role ? [`role:${c.role}`] : []), ...(c.scene ? [`scene:${c.scene}`] : []), ...(c.kind === 'scene' ? [c.id] : [])]));
  return {
    ...shared.head, cards: seen,
    roles: roles.filter(r => named.has(`role:${r.id}`)).map(r => ({ id: r.id, name: r.name })),
    scenes: scenes.filter(x => named.has(`scene:${x.id}`)).map(x => ({ id: x.id, number: x.number, title: x.title })),
    people: [...new Set(seen.flatMap(c => c.people ?? []))].map(id => person(s, id)).filter(x => x.id !== null),
  };
}
