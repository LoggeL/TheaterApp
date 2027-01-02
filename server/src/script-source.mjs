import { createHash, randomUUID } from 'node:crypto';
import { AppError, can, mayDeleteScript, ownsScript } from './theater.mjs';
import { followFree, freeScenes, keepText } from './free-text.mjs';
import { ScriptServiceError, toScriptDocument } from './mobile-scripts.mjs';
import { ScriptDraft, cueKinds, emptySource, isTyped, nameKey, publicEntry, readOps, scriptLimits } from './script-ops.mjs';
import { linesWithoutRole, playedScenes, publishedDocument, publishedRoles, sceneNumbers, sourceFromRows } from './script-document.mjs';
import { assignStories, beginSecret, beginWithCard, claimDrafts, createStoryTables, forgetStory, isLeft, isPrivate, keepCopy, mayWriteCard, openCopy, ownsStory, publicAccess, seesScript, storyAccess, storyOwner, takeOverAccess, visibleCard, visibleOps } from './story-access.mjs';
import { createSceneTables, forgetRemarkAuthor, forgetScene, forgetStands, remarkCount, tidyScenes } from './scene-shares.mjs';
import { createAiTables, forgetAiSceneRuns, tidyAiRuns } from './story-ai-store.mjs';

// The scripts written in the app (docs/script-editor.md): the working copy, its changes, the editions made from it and the published document of the last one.
//
//   script_sources   working copy without its lines: roles, scenes, notes, cards, and how far it is (`seq`)
//   script_scenes    the lines of a scene; a change writes the scenes it touches, not the whole play
//   script_batches   the changes as they took effect, for other devices and as history
//   script_gone      what was deleted or moved away: where it stood, and how it was
//   script_editions  what was published, complete enough to go back to it
//   script_backups   working copies replaced by an older edition (`restore`) or put aside when somebody
//                    else went on with the play (`sealed`), and the table of a takeover
//   entities/scripts the published document, as for scripts of the old service
//
// Whose the cards are, and who gets at the working copy: story-access.mjs. Every function checks the right itself. Saving goes on all the time and stays out of `requests`
// and `audit`; whoever creates, publishes, restores, deletes or takes over is recorded there.

const fail = (status, message, code) => { throw new AppError(status, message, code); };
const isCount = value => Number.isSafeInteger(value) && value >= 0;
/** How far a device may be behind before it loads the whole script instead. */
const changesAnswered = { batches: 1000, bytes: 4 * 1024 * 1024 };
const presenceMs = 30 * 1000;
const backupsKept = 20;
export const editionNoteMaxLength = 500;

export const createScriptTables = store => { createTables(store.db); createStoryTables(store.db); createSceneTables(store.db); createAiTables(store.db); assignStories(store); takeOverAccess(store); for (const a of store.accounts()) claimDrafts(store, a); tidyScenes(store); tidyAiRuns(store); };
const createTables = db => db.exec(`
  CREATE TABLE IF NOT EXISTS script_sources(production_id TEXT PRIMARY KEY, seq INTEGER NOT NULL, reset_seq INTEGER NOT NULL, head TEXT NOT NULL, request_key TEXT UNIQUE, created_by INTEGER, created_at TEXT NOT NULL, updated_at TEXT NOT NULL);
  CREATE TABLE IF NOT EXISTS script_scenes(production_id TEXT NOT NULL, scene_id TEXT NOT NULL, blocks TEXT NOT NULL, PRIMARY KEY(production_id, scene_id));
  CREATE TABLE IF NOT EXISTS script_batches(production_id TEXT NOT NULL, seq INTEGER NOT NULL, batch_id TEXT NOT NULL, hash TEXT NOT NULL, person_id INTEGER, at TEXT NOT NULL, ops TEXT NOT NULL, rejected TEXT NOT NULL, PRIMARY KEY(production_id, seq), UNIQUE(production_id, batch_id));
  CREATE TABLE IF NOT EXISTS script_gone(production_id TEXT NOT NULL, type TEXT NOT NULL, id TEXT NOT NULL, scene_id TEXT NOT NULL, prev TEXT, entry TEXT, seq INTEGER NOT NULL, PRIMARY KEY(production_id, type, id, scene_id));
  CREATE TABLE IF NOT EXISTS script_editions(production_id TEXT NOT NULL, edition INTEGER NOT NULL, seq INTEGER NOT NULL, person_id INTEGER, at TEXT NOT NULL, note TEXT NOT NULL, scenes INTEGER NOT NULL, blocks INTEGER NOT NULL, source TEXT NOT NULL, published TEXT NOT NULL, PRIMARY KEY(production_id, edition));
  CREATE TABLE IF NOT EXISTS script_backups(id INTEGER PRIMARY KEY, production_id TEXT NOT NULL, kind TEXT NOT NULL, person_id INTEGER, at TEXT NOT NULL, data TEXT NOT NULL);
  CREATE INDEX IF NOT EXISTS script_backups_production ON script_backups(production_id);
`);

// --- storage ---

/** The working copy with what is stored of it, or null. */
function load(s, productionId) {
  const row = s.db.prepare('SELECT * FROM script_sources WHERE production_id=?').get(productionId);
  if (!row) return null;
  const { formerCasting = {}, ...head } = JSON.parse(row.head);
  const stored = new Map(s.db.prepare('SELECT scene_id, blocks FROM script_scenes WHERE production_id=?').all(productionId).map(r => [r.scene_id, r.blocks]));
  return { seq: row.seq, resetSeq: row.reset_seq, formerCasting, stored, source: { cards: [], ...head, blocks: head.scenes.flatMap(x => JSON.parse(stored.get(x.id) ?? '[]')) } };
}
/** Writes the working copy; of the lines only the scenes that are not stored like this. */
function save(s, productionId, { seq, resetSeq, formerCasting, stored, source }, at) {
  const { blocks, ...head } = source, lines = new Map(source.scenes.map(x => [x.id, []]));
  for (const block of blocks) lines.get(block.sceneId).push(block);
  const put = s.db.prepare('INSERT INTO script_scenes VALUES(?,?,?) ON CONFLICT(production_id,scene_id) DO UPDATE SET blocks=excluded.blocks');
  for (const [id, own] of lines) { const text = JSON.stringify(own); if (stored.get(id) !== text) put.run(productionId, id, text); }
  for (const id of stored.keys()) if (!lines.has(id)) { s.db.prepare('DELETE FROM script_scenes WHERE production_id=? AND scene_id=?').run(productionId, id); forgetScene(s, productionId, id); forgetAiSceneRuns(s, productionId, id); }
  s.db.prepare('UPDATE script_sources SET seq=?, reset_seq=?, head=?, updated_at=? WHERE production_id=?').run(seq, resetSeq, JSON.stringify({ ...head, ...(Object.keys(formerCasting).length ? { formerCasting } : {}) }), at, productionId);
}
function start(s, productionId, { requestKey = null, personId, at }) {
  s.db.prepare('INSERT INTO script_sources VALUES(?,0,0,?,?,?,?,?)').run(productionId, JSON.stringify(emptySource()), requestKey, personId, at, at);
  keepCopy(s, productionId, at);
}

/**
 * What is gone, for the anchors of a change and for undoing a deletion. `of` is `shown-` for the
 * published version, which loses lines by itself only through the reader.
 */
const memoryOf = (s, productionId, of = '') => {
  const deleted = s.db.prepare('SELECT entry, seq FROM script_gone WHERE production_id=? AND type=? AND id=? AND entry IS NOT NULL ORDER BY seq DESC LIMIT 1');
  const before = s.db.prepare('SELECT prev FROM script_gone WHERE production_id=? AND type=? AND id=? AND scene_id=?');
  return {
    deleted: (type, id) => { const row = deleted.get(productionId, of + type, id); return row ? JSON.parse(row.entry) : null; },
    goneAt: (type, id) => deleted.get(productionId, of + type, id)?.seq ?? null,
    before: (type, id, sceneId) => { const row = before.get(productionId, of + type, id, sceneId); return row ? { id: row.prev } : null; },
  };
};
/**
 * How things were at `base`, which a batch was written against: as far as the changes since then, and
 * those before it, are still there. Looked up only when it is asked for.
 */
function pastOf(s, productionId, base, { seq, resetSeq }) {
  const read = row => JSON.parse(row.ops), lastFirst = s.db.prepare(`SELECT ops FROM script_batches WHERE production_id=? AND seq<=? AND ops<>'[]' ORDER BY seq DESC`);
  let later = null, all = true;
  const since = () => {
    if (!later) { const rows = s.db.prepare('SELECT ops FROM script_batches WHERE production_id=? AND seq>? ORDER BY seq').all(productionId, base); all = base >= resetSeq && rows.length === Math.max(0, seq - base); later = rows.flatMap(read); }
    return later;
  };
  /** The lines `ids` by id: null for one that was not there, a field that nobody knows is missing. */
  const linesThen = ids => {
    const wanted = new Map(ids.map(id => [id, {}])), found = new Map();
    for (const row of lastFirst.iterate(productionId, base)) {
      if (!wanted.size) break;
      for (const op of read(row).reverse()) for (const id of op.ids ?? [op.id]) {
        const line = wanted.get(id);
        if (!line) continue;
        if (op.op === 'block.update') wanted.set(id, { ...op.set, ...line });
        else if (op.op === 'block.move') line.sceneId ??= op.sceneId;
        else if (op.op === 'block.insert') { found.set(id, { ...op, ...line }); wanted.delete(id); }
        else if (op.op === 'block.delete') { found.set(id, null); wanted.delete(id); }
      }
    }
    // Taken over from the old service: nobody has inserted them, but they are in an edition. That may
    // have been changed since, out of the reader.
    for (const row of wanted.size ? s.db.prepare('SELECT source FROM script_editions WHERE production_id=? ORDER BY edition').all(productionId) : []) {
      for (const block of JSON.parse(row.source).blocks) if (wanted.has(block.id)) { found.set(block.id, { ...block, ...wanted.get(block.id), guessed: wanted.get(block.id).text === undefined }); wanted.delete(block.id); }
    }
    return new Map([...found, ...wanted]);
  };
  const setsDraft = (op, id) => op.id === id && (op.op === 'scene.update' ? op.set.draft !== undefined : op.op === 'scene.insert');
  return {
    /**
     * The lines of a scene that is `now` like this, for `followLines`: without those that were not there,
     * and without those nobody can tell how they were. They count as new, so none is missed.
     */
    scene(sceneId, now) {
      const changes = since(), touched = new Set(changes.flatMap(op => /^block\.(?:insert|update|move)$/.test(op.op) ? op.ids ?? [op.id] : []));
      if (!all) return [];
      const wrote = new Set(changes.filter(op => op.op === 'block.update' && op.set.text !== undefined).map(op => op.id));
      const then = linesThen(now.filter(line => touched.has(line.id)).map(line => line.id)), came = new Set(changes.flatMap(op => op.op === 'block.insert' ? [op.id] : op.op === 'block.move' ? op.ids : []));
      return now.flatMap(line => {
        if (!touched.has(line.id)) return [line];
        const was = then.get(line.id);
        if (!was || (was.sceneId === undefined ? came.has(line.id) : was.sceneId !== sceneId) || was.text === undefined || (was.guessed && wrote.has(line.id) && was.text === line.text)) return [];
        return [{ id: line.id, kind: was.kind ?? line.kind, text: was.text, ...(was.roles ? { roles: was.roles } : { who: line.who }) }];
      });
    },
    /** See `memory` of `ScriptDraft`. */
    then(type, id) {
      const writes = type === 'block' ? op => op.id === id && (op.op === 'block.insert' || (op.op === 'block.update' && op.set.text !== undefined)) : op => setsDraft(op, id);
      if (!since().some(writes) && all) return { changed: false };
      if (type === 'block') return { changed: true, text: linesThen([id]).get(id)?.text };
      for (const row of lastFirst.iterate(productionId, base)) { const op = read(row).findLast(writes); if (op) return { changed: true, text: (op.set ?? op).draft ?? '' }; }
      return { changed: true };
    },
  };
}
function remember(s, productionId, gone, seq, of = '') {
  const put = s.db.prepare('INSERT INTO script_gone VALUES(?,?,?,?,?,?,?) ON CONFLICT(production_id,type,id,scene_id) DO UPDATE SET prev=excluded.prev, entry=excluded.entry, seq=excluded.seq');
  for (const x of gone) put.run(productionId, of + x.type, x.id, x.sceneId, x.prev, x.entry ? JSON.stringify(x.entry) : null, seq);
}

