import test from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync, randomUUID, verify } from 'node:crypto';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { initializeApp, deleteApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { firebaseOptions } from '../src/firebase-options.mjs';

const projectId = 'demo-theater-passkeys';

test('a mounted service account signs passkey sessions with its local key', async t => {
  const folder = mkdtempSync(join(tmpdir(), 'theater-firebase-'));
  t.after(() => rmSync(folder, { recursive: true, force: true }));
  const file = join(folder, 'service.json');
  const { publicKey, privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 });
  writeFileSync(file, JSON.stringify({
    type: 'service_account', project_id: projectId, client_email: 'test@example.invalid',
    private_key: privateKey.export({ type: 'pkcs8', format: 'pem' }),
  }), { mode: 0o600 });
  const env = { FIREBASE_PROJECT_ID: projectId, GOOGLE_APPLICATION_CREDENTIALS: file };
  assert.throws(() => firebaseOptions({ ...env, FIREBASE_PROJECT_ID: 'other' }), /anderen Projekt/);
  const app = initializeApp(firebaseOptions(env), randomUUID());
  t.after(() => deleteApp(app));
  const token = await getAuth(app).createCustomToken('test', { theater_passkey: 'test-only' });
  const [header, payload, signature] = token.split('.');
  assert.ok(verify('RSA-SHA256', Buffer.from(header + '.' + payload), publicKey, Buffer.from(signature, 'base64url')));
});

test('emulator ignores credentials and remains disabled in production', () => {
  const env = { FIREBASE_PROJECT_ID: projectId, FIREBASE_AUTH_EMULATOR_HOST: 'localhost:9099', GOOGLE_APPLICATION_CREDENTIALS: 'missing' };
  assert.deepEqual(firebaseOptions(env), { projectId });
  assert.throws(() => firebaseOptions({ ...env, NODE_ENV: 'production' }), /Produktionsserver/);
  assert.throws(() => firebaseOptions({}), /FIREBASE_PROJECT_ID/);
  assert.ok(firebaseOptions({ FIREBASE_PROJECT_ID: projectId }).credential);
});
