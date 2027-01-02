import test from 'node:test';
import assert from 'node:assert/strict';
import { Store } from '../src/store.mjs';
import { Theater, apiFeatures } from '../src/theater.mjs';
import { createHttpServer } from '../src/http.mjs';

function setup(t) {
  const store = new Store(); t.after(() => store.close());
  const app = new Theater(store, { bootstrapEmail: 'admin@example.com', clock: () => new Date('2026-09-12T12:00:00Z') });
  app.session({ uid: 'admin', name: 'Admin', email: 'admin@example.com', email_verified: true });
  let sequence = 0;
  const action = (body, uid = 'admin', key = `test-${++sequence}`) => app.action(uid, body, key);
  const memberId = action({ action: 'member.save', name: 'Sam' }).id;
  app.session({ uid: 'sam', name: 'Sam', email: 'sam@example.com', email_verified: true });
  const approve = () => action({ action: 'account.approve', uid: 'sam', personId: memberId, version: 1, role: 'member' });
  const event = () => action({ action: 'event.save', title: 'Szenenprobe', startsAt: '2026-09-17T17:00:00Z', endsAt: '2026-09-17T19:00:00Z', place: 'Kolpingheim' }).id;
  return { store, app, action, memberId, approve, event };
}

test('pending accounts cannot read data or approve themselves', t => {
  const { app, action, memberId } = setup(t);
  assert.throws(() => app.snapshot('sam'), { status: 403 });
  assert.throws(() => action({ action: 'account.approve', uid: 'sam', personId: memberId, version: 1, role: 'admin' }, 'sam'), { status: 403 });
});
test('unverified email cannot bootstrap admin or receive approval', t => {
  const { app, action, memberId, store } = setup(t);
  app.session({ uid: 'unverified', email: 'admin@example.com', email_verified: false });
  assert.equal(store.account('unverified').status, 'pending');
  assert.throws(() => action({ action: 'account.approve', uid: 'unverified', personId: memberId, version: 1, role: 'member' }), { status: 409 });
});
test('approval preserves person identity and prevents duplicate linking', t => {
  const { app, action, approve, memberId, store } = setup(t); approve();
  assert.equal(app.snapshot('sam').user.personId, memberId);
  app.session({ uid: 'duplicate', email: 'different@example.com', email_verified: true });
  assert.throws(() => action({ action: 'account.approve', uid: 'duplicate', personId: memberId, version: 1, role: 'member' }), { status: 409 });
  assert.equal(store.account('duplicate').status, 'pending');
  assert.equal(store.account('duplicate').personId, null);
  assert.throws(approve, { status: 409 });
});
test('suspended accounts stay suspended when logging in again', t => {
  const { app, action, approve } = setup(t); approve();
  action({ action: 'account.status', uid: 'sam', status: 'suspended', version: 2 });
  assert.throws(() => app.snapshot('sam'), { status: 403 });
  assert.equal(app.session({ uid: 'sam', email: 'sam@example.com', email_verified: true }).status, 'suspended');
});
test('an old undo cannot erase a commitment, but an explicit decline still works', t => {
  const { app, store, action, approve, event, memberId } = setup(t); approve();
  const eventId = event();
  const respond = status => action({ action: 'attendance', eventId, status }, 'sam');
  for (const status of ['yes', 'late']) {
    respond(status);
    const saved = store.get('responses', `${eventId}:${memberId}`);
    assert.throws(() => respond('open'), { status: 409, code: 'closed', message: /Kann nicht/ });
    assert.deepEqual(store.get('responses', `${eventId}:${memberId}`), saved);
    assert.ok(app.eventDetails('admin', eventId).responses.some(r => r.personId === memberId && r.status === status));
    assert.deepEqual(app.committedIds(store.get('events', eventId)), [memberId]);
    respond('no');
    assert.equal(app.snapshot('sam').attendanceByEvent[eventId], 'no');
    respond('open');
    assert.equal(app.snapshot('sam').attendanceByEvent[eventId], 'open');
  }
  assert.equal(store.db.prepare("SELECT count(*) AS n FROM audit WHERE actor='sam' AND action='attendance'").get().n, 6);
});
test('late arrival is persisted and cleared when changing response', t => {
  const { app, action, approve, event } = setup(t); approve(); const eventId = event();
  action({ action: 'attendance', eventId, status: 'late', expectedArrivalAt: '2026-09-17T17:30:00Z' }, 'sam');
  let snapshot = app.snapshot('sam');
  assert.equal(snapshot.attendanceByEvent[eventId], 'late');
  assert.equal(snapshot.expectedArrivals[eventId], '2026-09-17T17:30:00.000Z');
  assert.deepEqual(app.snapshot('admin').checkinsByEvent, {});
  action({ action: 'attendance', eventId, status: 'yes', expectedArrivalAt: '2026-09-17T17:30:00Z' }, 'sam');
  snapshot = app.snapshot('sam'); assert.equal(snapshot.expectedArrivals[eventId], null);
});
test('late arrival validates both schedule bounds, including unknown time', t => {
  const { app, action, approve, event } = setup(t); approve(); const eventId = event();
  for (const time of ['2026-09-17T16:30:00Z', '2026-09-17T19:30:00Z', 'invalid']) assert.throws(() => action({ action: 'attendance', eventId, status: 'late', expectedArrivalAt: time }, 'sam'), { status: 400 });
  action({ action: 'attendance', eventId, status: 'late' }, 'sam');
  assert.equal(app.snapshot('sam').expectedArrivals[eventId], null);
});
test('idempotent retries do not create duplicate messages and keys cannot change payload', t => {
  const { store, action } = setup(t);
  const body = { action: 'message.send', title: 'Probe', body: 'Bitte Text mitbringen.', audience: 'all' };
  const one = action(body, 'admin', 'same-key'), two = action(body, 'admin', 'same-key');
  assert.deepEqual(one, two); assert.equal(store.all('messages').length, 1);
  assert.throws(() => action({ ...body, title: 'Changed' }, 'admin', 'same-key'), { status: 409 });
});
test('check-in edits are per person, preserve unknown state and reject stale batches atomically', t => {
  const { app, store, action, event, memberId } = setup(t); const eventId = event();
  action({ action: 'checkin.save', eventId, members: [{ id: memberId, present: null, version: 0 }] });
  assert.equal(app.snapshot('admin').checkinsByEvent[eventId][memberId], null);
  assert.throws(() => action({ action: 'checkin.save', eventId, members: [{ id: 1, present: true, version: 0 }, { id: memberId, present: false, version: 0 }] }), { status: 409 });
  assert.equal(store.get('checkins', `${eventId}:1`), null);
  action({ action: 'checkin.save', eventId, members: [{ id: memberId, present: true, version: 1 }] });
  assert.equal(app.snapshot('admin').checkinsByEvent[eventId][memberId], true);
});
test('member cannot send notices or edit schedules and sees only addressed notices', t => {
  const { app, action, approve } = setup(t); approve();
  assert.throws(() => action({ action: 'message.send', title: 'X', body: 'X' }, 'sam'), { status: 403 });
  // Without the right "Termine verwalten" a member plans no events.
  assert.throws(() => action({ action: 'event.save', title: 'X', startsAt: '2026-09-17T17:00:00Z', endsAt: '2026-09-17T19:00:00Z' }, 'sam'), { status: 403 });
  assert.throws(() => action({ action: 'checkin.save', eventId: 'x', members: [] }, 'sam'), { status: 403 });
  action({ action: 'message.send', title: 'Privat', body: 'Nur Leitung', audience: 'selected', recipientPersonIds: [1] });
  assert.equal(app.snapshot('sam').messages.length, 0);
  assert.equal(app.snapshot('admin').messages.length, 1);
});
test('changing a schedule clears invalid expected arrivals', t => {
  const { app, action, event, approve } = setup(t); approve(); const eventId = event();
  action({ action: 'attendance', eventId, status: 'late', expectedArrivalAt: '2026-09-17T17:30:00Z' }, 'sam');
  action({ action: 'event.save', id: eventId, version: 1, title: 'Spätere Probe', startsAt: '2026-09-17T18:00:00Z', endsAt: '2026-09-17T20:00:00Z' });
  assert.equal(app.snapshot('sam').attendanceByEvent[eventId], 'late');
  assert.equal(app.snapshot('sam').expectedArrivals[eventId], null);
});
test('HTTP rejects missing and invalid tokens; pending user can only read their own access state', async t => {
  const { app } = setup(t);
  const server = createHttpServer({ theater: app, verifyToken: async token => { if (token !== 'sam-token') throw Error('invalid'); return { uid: 'sam', email: 'sam@example.com', email_verified: true }; } });
  await new Promise(r => server.listen(0, '127.0.0.1', r));
  t.after(() => new Promise(r => server.close(r)));
  const base = `http://127.0.0.1:${server.address().port}/api/mobile/v1`;
  assert.equal((await fetch(`${base}/snapshot/`)).status, 401);
  assert.equal((await fetch(`${base}/snapshot/`, { headers: { Authorization: 'Bearer wrong' } })).status, 401);
  assert.equal((await fetch(`${base}/snapshot/`, { headers: { Authorization: 'Bearer sam-token' } })).status, 403);
  const status = await fetch(`${base}/auth/session/`, { headers: { Authorization: 'Bearer sam-token' } });
  assert.equal(status.status, 200); assert.equal((await status.json()).user.status, 'pending');
});

