import { AppError, can } from './theater.mjs';
import { forgetScenes, isParked, isReviewer, keepStands, playOf, playsReadBy, readableScenes, readsScenes, reviewersOf, sceneReaders, setReviewer, showScene, shownScenes, shownTo, standOf } from './scene-shares.mjs';
import { sharedDocument } from './script-document.mjs';
import { forgetAiRuns } from './story-ai-store.mjs';

// Who gets to see what of a play that is being written (docs/story-writer.md). A story belongs to the
// account that began it: its cards, and the working copy of the script. Nobody else sees any of it or
// writes in it, admins included. All the owner can do is let others read scenes: reviewers they name,
// who also remark on them, or everybody with an account (scene-shares.mjs). Everything here goes by the
// account, not by the person: linking another login to that person opens nothing.
//
//   script_stories   whose story it is; an empty owner is nobody's any more
//   script_copies    whether the working copy is `private`: only its owner opens it, all others know the
//                    edition. An open one is written by all who may edit scripts
//   script_secrets   private scripts for a production that was there before, as servers up to 0.22 know them

/** The pages of a story as apps know them: somebody has all of them or none (`StoryArea` in the app). */
const storyAreas = Object.freeze(['concept', 'notebook', 'figures', 'relations', 'wishes', 'scenes', 'strands', 'structure', 'timeline']);

const fail = (status, message, code) => { throw new AppError(status, message, code); };
const isCard = op => op.op.startsWith('card.');

export const createStoryTables = db => db.exec(`
  CREATE TABLE IF NOT EXISTS script_stories(production_id TEXT PRIMARY KEY, owner_uid TEXT NOT NULL, created_at TEXT NOT NULL);
  CREATE TABLE IF NOT EXISTS script_secrets(production_id TEXT PRIMARY KEY);
  CREATE TABLE IF NOT EXISTS script_copies(production_id TEXT PRIMARY KEY, private INTEGER NOT NULL, begun TEXT NOT NULL);
`);

export const storyOwner = (s, productionId) => s.db.prepare('SELECT owner_uid FROM script_stories WHERE production_id=?').get(productionId)?.owner_uid ?? null;
export const ownsStory = (s, a, productionId) => can(a, 'author') && storyOwner(s, productionId) === a.uid;

/**
 * What `a` sees of the story: `{ owner, whole }`, all of its cards or none. A story nobody has begun
 * is open to every author; it belongs to whoever writes the first card.
 */
export function storyAccess(s, a, productionId) {
  const owner = storyOwner(s, productionId);
  return { owner: ownsStory(s, a, productionId), whole: can(a, 'author') && (owner === null || owner === a.uid) };
}
/** The same for apps: those up to 0.21.1 ask for each page of the story, and whether somebody writes. */
export const publicAccess = ({ owner, whole }) => ({ owner, writes: whole, areas: whole ? storyAreas : [] });

const copyOf = (s, productionId) => s.db.prepare('SELECT private FROM script_copies WHERE production_id=?').get(productionId);
/** The working copy of a script begun at `begun`: open, until it is somebody's. */
export const keepCopy = (s, productionId, begun, { secret = false } = {}) => s.db.prepare('INSERT INTO script_copies(production_id, private, begun) VALUES(?,?,?) ON CONFLICT(production_id) DO UPDATE SET private=excluded.private, begun=excluded.begun').run(productionId, secret ? 1 : 0, begun);
/** Opens the working copy to all who edit scripts. */
export const openCopy = (s, productionId) => s.db.prepare('UPDATE script_copies SET private=0 WHERE production_id=?').run(productionId);
/** Whether only the owner of the story gets at the working copy of `p`, published or not. */
export const isPrivate = (s, p) => p.scriptSource === 'app' && copyOf(s, p.id)?.private !== 0;
/** Whether `a` may open, change and publish the working copy of `p`. Before that, nobody else knows of it. */
export const seesScript = (s, a, p) => can(a, 'script') && (!isPrivate(s, p) || ownsStory(s, a, p.id));
/** Whether a published script is private for somebody who is gone, or no author any more: nobody can publish it. */
export function isLeft(s, p) {
  if (!p.scriptEdition || !isPrivate(s, p)) return false;
  const owner = s.account(storyOwner(s, p.id));
  return !owner || !can(owner, 'author') || !approved(s, owner);
}

