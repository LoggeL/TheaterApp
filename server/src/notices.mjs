import { AppError } from './theater.mjs';
import { adventNotice } from './runner-advent.mjs';

// Server notices (`serverNotices`): a small app-wide popup whose text and time come from the
// server, shown once per person when the app opens, so a notice needs no app release.
//
// - GET /notices: `{ notices: [{ id, title, points, button?, startsAt, endsAt }] }`, the caller's
//   due notices not confirmed yet, oldest first. A notice is only handed out inside its window:
//   before `startsAt` neither its id nor its text leaves the server.
// - PUT /notices/seen `{ id }`: the person confirmed the notice; it never comes again. Only a due
//   notice can be confirmed (else 404). Remembered per person in `noticesSeen`
//   (`{ personId, seen: { [id]: at } }`), removed with the person.
// - The app knows nothing of the content: it shows title, points and button as they come.
// - Sources so far: the rules of the Advent calendar (`adventNotice` in catalog.json, see
//   runner-advent.mjs).

export const noticesSeenKind = 'noticesSeen';
const fail = (status, message, code) => { throw new AppError(status, message, code); };
const idPattern = /^[a-z0-9][a-z0-9-]{0,63}$/;

/** The notices due at [at], oldest first. */
export function dueNotices(t, at) {
  const calendar = t.runnerBaseCatalog?.adventCalendar ?? t.runnerCatalog?.adventCalendar;
  return [adventNotice(calendar, at)].filter(Boolean).sort((a, b) => a.startsAt.localeCompare(b.startsAt));
}

const seenOf = (t, personId) => t.store.get(noticesSeenKind, personId) ?? { personId, seen: {} };

/** GET /notices: the caller's due notices not confirmed yet. */
export function notices(t, uid) {
  const seen = seenOf(t, t.account(uid).personId).seen;
  return { notices: dueNotices(t, t.clock()).filter(n => !Object.hasOwn(seen, n.id)) };
}

/** PUT /notices/seen `{ id }`: the caller confirmed the due notice [id]. */
export function noticeSeen(t, uid, b) {
  if (typeof b?.id !== 'string' || !idPattern.test(b.id)) fail(400, 'Ungültiger Hinweis.');
  return t.store.transaction(() => {
    const personId = t.account(uid).personId, at = t.clock();
    if (!dueNotices(t, at).some(n => n.id === b.id)) fail(404, 'Diesen Hinweis gibt es gerade nicht.');
    const record = seenOf(t, personId);
    if (!Object.hasOwn(record.seen, b.id)) t.store.put(noticesSeenKind, personId, { ...record, seen: { ...record.seen, [b.id]: at.toISOString() } });
    return notices(t, uid);
  });
}

/** Deleting a person removes what they confirmed. */
export function forgetNotices(s, personId) { s.delete(noticesSeenKind, personId); }
