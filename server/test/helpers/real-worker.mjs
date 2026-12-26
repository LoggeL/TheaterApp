// The worker as it runs on the computer (tool/ai_worker.py), with a small program in place of Codex:
// for tests of the whole way. What Codex would say is up to the test.
import { spawn } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const codex = `#!${process.execPath}
const fs = require('node:fs'), path = require('node:path'), args = process.argv.slice(2), file = name => path.join(__dirname, name);
if (args[0] === 'features') process.exit(0);
const prompt = fs.readFileSync(0, 'utf8'), answers = JSON.parse(fs.readFileSync(file('answers.json'), 'utf8')), answer = answers.length > 1 ? answers.shift() : answers[0];
fs.writeFileSync(file('answers.json'), JSON.stringify(answers));
fs.appendFileSync(file('seen'), JSON.stringify({ prompt, args }) + '\\n');
if (answer.wait) setTimeout(() => {}, 60000);
else if ('result' in answer) fs.writeFileSync(args[args.indexOf('-o') + 1], JSON.stringify(answer.result));
else { console.log(JSON.stringify({ type: 'error', message: answer.reason === 'limit' ? 'You have hit your usage limit.' : 'unexpected status 500' })); process.exit(1); }
`;

/** Serves the orders in `directory`; the program and what it needs lie in `home`. */
export function realWorker(directory, home) {
  mkdirSync(home, { recursive: true });
  const file = name => join(home, name);
  writeFileSync(file('codex'), codex, { mode: 0o700 });
  writeFileSync(file('answers.json'), '[{"reason":"failed"}]');
  let said = '';
  const service = spawn('python3', [fileURLToPath(new URL('../../../tool/ai_worker.py', import.meta.url))], { env: { ...process.env, THEATER_AI_DIR: directory, THEATER_AI_CODEX: file('codex') }, stdio: ['ignore', 'pipe', 'pipe'] });
  for (const stream of [service.stdout, service.stderr]) stream.on('data', text => { said += text; });
  service.on('error', error => { said += error.message; });
  return {
    /** What Codex says next, the last one again and again: `{ result }`, `{ reason }` or `{ wait: true }`. */
    set answers(list) { writeFileSync(file('answers.json'), JSON.stringify(list)); },
    /** What Codex was asked, and the log of the service. */
    get asked() { return existsSync(file('seen')) ? readFileSync(file('seen'), 'utf8').trim().split('\n').map(line => JSON.parse(line)) : []; },
    get log() { return said; },
    stop() { service.kill('SIGTERM'); },
  };
}
