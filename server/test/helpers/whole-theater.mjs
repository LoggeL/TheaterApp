// The real server for tests of the app (test/real_theater.dart): its routes, its database in memory and
// invented people, with a worker of its own instead of the one on the computer. Whoever sends the name
// of a login as the token is that person. Listens on 127.0.0.1 only and ends with its standard input.
//
//   → {"port":51234,"people":{"sam":2,…}}      once it listens
//   ← {"id":1,"worker":{…}}                    see `commands`; each is answered with its id
import { mkdtempSync, readdirSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import { Store } from '../../src/store.mjs';
import { Theater } from '../../src/theater.mjs';
import { createHttpServer } from '../../src/http.mjs';
import { AiDesk } from '../../src/ai-desk.mjs';
import { SceneStructure } from '../../src/scene-structure.mjs';
import { StoryAi } from '../../src/story-ai.mjs';
import { aiWorker } from './ai-worker.mjs';
import { realWorker } from './real-worker.mjs';

const home = mkdtempSync(join(tmpdir(), 'whole-theater-')), directory = join(home, 'ai');
const store = new Store(), theater = new Theater(store, { bootstrapEmail: 'alex@example.com' });
const identity = uid => ({ uid, name: uid[0].toUpperCase() + uid.slice(1), email: `${uid}@example.com`, email_verified: true });
theater.session(identity('alex'));

// Sam writes, Rita is to read along, Kim belongs to the ensemble. Robin may edit scripts, but not Sam's.
const people = { alex: store.account('alex').personId };
let n = 0;
const act = body => theater.action('alex', body, `whole-${++n}`);
for (const [uid, permissions] of [['sam', ['script', 'author']], ['rita', []], ['kim', []], ['robin', ['script']]]) {
  people[uid] = act({ action: 'member.save', name: identity(uid).name }).id;
  theater.session(identity(uid));
  act({ action: 'account.approve', uid, personId: people[uid], version: 1, role: 'member' });
  if (permissions.length) act({ action: 'account.permissions', uid, permissions, known: ['events', 'script', 'author'], version: 2 });
}

// What the worker says next, the last one again and again.
let answers = [{ reason: 'failed' }];
const worker = aiWorker(directory, () => { const [next] = answers; if (answers.length > 1) answers.shift(); return next; });
const aiDesk = new AiDesk(directory);
const structure = new SceneStructure({ desk: aiDesk });
const storyAi = new StoryAi({ desk: aiDesk });
const server = createHttpServer({ theater, structure, storyAi, verifyToken: async uid => identity(uid) });
structure.start();
storyAi.start();

let service = null;
const commands = {
  /** The service of the computer in place of the worker, with `answers` for its Codex. */
  service({ answers: list }) {
    if (!service) { worker.stop(); rmSync(join(directory, 'alive'), { force: true }); service = realWorker(directory, join(home, 'service')); }
    service.answers = list;
    return {};
  },
  /** What the service was asked and what it wrote down, and the files that are left in its folder. */
  served: () => ({ asked: service.asked, log: service.log, left: ['in', 'run', 'out', 'cancel'].flatMap(name => readdirSync(join(directory, name)).map(file => `${name}/${file}`)) }),
  /** `answers`: see aiWorker; `{ "wait": true }` stands for none. `asleep`: seconds since the last sign of life. */
  worker({ answers: list, asleep, there }) {
    if (list) answers = list.map(x => (x.wait ? null : x));
    if (asleep !== undefined) worker.asleepFor(asleep);
    if (there !== undefined) worker.alive = there;
    return {};
  },
  /** The orders so far, whom somebody cancelled, and everything the server keeps, to look for texts in. */
  state: () => ({ orders: worker.orders, cancelled: worker.cancelled, tables: Object.fromEntries(store.db.prepare("SELECT name FROM sqlite_master WHERE type='table'").all().map(({ name }) => [name, store.db.prepare(`SELECT * FROM "${name}"`).all()])) }),
};
const say = value => process.stdout.write(`${JSON.stringify(value)}\n`);
const end = () => { worker.stop(); service?.stop(); structure.close(); storyAi.close(); server.closeAllConnections(); server.close(); store.close(); rmSync(home, { recursive: true, force: true }); process.exit(0); };
createInterface({ input: process.stdin }).on('line', line => {
  const { id, ...command } = JSON.parse(line), [[name, value]] = Object.entries(command);
  try { say({ id, ...commands[name](value) }); } catch (error) { say({ id, error: String(error.stack) }); }
}).on('close', end);
process.on('SIGTERM', end);
server.listen(0, '127.0.0.1', () => say({ port: server.address().port, people }));
