import { randomUUID } from 'node:crypto';
import { authorChanged, isPrivate, storyOwner } from './story-access.mjs';

// Unified role-based permissions ("1 Ort für Rollen & Rechte", Release 0.27.0).
//
// Role permissions are persisted in their own entity kind (`rolePermissions`, keyed by role id)
// rather than inline on `personRoles`, so a rollback to <= 0.26.0 that rewrites `{ id, name, version }`
// on a role rename never wipes attached rights. Effective `account.role` and `account.permissions`
// remain materialized on `accounts` for every approved/suspended linked account so every existing
// server check (`can`, `push`, `media`, `story-access`, `password-reset`, `website-team`) and older
// clients stay consistent.

export const rolePermissionsMigrationId = 'role-permissions-v1';
export const rolePermissionKeys = Object.freeze(['admin', 'events', 'cues', 'script', 'author']);
export const accountPermissionKeys = Object.freeze(['events', 'cues', 'script', 'author']);
export const adminImpliedPermissions = Object.freeze(['events', 'cues', 'script']);

/** Rights implied by another right. */
export const includedInPermissions = Object.freeze({ cues: ['script', 'author'], script: ['author'] });

/** Fixed right-role specs used for migration and legacy `account.role`/`account.permissions` interop. */
export const fixedRightRoles = Object.freeze({
  admin: Object.freeze({ id: 'role-admin', name: 'Admin' }),
  author: Object.freeze({ id: 'role-author', name: 'Autor' }),
  events: Object.freeze({ id: 'role-right-events', name: 'Termine verwalten' }),
  cues: Object.freeze({ id: 'role-right-cues', name: 'Cues bearbeiten' }),
  script: Object.freeze({ id: 'role-right-script', name: 'Drehbuch bearbeiten' }),
});

const list = value => Array.isArray(value) ? value : [];
const now = () => new Date().toISOString();
const lowerDe = value => String(value ?? '').trim().toLocaleLowerCase('de');

/** Whether `account` effectively holds `permission` (admins hold everything except `author`). */
export const hasPermission = (account, permission) =>
  (account?.role === 'admin' && permission !== 'author')
  || [permission, ...includedInPermissions[permission] ?? []].some(p => list(account?.permissions).includes(p));

/** Effective account permissions in canonical order. */
export const effectiveAccountPermissions = account => accountPermissionKeys.filter(p => hasPermission(account, p));

/**
 * Normalizes a role's permission list to the minimal non-redundant set in canonical order:
 * `admin` covers `events`/`cues`/`script` (never `author`); `author` covers `script`/`cues`;
 * `script` covers `cues`. Throws via `fail(400, ...)` on non-arrays or unknown keys.
 */
export function normalizeRolePermissions(value, fail) {
  if (!Array.isArray(value)) fail(400, 'Unbekanntes Recht.');
  const set = new Set();
  for (const item of value) {
    const key = String(item);
    if (!rolePermissionKeys.includes(key)) fail(400, 'Unbekanntes Recht.');
    set.add(key);
  }
  if (set.has('admin')) for (const p of adminImpliedPermissions) set.delete(p);
  if (set.has('author')) { set.delete('script'); set.delete('cues'); }
  if (set.has('script')) set.delete('cues');
  return rolePermissionKeys.filter(p => set.has(p));
}

/** Stored permissions attached to one `personRole` id (canonical minimal list). */
export function rolePermissionsOf(store, roleId) {
  const row = store.get('rolePermissions', roleId);
  if (!row) return [];
  const raw = list(row.permissions).filter(p => rolePermissionKeys.includes(p));
  return normalizeRolePermissions(raw, (_, msg) => { throw new Error(msg); });
}

/** Persists or clears the attached permissions of `roleId` in the separate `rolePermissions` store kind. */
export function setRolePermissions(store, roleId, permissions) {
  const clean = normalizeRolePermissions(permissions, (_, msg) => { throw new Error(msg); });
  if (clean.length === 0) store.delete('rolePermissions', roleId);
  else store.put('rolePermissions', roleId, { id: roleId, permissions: clean });
  return clean;
}

/** Removes the permission mapping for a deleted role. */
export function deleteRolePermissions(store, roleId) {
  store.delete('rolePermissions', roleId);
}

/** All `personRoles` enriched with their stored `permissions` array (for admins). */
export function personRolesWithPermissions(store) {
  return store.all('personRoles').map(r => ({ ...r, permissions: rolePermissionsOf(store, r.id) }));
}