const editionFields = 'edition, seq, person_id, at, note, scenes, blocks, published';
const lastEdition = (s, productionId) => s.db.prepare(`SELECT ${editionFields} FROM script_editions WHERE production_id=? ORDER BY edition DESC LIMIT 1`).get(productionId) ?? null;
const editionMeta = e => e?.published ? JSON.parse(e.published) : {};
const isPartialEdition = (e, meta = editionMeta(e)) => Boolean(e && (e.seq === 0 || meta.partial === true));
/** A copy keeps no notes and no cards: they are thoughts on the work and stay with it. */
const withoutPlans = source => ({ ...source, notes: [], cards: [] });
/** What was published has no free text either: that is still being written. */
const withoutDrafts = source => ({ ...source, scenes: source.scenes.map(({ draft, ...scene }) => scene) });
const playedBlocks = source => { const parked = new Set(source.scenes.filter(x => x.parked === true).map(x => x.id)); return source.blocks.filter(b => !parked.has(b.sceneId)).length; };

function backup(s, productionId, kind, personId, at, data) {
  s.db.prepare('INSERT INTO script_backups(production_id, kind, person_id, at, data) VALUES(?,?,?,?,?)').run(productionId, kind, personId, at, JSON.stringify(data));
  s.db.prepare("DELETE FROM script_backups WHERE production_id=? AND kind='restore' AND id NOT IN (SELECT id FROM script_backups WHERE production_id=? AND kind='restore' ORDER BY id DESC LIMIT ?)").run(productionId, productionId, backupsKept);
}

// --- what clients see ---

/** Lets the author notice remarks of reviewers (story-remarks.mjs). */
const remarks = (s, a, productionId) => ownsStory(s, a, productionId) ? { remarks: remarkCount(s, productionId) } : {};

const person = s => id => { const m = id == null ? null : s.get('members', id); return m ? { id: m.id, name: m.name } : { id: null, name: 'Ehemaliges Mitglied' }; };
/** `access` says which cards; without it there are none. */
const publicSource = (s, productionId, seq, source, access = null) => ({ productionId, seq, ...Object.fromEntries([['role', 'roles'], ['scene', 'scenes'], ['block', 'blocks'], ['note', 'notes']].map(([type, list]) => [list, (source[list] ?? []).map(x => publicEntry(type, x, person(s)))])), cards: access ? (source.cards ?? []).map(x => visibleCard(access, publicEntry('card', x))).filter(Boolean) : [] });
const publicEdition = (s, e, productionId = null) => {
  if (!e) return null;
  const meta = editionMeta(e), partial = isPartialEdition(e, meta);
  const sceneIds = !partial ? null
    : Array.isArray(meta.scenes) ? meta.scenes
    : productionId ? JSON.parse(s.db.prepare('SELECT source FROM script_editions WHERE production_id=? AND edition=?').get(productionId, e.edition)?.source ?? '{"scenes":[]}').scenes.filter(x => x.parked !== true).map(x => x.id) : [];
  return { edition: e.edition, seq: e.seq, at: e.at, by: person(s)(e.person_id), note: e.note, ...(partial ? { partial: true, sceneIds } : {}) };
};
const publicBatch = (s, row, ops) => ({ id: row.batch_id, seq: row.seq, at: row.at, by: person(s)(row.person_id), ops: ops.map(op => op.op === 'note.insert' ? { ...op, by: person(s)(op.by) } : op) });
/** All changes after `since` as `access` allows, or null when a device has to start again from the whole script. */
function batchesSince(s, productionId, { seq, reset_seq: resetSeq }, since, access) {
  if (since > seq || since < resetSeq || seq - since > changesAnswered.batches) return null;
  if (since === seq) return [];
  const { n, bytes } = s.db.prepare('SELECT count(*) AS n, sum(length(ops)) AS bytes FROM script_batches WHERE production_id=? AND seq>?').get(productionId, since);
  // Older changes are deleted some day (retention.mjs).
  if (n !== seq - since || bytes > changesAnswered.bytes) return null;
  const batches = [];
  for (const row of s.db.prepare('SELECT * FROM script_batches WHERE production_id=? AND seq>? ORDER BY seq').all(productionId, since)) {
    batches.push(publicBatch(s, row, visibleOps(access, JSON.parse(row.ops))));
  }
  return batches;
}

/** A production whose script is written in the app or that has none; those of the old service have to be taken over. */
function appProduction(theater, a, productionId) {
  const s = theater.store, p = s.get('productions', productionId);
  // A draft of an author is a secret of those who write it.
  if (!p || (p.scriptDraft === true && !seesScript(s, a, p))) fail(404, 'Produktion nicht gefunden.');
  if (p.scriptSource !== 'app' && (p.revision || s.get('scripts', productionId))) fail(409, 'Dieses Stück kommt noch aus der bisherigen Drehbuchquelle. Ein Admin muss es zuerst in die App übernehmen.', 'legacy_script');
  return p;
}
/** There can be only one script, so whoever wants to begin another has to hear of the secret one, but not whose it is. */
const secretScript = () => fail(409, 'Für dieses Stück schreibt schon jemand ein Drehbuch, das noch privat ist. Ein zweites lässt sich nicht beginnen.', 'secret_script');
/**
 * Everybody knows the edition of a published play; the rest is private, and the answer the same whatever
 * was asked. To the app a 404 says that nothing is saved any more: it offers one's own words to copy.
 */
const privateScript = () => fail(404, 'An diesem Drehbuch schreibt nur, wem es gehört. Lesen kannst du die veröffentlichte Ausgabe.', 'private_script');
/** The production if its script is written in the app; says why not otherwise. */
function scriptProduction(theater, a, productionId) {
  const p = appProduction(theater, a, productionId);
  if (p.scriptSource === 'app' && p.scriptEdition) return seesScript(theater.store, a, p) ? p : privateScript();
  // The same answer whether there is none or it is the secret of somebody else.
  if (p.scriptSource !== 'app' || !seesScript(theater.store, a, p)) fail(404, 'Für dieses Stück gibt es kein Drehbuch.', 'no_script');
  return p;
}

/**
 * The production for a change out of the reader, and whether it can be one of cues only: for the crew,
 * and for all who edit scripts but have no part in the working copy of this one. They know the edition
 * and nothing else, so nothing here tells them that there is more.
 */
function liveProduction(theater, a, productionId) {
  const p = appProduction(theater, a, productionId);
  if (p.scriptSource !== 'app' || !p.scriptEdition || seesScript(theater.store, a, p)) return { p: scriptProduction(theater, a, productionId), cuesOnly: false };
  if (p.archived === true) fail(409, 'Dieses Stück ist im Archiv. Dort lässt sich nichts mehr ändern.', 'archived');
  return { p, cuesOnly: true };
}

// Who has the editor open, and at which line. In memory only: it is gone after half a minute.
const presence = new WeakMap();
function editors(theater, a, p, blockId) {
  const productionId = p.id;
  if (!presence.has(theater)) presence.set(theater, new Map());
  const all = presence.get(theater), now = +theater.clock();
  for (const [key, x] of all) if (now - x.at > presenceMs) all.delete(key);
  if (blockId !== undefined) all.set(`${productionId} ${a.uid}`, { productionId, uid: a.uid, blockId, at: now });
  const s = theater.store, found = new Map();
  for (const x of all.values()) {
    if (x.productionId !== productionId || x.uid === a.uid) continue;
    const other = s.account(x.uid);
    if (other?.status === 'approved' && other.personId !== a.personId && seesScript(s, other, p)) found.set(other.personId, { ...person(s)(other.personId), blockId: x.blockId });
  }
  return [...found.values()];
}

// --- the published version ---

/** Flattens transitive role merge chains (`A -> B -> C` becomes `A -> C`), cycle-safe. */
function flattenMerged(entries, stopAt = null) {
  const raw = new Map(entries ?? []), map = new Map();
  const resolve = id => {
    let cur = id;
    for (const seen = new Set(); !seen.has(cur);) {
      if (stopAt?.has(cur)) return cur;
      seen.add(cur);
      const next = raw.get(cur);
      if (next === undefined) return cur;
      cur = next;
    }
    return cur;
  };
  for (const from of raw.keys()) {
    const target = resolve(from);
    if (target !== from) map.set(from, target);
  }
  return { map, resolve };
}

/**
 * The casting after roles were merged or left the play. Whoever belonged to the ensemble by such a
 * role alone leaves it without a word, as after `production.cast`. A role that comes back gets its
 * person again (`former`).
 */
function recast(s, p, source, former, mergedEntries = source.merged) {
  const roles = new Set(source.roles.map(r => r.id)), { resolve } = flattenMerged(mergedEntries, roles), casting = { ...p.casting }, kept = {};
  for (const [id, personId] of Object.entries(former ?? {})) {
    if (personId == null) continue;
    const target = resolve(id);
    if (kept[target] == null) kept[target] = personId;
  }
  for (const [id, personId] of Object.entries(p.casting ?? {})) {
    if (roles.has(id)) continue;
    delete casting[id];
    const target = resolve(id);
    if (roles.has(target)) { if (personId != null) casting[target] ??= personId; }
    else if (personId != null) kept[target] ??= personId;
  }
  for (const id of roles) if (kept[id] != null) { if (casting[id] == null && s.get('members', kept[id])?.active) casting[id] = kept[id]; delete kept[id]; }
  const changed = JSON.stringify(casting) !== JSON.stringify(p.casting ?? {});
  return { formerCasting: kept, fields: changed ? { casting, version: (p.version ?? 1) + 1 } : {} };
}

