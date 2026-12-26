import test from 'node:test';
import assert from 'node:assert/strict';
import { followLines } from '../src/free-text.mjs';
import { toScriptDocument } from '../src/mobile-scripts.mjs';
import { createScript, takeOverScript } from '../src/script-source.mjs';
import { desk, device, plainTable, random, sorted, writers } from './script-fixture.mjs';

// What is changed beneath a free text must not be gone once the scene is put into lines (docs/script-editor.md,
// „Frei schreiben und gliedern“): the server takes it along into the free text.

// --- the text alone ---

const names = ['TOM', 'EMMI', 'MIA'];
/** `TOM: Ja.` or `(Stille.)` as a line; with `id=` in front it has that id, else the one of its place. */
const lines = texts => texts.map((written, i) => {
  const [, id = `l${i}`, name, text] = /^(?:(\w+)=)?(?:(\p{Lu}+): )?(.*)$/su.exec(written);
  return name ? { id, kind: 'dialogue', who: [name], text } : { id, kind: 'direction', who: [], text: text.replace(/^\((.*)\)$/s, '$1') };
});
const follow = (text, before, after, max) => followLines(text, { before: lines(before), after: lines(after), names, max });
const scene = ['TOM: Er wra es.', 'EMMI: Nein.', '(Stille.)', 'TOM: Nein.', 'EMMI: Nein.'], page = scene.join('\n\n');
const changed = (i, text) => scene.map((x, n) => n === i ? text : x);

test('a new wording takes the place of the old one', () => {
  assert.equal(follow(page, scene, changed(0, 'TOM: Er war es.')), page.replace('wra', 'war'));
  assert.equal(follow(page, scene, changed(2, '(Lange Stille.)')), page.replace('Stille', 'Lange Stille'));
  // However the author writes it down.
  assert.equal(follow('TOM\nEr wra es.\n\nEMMI\nNein.', scene.slice(0, 2), ['TOM: Er war es.', 'EMMI: Doch.']), 'TOM\nEr war es.\n\nEMMI\nDoch.');
  assert.equal(follow('Tom, leise: Er  wra\nes. Oder nicht?', ['TOM: Er wra es.'], ['TOM: Er war es.']), 'Tom, leise: Er war es. Oder nicht?');
  assert.equal(follow('Tom sah auf. „Er wra es“, sagte er.', ['TOM: Er wra es'], ['TOM: Er war es']), 'Tom sah auf. „Er war es“, sagte er.');
  assert.equal(follow('T.: Nein. (Pause) Wirklich.', ['(Pause)'], ['(Lange Pause)']), 'T.: Nein. (Lange Pause) Wirklich.');
  // Further lines of a speech keep the sign that says so.
  assert.equal(follow('TOM: Er wra es.', ['TOM: Er wra es.'], ['TOM: Er war es.\nGanz sicher.']), 'TOM: Er war es.\n\u00a0Ganz sicher.');
});

test('of several that say the same it is the one in its place', () => {
  assert.equal(follow(page, scene, changed(4, 'EMMI: Nein, nie.')), `${page.slice(0, -5)}Nein, nie.`);
  assert.equal(follow(page, scene, changed(1, 'EMMI: Nein, nie.')), page.replace('EMMI: Nein.', 'EMMI: Nein, nie.'));
  assert.equal(follow(page, scene, changed(3, 'TOM: Nein, nie.')), page.replace('TOM: Nein.', 'TOM: Nein, nie.'));
  // The author has struck one of them: which one is said by the lines around it.
  const three = ['TOM: Nein.', 'EMMI: Er war es doch.', 'TOM: Nein.', 'EMMI: Oder doch nicht er?', 'TOM: Nein.'], text = [three[0], three[1], three[3], three[4]].join('\n\n');
  assert.equal(follow(text, three, [...three.slice(0, 4), 'TOM: Niemals.']), `${text.slice(0, -5)}Niemals.`);
  // Nobody can tell: then it is written down once more instead of over the wrong one.
  assert.equal(follow('TOM: Nein.', ['TOM: Nein.', 'TOM: Nein.'], ['TOM: Nein.', 'TOM: Niemals.']), 'TOM: Nein.\n\nTOM: Niemals.');
});

