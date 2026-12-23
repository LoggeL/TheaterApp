import test from 'node:test';
import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import { Store } from '../src/store.mjs';
import { Theater } from '../src/theater.mjs';
import { ScriptFocusBridge } from '../src/script-focus.mjs';
import { toScriptDocument } from '../src/mobile-scripts.mjs';
import { createScript, publishScript, saveScriptOps, scriptSource, takeOverScript } from '../src/script-source.mjs';
import { plainTable, serve, writers } from './script-fixture.mjs';

function setup(t) {
 const store=new Store(); const theater=new Theater(store,{bootstrapEmail:'admin@example.invalid'});
 theater.session({uid:'admin',email:'admin@example.invalid',email_verified:true});
 store.put('productions','play',{id:'play',directorMemberIds:[]});store.put('scripts','play',{revision:'v1',cues:[{id:'cue',ordinal:1,sceneId:'1'}]});
 class FakeSocket extends EventEmitter {
  connected=false; sent=[];
  connect(){this.connected=true; super.emit('connect');}
  disconnect(){this.connected=false; super.emit('disconnect');}
  incoming(event,data){super.emit(event,data);}
  emit(event,data){this.sent.push([event,data]);queueMicrotask(()=>{
   if(event==='join_play')this.incoming('set_director',{director:'Niemand',isDirector:false,success:true});
   if(event==='set_director')this.incoming('set_director',{director:data.name,isDirector:true,success:true});
   if(event==='set_marker')this.incoming('marker_update',{...data,sequence:10});
   if(event==='clear_marker')this.incoming('marker_clear',{playId:'play',sequence:11});
  });return true;}
 }
 const socket=new FakeSocket(), bridge=new ScriptFocusBridge(theater,{url:'https://example.invalid',password:'test',socketFactory:()=>socket});
 t.after(()=>{bridge.close();store.close();});return {store,theater,bridge,socket};
}

test('app publishes canonical marker to the legacy room and recovers its clear',async t=>{
 const {bridge,socket}=setup(t);
 const initial=await bridge.focus('admin','play',null);
 const update=await bridge.focus('admin','play',{revision:'v1',cueId:'cue',sequence:initial.sequence});
 assert.equal(update.cueId,'cue');assert.equal(update.source,'skript');assert.equal(update.connected,true);
 assert.ok(socket.sent.some(([e,d])=>e==='set_marker'&&d.scriptRevision==='v1'&&d.ordinal===1));
 const clear=await bridge.focus('admin','play',{revision:'v1',cueId:null});assert.equal(clear.cueId,null);assert.ok(clear.sequence>update.sequence);
});
test('wrong revision, unknown cue and foreign room cannot corrupt app focus',async t=>{
 const {bridge,socket}=setup(t);await bridge.focus('admin','play',null);
 for(const change of [{playId:'other',scriptRevision:'v1',cueId:'cue'},{playId:'play',scriptRevision:'v2',cueId:'cue'},{playId:'play',scriptRevision:'v1',cueId:'missing'}])socket.incoming('marker_update',change);
 assert.equal((await bridge.focus('admin','play',null)).cueId,null);
 socket.incoming('marker_update',{playId:'play',scriptRevision:'v1',cueId:'cue',sequence:22});
 socket.incoming('marker_clear',{playId:'play',sequence:21});
 assert.equal((await bridge.focus('admin','play',null)).cueId,'cue');
});
test('member cannot claim legacy director and stale app writes are rejected',async t=>{
 const {bridge,theater,store,socket}=setup(t);theater.session({uid:'m',email:'m@example.invalid',email_verified:true});
 store.put('members',99,{id:99,name:'Member',active:true});store.saveAccount({...store.account('m'),personId:99,status:'approved'});
 await assert.rejects(()=>bridge.focus('m','play',{revision:'v1',cueId:'cue'}),e=>e.status===403);
 assert.equal(socket.sent.some(([e])=>e==='set_director'),false);
 await assert.rejects(()=>bridge.focus('admin','play',{revision:'old',cueId:'cue'}),e=>e.status===409);
});

// --- plays taken over: directed in the app, shown on the old page as well ---

