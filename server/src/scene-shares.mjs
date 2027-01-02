import { compareSceneIds } from './mobile-scripts.mjs';
import { sceneNumbers, sceneStand } from './script-document.mjs';

// The scenes an author lets others read before the play is published (docs/story-writer.md): what is
// stored about them. Who may share, read and remark on what is decided in story-access.mjs and
// story-remarks.mjs.
//
//   script_shown          who reads a scene: `review` for the reviewers of the play, `all` for everybody
//                         with an account; one that is not in here is the author's alone
//   script_reviewers      who is a reviewer of which play
//   script_stands         a scene as its author released it last: that is what everybody reads, never
//                         the working copy
//   script_remarks        what reviewers wrote; an empty `uid` is a login that was deleted
//   script_remark_counts  goes up with every change to a remark, so open editors know of it

export const createSceneTables = db => db.exec(`
  CREATE TABLE IF NOT EXISTS script_shown(production_id TEXT NOT NULL, scene_id TEXT NOT NULL, readers TEXT NOT NULL, at TEXT NOT NULL, PRIMARY KEY(production_id, scene_id));
  CREATE TABLE IF NOT EXISTS script_reviewers(production_id TEXT NOT NULL, uid TEXT NOT NULL, at TEXT NOT NULL, PRIMARY KEY(production_id, uid));
  CREATE INDEX IF NOT EXISTS script_reviewers_uid ON script_reviewers(uid);
  CREATE TABLE IF NOT EXISTS script_stands(production_id TEXT NOT NULL, scene_id TEXT NOT NULL, at TEXT NOT NULL, stand TEXT NOT NULL, PRIMARY KEY(production_id, scene_id));
  CREATE TABLE IF NOT EXISTS script_remarks(production_id TEXT NOT NULL, id TEXT NOT NULL, uid TEXT NOT NULL, person_id INTEGER, scene_id TEXT NOT NULL, block_id TEXT, quote TEXT NOT NULL, text TEXT NOT NULL, at TEXT NOT NULL, done INTEGER NOT NULL, PRIMARY KEY(production_id, id));
  CREATE TABLE IF NOT EXISTS script_remark_counts(production_id TEXT PRIMARY KEY, n INTEGER NOT NULL);
`);
const dated = ['script_shown', 'script_reviewers', 'script_stands', 'script_remarks'], tables = [...dated, 'script_remark_counts'];
/** Who can read a scene, besides its author. */
export const sceneReaders = Object.freeze(['review', 'all']);

// --- the play as it is now ---

/** The working copy without its lines, the scenes in playing order: `{ seq, scenes, roles, numbers, … }`, or null. */
export function playOf(s, productionId) {
  const row = s.db.prepare('SELECT seq, head FROM script_sources WHERE production_id=?').get(productionId);
  if (!row) return null;
  const { scenes, roles, merged = [], byNumber, formerCasting = {} } = JSON.parse(row.head), into = new Map(merged), known = new Set(roles.map(r => r.id));
  return {
    seq: row.seq, scenes: byNumber ? [...scenes].sort((a, b) => compareSceneIds(a.legacy?.part ?? a.id, b.legacy?.part ?? b.id)) : scenes, roles, numbers: sceneNumbers({ scenes }), formerCasting,
    /** The role `id` is now, after it was merged into another; undefined if it is gone. */
    roleNow(id) { for (const seen = new Set(); id !== undefined && !seen.has(id); id = into.get(id)) { if (known.has(id)) return id; seen.add(id); } return undefined; },
  };
}
export const isParked = (play, id) => play.scenes.find(x => x.id === id)?.parked === true;
const standNow = (s, productionId, play, id) => sceneStand({ ...play, blocks: JSON.parse(s.db.prepare('SELECT blocks FROM script_scenes WHERE production_id=? AND scene_id=?').get(productionId, id)?.blocks ?? '[]') }, id);

// --- who reads which scenes ---