/** Puts the mark of the live session where it was: on the same line, or the next that is left. */
function moveMark(s, productionId, before, document) {
  const mark = s.get('focus', productionId);
  if (!mark) return;
  const lines = new Map(document.cues.map(c => [c.id, c]));
  let cue = mark.cueId == null ? null : lines.get(mark.cueId) ?? null;
  if (mark.cueId != null && !cue) {
    const i = before?.cues.findIndex(c => c.id === mark.cueId) ?? -1;
    if (i >= 0) cue = lines.get([...before.cues.slice(i + 1), ...before.cues.slice(0, i).reverse()].find(c => lines.has(c.id))?.id) ?? null;
  }
  // The sequence always goes on: who follows ignores anything that is not newer.
  s.put('focus', productionId, { ...mark, revision: document.revision, sequence: mark.sequence + 1, cueId: cue?.id ?? null, cueOrdinal: cue?.ordinal ?? null, sceneId: cue?.sceneId ?? null });
}

/** Makes `document` the one the ensemble reads. The production's version is only for its casting. */
function release(s, p, document, fields = {}) {
  const before = s.get('scripts', p.id), { scriptDraft, sceneNumbers: _, ...rest } = p;
  // With these, events name their scenes on devices that do not have the script.
  const numbers = document.scenes.filter(x => x.number !== x.id).map(x => [x.id, x.number]);
  s.put('scripts', p.id, document);
  s.put('productions', p.id, { ...rest, roles: document.roles, sceneCount: document.scenes.length, revision: document.revision, scriptSource: 'app', scriptEdition: document.edition, ...(numbers.length ? { sceneNumbers: Object.fromEntries(numbers) } : {}), ...fields });
  moveMark(s, p.id, before, document);
}

/**
 * Applies a change out of the reader to both versions and answers like `draft.apply`. `shown` gets
 * what somebody saw there and sent, nothing else: the draft may differ in every other respect, and
 * nobody has decided to publish that.
 */
function applyLive(draft, shown, op, edition) {
  if (op.invalid) return draft.apply(op);
  const refuse = (reason, current = null) => ({ reason, current }), rev = Number.MAX_SAFE_INTEGER;
  const visible = id => { const line = shown.blocks.get(id); return line && shown.isPublished(line.sceneId) ? line : null; };
  // The reader names the roles it shows; the draft may have merged or lost them. One that only the
  // draft has is the one of that name there; names stay unique in both versions.
  const roleShown = id => {
    const here = shown.roleId(id), role = here === undefined ? draft.role(draft.roleId(id)) : null, taken = role && shown.takenBy(role.name, role.id);
    return here ?? (taken ? (nameKey(taken.name) === nameKey(role.name) ? taken.id : undefined) : role?.id);
  };
  const rolesShown = ids => [...new Set(ids.map(roleShown).filter(id => id !== undefined))];
  const addRoles = ids => { for (const id of ids) if (!shown.role(id) && draft.role(id)) { shown.roles.push(structuredClone(draft.role(id))); shown.merged.delete(id); } };
  // Whether a line would be spoken by nobody, as far as this change decides about it.
  const silent = (line, { kind, roles }, known) => (kind !== undefined || roles !== undefined || line?.legacy?.category !== undefined) && (kind ?? line?.kind) === 'dialogue' && !known(roles ?? line.roles).length;
  const unspoken = values => silent(draft.blocks.get(op.id), values, ids => draft.roleIds(ids)) || silent(visible(op.id), values, rolesShown);
  const publish = change => { const values = change.values.roles === undefined ? change.values : { ...change.values, roles: rolesShown(change.values.roles) }; addRoles(values.roles ?? []); shown.apply({ ...change, values }); };

  if (op.op === 'block.delete') {
    const ids = op.ids.filter(visible);
    if (!ids.length) return refuse('missing');
    const result = draft.apply({ ...op, ids });
    if (!result.reason) shown.apply(result.applied[0]);
    return result;
  }
  if (op.op === 'block.update') {
    const there = draft.blocks.get(op.id);
    if (!there || !visible(op.id)) return refuse('missing');
    if (unspoken(op.values)) return refuse('missing_role', there);
    const result = draft.apply(op);
    if (!result.reason) publish({ ...op, rev });
    return result;
  }
  // Undoing a deletion: each version gets its own line back, whatever the reader sent along.
  const lost = shown.blocks.has(op.id) ? null : shown.deletedEntry('block', op.id);
  if (lost) {
    if (!shown.isPublished(lost.sceneId)) return refuse('missing');
    // Only the table had spoken lines without a role, and only the edition made from it has them.
    if ((lost.roles.length || (lost.kind === 'dialogue' && edition > 1)) && !rolesShown(lost.roles).length) return refuse('missing_role');
    const result = draft.blocks.has(op.id) ? { applied: [] } : draft.reviveBlock(op.id) ?? refuse('missing');
    if (!result.reason) {
      addRoles(rolesShown(lost.roles));
      // Its roles may have become others meanwhile.
      for (const id of lost.roles) { const now = roleShown(id); if (now !== undefined && shown.roleId(id) === undefined) shown.alias(id, now); }
      shown.reviveBlock(op.id);
    }
    return result;
  }
  // In both versions beside the line it was put next to in the reader, wherever that stands there.
  const near = op.before ?? op.after, beside = draft.blocks.get(near);
  const wanted = beside ? { ...op, sceneId: beside.sceneId, after: op.before === null ? op.after : draft.previous(beside) } : { ...op, after: near };
  if (!draft.lists.has(wanted.sceneId)) return refuse('missing');
  const place = () => {
    const line = near === null ? null : visible(near);
    if (line) return { sceneId: line.sceneId, after: op.before === null ? line.id : shown.previous(line) };
    // That line has gone meanwhile: behind the next one above it that is there.
    const lines = draft.lists.get(wanted.sceneId), anchor = draft.blockAnchor(wanted.sceneId, wanted.after);
    for (let i = lines.findIndex(b => b.id === anchor); i >= 0; i--) { const above = visible(lines[i].id); if (above) return { sceneId: above.sceneId, after: above.id }; }
    return shown.isPublished(wanted.sceneId) ? { sceneId: wanted.sceneId, after: null } : null;
  };
  const at = place();
  if (!at) return refuse('missing');
  if (unspoken(op.values)) return refuse('missing_role', draft.blocks.get(op.id) ?? null);
  const result = draft.apply(wanted);
  if (result.reason) return result;
  if (visible(op.id)) publish({ op: 'block.update', id: op.id, rev, values: op.values });
  else { if (shown.blocks.has(op.id)) shown.apply({ op: 'block.delete', ids: [op.id] }); publish({ ...op, ...at }); }
  return result;
}
/** Whether everybody reads the line as a cue; the old table had rows of no known kind. */
const isCue = line => cueKinds.includes(line?.kind) && line.legacy?.category === undefined;
const onlyCues = () => fail(403, 'Mit dem Recht „Technik“ lassen sich nur Cues ändern, nicht der Text.', 'only_cues');
/** Refuses a batch that would be more than a change of cues, whatever it is about. */
function checkCueOps(ops, refuseText) {
  for (const { op, values, was } of ops) {
    if (op === 'block.delete') continue;
    if (values.roles?.length || !(values.kind === undefined ? op === 'block.update' : cueKinds.includes(values.kind))) refuseText();
    // Apps from before this right do not say it; they want to change the script itself.
    if (op === 'block.update' && Object.keys(values).some(field => field !== 'roles' && was?.[field] === undefined)) { if (refuseText === privateScript) refuseText(); fail(400, 'Die Änderung sagt nicht, was vorher dastand (was).'); }
  }
}
/** A cue as everybody reads it; how often it was changed is not for everybody. */
const publicCue = ({ id, sceneId, kind, text, microphone }) => ({ id, sceneId, kind, roles: [], text, microphone });

/**
 * The same for somebody who may only change cues: the published version alone decides, and only that is
 * answered. The draft follows where it still has the cue as everybody reads it. What its author has
 * struck, rewritten or turned into text there stays the author's; publishing the next time shows them
 * the difference. `everShown` tells whether a line of any edition had the id, `refuseText` throws if
 * the change is about something else than cues.
 */
function applyCue(draft, shown, op, { everShown, refuseText }) {
  const refuse = (reason, current = null) => ({ reason, current }), rev = Number.MAX_SAFE_INTEGER;
  if (op.invalid) return refuse('invalid');
  const visible = id => { const line = shown.blocks.get(id); return line && shown.isPublished(line.sceneId) ? line : null; };
  const asShown = (line, field) => { const there = draft.blocks.get(line.id); return isCue(there) && there[field] === line[field]; };
  const follow = change => ({ applied: draft.apply(change).applied ?? [] });
  const add = ({ id, sceneId, kind, text, microphone }, near) => {
    const place = draft.blocks.size < scriptLimits.blocks ? placeInDraft(draft, shown, shown.blocks.get(id), near) : null;
    return place ? follow({ op: 'block.insert', id, ...place, values: { kind, roles: [], text, microphone } }) : { applied: [] };
  };

  if (op.op === 'block.delete') {
    const lines = op.ids.map(visible).filter(Boolean);
    if (!lines.length) return refuse('missing');
    if (!lines.every(isCue)) refuseText();
    const there = lines.filter(line => ['kind', 'text', 'microphone'].every(field => asShown(line, field))).map(line => line.id);
    shown.apply({ ...op, ids: lines.map(line => line.id) });
    return there.length ? follow({ ...op, ids: there }) : { applied: [] };
  }
  if (op.op === 'block.update') {
    const line = visible(op.id), plain = text => text.replace(/\s+/g, ' ').trim();
    if (!line) return refuse('missing');
    if (!isCue(line)) refuseText();
    const changed = Object.keys(op.values).filter(field => field !== 'roles' && op.values[field] !== line[field]), only = fields => Object.fromEntries(fields.map(field => [field, op.values[field]]));
    if (changed.some(field => plain(op.was[field]) !== plain(line[field]))) return refuse('conflict', line);
    if (!changed.length) return { applied: [] };
    const there = changed.filter(field => asShown(line, field));
    shown.apply({ ...op, rev, values: only(changed) });
    return there.length ? follow({ ...op, rev, values: only(there) }) : { applied: [] };
  }
  const near = op.before ?? op.after, lost = shown.blocks.has(op.id) ? null : shown.deletedEntry('block', op.id);
  if (lost) {
    // Undoing a deletion. In the draft only what went with it comes back, not what was struck there.
    if (!isCue(lost)) refuseText();
    if (!shown.isPublished(lost.sceneId)) return refuse('missing');
    shown.reviveBlock(op.id);
    if (draft.blocks.has(op.id)) return { applied: [] };
    const gone = draft.goneAt('block', op.id);
    if (gone === null) return add(lost, near);
    return { applied: gone === shown.goneAt('block', op.id) && isCue(draft.deletedEntry('block', op.id)) ? draft.reviveBlock(op.id).applied ?? [] : [] };
  }
  const there = visible(op.id);
  if (there) return isCue(there) ? shown.present('block', there, op.values) : refuse('exists');
  if (shown.blocks.has(op.id) || draft.blocks.has(op.id) || draft.deletedEntry('block', op.id) || everShown(op.id)) return refuse('exists');
  const beside = near === null ? null : visible(near), sceneId = beside?.sceneId ?? op.sceneId;
  if (!shown.isPublished(sceneId)) return refuse('missing');
  const { reason } = shown.apply({ ...op, sceneId, after: beside && op.before !== null ? shown.previous(beside) : near });
  return reason ? refuse(reason) : add(shown.blocks.get(op.id), near);
}
/**
 * Where the draft has the place of a new line of the published version, or null: next to `near`,
 * wherever that stands now, or to what is left around it in the scene. Without the scene it goes along
 * with the lines that were moved out of it.
 */