const settle = async () => { for (let i = 0; i < 5; i++) await new Promise(resolve => setImmediate(resolve)); };

/**
 * The old service as its app.py is, with the one room of `garten`: it confirms every message, only
 * its director sets marks, whoever joins gets the mark there is, and a restart forgets everything.
 * `delay` makes it slow, `silent` lets it answer nothing at all.
 */
class OldService {
  constructor() { Object.assign(this, { up: true, silent: false, delay: 0, password: 'geheim', sockets: new Set(), opened: 0, log: [] }); this.forget(); }
  forget() { this.director = null; this.mark = undefined; this.sequence = 0; }
  socket = () => { this.opened++; return new OldSocket(this); };
  room(event, data, except) { for (const x of this.sockets) if (x.joined && x !== except) x.receive(event, data); }
  drop(socket) {
    if (!this.sockets.delete(socket)) return;
    socket.joined = false;
    if (this.director?.socket === socket) { this.director = null; this.room('unset_director', { director: 'Niemand', isDirector: false }); }
  }
  stop() { this.up = false; for (const x of [...this.sockets]) x.lose(); this.forget(); }
  start() { this.up = true; for (const x of this.waiting) x.attempt(); }
  waiting = new Set();
  /** The mark as the stage view shows it. */
  get cueId() { return this.mark?.cueId; }
  /** Marks and clears the app sent, in order. */
  get sent() { return this.log.filter(([event]) => event.endsWith('_marker')).map(([, data]) => data?.cueId ?? null); }
  next(event) { this.sequence = Math.max(this.sequence + 1, Date.now() * 1000); return event; }
  handle(socket, event, data) {
    const director = this.director;
    if (event === 'join_play') {
      socket.joined = true;
      socket.receive('set_director', { success: true, director: director?.name ?? 'Niemand', isDirector: director?.socket === socket });
      if (this.mark) socket.receive('marker_update', this.mark); else if (this.sequence) socket.receive('marker_clear', { playId: 'garten', sequence: this.sequence });
    } else if (event === 'set_director') {
      if (data.password !== this.password) return socket.receive('set_director', { success: false, message: 'Falsches Passwort' });
      this.director = { name: data.name, socket };
      const [kind, says] = director ? ['director_takeover', { previousDirector: director.name, newDirector: data.name }] : ['set_director', { success: true, director: data.name }];
      if (director) director.socket.receive(kind, { ...says, isDirector: false });
      socket.receive(kind, { ...says, isDirector: true });
      this.room(kind, { ...says, isDirector: false }, socket);
    } else if (director?.socket === socket) {
      this.next();
      this.mark = event === 'set_marker' ? { ...data, sequence: this.sequence } : null;
      if (this.mark) this.room('marker_update', this.mark); else this.room('marker_clear', { playId: 'garten', sequence: this.sequence });
    }
  }
  /** Somebody at the old page, whose script has another revision than the app by now. */
  async page(name) {
    const socket = new OldSocket(this); socket.person = true; socket.connect(); await settle();
    const tell = async (event, ...data) => { socket.emit(event, ...data); await settle(); };
    await tell('join_play', { playId: 'garten' });
    return { direct: () => tell('set_director', { name, password: this.password }), mark: (cueId, extra) => tell('set_marker', { protocolVersion: 2, playId: 'garten', scriptRevision: 'script-v1-alt', cueId, ordinal: 1, ...extra }), clear: () => tell('clear_marker'), leave: () => socket.disconnect(), socket };
  }
}
class OldSocket extends EventEmitter {
  constructor(service) { super(); Object.assign(this, { service, connected: false, active: false }); }
  connect() { this.active = true; queueMicrotask(() => this.attempt()); return this; }
  attempt() {
    if (!this.active || this.connected) return;
    if (!this.service.up) { this.service.waiting.add(this); super.emit('connect_error', new Error('websocket error')); return; }
    this.service.waiting.delete(this); this.service.sockets.add(this); this.connected = true; super.emit('connect');
  }
  disconnect() { this.active = false; this.service.waiting.delete(this); this.service.drop(this); if (this.connected) { this.connected = false; super.emit('disconnect', 'io client disconnect'); } return this; }
  /** The connection breaks; the real client then tries again by itself. */
  lose() { this.service.drop(this); this.connected = false; super.emit('disconnect', 'transport close'); queueMicrotask(() => this.attempt()); }
  receive(event, data) { if (this.connected) super.emit(event, structuredClone(data)); }
  emit(event, ...args) {
    assert.ok(this.connected, 'what is sent without a connection would arrive late');
    const answer = typeof args.at(-1) === 'function' ? args.pop() : () => {}, { service } = this;
    if (event === 'clear_marker') assert.equal(args.length, 0, 'the old service takes no argument here');
    if (!this.person) service.log.push([event, args[0]]);
    const work = () => { if (this.connected && !service.silent) { service.handle(this, event, args[0]); answer(); } };
    if (service.delay) setTimeout(work, service.delay); else queueMicrotask(work);
    return true;
  }
}