test('what is not found becomes a paragraph behind the line before it', () => {
  const text = 'TOM: Er wra es.\n\nEMMI: Ach was, der doch nicht.\n\n(Stille.)';
  assert.equal(follow(text, scene.slice(0, 3), ['TOM: Er wra es.', 'EMMI: Nein, nie.', '(Stille.)']), 'TOM: Er wra es.\n\nEMMI: Nein, nie.\n\nEMMI: Ach was, der doch nicht.\n\n(Stille.)');
  // Said by somebody else now, or part of what they say: that is not touched.
  assert.equal(follow('EMMI: Hör zu. Er wra es.', scene.slice(0, 1), ['TOM: Er war es.']), 'TOM: Er war es.\n\nEMMI: Hör zu. Er wra es.');
  assert.equal(follow('Er sagte Nein.\nMehr nicht.', ['EMMI: Nein'], ['EMMI: Doch']), 'EMMI: Doch\n\nEr sagte Nein.\nMehr nicht.');
  // No line before it is there either.
  assert.equal(follow('Alles neu.\n', scene.slice(0, 2), ['TOM: Er wra es.', 'EMMI: Doch.']), 'Alles neu.\n\nEMMI: Doch.\n');
  // The author has written the same meanwhile.
  assert.equal(follow('TOM: Er war es.', scene.slice(0, 1), ['TOM: Er war es.']), 'TOM: Er war es.');
  assert.equal(follow('TOM: Er war es nicht.', ['TOM: Er war es nicht'], ['TOM: Er war es nicht.']), 'TOM: Er war es nicht.');
});

test('a new line comes behind the one before it', () => {
  const with_ = (i, ...added) => [...scene.slice(0, i).map((x, n) => `l${n}=${x}`), ...added, ...scene.slice(i).map((x, n) => `l${n + i}=${x}`)];
  assert.equal(follow(page, scene, with_(1, 'n=MIA: Halt!\nSofort.')), page.replace('es.\n\n', 'es.\n\nMIA: Halt!\n\u00a0Sofort.\n\n'));
  assert.equal(follow(page, scene, with_(1, 'n=MIA: Halt!', 'm=(Sie geht.)')), page.replace('es.\n\n', 'es.\n\nMIA: Halt!\n\n(Sie geht.)\n\n'));
  assert.equal(follow(page, scene, with_(0, 'n=(Es ist Nacht.)', 'm=MIA: Halt!')), `(Es ist Nacht.)\n\nMIA: Halt!\n\n${page}`);
  assert.equal(follow(`${page}\n\n`, scene, with_(5, 'n=MIA: Halt!', 'm=TOM: Ja.')), `${page}\n\nMIA: Halt!\n\nTOM: Ja.\n\n`);
  assert.equal(follow('TOM: Er wra es.\nEMMI: Nein.', scene.slice(0, 2), ['l0=TOM: Er wra es.', 'n=MIA: Halt!', 'l1=EMMI: Nein.']), 'TOM: Er wra es.\n\nMIA: Halt!\n\nEMMI: Nein.');
  // In brackets "Licht: aus" would be a cue.
  assert.equal(follow('TOM: Ja.', ['TOM: Ja.'], ['TOM: Ja.', '(Licht: aus)']), 'TOM: Ja.\n\nREGIE: Licht: aus');
  assert.equal(followLines('TOM: Ja.', { before: [], after: [{ id: 'x', kind: 'dialogue', who: [], text: 'Hallo?' }], names }), 'OHNE ROLLE: Hallo?\n\nTOM: Ja.');
  // It is there already: a deleted line comes back, or the author was faster.
  assert.equal(follow(page, scene.slice(1).map((x, n) => `l${n + 1}=${x}`), scene), page);
});