/** All `personRoles` stripped of any `permissions` field (for non-admins). */
export function personRolesPublic(store) {
  return store.all('personRoles').map(({ permissions: _p, ...r }) => r);
}

/**
 * Derives materialized `{ role, permissions }` for a member's `roleIds` (optionally overriding
 * one role's permissions for pre-save validation). Admins store at most `['author']`.
 */
export function effectiveRightsFromRoleIds(store, roleIds, override = null) {
  const raw = new Set();
  for (const rid of list(roleIds)) {
    if (!store.get('personRoles', rid)) continue;
    const perms = override && override.roleId === rid ? override.permissions : rolePermissionsOf(store, rid);
    for (const p of perms) if (rolePermissionKeys.includes(p)) raw.add(p);
  }
  const role = raw.has('admin') ? 'admin' : 'member';
  const permissions = role === 'admin'
    ? (raw.has('author') ? ['author'] : [])
    : accountPermissionKeys.filter(p => raw.has(p)).sort();
  return { role, permissions };
}

/** Compares two string lists as sets (order-independent). */
export function samePermissionSet(a, b) {
  const x = [...new Set(list(a))].sort(), y = [...new Set(list(b))].sort();
  return x.length === y.length && x.every((v, i) => v === y[i]);
}

/** Whether two accounts have identical effective privileges (`role` + effective `rightsOf`). */
export function sameEffectiveRights(a, b) {
  if ((a?.role ?? 'member') !== (b?.role ?? 'member')) return false;
  return samePermissionSet(effectiveAccountPermissions(a), effectiveAccountPermissions(b));
}

/** Unique role name (case-insensitive German locale), appending a suffix if needed. */
export function uniqueRoleName(store, desired) {
  const taken = new Set(store.all('personRoles').map(r => lowerDe(r.name)));
  if (!taken.has(lowerDe(desired))) return desired;
  for (const candidate of [`${desired} (Recht)`, `App-${desired}`]) {
    if (!taken.has(lowerDe(candidate))) return candidate;
  }
  for (let i = 2; ; i++) {
    const candidate = `${desired} (${i})`;
    if (!taken.has(lowerDe(candidate))) return candidate;
  }
}

const configOf = store => ({ ...(store.get('settings', 'rolePermissionsConfig') ?? {}) });
const saveConfig = (store, cfg) => store.put('settings', 'rolePermissionsConfig', cfg);

/**
 * Finds an existing single-permission role granting `['admin']` (preferring configured / `role-admin`),
 * or creates one. Safe for direct-store scripts (`bootstrap-admin.mjs`, `qa-account.mjs`) and `Theater`.
 */
export function ensureAdminRole(store) {
  const cfg = configOf(store);
  if (cfg.admin && store.get('personRoles', cfg.admin) && samePermissionSet(rolePermissionsOf(store, cfg.admin), ['admin'])) {
    return cfg.admin;
  }
  const byFixed = store.get('personRoles', fixedRightRoles.admin.id);
  if (byFixed && samePermissionSet(rolePermissionsOf(store, byFixed.id), ['admin'])) {
    saveConfig(store, { ...cfg, admin: byFixed.id });
    return byFixed.id;
  }
  const anyAdmin = store.all('personRoles').find(r => samePermissionSet(rolePermissionsOf(store, r.id), ['admin']));
  if (anyAdmin) {
    saveConfig(store, { ...cfg, admin: anyAdmin.id });
    return anyAdmin.id;
  }
  const roleId = store.get('personRoles', fixedRightRoles.admin.id) ? randomUUID() : fixedRightRoles.admin.id;
  const name = uniqueRoleName(store, fixedRightRoles.admin.name);
  store.put('personRoles', roleId, { id: roleId, name, version: 1 });
  setRolePermissions(store, roleId, ['admin']);
  saveConfig(store, { ...cfg, admin: roleId });
  return roleId;
}

/**
 * Finds or creates the dedicated single-permission role for `perm` (`'admin'`, `'author'`, `'events'`,
 * `'cues'`, `'script'`). Never reuses an unrelated audience group (like `Technik` for `'cues'`).
 */