/** `garten` taken over, with somebody who directs it in the app and the old service beside it. */
async function shared(t, { mock = false } = {}) {
  // The bridge tells the log what the app does not say.
  const said = []; t.mock.method(console, 'error', (...x) => said.push(x.join(' ')));
  if (mock) t.mock.timers.enable({ apis: ['setTimeout', 'setInterval', 'Date'], now: Date.parse('2026-12-27T18:00:00Z') });
  const all = writers(t), { theater, store, people } = all, rows = plainTable(), old = new OldService();
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, toScriptDocument('garten', rows));
  await takeOverScript(theater, 'admin', 'garten', all.service);
  store.put('productions', 'garten', { ...store.get('productions', 'garten'), directorMemberIds: [people.robin] });
  const start = () => { const bridge = new ScriptFocusBridge(theater, { url: 'https://skript.example', password: 'geheim', socketFactory: old.socket }); t.after(() => bridge.close()); return bridge; };
  const bridge = start();
  const cues = () => store.get('scripts', 'garten').cues, line = text => cues().find(c => c.text === text).id;
  const mark = (cueId, uid = 'robin', by = bridge) => by.focus(uid, 'garten', { cueId, revision: store.get('scripts', 'garten').revision });
  let n = 0;
  const write = ops => { const { source } = scriptSource(theater, 'sam', 'garten'); const { rejected, seq } = saveScriptOps(theater, 'sam', 'garten', { batchId: `b-${++n}`, base: source.seq, ops }); assert.deepEqual(rejected, []); publishScript(theater, 'sam', 'garten', { seq }); };
  return { ...all, old, bridge, start, said, cues, line, mark, write, now: () => store.get('focus', 'garten') };
}
const direction = (id, after, text, sceneId = '1') => ({ op: 'block.insert', id, sceneId, after, kind: 'direction', roles: [], text, microphone: '' });

test('taken over: the old page follows every mark of the app and the clear', async t => {
  const { old, bridge, theater, line, mark, now } = await shared(t), stage = await old.page('Bühne'), seen = [];
  stage.socket.on('marker_update', x => seen.push(x)); stage.socket.on('marker_clear', () => seen.push(null));
  const first = await mark(line('Schon wieder?'));
  assert.deepEqual([first.cueId, first.canDirect, first.director.name], [line('Schon wieder?'), true, 'Robin']);
  assert.deepEqual(Object.keys(first).filter(k => ['connected', 'source'].includes(k)), [], 'the answer is that of the app alone');
  await settle();
  // With a revision, another one than its own, the old page would refuse the mark.
  assert.deepEqual(seen.map(({ sequence, ...x }) => x), [{ protocolVersion: 2, playId: 'garten', cueId: line('Schon wieder?') }]);
  assert.equal(old.director.name, 'Robin');
  await mark(line('Vorhang')); await settle();
  assert.equal(old.cueId, line('Vorhang'));
  await mark(null); await settle();
  assert.equal(seen.at(-1), null);
  assert.equal(now().cueId, null);
  assert.equal(old.log.filter(([e]) => e === 'set_director').length, 1, 'directing is taken once');
  // Another person who directs in the app is named there, too.
  await mark(line('Vorhang'), 'admin'); await settle();
  assert.deepEqual([old.director.name, old.cueId, theater.focus('kim', 'garten').cueId], ['Alex', line('Vorhang'), line('Vorhang')]);
});