test('event descriptions and all additional types survive editing and snapshots', t => {
  const { action, app, store, approve } = setup(t); approve();
  for (const type of ['readthrough', 'dress', 'meeting', 'workshop', 'setup', 'teardown', 'social']) {
    const e = action({ action: 'event.save', title: 'Termin', description: 'Bitte Werkzeug mitbringen.\nTreffpunkt: Eingang', type, startsAt: '2026-09-17T17:00:00Z', endsAt: '2026-09-17T19:00:00Z' }).id;
    assert.equal(app.snapshot('sam').events.find(x => x.id === e).type, type);
    assert.equal(store.get('events', e).description, 'Bitte Werkzeug mitbringen.\nTreffpunkt: Eingang');
    action({ ...store.get('events', e), action: 'event.save', title: 'Geändert' });
    assert.equal(app.snapshot('sam').events.find(x => x.id === e).description, 'Bitte Werkzeug mitbringen.\nTreffpunkt: Eingang');
  }
});

test('custom multiple person roles preserve identity and cannot grant admin access', t => {
  const { action, app, store, memberId, approve } = setup(t); approve();
  const roleId = action({ action: 'personRole.save', name: 'Requisite' }).id;
  assert.throws(() => action({ action: 'personRole.save', name: 'Admin' }, 'sam'), { status: 403 });
  assert.throws(() => action({ action: 'personRole.save', name: 'requisite' }), { status: 409 });
  action({ ...store.get('members', memberId), action: 'member.save', roleIds: ['role-1', roleId, roleId] });
  assert.deepEqual(app.snapshot('sam').user.roleIds, ['role-1', roleId]);
  assert.equal(app.snapshot('sam').user.role, 'member');
  assert.throws(() => action({ action: 'personRole.delete', id: roleId, version: 1 }), { status: 409 });
  action({ action: 'personRole.save', id: roleId, version: 1, name: 'Requisite & Ausstattung' });
  assert.equal(app.snapshot('sam').personRoles.find(r => r.id === roleId).name, 'Requisite & Ausstattung');
  assert.throws(() => action({ ...store.get('members', memberId), action: 'member.save', roleIds: ['unknown'] }), { status: 400 });
  action({ ...store.get('members', memberId), action: 'member.save', roleIds: [] });
  action({ action: 'personRole.delete', id: roleId, version: 2 });
  assert.equal(store.get('personRoles', roleId), null);
});