export function ensureDedicatedRightRole(store, perm) {
  if (perm === 'admin') return ensureAdminRole(store);
  const spec = fixedRightRoles[perm];
  if (!spec) throw new Error(`Unknown role permission: ${perm}`);
  const cfg = configOf(store);
  if (cfg[perm] && store.get('personRoles', cfg[perm]) && samePermissionSet(rolePermissionsOf(store, cfg[perm]), [perm])) {
    return cfg[perm];
  }
  const byFixed = store.get('personRoles', spec.id);
  if (byFixed && samePermissionSet(rolePermissionsOf(store, byFixed.id), [perm])) {
    saveConfig(store, { ...cfg, [perm]: byFixed.id });
    return byFixed.id;
  }
  // For `author`, also recognize an existing single-permission role named `Autor`.
  if (perm === 'author') {
    const existingAuthor = store.all('personRoles').find(r => lowerDe(r.name) === 'autor' && samePermissionSet(rolePermissionsOf(store, r.id), ['author']));
    if (existingAuthor) {
      saveConfig(store, { ...cfg, author: existingAuthor.id });
      return existingAuthor.id;
    }
  }
  const roleId = store.get('personRoles', spec.id) ? randomUUID() : spec.id;
  const name = uniqueRoleName(store, spec.name);
  store.put('personRoles', roleId, { id: roleId, name, version: 1 });
  setRolePermissions(store, roleId, [perm]);
  saveConfig(store, { ...cfg, [perm]: roleId });
  return roleId;
}

/**
 * Whether `roleId` is a single-permission role for `perm` that legacy `account.role`/`account.permissions`
 * calls are allowed to add/remove without touching club audience groups (like `Technik`) or custom
 * multi-permission roles (B4).
 */
export function isLegacyManagedRole(store, roleId, perm) {
  const perms = rolePermissionsOf(store, roleId);
  if (!samePermissionSet(perms, [perm])) return false;
  const cfg = configOf(store);
  return roleId === fixedRightRoles[perm]?.id || roleId === cfg[perm];
}

/**
 * Counts how many approved, active admin accounts would remain under an optional member or role override.
 */
export function countApprovedActiveAdmins(store, { memberOverride = null, roleOverride = null } = {}) {
  let count = 0;
  for (const a of store.accounts()) {
    if (a.status !== 'approved' || a.personId == null || a.identityReady === false) continue;
    const m = memberOverride && memberOverride.id === a.personId
      ? memberOverride
      : store.get('members', a.personId);
    if (!m || m.active === false) continue;
    const rights = effectiveRightsFromRoleIds(store, m.roleIds, roleOverride);
    if (rights.role === 'admin') count++;
  }
  return count;
}

/**
 * Translates a legacy `account.role` or `account.permissions` desired state `{ role, permissions }`
 * onto `member.roleIds` while obeying B4: only fixed right-role IDs + configured Admin/Autor roles
 * may be removed by legacy calls; revoking a right that comes from an audience role (like `Technik`)
 * or a custom multi-permission role fails with `409 role_managed`.
 */
export function translateLegacyRightsToRoleIds(store, member, desiredRole, desiredPermissions, fail) {
  const desired = {
    role: desiredRole,
    permissions: desiredRole === 'admin'
      ? (list(desiredPermissions).includes('author') ? ['author'] : [])
      : [...new Set(list(desiredPermissions))].sort(),
  };
  let roleIds = [...list(member.roleIds)];
  const current = () => effectiveRightsFromRoleIds(store, roleIds);

  // 1. Remove any role granting a right that must NOT remain (or a legacy fixed role no longer explicitly requested).
  const checkRemoval = perm => {
    const stillEffective = perm === 'admin' ? desired.role === 'admin' : hasPermission(desired, perm);
    const explicitlyRequested = perm === 'admin' ? desired.role === 'admin' : desired.permissions.includes(perm);
    if (explicitlyRequested) return;
    const holders = roleIds.filter(rid => rolePermissionsOf(store, rid).includes(perm));
    if (!holders.length) return;
    const removable = [];
    for (const rid of holders) {
      if (isLegacyManagedRole(store, rid, perm)) {
        removable.push(rid);
      } else if (!stillEffective) {
        const name = store.get('personRoles', rid)?.name ?? rid;
        fail(409, `Dieses Recht hängt an der Rolle „${name}“. Bitte aktualisiere die App und ändere die Rollen direkt.`, 'role_managed');
      }
    }
    if (removable.length) roleIds = roleIds.filter(rid => !removable.includes(rid));
  };

  if (desired.role !== 'admin') checkRemoval('admin');
  for (const perm of accountPermissionKeys) {
    // When promoting to admin, non-author fixed right-roles can stay or be dropped; dropping non-author
    // fixed right-roles keeps demoting later with explicit `permissions` clean and predictable.
    if (desired.role === 'admin' && perm !== 'author') {
      roleIds = roleIds.filter(rid => !isLegacyManagedRole(store, rid, perm));
    } else {
      checkRemoval(perm);
    }
  }

  // 2. Add dedicated roles for any requested right not yet explicitly present.
  if (desired.role === 'admin' && current().role !== 'admin') {
    const adminId = ensureAdminRole(store);
    if (!roleIds.includes(adminId)) roleIds.push(adminId);
  }
  for (const perm of desired.permissions) {
    const eff = current();
    const hasExplicit = eff.permissions.includes(perm);
    if (!hasExplicit) {
      const rid = ensureDedicatedRightRole(store, perm);
      if (!roleIds.includes(rid)) roleIds.push(rid);
    }
  }

  return roleIds;
}