function placeInDraft(draft, shown, line, near) {
  const { sceneId } = line, lines = shown.lists.get(sceneId), at = lines.indexOf(line), around = [...lines.slice(0, at).reverse(), ...lines.slice(at + 1)], now = b => draft.blocks.get(b.id), stays = draft.lists.has(sceneId);
  const beside = around.find(b => b.id === near && now(b)) ?? around.find(b => now(b)?.sceneId === sceneId) ?? (stays ? undefined : around.find(now));
  if (!beside) return stays ? { sceneId, after: near } : null;
  return { sceneId: now(beside).sceneId, after: lines.indexOf(beside) < at ? beside.id : draft.previous(now(beside)) };
}
/** Whether two versions have the same lines to play. */
const samePlay = (...versions) => {
  const [a, b] = versions.map(({ scenes, blocks }) => { const parked = new Set(scenes.filter(x => x.parked === true).map(x => x.id)); return JSON.stringify(blocks.filter(x => !parked.has(x.sceneId)).map(x => [x.id, x.sceneId, x.kind, x.roles, x.text, x.microphone, x.legacy ?? null])); });
  return a === b;
};

// --- the routes ---

/** A title as it is stored: one line. */
const titleLine = (value, what, needed) => {
  if (value !== undefined && value !== null && typeof value !== 'string') fail(400, `${what} ist ungültig.`);
  const line = (value ?? '').replace(/[\u0000-\u001f\u007f]+/g, ' ').trim();
  if (needed && !line) fail(400, `${what} fehlt.`);
  if (line.length > 200) fail(400, `${what} ist zu lang.`);
  return line;
};

/** Creates a play as a draft: `{ id }`. The same `requestId` creates it once. */
export function createScript(theater, uid, { title, subtitle, requestId }) {
  const s = theater.store;
  return s.transaction(() => {
    const a = theater.permitted(uid, 'script');
    if (typeof requestId !== 'string' || !requestId || requestId.length > 150) fail(400, 'Ein gültiger Änderungsschlüssel fehlt.');
    const key = createHash('sha256').update(JSON.stringify([uid, requestId])).digest('hex');
    const known = s.db.prepare('SELECT production_id FROM script_sources WHERE request_key=?').get(key);
    if (known) return { id: known.production_id };
    const id = randomUUID(), at = new Date(+theater.clock()).toISOString();
    s.put('productions', id, { id, title: titleLine(title, 'Der Titel', true), subtitle: titleLine(subtitle, 'Der Untertitel'), premiereAt: null, createdAt: at, archived: false, roles: [], sceneCount: 0, revision: '', casting: {}, directorMemberIds: [], memberIds: [], scriptSource: 'app', scriptDraft: true, version: 1 });
    start(s, id, { requestKey: key, personId: a.personId, at });
    // What an author begins is theirs from the first word.
    if (can(a, 'author')) beginSecret(s, a, id, at);
    s.audit(uid, 'script.create', id);
    return { id };
  });
}

/**
 * Gives a play another title: `{ version }`; the same title again changes nothing. Only whose play it
 * is, and only while it is a draft of `createScript`: a production that was there before its script,
 * or has an edition, belongs to everybody, and its title to the admins (`production.save`). Like
 * writing, this leaves nothing in `audit`.
 */
export function renameScript(theater, uid, productionId, { title, version }) {
  const s = theater.store;
  theater.permitted(uid, 'script');
  if (!isCount(version)) fail(400, 'Ungültige Angabe des Stands (version).');
  return s.transaction(() => {
    const a = theater.permitted(uid, 'script'), p = scriptProduction(theater, a, productionId), now = p.version ?? 1;
    if (!ownsScript(s, a, p.id)) fail(403, 'Den Titel ändern kann nur, wem dieser Entwurf gehört.');
    if (p.scriptDraft !== true) fail(409, 'Den Titel dieses Stücks können nur Admins ändern.', 'not_a_draft');
    const line = titleLine(title, 'Der Titel', true);
    // Also what a second attempt finds after a lost answer.
    if (line === p.title) return { version: now };
    if (version !== now) fail(409, 'Das Stück wurde inzwischen geändert.', 'version_conflict');
    s.put('productions', p.id, { ...p, title: line, version: now + 1 });
    return { version: now + 1 };
  });
}

/**
 * Starts a script for a production that has none: `{ id }`; again it changes nothing. The production
 * was there for everybody and stays so, therefore it is no draft like those of `createScript`. That
 * a script is being written only those who write see (`productionView` in theater.mjs), and if an
 * author began it, only the author.
 */
export function startScript(theater, uid, productionId) {
  const s = theater.store;
  return s.transaction(() => {
    const a = theater.permitted(uid, 'script'), p = appProduction(theater, a, productionId);
    if (p.scriptSource === 'app') return seesScript(s, a, p) ? { id: p.id } : p.scriptEdition ? privateScript() : secretScript();
    const at = new Date(+theater.clock()).toISOString();
    start(s, p.id, { personId: a.personId, at });
    if (can(a, 'author')) beginSecret(s, a, p.id, at);
    s.put('productions', p.id, { ...p, scriptSource: 'app' });
    s.audit(uid, 'script.start', p.id);
    return { id: p.id };
  });
}

/**
 * Deletes a script nobody has published yet, for good: admins and whoever created it, but with a
 * story in it only the one it belongs to. The production
 * goes with it if it was created for the script; one that was there before stays without a script.
 */
export function deleteScriptDraft(theater, uid, productionId, { seq }) {
  const s = theater.store;
  theater.permitted(uid, 'script');
  if (!isCount(seq)) fail(400, 'Ungültige Angabe des Stands (seq).');
  return s.transaction(() => {
    const a = theater.permitted(uid, 'script'), p = scriptProduction(theater, a, productionId);
    if (lastEdition(s, p.id)) fail(409, 'Dieses Stück ist veröffentlicht und lässt sich nicht löschen. Ein Admin kann es ins Archiv verschieben.', 'already_published');
    if (!mayDeleteScript(s, a, p.id)) fail(403, !isPrivate(s, p) ? 'Löschen können diesen Entwurf nur Admins und wer ihn angelegt hat.' : 'Zu diesem Entwurf gehört eine Story. Löschen kann ihn nur, wem sie gehört.');
    if (s.db.prepare('SELECT seq FROM script_sources WHERE production_id=?').get(p.id).seq !== seq) fail(409, 'Das Drehbuch wurde inzwischen geändert. Bitte den neuen Stand ansehen, bevor du es löschst.', 'version_conflict');
    for (const table of ['script_sources', 'script_scenes', 'script_batches', 'script_gone', 'script_editions', 'script_backups']) s.db.prepare(`DELETE FROM ${table} WHERE production_id=?`).run(p.id);
    forgetStory(s, p.id);
    const { scriptSource: _, ...rest } = p;
    if (p.scriptDraft === true) s.delete('productions', p.id); else s.put('productions', p.id, rest);
    s.audit(uid, 'script.delete', p.id);
    return { ok: true };
  });
}

/** The working copy as the editor opens it. */
export function scriptSource(theater, uid, productionId) {
  const a = theater.permitted(uid, 'script'), s = theater.store, p = scriptProduction(theater, a, productionId);
  const { seq, source } = load(s, productionId), last = lastEdition(s, productionId), access = storyAccess(s, a, productionId);
  return { source: publicSource(s, productionId, seq, source, access), story: publicAccess(access), ...remarks(s, a, productionId), status: last ? 'published' : 'draft', canDelete: !last && mayDeleteScript(s, a, productionId), published: publicEdition(s, last, productionId), editors: editors(theater, a, p) };
}

/**
 * Applies a batch of changes: `{ seq, batches, rejected, published }`, or `reset` instead of `batches`.
 * Whoever may only change cues does so with `live` and hears no more than `{ rejected }`.
 */
