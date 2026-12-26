// The promise behind "Gliedern" (docs/script-editor.md): a model says where the lines of a freely written
// scene begin and who speaks them, the words stay those of the author. Pure and in memory; the runs are
// in scene-structure.mjs.
//
// `fitLines` lays the answer over the text. What it returns is cut out of the text, never taken from the
// answer, and every word of the text is in it exactly once. The only words that may be left over name
// the speaker at the beginning of a speech, together with the sign behind them; they become the role.
// Anything else (a word too many or too few, another order, a label nobody can match) gives null: a run
// that is refused costs a minute, a word lost without notice cannot be made up for.

// A word is a run of letters and digits. Signs that nobody sees may stand in it.
const wordPattern = /[\p{L}\p{N}][\p{L}\p{M}\p{N}\u00ad\u200b-\u200d\u2060\ufeff]*/gu;
/** How words are compared: the same letters and digits, however they are encoded and whatever their case. */
const keyOf = word => word.normalize('NFKC').toLowerCase().replace(/ß/g, 'ss').replace(/[^\p{L}\p{N}]/gu, '');

/** The words of a text and where they stand: `[{ from, to, key }]`. */
export const wordsOf = text => Array.from(text.matchAll(wordPattern), m => ({ from: m.index, to: m.index + m[0].length, key: keyOf(m[0]) || m[0] }));
const keysOf = text => wordsOf(text).map(w => w.key);
const fold = text => keysOf(text).join('');

// --- names that do not leave the house ---

/**
 * Hides the names of real people: `{ sent, words }`, the text as it may be sent, and its words with a
 * stand-in (`mask`) where a name stands. `people` are their names. Hidden are full names, and first
 * names only one of them has, unless a role is called like that: roles are named in the text anyway.
 */
export function disguise(text, people, roles = []) {
  const words = wordsOf(text), roleKeys = roles.map(keysOf), named = new Set(roleKeys.map(keys => keys.join(' '))), inRoles = new Set(roleKeys.flat());
  const patterns = [], firsts = new Map();
  people.forEach((name, who) => {
    const [first = '', ...rest] = name.trim().split(/\s+/), own = keysOf(first).join(' ');
    if (!own) return;
    if (rest.length) for (const full of new Set([name, `${first} ${rest.at(-1)}`])) patterns.push({ who, keys: keysOf(full) });
    firsts.set(own, firsts.has(own) && people[firsts.get(own)] !== name ? null : who);
  });
  for (const [own, who] of firsts) { const keys = own.split(' '); if (who !== null && own.length > 1 && !keys.some(k => inRoles.has(k))) patterns.push({ who, keys }); }
  const usable = patterns.filter(({ keys }) => !named.has(keys.join(' '))).sort((a, b) => b.keys.length - a.keys.length);

  let stem = 'Person';
  while ([...words.map(w => w.key), ...roleKeys.map(keys => keys.join(''))].some(key => new RegExp(`^${stem.toLowerCase()}\\d`).test(key))) stem += 'X';
  const numbers = new Map(), hidden = [];
  for (let i = 0; i < words.length;) {
    let found = null;
    for (const { who, keys } of usable) {
      const last = words[i + keys.length - 1], tail = last?.key.slice(keys.at(-1).length);
      // "Kims" is Kim, too.
      if (!last || !last.key.startsWith(keys.at(-1)) || !['', 's'].includes(tail) || !keys.slice(0, -1).every((k, n) => words[i + n].key === k)) continue;
      if (keys.some((_, n) => n && !/^[^\S\n]?[-\u2010\u2011]?[^\S\n]*$/.test(text.slice(words[i + n - 1].to, words[i + n].from)))) continue;
      // In small letters it is a word like any other, except where a speaker is named.
      if (/^\p{Ll}/u.test(text.slice(words[i].from)) && !/^[^\S\n]*(?::|\n|$)/.test(text.slice(last.to))) continue;
      if (!numbers.has(who)) numbers.set(who, numbers.size + 1);
      found = { from: words[i].from, to: last.to, mask: `${stem}${numbers.get(who)}${tail}`, count: keys.length };
      break;
    }
    if (found) { const { count, ...word } = found; hidden.push({ ...word, key: keyOf(word.mask) }); i += count; } else hidden.push(words[i++]);
  }
  let sent = '', at = 0;
  for (const { from, to, mask } of hidden) if (mask) { sent += text.slice(at, from) + mask; at = to; }
  return { sent: sent + text.slice(at), words: hidden };
}