/** The card for somebody with this access, or null. */
export const visibleCard = (access, card) => access.whole ? card : null;
/** Applied changes without what is none of the reader's business. */
export const visibleOps = (access, ops) => access.whole ? ops : ops.filter(op => !isCard(op));
/** Whether somebody with this access may send `op`. */
export const mayWriteCard = (access, op) => access.whole || !isCard(op);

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
  s.db.prepare('UPDATE script_copies SET private=1 WHERE production_id=?').run(productionId);
  // A server up to 0.22 goes by this one, should it have to take over again.
  s.db.prepare('INSERT INTO script_secrets VALUES(?) ON CONFLICT(production_id) DO NOTHING').run(productionId);
}
/** The people who changed anything; one who was deleted is null. Without a hash are changes the server made itself. */
const writersOf = (s, productionId) => s.db.prepare("SELECT DISTINCT person_id AS id FROM script_batches WHERE production_id=? AND ops<>'[]' AND hash<>''").all(productionId).map(x => x.id);
/** The first changes are deleted some day (retention.mjs); then nobody can say any more who wrote them. */
const knowsAll = (s, productionId) => s.db.prepare('SELECT seq FROM script_sources WHERE production_id=?').get(productionId).seq === 0 || s.db.prepare('SELECT 1 FROM script_batches WHERE production_id=? AND seq=1').get(productionId) !== undefined;
/** Who began the script; null if they were deleted. */
const creatorOf = (s, productionId) => s.db.prepare('SELECT created_by FROM script_sources WHERE production_id=?').get(productionId).created_by;
/** Whether nobody but this person began the script or has changed anything in it, as far as that can be told. */
const wroteAlone = (s, productionId, personId) => [null, personId].includes(creatorOf(s, productionId)) && knowsAll(s, productionId) && writersOf(s, productionId).every(id => id === personId);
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
 * of an author closed a draft also to those who had written in it before. Who came later was a
 * co-author (`wrote`), and it was up to the owner to end that; unless nothing was ever shared, then the
 * script was open to them during a fallback to an older version.
 */
function locksOut(s, productionId, wrote) {
  const began = s.db.prepare('SELECT created_at FROM script_stories WHERE production_id=?').get(productionId)?.created_at, shared = s.db.prepare("SELECT 1 FROM audit WHERE action='story.share' AND subject=? LIMIT 1").get(productionId);
  const writers = s.db.prepare("SELECT DISTINCT person_id AS id FROM script_batches WHERE production_id=? AND ops<>'[]' AND hash<>'' AND (? OR at<?)").all(productionId, shared ? 0 : 1, began ?? '').map(x => x.id);
  const owner = storyOwner(s, productionId), accounts = s.accounts();
  // Whoever was deleted or may not edit scripts has nothing to lose; a suspended login comes back.
  return [creatorOf(s, productionId), ...writers].some(id => { const x = id === null ? null : accounts.find(x => x.personId === id); return x && x.uid !== owner && can(x, 'script') && !wrote(productionId, x.uid); });
}
/**
 * Decides once about scripts from before `script_copies` (0.23), or begun by such a server meanwhile:
 * what was a secret by its rule stays one, unless that locks somebody out of their own work. Everything
 * else stays open to those who had it.
 */