export function saveScriptOps(theater, uid, productionId, { batchId, base, ops, live }) {
  const s = theater.store, right = live === true ? 'cues' : 'script';
  // First the right: what is wrong with a batch is nobody else's business.
  theater.permitted(uid, right);
  if (typeof batchId !== 'string' || !/^[\w.:-]{1,100}$/.test(batchId)) fail(400, 'Das Paket hat keine gültige Kennung.');
  if (!isCount(base)) fail(400, 'Ungültige Angabe des Stands (base).');
  if (live !== undefined && live !== null && typeof live !== 'boolean') fail(400, 'Ungültige Angabe für „live“.');
  const read = readOps(ops, { live: live === true });
  return s.transaction(() => {
    const a = theater.permitted(uid, right), { p, cuesOnly } = live === true ? liveProduction(theater, a, productionId) : { p: scriptProduction(theater, a, productionId), cuesOnly: false };
    // With the right to edit scripts, only that this one is private stands in the way.
    const refuseText = can(a, 'script') ? privateScript : onlyCues, hash = createHash('sha256').update(JSON.stringify([uid, cuesOnly ? 'cues' : live === true, ops])).digest('hex');
    if (cuesOnly) checkCueOps(read, refuseText);
    const answer = rejected => {
      if (cuesOnly) return { rejected: rejected.map(({ index, reason, current }) => ({ index, reason, current: current && publicCue(current) })) };
      const access = storyAccess(s, a, productionId);
      const now = s.db.prepare('SELECT seq, reset_seq FROM script_sources WHERE production_id=?').get(productionId), batches = batchesSince(s, productionId, now, base, access);
      const shown = (type, current) => { const entry = publicEntry(type, current, person(s)); return type === 'card' ? visibleCard(access, entry) : entry; };
      return { seq: now.seq, story: publicAccess(access), ...(batches ? { batches } : { reset: true, batches: [] }), rejected: rejected.map(({ index, reason, type, current }) => ({ index, reason, current: shown(type, current) })), published: publicEdition(s, lastEdition(s, productionId), productionId) };
    };
    const known = s.db.prepare('SELECT hash, rejected FROM script_batches WHERE production_id=? AND batch_id=?').get(productionId, batchId);
    if (known) {
      if (known.hash !== hash) fail(409, 'Diese Kennung wurde bereits für ein anderes Paket benutzt.', 'request_reused');
      return answer(JSON.parse(known.rejected));
    }
    const last = lastEdition(s, productionId);
    if (live === true && !last) fail(409, 'Das Stück ist noch nicht veröffentlicht. Bitte im Editor ändern.', 'not_published');
    const script = load(s, productionId), at = new Date(+theater.clock()).toISOString();
    const past = pastOf(s, productionId, base, script);
    const draft = new ScriptDraft(script.source, { memory: { ...memoryOf(s, productionId), then: past.then }, author: a.personId, at });
    let shown = null, edition = null, shownMemory = null;
    if (live === true) {
      edition = s.db.prepare('SELECT source, published FROM script_editions WHERE production_id=? AND edition=?').get(productionId, last.edition);
      shownMemory = memoryOf(s, productionId, 'shown-');
      shown = new ScriptDraft(JSON.parse(edition.source), { memory: shownMemory });
    }
    const everShown = id => s.db.prepare('SELECT 1 FROM script_editions WHERE production_id=? AND instr(source, ?) LIMIT 1').get(productionId, `"id":${JSON.stringify(id)}`) !== undefined;
    const applied = [], rejected = [], access = storyAccess(s, a, productionId), free = freeScenes(draft, read, past.scene);
    read.forEach((op, index) => {
      const type = op.op.split('.')[0];
      // Refused alone and like one that is gone: the same device may send lines of the play with it.
      if (type === 'card' && !mayWriteCard(access, op)) { rejected.push({ index, reason: 'missing', type, current: null }); return; }
      // Whoever has left stays forgotten, also when a device was offline or takes something back.
      if (op.values?.people) op.values.people = op.values.people.filter(id => s.get('members', id));
      const result = cuesOnly ? applyCue(draft, shown, op, { everShown, refuseText }) : shown ? applyLive(draft, shown, op, last.edition) : draft.apply(op);
      if (result.reason) { rejected.push({ index, reason: result.reason, type, current: structuredClone(result.current) }); return; }
      for (const done of result.applied) applied.push(structuredClone(done));
    });
    // Said as ops of their own, so every device follows, and somebody typing there meets a conflict.
    applied.push(...structuredClone([...keepText(draft, read, past.then), ...followFree(draft, free)]));
    const seq = script.seq + 1, source = draft.source;
    let { formerCasting } = script;
    // A draft can be cast, too, so the production knows its roles. Its version stays: nothing
    // somebody edits there has changed, except for the casting itself.
    if (p.scriptDraft && draft.published) {
      const cast = recast(s, p, source, formerCasting);
      formerCasting = cast.formerCasting;
      s.put('productions', p.id, { ...p, roles: publishedRoles(source), sceneCount: playedScenes(source), ...cast.fields });
    }
    save(s, productionId, { ...script, seq, formerCasting, source }, at);
    remember(s, productionId, draft.gone.values(), seq);
    s.db.prepare('INSERT INTO script_batches VALUES(?,?,?,?,?,?,?,?)').run(productionId, seq, batchId, hash, a.personId, at, JSON.stringify(applied), JSON.stringify(rejected.map(x => ({ ...x, current: x.current && stripped(x.current) }))));
    if (applied.some(op => op.op === 'card.insert')) beginWithCard(s, a, p, at);
    shortenHistory(s, productionId, { seq, personId: a.personId, applied });
    if (shown?.changed) {
      const { auto, origin, partial, scenes: publishedScenes, numbers: storedNumbers } = JSON.parse(edition.published), next = shown.source, before = s.get('scripts', productionId), cues = new Map(before.cues.map(c => [c.id, c]));
      // A line that comes back is not marked as changed for it.
      const returned = read.filter(op => op.op === 'block.insert' && !cues.has(op.id)).map(op => shownMemory.deleted('cue', op.id)).filter(Boolean);
      const result = publishedDocument(productionId, next, { edition: last.edition, previous: { ...before, cues: [...before.cues, ...returned] }, auto, origin, casting: p.casting, listed: before.roles.map(r => r.id), ...(storedNumbers ? { numbers: new Map(Object.entries(storedNumbers)) } : {}), at });
      const gone = [...shown.gone.values()];
      remember(s, productionId, [...gone, ...gone.filter(x => cues.has(x.id)).map(x => ({ type: 'cue', id: x.id, sceneId: '', prev: null, entry: cues.get(x.id) }))], seq, 'shown-');
      const nextMeta = { auto: result.auto, ...(origin ? { origin } : {}), ...(partial ? { partial: true, scenes: publishedScenes, ...(storedNumbers ? { numbers: storedNumbers } : {}) } : {}) };
      s.db.prepare('UPDATE script_editions SET source=?, published=?, scenes=?, blocks=? WHERE production_id=? AND edition=?').run(JSON.stringify(next), JSON.stringify(nextMeta), playedScenes(next), playedBlocks(next), productionId, last.edition);
      release(s, p, result.document);
    }
    // Still the same as the published version: then it is up to date with this change as well.
    if (last && !isPartialEdition(last) && last.seq === script.seq && (shown ? samePlay(source, shown.source) : !draft.published)) s.db.prepare('UPDATE script_editions SET seq=? WHERE production_id=? AND edition=?').run(seq, productionId, last.edition);
    return answer(rejected);
  });
}
const stripped = ({ fields, legacy, ...entry }) => entry;
/**
 * Somebody typing on a card or in the free text of a scene sends the whole text every second. Of such
 * changes in a row only the last one, `seq`, keeps it: whoever follows from before them comes to the
 * same state. Free text that is thrown away stays in the change before.
 */
function shortenHistory(s, productionId, { seq, personId, applied }) {
  const typing = ops => {
    const [{ op, id, set } = {}] = ops, fields = Object.keys(set ?? {}).sort();
    const typed = ops.length === 1 && (op === 'card.update' ? fields.every(isTyped) : op === 'scene.update' && fields.join() === 'draft');
    return typed ? JSON.stringify([op, id, ...fields]) : null;
  };
  const now = typing(applied);
  if (!now || applied[0].set.draft === '') return;
  const before = s.db.prepare('SELECT ops FROM script_batches WHERE production_id=? AND seq=? AND person_id=?').get(productionId, seq - 1, personId);
  if (before && typing(JSON.parse(before.ops)) === now) s.db.prepare("UPDATE script_batches SET ops='[]' WHERE production_id=? AND seq=?").run(productionId, seq - 1);
}

/** Lets nobody pass whose free text this is not: only who owns the story may hand it to a model (scene-structure.mjs). */
export function mayStructure(theater, uid, productionId) {
  const a = theater.permitted(uid, 'script');
  scriptProduction(theater, a, productionId);
  if (!ownsStory(theater.store, a, productionId)) fail(403, 'Gliedern kann eine Szene nur, wem die Story des Stücks gehört.');
}
/** Only the owner of a story may invoke KI-Hilfe or read its saved runs (story-ai.mjs). */
export function mayUseStoryAi(theater, uid, productionId) {
  const a = theater.permitted(uid, 'script');
  scriptProduction(theater, a, productionId);
  if (!ownsStory(theater.store, a, productionId)) fail(403, 'Die KI-Hilfe kann nur nutzen, wem die Story des Stücks gehört.');
  return a;
}
/** Owner-checked read of the current working copy for KI-Hilfe. */
export function aiSourceSnapshot(theater, uid, productionId) {
  const a = mayUseStoryAi(theater, uid, productionId);
  const { seq, source } = load(theater.store, productionId);
  return { a, seq, source };
}
/** The names of all roles, first those who speak in the scene. It may be one the server has not heard of yet. */
export function sceneRoles(theater, uid, productionId, sceneId) {
  mayStructure(theater, uid, productionId);
  const { roles, blocks } = load(theater.store, productionId).source, here = new Set(blocks.filter(b => b.sceneId === sceneId).flatMap(b => b.roles));
  return [...roles.filter(r => here.has(r.id)), ...roles.filter(r => !here.has(r.id))].map(r => r.name);
}

/** What others changed after `since`, and where they are; says where the caller is. */
export function scriptChanges(theater, uid, productionId, { since, editing }) {
  const a = theater.permitted(uid, 'script'), s = theater.store;
  const from = /^\d{1,15}$/.test(since ?? '') ? Number(since) : fail(400, 'Ungültige Angabe des Stands (since).');
  const p = scriptProduction(theater, a, productionId);
  const access = storyAccess(s, a, productionId), now = s.db.prepare('SELECT seq, reset_seq FROM script_sources WHERE production_id=?').get(productionId), batches = batchesSince(s, productionId, now, from, access);
  const others = editors(theater, a, p, typeof editing === 'string' && editing && editing.length <= 200 ? editing : null);
  return { ...(batches ? { seq: now.seq, batches } : { reset: true, seq: now.seq }), story: publicAccess(access), ...remarks(s, a, productionId), editors: others, published: publicEdition(s, lastEdition(s, productionId), productionId) };
}

/** Everything the ensemble sees of a document, ignoring edition metadata and `changedIn`. */
const documentKey = doc => JSON.stringify([doc.cues.map(({ changedIn, ...c }) => c), doc.roles, doc.scenes]);
const sceneSnapshot = (scene, blocks, number) => JSON.stringify([
  scene.id, number ?? scene.number ?? '', scene.title.trim(), Boolean(scene.draft?.trim()), scene.legacy ?? null,
  blocks.map(b => [b.id, b.kind, b.roles, b.text.trim(), b.microphone.trim(), b.legacy ?? null]),
]);
const checkPublishInput = ({ seq, note }) => {
  if (!isCount(seq)) fail(400, 'Ungültige Angabe des Stands (seq).');
  if (note !== undefined && note !== null && typeof note !== 'string') fail(400, 'Ungültige Notiz.');
  const text = (note ?? '').trim();
  if (text.length > editionNoteMaxLength) fail(400, `Die Notiz darf höchstens ${editionNoteMaxLength} Zeichen haben.`);
  return text;
};
const fullEditionMeta = (auto, origin) => ({ auto, ...(origin ? { origin } : {}) });