/**
 * Counts solo unpublished drafts that `claimDrafts` would privatize if `personId` newly gained `author`.
 * Mirrors `wroteAlone` in `story-access.mjs` without mutating the database.
 */
function claimableDraftsFor(store, personId, uid) {
  const drafts = [];
  const rows = store.db.prepare('SELECT production_id, created_by, seq FROM script_sources WHERE production_id NOT IN (SELECT production_id FROM script_editions)').all();
  for (const row of rows) {
    const p = store.get('productions', row.production_id);
    if (!p || isPrivate(store, p)) continue;
    const owner = storyOwner(store, row.production_id);
    if (owner === null ? row.created_by !== personId : owner !== uid) continue;
    const knowsAll = row.seq === 0 || store.db.prepare('SELECT 1 FROM script_batches WHERE production_id=? AND seq=1').get(row.production_id) !== undefined;
    if (!knowsAll) continue;
    const writers = store.db.prepare("SELECT DISTINCT person_id AS id FROM script_batches WHERE production_id=? AND ops<>'[]' AND hash<>''").all(row.production_id).map(x => x.id);
    if (![null, personId].includes(row.created_by) || !writers.every(id => id === personId)) continue;
    drafts.push({ id: p.id, title: p.title });
  }
  return drafts;
}

/**
 * Read-only preview of what `migrateRolePermissions(store)` will change on an existing database
 * (Watchout 4): lists roles to create/update, who newly gains `cues` or `author`, and which solo
 * drafts would become private via `claimDrafts`. Writes nothing.
 */
export function previewRolePermissionsMigration(store) {
  const alreadyMigrated = !!store.get('migrations', rolePermissionsMigrationId);
  const roles = store.all('personRoles');
  const members = store.all('members');
  const accounts = store.accounts();
  const linkedByPerson = new Map();
  for (const a of accounts) {
    if (['approved', 'suspended'].includes(a.status) && a.personId != null) linkedByPerson.set(a.personId, a);
  }
  const byName = name => roles.find(r => lowerDe(r.name) === lowerDe(name)) ?? null;
  const technik = byName('Technik');
  const autor = byName('Autor');
  const existingAdmin = byName('Admin');

  // Check whether an existing `Admin` role is safe to reuse (zero non-admin holders).
  const adminHolders = existingAdmin ? members.filter(m => list(m.roleIds).includes(existingAdmin.id)) : [];
  const adminReuseSafe = !!existingAdmin && adminHolders.every(m => {
    const a = linkedByPerson.get(m.id);
    return a && a.role === 'admin';
  });

  const newlyGainingCues = [];
  const newlyGainingAuthor = [];
  const preservedHolders = [];

  for (const m of members) {
    const a = linkedByPerson.get(m.id);
    const hadAdmin = a?.role === 'admin';
    const hadCues = a ? hasPermission(a, 'cues') : false;
    const hadAuthor = a ? hasPermission(a, 'author') : false;
    const mRoles = list(m.roleIds);

    if (technik && mRoles.includes(technik.id) && a && !hadCues) {
      newlyGainingCues.push({ personId: m.id, name: m.name, uid: a.uid, status: a.status, active: m.active !== false });
    }
    if (autor && mRoles.includes(autor.id) && a && !hadAuthor) {
      newlyGainingAuthor.push({
        personId: m.id, name: m.name, uid: a.uid, status: a.status, active: m.active !== false,
        claimableDrafts: a.status === 'approved' && m.active !== false ? claimableDraftsFor(store, m.id, a.uid) : [],
      });
    }
    if (a) {
      const preserved = [];
      if (hadAdmin) preserved.push('admin');
      for (const p of accountPermissionKeys) {
        if (p === 'author' ? hadAuthor : (!hadAdmin && hasPermission(a, p))) preserved.push(p);
      }
      if (preserved.length) preservedHolders.push({ personId: m.id, name: m.name, uid: a.uid, status: a.status, rights: preserved });
    }
  }

  return {
    alreadyMigrated,
    roles: {
      technik: technik ? { action: 'attach_cues', id: technik.id, name: technik.name } : { action: 'none_present' },
      autor: autor ? { action: 'attach_author', id: autor.id, name: autor.name } : { action: 'create', id: fixedRightRoles.author.id, name: fixedRightRoles.author.name },
      admin: existingAdmin
        ? (adminReuseSafe
          ? { action: 'attach_admin', id: existingAdmin.id, name: existingAdmin.name }
          : { action: 'create_separate_avoiding_escalation', existingId: existingAdmin.id, existingHolders: adminHolders.map(m => m.name) })
        : { action: 'create', id: fixedRightRoles.admin.id, name: fixedRightRoles.admin.name },
    },
    newlyGainingCues,
    newlyGainingAuthor,
    preservedHolders,
  };
}