test('what is typed in an app of before is there once, not once a second', () => {
  let text = 'TOM: Er wra es.', before = ['TOM: Er wra es.', 'MIA: '];
  for (const typed of ['I', 'Ich', 'Ich ko', 'Ich komme', 'Ich komme gleich.', 'Ich komme gl', 'Ich gehe.']) {
    const after = ['TOM: Er wra es.', `MIA: ${typed}`];
    text = follow(text, before, after); before = after;
  }
  assert.equal(text, 'TOM: Er wra es.\n\nMIA: Ich gehe.');
});

test('lines that go, cues and blanks leave the text as it is', () => {
  assert.equal(follow(page, scene, ['l0=TOM: Er wra es.', 'l4=EMMI: Nein.']), page);
  assert.equal(follow(page, scene, changed(0, 'TOM: ')), page);
  assert.equal(follow(page, scene, changed(0, 'TOM: Er  wra es. ')), page);
  const cue = text => [{ id: 'q', kind: 'lighting', who: [], text }];
  assert.equal(followLines(page, { before: cue('Blau'), after: cue('Rot'), names }), page);
});

test('the text stays within its limit, and what still fits comes along', () => {
  const before = ['TOM: Er wra es.', 'EMMI: Nein.'], text = before.join('\n\n');
  const after = ['l0=TOM: Er war es.', `n=MIA: ${'lang '.repeat(20)}`, 'l1=EMMI: Doch.'];
  assert.equal(follow(text, before, after, text.length + 10), 'TOM: Er war es.\n\nEMMI: Doch.');
  assert.ok(follow(text, before, after).includes('MIA: lang lang'));
});

test('whatever changes in whatever text, no word of it gets lost', () => {
  const said = ['Nein.', 'Ja.', 'Nein, nie.', 'Er war es.', 'Er war es nicht.', 'Komm.', 'Komm, wir gehen.', 'Stille.', 'Ich weiß es doch auch nicht.', 'Ach.\nSo ist das.'];
  const wordsOf = text => text.match(/\p{L}+/gu) ?? [], count = (all, key) => all.filter(x => x === key).length, plain = x => x.replace(/\s+/g, ' ');
  for (let seed = 1; seed <= 1500; seed++) {
    const next = random(seed), one = list => list[next(list.length)], make = id => ({ id, kind: next(4) ? 'dialogue' : 'direction', who: [], text: one(said) }), give = line => ({ ...line, who: line.kind === 'dialogue' ? [one(names)] : [] });
    const before = Array.from({ length: 1 + next(8) }, (_, i) => give(make(`l${i}`)));
    // The author has gone on writing: some lines are gone, some new, others stand in prose.
    const text = [...before].filter(() => next(6)).flatMap(l => [l.kind === 'direction' ? one([`(${l.text})`, l.text]) : one([`${l.who[0]}: ${l.text}`, `${l.who[0]}\n${l.text}`, `Da sagt sie: „${l.text}“`, l.text]), ...next(4) ? [] : [one(['EMMI: Nein.', 'Es regnet. Nein. Er war es nicht, oder?', 'TOM: Ja.'])]]).join(one(['\n\n', '\n']));
    const after = before.flatMap(l => [...next(5) ? [next(3) ? l : { ...l, text: one(said) }] : [], ...next(5) ? [] : [give(make(`n${l.id}`))]]);
    const now = followLines(text, { before, after, names }), was = new Map(before.map(l => [l.id, l.text])), what = JSON.stringify({ seed, text, before, after, now });
    const replaced = after.filter(l => was.has(l.id) && was.get(l.id) !== l.text), added = after.filter(l => was.get(l.id) !== l.text);
    // What was changed is in the text, and only wordings that were changed may have gone.
    for (const { text: words } of added) assert.ok(plain(now).split(plain(words)).length > added.filter(l => l.text === words).length, what);
    const [had, has, may] = [text, now, replaced.map(l => was.get(l.id)).join(' ')].map(wordsOf);
    for (const word of new Set(had)) assert.ok(count(has, word) >= count(had, word) - count(may, word), `${word}: ${what}`);
  }
});