function decideCopies(s, wrote) {
  // Deleted there and begun again it is another script, maybe somebody else's.
  s.db.exec('DELETE FROM script_copies WHERE NOT EXISTS (SELECT 1 FROM script_sources x WHERE x.production_id=script_copies.production_id AND x.created_at=script_copies.begun)');
  for (const { production_id: id, created_at: begun } of s.db.prepare('SELECT production_id, created_at FROM script_sources WHERE production_id NOT IN (SELECT production_id FROM script_copies)').all()) {
    const p = s.get('productions', id);
    const secret = !p?.scriptEdition && (p?.scriptDraft === true ? storyOwner(s, id) !== null : s.db.prepare('SELECT 1 FROM script_secrets WHERE production_id=?').get(id) !== undefined);
    keepCopy(s, id, begun, { secret: secret && !locksOut(s, id, wrote) });
  }
}
/**
 * Takes over what an older server left (up to 0.21.1), at the first start and after a fallback to it:
 * whose working copy is private, and what was shared (`script_shares`). That were areas of the story, to
 * read or to write along; neither is there any more. Who wrote along becomes a reviewer and has nothing
 * to read until the author releases a scene, all others lose what they saw. The table goes, so an older
 * server that comes back has shared nothing.
 */
export function takeOverAccess(s) {
  const has = name => s.db.prepare("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?").get(name) !== undefined;
  const writers = has('script_shares') ? s.db.prepare('SELECT production_id AS id, uid, at FROM script_shares WHERE writes=1').all() : [];
  decideCopies(s, (id, uid) => writers.some(x => x.id === id && x.uid === uid));
  for (const { id, uid, at } of writers) if (storyOwner(s, id) && storyOwner(s, id) !== uid) setReviewer(s, id, uid, true, at);
  // In an open script they go on writing, but their devices still have the cards.
  for (const id of new Set(writers.map(x => x.id))) startAgain(s, id);
  for (const table of ['script_shares', 'script_readers']) if (has(table)) s.db.exec(`DROP TABLE ${table}`);
}
export const forgetStory = (s, productionId) => { for (const table of ['script_stories', 'script_secrets', 'script_copies']) s.db.prepare(`DELETE FROM ${table} WHERE production_id=?`).run(productionId); forgetScenes(s, productionId); forgetAiRuns(s, productionId); };
export const storiesOwned = (s, uid) => s.db.prepare('SELECT count(*) AS n FROM script_stories WHERE owner_uid=?').get(uid).n;
/** Whether taking over the login would open somebody's story. */
export const guardsStory = (s, a) => can(a, 'author') || storiesOwned(s, a.uid) > 0 || readsScenes(s, a.uid);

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
  if (!ownsStory(s, a, productionId)) fail(404, 'Freigeben kann ein Stück nur, wem es gehört.', 'not_your_story');
  return a;
}
const approved = (s, x) => x.status === 'approved' && x.personId != null && s.get('members', x.personId)?.active === true;

/** Who reads which scenes, who reviews, and who else could: `{ people, reviewers, scenes }`, only for the owner. */
export function storyShares(theater, uid, productionId) {
  const s = theater.store, a = ownStory(theater, uid, productionId), accounts = new Map(s.accounts().filter(x => x.uid !== a.uid && approved(s, x)).map(x => [x.uid, x]));
  const named = x => person(s, x.personId);
  return {
    people: [...accounts.values()].map(named).sort(byName),
    reviewers: reviewersOf(s, productionId).filter(x => accounts.has(x)).map(x => named(accounts.get(x))).sort(byName),
    scenes: shownTo(s, productionId, playOf(s, productionId)),
  };
}

const texts = value => Array.isArray(value) && value.every(x => typeof x === 'string');
const peopleAtOnce = 200;
/** What the author wants to change; of a wrong entry nothing counts. */
function readShares({ scenes = [], reviewers = [], release = [], ...old }) {
  // Apps up to 0.21.1 share areas of the story with one person. They can still take everything back.
  if ('personId' in old) {
    if (old.writes === true) fail(409, 'Mitschreiben gibt es nicht mehr: An deinem Stück schreibst nur du. Bitte aktualisiere die App, dort kannst du die Person als Reviewer hinzufügen.', 'app_outdated');
    if (!Array.isArray(old.areas) || old.areas.length) fail(409, 'Freigeben lassen sich nur noch einzelne Szenen, keine Bereiche der Story. Bitte aktualisiere dafür die App.', 'app_outdated');
    return { scenes: [], reviewers: [{ id: old.personId, reviews: false }], release: [] };
  }
  const each = (list, right) => Array.isArray(list) && list.every(x => x !== null && typeof x === 'object' && right(x)) && new Set(list.map(x => x.id)).size === list.length;
  if (!each(scenes, x => typeof x.id === 'string' && (x.readers === null || sceneReaders.includes(x.readers))) || !texts(release)) fail(400, 'Ungültige Auswahl der Szenen.');
  if (!each(reviewers, x => typeof x.reviews === 'boolean')) fail(400, 'Ungültige Auswahl der Reviewer.');
  if (reviewers.length > peopleAtOnce) fail(413, `Mehr als ${peopleAtOnce} Personen auf einmal gehen nicht.`);
  return { scenes, reviewers, release };
}

