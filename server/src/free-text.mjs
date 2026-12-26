import { cueWords } from './scene-words.mjs';
import { nameKey, scriptLimits } from './script-ops.mjs';

// What is changed in the lines beneath a free text, taken along into that text (docs/script-editor.md,
// "Frei schreiben und gliedern"). The lines are only the last state the scene had: once it is put into
// lines again the free text wins, and a slip corrected in the reader would be back without a word.
//
// The author has written on meanwhile, so nothing here is sure. A place is only written over if it is
// clear which one is meant; anything else becomes a paragraph of its own, which the author sees.
// Nothing is ever taken out of the text but the wording that has just been replaced.

/** Begins a further line of the same speech: a space of its own, `ExportWords.goesOn` in the app. */
const goesOn = '\u00a0';
/** Stands before a line nobody speaks yet, `ExportWords.nobody` in the app. */
const nobody = 'OHNE ROLLE';
/** From so many words on, a sentence is known again in the middle of others. */
const enoughWords = 3;

const isLetter = sign => sign !== undefined && /[\p{L}\p{M}\p{N}]/u.test(sign);
const wording = text => text.replace(/\s+/g, ' ').trim();
const speakerOf = ({ kind, who }) => kind === 'dialogue' ? who.map(nameKey).sort().join('&') : '(';
/** The name in what stands before a speech: without signs, and without "(leise)" behind it. */
const named = front => front.replace(/^[\s*_#>•–—-]+/, '').replace(/[\s„“”"»«‚‘*_:.=|>–—([-]+$/, '').replace(/\s*[([][^()[\]]*[)\]]$/, '').trim();
const wordsIn = name => nameKey(name).split(/[^\p{L}\p{N}]+/u).filter(Boolean);

// --- how a line is written, like `freeTextOf` in lib/features/script_editor/domain/free/free_text.dart ---

const trimmedLines = text => text.trim().split('\n').map(line => line.trimEnd()).join('\n');
const goingOn = text => trimmedLines(text).replaceAll('\n', `\n${goesOn}`);
/** The text of a direction in brackets around all of it, or null. */
function unwrapped(text) {
  const close = { '(': ')', '[': ']' }[text[0]];
  if (!close) return null;
  const end = text.endsWith(`${close}.`) ? text.length - 2 : text.length - 1;
  if (text[end] !== close) return null;
  for (let i = 0, depth = 0; i <= end; i++) {
    if (text[i] === text[0]) depth++;
    if (text[i] === close && --depth === 0 && i < end) return null;
    if (i === end && depth) return null;
  }
  return text.slice(1, end).trim();
}
/** "Licht: Blau" in brackets would be read as a cue. */
const looksLikeCue = text => cueWords.has(/^(\p{L}+)\s*(?:\d+(?:[.,]\d+)?)?\s*(?::|\s[–—-]\s)/u.exec(text)?.[1].toLowerCase());
function directionText(text) {
  const inner = unwrapped(text);
  if (inner !== null && !looksLikeCue(inner)) return text;
  return unwrapped(`(${text})`) !== null && !looksLikeCue(text) ? `(${text})` : `REGIE: ${text}`;
}
const paragraph = ({ kind, who, text }) => goingOn(kind === 'dialogue' ? `${who.join(' & ') || nobody}: ${trimmedLines(text)}` : directionText(trimmedLines(text)));

// --- where a line stands ---

/** The free text, and where wordings stand in it whatever the blanks between their words. */
class Page {
  constructor(text, names) {
    this.text = text; this.names = new Set([...names, nobody].map(nameKey)); this.known = new Map();
    // Every run of blanks is one; `at` leads back.
    const plain = []; this.at = new Uint32Array(text.length + 1);
    for (let i = 0; i < text.length; i++) {
      const blank = /\s/.test(text[i]);
      if (blank && plain.at(-1) === ' ') continue;
      this.at[plain.length] = i; plain.push(blank ? ' ' : text[i]);
    }
    this.at[plain.length] = text.length; this.plain = plain.join('');
  }

  /** Every place where the wording of `line` could be that line: `[{ from, to, whole, whose }]`. */
  places(line) {
    const words = wording(line.text), key = `${speakerOf(line)}\n${words}`;
    if (!this.known.has(key)) this.known.set(key, this.search(line, words));
    return this.known.get(key);
  }
  search(line, words) {
    const found = [], { plain, text } = this, long = words.split(' ').length >= enoughWords, parted = /\n\s*\n/.test(line.text.trim());
    for (let i = words ? plain.indexOf(words) : -1; i >= 0; i = plain.indexOf(words, i + words.length)) {
      const end = i + words.length;
      if ((isLetter(plain[i - 1]) && isLetter(plain[i])) || (isLetter(plain[end]) && isLetter(plain[end - 1]))) continue;
      const from = this.at[i], to = this.at[end - 1] + 1, rest = text.slice(to, to + 40);
      const ends = /^(?:[)\]*_“”"«»’]|[^\S\n])*(?:\n|$)/.test(rest), closes = line.kind !== 'dialogue' && /^\s*[)\]]/.test(rest);
      if (!ends && !closes && !long) continue;
      // Two paragraphs are not one line.
      if (!parted && /\n[^\S\n\u00a0]*\n/.test(text.slice(from, to))) continue;
      const { begins, whose, aside } = this.speaker(from, line, long), whole = begins && (ends || (aside && closes));
      // A short one means many things, and what somebody else says among other things is theirs.
      if (whole || (long && whose !== 'other')) found.push({ from, to, whole, whose });
    }
    return found;
  }
  /** Whether a speech or a direction begins at `from`, and whether it is said to be that `line`; `whose` is null if nothing is said. */
  speaker(from, line, long) {
    const { text } = this, start = text.lastIndexOf('\n', from - 1) + 1, front = text.slice(start, from);
    if (line.kind !== 'dialogue' && /[([]\s*$/.test(front.slice(-20))) return { begins: true, whose: 'own', aside: true };
    const label = front.length > 200 ? null : named(front), goes = front.startsWith(goesOn);
    if (label && !goes && !label.includes(':') && (this.isName(label) || /[:=|]\s*[„“”"»«‚‘*_([]*$/.test(front))) return { begins: true, whose: this.whose(label, line) ?? (long ? null : 'other') };
    // Whose speech goes on here: "TOM" or "TOM: Ja." on the lines above it. A direction may well stand below one.
    for (let at = start, here = front, n = 0; n < 50; n++) {
      const said = named(/^[^\n:]{0,80}:|^[^\n]{0,80}$/.exec(here)?.[0] ?? '');
      if (said && this.isName(said)) return { begins: label === '' && n === 1 && !/:\s*\S/.test(here), whose: this.whose(said, line) };
      if (line.kind !== 'dialogue') break;
      if (at <= 0) break;
      const above = text.lastIndexOf('\n', at - 2) + 1;
      here = text.slice(above, at - 1); at = above;
      if (!here.trim() && !here.startsWith(goesOn)) break;
    }
    return { begins: label === '' && !goes, whose: null };
  }
  isName(label) { return this.names.has(nameKey(label)); }
  /** Whether `label` names who speaks the line: 'own', 'other', or null for nobody one knows. "T." is Tom, and so is "Tom, ganz leise". */
  whose(label, { kind, who }) {
    const said = wordsIn(label);
    if (kind !== 'dialogue') return said.length === 1 && ['REGIE', 'ANWEISUNG', 'REGIEANWEISUNG'].includes(said[0]) ? 'own' : 'other';
    const names = who.length ? who : [nobody], known = [label, ...label.split(/[,&+/]|\sund\s/i)].filter(name => this.isName(name)).map(nameKey);
    if (known.length) return names.some(name => known.includes(nameKey(name))) ? 'own' : 'other';
    const own = names.flatMap(wordsIn);
    return said.some(word => own.some(name => name.startsWith(word))) ? 'own' : null;
  }

  /** Where one can go on behind `to`: the end of a speech, however its lines are written. */
  behind(to) {
    const { text } = this;
    for (let end = text.indexOf('\n', to); end >= 0; end = text.indexOf('\n', end + 1)) {
      const next = text.slice(end + 1, end + 160).split('\n')[0];
      if (next.startsWith(goesOn)) continue;
      if (!next.trim() || /^\s*[([]|^[^:]{1,80}:/.test(next) || this.isName(next)) return end;
    }
    return text.trimEnd().length;
  }
}

/** The lines of the scene at one moment, and which of them say the same. */
class Lines {
  constructor(page, lines) {
    this.page = page; this.list = lines; this.index = new Map(lines.map((line, i) => [line.id, i])); this.alike = new Map(); this.sole = []; this.found = [];
    lines.forEach((line, i) => { for (const key of this.keys(line)) this.alike.set(key, [...this.alike.get(key) ?? [], i]); });
  }
  keys(line) { const words = wording(line.text); return [`${speakerOf(line)}\n${words}`, words]; }
  /** Which places can be the line, and which lines those can be; the likeliest first. */
  tries(i) {
    const line = this.list[i], places = this.page.places(line);
    if (!places.length) return [];
    const [own, any] = this.keys(line).map(key => this.alike.get(key)), said = places.filter(x => x.whose === 'own');
    return [[said.filter(x => x.whole), own], [said, own], [places, any]];
  }
  /** Where the line stands if its wording is there once and only one line says it. */
  only(i) {
    return this.sole[i] ??= { place: this.tries(i).find(([places, alike]) => places.length === 1 && alike.length === 1 && places[0].whose !== 'other')?.[0][0] ?? null };
  }
  /** The place of line `i`, or null if it is nowhere or not clear which one it is. */
  place(i) { return (this.found[i] ??= { place: this.search(i) }).place; }
  search(i) {
    const { place } = this.only(i), tries = place ? [] : this.tries(i);
    if (!tries.length) return place;
    // Several say "Nein." The lines around that are there only once tell which is which.
    let above = i - 1, below = i + 1;
    while (above >= 0 && !this.only(above).place) above--;
    while (below < this.list.length && !this.only(below).place) below++;
    const from = above < 0 ? 0 : this.only(above).place.to, to = below < this.list.length ? this.only(below).place.from : this.page.text.length;
    for (const [places, alike] of tries) {
      const here = places.filter(x => x.from >= from && x.to <= to), lines = alike.filter(n => n > above && n < below);
      if (here.length && here.length === lines.length) { const mine = here[lines.indexOf(i)]; if (mine.whose !== 'other') return mine; }
    }
    return null;
  }
}

/** The line breaks that are missing at `at` for an empty line towards the text on that side. */
function apart(text, at, step) {
  let i = step < 0 ? at - 1 : at, breaks = 2;
  for (; i >= 0 && i < text.length && /\s/.test(text[i]); i += step) if (text[i] === '\n') breaks--;
  return i < 0 || i >= text.length ? '' : '\n'.repeat(Math.max(0, breaks));
}

/**
 * The free text `text` with what became of its lines: `before` and `after` are the lines of the scene in
 * order, `{ id, kind, who, text }` with `who` the names of the roles. A new wording takes the place of the
 * old one, a new line comes behind the one before it. Lines that are gone stay in the text, and cues have
 * never been in it. `names` are all roles; what would make the text longer than `max` is left out.
 */
export function followLines(text, { before, after, names, max = Infinity }) {
  const spoken = lines => lines.filter(({ kind, text }) => (kind === 'dialogue' || kind === 'direction') && text.trim());
  const page = new Page(text, names), was = new Lines(page, spoken(before)), now = new Lines(page, spoken(after));
  // Behind which place the next line would go, for the lines that have changed.
  const ends = new Map(), edits = [], kept = [];
  let length = text.length;
  const write = (from, to, words) => {
    const more = words.length - (to - from);
    if (more > 0 && length + more > max) return false;
    length += more; edits.push({ from, to, words });
    return true;
  };
  const meets = (list, place) => list.some(x => x.from < place.to && place.from < x.to);
  // First what can be written over; the rest has to know what is no longer there then.
  const rest = now.list.map((line, i) => ({ line, i, old: was.index.get(line.id) })).filter(({ line, i, old }) => {
    if (old === undefined) return true;
    if (wording(was.list[old].text) === wording(line.text)) return false;
    const place = was.place(old), there = place && now.place(i);
    if (!place || meets(edits, place) || meets(kept, place)) return true;
    // The author has written the same meanwhile.
    if (there?.whole && there.from <= place.from && there.to >= place.to) kept.push(there); else write(place.from, place.to, goingOn(line.text));
    ends.set(line.id, page.behind(place.to));
    return false;
  });
  for (const { line, i } of rest) {
    // Perhaps the author was faster, or a line that was deleted has come back.
    const there = now.place(i);
    if (there?.whole && (there.whose === 'own' || (there.whose === null && line.kind !== 'dialogue')) && !meets(edits, there)) { ends.set(line.id, page.behind(there.to)); continue; }
    // The first line of a scene comes first; otherwise behind the nearest one above it.
    let at = i ? text.trimEnd().length : 0;
    for (let near = i - 1; near >= 0; near--) {
      const { id } = now.list[near], stands = was.index.has(id) ? was.place(was.index.get(id)) : null, end = ends.get(id) ?? (stands ? page.behind(stands.to) : undefined);
      if (end !== undefined) { at = end; break; }
    }
    if (write(at, at, `${apart(text, at, -1)}${paragraph(line)}${apart(text, at, 1)}`)) ends.set(line.id, at);
  }

  let next = '', at = 0;
  for (const { from, to, words } of edits.sort((a, b) => a.from - b.from || a.to - b.to)) { next += text.slice(at, from) + words; at = Math.max(at, to); }
  return next + text.slice(at);
}

// --- a batch of changes ---

const spokenLines = (draft, sceneId) => draft.lists.get(sceneId).map(({ id, kind, roles, text }) => ({ id, kind, who: namesOf(draft, roles), text }));
const namesOf = (draft, roles) => roles.map(id => draft.role(draft.roleId(id))?.name).filter(Boolean);
const isFree = text => (text ?? '').trim() !== '';
/**
 * The scenes of a `ScriptDraft` whose free text has to follow the batch `ops`, and how their lines were
 * before it, for `followFree`:
 *
 * - One that is free already, with its lines as they are now. Not if the batch changes the free text
 *   itself: an app that knows of it has put both in order.
 * - One the batch makes free, perhaps on a device that was offline for long. Its text was made from the
 *   lines at that time: `linesThen(sceneId, lines)` tells how they were. What does not fit into the text
 *   any more makes the op invalid, so that nobody misses it.
 */
export function freeScenes(draft, ops, linesThen) {
  const own = new Map(ops.filter(({ op, values }) => (op === 'scene.update' || op === 'scene.insert') && values.draft !== undefined).map(op => [op.id, op])), names = draft.roles.map(r => r.name);
  return draft.scenes.flatMap(({ id, draft: text }) => {
    const op = own.get(id), begins = op && !isFree(text) && isFree(op.values.draft);
    if (!begins) return !op && isFree(text) ? [{ id, text, before: spokenLines(draft, id), names }] : [];
    const after = spokenLines(draft, id), before = linesThen(id, after).map(({ roles, who, ...line }) => ({ ...line, who: who ?? namesOf(draft, roles) }));
    if (!op.invalid && followLines(op.values.draft, { before, after, names }).length > scriptLimits.draft) op.invalid = 'draft';
    return [{ id, before, after, names }];
  });
}
/** Takes along into the free texts what the lines beneath them have become: `[ops as they took effect]`. */
export function followFree(draft, scenes) {
  return scenes.flatMap(({ id, text, before, after, names }) => {
    const now = draft.scene(id)?.draft;
    if (!isFree(now) || (text !== undefined && now !== text)) return [];
    const next = followLines(now, { before, after: after ?? spokenLines(draft, id), names: [...names, ...draft.roles.map(r => r.name)], max: scriptLimits.draft });
    return next === now ? [] : draft.apply({ op: 'scene.update', id, rev: Number.MAX_SAFE_INTEGER, values: { draft: next } }).applied;
  });
}
/**
 * Somebody has put a free text into lines, and on a device that did not know the scene is deleted and
 * taken back: its lines go, and there is no free text any more. A scene that has nothing left to say
 * after `ops` gets the text the device still knew; `then` is that of the `memory` of a `ScriptDraft`.
 */
export function keepText(draft, ops, then) {
  return ops.filter(({ op }) => op === 'scene.insert').flatMap(({ id }) => {
    const scene = draft.scene(id);
    if (!scene || isFree(scene.draft) || spokenLines(draft, id).some(l => (l.kind === 'dialogue' || l.kind === 'direction') && isFree(l.text))) return [];
    const { changed, text } = then('scene', id);
    return changed && isFree(text) ? draft.apply({ op: 'scene.update', id, rev: Number.MAX_SAFE_INTEGER, values: { draft: text } }).applied : [];
  });
}