/**
 * One-time rollout migration (`migrations['role-permissions-v1']`), run inside a transaction
 * AFTER `migrateGroupsToRoles`. Handles both fresh and existing production databases:
 * - Attaches `cues` to existing `Technik` (per A3), WITHOUT adding non-Technik `cues` holders to `Technik` (B4).
 * - Attaches `author` to existing `Autor` or creates `role-author` (`Autor`, `['author']`).
 * - Creates `role-admin` (`Admin`, `['admin']`) or reuses an existing `Admin` role ONLY if every holder
 *   is already an approved/suspended admin (prevents privilege escalation!).
 * - Assigns roles to preserve every existing approved/suspended linked account's rights (admin, author,
 *   events, script, cues), bumping changed member/role/account versions via `(v ?? 1) + 1` (B2).
 * - Calls `authorChanged` (both `startAgain` and `claimDrafts`) for accounts whose `author` state changed.
 * - Sends zero push notifications on startup.
 */
export function migrateRolePermissions(store) {
  if (store.get('migrations', rolePermissionsMigrationId)) return;

  // Snapshot pre-migration account rights BEFORE attaching any permissions to roles (Watchout 3).
  const preAccounts = new Map();
  for (const a of store.accounts()) {
    if (!['approved', 'suspended'].includes(a.status) || a.personId == null) continue;
    preAccounts.set(a.uid, {
      role: a.role,
      rawPerms: list(a.permissions),
      effective: new Set(effectiveAccountPermissions(a)),
    });
  }

  const allRoles = () => store.all('personRoles');
  const findByName = name => allRoles().find(r => lowerDe(r.name) === lowerDe(name)) ?? null;
  const members = () => store.all('members');
  const linkedAccountFor = personId => store.accounts().find(a => a.personId === personId && ['approved', 'suspended'].includes(a.status)) ?? null;

  // Migrate any legacy inline `permissions` on `personRoles` into `rolePermissions` entity kind.
  for (const r of allRoles()) {
    if (Object.hasOwn(r, 'permissions')) {
      const { permissions, ...cleanRole } = r;
      if (list(permissions).length) setRolePermissions(store, r.id, list(permissions).filter(p => rolePermissionKeys.includes(p)));
      store.put('personRoles', r.id, cleanRole);
    }
  }

  const attachPermission = (role, perm) => {
    const before = rolePermissionsOf(store, role.id);
    const next = normalizeRolePermissions([...before, perm], (_, msg) => { throw new Error(msg); });
    if (!samePermissionSet(before, next)) {
      setRolePermissions(store, role.id, next);
      store.put('personRoles', role.id, { ...role, version: (role.version ?? 1) + 1 });
    }
  };

  // 1. `Technik` -> `cues` (if present; per A3).
  const technik = findByName('Technik');
  if (technik) attachPermission(technik, 'cues');

  // 2. `Autor` -> `author` (attach if present, else create `role-author`; per A3).
  let autor = findByName('Autor');
  if (autor) {
    attachPermission(autor, 'author');
  } else {
    const roleId = store.get('personRoles', fixedRightRoles.author.id) ? randomUUID() : fixedRightRoles.author.id;
    autor = { id: roleId, name: fixedRightRoles.author.name, version: 1 };
    store.put('personRoles', roleId, autor);
    setRolePermissions(store, roleId, ['author']);
  }

  // 3. `Admin` -> `admin` (reuse existing `Admin` role ONLY if all holders are already admins; else create fresh).
  let adminRole = allRoles().find(r => rolePermissionsOf(store, r.id).includes('admin')) ?? null;
  if (!adminRole) {
    const existingAdmin = findByName('Admin');
    const holders = existingAdmin ? members().filter(m => list(m.roleIds).includes(existingAdmin.id)) : [];
    const safeToReuse = !!existingAdmin && holders.every(m => {
      const a = linkedAccountFor(m.id);
      return a && preAccounts.get(a.uid)?.role === 'admin';
    });
    if (safeToReuse) {
      attachPermission(existingAdmin, 'admin');
      adminRole = store.get('personRoles', existingAdmin.id);
    } else {
      const roleId = store.get('personRoles', fixedRightRoles.admin.id) ? randomUUID() : fixedRightRoles.admin.id;
      const name = existingAdmin ? uniqueRoleName(store, 'App-Admin') : fixedRightRoles.admin.name;
      adminRole = { id: roleId, name, version: 1 };
      store.put('personRoles', roleId, adminRole);
      setRolePermissions(store, roleId, ['admin']);
    }
  }

  const cfg = { ...configOf(store), admin: adminRole.id, author: autor.id };

  // Helper for preserving pre-existing non-admin `events` / `script` / `cues` holders WITHOUT
  // adding them to unrelated audience groups like `Technik` (B4).
  const ensureMigratedRightRole = perm => {
    if (cfg[perm] && store.get('personRoles', cfg[perm])) return cfg[perm];
    const spec = fixedRightRoles[perm];
    const sameName = findByName(spec.name);
    if (sameName) {
      const holders = members().filter(m => list(m.roleIds).includes(sameName.id));
      const allHadRight = holders.every(m => {
        const a = linkedAccountFor(m.id);
        return a && preAccounts.get(a.uid)?.effective.has(perm);
      });
      if (allHadRight && rolePermissionsOf(store, sameName.id).every(p => p === perm)) {
        attachPermission(sameName, perm);
        cfg[perm] = sameName.id;
        return sameName.id;
      }
    }
    const roleId = store.get('personRoles', spec.id) ? randomUUID() : spec.id;
    const name = uniqueRoleName(store, spec.name);
    store.put('personRoles', roleId, { id: roleId, name, version: 1 });
    setRolePermissions(store, roleId, [perm]);
    cfg[perm] = roleId;
    return roleId;
  };

  // 4. Preserve every existing approved/suspended linked account's rights on their member's `roleIds`.
  for (const a of store.accounts()) {
    const pre = preAccounts.get(a.uid);
    if (!pre) continue;
    const member = store.get('members', a.personId);
    if (!member) continue;
    const beforeRoleIds = list(member.roleIds);
    const roleIds = [...beforeRoleIds];
    const covered = () => effectiveRightsFromRoleIds(store, roleIds);

    if (pre.role === 'admin' && covered().role !== 'admin') {
      if (!roleIds.includes(adminRole.id)) roleIds.push(adminRole.id);
    }
    if (pre.effective.has('author') && !hasPermission(covered(), 'author')) {
      if (!roleIds.includes(autor.id)) roleIds.push(autor.id);
    }
    if (pre.role !== 'admin') {
      for (const perm of ['events', 'script', 'cues']) {
        if (pre.effective.has(perm) && !hasPermission(covered(), perm)) {
          const rid = ensureMigratedRightRole(perm);
          if (!roleIds.includes(rid)) roleIds.push(rid);
        }
      }
    }
    if (roleIds.length !== beforeRoleIds.length || roleIds.some((id, i) => id !== beforeRoleIds[i])) {
      store.put('members', member.id, { ...member, roleIds, version: (member.version ?? 1) + 1 });
    }
  }

  saveConfig(store, cfg);

  // 5. Sync all approved/suspended linked accounts from their members' roles (no pushes; call `authorChanged` on flip).
  for (const a of store.accounts()) {
    if (!['approved', 'suspended'].includes(a.status) || a.personId == null) continue;
    const member = store.get('members', a.personId);
    if (!member) continue;
    const next = effectiveRightsFromRoleIds(store, member.roleIds);
    const beforePerms = list(a.permissions);
    if (a.role === next.role && samePermissionSet(beforePerms, next.permissions)) continue;
    const hadAuthor = hasPermission(a, 'author');
    const nowAuthor = hasPermission(next, 'author');
    store.saveAccount({ ...a, role: next.role, permissions: next.permissions, version: (a.version ?? 1) + 1 });
    if (nowAuthor !== hadAuthor) authorChanged(store, a.uid);
  }

  store.put('migrations', rolePermissionsMigrationId, { at: now() });
}

