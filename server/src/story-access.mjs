import { AppError, can } from './theater.mjs';
import { createSceneTables, dropStands, forgetReader, forgetScenes, isParked, keepStands, playOf, playsReadBy, readableScenes, readersOf, readerOf, readsScenes, setReader, sharedScenes, standOf, standsOf } from './scene-shares.mjs';
import { sharedDocument } from './script-document.mjs';

// Who gets to see the story of a play (docs/story-writer.md): its cards, and the working copy of the
// script. A story belongs to the account that began it. Nobody else sees any of it, admins included,
// unless the owner shares something with them. Everything here goes by the account, not by the person:
// linking another login to that person opens nothing.
//
//   script_stories   whose story it is; an empty owner is nobody's any more
//   script_shares    what the owner shares with whom: areas, and whether they write or only read
//   script_copies    whether the working copy is `private`: only its owner and who writes along open
//                    it, all others know the edition. In an open one others may have written after the
//                    change `since`; null if nobody can tell any more
//   script_secrets   private scripts for a production that was there before, as servers up to 0.22 know them
//
// Besides, the owner can show single scenes of the text to actors and reviewers: scene-shares.mjs.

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
  CREATE TABLE IF NOT EXISTS script_secrets(production_id TEXT PRIMARY KEY);
  CREATE TABLE IF NOT EXISTS script_copies(production_id TEXT PRIMARY KEY, private INTEGER NOT NULL, since INTEGER, begun TEXT NOT NULL);