/**
 * Changes who reads scenes (`[{ id, readers }]`, null is the author alone) and who is a reviewer
 * (`[{ id, reviews }]`): all of it or nothing; what is not named stays. Answers like `storyShares`.
 *
 * A scene that was the author's alone is kept as it is now. One that others read already stays what it
 * is for all who read it from now on, unless it is named in `release`: then everybody reads it as it is
 * now. `seq` says what the author has seen of the script; apps that do not send it take what is there.
 */
export function shareStory(theater, uid, productionId, body) {
  const s = theater.store;
  ownStory(theater, uid, productionId);
  const { scenes, reviewers, release } = readShares(body);
  s.transaction(() => {
    const a = ownStory(theater, uid, productionId), play = playOf(s, productionId), at = new Date(+theater.clock()).toISOString(), accounts = s.accounts();
    const shown = shownScenes(s, productionId), anew = new Set(release), had = readableScenes(s, productionId, [...shown.keys()]).length ? new Set(reviewersOf(s, productionId)) : new Set();
    let any = false;
    for (const { id, readers } of scenes) {
      if (!play.scenes.some(x => x.id === id)) unknownScene();
      if ((shown.get(id) ?? null) === readers) continue;
      if (readers && !shown.has(id)) { if (isParked(play, id)) parkedScene(); anew.add(id); }
      showScene(s, productionId, id, readers, at);
      any = true;
    }
    for (const { id, reviews } of reviewers) {
      // Whoever has lost their access can still be taken off.
      const to = accounts.find(x => x.personId === id && (reviews ? approved(s, x) : isReviewer(s, productionId, x.uid)));
      if (reviews && (!to || to.uid === a.uid)) fail(400, 'Diese Person hat keinen freigegebenen Zugang zur App.');
      if (!to || isReviewer(s, productionId, to.uid) === reviews) continue;
      setReviewer(s, productionId, to.uid, reviews, at);
      any = true;
    }
    const now = shownScenes(s, productionId);
    for (const id of release) {
      if (!play.scenes.some(x => x.id === id)) unknownScene();
      if (isParked(play, id)) parkedScene();
      if (!now.has(id)) fail(400, 'Eine der Szenen ist für niemanden freigegeben.', 'unshared_scene');
    }
    if (!any && !release.length) return;
    if (anew.size && body.seq !== undefined && body.seq !== play.seq) fail(409, 'Das Drehbuch wurde inzwischen geändert. Bitte den neuen Stand ansehen und erneut freigeben.', 'version_conflict');
    keepStands(s, productionId, play, anew, at);
    tellReviewers(theater, a, productionId, had);
    if (any) s.audit(uid, 'story.share', productionId);
    if (release.length) s.audit(uid, 'story.release', productionId);
  });
  return storyShares(theater, uid, productionId);
}
const unknownScene = () => fail(400, 'Eine der Szenen gibt es nicht mehr. Bitte lade die Freigaben neu.', 'unknown_scene');
const parkedScene = () => fail(400, 'Eine Szene in der Ablage lässt sich nicht freigeben.', 'parked_scene');
/**
 * Tells reviewers once there is something to read for them; `had` are those who had before. Never the
 * whole ensemble. Admins can look into the list of notifications, so it does not say which play.
 */