test('general polls accept one replaceable vote per person and enforce closure and deadlines', t => {
  const { action, app, store, approve } = setup(t); approve();
  const body = { action: 'poll.save', title: 'Welches Essen?', description: 'Für unser Fest', options: [{ label: 'Pizza' }, { label: 'Pasta' }], closesAt: '2026-09-13T12:00:00Z' };
  assert.throws(() => action(body, 'sam'), { status: 403 });
  assert.throws(() => action({ ...body, options: [{ label: 'Pizza' }, { label: 'pizza' }] }), { status: 400 });
  const pollId = action(body).id, p = store.get('polls', pollId);
  const vote = { action: 'poll.vote', pollId, optionId: p.options[0].id };
  action(vote, 'sam', 'one-vote'); action(vote, 'sam', 'one-vote');
  assert.equal(app.snapshot('sam').polls[0].totalVotes, 1);
  action({ ...vote, optionId: p.options[1].id }, 'sam');
  const result = app.snapshot('sam').polls[0];
  assert.deepEqual(result.options.map(o => o.votes), [0, 1]);
  assert.equal(result.choice, p.options[1].id);
  assert.equal(JSON.stringify(app.snapshot('admin').polls).includes('"personId"'), false);
  assert.throws(() => action({ ...vote, optionId: 'foreign' }, 'sam'), { status: 400 });
  assert.throws(() => action({ ...body, id: pollId, version: 1, options: [{ label: 'Suppe' }, { label: 'Pasta' }] }), { status: 409 });
  action({ action: 'poll.close', id: pollId, version: 1 });
  assert.throws(() => action(vote, 'sam'), { status: 409 });
  assert.equal(app.snapshot('sam').polls[0].closed, true);
  action({ action: 'poll.close', id: pollId, version: 2, closed: false });
  assert.equal(app.snapshot('sam').polls[0].closed, false);
  const expired = { ...store.get('polls', pollId), closesAt: '2026-09-11T12:00:00Z' };
  store.put('polls', pollId, expired);
  assert.throws(() => action(vote, 'sam'), { status: 409 });
  assert.equal(app.snapshot('sam').polls[0].closed, true);
  assert.equal(store.all('events').length, 0);
});
test('declining and withdrawing close one hour before start, confirming stays open', t => {
  const { action, approve, store } = setup(t); approve();
  const eventId = action({ action: 'event.save', title: 'Hauptprobe', startsAt: '2026-09-12T13:00:00Z', endsAt: '2026-09-12T15:00:00Z' }).id;
  for (const status of ['no', 'open']) assert.throws(() => action({ action: 'attendance', eventId, status }, 'sam'), { status: 409 });
  action({ action: 'attendance', eventId, status: 'yes' }, 'sam');
  action({ action: 'attendance', eventId, status: 'late' }, 'sam');
  action({ action: 'absence.create', from: '2026-09-12', to: '2026-09-12' }, 'sam');
  assert.equal(store.get('responses', `${eventId}:${store.account('sam').personId}`).status, 'late');
  const later = action({ action: 'event.save', title: 'Abendprobe', startsAt: '2026-09-12T13:00:01Z', endsAt: '2026-09-12T15:00:00Z' }).id;
  action({ action: 'attendance', eventId: later, status: 'no' }, 'sam');
});
test('role audiences limit events, polls and messages for members', t => {
  const { app, action, approve, memberId } = setup(t); approve();
  const tech = action({ action: 'personRole.save', name: 'Licht' }).id;
  const cast = action({ action: 'personRole.save', name: 'Chor' }).id;
  assert.throws(() => action({ action: 'poll.save', title: 'X', options: [{ label: 'Ja' }, { label: 'Nein' }], roleIds: ['missing'] }), { status: 400 });
  const eventId = action({ action: 'event.save', title: 'Lichtprobe', startsAt: '2026-09-17T17:00:00Z', endsAt: '2026-09-17T19:00:00Z', roleIds: [tech] }).id;
  const pollId = action({ action: 'poll.save', title: 'Farbe?', options: [{ label: 'Rot' }, { label: 'Blau' }], roleIds: [tech] }).id;
  assert.throws(() => action({ action: 'message.send', title: 'Kabel', body: 'Niemand hat die Rolle', audience: 'roles', roleIds: [tech] }), { status: 400 });
  action({ action: 'poll.save', title: 'Chorplan?', options: [{ label: 'Ja' }, { label: 'Nein' }], roleIds: [cast] });
  let sam = app.snapshot('sam');
  assert.equal(sam.events.length, 0); assert.equal(sam.polls.length, 0); assert.equal(sam.messages.length, 0);
  assert.throws(() => action({ action: 'attendance', eventId, status: 'yes' }, 'sam'), { status: 404 });
  assert.throws(() => action({ action: 'poll.vote', pollId, optionId: app.snapshot('admin').polls[0].options[0].id }, 'sam'), { status: 404 });
  assert.equal(app.snapshot('admin').polls.length, 2);
  action({ action: 'member.save', id: memberId, name: 'Sam', roleIds: [tech], version: app.snapshot('admin').members.find(m => m.id === memberId).version });
  action({ action: 'message.send', title: 'Kabel', body: 'Bitte mitbringen', audience: 'roles', roleIds: [tech] });
  sam = app.snapshot('sam');
  assert.deepEqual(sam.events.map(e => e.id), [eventId]);
  assert.equal(sam.polls.length, 1); assert.equal(sam.messages.length, 1);
  assert.equal(sam.notes, undefined, 'notes are no longer part of the snapshot');
  assert.throws(() => action({ action: 'note.save', title: 'Packliste', body: 'Kabel', roleIds: [tech], published: true }), { status: 400 });
  assert.throws(() => action({ action: 'note.delete', id: 'x', version: 1 }), { status: 400 });
  action({ action: 'attendance', eventId, status: 'yes' }, 'sam');
});