/** Makes the working copy the next edition: `{ edition, revision }`. Repeated without a change it stays. */
export function publishScript(theater, uid, productionId, { seq, note }) {
  const s = theater.store;
  theater.permitted(uid, 'script');
  const text = checkPublishInput({ seq, note });
  return s.transaction(() => {
    const a = theater.permitted(uid, 'script'), p = scriptProduction(theater, a, productionId), script = load(s, productionId), last = lastEdition(s, productionId);
    if (seq !== script.seq) fail(409, 'Das Drehbuch wurde inzwischen geändert. Bitte den neuen Stand ansehen und erneut veröffentlichen.', 'version_conflict');
    const lastMeta = editionMeta(last), lastIsPartial = isPartialEdition(last, lastMeta);
    if (last && !lastIsPartial && last.seq === script.seq) return { edition: last.edition, revision: p.revision };
    // From its second edition on, a play of the table counts for microphones like any other.
    const { jointMics, ...source } = script.source, silent = linesWithoutRole(source);
    if (!playedScenes(source)) fail(400, 'Das Drehbuch hat noch keine Szene.', 'empty_script');
    if (silent.length) throw Object.assign(new AppError(409, silent.length === 1 ? 'Bei einer Zeile Sprechtext fehlt die Rolle.' : `Bei ${silent.length} Zeilen Sprechtext fehlt die Rolle.`, 'missing_role'), { details: { blocks: silent } });
    const edition = (last?.edition ?? 0) + 1, at = new Date(+theater.clock()).toISOString();
    const { auto = [], origin } = lastMeta;
    const cast = recast(s, p, source, script.formerCasting);
    const beforeDoc = last ? s.get('scripts', productionId) : null;
    const result = publishedDocument(productionId, source, { edition, previous: beforeDoc, auto, casting: cast.fields.casting ?? p.casting, at });
    // Partial -> full with identical published content (e.g. remaining unpublished scenes were parked): flip marker to full.
    if (last && lastIsPartial && beforeDoc && !jointMics && documentKey(result.document) === documentKey(beforeDoc)) {
      s.db.prepare('UPDATE script_editions SET seq=?, published=? WHERE production_id=? AND edition=?').run(seq, JSON.stringify(fullEditionMeta(auto, origin)), productionId, last.edition);
      if (JSON.stringify(cast.formerCasting) !== JSON.stringify(script.formerCasting)) save(s, productionId, { ...script, formerCasting: cast.formerCasting, source }, at);
      forgetStands(s, productionId);
      return { edition: last.edition, revision: p.revision };
    }
    if (jointMics || JSON.stringify(cast.formerCasting) !== JSON.stringify(script.formerCasting)) save(s, productionId, { ...script, formerCasting: cast.formerCasting, source }, at);
    insertEdition(s, productionId, { edition, seq, personId: a.personId, at, note: text, source, published: { auto: result.auto } });
    release(s, p, result.document, cast.fields);
    // From now on everybody reads the edition.
    forgetStands(s, productionId);
    s.audit(uid, 'script.publish', productionId);
    return { edition, revision: result.document.revision };
  });
}

/**
 * Publishes or updates only the chosen `sceneIds` to the current working copy: `{ edition, revision }`.
 * Already-published scenes that are not named stay at their last published state (unless parked or
 * deleted in the working copy); never-published scenes that are not named stay completely private.
 */
export function publishScenes(theater, uid, productionId, { seq, note, sceneIds }) {
  const s = theater.store;
  theater.permitted(uid, 'script');
  const text = checkPublishInput({ seq, note });
  if (!Array.isArray(sceneIds) || !sceneIds.every(x => typeof x === 'string' && x.length > 0)) fail(400, 'Ungültige Auswahl der Szenen.');
  const requested = [...new Set(sceneIds)];
  if (!requested.length) fail(400, 'Mindestens eine Szene muss veröffentlicht werden.', 'empty_script');
  return s.transaction(() => {
    const a = theater.permitted(uid, 'script'), p = scriptProduction(theater, a, productionId), script = load(s, productionId), last = lastEdition(s, productionId);
    if (seq !== script.seq) fail(409, 'Das Drehbuch wurde inzwischen geändert. Bitte den neuen Stand ansehen und erneut veröffentlichen.', 'version_conflict');
    const { jointMics, ...source } = script.source;
    const byId = new Map(source.scenes.map(x => [x.id, x]));
    for (const id of requested) {
      const sc = byId.get(id);
      if (!sc) fail(400, 'Eine der gewählten Szenen gibt es nicht mehr.', 'unknown_scene');
      if (sc.parked === true) fail(400, 'Eine Szene in der Ablage lässt sich nicht veröffentlichen.', 'parked_scene');
    }
    const selected = new Set(requested);
    // Split scenes from a legacy table (`legacy.part`) belong together as one scene.
    const groups = new Map();
    for (const sc of source.scenes) {
      if (sc.parked === true || sc.legacy?.scene !== undefined) continue;
      const key = sc.legacy?.part ?? sc.id;
      if (!groups.has(key)) groups.set(key, []);
      groups.get(key).push(sc.id);
    }
    for (const members of groups.values()) {
      if (members.length < 2) continue;
      const chosen = members.filter(id => selected.has(id)).length;
      if (chosen > 0 && chosen < members.length) fail(400, 'Geteilte Szenen lassen sich nur zusammen veröffentlichen.', 'split_scene');
    }
    const lastRow = last ? s.db.prepare('SELECT source, published FROM script_editions WHERE production_id=? AND edition=?').get(productionId, last.edition) : null;
    const lastSource = lastRow ? JSON.parse(lastRow.source) : null;
    const lastMeta = lastRow ? JSON.parse(lastRow.published) : {};
    const lastIsPartial = isPartialEdition(last, lastMeta);
    const lastScenes = new Map((lastSource?.scenes ?? []).filter(x => x.parked !== true).map(x => [x.id, x]));
    const lastBlocks = new Map();
    for (const b of lastSource?.blocks ?? []) {
      if (!lastBlocks.has(b.sceneId)) lastBlocks.set(b.sceneId, []);
      lastBlocks.get(b.sceneId).push(b);
    }
    const lastRoles = new Map((lastSource?.roles ?? []).map(r => [r.id, r]));
    // Pre-scene lines (`~0`, `legacy.scene !== undefined`) travel with the first played scene.
    const firstReal = source.scenes.find(x => x.parked !== true && x.legacy?.scene === undefined);
    if (firstReal && selected.has(firstReal.id)) {
      for (const sc of source.scenes) if (sc.parked !== true && sc.legacy?.scene !== undefined) selected.add(sc.id);
    }
    const silent = source.blocks.filter(b => selected.has(b.sceneId) && b.kind === 'dialogue' && !b.roles.length).map(b => b.id);
    if (silent.length) throw Object.assign(new AppError(409, silent.length === 1 ? 'Bei einer Zeile Sprechtext fehlt die Rolle.' : `Bei ${silent.length} Zeilen Sprechtext fehlt die Rolle.`, 'missing_role'), { details: { blocks: silent } });

    const workingRoleIds = new Set(source.roles.map(r => r.id));
    const { map: flatMerged, resolve: resolveRole } = flattenMerged(source.merged, workingRoleIds);
    const workingRoles = new Map(source.roles.map(r => [r.id, r]));
    const remapRoles = ids => [...new Set((ids ?? []).map(resolveRole))];
    const lastNumbers = lastMeta.numbers ? new Map(Object.entries(lastMeta.numbers)) : lastSource ? sceneNumbers(lastSource) : new Map();
    const fullNumbers = sceneNumbers(source);
    const workingBlocks = new Map(source.scenes.map(x => [x.id, []]));
    for (const b of source.blocks) workingBlocks.get(b.sceneId).push(b);
    // Blocks moved or split into a selected scene must not remain duplicated in a carried-over scene.
    const taken = new Set(source.blocks.filter(b => selected.has(b.sceneId)).map(b => b.id));

    const scenes = [], blocks = [], numbers = new Map();
    let allUpToDate = true;
    for (const sc of source.scenes) {
      if (sc.parked === true) continue;
      if (selected.has(sc.id)) {
        scenes.push(sc);
        blocks.push(...workingBlocks.get(sc.id));
        numbers.set(sc.id, fullNumbers.get(sc.id) ?? '');
      } else if (lastScenes.has(sc.id)) {
        const prev = lastScenes.get(sc.id);
        const carriedScene = prev.legacy?.roles ? { ...prev, legacy: { ...prev.legacy, roles: remapRoles(prev.legacy.roles) } } : prev;
        const carriedBlocks = (lastBlocks.get(sc.id) ?? []).filter(b => !taken.has(b.id)).map(b => ({
          ...b,
          roles: remapRoles(b.roles),
          ...(b.legacy?.roles ? { legacy: { ...b.legacy, roles: remapRoles(b.legacy.roles) } } : {}),
        }));
        const prevNum = lastNumbers.get(sc.id) ?? prev.number ?? '';
        scenes.push(carriedScene);
        blocks.push(...carriedBlocks);
        numbers.set(sc.id, prevNum);
        if (sceneSnapshot(carriedScene, carriedBlocks, prevNum) !== sceneSnapshot(sc, workingBlocks.get(sc.id), fullNumbers.get(sc.id) ?? '')) allUpToDate = false;
      } else {
        allUpToDate = false;
      }
    }
    if (!playedScenes({ scenes })) fail(400, 'Das Drehbuch hat noch keine Szene.', 'empty_script');

    const beforeDoc = last ? s.get('scripts', productionId) : null;
    let isPartial = !allUpToDate, roles, merged;
    if (!isPartial) {
      roles = source.roles;
      merged = source.merged ?? [];
    } else {
      const shownRoles = new Set([
        ...scenes.flatMap(x => x.legacy?.roles ?? []),
        ...blocks.flatMap(b => [...b.roles, ...b.legacy?.roles ?? []]),
      ]);
      // Keep truly silent roles already listed in the previous published document so full -> partial never drops their casting.
      const workingSpoken = new Set(source.blocks.flatMap(b => [...b.roles, ...b.legacy?.roles ?? []]));
      const beforeDocRoles = new Set((beforeDoc?.roles ?? []).map(r => r.id));
      for (const id of beforeDocRoles) {
        const current = resolveRole(id);
        if (workingRoles.has(current) && !workingSpoken.has(current)) shownRoles.add(current);
      }
      roles = [];
      const seen = new Set();
      for (const r of source.roles) if (shownRoles.has(r.id)) { roles.push(r); seen.add(r.id); }
      for (const id of shownRoles) if (!seen.has(id) && lastRoles.has(id)) { roles.push(lastRoles.get(id)); seen.add(id); }
      const editionRoleIds = new Set(roles.map(r => r.id));
      merged = [...flatMerged.entries()].filter(([from, into]) => editionRoleIds.has(into) && (lastRoles.has(from) || Object.hasOwn(p.casting ?? {}, from)));
    }

    const editionSource = isPartial
      ? { roles, scenes, notes: [], cards: [], merged, ...(source.byNumber ? { byNumber: true } : {}), blocks }
      : source;
    const edition = (last?.edition ?? 0) + 1, at = new Date(+theater.clock()).toISOString();
    const { auto = [], origin } = lastMeta;
    const cast = recast(s, p, editionSource, script.formerCasting, source.merged);
    const result = publishedDocument(productionId, editionSource, { edition, previous: beforeDoc, auto, casting: cast.fields.casting ?? p.casting, ...(isPartial ? { numbers } : {}), at });
    if (last && beforeDoc && !jointMics && documentKey(result.document) === documentKey(beforeDoc)) {
      if (lastIsPartial && !isPartial) {
        s.db.prepare('UPDATE script_editions SET seq=?, published=? WHERE production_id=? AND edition=?').run(seq, JSON.stringify(fullEditionMeta(auto, origin)), productionId, last.edition);
        if (JSON.stringify(cast.formerCasting) !== JSON.stringify(script.formerCasting)) save(s, productionId, { ...script, formerCasting: cast.formerCasting, source }, at);
        forgetStands(s, productionId);
        return { edition: last.edition, revision: p.revision };
      }
      forgetStands(s, productionId, [...selected]);
      return { edition: last.edition, revision: p.revision, ...(lastIsPartial ? { partial: true, sceneIds: Array.isArray(lastMeta.scenes) ? lastMeta.scenes : scenes.filter(x => x.parked !== true).map(x => x.id) } : {}) };
    }
    const publishedMeta = isPartial
      ? { auto: result.auto, partial: true, scenes: scenes.filter(x => x.parked !== true).map(x => x.id), numbers: Object.fromEntries(numbers) }
      : { auto: result.auto };
    if (jointMics || JSON.stringify(cast.formerCasting) !== JSON.stringify(script.formerCasting)) save(s, productionId, { ...script, formerCasting: cast.formerCasting, source }, at);
    insertEdition(s, productionId, { edition, seq: isPartial ? 0 : seq, personId: a.personId, at, note: text, source: editionSource, published: publishedMeta });
    release(s, p, result.document, cast.fields);
    // Clear review stands only for scenes actually updated to the current working copy (or all on full publish).
    forgetStands(s, productionId, isPartial ? [...selected] : null);
    s.audit(uid, 'script.publish', productionId);
    return { edition, revision: result.document.revision, ...(isPartial ? { partial: true, sceneIds: publishedMeta.scenes } : {}) };
  });
}
const insertEdition = (s, productionId, { edition, seq, personId, at, note, source, published }) => s.db.prepare('INSERT INTO script_editions VALUES(?,?,?,?,?,?,?,?,?,?)').run(productionId, edition, seq, personId, at, note, playedScenes(source), playedBlocks(source), JSON.stringify(withoutDrafts(withoutPlans(source))), JSON.stringify(published));