// --- who speaks ---

// "LICHT: Blau" is no speech of somebody called LICHT; the app makes a cue of it.
export const cueWords = new Set(['licht', 'beleuchtung', 'lichtwechsel', 'lichtstimmung', 'ton', 'sound', 'musik', 'einspieler', 'einspielung', 'toneinspieler', 'audio', 'geräusch', 'geräusche', 'technik', 'bühnentechnik', 'bühne', 'umbau', 'nebel', 'video', 'beamer', 'requisite', 'requisiten', 'mikro', 'mikros', 'mikrofon', 'mikrofone', 'mikrophon', 'anweisung', 'regie', 'regieanweisung']);
// Short words a speech begins with. "So - das war's" is said by Sophie, not a speech of "So".
const smallWords = new Set('aber ach äh ah aha ähm alle alles als also am an auf aus bei bin bis bitte brr da danke dann das dass dem den denn der des die doch du ein eine er es ganz geh gern gut ha hab halt he hey hier hm hmm hör ich ihr im in is ist ja jetzt jo joa kein komm los mal man mann mei mein mit na ne nee nein no nu nun nur ob och oh ok okay oder pf pst psst sag schau schon sehr sie so tja tz um un und uns vor was weg weil wem wen wenn wer wie wir wo zu zum'.split(' '));
const articles = new Set(['der', 'die', 'das']);
const joining = new Set(['und', 'u']);

/** Whether two words differ by one letter, or two that changed places. */
function slip(a, b) {
  if (a === b || Math.abs(a.length - b.length) > 1) return false;
  let i = 0;
  while (a[i] === b[i]) i++;
  return a.slice(i + 1) === b.slice(i + 1) || a.slice(i + 1) === b.slice(i) || a.slice(i) === b.slice(i + 1) || (a[i] === b[i + 1] && a[i + 1] === b[i] && a.slice(i + 2) === b.slice(i + 2));
}
/** What `label` is for the role `name`, both as keys of words: its name (`full`), short for it (`short`), a slip of the pen (`slip`), or null. */
function designates(label, name) {
  const joined = label.join(''), whole = name.join(''), number = keys => keys.filter(k => /^\d+$/.test(k)).join(' ');
  if (joined === whole || (articles.has(label[0]) && label.length > 1 && label.slice(1).join('') === whole)) return 'full';
  if (joined.length > 4 && /^\D+$/.test(joined) && label.length === name.length && joined[0] === whole[0] && slip(joined, whole)) return 'slip';
  // "E1" is Ensemble 1.
  if (label.length === 1 && name.length > 1 && joined === name.map(k => /^\d+$/.test(k) ? k : k[0]).join('')) return 'short';
  if (number(label) !== number(name)) return null;
  // "Fr. Klein" and "Klein" are Frau Klein.
  let at = 0;
  if (label.every(k => { while (at < name.length && !name[at].startsWith(k)) at++; return at++ < name.length; })) return 'short';
  // "Bw" is the Bahnwärter; without a vowel it is no word.
  if (label.length === 1 && /^[^aeiouäöüy\d]{2,4}$/.test(joined) && whole[0] === joined[0]) { let from = 0; if ([...joined].every(c => (from = whole.indexOf(c, from) + 1) > 0)) return 'short'; }
  return null;
}