test('the snapshot lists the supported API features next to the existing capabilities', t => {
  const { app, approve } = setup(t); approve();
  for (const uid of ['admin', 'sam']) {
    const { capabilities, apiVersion } = app.snapshot(uid);
    assert.equal(apiVersion, 1);
    assert.deepEqual(capabilities.features, [...apiFeatures]);
    assert.deepEqual(Object.keys(capabilities).slice(0, 6), ['pushConfigured', 'emailConfigured', 'firebaseAuth', 'checkins', 'admin', 'sampleData']);
  }
  assert.deepEqual([...apiFeatures].sort(), ['absenceOutcome', 'accountPasswordResetLink', 'accountPermissions', 'accountRole', 'addressedToMe', 'autoAccept', 'calendarFeed', 'cueEditing', 'ensembleProfiles', 'errorCodes', 'eventCancel', 'eventDetailsV2', 'feedback', 'feedbackTickets', 'forms', 'lateDeclines', 'nudges', 'partialPublish', 'perfTelemetry', 'pollDelete', 'pollMultiSelect', 'pollPush', 'pollRemind', 'productionScopeEvents', 'pushSettings', 'rolePermissions', 'runnerAdminCatalog', 'runnerCalendar', 'runnerCollection', 'runnerContentReleases', 'runnerCratePoints', 'runnerCrateTargets', 'runnerDailyBonus', 'runnerDupes', 'runnerEnsemble', 'runnerEventCrates', 'runnerGageCrates', 'runnerGiftFigure', 'runnerMissions', 'runnerMonthlyGala', 'runnerMonthlyLeaderboard', 'runnerPackGoals', 'runnerReleaseSchedule', 'runnerRoleFigures', 'runnerUniqueFigures', 'runnerUnlocks', 'runnerWeekly', 'runnerWeeklyResults', 'runnerWeeklyRewards', 'sceneShares', 'scriptDraft', 'scriptEditor', 'seriesEdit', 'seriesManage', 'serverNotices', 'slotNotices', 'stageRunner', 'storyAi', 'storyShares']);
});

