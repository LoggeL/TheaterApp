// A worker for tests: answers the orders in `ai/` (docs/script-editor.md) the way the one on the
// computer does, without asking anybody. What it answers is up to the test.
import { mkdirSync, readFileSync, readdirSync, renameSync, rmSync, utimesSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

/**
 * Serves the orders in `directory` until `stop()`. `answer` gets an order (`{ id, prompt, schema, effort }`)
 * and its number, from 1, and gives
 *
 *   - `{ result }`  what the model wrote, already in the form of `schema`
 *   - `{ reason }`  why there is nothing: `timeout`, `failed` or `limit`
 *   - `null`        nothing at all: the order stays in `run/`
 *   - `undefined`   nobody looks after the orders: this one stays in `in/`
 *
 * `orders` are all it has taken, `cancelled` the ids somebody no longer wanted. With `alive` false
 * nobody is there, as far as the server can tell.
 */
export function aiWorker(directory, answer, { every = 15, alive = true } = {}) {
  const path = (...parts) => join(directory, ...parts), orders = [], cancelled = [];
  const list = name => { try { return readdirSync(path(name)); } catch { return []; } };
  const put = (name, text) => { writeFileSync(path(`${name}.tmp`), text, { mode: 0o600 }); renameSync(path(`${name}.tmp`), path(name)); };
  for (const name of ['', 'in', 'run', 'out', 'cancel']) mkdirSync(path(name), { recursive: true, mode: 0o700 });
  let running = null, there = alive;
  const breathe = () => { if (there) put('alive', ''); else rmSync(path('alive'), { force: true }); };
  const work = () => {
    for (const id of list('cancel')) { cancelled.push(id); rmSync(path('cancel', id), { force: true }); rmSync(path('run', `${id}.json`), { force: true }); rmSync(path('in', `${id}.json`), { force: true }); if (running === id) running = null; }
    if (!there || running) return;
    const [name] = list('in').filter(x => x.endsWith('.json')).sort();
    if (!name) return;
    const order = JSON.parse(readFileSync(path('in', name), 'utf8')), said = answer(order, orders.length + 1);
    if (said === undefined) return;
    renameSync(path('in', name), path('run', name));
    orders.push(order);
    // One at a time: whoever gets no answer holds up the next.
    if (said === null) { running = order.id; return; }
    rmSync(path('run', name));
    put(`out/${name}`, JSON.stringify({ v: 1, id: order.id, ...('result' in said ? { ok: true, result: said.result } : { ok: false, reason: said.reason }) }));
  };
  breathe();
  const working = setInterval(work, every), breathing = setInterval(breathe, 5000);
  return {
    orders, cancelled,
    get alive() { return there; },
    /** Goes away or comes back; `asleepFor` leaves the sign of life of that many seconds ago. */
    set alive(value) { there = value; running = null; breathe(); },
    asleepFor(seconds) { there = false; const at = new Date(Date.now() - seconds * 1000); put('alive', ''); utimesSync(path('alive'), at, at); },
    stop() { clearInterval(working); clearInterval(breathing); },
  };
}
