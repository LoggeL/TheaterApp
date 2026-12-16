import { readFileSync } from 'node:fs';
import { applicationDefault, cert } from 'firebase-admin/app';

export function firebaseOptions(env = process.env) {
  const projectId = env.FIREBASE_PROJECT_ID;
  if (!projectId) throw new Error('FIREBASE_PROJECT_ID fehlt. Siehe server/.env.example.');
  if (env.FIREBASE_AUTH_EMULATOR_HOST) {
    if (env.NODE_ENV === 'production') throw new Error('Ein Produktionsserver darf keine Emulator-Tokens akzeptieren.');
    return { projectId };
  }
  // The self-hosted server mounts a service account file. Explicit cert()
  // lets Firebase sign passkey sessions locally without a remote IAM call.
  const file = env.GOOGLE_APPLICATION_CREDENTIALS;
  if (file) {
    let account;
    try { account = JSON.parse(readFileSync(file, 'utf8')); }
    catch { throw new Error('Die Firebase-Zugangsdaten konnten nicht gelesen werden.'); }
    if (account.type === 'service_account') {
      if (account.project_id !== projectId) throw new Error('Das Firebase-Dienstkonto gehört zu einem anderen Projekt.');
      return { projectId, credential: cert(account) };
    }
  }
  return { projectId, credential: applicationDefault() };
}