test('event saves explain a skipped push and message sends count their recipients', t => {
  const { app, action, approve } = setup(t); approve();
  const far = { action: 'event.save', title: 'Hauptprobe', startsAt: '2026-10-02T17:00:00Z', endsAt: '2026-10-02T19:00:00Z' };
  const id = action(far).id;
  assert.deepEqual(action({ ...far, id, version: 1, place: 'Saal', push: true }), { ok: true, id, pushQueued: false, pushSkipped: 'disabled' });
  app.pushEnabled = true;
  const result = action({ ...far, id, version: 2, place: 'Bühne', push: true });
  assert.equal(result.pushQueued, false);
  assert.equal(result.pushSkipped, 'far_future');
  // Neither date, time nor place changed: the switch alone sends nothing.
  assert.deepEqual(action({ ...far, id, version: 3, place: 'Bühne', title: 'Generalprobe', push: true }), { ok: true, id, pushQueued: false, pushSkipped: 'unchanged' });
  assert.deepEqual([action({ ...far, id, version: 4 }).pushSkipped, action({ ...far, id, version: 5, startsAt: '2026-09-20T17:00:00Z', endsAt: '2026-09-20T19:00:00Z', push: true }).pushSkipped], [null, null]);
  assert.equal(action({ action: 'message.send', title: 'Hallo', body: 'Alle', audience: 'all' }).recipients, 2);
});