/** The text as the search for labels sees it. */
class Script {
  constructor(text, words, roles) {
    this.text = text; this.words = words;
    this.known = new Map();
    for (const name of roles) { const keys = keysOf(name); if (keys.length && !this.known.has(keys.join(''))) this.known.set(keys.join(''), { name, keys }); }
    this.longest = Math.max(4, ...[...this.known.values()].map(r => r.keys.length + 1));
    // All letters in a row, and where in them the words begin.
    this.letters = ''; this.begins = [];
    for (const { key } of words) { this.begins.push(this.letters.length); this.letters += key; }
    this.wordAt = new Map([...this.begins, this.letters.length].map((offset, i) => [offset, i]));
    this.places = new Map(); this.shorts = new Map();
    words.forEach(({ key }, i) => this.places.set(key, [...this.places.get(key) ?? [], i]));
  }
  start(i) { return i < this.words.length ? this.words[i].from : this.text.length; }
  end(i) { return i < 0 ? 0 : this.words[i].to; }
  /** What stands between word `i` and the one before it. */
  before(i) { return this.text.slice(this.end(i - 1), this.start(i)); }
  /** The word behind `letters`, if these are the next ones from word `i` on and end with a word. */
  behind(i, letters) { const from = this.begins[i] ?? this.letters.length; return this.letters.startsWith(letters, from) ? this.wordAt.get(from + letters.length) : undefined; }
  beginsLine(i) { return i === 0 || this.before(i).includes('\n'); }
  /** A speaker is named where something new begins, not in the middle of a sentence. */
  isBreak(i) { return this.beginsLine(i) || (/[^\s,]/.test(this.before(i)) && !/^[-'’.&+/]$/.test(this.before(i))); }

  /**
   * The sign behind the words `[p, q)` that makes them a label: `{ how, from }`, where the speech
   * begins in the text, or null. `cut` is a part of the speech that belongs to the label: in
   * "ANNA (leise): Komm" the colon.
   */
  sign(p, q) {
    if (!this.isBreak(p)) return null;
    const { text } = this, at = this.end(q - 1), after = text.slice(at, this.start(q)), first = this.beginsLine(p);
    const colon = /^[*_]*\.?[*_]*[^\S\n]*[:=|>]+[*_]*\s*/, dash = /^[*_]*\.?[*_]*(?:[^\S\n]+[-–—]+|[-–—]+(?=\s))[*_]*[^\S\n]*/, alone = /^[*_]*\.?[*_]*[^\S\n]*\n\s*/;
    const signOf = (rest, own) => { for (const [how, form] of [['colon', colon], ['dash', dash], ...(own ? [['line', alone]] : [])]) { const m = form.exec(rest); if (m) return { how, length: m[0].length }; } return null; };
    const sign = signOf(after, first);
    if (sign) return { how: sign.how, from: at + sign.length };
    // The end of the text: a name nobody has written anything for yet.
    if (q === this.words.length && first && !after.trim()) return { how: 'line', from: text.length };
    const aside = /^[*_]*[^\S\n]*(?=[([])/.exec(after);
    if (aside) {
      const open = at + aside[0].length, close = text.indexOf(text[open] === '(' ? ')' : ']', open) + 1;
      if (!close || close - open > 200 || text.slice(open, close).includes('\n')) return null;
      const rest = signOf(text.slice(close, close + 200), first);
      if (rest) return { how: rest.how, from: open, cut: [close, close + rest.length] };
      return first && /^\s*[^\s\p{Ll}]/u.test(text.slice(close, close + 200)) ? { how: 'aside', from: open } : null;
    }
    if (!first) return null;
    const space = /^(?:\t\s*|[^\S\n]{2,})/.exec(after);
    if (space) return { how: 'column', from: at + space[0].length };
    const label = text.slice(this.start(p), at), capitals = /\p{Lu}.*\p{Lu}/u.test(label) && label === label.toUpperCase();
    const point = /^\.[^\S\n]+/.exec(after);
    if (point) return { how: 'point', from: at + point[0].length, capitals };
    // "ANNA Guten Morgen", but not "ANNA geht ab".
    if (capitals && /^[^\S\n]+[^\s\p{Ll}]/u.test(text.slice(at, this.end(q)))) return { how: 'capitals', from: at + /^\s+/.exec(after)[0].length };
    // "Anna leise: Komm", "Anna, ganz leise: Komm"
    return /^,?[^\S\n]+\p{Ll}[^\n:.!?„“"]{0,40}:/u.test(text.slice(at, at + 60)) ? { how: 'adverb', from: this.start(q) } : null;
  }

  /**
   * Whether the words `[p, q)` name the people `who`, and how the speech behind them begins; or null. A
   * name that is one letter off stays what the author has written, as somebody new: MARIE may be MARIA
   * with a slip of the pen, or her sister.
   */
  label(p, q, who) {
    const { text, words } = this;
    const sign = q <= words.length ? this.sign(p, q) : null;
    if (!sign) return null;
    const groups = [[]];
    for (let i = p; i < q; i++) {
      const between = i > p ? text.slice(words[i - 1].to, words[i].from) : '';
      // "Hans-Peter" is one, "mi - Ja" is not.
      if (!/^(?:[-'’]|\.?[*_]*[^\S\n]*(?:[,&+/][^\S\n]*)?[*_]*)$/.test(between)) return null;
      const next = joining.has(words[i].key) && who.length > 1;
      if (next || /[,&+/]/.test(between)) groups.push([]);
      if (!next) groups.at(-1).push(i);
    }
    const parts = groups.filter(g => g.length);
    if (parts.length !== who.length) return null;
    const named = [];
    for (const [n, group] of parts.entries()) {
      const keys = group.map(i => words[i].key), key = keys.join(''), is = designates(keys, who[n].keys);
      // Another role is called exactly like this.
      if (!is || (this.known.has(key) && key !== who[n].keys.join(''))) return null;
      if (is === 'short' ? sign.how === 'capitals' || !this.isShort(group, sign.how) : sign.how === 'point' && !sign.capitals) return null;
      named.push(is === 'slip' ? { keys, name: null } : who[n]);
    }
    return { p, q, ...sign, groups: parts, who: named };
  }
  /** Whether a word can be short for a name here, and is not just the first word of a speech. */
  isShort(group, how) {
    if (group.length > 1) return true;
    const { key } = this.words[group[0]], uses = this.places.get(key), what = `${how} ${key}`;
    if (!this.shorts.has(what)) this.shorts.set(what, uses.filter(i => this.sign(i, i + 1)?.how === how).length);
    const labels = this.shorts.get(what);
    // Whoever writes "mi:" for Mia writes "so:" for Sophie, even if she has only one line.
    if (smallWords.has(key)) return how === 'colon' && (labels > 1 || (this.beginsLine(group[0]) && this.abbreviates));
    return how === 'colon' || labels === uses.length || labels > 1;
  }
  /** Whether some line begins with a short name nobody could take for a word. */
  get abbreviates() {
    const known = [...this.known.values()];
    return this.brief ??= this.words.some(({ key }, i) => this.beginsLine(i) && !smallWords.has(key) && !cueWords.has(key) && !this.known.has(key) && this.sign(i, i + 1)?.how === 'colon' && known.some(({ keys }) => designates([key], keys) === 'short'));
  }
  /** "LICHT:" in front of a line; it stays in the text. */
  isCue(p) { const key = this.words[p]?.key; return cueWords.has(key) && !this.known.has(key) && ['colon', 'dash'].includes(this.sign(p, p + 1)?.how); }
}

// --- the signs between two lines ---

/** Signs as they are compared; models write other quotes and dashes, and "..." for "…". */
const signsOf = text => text.normalize('NFKC').replace(wordPattern, '').replace(/[\s\p{M}\u200b-\u200d\u2060\ufeff]+/gu, '').replace(/[„“”"»«‚‘’'`´‹›]/g, '"').replace(/[‐‑‒–—―−]/g, '-');
/** Where in `between` one line ends and the next begins, if the model has them end and begin with these signs. */
function splitAt(between, left, right) {
  // Far too long to be anything but an empty page.
  if (between.length > 200) return between.indexOf('\n') + 1;
  const plain = signs => signs.replaceAll('"', ''), like = (signs, said) => signs === said ? 8 : plain(signs) === plain(said) ? 6 : 0;
  let best = 0, most = -1;
  for (let i = 0; i <= between.length; i++) {
    const a = between.slice(0, i), b = between.slice(i);
    const points = like(signsOf(a), left) + like(signsOf(b), right) + (/\n\s*$/.test(a) || /^\s*\n/.test(b) ? 20 : 0) + (/\s$/.test(a) || /^\s/.test(b) ? 3 : 0)
      + (/^[\s„“"»«‚‘'([–—…*¿¡-]*$/.test(b) ? 1 : 0) + (/^[\s.,;:!?…)\]"“”»«'’‘–—*-]*$/.test(a) ? 1 : 0);
    if (points >= most) { best = i; most = points; }
  }
  return best;
}
// Belongs to the label behind it: "- ANNA: …", "**ANNA:** …".
const ornament = /(?:(?<=^|\n)[^\S\n]*[-–—•*>#]+[^\S\n]*|[*_]+)$/;

// --- the answer over the text ---

/** No scene has so many signs or empty lines in a row; looking through them would take long. */
const longestGap = 2000;

/**
 * The lines of a scene, or null if the answer does not fit the text. `words` are those of `text`, with
 * stand-ins as in `disguise`; `answer` is what the model says about the text with these:
 * `[{ kind, role, text }]`. `roles` are the names of the roles the play has.
 */
export function fitLines(text, words, answer, roles) {
  const script = new Script(text, words, roles), steps = [];
  for (let i = 0; i <= words.length; i++) if (script.before(i).length > longestGap) return null;
  for (const { kind, role, text: said } of answer) {
    const who = kind === 'dialogue' ? people(script, role) : [], letters = fold(said), signs = signsOf(said);
    if (letters || signs || who.length) steps.push({ letters, signs, who, left: signsOf(/[^\p{L}\p{N}\p{M}]*$/u.exec(said)[0]), right: signsOf(/^[^\p{L}\p{N}]*/u.exec(said)[0]) });
  }

  // From word to word: where the lines so far can end, and how they come there.
  let ends = new Map([[0, null]]);
  for (const step of steps) {
    const next = new Map();
    for (const [p, before] of ends) for (const way of waysFrom(script, p, step)) if (!next.has(way.to)) next.set(way.to, { ...way, step, before });
    if (!next.size) return null;
    ends = next;
  }
  const path = [];
  // A speech without a word that is not in the text either is nothing.
  for (let way = ends.get(words.length); way; way = way.before) if (way.label || way.step.letters || way.step.signs) path.unshift(way);
  if (!path.length || !plausible(script, path)) return null;
  const lines = cut(script, path);
  if (!lines || !complete(script, lines)) return null;
  const nameOf = spelling(script, path);
  return lines.map(({ pieces, who }) => {
    const own = pieces.map(([from, to]) => text.slice(from, to).trim()).filter(Boolean).join(' '), role = nameOf(who);
    return role ? { kind: 'dialogue', role, text: own } : { kind: 'direction', role: null, text: own };
  }).filter(line => line.text || line.role);
}

/** The people `role` of the answer stands for: `[{ keys, name }]`, with the name of a role the play has. */
function people(script, role) {
  const known = name => script.known.get(fold(name)), one = name => known(name) ?? { keys: keysOf(name), name: null };
  const name = typeof role === 'string' ? role : '', parts = name.split(/\s*[,&+/]\s*|\s+(?:und|u\.)\s+/i).filter(fold);
  if (!parts.length) return [];
  const who = known(name) || parts.length < 2 ? [one(name)] : parts.map(one);
  return who.length === 1 && !who[0].name && cueWords.has(who[0].keys.join('')) ? [] : who;
}

/** How a line of the answer can begin at word `p`: `[{ from, to, label }]`, the likeliest first. */
function waysFrom(script, p, { letters, who }) {
  const ways = [], last = Math.min(p + who.length * script.longest, script.words.length), whole = script.behind(p, letters);
  for (let q = p + 1; q <= last; q++) {
    const to = script.behind(q, letters), label = to === undefined ? null : script.label(p, q, who);
    if (label) ways.push({ from: q, to, label });
  }
  // The model has left the name in the text.
  if (whole !== undefined) for (let q = p + 1; q <= Math.min(last, whole); q++) { const label = script.label(p, q, who); if (label) ways.push({ from: q, to: whole, label }); }
  if (whole !== undefined) ways.push({ from: p, to: whole, label: null });
  // It has taken "LICHT:" for a label. That belongs to the text.
  if (!who.length && script.isCue(p)) { const to = script.behind(p + 1, letters); if (to !== undefined) ways.push({ from: p, to, label: null }); }
  return ways;
}

/** Whether the labels agree with each other, and none stands in the middle of a line. */
function plausible(script, path) {
  const { words, known, longest } = script, meaning = new Map(), signs = new Map([['colon', Infinity]]);
  for (const { label } of path) {
    if (!label) continue;
    signs.set(label.how, Infinity);
    for (const [n, group] of label.groups.entries()) {
      const key = group.map(i => words[i].key).join(''), is = label.who[n].keys.join('');
      if ((meaning.get(key) ?? is) !== is) return false;
      meaning.set(key, is);
    }
  }
  // "Tom: Ja." is not Tom saying nothing and then somebody saying yes.
  if (path.some(({ label, from, to, step }, i) => label && from === to && !step.signs && path[i + 1]?.step.who.length && !path[i + 1].label)) return false;
  // Every place that looks like a label, by its first word.
  const places = new Map();
  words.forEach((_, p) => {
    for (let q = p + 1, key = words[p].key; q <= Math.min(p + longest, words.length); key += words[q]?.key, q++) {
      const how = known.has(key) || meaning.has(key) ? script.sign(p, q)?.how : null;
      if (how) { signs.set(how, (signs.get(how) ?? 0) + 1); places.set(p, [...places.get(p) ?? [], how]); }
    }
  });
  // A line can only begin like a speech if the model has looked at it and says it is a direction. Signs
  // other than a colon count where labels are written with them.
  return path.every(({ from, to, label, step }) => {
    for (let p = label || !step.who.length ? from + 1 : from; p < to; p++) if (places.get(p)?.some(how => signs.get(how) > 2)) return false;
    return true;
  });
}

/** Cuts the text along `path`: `[{ pieces: [[from, to]], who, label }]`, in order; null if a sign is nowhere to be found. */
function cut(script, path) {
  const { text } = script, lines = [];
  // The line that is still open: it ends somewhere behind `least`.
  let open = null;
  const close = to => { if (open) { const { from, least, gap, who, label } = open; lines.push({ pieces: gap ? [[from, gap[0]], [gap[1], Math.max(least, to)]] : [[from, Math.max(least, to)]], who, label }); } open = null; };
  for (const { from, to, label, step } of path) {
    const at = open?.least ?? 0, between = text.slice(at, script.start(label ? label.p : from)), end = to > from ? script.end(to - 1) : 0;
    if (label) {
      const begin = at + between.length - (ornament.exec(between)?.[0].length ?? 0);
      if (open) close(begin); else if (text.slice(at, begin).trim()) lines.push({ pieces: [[at, begin]], who: [], label: null });
      open = { from: label.from, least: Math.max(end, label.from, label.cut?.[1] ?? 0), gap: label.cut, who: label.who, label, step };
    } else if (to > from) {
      const here = at + (open ? splitAt(between, open.step.left, step.right) : 0);
      close(here);
      open = { from: here, least: end, who: step.who, label: null, step };
    } else if (step.signs) {
      // Nothing but signs: "…" on a line of its own.
      let i = 0, j = 0;
      while (i < between.length && (/\s/.test(between[i]) || (i && !/\s/.test(between[i - 1])) || !signsOf(between.slice(i)).startsWith(step.signs))) i++;
      for (j = i; j < between.length && signsOf(between.slice(i, j)) !== step.signs;) j++;
      if (signsOf(between.slice(i, j)) !== step.signs) return null;
      close(at + i);
      open = { from: at + i, least: at + j, who: step.who, label: null, step };
    }
  }
  close(text.length);
  return lines;
}

/**
 * The proof, whatever came before: the pieces stand in the text one behind the other, and between them
 * there is nothing but labels and space. Of a label only signs may go without a word; the comma in
 * "Anna, leise: Komm" is one. It knows nothing of the answer.
 */
function complete({ text, words }, lines) {
  let at = 0, seen = 0;
  for (const { pieces, label } of lines) {
    for (const [n, [from, to]] of pieces.entries()) {
      if (from < at || to < from) return false;
      const gap = text.slice(at, from);
      if (n) { if (!/^[\s.:=|>*_–—-]*$/.test(gap)) return false; }
      else if (!label) { if (gap.trim()) return false; }
      else {
        const { p, q } = label;
        if (p !== seen || q <= p || q > words.length || words[p].from < at || words[q - 1].to > from) return false;
        const front = text.slice(at, words[p].from), name = text.slice(words[p].from, words[q - 1].to), back = text.slice(words[q - 1].to, from);
        if (name.length > 120 || /[\s\u00a0]-|-[\s\u00a0]/.test(name) || !/^[\p{L}\p{M}\p{N}\u00ad\u200b-\u200d\u2060\ufeff \t\u00a0.,'’&+/*_-]*$/u.test(name) || !/^[\s*_#>•–—-]*$/.test(front) || !/^(?:,[^\S\n]+|[\s.:=|>*_–—-]*)$/.test(back)) return false;
        seen = q;
      }
      for (; seen < words.length && words[seen].from < to; seen++) if (words[seen].from < from || words[seen].to > to) return false;
      at = to;
    }
  }
  return seen === words.length && !text.slice(at).trim();
}

/**
 * Says how a role is written: like in the play, else like in the text, with a capital, as it is a name. What
 * the model calls somebody the text does not name would be an invention; then there is no role.
 */
function spelling({ text, words, places }, path) {
  const found = new Map(), full = new Map(), short = new Map(), slice = (p, q) => text.slice(words[p].from, words[q - 1].to).replace(/\s+/g, ' ');
  for (const { label } of path) label?.groups.forEach((group, n) => {
    const key = label.who[n].keys.join(''), to = group.map(i => words[i].key).join('') === key ? full : short;
    to.set(key, [...to.get(key) ?? [], slice(group[0], group.at(-1) + 1)]);
  });
  const written = ({ keys, name }) => {
    const key = keys.join('');
    if (name) return name;
    if (!found.has(key)) {
      const inText = (places.get(keys[0]) ?? []).filter(i => keys.every((k, n) => words[i + n]?.key === k)).map(i => slice(i, i + keys.length)).filter(x => x.length <= 120);
      const all = [...full.get(key) ?? [], ...inText, ...short.get(key) ?? []];
      found.set(key, all.find(x => /\p{Lu}/u.test(x)) ?? all[0]?.replace(/(?<![\p{L}\p{M}\p{N}])\p{Ll}/gu, x => x.toUpperCase()) ?? null);
    }
    return found.get(key);
  };
  return who => { const names = who.map(written); return names.length && names.every(Boolean) ? [...new Set(names)].join(' & ') : null; };
}