/** What was put aside when somebody else went on with a play is still a secret of its author. */
const backupKinds = (s, a, productionId) => ownsStory(s, a, productionId) ? "'restore','sealed'" : "'restore'";
/** All editions, the newest first, and the working copies that were replaced by one. */
export function scriptEditions(theater, uid, productionId) {
  const a = theater.permitted(uid, 'script'), s = theater.store;
  scriptProduction(theater, a, productionId);
  return {
    editions: s.db.prepare(`SELECT ${editionFields} FROM script_editions WHERE production_id=? ORDER BY edition DESC`).all(productionId).map(e => ({ ...publicEdition(s, e, productionId), scenes: e.scenes, blocks: e.blocks })),
    backups: s.db.prepare(`SELECT id, kind, person_id, at, json_extract(data, '$.scenes') AS scenes, json_extract(data, '$.blocks') AS blocks FROM script_backups WHERE production_id=? AND kind IN (${backupKinds(s, a, productionId)}) ORDER BY id DESC`).all(productionId).map(b => ({ backup: b.id, at: b.at, by: person(s)(b.person_id), scenes: b.scenes, blocks: b.blocks, ...(b.kind === 'sealed' ? { sealed: true } : {}) })),
  };
}
const storedVersion = (s, a, productionId, { edition, backup: backupId }) => {
  if (isCount(edition)) { const row = s.db.prepare('SELECT seq, source, published FROM script_editions WHERE production_id=? AND edition=?').get(productionId, edition); if (row) return { seq: row.seq, partial: isPartialEdition(row), source: withoutDrafts(JSON.parse(row.source)) }; }
  else if (isCount(backupId)) { const row = s.db.prepare(`SELECT data FROM script_backups WHERE production_id=? AND id=? AND kind IN (${backupKinds(s, a, productionId)})`).get(productionId, backupId); if (row) return { partial: false, ...JSON.parse(row.data) }; }
  return fail(404, 'Diese Ausgabe gibt es nicht.');
};
/** One of them in the form of the working copy, without notes and cards. */
export function scriptVersion(theater, uid, productionId, which) {
  const a = theater.permitted(uid, 'script');
  scriptProduction(theater, a, productionId);
  const { seq, source } = storedVersion(theater.store, a, productionId, which);
  return { source: publicSource(theater.store, productionId, seq, { ...source, notes: [] }) };
}

/** A scene for the end of the play, as if somebody had parked it. */
function putAside(scene) {
  if (scene.parked === true) return scene;
  const rev = scene.rev + 1, { none, blank, scene: _, part, ...legacy } = scene.legacy ?? {}, { legacy: __, ...entry } = scene;
  return { ...entry, number: '', parked: true, rev, fields: { ...scene.fields, number: rev, parked: rev }, ...(Object.keys(legacy).length ? { legacy } : {}) };
}
/** The older version `old` in place of the working copy `now`; `memory` knows what was deleted since. */
function restoredSource(old, now, memory, { partial = false } = {}) {
  // An entry that differs from the present one was changed like by any other edit: its rev goes on.
  const again = (type, before, after) => {
    const present = new Map(before.map(x => [x.id, x]));
    return after.map(({ rev, fields, ...entry }) => {
      const was = present.get(entry.id) ?? memory.deleted(type, entry.id);
      if (!was) return { ...entry, rev };
      const [is, had] = [entry, was].map(x => publicEntry(type, x)), differ = Object.keys(is).filter(f => f !== 'sceneId' && f !== 'rev' && JSON.stringify(is[f]) !== JSON.stringify(had[f]));
      const next = differ.length || !present.has(entry.id) ? was.rev + 1 : was.rev, changed = { ...was.fields, ...Object.fromEntries(differ.map(f => [f, next])) };
      return { ...entry, rev: next, ...(Object.keys(changed).length ? { fields: changed } : {}) };
    });
  };
  // Free text stays where it is, unless the older version has its own.
  const written = new Map(now.scenes.filter(x => x.draft).map(x => [x.id, x.draft])), drafted = old.scenes.map(x => x.draft || !written.has(x.id) ? x : { ...x, draft: written.get(x.id) });
  const roles = again('role', now.roles, old.roles), scenes = again('scene', now.scenes, drafted), blocks = again('block', now.blocks, old.blocks);
  // Restoring a partial edition keeps unpublished scenes of the working copy in place, plus all working roles.
  // Otherwise, parked scenes and free-text scenes the older version does not know stay in Ablage.
  const known = new Set(scenes.map(x => x.id)), lines = new Set(blocks.map(b => b.id));
  const mergedPlayed = [...scenes];
  if (partial) {
    const nowPlayed = now.scenes.filter(x => x.parked !== true);
    for (const extra of nowPlayed) {
      if (known.has(extra.id)) continue;
      const idx = nowPlayed.indexOf(extra);
      let at = 0;
      for (let k = idx - 1; k >= 0; k--) {
        const pos = mergedPlayed.findIndex(x => x.id === nowPlayed[k].id);
        if (pos >= 0) { at = pos + 1; break; }
      }
      mergedPlayed.splice(at, 0, extra);
    }
  }
  const parked = partial
    ? now.scenes.filter(x => x.parked === true && !known.has(x.id))
    : now.scenes.filter(x => (x.parked === true || x.draft) && !known.has(x.id)).map(putAside);
  const preservedIds = new Set([...(partial ? mergedPlayed.filter(x => !known.has(x.id)) : []), ...parked].map(x => x.id));
  const aside = now.blocks.filter(b => preservedIds.has(b.sceneId) && !lines.has(b.id)), alias = new Map();
  const keptRoles = partial ? now.roles : [...new Set(aside.flatMap(b => b.roles))].map(id => now.roles.find(r => r.id === id)).filter(Boolean);
  for (const role of keptRoles) {
    if (roles.some(r => r.id === role.id)) continue;
    const named = roles.find(r => nameKey(r.name) === nameKey(role.name));
    if (named) alias.set(role.id, named.id); else roles.push(role);
  }
  const merged = [...new Map([...now.merged ?? [], ...old.merged ?? [], ...alias].filter(([from]) => !roles.some(r => r.id === from)))];
  const finalScenes = [...mergedPlayed, ...parked];
  const byScene = new Map(finalScenes.map(x => [x.id, []]));
  for (const b of blocks) byScene.get(b.sceneId)?.push(b);
  for (const b of aside) byScene.get(b.sceneId)?.push(b.roles.some(id => alias.has(id)) ? { ...b, roles: [...new Set(b.roles.map(id => alias.get(id) ?? id))] } : b);
  const source = { ...old, roles, scenes: finalScenes, notes: [...now.notes, ...old.notes.filter(n => !now.notes.some(x => x.id === n.id))], cards: now.cards, merged, blocks: finalScenes.flatMap(x => byScene.get(x.id)) };
  // What the story says about somebody goes to the role that has the name now.
  const draft = new ScriptDraft(source);
  for (const role of now.roles) {
    const named = roles.some(r => r.id === role.id) ? null : roles.find(r => nameKey(r.name) === nameKey(role.name));
    if (named) draft.relinkCards(role, named.id);
  }
  return source;
}

/** Puts an edition or backup into the working copy, which itself becomes a backup. Answers like `scriptSource`. */
export function restoreScript(theater, uid, productionId, { edition, backup: backupId, seq }) {
  const s = theater.store;
  theater.permitted(uid, 'script');
  if (!isCount(seq)) fail(400, 'Ungültige Angabe des Stands (seq).');
  s.transaction(() => {
    const a = theater.permitted(uid, 'script'), p = scriptProduction(theater, a, productionId), script = load(s, productionId);
    if (seq !== script.seq) fail(409, 'Das Drehbuch wurde inzwischen geändert. Bitte den neuen Stand ansehen und erneut versuchen.', 'version_conflict');
    const { source: old, partial } = storedVersion(s, a, productionId, { edition, backup: backupId }), { source: now } = script, at = new Date(+theater.clock()).toISOString();
    backup(s, productionId, 'restore', a.personId, at, { seq, scenes: playedScenes(now), blocks: playedBlocks(now), source: withoutPlans(now) });
    const source = restoredSource(old, now, memoryOf(s, productionId), { partial });
    const gone = [], left = Object.fromEntries(['blocks', 'scenes', 'roles'].map(list => [list, new Set(source[list].map(x => x.id))]));
    now.blocks.forEach((b, i) => { if (!left.blocks.has(b.id)) gone.push({ type: 'block', id: b.id, sceneId: b.sceneId, prev: now.blocks[i - 1]?.sceneId === b.sceneId ? now.blocks[i - 1].id : null, entry: b }); });
    now.scenes.forEach((x, i) => { if (!left.scenes.has(x.id)) gone.push({ type: 'scene', id: x.id, sceneId: '', prev: now.scenes[i - 1]?.id ?? null, entry: x }); });
    for (const r of now.roles) if (!left.roles.has(r.id)) gone.push({ type: 'role', id: r.id, sceneId: '', prev: null, entry: r });
    remember(s, productionId, gone, seq + 1);
    let { formerCasting } = script;
    if (p.scriptDraft) { const cast = recast(s, p, source, formerCasting); formerCasting = cast.formerCasting; s.put('productions', p.id, { ...p, roles: publishedRoles(source), sceneCount: playedScenes(source), ...cast.fields }); }
    // Everybody starts again from here instead of receiving a change per line.
    save(s, productionId, { ...script, seq: seq + 1, resetSeq: seq + 1, formerCasting, source }, at);
    // Back at what is published: only when the entire played working copy matches the last edition.
    const last = lastEdition(s, productionId);
    if (edition === last?.edition) {
      const oldPlayed = old.scenes.filter(x => x.parked !== true), nowPlayed = source.scenes.filter(x => x.parked !== true);
      const matchesAll = !partial || (nowPlayed.length === oldPlayed.length && nowPlayed.every((x, i) => x.id === oldPlayed[i].id) && source.roles.length === old.roles.length);
      if (matchesAll) {
        const meta = editionMeta(last);
        s.db.prepare('UPDATE script_editions SET seq=?, published=? WHERE production_id=? AND edition=?').run(seq + 1, JSON.stringify(fullEditionMeta(meta.auto ?? [], meta.origin)), productionId, edition);
      }
    }
    s.audit(uid, 'script.restore', productionId);
  });
  return scriptSource(theater, uid, productionId);
}