test('rejections carry machine-readable codes', t => {
  const { app, action, approve, event, memberId } = setup(t);
  const code = (fn, status, value) => assert.throws(fn, e => e.status === status && e.code === value);
  code(() => app.snapshot('sam'), 403, 'access');
  approve();
  const eventId = event();
  code(() => action({ action: 'event.save', id: eventId, version: 2, title: 'X', startsAt: '2026-09-17T17:00:00Z', endsAt: '2026-09-17T19:00:00Z' }), 409, 'version_conflict');
  const locked = action({ action: 'event.save', title: 'Fest', locked: true, startsAt: '2026-09-17T17:00:00Z', endsAt: '2026-09-17T19:00:00Z' }).id;
  code(() => action({ action: 'attendance', eventId: locked, status: 'yes' }, 'sam'), 409, 'closed');
  const poolId = action({ action: 'slotPool.save', title: 'Fotos', slots: [{ startsAt: '2026-09-20T10:00:00Z', endsAt: '2026-09-20T10:15:00Z', capacity: 1 }] }).id;
  const slotId = app.snapshot('admin').slotPools[0].slots[0].id;
  action({ action: 'slot.book', poolId, slotId });
  code(() => action({ action: 'slot.book', poolId, slotId }, 'sam'), 409, 'full');
  code(() => action({ action: 'member.save', name: 'X' }, 'sam'), 403, 'forbidden');
  code(() => action({ action: 'attendance', eventId: 'missing', status: 'yes' }, 'sam'), 404, 'not_found');
  code(() => action({ action: 'attendance', eventId, status: 'maybe' }, 'sam'), 400, 'invalid');
  code(() => action({ action: 'message.remind', id: 'x' }), 409, 'push_unavailable');
  action({ action: 'member.save', name: 'Kim' }, 'admin', 'reused');
  code(() => action({ action: 'member.save', name: 'Kai' }, 'admin', 'reused'), 409, 'request_reused');
  code(() => action({ action: 'member.delete', id: memberId, version: 99 }), 409, 'version_conflict');
});

test('targets that are already gone count as done', t => {
  const { action, approve, store } = setup(t); approve();
  const id = action({ action: 'message.send', title: 'Weg', body: 'Gleich gelöscht', audience: 'all' }).id;
  action({ action: 'message.delete', id });
  assert.deepEqual(action({ action: 'message.read', id }, 'sam'), { ok: true });
  assert.deepEqual(action({ action: 'message.delete', id }), { ok: true });
  assert.deepEqual(action({ action: 'absence.delete', id: 'missing' }, 'sam'), { ok: true });
  assert.deepEqual(action({ action: 'absence.delete', id: 'missing', reopen: true }, 'sam'), { ok: true, reopenedEventIds: [] });
  // Existing but not addressed stays hidden.
  const secret = action({ action: 'message.send', title: 'Privat', body: 'Nur Leitung', audience: 'selected', recipientPersonIds: [1] }).id;
  assert.throws(() => action({ action: 'message.read', id: secret }, 'sam'), { status: 404, code: 'not_found' });
  const absence = action({ action: 'absence.create', from: '2026-09-20', to: '2026-09-21' }, 'sam').id;
  assert.throws(() => action({ action: 'absence.delete', id: absence }), { status: 404 });
  assert.ok(store.get('absences', absence));
});