export const isReviewer = (s, productionId, uid) => s.db.prepare('SELECT 1 FROM script_reviewers WHERE production_id=? AND uid=?').get(productionId, uid) !== undefined;
export const reviewersOf = (s, productionId) => s.db.prepare('SELECT uid FROM script_reviewers WHERE production_id=?').all(productionId).map(x => x.uid);
/** Makes `uid` a reviewer of the play, or no longer one. */
export function setReviewer(s, productionId, uid, reviews, at) {
  if (reviews) s.db.prepare('INSERT INTO script_reviewers VALUES(?,?,?) ON CONFLICT(production_id, uid) DO NOTHING').run(productionId, uid, at);
  else s.db.prepare('DELETE FROM script_reviewers WHERE production_id=? AND uid=?').run(productionId, uid);
}
/** The scenes somebody besides the author may read, with who that is: `Map { s1 => 'review' }`. */
export const shownScenes = (s, productionId) => new Map(s.db.prepare('SELECT scene_id, readers FROM script_shown WHERE production_id=?').all(productionId).map(x => [x.scene_id, x.readers]));
/** Lets these people read a scene; with null it is the author's alone again and begins anew the next time. */
export function showScene(s, productionId, sceneId, readers, at) {
  if (readers) s.db.prepare('INSERT INTO script_shown VALUES(?,?,?,?) ON CONFLICT(production_id, scene_id) DO UPDATE SET readers=excluded.readers, at=excluded.at').run(productionId, sceneId, readers, at);
  else forgetScene(s, productionId, sceneId);
}
/** The plays with scenes `uid` may read, as a reviewer or like everybody. */
export const playsReadBy = (s, uid) => s.db.prepare("SELECT DISTINCT production_id FROM script_shown WHERE readers='all' OR production_id IN (SELECT production_id FROM script_reviewers WHERE uid=?)").all(uid).map(x => x.production_id);

// --- what they read ---

/** Keeps the scenes `ids` as they are now for everybody who reads them. One that reads the same stays of its day. */
export function keepStands(s, productionId, play, ids, at) {
  const put = s.db.prepare('INSERT INTO script_stands VALUES(?,?,?,?) ON CONFLICT(production_id, scene_id) DO UPDATE SET at=excluded.at, stand=excluded.stand WHERE stand<>excluded.stand');
  for (const id of ids) put.run(productionId, id, at, JSON.stringify(standNow(s, productionId, play, id)));
}
/**
 * For the owner: who reads which scenes, `at` since when they are as they are read, and whether that is
 * different by now (`changed`). Without `at` a scene reads as it was published.
 */
export const shownTo = (s, productionId, play) => {
  const shown = shownScenes(s, productionId), kept = new Map(s.db.prepare('SELECT scene_id, at, stand FROM script_stands WHERE production_id=?').all(productionId).map(x => [x.scene_id, x]));
  const lastRow = s.db.prepare('SELECT seq, source, published FROM script_editions WHERE production_id=? ORDER BY edition DESC LIMIT 1').get(productionId);
  const lastSource = lastRow ? JSON.parse(lastRow.source) : null;
  const isPartial = lastRow ? (lastRow.seq === 0 || JSON.parse(lastRow.published).partial === true) : false;
  const publishedIds = new Set((lastSource?.scenes ?? []).filter(x => x.parked !== true).map(x => x.id));
  return play.scenes.filter(x => shown.has(x.id)).map(({ id }) => {
    const stand = kept.get(id), inEdition = publishedIds.has(id);
    // One that was put aside cannot be released, so there is nothing to say about it.
    const changed = !isParked(play, id) && (stand !== undefined
      ? JSON.stringify(standNow(s, productionId, play, id)) !== stand.stand
      : inEdition && JSON.stringify(standNow(s, productionId, play, id)) !== JSON.stringify(sceneStand(lastSource, id)));
    return { id, readers: shown.get(id), at: stand?.at ?? null, changed, ...(lastRow && (isPartial || !inEdition) ? { published: inEdition } : {}) };
  });
};
/** Those of the scenes `ids` somebody can read now, in playing order: `[{ id, number, at }]`. */
export function readableScenes(s, productionId, ids) {
  if (!ids.length) return [];
  const play = playOf(s, productionId), at = new Map(s.db.prepare('SELECT scene_id, at FROM script_stands WHERE production_id=?').all(productionId).map(x => [x.scene_id, x.at]));
  return play ? play.scenes.filter(x => x.parked !== true && ids.includes(x.id) && at.has(x.id)).map(x => ({ id: x.id, number: play.numbers.get(x.id), at: at.get(x.id) })) : [];
}
export const standOf = (s, productionId, id) => JSON.parse(s.db.prepare('SELECT stand FROM script_stands WHERE production_id=? AND scene_id=?').get(productionId, id).stand);
/** Whether a login opens scenes as a reviewer. */
export const readsScenes = (s, uid) => s.db.prepare('SELECT 1 FROM script_reviewers r JOIN script_stands x ON x.production_id=r.production_id WHERE r.uid=? LIMIT 1').get(uid) !== undefined;

