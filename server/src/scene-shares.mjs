import { compareSceneIds } from './mobile-scripts.mjs';
import { sceneNumbers, sceneStand } from './script-document.mjs';

// Single scenes an author shows to actors and reviewers before the play is published
// (docs/story-writer.md): what is stored about them. Who may share, read and remark on what is
// decided in story-access.mjs and story-remarks.mjs.
//
//   script_readers        who reads which scenes; `mode` is `cast` or `review`
//   script_stands         a scene as its author released it last: that is what everybody it is shared
//                         with reads, never the working copy
//   script_remarks        what reviewers wrote; an empty `uid` is a login that was deleted
//   script_remark_counts  goes up with every change to a remark, so open editors know of it
//
// What somebody shares of the story, and with whom they write, stays in `script_shares` as it was:
// a server from before (0.21.1) goes on with this database and knows nothing of the scenes.

export const createSceneTables = db => db.exec(`
  CREATE TABLE IF NOT EXISTS script_readers(production_id TEXT NOT NULL, uid TEXT NOT NULL, mode TEXT NOT NULL, scenes TEXT NOT NULL, at TEXT NOT NULL, PRIMARY KEY(production_id, uid));
  CREATE INDEX IF NOT EXISTS script_readers_uid ON script_readers(uid);
  CREATE TABLE IF NOT EXISTS script_stands(production_id TEXT NOT NULL, scene_id TEXT NOT NULL, at TEXT NOT NULL, stand TEXT NOT NULL, PRIMARY KEY(production_id, scene_id));
  CREATE TABLE IF NOT EXISTS script_remarks(production_id TEXT NOT NULL, id TEXT NOT NULL, uid TEXT NOT NULL, person_id INTEGER, scene_id TEXT NOT NULL, block_id TEXT, quote TEXT NOT NULL, text TEXT NOT NULL, at TEXT NOT NULL, done INTEGER NOT NULL, PRIMARY KEY(production_id, id));
  CREATE TABLE IF NOT EXISTS script_remark_counts(production_id TEXT PRIMARY KEY, n INTEGER NOT NULL);
`);
const tables = ['script_readers', 'script_stands', 'script_remarks', 'script_remark_counts'];

// --- the play as it is now ---

/** The working copy without its lines, the scenes in playing order: `{ seq, scenes, roles, numbers, … }`, or null. */
export function playOf(s, productionId) {
  const row = s.db.prepare('SELECT seq, head FROM script_sources WHERE production_id=?').get(productionId);
  if (!row) return null;
  const { scenes, roles, merged = [], byNumber } = JSON.parse(row.head), into = new Map(merged), known = new Set(roles.map(r => r.id));
  return {
    seq: row.seq, scenes: byNumber ? [...scenes].sort((a, b) => compareSceneIds(a.legacy?.part ?? a.id, b.legacy?.part ?? b.id)) : scenes, roles, numbers: sceneNumbers({ scenes }),
    /** The role `id` is now, after it was merged into another; undefined if it is gone. */
    roleNow(id) { for (const seen = new Set(); id !== undefined && !seen.has(id); id = into.get(id)) { if (known.has(id)) return id; seen.add(id); } return undefined; },
  };
}
export const isParked = (play, id) => play.scenes.find(x => x.id === id)?.parked === true;
const standNow = (s, productionId, play, id) => sceneStand({ ...play, blocks: JSON.parse(s.db.prepare('SELECT blocks FROM script_scenes WHERE production_id=? AND scene_id=?').get(productionId, id)?.blocks ?? '[]') }, id);

// --- who reads which scenes ---