test('taken over: a line the old page does not know is shown at the last one before it', async t => {
  const { old, write, line, mark, cues } = await shared(t), at = async cueId => { await mark(cueId); await settle(); return old.cueId; };
  const [tomatoes, again, off, birds] = ['Die Tomaten sind weg.', 'Schon wieder?', 'Bruno geht ab.', 'Vogelstimmen'].map(line);
  const mics = Object.fromEntries(cues().filter(c => c.isAutoMic).map(c => [`${c.sceneId} ${c.micCueType} ${c.text}`, c.id])), heading = line('Im Garten');
  // Microphone cues and headings are lines of the old page, too.
  for (const id of cues().map(c => c.id)) assert.equal(await at(id), id);
  write([direction('neu', tomatoes, 'Neu'), direction('neuer', 'neu', 'Noch neuer'), { op: 'scene.insert', id: 'zugabe', after: '2', number: '3', title: 'Zugabe' }, direction('erste', null, 'Applaus', 'zugabe'), { op: 'scene.insert', id: 'vorspiel', after: null, number: '0a', title: 'Vorspiel' }, direction('vor', null, 'Musik', 'vorspiel')]);
  assert.deepEqual([await at('neu'), await at('neuer'), await at(again)], [tomatoes, tomatoes, again]);
  assert.equal(await at('erste'), mics['2 AUS CLARA, ANNA'], 'a new scene at the end stays at the last cue');
  assert.equal(await at('scene-zugabe'), mics['2 AUS CLARA, ANNA']);
  assert.equal(await at(heading), heading);
  await at(birds);
  assert.equal(await at('vor'), undefined, 'before the first line there is no mark');
  // A line right behind a microphone cue is shown at that cue.
  write([direction('dahinter', line('Anna kommt mit einer Gießkanne.'), 'Sie stolpert.')]);
  assert.equal(cues()[cues().findIndex(c => c.id === 'dahinter') - 1].id, mics['1 EIN ANNA']);
  assert.equal(await at('dahinter'), mics['1 EIN ANNA']);
  // Bruno speaks once more further down: his cue keeps its id and moves, but not on the old page.
  write([{ op: 'block.insert', id: 'bruno', sceneId: '1', after: birds, kind: 'dialogue', roles: ['BRUNO'], text: 'Bin wieder da.', microphone: '' }, direction('ab', 'bruno', 'Bruno geht ab.')]);
  const moved = cues().find(c => c.id === mics['1 AUS BRUNO']);
  assert.ok(moved.ordinal > cues().find(c => c.id === birds).ordinal);
  assert.equal(await at(moved.id), birds, 'instead of jumping back');
  assert.equal(await at(off), off);
});

test('taken over: a director at the old page is followed in the app', async t => {
  const { old, bridge, line, mark, now, write } = await shared(t), follow = () => bridge.focus('kim', 'garten', null);
  assert.deepEqual([(await follow()).cueId, (await follow()).canDirect], [null, false]); await settle();
  const page = await old.page('Uli'); await page.direct();
  write([direction('neu', line('Schon wieder?'), 'Neu')]);
  await page.mark(line('Schon wieder?'));
  const seen = await follow();
  assert.deepEqual([seen.cueId, seen.revision, seen.source, seen.director], [line('Schon wieder?'), (await bridge.theater.script('kim', 'garten')).revision, 'skript', { id: 'skript', name: 'Uli' }]);
  assert.equal(seen.cueOrdinal, bridge.theater.script('kim', 'garten').cues.find(c => c.id === seen.cueId).ordinal, 'the place in the script of the app');
  await page.mark('cue-s-gestrichen-0');
  const room = bridge.rooms.get('garten');
  room.socket.receive('marker_update', { playId: 'anderes', cueId: line('Vorhang'), sequence: Date.now() * 1000 + 1e6 });
  room.socket.receive('marker_clear', { playId: 'garten', sequence: 1 });
  assert.deepEqual({ ...now(), canDirect: false }, seen, 'unknown lines, other plays and what is late change nothing');
  await page.clear();
  assert.deepEqual([now().cueId, now().sequence], [null, seen.sequence + 1]);
  // The app takes over, and its own marks do not come back as marks of the old page.
  const own = await mark(line('Vorhang')); await settle();
  assert.deepEqual([old.director.name, old.cueId, now().sequence, now().source], ['Robin', line('Vorhang'), own.sequence, undefined]);
  await page.mark(line('Schon wieder?'));
  assert.equal(now().cueId, line('Vorhang'), 'whoever was replaced marks nothing any more');
  // And back again.
  await page.direct(); await page.mark(line('Schon wieder?'));
  assert.equal(now().cueId, line('Schon wieder?'));
  assert.deepEqual(old.sent, [line('Vorhang')]);
});