/**
 * Post-migration startup reconciliation (B5 auto-rollback resilience):
 * 1. Cleans up orphaned `rolePermissions` rows for roles deleted while rolled back to <= 0.26.0.
 * 2. If any approved/suspended linked account's effective rights drifted from its member's `roleIds`
 *    (e.g. edited on 0.26.0 via `account.role`/`account.permissions`/`account.approve`, or inserted
 *    directly), reconciles `member.roleIds` so **account wins**, bumps `member.version` via `(v ?? 1) + 1`,
 *    and logs clearly. Completely idempotent (0 writes on normal restarts).
 */
export function reconcileRolePermissions(store, { log = console.log } = {}) {
  const validRoleIds = new Set(store.all('personRoles').map(r => r.id));
  for (const row of store.all('rolePermissions')) {
    if (!validRoleIds.has(row.id)) store.delete('rolePermissions', row.id);
  }
  const reconciled = [];
  for (const a of store.accounts()) {
    if (!['approved', 'suspended'].includes(a.status) || a.personId == null) continue;
    const member = store.get('members', a.personId);
    if (!member) continue;
    const fromRoles = effectiveRightsFromRoleIds(store, member.roleIds);
    if (sameEffectiveRights(a, fromRoles)) continue;

    // Account wins: adjust `member.roleIds` so derived effective rights match `a`.
    let roleIds = [...list(member.roleIds)];
    const wantAdmin = a.role === 'admin';
    const wantAuthor = hasPermission(a, 'author');
    const wantEffective = new Set(effectiveAccountPermissions(a));

    // Remove roles granting rights the account no longer has.
    const dropGranting = perm => {
      roleIds = roleIds.filter(rid => !rolePermissionsOf(store, rid).includes(perm));
    };
    if (!wantAdmin) dropGranting('admin');
    if (!wantAuthor) dropGranting('author');
    if (!wantAdmin) {
      for (const perm of ['events', 'script', 'cues']) {
        if (!wantEffective.has(perm)) dropGranting(perm);
      }
    }

    // Add dedicated roles for any rights the account holds that are not yet granted.
    const covered = () => effectiveRightsFromRoleIds(store, roleIds);
    if (wantAdmin && covered().role !== 'admin') {
      const rid = ensureAdminRole(store);
      if (!roleIds.includes(rid)) roleIds.push(rid);
    }
    if (wantAuthor && !hasPermission(covered(), 'author')) {
      const rid = ensureDedicatedRightRole(store, 'author');
      if (!roleIds.includes(rid)) roleIds.push(rid);
    }
    if (!wantAdmin) {
      for (const perm of ['events', 'script', 'cues']) {
        if (wantEffective.has(perm) && !hasPermission(covered(), perm)) {
          const rid = ensureDedicatedRightRole(store, perm);
          if (!roleIds.includes(rid)) roleIds.push(rid);
        }
      }
    }

    store.put('members', member.id, { ...member, roleIds, version: (member.version ?? 1) + 1 });
    // Keep account's materialized permissions canonical (e.g. at most ['author'] for admins).
    const next = effectiveRightsFromRoleIds(store, roleIds);
    if (a.role !== next.role || !samePermissionSet(list(a.permissions), next.permissions)) {
      store.saveAccount({ ...a, role: next.role, permissions: next.permissions, version: (a.version ?? 1) + 1 });
    }
    store.audit('system', 'rolePermissions.reconcile', a.uid);
    reconciled.push(a.uid);
  }
  if (reconciled.length) {
    log?.(`Reconciled role permissions after rollback for ${reconciled.length} account(s).`);
  }
  return reconciled;
}