// --- remarks ---

/** How often remarks on a play were changed. */
export const remarkCount = (s, productionId) => s.db.prepare('SELECT n FROM script_remark_counts WHERE production_id=?').get(productionId)?.n ?? 0;
export const remarksChanged = (s, productionId) => s.db.prepare('INSERT INTO script_remark_counts VALUES(?,1) ON CONFLICT(production_id) DO UPDATE SET n=n+1').run(productionId);

// --- cleaning up ---

/** A scene left the play or is the author's alone again. Remarks on it stay with the author. */
export function forgetScene(s, productionId, sceneId) {
  for (const table of ['script_stands', 'script_shown']) s.db.prepare(`DELETE FROM ${table} WHERE production_id=? AND scene_id=?`).run(productionId, sceneId);
}
/** Published, those scenes are read as the edition; who reads which scenes stays chosen for the next time. */
export function forgetStands(s, productionId, sceneIds = null) {
  if (sceneIds === null) { s.db.prepare('DELETE FROM script_stands WHERE production_id=?').run(productionId); return; }
  const del = s.db.prepare('DELETE FROM script_stands WHERE production_id=? AND scene_id=?');
  for (const id of sceneIds) del.run(productionId, id);
}
export const forgetScenes = (s, productionId) => { for (const table of tables) s.db.prepare(`DELETE FROM ${table} WHERE production_id=?`).run(productionId); };
/** A login was deleted: it is no reviewer any more, and nobody who gets it again finds the remarks. */
export function forgetReviewer(s, uid) {
  s.db.prepare('DELETE FROM script_reviewers WHERE uid=?').run(uid);
  s.db.prepare("UPDATE script_remarks SET uid='' WHERE uid=?").run(uid);
}
/** A person was deleted: what they wrote stays, without their name. */
export function forgetRemarkAuthor(s, personId) {
  const plays = s.db.prepare('SELECT DISTINCT production_id FROM script_remarks WHERE person_id=?').all(personId);
  s.db.prepare("UPDATE script_remarks SET person_id=NULL, uid='' WHERE person_id=?").run(personId);
  for (const { production_id: id } of plays) remarksChanged(s, id);
}
/**
 * A server from before the scenes may have gone on with this database for a while: what it deleted or
 * published is made up for here, before anybody reads.
 */
export function tidyScenes(s) {
  const all = table => s.db.prepare(`SELECT DISTINCT production_id FROM ${table}`).all().map(x => x.production_id);
  for (const id of new Set(tables.flatMap(all))) {
    const play = playOf(s, id), began = s.db.prepare('SELECT created_at FROM script_stories WHERE production_id=?').get(id)?.created_at;
    if (!play || !began) { forgetScenes(s, id); continue; }
    // Deleted and begun again, it is another play, maybe somebody else's.
    for (const table of dated) s.db.prepare(`DELETE FROM ${table} WHERE production_id=? AND at<?`).run(id, began);
    const there = new Set(play.scenes.map(x => x.id)), shown = shownScenes(s, id), kept = s.db.prepare('SELECT scene_id FROM script_stands WHERE production_id=?').all(id).map(x => x.scene_id);
    for (const scene of new Set([...shown.keys(), ...kept])) if (!there.has(scene) || !shown.has(scene)) forgetScene(s, id, scene);
    const last = s.db.prepare('SELECT seq, at, published FROM script_editions WHERE production_id=? ORDER BY edition DESC LIMIT 1').get(id);
    const partial = last ? (last.seq === 0 || JSON.parse(last.published).partial === true) : false;
    if (last && !partial) s.db.prepare('DELETE FROM script_stands WHERE production_id=? AND at<?').run(id, last.at);
  }
  for (const { uid } of s.db.prepare("SELECT uid FROM script_reviewers UNION SELECT uid FROM script_remarks WHERE uid<>''").all()) if (!s.account(uid)) forgetReviewer(s, uid);
  for (const { person_id: id } of s.db.prepare('SELECT DISTINCT person_id FROM script_remarks WHERE person_id IS NOT NULL').all()) if (!s.get('members', id)) forgetRemarkAuthor(s, id);
}