test('taken over: without the old service, or with a wrong password, the app directs as always', async t => {
  const { old, bridge, line, mark, now, said, theater } = await shared(t);
  old.up = false;
  const api = await serve(t, { theater, focusBridge: bridge }), answer = await api('robin')('PUT', '/productions/garten/focus', { cueId: line('Vorhang') });
  assert.deepEqual([answer.status, answer.body.cueId, answer.body.connected], [200, line('Vorhang'), undefined]);
  assert.equal((await api('kim')('GET', '/productions/garten/focus')).body.cueId, line('Vorhang'));
  assert.equal((await api('robin')('DELETE', '/productions/garten/focus')).body.cueId, null);
  await mark(line('Schon wieder?')); await settle();
  assert.equal(now().cueId, line('Schon wieder?'));
  assert.deepEqual(said, ['Skript service: not reachable (websocket error)'], 'the log says so once');
  // It comes up later and gets the present mark, none of those before.
  old.start(); await settle();
  assert.deepEqual([old.cueId, old.sent], [line('Schon wieder?'), [line('Schon wieder?')]]);
  old.password = 'geändert'; old.stop(); old.start(); await settle();
  const last = await mark(line('Vorhang')); await settle();
  assert.deepEqual([now().cueId, now().sequence, old.cueId, old.director], [line('Vorhang'), last.sequence, undefined, null]);
  assert.match(said.at(-1), /password/);
  // Somebody there still can direct, and the app follows.
  const page = await old.page('Uli'); await page.direct(); await page.mark(line('Schon wieder?'));
  assert.equal(now().cueId, line('Schon wieder?'));
});

test('taken over: a bridge that cannot even connect does not matter', async t => {
  const { theater, line, said } = await shared(t), bridge = new ScriptFocusBridge(theater, { url: '', password: '', socketFactory: () => { throw new Error('no connection'); } });
  t.after(() => bridge.close());
  assert.equal((await bridge.focus('robin', 'garten', { cueId: line('Vorhang') })).cueId, line('Vorhang'));
  assert.deepEqual(said, ['Skript service: no connection']);
});

test('taken over: clicking on faster than the old service answers leaves out what is past', async t => {
  const { old, mark, now, cues } = await shared(t, { mock: true }), ids = cues().slice(0, 8).map(c => c.id);
  old.delay = 3000;
  const pass = async ms => { t.mock.timers.tick(ms); await settle(); };
  const answers = [];
  await settle();
  for (const id of ids.slice(0, 5)) { answers.push(await mark(id)); await settle(); }
  assert.deepEqual([answers.map(x => x.cueId), old.cueId], [ids.slice(0, 5), undefined], 'the app has its answers before the old service said a word');
  await pass(3000); await pass(3000);
  // Joined and directing; the mark that is on its way now is overtaken by two more.
  for (const id of ids.slice(5, 7)) { answers.push(await mark(id)); await settle(); }
  await pass(3000); await pass(3000); await pass(3000);
  assert.deepEqual(old.sent, [ids[4], ids[6]]);
  assert.equal(old.cueId, ids[6]);
  // Nothing of it came back: every click counted once.
  assert.deepEqual([now().cueId, now().sequence], [ids[6], answers[0].sequence + 6]);
});