/**
 * Goes on with a published play whose author is gone (admins): `{ ok }`; again it changes nothing. The
 * working copy begins anew at the last edition and is open. What the author had not published is put
 * aside unread, for them, should they come back.
 */
export function reopenScript(theater, uid, productionId) {
  const s = theater.store;
  return s.transaction(() => {
    const a = theater.account(uid, true), p = appProduction(theater, a, productionId);
    if (p.scriptSource !== 'app' || !p.scriptEdition) fail(404, 'Für dieses Stück gibt es kein Drehbuch.', 'no_script');
    if (!isPrivate(s, p)) return { ok: true };
    if (!isLeft(s, p)) privateScript();
    const script = load(s, p.id), last = lastEdition(s, p.id), { edition } = last, { source: old } = storedVersion(s, a, p.id, { edition }), { source: now } = script, seq = script.seq + 1, at = new Date(+theater.clock()).toISOString();
    s.db.prepare("UPDATE script_backups SET kind='sealed' WHERE production_id=? AND kind='restore'").run(p.id);
    backup(s, p.id, 'sealed', a.personId, at, { seq: script.seq, scenes: playedScenes(now), blocks: playedBlocks(now), source: { ...now, cards: [] } });
    // An insert under the id of something deleted would bring back what it was. The cards stay where they are, closed.
    s.db.prepare("DELETE FROM script_gone WHERE production_id=? AND type IN ('block','scene','role','note')").run(p.id);
    // Nobody can ask for the changes from before `resetSeq`.
    save(s, p.id, { ...script, seq, resetSeq: seq, source: { ...old, cards: now.cards } }, at);
    const meta = editionMeta(last);
    s.db.prepare('UPDATE script_editions SET seq=?, published=? WHERE production_id=? AND edition=?').run(seq, JSON.stringify(fullEditionMeta(meta.auto ?? [], meta.origin)), p.id, edition);
    openCopy(s, p.id);
    s.audit(uid, 'script.reopen', p.id);
    return { ok: true };
  });
}

/**
 * Takes a play over from the old Skript service (admins): `{ edition, revision, scenes, blocks,
 * notes }`, where `notes` say what is odd about the table. Needs the service only now, once.
 */
export async function takeOverScript(theater, uid, productionId, scriptService) {
  const s = theater.store;
  const check = () => {
    const a = theater.account(uid, true), p = s.get('productions', productionId);
    if (!p || !theater.seesProduction(a, p)) fail(404, 'Produktion nicht gefunden.');
    if (p.scriptSource === 'app' && !p.scriptEdition && !seesScript(s, a, p)) secretScript();
    if (p.scriptSource === 'app') fail(409, 'Dieses Stück ist schon in der App.', 'already_taken_over');
    return p;
  };
  check();
  if (!scriptService?.configured || !scriptService.getRows) fail(409, 'Die bisherige Drehbuchquelle ist nicht eingerichtet. Ohne sie lässt sich das Stück nicht übernehmen.', 'script_not_configured');
  let rows;
  try { rows = await scriptService.getRows(productionId); }
  catch (error) {
    if (!(error instanceof ScriptServiceError)) throw error;
    fail(503, 'Die bisherige Drehbuchquelle antwortet gerade nicht richtig. Es wurde nichts geändert, bitte später erneut versuchen.', 'script_unavailable');
  }
  if (!rows.some(row => row.Szene !== '0')) fail(409, 'Die Tabelle dieses Stücks ist leer. Es wurde nichts geändert.', 'empty_script');
  return s.transaction(() => {
    const p = check(), a = theater.account(uid, true), at = new Date(+theater.clock()).toISOString(), stored = s.get('scripts', productionId);
    const taken = sourceFromRows(productionId, rows, { at, aliases: new Map((stored?.roles ?? []).map(r => [r.id, r.directionAliases ?? []])) });
    if (taken.difference) { console.error('Takeover differs from the import:', productionId, toScriptDocument(productionId, rows).revision, taken.difference); fail(409, `Die Übernahme ergäbe ein anderes Drehbuch. Es wurde nichts geändert. Erste Abweichung: ${taken.difference}.`, 'takeover_differs'); }
    const { source, document, auto, origin, notes } = taken;
    // For good and without a way back, so it only takes what an admin could look at: a changed line
    // loses its notes, a table that arrived incomplete would lose scenes.
    if (stored && stored.revision !== document.revision) fail(409, 'Die Tabelle hat sich seit dem letzten Import geändert. Es wurde nichts übernommen. Bitte importiere das Drehbuch zuerst neu und sieh es dir an.', 'changed_since_import');
    start(s, productionId, { personId: a.personId, at });
    const cast = recast(s, p, source, {});
    save(s, productionId, { seq: 1, resetSeq: 1, formerCasting: cast.formerCasting, stored: new Map(), source }, at);
    insertEdition(s, productionId, { edition: 1, seq: 1, personId: a.personId, at, note: 'Aus der Tabelle übernommen', source, published: { auto, origin } });
    backup(s, productionId, 'takeover', a.personId, at, rows);
    release(s, p, document, cast.fields);
    s.audit(uid, 'script.takeover', productionId);
    return { edition: 1, revision: document.revision, scenes: playedScenes(source), blocks: playedBlocks(source), notes };
  });
}

/** The table a play was taken over from, or null for one that began in the app. */
export function takeoverRows(s, productionId) {
  const row = s.db.prepare("SELECT data FROM script_backups WHERE production_id=? AND kind='takeover'").get(productionId);
  return row ? JSON.parse(row.data) : null;
}

// --- cleaning up ---

/** Forgets who wrote what and who was wished for a part; the script itself stays (forgetMember). */
export function forgetScriptAuthor(s, personId) {
  for (const table of ['script_batches', 'script_editions', 'script_backups']) s.db.prepare(`UPDATE ${table} SET person_id=NULL WHERE person_id=?`).run(personId);
  s.db.prepare('UPDATE script_sources SET created_by=NULL WHERE created_by=?').run(personId);
  forgetRemarkAuthor(s, personId);
  // Members are numbers, but text in the `people` of a card. `set` of an update names the field even when nobody is left.
  const wished = card => card?.people?.some(id => Number(id) === personId) === true;
  const unwish = (card, isSet = false) => { if (!wished(card)) return false; card.people = card.people.filter(id => Number(id) !== personId); if (!card.people.length && !isSet) delete card.people; return true; };
  const forgetAuthor = note => note?.by === personId && ((note.by = null), true);
  const inOp = op => (op.op === 'note.insert' ? forgetAuthor(op) : op.op === 'card.insert' ? unwish(op) : op.op === 'card.update' && unwish(op.set, true));
  const inRejected = ({ type, current }) => (type === 'note' ? forgetAuthor(current) : type === 'card' && unwish(current));
  const change = (list, forget) => list.map(forget).includes(true);
  for (const row of s.db.prepare(`SELECT production_id, seq, ops, rejected FROM script_batches WHERE instr(ops, '"note.insert"') OR instr(rejected, '"note"') OR instr(ops, '"people"') OR instr(rejected, '"people"')`).all()) {
    const ops = JSON.parse(row.ops), rejected = JSON.parse(row.rejected);
    const changed = [change(ops, inOp), change(rejected, inRejected)];
    if (changed.includes(true)) s.db.prepare('UPDATE script_batches SET ops=?, rejected=? WHERE production_id=? AND seq=?').run(JSON.stringify(ops), JSON.stringify(rejected), row.production_id, row.seq);
  }
  for (const row of s.db.prepare("SELECT id, data FROM script_backups WHERE kind='sealed'").all()) {
    const data = JSON.parse(row.data);
    if (change(data.source.notes, forgetAuthor)) s.db.prepare('UPDATE script_backups SET data=? WHERE id=?').run(JSON.stringify(data), row.id);
  }
  s.db.prepare("UPDATE script_gone SET entry=json_set(entry, '$.by', NULL) WHERE type='note' AND json_extract(entry, '$.by')=?").run(personId);
  for (const row of s.db.prepare(`SELECT production_id, id, entry FROM script_gone WHERE type='card' AND instr(entry, '"people"')`).all()) {
    const card = JSON.parse(row.entry);
    if (unwish(card)) s.db.prepare("UPDATE script_gone SET entry=? WHERE production_id=? AND type='card' AND id=?").run(JSON.stringify(card), row.production_id, row.id);
  }
  for (const row of s.db.prepare('SELECT production_id, head FROM script_sources').all()) {
    const head = JSON.parse(row.head), former = Object.entries(head.formerCasting ?? {}).filter(([, id]) => id !== personId);
    if (head.notes.some(n => n.by === personId) || former.length !== Object.keys(head.formerCasting ?? {}).length) {
      for (const n of head.notes) forgetAuthor(n);
      if (former.length) head.formerCasting = Object.fromEntries(former); else delete head.formerCasting;
      s.db.prepare('UPDATE script_sources SET head=? WHERE production_id=?').run(JSON.stringify(head), row.production_id);
    }
    if (head.cards?.some(wished)) unwishCards(s, row.production_id, personId);
  }
}
/**
 * Takes somebody out of the wishes of a script. Other than the author of a note, that is a field
 * people edit: a device that heard nothing of it would go on showing them, and send them back with
 * the next wish. So it is a change like any other, made by nobody, and open devices follow it.
 */
function unwishCards(s, productionId, personId) {
  const script = load(s, productionId), draft = new ScriptDraft(script.source), ops = draft.forgetPerson(personId), seq = script.seq + 1, at = new Date().toISOString(), last = lastEdition(s, productionId);
  save(s, productionId, { ...script, seq, source: draft.source }, at);
  s.db.prepare('INSERT INTO script_batches VALUES(?,?,?,?,?,?,?,?)').run(productionId, seq, `forgotten-${randomUUID()}`, '', null, at, JSON.stringify(ops), '[]');
  // Nothing the ensemble could see.
  if (last?.seq === script.seq) s.db.prepare('UPDATE script_editions SET seq=? WHERE production_id=? AND edition=?').run(seq, productionId, last.edition);
}

/** Deletes changes from before `before` and the traces of what they deleted. Returns how many. */
export function purgeScriptChanges(s, before) {
  const removed = Number(s.db.prepare('DELETE FROM script_batches WHERE at < ?').run(before).changes);
  if (removed) s.db.prepare('DELETE FROM script_gone WHERE seq < (SELECT coalesce(min(b.seq), (SELECT seq + 1 FROM script_sources x WHERE x.production_id = script_gone.production_id)) FROM script_batches b WHERE b.production_id = script_gone.production_id)').run();
  return removed;
}
