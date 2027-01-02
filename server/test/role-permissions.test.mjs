import test from 'node:test';
import assert from 'node:assert/strict';
import { Store } from '../src/store.mjs';
import { Theater, apiFeatures, can } from '../src/theater.mjs';
import {
  ensureAdminRole, fixedRightRoles, previewRolePermissionsMigration,
  rolePermissionsMigrationId, rolePermissionsOf,
} from '../src/role-permissions.mjs';
import { createScript } from '../src/script-source.mjs';
import { createPasswordResetLink } from '../src/password-reset.mjs';
import { desk } from './script-fixture.mjs';

function setup(t, { pushEnabled = true } = {}) {
  const store = new Store(); t.after(() => store.close());
  const app = new Theater(store, { bootstrapEmail: 'admin@example.com', pushEnabled, clock: () => new Date('2027-01-02T12:00:00Z') });
  app.session({ uid: 'admin', name: 'Alex Admin', email: 'admin@example.com', email_verified: true });
  let seq = 0;
  const action = (body, uid = 'admin') => app.action(uid, body, `rbac-${++seq}`);
  const addPerson = (uid, name, { roleIds = [], active = true, approve = true } = {}) => {
    const id = action({ action: 'member.save', name, roleIds, active }).id;
    if (uid) {
      app.session({ uid, name, email: `${uid}@example.com`, email_verified: true });
      if (approve) {
        const m = store.get('members', id);
        action({ action: 'account.approve', uid, personId: id, version: 1, roleIds: m.roleIds, memberVersion: m.version });
      }
    }
    return id;
  };
  const clearPushes = () => { for (const j of store.all('pushJobs')) store.delete('pushJobs', j.id); };
  const adminPersonId = store.account('admin').personId;
  return { store, app, action, addPerson, clearPushes, adminPersonId };
}

test('fresh DB exposes rolePermissions feature, default role permissions, and admin-only visibility', t => {
  const { store, app, addPerson, adminPersonId } = setup(t);
  addPerson('sam', 'Sam', { roleIds: ['role-1'] });
  assert.ok(apiFeatures.includes('rolePermissions'));
  const adminRoles = app.snapshot('admin').personRoles;
  const byId = id => adminRoles.find(r => r.id === id);
  assert.deepEqual(byId('role-admin')?.permissions, ['admin']);
  assert.deepEqual(byId('role-author')?.permissions, ['author']);
  assert.deepEqual(byId('role-3')?.permissions, ['cues']);
  assert.deepEqual(byId('role-1')?.permissions, []);
  // Non-admins do not see internal permission mappings on personRoles.
  const memberRoles = app.snapshot('sam').personRoles;
  assert.ok(memberRoles.length === adminRoles.length);
  assert.ok(memberRoles.every(r => !Object.hasOwn(r, 'permissions')));
  // Bootstrapped admin receives role-admin and explicit version 1.
  const adminMember = store.get('members', adminPersonId);
  assert.deepEqual(adminMember.roleIds, ['role-admin']);
  assert.equal(adminMember.version, 1);
});