`);
/** How somebody takes part: an actor and a reviewer read, a reviewer also remarks, a co-author writes. */
const shareModes = Object.freeze(['cast', 'review', 'write']);

export const storyOwner = (s, productionId) => s.db.prepare('SELECT owner_uid FROM script_stories WHERE production_id=?').get(productionId)?.owner_uid ?? null;
export const ownsStory = (s, a, productionId) => can(a, 'author') && storyOwner(s, productionId) === a.uid;
const shareOf = (s, productionId, uid) => { const row = s.db.prepare('SELECT areas, writes FROM script_shares WHERE production_id=? AND uid=?').get(productionId, uid); return row ? { areas: JSON.parse(row.areas), writes: row.writes === 1 } : null; };

/** All the owner shares with an account: `{ mode, areas, writes, scenes }`, or null. */
function sharedWith(s, productionId, uid) {
  const share = shareOf(s, productionId, uid), reader = readerOf(s, productionId, uid);
  if (!share && !reader) return null;
  const { areas = [], writes = false } = share ?? {};
  // Apps from before the scenes give areas without saying how: who sees some is no mere actor.
  return { mode: writes ? 'write' : areas.length ? 'review' : reader.mode, areas, writes, scenes: writes ? [] : reader?.scenes ?? [] };
}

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

const copyOf = (s, productionId) => s.db.prepare('SELECT private, since FROM script_copies WHERE production_id=?').get(productionId);
/** The working copy of a script begun at `begun`: open, until it is somebody's. */
export const keepCopy = (s, productionId, begun, { secret = false, since = 0 } = {}) => s.db.prepare('INSERT INTO script_copies VALUES(?,?,?,?) ON CONFLICT(production_id) DO UPDATE SET private=excluded.private, since=excluded.since, begun=excluded.begun').run(productionId, secret ? 1 : 0, secret ? null : since, begun);
const turnCopy = (s, productionId, since) => s.db.prepare('UPDATE script_copies SET private=?, since=? WHERE production_id=?').run(since === null ? 1 : 0, since, productionId);
/** Opens the working copy to all who edit scripts; up to `seq` nobody else has written in it. */
export const openCopy = (s, productionId, seq) => turnCopy(s, productionId, seq);
/** Whether only the owner of the story and who writes along get at the working copy of `p`, published or not. */
export const isPrivate = (s, p) => p.scriptSource === 'app' && copyOf(s, p.id)?.private !== 0;
/** Whether `a` may open and change the working copy of `p`. Before it is published, nobody else knows of it. */
export const seesScript = (s, a, p) => can(a, 'script') && (!isPrivate(s, p) || ownsStory(s, a, p.id) || shareOf(s, p.id, a.uid)?.writes === true);
/** Whether `a` works on the story: its owner, and who writes along. They hear of the remarks of reviewers. */
export const writesStory = (s, a, productionId) => ownsStory(s, a, productionId) || (can(a, 'script') && shareOf(s, productionId, a.uid)?.writes === true);
/** Whether `a` may change single lines of the edition at once, from the reader (`live`). Whoever may, but not see the script, must not learn of it from the answer of `saveScriptOps` either. */
export const mayCorrect = (s, a, p) => seesScript(s, a, p);
/** What others get to see of a private script is up to its owner alone. */
export const mayPublish = (s, a, p) => !isPrivate(s, p) || ownsStory(s, a, p.id);
/** Whether a published script is private for somebody who is gone, or no author any more: nobody can publish it. */
export function isLeft(s, p) {
  if (!p.scriptEdition || !isPrivate(s, p)) return false;
  const owner = s.account(storyOwner(s, p.id));
  return !owner || !can(owner, 'author') || !approved(s, owner);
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
  claimDrafts(s, s.account(uid));
}

/** Keeps the script to the owner of the story. */
function keepSecret(s, productionId) {
  turnCopy(s, productionId, null);
  // A server up to 0.22 goes by this one, should it have to take over again.
  s.db.prepare('INSERT INTO script_secrets VALUES(?) ON CONFLICT(production_id) DO NOTHING').run(productionId);
}
/** The people who changed anything after `since`; one who was deleted is null. Without a hash are changes the server made itself. */
const writersSince = (s, productionId, since, to = Number.MAX_SAFE_INTEGER) => s.db.prepare("SELECT DISTINCT person_id AS id FROM script_batches WHERE production_id=? AND seq>? AND seq<=? AND ops<>'[]' AND hash<>''").all(productionId, since, to).map(x => x.id);
/** The first changes are deleted some day (retention.mjs); then nobody can say any more who wrote them. */
const knowsAll = (s, productionId) => s.db.prepare('SELECT seq FROM script_sources WHERE production_id=?').get(productionId).seq === 0 || s.db.prepare('SELECT 1 FROM script_batches WHERE production_id=? AND seq=1').get(productionId) !== undefined;
/** Who began the script; null if they were deleted. */
const creatorOf = (s, productionId) => s.db.prepare('SELECT created_by FROM script_sources WHERE production_id=?').get(productionId).created_by;
/** Whether nobody but this person began the script or has changed anything in it, as far as that can be told. */
const wroteAlone = (s, productionId, personId) => [null, personId].includes(creatorOf(s, productionId)) && knowsAll(s, productionId) && writersSince(s, productionId, 0).every(id => id === personId);
/** `a`, an author, starts a script: theirs from the first word. */
export function beginSecret(s, a, productionId, at) { beginStory(s, a, productionId, at); keepSecret(s, productionId); }
/**
 * The first card in a script makes the story its author's, and with it the script, too, unless it is
 * published or somebody else began it or has written in it: nobody is locked out of their own work.
 */
export function beginWithCard(s, a, p, at) {
  if (storyOwner(s, p.id) !== null) return;
  beginStory(s, a, p.id, at);
  if (!p.scriptEdition && wroteAlone(s, p.id, a.personId)) keepSecret(s, p.id);
}
/**
 * Gives an author the drafts from before they were one: those they created, as long as nobody else
 * has written in them. Those stay open to all who may edit scripts, like before.
 */
export function claimDrafts(s, a) {
  if (!a || !can(a, 'author') || !approved(s, a)) return;
  for (const { production_id: id, created_by: by } of s.db.prepare('SELECT production_id, created_by FROM script_sources WHERE production_id NOT IN (SELECT production_id FROM script_editions)').all()) {
    const p = s.get('productions', id), owner = storyOwner(s, id);
    if (!p || isPrivate(s, p) || (owner === null ? by !== a.personId : owner !== a.uid) || !wroteAlone(s, id, a.personId)) continue;
    beginSecret(s, a, id, new Date().toISOString());
    startAgain(s, id);
  }
}
/**
 * Whether the secret of an old server locks somebody out of their own work: up to 0.22 the first card
 * of an author closed a draft also to those who had written in it before. Who came later was a co-author,
 * and it was up to the owner to end that; unless nothing was ever shared, then the script was open to
 * them during a fallback to an older version.
 */
function lockedOutBefore(s, productionId) {
  const began = s.db.prepare('SELECT created_at FROM script_stories WHERE production_id=?').get(productionId)?.created_at, shared = s.db.prepare("SELECT 1 FROM audit WHERE action='story.share' AND subject=? LIMIT 1").get(productionId);
  const writers = s.db.prepare("SELECT DISTINCT person_id AS id FROM script_batches WHERE production_id=? AND ops<>'[]' AND hash<>'' AND (? OR at<?)").all(productionId, shared ? 0 : 1, began ?? '').map(x => x.id);
  return lockedOut(s, productionId, [creatorOf(s, productionId), ...writers]).length > 0;
}
/**
 * Decides once about scripts from before `script_copies` (0.22), or begun by such a server meanwhile:
 * what was a secret by its rule stays one, unless that locks somebody out of their own work. Everything
 * else stays open to those who had it.
 */
export function decideCopies(s) {
  // Deleted there and begun again it is another script, maybe somebody else's.
  s.db.exec('DELETE FROM script_copies WHERE NOT EXISTS (SELECT 1 FROM script_sources x WHERE x.production_id=script_copies.production_id AND x.created_at=script_copies.begun)');
  for (const { production_id: id, created_at: begun } of s.db.prepare('SELECT production_id, created_at FROM script_sources WHERE production_id NOT IN (SELECT production_id FROM script_copies)').all()) {
    const p = s.get('productions', id);
    const secret = !p?.scriptEdition && (p?.scriptDraft === true ? storyOwner(s, id) !== null : s.db.prepare('SELECT 1 FROM script_secrets WHERE production_id=?').get(id) !== undefined);
    keepCopy(s, id, begun, { secret: secret && !lockedOutBefore(s, id), since: knowsAll(s, id) ? 0 : null });
  }
}
/** Before the changes from before `before` are deleted: whether somebody else wrote in an open script has to be known for longer. */
export function keepWriters(s, before) {
  for (const { production_id: id, since } of s.db.prepare('SELECT production_id, since FROM script_copies WHERE private=0 AND since IS NOT NULL').all()) {
    const { to } = s.db.prepare('SELECT max(seq) AS "to" FROM script_batches WHERE production_id=? AND seq>? AND at<?').get(id, since, before);
    if (to !== null) s.db.prepare('UPDATE script_copies SET since=? WHERE production_id=?').run(lockedOut(s, id, writersSince(s, id, since, to)).length ? null : to, id);
  }
}
/** Which of the people `ids` could not go on writing in the script if it was private. */
function lockedOut(s, productionId, ids) {
  const owner = storyOwner(s, productionId), accounts = s.accounts();
  // Whoever was deleted or may not edit scripts has nothing to lose; a suspended login comes back.
  return ids.filter(id => { const x = id === null ? null : accounts.find(x => x.personId === id); return x && x.uid !== owner && can(x, 'script') && shareOf(s, productionId, x.uid)?.writes !== true; });
}
/** What is shared with an account goes with it. Its own stories stay closed: nobody inherits them. */
export const forgetShares = (s, uid) => { s.db.prepare('DELETE FROM script_shares WHERE uid=?').run(uid); forgetReader(s, uid); };
export const forgetStory = (s, productionId) => { for (const table of ['script_stories', 'script_shares', 'script_secrets', 'script_copies']) s.db.prepare(`DELETE FROM ${table} WHERE production_id=?`).run(productionId); forgetScenes(s, productionId); };
export const storiesOwned = (s, uid) => s.db.prepare('SELECT count(*) AS n FROM script_stories WHERE owner_uid=?').get(uid).n;
/** Whether taking over the login would open somebody's story. */
export const guardsStory = (s, a) => can(a, 'author') || storiesOwned(s, a.uid) > 0 || s.db.prepare('SELECT 1 FROM script_shares WHERE uid=?').get(a.uid) !== undefined || readsScenes(s, a.uid);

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

export const person = (s, id) => { const m = id == null ? null : s.get('members', id); return m ? { id: m.id, name: m.name } : { id: null, name: 'Ehemaliges Mitglied' }; };
const byName = (a, b) => a.name.localeCompare(b.name, 'de');
function ownStory(theater, uid, productionId) {
  const s = theater.store, a = theater.account(uid);
  // The same answer whether there is no story or somebody else's.
  if (!ownsStory(s, a, productionId)) fail(404, 'Freigeben kann eine Story nur, wem sie gehört.', 'not_your_story');
  return a;
}
const approved = (s, x) => x.status === 'approved' && x.personId != null && s.get('members', x.personId)?.active === true;

/** The roles of the script a person is cast in, by the casting of the production alone. */
const playedBy = (p, play, personId) => play.roles.filter(r => Object.entries(p.casting ?? {}).some(([id, x]) => x != null && Number(x) === Number(personId) && play.roleNow(id) === r.id)).map(r => r.id);

/**
 * With whom the owner shares what, and who there is to share with: `editor` says who can write
 * along, `plays` which roles somebody is cast in. `scenes` are those kept for readers, `workingCopy`
 * says whether all who edit scripts get at what is written now; that can be changed once it is `published`.
 */
export function storyShares(theater, uid, productionId) {
  const s = theater.store, a = ownStory(theater, uid, productionId), accounts = new Map(s.accounts().filter(x => x.uid !== a.uid && approved(s, x)).map(x => [x.uid, x]));
  const p = s.get('productions', productionId), play = playOf(s, productionId), order = play.scenes.map(x => x.id);
  const uids = new Set([...s.db.prepare('SELECT uid FROM script_shares WHERE production_id=?').all(productionId).map(x => x.uid), ...readersOf(s, productionId)]);
  return {
    people: [...accounts.values()].map(x => ({ ...person(s, x.personId), editor: can(x, 'script'), plays: playedBy(p, play, x.personId) })).sort(byName),
    shares: [...uids].filter(x => accounts.has(x)).map(x => { const { mode, areas, writes, scenes } = sharedWith(s, productionId, x); return { ...person(s, accounts.get(x).personId), mode, areas, writes, scenes: order.filter(id => scenes.includes(id)) }; }).sort(byName),
    scenes: standsOf(s, productionId, play),
    workingCopy: { open: !isPrivate(s, p), published: Boolean(p.scriptEdition) },
  };
}

const texts = value => Array.isArray(value) && value.every(x => typeof x === 'string');
/** What the app wants to share with whom, one entry per person; of a wrong one nothing counts. */
function readShares(body) {
  // As apps up to 0.21.1 send it: the areas of one person, and nothing about scenes.
  if (body.people === undefined) {
    if (typeof body.writes !== 'boolean') fail(400, 'Ungültige Angabe, ob die Person mitschreibt.');
    return [{ personId: body.personId, areas: body.areas, writes: body.writes }];
  }
  if (!Array.isArray(body.people) || !body.people.length || body.people.some(x => x === null || typeof x !== 'object')) fail(400, 'Bitte mindestens eine Person auswählen.');
  if (body.people.length > peopleAtOnce) fail(413, `Freigeben lässt sich höchstens für ${peopleAtOnce} Personen auf einmal.`);
  if (new Set(body.people.map(x => x.personId)).size !== body.people.length) fail(400, 'Jede Person darf nur einmal vorkommen.');
  return body.people.map(({ personId, mode, areas, scenes }) => {
    if (!shareModes.includes(mode)) fail(400, 'Ungültige Angabe, wie die Person beteiligt ist.');
    if (!texts(scenes)) fail(400, 'Ungültige Auswahl der Szenen.');
    if (mode === 'cast' && areas?.length) fail(400, 'Schauspielern lassen sich nur Szenen freigeben, keine Bereiche der Story.');
    if (mode === 'write' && scenes.length) fail(400, 'Co-Autoren sehen den ganzen Text. Einzelne Szenen lassen sich dafür nicht auswählen.');
    return { personId, mode, areas, writes: mode === 'write', scenes: [...new Set(scenes)] };
  });
}
const peopleAtOnce = 200;

/**
 * Shares areas and scenes with one or more people, or with none of them nothing any more: all of it
 * or nothing. Answers like `storyShares`. A scene nobody had so far is kept as it is now. One that
 * others have already stays what it is for all of them, unless it is named in `release`: then all of
 * them read it as it is now, like after releaseScenes().
 */
export function shareStory(theater, uid, productionId, body) {
  const s = theater.store;
  ownStory(theater, uid, productionId);
  const wishes = readShares(body);
  for (const { areas } of wishes) if (!Array.isArray(areas) || areas.some(x => !storyAreas.includes(x))) fail(400, 'Unbekannter Bereich der Story.');
  s.transaction(() => {
    const a = ownStory(theater, uid, productionId), play = playOf(s, productionId), at = new Date(+theater.clock()).toISOString(), known = new Set(play.scenes.map(x => x.id)), had = sharedScenes(s, productionId), anew = new Set(), accounts = s.accounts();
    const news = [], release = body.release ?? [];
    let any = false, reload = false;
    for (const { personId, mode, areas, writes, scenes } of wishes) {
      const to = accounts.find(x => x.personId === personId && approved(s, x));
      if (!to || to.uid === a.uid) fail(400, 'Diese Person hat keinen freigegebenen Zugang zur App.');
      const chosen = storyAreas.filter(x => areas.includes(x)), before = sharedWith(s, productionId, to.uid), reader = readerOf(s, productionId, to.uid);
      if (chosen.some(x => needsFigures.includes(x)) && !chosen.includes('figures')) fail(400, 'Beziehungen und Wunschbesetzung lassen sich nur zusammen mit den Figuren freigeben.');
      if (writes && chosen.length && !can(to, 'script')) fail(409, 'Mitschreiben kann nur, wer Drehbücher bearbeiten darf. Lesen geht auch ohne dieses Recht.', 'not_an_editor');
      const read = writes && chosen.length ? [] : scenes ?? before?.scenes ?? [], added = read.filter(id => !before?.scenes.includes(id));
      if (read.some(id => !known.has(id))) fail(400, 'Eine der Szenen gibt es nicht mehr. Bitte lade die Freigaben neu.', 'unknown_scene');
      if (added.some(id => isParked(play, id))) fail(400, 'Eine Szene in der Ablage lässt sich nicht freigeben.', 'parked_scene');
      const share = chosen.length ? { areas: chosen, writes } : null, was = before?.areas.length ? { areas: before.areas, writes: before.writes } : null;
      const newShare = JSON.stringify(share) !== JSON.stringify(was), as = mode === 'cast' || mode === 'review' ? mode : reader?.mode ?? 'review';
      const newScenes = as !== (reader?.mode ?? as) || JSON.stringify([...read].sort()) !== JSON.stringify([...reader?.scenes ?? []].sort());
      if (!newShare && !newScenes) continue;
      any = true;
      if (newShare) {
        if (share) s.db.prepare('INSERT INTO script_shares VALUES(?,?,?,?,?) ON CONFLICT(production_id, uid) DO UPDATE SET areas=excluded.areas, writes=excluded.writes, at=excluded.at').run(productionId, to.uid, JSON.stringify(chosen), writes ? 1 : 0, at);
        else s.db.prepare('DELETE FROM script_shares WHERE production_id=? AND uid=?').run(productionId, to.uid);
        reload ||= was?.writes === true || writes;
      }
      if (newScenes) setReader(s, productionId, to.uid, { mode: as, scenes: read }, at);
      for (const id of added) if (!had.has(id)) anew.add(id);
      news.push({ to, scenes: before?.scenes.length ? [] : read, story: !before && share });
    }
    checkRelease(s, productionId, play, release);
    if (!any && !release.length) return;
    keepNow(s, productionId, play, new Set([...anew, ...release]), at, body.seq);
    dropStands(s, productionId);
    // Admins can look into the list of notifications, so it does not say which play. Of a scene that is
    // read as it was published there is nothing to tell.
    const open = new Set(readableScenes(s, productionId, [...sharedScenes(s, productionId)]).map(x => x.id));
    for (const { to, scenes, story } of news) {
      const [title, what] = scenes.some(id => open.has(id)) ? ['Szenen freigegeben', 'Szenen'] : story ? ['Story freigegeben', 'etwas'] : [];
      if (title) theater.enqueuePush({ title, body: `${person(s, a.personId).name} hat dir ${what} aus einem Stück freigegeben.`, data: {}, recipientPersonIds: [to.personId] });
    }
    if (reload) startAgain(s, productionId);
    if (any) s.audit(uid, 'story.share', productionId);
    if (release.length) s.audit(uid, 'story.release', productionId);
  });
  return storyShares(theater, uid, productionId);
}

/** Whether everybody who has the scenes `ids` can be given them as they are now. */
function checkRelease(s, productionId, play, ids) {
  if (!texts(ids)) fail(400, 'Ungültige Auswahl der Szenen.');
  const shared = sharedScenes(s, productionId);
  if (ids.some(id => !play.scenes.some(x => x.id === id))) fail(400, 'Eine der Szenen gibt es nicht mehr. Bitte lade die Freigaben neu.', 'unknown_scene');
  if (ids.some(id => isParked(play, id))) fail(400, 'Eine Szene in der Ablage lässt sich nicht freigeben.', 'parked_scene');
  if (ids.some(id => !shared.has(id))) fail(400, 'Eine der Szenen ist für niemanden freigegeben.', 'unshared_scene');
}
/** Keeps scenes as they are now. `seq` says what the author has seen of the script; apps that do not send it take what is there. */
function keepNow(s, productionId, play, ids, at, seq) {
  if (ids.size && seq !== undefined && seq !== play.seq) fail(409, 'Das Drehbuch wurde inzwischen geändert. Bitte den neuen Stand ansehen und erneut freigeben.', 'version_conflict');
  keepStands(s, productionId, play, ids, at);
}

/** Lets everybody a scene is shared with read it as it is now. Answers like `storyShares`. */
export function releaseScenes(theater, uid, productionId, { scenes, seq }) {
  const s = theater.store;
  ownStory(theater, uid, productionId);
  if (!texts(scenes) || !scenes.length) fail(400, 'Bitte mindestens eine Szene auswählen.');
  s.transaction(() => {
    ownStory(theater, uid, productionId);
    const play = playOf(s, productionId);
    checkRelease(s, productionId, play, scenes);
    keepNow(s, productionId, play, new Set(scenes), new Date(+theater.clock()).toISOString(), seq);
    s.audit(uid, 'story.release', productionId);
  });
  return storyShares(theater, uid, productionId);
}

/**
 * Opens the working copy of a published play to all who may edit scripts, or closes it again. Then
 * nobody may lose what they wrote in it meanwhile. Answers like `storyShares`.
 */
export function openWorkingCopy(theater, uid, productionId, { open }) {
  const s = theater.store;
  ownStory(theater, uid, productionId);
  if (typeof open !== 'boolean') fail(400, 'Ungültige Angabe, ob die Arbeitsfassung offen ist.');
  s.transaction(() => {
    ownStory(theater, uid, productionId);
    const p = s.get('productions', productionId), { since } = copyOf(s, productionId);
    if (!p.scriptEdition) fail(409, 'Das Stück ist noch nicht veröffentlicht.', 'not_published');
    if (open !== isPrivate(s, p)) return;
    if (!open) {
      if (since === null) fail(409, 'Ob noch jemand mitgeschrieben hat, lässt sich nicht mehr feststellen. Deshalb bleibt die Arbeitsfassung offen.', 'copy_in_use');
      const names = lockedOut(s, productionId, [...new Set([creatorOf(s, productionId), ...writersSince(s, productionId, since)])]).map(id => person(s, id).name).sort((x, y) => x.localeCompare(y, 'de'));
      if (names.length) fail(409, `${new Intl.ListFormat('de').format(names)} ${names.length === 1 ? 'hat' : 'haben'} auch daran geschrieben. Schließen geht erst, wenn ${names.length === 1 ? 'diese Person Co-Autor ist' : 'sie Co-Autoren sind'}.`, 'copy_in_use');
    }
    turnCopy(s, productionId, open ? s.db.prepare('SELECT seq FROM script_sources WHERE production_id=?').get(productionId).seq : null);
    s.audit(uid, open ? 'story.open' : 'story.close', productionId);
  });
  return storyShares(theater, uid, productionId);
}

/**
 * What somebody else shares of a play with `a`, or null. Apps from before the scenes do not ask for
 * them (`withScenes`) and get what they always got.
 */
export function present(s, a, productionId, withScenes) {
  const p = s.get('productions', productionId), owner = storyOwner(s, productionId), access = storyAccess(s, a, productionId);
  if (!p || !owner || owner === a.uid) return null;
  const shared = withScenes ? sharedWith(s, productionId, a.uid) : null, scenes = shared ? readableScenes(s, productionId, shared.scenes) : [];
  if (!access.areas.size && !scenes.length) return null;
  const head = { productionId, title: p.title, subtitle: p.subtitle ?? '', by: person(s, s.account(owner)?.personId), ...publicAccess(access) };
  return { p, access, scenes, mode: shared?.mode, head: withScenes ? { ...head, mode: shared.mode, scenes: scenes.length, updatedAt: scenes.map(x => x.at).sort().at(-1) ?? null } : head };
}
/** The stories others share with the caller. */
export function sharedStories(theater, uid, { withScenes = false } = {}) {
  const s = theater.store, a = theater.account(uid), plays = new Set([...s.db.prepare('SELECT production_id FROM script_shares WHERE uid=?').all(uid).map(x => x.production_id), ...(withScenes ? playsReadBy(s, uid) : [])]);
  return { stories: [...plays].map(id => present(s, a, id, withScenes)?.head).filter(Boolean).sort((x, y) => x.title.localeCompare(y.title, 'de')) };
}
export const notShared = () => fail(404, 'Diese Story ist nicht (mehr) für dich freigegeben.', 'not_shared');
/** A shared story to read: its cards, and the names of the roles, scenes and members they speak of. */
export function sharedStory(theater, uid, productionId, { withScenes = false } = {}) {
  const s = theater.store, a = theater.account(uid), shared = present(s, a, productionId, withScenes) ?? notShared();
  const { cards = [], roles = [], scenes = [] } = JSON.parse(s.db.prepare('SELECT head FROM script_sources WHERE production_id=?').get(productionId)?.head ?? '{}');
  const seen = cards.map(({ fields, ...card }) => visibleCard(shared.access, card)).filter(Boolean);
  const named = new Set(seen.flatMap(c => [...c.links ?? [], ...(c.role ? [`role:${c.role}`] : []), ...(c.scene ? [`scene:${c.scene}`] : []), ...(c.kind === 'scene' ? [c.id] : [])]));
  const story = {
    ...shared.head, cards: seen,
    roles: roles.filter(r => named.has(`role:${r.id}`)).map(r => ({ id: r.id, name: r.name })),
    scenes: scenes.filter(x => named.has(`scene:${x.id}`)).map(x => ({ id: x.id, number: x.number, title: x.title })),
    people: [...new Set(seen.flatMap(c => c.people ?? []))].map(id => person(s, id)).filter(x => x.id !== null),
  };
  return withScenes ? { ...story, ...sharedScript(theater, a, shared) } : story;
}
/** The scenes `a` reads as a script, which of its roles are theirs, and what they remarked on it. */
function sharedScript(theater, a, { p, scenes, mode }) {
  const s = theater.store;
  if (!scenes.length) return { myRoleIds: [], script: null, remarks: [] };
  const play = playOf(s, p.id), document = sharedDocument(p.id, scenes.map(x => ({ ...x, stand: standOf(s, p.id, x.id) })));
  const cast = new Map(Object.entries(p.casting ?? {}).filter(([, x]) => x != null).map(([id, x]) => [play.roleNow(id), Number(x)]));
  // Who plays a part is known to whoever sees the production; from a secret draft one hears of oneself.
  const open = theater.seesProduction(a, p), listed = new Map(open ? (p.roles ?? []).map(r => [r.id, r.actor ?? '']) : []);
  const roles = document.roles.map(r => {
    const now = play.roleNow(r.id), member = s.get('members', cast.get(now)), known = member && member.active !== false && (open || member.id === a.personId) ? member : null;
    return { ...r, personId: known?.id ?? null, actor: known?.name ?? (member ? '' : listed.get(now) ?? '') };
  });
  return { myRoleIds: roles.filter(r => r.personId === a.personId).map(r => r.id), script: { ...document, roles, fetchedAt: new Date(+theater.clock()).toISOString(), stale: false }, remarks: mode === 'review' ? remarksBy(s, a, p.id, scenes) : [] };
}

/** A remark as it is sent; `by` only to those who write the story. */
export const publicRemark = r => ({ id: r.id, sceneId: r.scene_id, blockId: r.block_id, quote: r.quote, text: r.text, at: r.at, done: r.done === 1 });
/** Their own remarks, as long as they can read the scene: a remark quotes from it. */
const remarksBy = (s, a, productionId, scenes) => s.db.prepare('SELECT * FROM script_remarks WHERE production_id=? AND uid=? ORDER BY at, id').all(productionId, a.uid).filter(r => scenes.some(x => x.id === r.scene_id)).map(publicRemark);
