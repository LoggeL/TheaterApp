import { DatabaseSync } from 'node:sqlite';
import { previewRolePermissionsMigration } from '../src/role-permissions.mjs';

// Read-only dry-run preview of the 0.27.0 unified role-permissions migration.
// Usage: node server/scripts/role-permissions-preview.mjs [path/to/theater.sqlite]
const path = process.argv[2] ?? process.env.DATABASE_PATH ?? './data/theater.sqlite';
const db = new DatabaseSync(path, { readOnly: true });
const readOnlyStore = {
  db,
  get(kind, id) {
    const row = db.prepare('SELECT data FROM entities WHERE kind=? AND id=?').get(kind, String(id));
    return row ? JSON.parse(row.data) : null;
  },
  all(kind) {
    return db.prepare('SELECT data FROM entities WHERE kind=? ORDER BY id').all(kind).map(r => JSON.parse(r.data));
  },
  account(uid) {
    const r = db.prepare('SELECT * FROM accounts WHERE uid=?').get(uid);
    return r ? { ...JSON.parse(r.data), uid: r.uid, personId: r.person_id, status: r.status, role: r.role } : null;
  },
  accounts() {
    return db.prepare('SELECT uid FROM accounts ORDER BY rowid DESC').all().map(r => this.account(r.uid));
  },
};

try {
  const report = previewRolePermissionsMigration(readOnlyStore);
  console.log(JSON.stringify(report, null, 2));
} finally {
  db.close();
}