test('admin can toggle own Autor role on and off without self-push, claiming drafts and preserving privacy', t => {
  const { store, app, action, addPerson, clearPushes, adminPersonId } = setup(t);
  const samId = addPerson('sam', 'Sam', { roleIds: ['role-author'] });
  // Sam creates a private story; admin creates an open draft before becoming author.
  const samPlay = createScript(app, 'sam', { title: 'Sams Geheimnis', requestId: 'sam-secret' }).id;
  desk(app, 'sam', samPlay).save({ op: 'card.insert', id: 'c1', kind: 'page', title: 'Geheim' });
  const adminDraft = createScript(app, 'admin', { title: 'Admins Entwurf', requestId: 'admin-draft' }).id;
  desk(app, 'admin', adminDraft).save({ op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Anfang' });
  // Before becoming author, Sam (who has script via author) sees adminDraft.
  assert.ok(app.snapshot('sam').productions.some(p => p.id === adminDraft));
  const { seq: draftSeq } = desk(app, 'admin', adminDraft).read().source;

  clearPushes();
  const me = () => store.get('members', adminPersonId);
  action({ action: 'member.save', id: adminPersonId, version: me().version, name: me().name, active: true, roleIds: ['role-admin', 'role-author'] });
  assert.equal(store.account('admin').role, 'admin');
  assert.deepEqual(store.account('admin').permissions, ['author']);
  assert.ok(app.snapshot('admin').user.permissions.includes('author'));
  // Self-change produces no push notification.
  assert.deepEqual(store.all('pushJobs'), []);
  // Solo unpublished draft was claimed and hidden from Sam; Sam's story remains hidden from admin.
  assert.ok(!app.snapshot('sam').productions.some(p => p.id === adminDraft));
  assert.equal(desk(app, 'admin', adminDraft).read().story.owner, true);
  assert.equal(desk(app, 'admin', adminDraft).changes(draftSeq).reset, true);
  assert.throws(() => desk(app, 'admin', samPlay).read(), { status: 404 });

  // Toggle Autor OFF on self: admin stays admin, own draft closes, devices reset, no self-push.
  const { seq: afterClaimSeq } = desk(app, 'admin', adminDraft).read().source;
  action({ action: 'member.save', id: adminPersonId, version: me().version, name: me().name, active: true, roleIds: ['role-admin'] });
  assert.equal(store.account('admin').role, 'admin');
  assert.deepEqual(store.account('admin').permissions, []);
  assert.ok(!app.snapshot('admin').user.permissions.includes('author'));
  assert.deepEqual(store.all('pushJobs'), []);
  assert.throws(() => desk(app, 'admin', adminDraft).read(), { status: 404 });
  assert.equal(store.get('members', samId).roleIds.includes('role-author'), true);
  assert.ok(afterClaimSeq > draftSeq);

  // Assigning Autor + Technik together to another member sends a concise single-right push ("Du bist jetzt Autor") and vice versa on removal.
  const leaId = addPerson('lea', 'Lea', { roleIds: ['role-1'] });
  clearPushes();
  action({ action: 'member.save', id: leaId, version: store.get('members', leaId).version, name: 'Lea', active: true, roleIds: ['role-author', 'role-3'] });
  assert.deepEqual(store.all('pushJobs').map(j => j.title), ['Du bist jetzt Autor']);
  clearPushes();
  action({ action: 'member.save', id: leaId, version: store.get('members', leaId).version, name: 'Lea', active: true, roleIds: ['role-1'] });
  assert.deepEqual(store.all('pushJobs').map(j => j.title), ['Autor-Rolle entzogen']);
});

test('self-admin removal and last-admin removal are blocked in both member.save and personRole.save', t => {
  const { store, app, action, addPerson, adminPersonId } = setup(t);
  const samId = addPerson('sam', 'Sam', { roleIds: ['role-admin'] });
  const me = () => store.get('members', adminPersonId);

  // Admin cannot strip own Admin role via member.save even when another admin exists.
  assert.throws(
    () => action({ action: 'member.save', id: adminPersonId, version: me().version, name: me().name, active: true, roleIds: ['role-author'] }),
    { status: 409, code: 'own_admin_protected' },
  );
  assert.equal(store.account('admin').role, 'admin');

  // Admin cannot strip `admin` permission from the role they rely on via personRole.save.
  const adminRole = () => store.get('personRoles', 'role-admin');
  assert.throws(
    () => action({ action: 'personRole.save', id: 'role-admin', version: adminRole().version, name: 'Admin', permissions: [] }),
    { status: 409, code: 'own_admin_protected' },
  );
  assert.deepEqual(rolePermissionsOf(store, 'role-admin'), ['admin']);

  // Holding a second admin-granting role allows removing one of them safely.
  const vorstandId = action({ action: 'personRole.save', name: 'Vorstand', permissions: ['admin', 'events'] }).id;
  assert.deepEqual(rolePermissionsOf(store, vorstandId), ['admin'], 'events implied by admin is stripped');
  action({ action: 'member.save', id: adminPersonId, version: me().version, name: me().name, active: true, roleIds: ['role-admin', vorstandId] });
  action({ action: 'member.save', id: adminPersonId, version: me().version, name: me().name, active: true, roleIds: [vorstandId] });
  assert.equal(store.account('admin').role, 'admin');

  // Now Alex does NOT hold role-admin, so Alex can strip `admin` from role-admin (demoting Sam).
  action({ action: 'personRole.save', id: 'role-admin', version: adminRole().version, name: 'Admin', permissions: [] });
  assert.equal(store.account('sam').role, 'member');
  assert.equal(app.snapshot('sam').user.role, 'member');
  assert.throws(() => app.adminData('sam'), { status: 403 });

  // Non-admins cannot call personRole.save or member.save.
  assert.throws(() => action({ action: 'personRole.save', name: 'Hack', permissions: ['admin'] }, 'sam'), { status: 403 });
  assert.throws(() => action({ action: 'member.save', id: samId, version: store.get('members', samId).version, name: 'Sam', active: true, roleIds: [vorstandId] }, 'sam'), { status: 403 });
});

test('sole active admin can suspend, reject, demote, and delete an inactive ex-admin (B2)', async t => {
  for (const op of ['suspend', 'reject', 'demote', 'delete']) {
    const { store, app, action, addPerson } = setup(t);
    const exId = addPerson('ex', 'Ex Admin', { roleIds: ['role-admin'] });
    // Deactivate Ex Admin so `admin` is the SOLE active approved admin.
    action({ action: 'member.save', id: exId, version: store.get('members', exId).version, name: 'Ex Admin', active: false, roleIds: ['role-admin'] });
    assert.equal(store.account('ex').status, 'approved');
    assert.equal(store.account('ex').role, 'admin');
    assert.equal(store.get('members', exId).active, false);

    if (op === 'suspend') {
      action({ action: 'account.status', uid: 'ex', status: 'suspended', version: store.account('ex').version });
      assert.equal(store.account('ex').status, 'suspended');
    } else if (op === 'reject') {
      action({ action: 'account.status', uid: 'ex', status: 'rejected', version: store.account('ex').version });
      assert.equal(store.account('ex').status, 'rejected');
    } else if (op === 'demote') {
      action({ action: 'account.role', uid: 'ex', role: 'member', permissions: [], version: store.account('ex').version });
      assert.equal(store.account('ex').role, 'member');
    } else {
      await app.deleteAccount('admin', 'ex', store.account('ex').version);
      assert.equal(store.account('ex'), null);
    }
    assert.equal(store.account('admin').role, 'admin');
  }
});

test('personRole.save normalizes permissions, propagates to holders, handles known/omitted, and cleans up on delete', t => {
  const { store, app, action, addPerson, clearPushes } = setup(t);
  const customId = action({ action: 'personRole.save', name: 'Regie-Team', permissions: ['author', 'script', 'cues', 'events'] }).id;
  assert.deepEqual(rolePermissionsOf(store, customId), ['events', 'author'], 'author implies script and cues');
  assert.throws(() => action({ action: 'personRole.save', name: 'Bad', permissions: ['bogus'] }), { status: 400 });
  assert.throws(() => action({ action: 'personRole.save', name: 'Bad', permissions: 'events' }), { status: 400 });

  const samId = addPerson('sam', 'Sam', { roleIds: [customId] });
  const kimId = addPerson('kim', 'Kim', { roleIds: [customId] });
  action({ action: 'account.status', uid: 'kim', status: 'suspended', version: store.account('kim').version });
  assert.deepEqual(store.account('sam').permissions, ['author', 'events']);
  assert.deepEqual(store.account('kim').permissions, ['author', 'events']);

  // Omitting `permissions` on rename (older <= 0.26 app) keeps attached permissions intact.
  const role = () => store.get('personRoles', customId);
  clearPushes();
  action({ action: 'personRole.save', id: customId, version: role().version, name: 'Spielleitung' });
  assert.deepEqual(rolePermissionsOf(store, customId), ['events', 'author']);
  assert.deepEqual(store.all('pushJobs'), []);

  // `known` preserves permissions the client did not list.
  action({ action: 'personRole.save', id: customId, version: role().version, name: 'Spielleitung', permissions: ['script'], known: ['events', 'cues', 'script'] });
  assert.deepEqual(rolePermissionsOf(store, customId), ['author'], 'unknown author preserved and implies script');
  // Sam lost `events`, Kim is suspended so only Sam receives a push.
  assert.deepEqual(store.account('sam').permissions, ['author']);
  assert.deepEqual(store.account('kim').permissions, ['author']);
  const pushes = store.all('pushJobs');
  assert.equal(pushes.length, 1);
  assert.deepEqual(pushes[0].recipientPersonIds, [samId]);
  assert.equal(pushes[0].title, 'Termine-Recht entzogen');

  // Removing role from all holders and deleting also deletes the rolePermissions row.
  action({ action: 'member.save', id: samId, version: store.get('members', samId).version, name: 'Sam', active: true, roleIds: [] });
  action({ action: 'member.save', id: kimId, version: store.get('members', kimId).version, name: 'Kim', active: true, roleIds: [] });
  assert.throws(() => action({ action: 'personRole.delete', id: customId, version: 1 }), { status: 409, code: 'version_conflict' });
  action({ action: 'personRole.delete', id: customId, version: role().version });
  assert.equal(store.get('personRoles', customId), null);
  assert.equal(store.get('rolePermissions', customId), null);
  assert.equal(can(store.account('sam'), 'author'), false);
});

test('account.approve supports roleIds + memberVersion, runs authorChanged, and blocks legacy admin escalation (B6)', t => {
  const { store, app, action, addPerson } = setup(t);
  const noraId = addPerson('nora', 'Nora', { roleIds: ['role-1'], approve: false });
  const staleVersion = store.get('members', noraId).version;
  // Concurrent member edit bumps version -> approve with stale memberVersion fails cleanly.
  action({ action: 'member.save', id: noraId, version: staleVersion, name: 'Nora Neu', active: true, roleIds: ['role-1'] });
  assert.throws(
    () => action({ action: 'account.approve', uid: 'nora', version: 1, personId: noraId, roleIds: ['role-1', 'role-author'], memberVersion: staleVersion }),
    { status: 409, code: 'version_conflict' },
  );
  assert.equal(store.account('nora').status, 'pending');

  // With fresh memberVersion, approval updates roleIds, bumps member.version, and grants author.
  const currentVersion = store.get('members', noraId).version;
  action({ action: 'account.approve', uid: 'nora', version: 1, personId: noraId, roleIds: ['role-1', 'role-author'], memberVersion: currentVersion });
  assert.equal(store.get('members', noraId).version, currentVersion + 1);
  assert.deepEqual(store.get('members', noraId).roleIds, ['role-1', 'role-author']);
  assert.deepEqual(store.account('nora').permissions, ['author']);
  assert.equal(app.snapshot('nora').user.permissions.includes('author'), true);

  // Legacy client (no roleIds, role: 'member') MUST NOT silently escalate a person who already holds Admin role.
  const bossId = addPerson('boss', 'Boss', { roleIds: ['role-admin'], approve: false });
  assert.throws(
    () => action({ action: 'account.approve', uid: 'boss', version: 1, personId: bossId, role: 'member', permissions: [] }),
    { status: 409, code: 'role_managed' },
  );
  assert.equal(store.account('boss').status, 'pending');
});

test('password reset story_protected remains enforced across role-based author toggles', async t => {
  const { store, app, action, addPerson } = setup(t);
  const samId = addPerson('sam', 'Sam', { roleIds: ['role-author'] });
  const auth = { getUser: async () => assert.fail('not called'), generatePasswordResetLink: async () => assert.fail('not called') };
  await assert.rejects(createPasswordResetLink(app, 'admin', 'sam', store.account('sam').version, auth), { status: 409, code: 'story_protected' });
  // Sam creates a story, then admin removes Autor role -> still story_protected!
  createScript(app, 'sam', { title: 'Geheim', requestId: 'pw-story' });
  action({ action: 'member.save', id: samId, version: store.get('members', samId).version, name: 'Sam', active: true, roleIds: [] });
  assert.deepEqual(store.account('sam').permissions, []);
  await assert.rejects(createPasswordResetLink(app, 'admin', 'sam', store.account('sam').version, auth), { status: 409, code: 'story_protected' });
});

test('legacy account.permissions isolates cues from Technik audience and rejects role_managed removals (B4)', t => {
  const { store, app, action, addPerson, clearPushes } = setup(t);
  const toniId = addPerson('toni', 'Toni', { roleIds: ['role-3'] }); // Technik
  const kimId = addPerson('kim', 'Kim', { roleIds: ['role-1'] }); // Schauspiel
  // Send a message to Technik before Kim gets cues via legacy endpoint.
  action({ action: 'message.send', title: 'Technik-Intern', body: 'Kabel prüfen', audience: 'roles', roleIds: ['role-3'] });
  assert.equal(app.snapshot('toni').messages.length, 1);
  assert.equal(app.snapshot('kim').messages.length, 0);

  // Legacy grant of `cues` to Kim uses fixed right-role (`role-right-cues`), NOT `role-3` (Technik).
  action({ action: 'account.permissions', uid: 'kim', version: store.account('kim').version, permissions: ['cues'], known: ['events', 'cues', 'script', 'author'] });
  assert.ok(store.get('members', kimId).roleIds.includes(fixedRightRoles.cues.id));
  assert.ok(!store.get('members', kimId).roleIds.includes('role-3'));
  assert.equal(app.snapshot('kim').messages.length, 0, 'Kim still does not see Technik audience messages');
  assert.equal(can(store.account('kim'), 'cues'), true);

  // Legacy revoke of `cues` from Toni (who holds Technik audience role) fails with role_managed.
  assert.throws(
    () => action({ action: 'account.permissions', uid: 'toni', version: store.account('toni').version, permissions: [], known: ['events', 'cues', 'script', 'author'] }),
    { status: 409, code: 'role_managed' },
  );
  assert.ok(store.get('members', toniId).roleIds.includes('role-3'));

  // Legacy self-author toggle for admin works with no self-push; admin_has_all still enforced.
  clearPushes();
  action({ action: 'account.permissions', uid: 'admin', version: store.account('admin').version, permissions: ['author'], known: ['author'] });
  assert.deepEqual(store.account('admin').permissions, ['author']);
  assert.deepEqual(store.all('pushJobs'), []);
  assert.throws(
    () => action({ action: 'account.permissions', uid: 'admin', version: store.account('admin').version, permissions: ['events'], known: ['events', 'author'] }),
    { status: 409, code: 'admin_has_all' },
  );

  // Legacy revoke of a right from a custom multi-permission role fails with role_managed.
  const comboId = action({ action: 'personRole.save', name: 'Vorstand', permissions: ['admin', 'author'] }).id;
  addPerson('lea', 'Lea', { roleIds: [comboId] });
  assert.throws(
    () => action({ action: 'account.role', uid: 'lea', version: store.account('lea').version, role: 'member', permissions: [] }),
    { status: 409, code: 'role_managed' },
  );
});

test('rollout migration (role-permissions-v1) upgrades a pre-0.27 DB safely, prevents escalation, and bumps versionless members (A3, B2, B4)', t => {
  const store = new Store(); t.after(() => store.close());
  // Build a realistic pre-0.27 database BEFORE constructing Theater.
  store.put('settings', 'personRolesInitialized', { at: '2026-09-01T00:00:00Z' });
  store.put('settings', 'groupsMigrated', { at: '2026-09-01T00:00:00Z' });
  store.put('personRoles', 'role-1', { id: 'role-1', name: 'Schauspiel', version: 1 });
  store.put('personRoles', 'role-3', { id: 'role-3', name: 'Technik', version: 1 });
  store.put('personRoles', 'custom-autor', { id: 'custom-autor', name: 'Autor', version: 2 });
  // Simulate a dangerous pre-existing label role named "Admin" held by a NON-admin member!
  store.put('personRoles', 'legacy-admin-label', { id: 'legacy-admin-label', name: 'Admin', version: 1 });

  // 1: Bootstrap admin WITHOUT `version` field (B2!) who ALREADY toggled the `Autor` role chip!
  store.put('members', 1, { id: 1, name: 'Logge', initials: 'LO', active: true, roleIds: ['custom-autor'] });
  store.saveAccount({ uid: 'logge', personId: 1, status: 'approved', role: 'admin', permissions: [], email: 'logge@example.test', identityReady: true, version: 1 });
  // 2: Non-admin holding the dangerous "Admin" label -> MUST NOT be escalated!
  store.put('members', 2, { id: 2, name: 'Uwe', initials: 'UW', active: true, roleIds: ['legacy-admin-label'], version: 1 });
  store.saveAccount({ uid: 'uwe', personId: 2, status: 'approved', role: 'member', permissions: [], email: 'uwe@example.test', identityReady: true, version: 1 });
  // 3: Tech crew holding Technik without prior `cues` -> gains `cues` (A3).
  store.put('members', 3, { id: 3, name: 'Toni', initials: 'TO', active: true, roleIds: ['role-3'], version: 1 });
  store.saveAccount({ uid: 'toni', personId: 3, status: 'approved', role: 'member', permissions: [], email: 'toni@example.test', identityReady: true, version: 1 });
  // 4: Non-Technik member with `cues` -> gets fixed right-role, NOT Technik (B4)!
  store.put('members', 4, { id: 4, name: 'Kira', initials: 'KI', active: true, roleIds: ['role-1'], version: 1 });
  store.saveAccount({ uid: 'kira', personId: 4, status: 'approved', role: 'member', permissions: ['cues'], email: 'kira@example.test', identityReady: true, version: 1 });
  // 5: Event + script holder -> keeps both via dedicated roles.
  store.put('members', 5, { id: 5, name: 'Dana', initials: 'DA', active: true, roleIds: [], version: 1 });
  store.saveAccount({ uid: 'dana', personId: 5, status: 'approved', role: 'member', permissions: ['events', 'script'], email: 'dana@example.test', identityReady: true, version: 1 });
  // 6: Suspended admin -> gets Admin role, stays suspended.
  store.put('members', 6, { id: 6, name: 'Sven', initials: 'SV', active: true, roleIds: [], version: 1 });
  store.saveAccount({ uid: 'sven', personId: 6, status: 'suspended', role: 'admin', permissions: [], email: 'sven@example.test', identityReady: true, version: 2 });
  // 7: Existing author with a solo unpublished draft created by Logge (person 1).
  store.put('productions', 'draft-1', { id: 'draft-1', title: 'Logges Stück', scriptSource: 'app', scriptDraft: true, version: 1 });
  store.db.prepare('INSERT INTO script_sources(production_id, seq, reset_seq, head, created_by, created_at, updated_at) VALUES(?,0,0,?,?,?,?)')
    .run('draft-1', JSON.stringify({ roles: [], scenes: [], blocks: [], notes: [], cards: [] }), 1, '2026-12-01T00:00:00Z', '2026-12-01T00:00:00Z');
  store.db.prepare('INSERT INTO script_copies(production_id, private, begun) VALUES(?,0,?)').run('draft-1', '2026-12-01T00:00:00Z');

  // Dry-run preview BEFORE migration writes nothing and reports accurately (Watchout 4).
  const preview = previewRolePermissionsMigration(store);
  assert.equal(preview.alreadyMigrated, false);
  assert.equal(preview.roles.admin.action, 'create_separate_avoiding_escalation');
  assert.deepEqual(preview.newlyGainingCues.map(x => x.name), ['Toni']);
  assert.deepEqual(preview.newlyGainingAuthor.map(x => x.name), ['Logge']);
  assert.deepEqual(preview.newlyGainingAuthor[0].claimableDrafts.map(d => d.id), ['draft-1']);
  assert.equal(store.get('migrations', rolePermissionsMigrationId), null);

  // Run migration via Theater startup.
  const app = new Theater(store, { pushEnabled: true });
  assert.ok(store.get('migrations', rolePermissionsMigrationId));
  assert.deepEqual(store.all('pushJobs'), [], 'migration sends zero pushes on boot');

  // 1. Logge is Admin + Autor, solo draft claimed, and versionless member bumped to 2 (B2!).
  assert.equal(store.account('logge').role, 'admin');
  assert.deepEqual(store.account('logge').permissions, ['author']);
  assert.equal(store.get('members', 1).version, 2);
  assert.equal(store.db.prepare('SELECT private FROM script_copies WHERE production_id=?').get('draft-1').private, 1);
  // Stale client sending version: 1 fails with 409 version_conflict instead of stripping Admin/Autor!
  assert.throws(
    () => app.action('logge', { action: 'member.save', id: 1, version: 1, name: 'Logge', active: true, roleIds: ['custom-autor'] }, 'stale-b2'),
    { status: 409, code: 'version_conflict' },
  );

  // 2. Uwe was NOT escalated to Admin!
  assert.equal(store.account('uwe').role, 'member');
  assert.deepEqual(rolePermissionsOf(store, 'legacy-admin-label'), []);

  // 3. Toni gained `cues` via Technik.
  assert.deepEqual(rolePermissionsOf(store, 'role-3'), ['cues']);
  assert.deepEqual(store.account('toni').permissions, ['cues']);

  // 4. Kira kept `cues` via fixed right-role and was NOT added to Technik.
  assert.deepEqual(store.account('kira').permissions, ['cues']);
  assert.ok(!store.get('members', 4).roleIds.includes('role-3'));
  assert.ok(store.get('members', 4).roleIds.includes(fixedRightRoles.cues.id));

  // 5. Dana kept `events` and `script` (no redundant cues role needed).
  assert.deepEqual(store.account('dana').permissions, ['events', 'script']);
  assert.equal(app.snapshot('dana').user.permissions.includes('cues'), true);

  // 6. Sven kept Admin resting while suspended.
  assert.equal(store.account('sven').status, 'suspended');
  assert.equal(store.account('sven').role, 'admin');

  // 7. Second startup is completely idempotent (zero changes).
  const snapshotBefore = JSON.stringify({
    roles: store.all('personRoles'),
    rolePerms: store.all('rolePermissions'),
    members: store.all('members'),
    accounts: store.accounts(),
  });
  new Theater(store, { pushEnabled: true });
  const snapshotAfter = JSON.stringify({
    roles: store.all('personRoles'),
    rolePerms: store.all('rolePermissions'),
    members: store.all('members'),
    accounts: store.accounts(),
  });
  assert.equal(snapshotAfter, snapshotBefore);
});

test('auto-rollback resilience preserves rolePermissions across 0.26 rename and reconciles account drift (B5)', t => {
  const { store, action, addPerson } = setup(t);
  const samId = addPerson('sam', 'Sam', { roleIds: ['role-3'] }); // Technik -> cues
  const leaId = addPerson('lea', 'Lea', { roleIds: ['role-1'] }); // plain member
  const comboId = action({ action: 'personRole.save', name: 'Vorstand', permissions: ['admin', 'author'] }).id;
  const maxId = addPerson('max', 'Max', { roleIds: [comboId] });
  const tempId = action({ action: 'personRole.save', name: 'Temporär', permissions: ['events'] }).id;

  // Simulate <= 0.26 rollback mutations directly on Store:
  // a) 0.26 renames `role-3` by overwriting `{ id, name, version }` without any permissions field.
  store.put('personRoles', 'role-3', { id: 'role-3', name: 'Bühnentechnik', version: 2 });
  // b) 0.26 deletes `tempId` without touching `rolePermissions`.
  store.delete('personRoles', tempId);
  // c) 0.26 promotes Lea to admin via `account.role` without updating Lea's `member.roleIds`.
  store.saveAccount({ ...store.account('lea'), role: 'admin', permissions: [], version: store.account('lea').version + 1 });
  // d) 0.26 revokes `cues` from Sam via `account.permissions` without updating Sam's `member.roleIds`.
  store.saveAccount({ ...store.account('sam'), role: 'member', permissions: [], version: store.account('sam').version + 1 });
  // e) 0.26 revokes `author` from Max (who had multi-perm Vorstand) while keeping Max admin.
  store.saveAccount({ ...store.account('max'), role: 'admin', permissions: [], version: store.account('max').version + 1 });

  const leaVersionBefore = store.get('members', leaId).version;
  const samVersionBefore = store.get('members', samId).version;

  // Restart 0.27 server: reconciliation runs cleanly.
  const app2 = new Theater(store);

  // a) `role-3` kept its `cues` permission despite 0.26 rename!
  assert.deepEqual(rolePermissionsOf(store, 'role-3'), ['cues']);
  // b) Orphaned `rolePermissions` entry for deleted `tempId` was cleaned up.
  assert.equal(store.get('rolePermissions', tempId), null);
  // c) Account won for Lea: Lea now holds an admin role and stays admin on next edit!
  assert.equal(store.account('lea').role, 'admin');
  assert.ok(store.get('members', leaId).roleIds.includes(ensureAdminRole(store)));
  assert.equal(store.get('members', leaId).version, leaVersionBefore + 1);
  // d) Account won for Sam: `role-3` removed so Sam does not regain revoked `cues`!
  assert.deepEqual(store.account('sam').permissions, []);
  assert.ok(!store.get('members', samId).roleIds.includes('role-3'));
  assert.equal(store.get('members', samId).version, samVersionBefore + 1);
  // e) Account won for Max: Max stays admin via `role-admin`, without `author`!
  assert.equal(store.account('max').role, 'admin');
  assert.deepEqual(store.account('max').permissions, []);
  assert.ok(!store.get('members', maxId).roleIds.includes(comboId));
  assert.ok(store.get('members', maxId).roleIds.includes(ensureAdminRole(store)));
  assert.equal(app2.snapshot('max').user.role, 'admin');

  // Subsequent restart does nothing (idempotent).
  const stateAfter = JSON.stringify({ members: store.all('members'), accounts: store.accounts() });
  new Theater(store);
  assert.equal(JSON.stringify({ members: store.all('members'), accounts: store.accounts() }), stateAfter);
});