export const readerOf = (s, productionId, uid) => { const row = s.db.prepare('SELECT mode, scenes FROM script_readers WHERE production_id=? AND uid=?').get(productionId, uid); return row ? { mode: row.mode, scenes: JSON.parse(row.scenes) } : null; };
export const readersOf = (s, productionId) => s.db.prepare('SELECT uid FROM script_readers WHERE production_id=?').all(productionId).map(x => x.uid);
export const playsReadBy = (s, uid) => s.db.prepare('SELECT production_id FROM script_readers WHERE uid=?').all(uid).map(x => x.production_id);
/** Lets `uid` read these scenes; none is nothing any more. */
export function setReader(s, productionId, uid, { mode, scenes }, at) {
  if (scenes.length) s.db.prepare('INSERT INTO script_readers VALUES(?,?,?,?,?) ON CONFLICT(production_id, uid) DO UPDATE SET mode=excluded.mode, scenes=excluded.scenes, at=excluded.at').run(productionId, uid, mode, JSON.stringify(scenes), at);
  else s.db.prepare('DELETE FROM script_readers WHERE production_id=? AND uid=?').run(productionId, uid);
}
export const sharedScenes = (s, productionId) => new Set(s.db.prepare('SELECT scenes FROM script_readers WHERE production_id=?').all(productionId).flatMap(x => JSON.parse(x.scenes)));

// --- what they read ---

/** Keeps the scenes `ids` as they are now for everybody they are shared with. */
export function keepStands(s, productionId, play, ids, at) {
  const put = s.db.prepare('INSERT INTO script_stands VALUES(?,?,?,?) ON CONFLICT(production_id, scene_id) DO UPDATE SET at=excluded.at, stand=excluded.stand');
  for (const id of ids) put.run(productionId, id, at, JSON.stringify(standNow(s, productionId, play, id)));
}
const hasStand = (s, productionId, id) => s.db.prepare('SELECT 1 FROM script_stands WHERE production_id=? AND scene_id=?').get(productionId, id) !== undefined;
/** Shared with nobody any more, a scene begins anew the next time. */
export function dropStands(s, productionId) {
  const shared = sharedScenes(s, productionId);
  for (const { scene_id: id } of s.db.prepare('SELECT scene_id FROM script_stands WHERE production_id=?').all(productionId)) if (!shared.has(id)) s.db.prepare('DELETE FROM script_stands WHERE production_id=? AND scene_id=?').run(productionId, id);
}
/** For the owner: which scenes are kept since when, and whether what is read in them is different by now. */
export const standsOf = (s, productionId, play) => {
  const kept = new Map(s.db.prepare('SELECT scene_id, at, stand FROM script_stands WHERE production_id=?').all(productionId).map(x => [x.scene_id, x]));
  // One that was put aside cannot be released, so there is nothing to say about it.
  return play.scenes.filter(x => kept.has(x.id)).map(({ id }) => ({ id, at: kept.get(id).at, changed: !isParked(play, id) && JSON.stringify(standNow(s, productionId, play, id)) !== kept.get(id).stand }));
};
/** Those of the scenes `ids` somebody can read now, in playing order: `[{ id, number, at }]`. */
export function readableScenes(s, productionId, ids) {
  if (!ids.length) return [];
  const play = playOf(s, productionId), at = new Map(s.db.prepare('SELECT scene_id, at FROM script_stands WHERE production_id=?').all(productionId).map(x => [x.scene_id, x.at]));
  return play ? play.scenes.filter(x => x.parked !== true && ids.includes(x.id) && at.has(x.id)).map(x => ({ id: x.id, number: play.numbers.get(x.id), at: at.get(x.id) })) : [];
}
export const standOf = (s, productionId, id) => JSON.parse(s.db.prepare('SELECT stand FROM script_stands WHERE production_id=? AND scene_id=?').get(productionId, id).stand);
/** Whether a login opens a scene nobody else gets to see. */
export const readsScenes = (s, uid) => playsReadBy(s, uid).some(id => readerOf(s, id, uid).scenes.some(scene => hasStand(s, id, scene)));

// --- remarks ---

/** How often remarks on a play were changed. */
export const remarkCount = (s, productionId) => s.db.prepare('SELECT n FROM script_remark_counts WHERE production_id=?').get(productionId)?.n ?? 0;
export const remarksChanged = (s, productionId) => s.db.prepare('INSERT INTO script_remark_counts VALUES(?,1) ON CONFLICT(production_id) DO UPDATE SET n=n+1').run(productionId);

