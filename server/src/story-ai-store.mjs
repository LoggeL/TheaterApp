// Persisted last completed runs of "KI-Hilfe" (docs/script-editor.md): one row per play, action and
// scope (`''` for whole-script actions, the scene id for `proofread`). Strictly private to the story's
// owner (`owner_uid`); cleared when the draft or the owner's account is deleted, and after 90 days.

const tableSql = `
  CREATE TABLE IF NOT EXISTS script_ai_runs(
    production_id TEXT NOT NULL,
    owner_uid TEXT NOT NULL,
    action TEXT NOT NULL,
    scope TEXT NOT NULL,
    at TEXT NOT NULL,
    seq INTEGER NOT NULL,
    text_hash TEXT NOT NULL,
    result TEXT NOT NULL,
    PRIMARY KEY(production_id, action, scope)
  );
  CREATE INDEX IF NOT EXISTS script_ai_runs_owner ON script_ai_runs(owner_uid);
  CREATE INDEX IF NOT EXISTS script_ai_runs_at ON script_ai_runs(at);
`;

export const createAiTables = db => db.exec(tableSql);

const decode = row => row && {
  productionId: row.production_id,
  ownerUid: row.owner_uid,
  action: row.action,
  scope: row.scope,
  at: row.at,
  seq: row.seq,
  textHash: row.text_hash,
  result: JSON.parse(row.result),
};

/** Stores the latest completed run for `(productionId, action, scope)`. */
export function saveAiRun(s, { productionId, ownerUid, action, scope, at, seq, textHash, result }) {
  s.db.prepare(
    `INSERT INTO script_ai_runs(production_id, owner_uid, action, scope, at, seq, text_hash, result)
     VALUES(?,?,?,?,?,?,?,?)
     ON CONFLICT(production_id, action, scope) DO UPDATE SET
       owner_uid=excluded.owner_uid, at=excluded.at, seq=excluded.seq,
       text_hash=excluded.text_hash, result=excluded.result`,
  ).run(productionId, ownerUid, action, scope, at, seq, textHash, JSON.stringify(result));
}

/** All saved runs of a play for its owner, newest first. */
export function listAiRuns(s, productionId, ownerUid) {
  return s.db.prepare(
    'SELECT * FROM script_ai_runs WHERE production_id=? AND owner_uid=? ORDER BY at DESC, action ASC, scope ASC',
  ).all(productionId, ownerUid).map(decode);
}

/** One saved run of a play for its owner, or null. */
export function getAiRun(s, productionId, ownerUid, action, scope) {
  return decode(
    s.db.prepare(
      'SELECT * FROM script_ai_runs WHERE production_id=? AND owner_uid=? AND action=? AND scope=?',
    ).get(productionId, ownerUid, action, scope) ?? null,
  );
}

/** Removes all saved AI runs for a play (when its draft is deleted). */
export const forgetAiRuns = (s, productionId) => s.db.prepare('DELETE FROM script_ai_runs WHERE production_id=?').run(productionId);

/** Removes all saved AI runs of an account that is deleted. */
export const forgetAiRunsOf = (s, ownerUid) => s.db.prepare('DELETE FROM script_ai_runs WHERE owner_uid=?').run(ownerUid);

/** Removes scene-scoped AI runs when a scene is gone. */
export const forgetAiSceneRuns = (s, productionId, sceneId) => s.db.prepare(
  "DELETE FROM script_ai_runs WHERE production_id=? AND action='proofread' AND scope=?",
).run(productionId, sceneId);

/** Removes saved AI runs older than `before` (ISO timestamp); returns how many. */
export const purgeAiRuns = (s, before) => Number(s.db.prepare('DELETE FROM script_ai_runs WHERE at < ?').run(before).changes);

/**
 * Cleans up leftover AI runs at server startup (after `takeOverAccess`): plays without a script or
 * story, mismatched owners, runs predating a recreated story, deleted accounts, or deleted scenes.
 */
export function tidyAiRuns(s) {
  const plays = s.db.prepare('SELECT DISTINCT production_id FROM script_ai_runs').all().map(r => r.production_id);
  for (const id of plays) {
    const source = s.db.prepare('SELECT head FROM script_sources WHERE production_id=?').get(id);
    const story = s.db.prepare('SELECT owner_uid, created_at FROM script_stories WHERE production_id=?').get(id);
    if (!source || !story || !story.owner_uid || !s.account(story.owner_uid)) {
      forgetAiRuns(s, id);
      continue;
    }
    s.db.prepare('DELETE FROM script_ai_runs WHERE production_id=? AND (owner_uid<>? OR at<?)').run(id, story.owner_uid, story.created_at);
    const sceneIds = new Set((JSON.parse(source.head).scenes ?? []).map(x => x.id));
    for (const { scope } of s.db.prepare("SELECT scope FROM script_ai_runs WHERE production_id=? AND action='proofread'").all(id)) {
      if (!sceneIds.has(scope)) forgetAiSceneRuns(s, id, scope);
    }
  }
}