// --- on the server ---

const say = (id, after, text, roles = ['tom'], rest = {}) => ({ op: 'block.insert', id, sceneId: 's1', after, kind: roles.length ? 'dialogue' : 'direction', roles, text, ...rest });
const free = 'TOM: Er wra es.\n\nEMMI: Nein.\n\nTom, ganz leise: Und wer noch?\n\nEMMI: Nein.';
let plays = 0;
/** A published play; its first scene is free again. `robin` writes along, on whatever app. */
function play(t, { published = true, text = free } = {}) {
  const all = writers(t), { theater, store } = all, { id } = createScript(theater, 'sam', { title: 'Der Garten', requestId: `follow-${++plays}` }), sam = desk(theater, 'sam', id), robin = desk(theater, 'robin', id);
  sam.save([
    { op: 'role.insert', id: 'tom', name: 'TOM' }, { op: 'role.insert', id: 'emmi', name: 'EMMI' }, { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Tor' },
    say('l1', null, 'Er wra es.'), say('l2', 'l1', 'Nein.', ['emmi']), say('l3', 'l2', 'Und wer noch?'), say('l4', 'l3', 'Nein.', ['emmi']),
  ]);
  if (published) sam.publish('Erste');
  const at = () => sam.read().source.scenes.find(x => x.id === 's1'), rev = of => sam.read().source.blocks.find(b => b.id === of)?.rev ?? 1;
  const write = (draft, more = [], who = sam) => who.save([...more, { op: 'scene.update', id: 's1', rev: at().rev, set: { draft } }]);
  if (text) write(text);
  return { ...all, id, sam, robin, at, write, rev, update: (of, words, set = {}) => ({ op: 'block.update', id: of, rev: rev(of), set: { text: words, ...set } }), history: () => store.db.prepare('SELECT ops FROM script_batches WHERE production_id=? ORDER BY seq').all(id).map(b => JSON.parse(b.ops)) };
}

test('a slip corrected in the reader is corrected in the free text, too', t => {
  const { sam, robin, at, update, theater, id, history } = play(t), other = device(sam.read().source), { seq } = sam.read().source, { rev } = at();
  const answer = robin.save(update('l1', 'Er war es.'), { live: true }), next = free.replace('wra', 'war');
  assert.deepEqual([answer.rejected, at().draft], [[], next]);
  // A change of its own in the same batch, for every device.
  assert.deepEqual(history().at(-1), [{ op: 'block.update', id: 'l1', rev: 2, set: { text: 'Er war es.' } }, { op: 'scene.update', id: 's1', rev: rev + 1, set: { draft: next } }]);
  for (const { ops } of sam.changes(seq).batches) ops.forEach(other.follow);
  assert.deepEqual(sorted(other.source), sorted(sam.read().source));
  // Everybody reads the correction and nothing of the free text; nothing waits to be published.
  assert.deepEqual(theater.script('kim', id).cues.filter(c => c.category === 'dialogue').map(c => c.text), ['Er war es.', 'Nein.', 'Und wer noch?', 'Nein.']);
  assert.ok(!JSON.stringify(theater.script('kim', id)).includes('ganz leise'));
  const { source, published } = sam.read();
  assert.equal(published.seq, source.seq);
  // Of two that say the same the second, and a new line between them.
  robin.save([update('l4', 'Nein, niemand.'), say('n1', 'l3', 'Es wird dunkel.', [])], { live: true });
  assert.equal(at().draft, `${next.slice(0, -11)}(Es wird dunkel.)\n\nEMMI: Nein, niemand.`);
});

test('what is deleted in the reader stays in the free text, and is not there twice when it comes back', t => {
  const { robin, at, history } = play(t);
  robin.save({ op: 'block.delete', ids: ['l3'] }, { live: true });
  assert.equal(at().draft, free);
  robin.save(say('l3', 'l2', 'Und wer noch?'), { live: true });
  assert.deepEqual([at().draft, history().at(-1).length], [free, 1]);
});

test('an app that knows no free text writes into it all the same', t => {
  const { sam, robin, at, update, write } = play(t, { published: false }), dark = 'EMMI: Nein.\n\nTOM: Ich';
  robin.save([say('n1', 'l2', '')]);
  assert.equal(at().draft, free, 'an empty line says nothing');
  for (const words of ['Ich', 'Ich glaube', 'Ich glaube schon.']) robin.save(update('n1', words));
  assert.equal(at().draft, free.replace('EMMI: Nein.', `${dark} glaube schon.`));
  // A cue is none of its words, but one that becomes a direction is.
  robin.save(say('q1', 'l4', 'Es donnert.', [], { kind: 'audio' }));
  assert.ok(!at().draft.includes('donnert'));
  robin.save({ op: 'block.update', id: 'q1', rev: 1, set: { kind: 'direction' } });
  assert.ok(at().draft.endsWith('\n\nEMMI: Nein.\n\n(Es donnert.)'));
  // The same for lines that come out of another scene.
  sam.save([{ op: 'scene.insert', id: 's2', after: 's1', number: '2', title: 'Im Hof' }, say('m1', null, 'Wartet auf mich!', ['emmi'], { sceneId: 's2' })]);
  robin.save({ op: 'block.move', ids: ['m1'], sceneId: 's1', after: 'q1' });
  assert.ok(at().draft.endsWith('\n\n(Es donnert.)\n\nEMMI: Wartet auf mich!'));
  // Without free text the lines are all there is.
  write('');
  robin.save(update('l1', 'Er war es.'));
  assert.equal(at().draft, '');
});

test('whoever is typing there meets a conflict with both texts', t => {
  const { sam, robin, at, update } = play(t), base = sam.read().source.seq, { rev } = at();
  robin.save(update('l1', 'Er war es.'), { live: true });
  const { rejected } = sam.save({ op: 'scene.update', id: 's1', rev, set: { draft: `${free}\n\nTOM: Ach.` } }, { base });
  assert.deepEqual(rejected.map(({ reason, current }) => [reason, current.draft]), [['conflict', free.replace('wra', 'war')]]);
});

test('an app that changes the free text itself is left alone', t => {
  const { sam, at, update, write, rev } = play(t);
  // Taken over: the lines are put in order, the free text goes.
  const taken = write('', [update('l1', 'Er war es.'), update('l3', 'ganz leise: Und wer noch?'), say('n1', 'l3', 'Na gut.')]);
  assert.deepEqual([taken.rejected, at().draft], [[], '']);
  // And back again in one step.
  const back = write(free, [{ op: 'block.delete', ids: ['n1'] }, update('l1', 'Er wra es.'), update('l3', 'Und wer noch?')]);
  assert.deepEqual([back.rejected, at().draft, rev('l1')], [[], free, 3]);
  // A name or a word replaced everywhere.
  const renamed = free.replaceAll('TOM', 'TIM');
  write(renamed, [{ op: 'role.update', id: 'tom', rev: 1, set: { name: 'TIM' } }, update('l1', 'Er war es wirklich.')]);
  assert.equal(at().draft, renamed);
  // Also if that comes too late: the author is asked then.
  const late = sam.save([update('l1', 'Er war es doch.'), { op: 'scene.update', id: 's1', rev: 1, set: { draft: 'Zu spät' } }]);
  assert.deepEqual([late.rejected.map(x => x.reason), at().draft], [['conflict'], renamed]);
  // A scene that comes back brings its text along as it was.
  sam.save({ op: 'scene.delete', id: 's1' });
  sam.save([{ op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Tor' }, say('l1', null, 'Er war es doch.')]);
  assert.equal(at().draft, renamed);
});

test('the history keeps what was taken along, whatever is typed before and after it', t => {
  const { sam, at, update, write, history } = play(t);
  write(`${free} A`); write(`${free} Ab`);
  sam.save(update('l1', 'Er war es.'));
  const followed = at().draft;
  write(`${followed}e`); write(`${followed}er`);
  assert.deepEqual(history().slice(-5).map(ops => ops.map(op => op.set?.draft ?? op.set?.text)), [[], [`${free} Ab`], ['Er war es.', followed], [], [`${followed}er`]]);
});

test('a free text that is full stays valid', t => {
  const { robin, at, update } = play(t, { text: `TOM: Er wra es.\n\n${'Wort '.repeat(11990)}` }), { length } = at().draft;
  robin.save(update('l1', 'Er war es.'), { live: true });
  assert.ok(at().draft.startsWith('TOM: Er war es.') && at().draft.length === length);
  const { rejected } = robin.save(say('n1', 'l1', 'Viel zu lang. '.repeat(20)), { live: true });
  assert.deepEqual([rejected, at().draft.length], [[], length]);
});

// --- devices that were offline ---

const written = 'TOM: Er wra es.\n\nEMMI: Nein.\n\nTOM: Und wer noch?\n\nEMMI: Nein.';
/** A play whose scene is in lines, and a phone that knows it like that while others go on. */
function apart(t, options) {
  const all = play(t, { published: false, text: '', ...options }), { sam, at } = all, base = sam.read().source.seq, { rev } = at(), lines = sam.read().source.blocks;
  return { ...all, base, lines, frees: (draft, more = [], set = {}) => sam.save([...more, { op: 'scene.update', id: 's1', rev, set: { draft, ...set } }], { base }) };
}

test('a scene made free on a device that did not know the last lines gets them', t => {
  const { sam, robin, at, update, frees, history } = apart(t), other = device(sam.read().source), { seq } = sam.read().source;
  robin.save(update('l3', 'Und wer RECHNER noch?'));
  robin.save(say('n1', 'l2', 'Es wird dunkel.', []));
  robin.save([update('l4', 'Nein, nie.'), { op: 'block.delete', ids: ['l1'] }]);
  const { rejected } = frees(`${written}\n\nTOM: Unterwegs.`);
  assert.deepEqual(rejected, []);
  assert.equal(at().draft, 'TOM: Er wra es.\n\nEMMI: Nein.\n\n(Es wird dunkel.)\n\nTOM: Und wer RECHNER noch?\n\nEMMI: Nein, nie.\n\nTOM: Unterwegs.');
  assert.deepEqual(history().at(-1).map(op => op.op), ['scene.update', 'scene.update'], 'what was sent, and what was added');
  for (const { ops } of sam.changes(seq).batches) ops.forEach(other.follow);
  assert.deepEqual(sorted(other.source), sorted(sam.read().source));
});

test('neither does it miss a text that was written and put into lines meanwhile', t => {
  const { robin, at, update, write, frees } = apart(t);
  write(`${written}\n\nEMMI: Aus dem Haus.`, [], robin);
  write('', [update('l1', 'Er war es.'), say('n1', 'l4', 'Aus dem Haus.', ['emmi'])], robin);
  // The device thinks of an older state of the scene; there is no other free text to choose from.
  assert.deepEqual(frees(`${written}\n\nTOM: Unterwegs.`).rejected, []);
  assert.equal(at().draft, 'TOM: Er war es.\n\nEMMI: Nein.\n\nTOM: Und wer noch?\n\nEMMI: Nein.\n\nEMMI: Aus dem Haus.\n\nTOM: Unterwegs.');
});

test('two free texts are a conflict, and what the device knew is not put in again', t => {
  const { robin, at, update, write, frees, sam } = apart(t);
  sam.save([update('l1', 'Er war es.')]);
  // It has struck that line itself.
  write('EMMI: Nein.');
  assert.equal(at().draft, 'EMMI: Nein.');
  write('');
  write('TOM: Ganz anders.', [], robin);
  assert.deepEqual(frees(written).rejected.map(({ reason, current }) => [reason, current.draft]), [['conflict', 'TOM: Ganz anders.']]);
});

test('lines nobody remembers count as new', t => {
  const { store, id, robin, at, update, frees } = apart(t);
  robin.save(update('l3', 'Und wer RECHNER noch?'));
  store.db.prepare('DELETE FROM script_batches WHERE production_id=? AND seq=1').run(id);
  frees(written);
  assert.equal(at().draft, `${written.slice(0, 28)}\n\nTOM: Und wer RECHNER noch?${written.slice(28)}`);
});

test('of a play of the old service the edition says how a line was', async t => {
  const { theater, service } = writers(t);
  theater.importScript('admin', { id: 'garten', title: 'Der Garten' }, toScriptDocument('garten', plainTable()));
  await takeOverScript(theater, 'admin', 'garten', service);
  const sam = desk(theater, 'sam', 'garten'), { source } = sam.read(), scene = source.scenes[0], names = new Map(source.roles.map(r => [r.id, r.name]));
  const lines = source.blocks.filter(b => b.sceneId === scene.id && ['dialogue', 'direction'].includes(b.kind)), line = lines.find(b => b.kind === 'dialogue');
  const text = lines.map(b => b.kind === 'dialogue' ? `${b.roles.map(r => names.get(r)).join(' & ')}: ${b.text}` : `(${b.text})`).join('\n\n');
  const change = (words, options) => desk(theater, 'robin', 'garten').save({ op: 'block.update', id: line.id, rev: sam.read().source.blocks.find(b => b.id === line.id).rev, set: { text: words } }, options);
  const frees = base => { sam.save({ op: 'scene.update', id: scene.id, rev: sam.read().source.scenes[0].rev, set: { draft: text } }, { base }); return sam.read().source.scenes[0].draft; };
  change('Das hier ist neu.');
  assert.equal(frees(source.seq), text.replace(line.text, 'Das hier ist neu.'));
  // Out of the reader the edition changes as well, and nobody knows any more how it was. The new words are there all the same.
  sam.save({ op: 'scene.update', id: scene.id, rev: sam.read().source.scenes[0].rev, set: { draft: '' } });
  sam.publish('Zweite');
  const { seq } = sam.read().source;
  theater.store.db.prepare("UPDATE script_batches SET ops='[]' WHERE production_id=? AND seq<=?").run('garten', seq);
  theater.store.db.prepare('DELETE FROM script_editions WHERE production_id=? AND edition=1').run('garten');
  change('Aus dem Leser.', { live: true });
  assert.ok(frees(seq).includes('Aus dem Leser.'));
});

test('what no longer fits is refused aloud', t => {
  const { robin, at, frees } = apart(t);
  robin.save(say('n1', 'l1', 'Lang. '.repeat(100)));
  const { rejected } = frees(`${written}\n\n${'Wort '.repeat(11970)}`);
  assert.deepEqual([rejected.map(x => x.reason), at().draft], [['invalid'], '']);
});

test('a scene that is deleted and comes back keeps the newer text', t => {
  const { sam, robin, at, write } = apart(t), scene = { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Tor' };
  write(written);
  const { seq } = sam.read().source, back = draft => [{ op: 'scene.delete', id: 's1' }, { ...scene, draft }];
  write(`${written}\n\nEMMI: Neu.`, [], robin);
  sam.save(back(written), { base: seq });
  assert.equal(at().draft, `${written}\n\nEMMI: Neu.`);
  // Both have written on: neither goes without a word.
  const later = sam.read().source.seq;
  write(`${written}\n\nEMMI: Neuer.`, [], robin);
  sam.save(back(`${written}\n\nEMMI: Neu.\n\nTOM: Offline.`), { base: later });
  assert.equal(at().draft, `${written}\n\nEMMI: Neuer.\n\nEMMI: Neu.\n\nTOM: Offline.`);
  // Whoever knew the last text decides.
  sam.save(back('Alles anders.'));
  assert.equal(at().draft, 'Alles anders.');
});

test('a scene somebody has put into lines meanwhile does not come back empty', t => {
  const { sam, robin, at, write, base } = apart(t), scene = { op: 'scene.insert', id: 's1', after: null, number: '1', title: 'Am Tor' };
  sam.save({ op: 'block.delete', ids: sam.read().source.blocks.map(b => b.id) });
  write(written);
  const { seq } = sam.read().source, again = () => { write('', [say('neu', null, 'Er war es.')], robin); assert.equal(at().draft, ''); };
  // As the app sends it, as an app of 0.23 does, which knows of no free text, and with an empty one.
  for (const draft of [{ draft: written }, {}, { draft: '' }]) {
    again();
    sam.save([{ op: 'scene.delete', id: 's1' }, { ...scene, ...draft }], { base: seq });
    assert.ok(at().draft.includes('Er wra es.'), JSON.stringify(draft));
  }
  // Whoever knew that the text is gone may leave the scene empty.
  write('', [], robin);
  sam.save([{ op: 'scene.delete', id: 's1' }, { ...scene, draft: '' }]);
  assert.deepEqual([at().draft, sam.read().source.blocks.length, base < seq], ['', 0, true]);
});

test('and so does a line', t => {
  const { sam, robin, update, base } = apart(t), text = () => sam.read().source.blocks.find(b => b.id === 'l1').text, back = words => [{ op: 'block.delete', ids: ['l1'] }, say('l1', null, words)];
  robin.save(update('l1', 'Er war es.'));
  sam.save(back('Er wra es.'), { base });
  assert.equal(text(), 'Er war es.');
  const later = sam.read().source.seq;
  robin.save(update('l1', 'Er war es doch.'));
  sam.save(back('Er war es nicht.'), { base: later });
  assert.equal(text(), 'Er war es doch.\nEr war es nicht.');
  sam.save(back('Niemand war es.'));
  assert.equal(text(), 'Niemand war es.');
});

test('whatever others did meanwhile, a scene made free offline has every new word of it', t => {
  const said = ['Nein.', 'Ja.', 'Nein, nie.', 'Er war es nicht.', 'Komm, wir gehen.', 'Wer kommt denn da noch?', 'Ach.\nSo ist das.'], plain = x => x.replace(/\s+/g, ' ');
  for (let seed = 1; seed <= 60; seed++) {
    const next = random(seed), one = list => list[next(list.length)], { robin, sam, at, base, lines, frees, write } = apart(t);
    for (let i = 0; i < 1 + next(8); i++) {
      const now = sam.read().source.blocks, b = one(now);
      if (next(5) === 0) { write(one([written, 'TOM: Ganz anders.']), [], robin); write('', [], robin); } else if (!b || next(3) === 0) robin.save(say(`n${seed}-${i}`, b?.id ?? null, one(said), one([['tom'], ['emmi'], []])));
      else if (next(4) === 0) robin.save({ op: 'block.delete', ids: [b.id] }); else if (next(5) === 0) robin.save({ op: 'block.move', ids: [b.id], sceneId: 's1', after: null });
      else robin.save({ op: 'block.update', id: b.id, rev: b.rev, set: { text: one(said) } });
    }
    const then = new Map(lines.map(l => [l.id, l.text])), now = sam.read().source.blocks;
    assert.deepEqual(frees(`${next(3) ? written : written.replace('TOM: Und wer noch?\n\n', '')}\n\nTOM: Unterwegs.`).rejected, []);
    for (const { id, text } of now) if (then.get(id) !== text) assert.ok(plain(at().draft).includes(plain(text)), JSON.stringify({ seed, base, id, text, draft: at().draft }));
    assert.ok(at().draft.includes('TOM: Unterwegs.'));
  }
});