test('taken over: a mark of the old page that crosses one of the app loses', async t => {
  const { old, bridge, line, mark, now } = await shared(t, { mock: true });
  await bridge.focus('kim', 'garten', null); await settle();
  const page = await old.page('Uli'), crossing = text => old.room(old.next('marker_update'), { playId: 'garten', cueId: line(text), sequence: old.sequence });
  await page.direct(); await page.mark(line('Schon wieder?'));
  assert.equal(now().cueId, line('Schon wieder?'));
  old.delay = 1000;
  const { sequence } = await mark(line('Vorhang')); crossing('Vogelstimmen');
  for (let i = 0; i < 2; i++) { t.mock.timers.tick(1000); await settle(); }
  crossing('Bruno geht ab.');
  assert.deepEqual([old.director.name, old.cueId, now().cueId, now().sequence], ['Robin', line('Vorhang'), line('Vorhang'), sequence]);
});

test('taken over: an old service that stops answering gets the present mark over a new connection', async t => {
  const { old, line, mark, now, said } = await shared(t, { mock: true });
  await mark(line('Schon wieder?')); await settle();
  old.silent = true;
  const { sequence } = await mark(line('Vorhang')); await settle();
  assert.deepEqual([now().cueId, old.cueId], [line('Vorhang'), line('Schon wieder?')]);
  t.mock.timers.tick(7000); await settle();
  await mark(line('Vogelstimmen'));
  old.silent = false; t.mock.timers.tick(7000); await settle();
  assert.deepEqual([old.cueId, old.director.name, now().cueId, now().sequence], [line('Vogelstimmen'), 'Robin', line('Vogelstimmen'), sequence + 1]);
  assert.match(said[0], /no answer/);
  assert.equal(old.log.filter(([e]) => e === 'join_play').length, 3);
});

test('taken over: after a break the old page is where the app is', async t => {
  const { old, bridge, line, mark, now } = await shared(t);
  await mark(line('Schon wieder?')); await settle();
  // The old service restarts and has forgotten everything.
  old.stop(); await settle(); old.start(); await settle();
  assert.deepEqual([old.cueId, old.director.name], [line('Schon wieder?'), 'Robin']);
  // Clicks during the break: only where the app is now.
  old.stop();
  for (const text of ['Bruno geht ab.', 'Vogelstimmen', 'Vorhang']) await mark(line(text));
  const { sequence } = now(); old.start(); await settle();
  assert.deepEqual(old.sent, ['Schon wieder?', 'Schon wieder?', 'Vorhang'].map(line));
  // A connection lost in between, with the service still knowing the mark.
  for (const x of [...old.sockets]) x.lose(); await settle();
  assert.deepEqual([old.cueId, now().cueId, now().sequence], [line('Vorhang'), line('Vorhang'), sequence]);
  // Sent away by the old service, the client stays away until the app is used again.
  for (const x of [...old.sockets]) { x.active = false; x.lose(); } old.forget(); await settle();
  await bridge.focus('kim', 'garten', null); await settle();
  assert.deepEqual([old.cueId, now().sequence], [line('Vorhang'), sequence]);
});

test('taken over: who stepped in at the old page during a break stays until the app marks something', async t => {
  const { old, bridge, line, mark, now } = await shared(t);
  await mark(line('Schon wieder?')); await settle();
  const [socket] = old.sockets, page = await old.page('Uli');
  // The network of the app is gone for a while.
  old.up = false; socket.lose(); await settle(); old.up = true;
  await page.direct(); await page.mark(line('Vogelstimmen'));
  old.start(); await settle();
  assert.ok(bridge.rooms.get('garten').joined);
  assert.deepEqual([old.director.name, old.cueId, now().cueId], ['Uli', line('Vogelstimmen'), line('Schon wieder?')]);
  await page.mark(line('Ich war es nicht.'));
  assert.equal(now().cueId, line('Ich war es nicht.'));
  await mark(line('Vorhang')); await settle();
  assert.deepEqual([old.director.name, old.cueId, now().cueId], ['Robin', line('Vorhang'), line('Vorhang')]);
});