// --- cleaning up ---

/** A scene left the play, with it goes who may read it. Remarks on it stay with the author. */
export function forgetScene(s, productionId, sceneId) {
  s.db.prepare('DELETE FROM script_stands WHERE production_id=? AND scene_id=?').run(productionId, sceneId);
  for (const row of s.db.prepare('SELECT * FROM script_readers WHERE production_id=?').all(productionId)) {
    const scenes = JSON.parse(row.scenes), left = scenes.filter(id => id !== sceneId);
    if (left.length !== scenes.length) setReader(s, productionId, row.uid, { mode: row.mode, scenes: left }, row.at);
  }
}
/** Published, the play is read as an edition; who had which scenes stays chosen for the next time. */
export const forgetStands = (s, productionId) => s.db.prepare('DELETE FROM script_stands WHERE production_id=?').run(productionId);
export const forgetScenes = (s, productionId) => { for (const table of tables) s.db.prepare(`DELETE FROM ${table} WHERE production_id=?`).run(productionId); };
/** A login was deleted: it reads nothing any more, and nobody who gets it again finds the remarks. */
export function forgetReader(s, uid) {
  const plays = playsReadBy(s, uid);
  s.db.prepare('DELETE FROM script_readers WHERE uid=?').run(uid);
  s.db.prepare("UPDATE script_remarks SET uid='' WHERE uid=?").run(uid);
  for (const id of plays) dropStands(s, id);
}
/** A person was deleted: what they wrote stays, without their name. */
export function forgetRemarkAuthor(s, personId) {
  const plays = s.db.prepare('SELECT DISTINCT production_id FROM script_remarks WHERE person_id=?').all(personId);
  s.db.prepare("UPDATE script_remarks SET person_id=NULL, uid='' WHERE person_id=?").run(personId);
  for (const { production_id: id } of plays) remarksChanged(s, id);
}
/**
 * A server from before the scenes may have gone on with this database for a while: what it deleted,
 * published or gave the right to write in is made up for here, before anybody reads.
 */
export function tidyScenes(s) {
  const all = table => s.db.prepare(`SELECT DISTINCT production_id FROM ${table}`).all().map(x => x.production_id);
  for (const id of new Set(tables.flatMap(all))) {
    const play = playOf(s, id), began = s.db.prepare('SELECT created_at FROM script_stories WHERE production_id=?').get(id)?.created_at;
    if (!play || !began) { forgetScenes(s, id); continue; }
    // Deleted and begun again, it is another play, maybe somebody else's.
    for (const table of ['script_readers', 'script_stands', 'script_remarks']) s.db.prepare(`DELETE FROM ${table} WHERE production_id=? AND at<?`).run(id, began);
    s.db.prepare('DELETE FROM script_readers WHERE production_id=? AND uid IN (SELECT uid FROM script_shares WHERE production_id=? AND writes=1)').run(id, id);
    const there = new Set(play.scenes.map(x => x.id)), kept = s.db.prepare('SELECT scene_id FROM script_stands WHERE production_id=?').all(id).map(x => x.scene_id);
    for (const scene of new Set([...sharedScenes(s, id), ...kept])) if (!there.has(scene)) forgetScene(s, id, scene);
    s.db.prepare('DELETE FROM script_stands WHERE production_id=? AND at < (SELECT max(at) FROM script_editions WHERE production_id=?)').run(id, id);
    dropStands(s, id);
  }
  for (const { uid } of s.db.prepare("SELECT uid FROM script_readers UNION SELECT uid FROM script_remarks WHERE uid<>''").all()) if (!s.account(uid)) forgetReader(s, uid);
  for (const { person_id: id } of s.db.prepare('SELECT DISTINCT person_id FROM script_remarks WHERE person_id IS NOT NULL').all()) if (!s.get('members', id)) forgetRemarkAuthor(s, id);
}