test('HTTP errors carry a code only for our own errors, never on 500', async t => {
  const { app } = setup(t);
  const server = createHttpServer({ theater: app, verifyToken: async token => ({ uid: token, email: `${token}@example.com`, email_verified: true }) });
  await new Promise(r => server.listen(0, '127.0.0.1', r));
  t.after(() => new Promise(r => server.close(r)));
  const get = async (path, token) => { const r = await fetch(`http://127.0.0.1:${server.address().port}/api/mobile/v1${path}`, { headers: token ? { Authorization: `Bearer ${token}` } : {} }); return [r.status, await r.json()]; };
  assert.deepEqual(await get('/snapshot'), [401, { error: 'Bitte zuerst anmelden.', code: 'unauthenticated' }]);
  assert.deepEqual(await get('/snapshot', 'sam'), [403, { error: 'Dein Theaterzugang ist noch nicht freigegeben oder wurde gesperrt.', code: 'access' }]);
  assert.equal((await get('/admin/events/missing', 'admin'))[1].code, 'not_found');
  app.snapshot = () => { throw Object.assign(new Error('database is locked'), { code: 'SQLITE_BUSY' }); };
  const [status, body] = await get('/snapshot', 'admin');
  assert.equal(status, 500);
  assert.deepEqual(Object.keys(body), ['error']);
  app.snapshot = () => { throw Object.assign(new Error('Fremder Fehler'), { status: 409, code: 'ERR_FOREIGN' }); };
  assert.deepEqual(await get('/snapshot', 'admin'), [409, { error: 'Fremder Fehler' }]);
});

test('runnerScore strips stageCalendar from persisted finished rounds and re-attaches it on idempotent replay', t => {
  const make = start => {
    const store = new Store(); t.after(() => store.close());
    const clock = { at: new Date(start) };
    const app = new Theater(store, { bootstrapEmail: 'admin@example.com', clock: () => clock.at });
    app.session({ uid: 'admin', name: 'Admin', email: 'admin@example.com', email_verified: true });
    const memberId = app.action('admin', { action: 'member.save', name: 'Sam' }, 'm-1').id;
    app.session({ uid: 'sam', name: 'Sam', email: 'sam@example.com', email_verified: true });
    app.action('admin', { action: 'account.approve', uid: 'sam', personId: memberId, version: 1, role: 'member' }, 'm-2');
    return { store, app, clock, memberId };
  };

  // Active calendar day (Dec 1): score response carries stageCalendar, runnerRounds.finished strips it, replay re-attaches it without mutating stored data.
  const active = make('2026-12-01T10:00:00+01:00');
  const { roundId } = active.app.runnerStart('sam');
  active.clock.at = new Date(+active.clock.at + 60000);
  const first = active.app.runnerScore('sam', { roundId, score: 150, meters: 150 });
  assert.equal(first.progress.missions.stageCalendar?.todayDay, 1);
  assert.equal(first.progress.missions.stageCalendar?.doors.length, 24);
  const storedFinished = active.store.get('runnerRounds', active.memberId).finished;
  assert.equal(storedFinished.length, 1);
  assert.equal(Object.hasOwn(storedFinished[0].result.progress.missions, 'stageCalendar'), false);
  assert.ok(!JSON.stringify(storedFinished).includes('stageCalendar'));

  const replay = active.app.runnerScore('sam', { roundId, score: 150, meters: 150 });
  assert.deepEqual(replay, first);
  assert.equal(replay.progress.missions.stageCalendar?.todayDay, 1);
  const storedAfterReplay = active.store.get('runnerRounds', active.memberId).finished;
  assert.equal(Object.hasOwn(storedAfterReplay[0].result.progress.missions, 'stageCalendar'), false);

  // Before Day 1 (Nov 30 23:55 CET): omitted on both initial submit and idempotent replay.
  const pre = make('2026-11-30T22:55:00.000Z');
  const { roundId: preRound } = pre.app.runnerStart('sam');
  pre.clock.at = new Date(+pre.clock.at + 60000);
  const preFirst = pre.app.runnerScore('sam', { roundId: preRound, score: 120, meters: 120 });
  assert.equal(preFirst.progress.missions.stageCalendar, undefined);
  assert.equal(Object.hasOwn(pre.store.get('runnerRounds', pre.memberId).finished[0].result.progress.missions, 'stageCalendar'), false);
  const preReplay = pre.app.runnerScore('sam', { roundId: preRound, score: 120, meters: 120 });
  assert.deepEqual(preReplay, preFirst);
  assert.equal(preReplay.progress.missions.stageCalendar, undefined);
});