test('taken over: after a restart of the server nothing old replaces the mark of the app', async t => {
  const { old, bridge, start, line, mark, now } = await shared(t), page = await old.page('Uli');
  await page.direct(); await page.mark(line('Schon wieder?')); page.leave();
  bridge.close();
  // The mark of the app is from a time without the bridge.
  bridge.theater.focus('robin', 'garten', { cueId: line('Vorhang') });
  const before = now(), again = start();
  assert.equal((await again.focus('robin', 'garten', null)).cueId, line('Vorhang')); await settle();
  assert.ok(again.rooms.get('garten').joined);
  assert.deepEqual(now(), before);
  assert.equal(old.cueId, line('Schon wieder?'), 'looking on takes nothing over');
  // Nor does a clear from before.
  again.close(); old.mark = null;
  const third = start();
  await third.focus('kim', 'garten', null); await settle();
  assert.ok(third.rooms.get('garten').joined);
  assert.deepEqual(now(), before);
  // The next mark in the app brings both together.
  await mark(line('Vogelstimmen'), 'robin', third); await settle();
  assert.deepEqual([old.cueId, now().cueId, now().sequence], [line('Vogelstimmen'), line('Vogelstimmen'), before.sequence + 1]);
});

test('taken over: ten idle minutes close the connection, the next click opens it at the right line', async t => {
  const { old, bridge, line, mark, now } = await shared(t, { mock: true }), stage = await old.page('Bühne');
  await mark(line('Schon wieder?')); await settle();
  for (let i = 0; i < 9; i++) { t.mock.timers.tick(60000); await settle(); }
  assert.equal(bridge.rooms.size, 1);
  // Somebody whose app is open keeps it.
  await bridge.focus('robin', 'garten', null);
  for (let i = 0; i < 9; i++) t.mock.timers.tick(60000);
  assert.equal(bridge.rooms.size, 1);
  for (let i = 0; i < 2; i++) t.mock.timers.tick(60000);
  await settle();
  assert.deepEqual([bridge.rooms.size, old.sockets.size, old.director], [0, 1, null]);
  assert.equal(old.cueId, line('Schon wieder?'), 'the stage view stays where it was');
  const seen = []; stage.socket.on('marker_update', x => seen.push(x.cueId));
  const { cueId, sequence } = await mark(line('Vorhang')); await settle();
  assert.deepEqual([cueId, seen, now().cueId, now().sequence], [line('Vorhang'), [line('Vorhang')], line('Vorhang'), sequence]);
});

test('taken over: whoever may not direct never takes the old page over', async t => {
  const { old, bridge, line, mark, now, write } = await shared(t), page = await old.page('Uli');
  await page.direct(); await page.mark(line('Schon wieder?'));
  for (const uid of ['kim', 'sam']) {
    await assert.rejects(mark(line('Vorhang'), uid), { status: 403 });
    await assert.rejects(bridge.focus(uid, 'garten', { cueId: null }), { status: 403 });
  }
  assert.deepEqual([old.opened, now()], [0, null], 'a refused mark does not even connect');
  await bridge.focus('kim', 'garten', null); await settle();
  for (const x of [...old.sockets]) if (!x.person) x.lose(); await settle();
  await assert.rejects(mark('unbekannt'), { status: 400 });
  await settle();
  assert.deepEqual([...new Set(old.log.map(([e]) => e))], ['join_play']);
  assert.equal(old.director.name, 'Uli');
});

test('a play that began in the app has no room at the old service and never opens one', async t => {
  const { theater, old, bridge } = await shared(t), { id } = createScript(theater, 'sam', { title: 'Neu', requestId: 'neu' });
  const { seq } = saveScriptOps(theater, 'sam', id, { batchId: 'erste', base: 0, ops: [{ op: 'scene.insert', id: 's', after: null, number: '1', title: 'Am See' }, direction('l1', null, 'Es regnet.', 's')] });
  publishScript(theater, 'sam', id, { seq });
  assert.equal((await bridge.focus('admin', id, { cueId: 'l1' })).cueId, 'l1');
  assert.equal((await bridge.focus('kim', id, null)).cueId, 'l1');
  assert.equal((await bridge.focus('admin', id, { cueId: null })).cueId, null);
  await settle();
  assert.deepEqual([old.opened, bridge.rooms.size], [0, 0]);
});