function tellReviewers(theater, a, productionId, had) {
  const s = theater.store;
  if (!readableScenes(s, productionId, [...shownScenes(s, productionId).keys()]).length) return;
  for (const x of reviewersOf(s, productionId).filter(uid => !had.has(uid)).map(uid => s.account(uid))) {
    if (x && approved(s, x)) theater.enqueuePush({ title: 'Szenen freigegeben', body: `${person(s, a.personId).name} hat dir Szenen aus einem Stück freigegeben.`, data: {}, recipientPersonIds: [x.personId] });
  }
}

/**
 * What `a` may read of somebody else's play, or null: `{ p, scenes, reviewer, head }`. Reviewers read
 * every scene that is shown to anybody, all others what everybody may read.
 */
export function present(s, a, productionId) {
  const p = s.get('productions', productionId), owner = storyOwner(s, productionId);
  if (!p || !owner || owner === a.uid) return null;
  const reviewer = isReviewer(s, productionId, a.uid), scenes = readableScenes(s, productionId, [...shownScenes(s, productionId)].filter(([, readers]) => readers === 'all' || reviewer).map(([id]) => id));
  if (!scenes.length) return null;
  return { p, scenes, reviewer, head: { productionId, title: p.title, subtitle: p.subtitle ?? '', by: person(s, s.account(owner)?.personId), reviewer, scenes: scenes.length, updatedAt: scenes.map(x => x.at).sort().at(-1) } };
}
/** The plays with scenes the caller may read. */
export function sharedStories(theater, uid) {
  const s = theater.store, a = theater.account(uid);
  return { stories: playsReadBy(s, uid).map(id => present(s, a, id)?.head).filter(Boolean).sort((x, y) => x.title.localeCompare(y.title, 'de')) };
}
export const notShared = () => fail(404, 'Aus diesem Stück ist nichts (mehr) für dich freigegeben.', 'not_shared');
/** The scenes `a` reads as a script, which of its roles are theirs, and what they remarked on it. */
export function sharedStory(theater, uid, productionId) {
  const s = theater.store, a = theater.account(uid), { p, scenes, reviewer, head } = present(s, a, productionId) ?? notShared();
  const play = playOf(s, p.id), document = sharedDocument(p.id, scenes.map(x => ({ ...x, stand: standOf(s, p.id, x.id) })));
  const cast = new Map(Object.entries(p.casting ?? {}).filter(([, x]) => x != null).map(([id, x]) => [play.roleNow(id), Number(x)]));
  // Roles cast before a partial edition hid them stay recognized for their own player, never for others.
  const ownFormer = new Set(Object.entries(play.formerCasting ?? {}).filter(([, x]) => Number(x) === a.personId).map(([id]) => play.roleNow(id)).filter(Boolean));
  // Who plays a part is known to whoever sees the production; from a secret draft one hears of oneself.
  const open = theater.seesProduction(a, p), listed = new Map(open ? (p.roles ?? []).map(r => [r.id, r.actor ?? '']) : []);
  const roles = document.roles.map(r => {
    const now = play.roleNow(r.id), memberId = cast.get(now) ?? (ownFormer.has(now) ? a.personId : undefined), member = s.get('members', memberId), known = member && member.active !== false && (open || member.id === a.personId) ? member : null;
    return { ...r, personId: known?.id ?? null, actor: known?.name ?? (member ? '' : listed.get(now) ?? '') };
  });
  return { ...head, myRoleIds: roles.filter(r => r.personId === a.personId).map(r => r.id), script: { ...document, roles, fetchedAt: new Date(+theater.clock()).toISOString(), stale: false }, remarks: reviewer ? remarksBy(s, a, p.id, scenes) : [] };
}

/** A remark as it is sent; `by` only to the author. */
export const publicRemark = r => ({ id: r.id, sceneId: r.scene_id, blockId: r.block_id, quote: r.quote, text: r.text, at: r.at, done: r.done === 1 });
/** Their own remarks, as long as they can read the scene: a remark quotes from it. */
const remarksBy = (s, a, productionId, scenes) => s.db.prepare('SELECT * FROM script_remarks WHERE production_id=? AND uid=? ORDER BY at, id').all(productionId, a.uid).filter(r => scenes.some(x => x.id === r.scene_id)).map(publicRemark);
