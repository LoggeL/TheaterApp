import { AppError } from './theater.mjs';
import { headingId } from './script-document.mjs';
import { remarksChanged, standOf } from './scene-shares.mjs';
import { notShared, ownsStory, person, present, publicRemark } from './story-access.mjs';

// What reviewers write about the scenes an author lets them read (docs/story-writer.md). A reviewer has
// only their own remarks; all of them, with names, are for the author. Nobody else sees any, neither
// the ensemble that reads the scene nor admins.

export const remarkLimits = Object.freeze({ text: 2000, quote: 300, perPerson: 500 });
const fail = (status, message, code) => { throw new AppError(status, message, code); };
/** The beginning of a line is enough to know it by. */
const quoted = text => text.length > remarkLimits.quote ? `${text.slice(0, remarkLimits.quote).replace(/[\ud800-\udbff]$/, '').trimEnd()}…` : text;
const remarkOf = (s, productionId, id) => s.db.prepare('SELECT * FROM script_remarks WHERE production_id=? AND id=?').get(productionId, id);

/** The scenes a reviewer can remark on now. The answer is the same for a play that does not exist. */
function reviewed(theater, uid, productionId) {
  const a = theater.account(uid), shared = present(theater.store, a, productionId) ?? notShared();
  if (!shared.reviewer) fail(403, 'Anmerkungen schreiben können hier nur Reviewer.', 'not_a_reviewer');
  return { a, scenes: shared.scenes };
}

/** Writes a remark on a line or a whole scene, or changes one's own with this `id`: `{ remark }`. */
export function writeRemark(theater, uid, productionId, { id, sceneId, blockId = null, text }) {
  const s = theater.store;
  return s.transaction(() => {
    const { a, scenes } = reviewed(theater, uid, productionId), old = typeof id === 'string' ? remarkOf(s, productionId, id) : undefined;
    if (typeof id !== 'string' || !/^[\w.:-]{1,100}$/.test(id) || (old && old.uid !== a.uid)) fail(400, 'Die Anmerkung hat keine gültige Kennung.');
    if (typeof text !== 'string' || !text.trim()) fail(400, 'Bitte schreib erst etwas.');
    const words = text.trim(), at = new Date(+theater.clock()).toISOString();
    if (words.length > remarkLimits.text) fail(413, `Eine Anmerkung darf höchstens ${remarkLimits.text} Zeichen haben.`);
    // The same for a scene that was never there: whoever guesses learns nothing.
    const scene = old?.scene_id ?? sceneId;
    if (!scenes.some(x => x.id === scene)) notShared();
    if (old) {
      if (old.text === words) return { remark: publicRemark(old) };
      // It stays where it was, with the words it was about. Changed, it is open again.
      s.db.prepare('UPDATE script_remarks SET text=?, at=?, done=0 WHERE production_id=? AND id=?').run(words, at, productionId, id);
    } else {
      if (s.db.prepare('SELECT count(*) AS n FROM script_remarks WHERE production_id=? AND uid=?').get(productionId, a.uid).n >= remarkLimits.perPerson) fail(413, `Zu einem Stück gehen höchstens ${remarkLimits.perPerson} Anmerkungen.`);
      const stand = standOf(s, productionId, scene), whole = blockId === null || blockId === headingId(scene, stand), line = whole ? null : stand.blocks.find(b => b.id === blockId);
      if (!whole && !line) fail(409, 'Diese Zeile gibt es im freigegebenen Stand nicht mehr. Schreib deine Anmerkung zur ganzen Szene.', 'line_gone');
      s.db.prepare('INSERT INTO script_remarks VALUES(?,?,?,?,?,?,?,?,?,0)').run(productionId, id, a.uid, a.personId, scene, line?.id ?? null, quoted(line?.text ?? ''), words, at);
    }
    remarksChanged(s, productionId);
    return { remark: publicRemark(remarkOf(s, productionId, id)) };
  });
}

/** Deletes one's own remark; one that is not there is as good as deleted. */
export function removeRemark(theater, uid, productionId, id) {
  const s = theater.store;
  return s.transaction(() => {
    const { a, scenes } = reviewed(theater, uid, productionId), old = remarkOf(s, productionId, id);
    if (old?.uid === a.uid) {
      if (!scenes.some(x => x.id === old.scene_id)) notShared();
      s.db.prepare('DELETE FROM script_remarks WHERE production_id=? AND id=?').run(productionId, id);
      remarksChanged(s, productionId);
    }
    return { ok: true };
  });
}

function author(theater, uid, productionId) {
  if (!ownsStory(theater.store, theater.account(uid), productionId)) fail(404, 'Anmerkungen sieht nur, wem das Stück gehört.', 'not_your_story');
}
const withName = (s, r) => ({ ...publicRemark(r), by: person(s, r.person_id) });

/** All remarks on a play, the oldest first. */
export function storyRemarks(theater, uid, productionId) {
  author(theater, uid, productionId);
  return { remarks: theater.store.db.prepare('SELECT * FROM script_remarks WHERE production_id=? ORDER BY at, id').all(productionId).map(r => withName(theater.store, r)) };
}
/** Ticks a remark off, or opens it again: `{ remark }`. */
export function finishRemark(theater, uid, productionId, id, { done }) {
  const s = theater.store;
  return s.transaction(() => {
    author(theater, uid, productionId);
    if (typeof done !== 'boolean') fail(400, 'Ungültige Angabe, ob die Anmerkung erledigt ist.');
    const old = remarkOf(s, productionId, id) ?? fail(404, 'Diese Anmerkung wurde inzwischen gelöscht.', 'remark_gone');
    if ((old.done === 1) !== done) { s.db.prepare('UPDATE script_remarks SET done=? WHERE production_id=? AND id=?').run(done ? 1 : 0, productionId, id); remarksChanged(s, productionId); }
    return { remark: withName(s, remarkOf(s, productionId, id)) };
  });
}
