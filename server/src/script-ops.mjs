import { AppError } from './theater.mjs';

// The working copy of a script and the changes ("Ops") the editor sends (docs/script-editor.md).
// Pure and in memory: script-source.mjs loads a `ScriptDraft`, applies a batch and stores it.
//
// Every entry (block, scene, role, note, card) has a `rev` that grows with each change, and `fields`,
// the rev at which a field last changed (missing: never since it was added). They decide whether an
// update written against an older rev meets a change of somebody else. `legacy` keeps what the old
// table said and the model has no field for (script-document.mjs). Neither leaves the server.
//
// Cards are the story behind the script (docs/story-writer.md). Few of their many fields are filled,
// so an empty one is neither stored nor sent; only the `set` of an update names it, to empty it.

export const blockKinds = Object.freeze(['dialogue', 'direction', 'technical', 'lighting', 'audio', 'props', 'microphone']);
/** What the crew works by; the others are the text. */
export const cueKinds = Object.freeze(blockKinds.filter(kind => kind !== 'dialogue' && kind !== 'direction'));
const sceneStates = ['', 'idea', 'draft', 'done'];
const noteTargets = ['block', 'scene', 'role'];
const cardKinds = ['concept', 'page', 'figure', 'scene', 'strand', 'beat', 'act', 'relation', 'event'];
/** What the reader can do to a published script. */
const liveOps = ['block.insert', 'block.update', 'block.delete'];
/** Sizes far beyond a real play (the largest has about 1,000 lines); they only stop runaways. */
export const scriptLimits = Object.freeze({ ops: 10000, blocks: 10000, scenes: 500, roles: 500, notes: 5000, cards: 5000, rolesPerLine: 50, merged: 2000, draft: 60000 });
// `line` fields hold one line. A value that is too long or not allowed rejects its op as `invalid`,
// a wrong type the whole batch: that is a broken client, not something a person wrote.
const [asText, asLine, asChoice, asFlag, asIds] = [{ max: 5000 }, { max: 300, line: true }, { max: 200 }, { flag: true }, { ids: 200 }];
const fieldRules = Object.freeze({
  block: { kind: { oneOf: blockKinds }, roles: { ids: scriptLimits.rolesPerLine }, text: { max: 20000 }, microphone: { max: 100, line: true } },
  // `draft` is the scene as its author writes it down, before it is put into lines. As long as there is
  // any, the lines of the scene are only the last state that was.
  scene: { number: { max: 20, line: true }, title: { max: 300, line: true }, summary: { max: 5000 }, setting: { max: 500 }, status: { oneOf: sceneStates }, parked: { flag: true }, draft: { max: scriptLimits.draft } },
  role: { name: { max: 120, line: true, needed: true }, actor: { max: 200, line: true }, microphone: { max: 100, line: true }, description: { max: 5000 } },
  note: { text: { max: 5000 }, done: { flag: true } },
  // The same as `cardFields` in lib/features/script_editor/domain/story/story_card.dart. Which kind of
  // card has which, and what a choice offers, is up to the app: nothing here depends on it.
  card: {
    title: asLine, text: { max: 20000 }, order: asChoice, color: asChoice, state: asChoice, done: asFlag, links: asIds,
    logline: asText, premise: asText, theme: asText, tone: asText, world: asText, genre: asLine, audience: asLine, minutes: asLine, structure: asChoice,
    folder: asLine, pinned: asFlag,
    role: asChoice, people: asIds, guest: asLine, weight: asChoice, age: asLine, job: asLine, look: asText, traits: asText, want: asText, need: asText, fear: asText, secret: asText, past: asText, voice: asText, arc: asText,
    goal: asText, conflict: asText, turn: asText, outcome: asText, level: asChoice,
    question: asText, stakes: asText, strand: asChoice, scene: asChoice, step: asChoice, back: asText, when: asLine,
  },
});
const defaults = Object.freeze({
  block: { kind: 'direction', roles: [], text: '', microphone: '' },
  scene: { number: '', title: '', summary: '', setting: '', status: '', parked: false, draft: '' },
  role: { name: '', actor: '', microphone: '', description: '' },
  note: { text: '', done: false },
  card: Object.fromEntries(Object.entries(fieldRules.card).map(([field, rule]) => [field, rule.flag ? false : rule.ids ? [] : ''])),
});
/** What the ensemble reads; other fields of an entry are only for those who write. */
const publishedFields = { block: ['kind', 'roles', 'text', 'microphone'], scene: ['number', 'title', 'parked'], role: ['name', 'actor'], note: [], card: [] };

const malformed = message => { throw new AppError(400, message); };
const same = (a, b) => Array.isArray(a) && Array.isArray(b) ? a.length === b.length && a.every((x, i) => x === b[i]) : a === b;
const own = (object, key) => Object.prototype.hasOwnProperty.call(object, key);
/** Whether a card can do without the field. */
const unfilled = (field, value) => own(defaults.card, field) && same(defaults.card[field], value);
const filled = card => Object.fromEntries(Object.entries(card).filter(([field, value]) => !unfilled(field, value)));
/** Fields of a card somebody types into, rather than choosing, sorting or linking. */
export const isTyped = field => fieldRules.card[field].max !== undefined && fieldRules.card[field] !== asChoice;
/** Role names are compared like this everywhere, also by the reader. */
export const nameKey = value => String(value ?? '').trim().replace(/\s+/g, ' ').toUpperCase();

// Line breaks in one form and no control characters, which no editor shows.
const clean = (value, line) => {
  const text = value.replace(/\r\n?/g, '\n').replace(/[\u0000-\u0008\u000b-\u001f\u007f]/g, '');
  return line ? text.replace(/\s*\n\s*/g, ' ').trim() : text;
};
/** Two texts that became of the same one, when nobody can be asked: the newer one, and behind it what only `own` says. */
function bothTexts(newer, own, gap) {
  const plain = part => part.replace(/\s+/g, ' ').trim(), there = new Set(newer.split(gap).map(plain)), more = own.split(gap).filter(part => plain(part) && !there.has(plain(part)));
  return more.length ? [newer.trimEnd(), ...more].join(gap) : newer;
}
const checkId = (value, what = 'id') => {
  if (typeof value !== 'string' || !value.trim() || value.length > 200 || /[\u0000-\u001f\u007f]/.test(value) || value.startsWith('__')) malformed(`Ungültige Kennung (${what}).`);
  return value;
};
const checkRef = (value, what) => value === null || value === undefined ? null : checkId(value, what);
const checkIds = value => {
  if (!Array.isArray(value) || !value.length || value.length > scriptLimits.blocks) malformed('Ungültige Auswahl von Zeilen.');
  return [...new Set(value.map(x => checkId(x, 'ids')))];
};
/** What the reader showed of a line before it was changed there, by field. */
function checkWas(value) {
  if (value === undefined || value === null) return null;
  if (typeof value !== 'object' || Array.isArray(value) || Object.values(value).some(x => typeof x !== 'string')) malformed('Ungültige Angabe, was vorher dastand (was).');
  return value;
}
const checkRev = value => Number.isSafeInteger(value) && value >= 0 ? value : malformed('Ungültige Angabe des Stands (rev).');

/** Reads the fields of an entry from `input`; `invalid` names a value the op cannot be applied with. */
function readFields(type, input, { all }) {
  const values = {};
  let invalid = null;
  for (const [field, rule] of Object.entries(fieldRules[type])) {
    if (!own(input, field) || input[field] === undefined || (all && input[field] === null)) { if (all) values[field] = structuredClone(defaults[type][field]); continue; }
    const value = input[field];
    if (rule.flag) { if (typeof value !== 'boolean') malformed(`Ungültiger Wert für „${field}“.`); values[field] = value; continue; }
    if (rule.ids) { if (!Array.isArray(value)) malformed(`Ungültiger Wert für „${field}“.`); values[field] = [...new Set(value.map(x => checkId(x, field)))]; if (value.length > rule.ids) invalid = field; continue; }
    if (typeof value !== 'string') malformed(`Ungültiger Wert für „${field}“.`);
    values[field] = rule.oneOf ? value : clean(value, rule.line);
    if (rule.oneOf ? !rule.oneOf.includes(value) : values[field].length > rule.max || (rule.needed && !values[field])) invalid = field;
  }
  if (all && fieldRules[type].name && !values.name) invalid = 'name';
  return { values, invalid };
}

/** Checks the form of a batch before anything is applied; throws for a malformed one. */
export function readOps(input, { live = false } = {}) {
  if (!Array.isArray(input) || !input.length) malformed('Das Paket enthält keine Änderungen.');
  if (input.length > scriptLimits.ops) throw new AppError(413, 'Das Paket enthält zu viele Änderungen.');
  return input.map(op => {
    if (!op || typeof op !== 'object' || Array.isArray(op) || typeof op.op !== 'string') malformed('Ungültige Änderung.');
    const [type, what] = op.op.split('.');
    if (live && !liveOps.includes(op.op)) malformed('Im Leser lassen sich nur Zeilen ändern, einfügen und löschen.');
    if (what === 'insert' && own(fieldRules, type)) {
      const { values, invalid } = readFields(type, op, { all: true }), id = checkId(op.id);
      const read = { op: op.op, id, values, invalid };
      if (type === 'block') {
        // Ids the published document makes up itself: automatic microphone cues and scene headings.
        if (!/^[A-Za-z0-9][\w.:-]*$/.test(id) || /^(?:cue-a-|scene-)/.test(id)) malformed('Ungültige Kennung (id).');
        return { ...read, sceneId: checkId(op.sceneId, 'sceneId'), after: checkRef(op.after, 'after'), ...(live ? { before: checkRef(op.before, 'before') } : {}) };
      }
      // Apps take scene 0 for lines that belong to no scene.
      if (type === 'scene') {
        if (id === '0') malformed('Ungültige Kennung (id).');
        // Apps up to 0.23 do not know of it: what they bring back must not lose it without a word.
        if (!own(op, 'draft')) delete values.draft;
        return { ...read, after: checkRef(op.after, 'after') };
      }
      if (type === 'note') {
        if (!noteTargets.includes(op.on)) malformed('Ungültige Stelle für eine Notiz.');
        return { ...read, on: op.on, target: checkId(op.target, 'target') };
      }
      if (type === 'card') {
        if (typeof op.kind !== 'string') malformed('Ungültiger Wert für „kind“.');
        // One of a newer app costs that card only, like the kind of a line.
        return { ...read, kind: op.kind, invalid: cardKinds.includes(op.kind) ? invalid : 'kind' };
      }
      return read;
    }
    if (what === 'update' && own(fieldRules, type)) {
      if (!op.set || typeof op.set !== 'object' || Array.isArray(op.set) || !Object.keys(op.set).length) malformed('Die Änderung nennt keine Felder.');
      const { values, invalid } = readFields(type, op.set, { all: false });
      // A field this server does not know must not be lost without a word.
      const unknown = Object.keys(op.set).find(field => !own(fieldRules[type], field));
      return { op: op.op, id: checkId(op.id), rev: checkRev(op.rev), values, invalid: invalid ?? unknown ?? null, ...(live ? { was: checkWas(op.was) } : {}) };
    }
    switch (op.op) {
      case 'block.move': return { op: op.op, ids: checkIds(op.ids), sceneId: checkId(op.sceneId, 'sceneId'), after: checkRef(op.after, 'after') };
      case 'block.delete': return { op: op.op, ids: checkIds(op.ids) };
      case 'scene.move': return { op: op.op, id: checkId(op.id), after: checkRef(op.after, 'after') };
      case 'scene.delete': case 'role.delete': case 'note.delete': case 'card.delete': return { op: op.op, id: checkId(op.id) };
      case 'scene.renumber': return { op: op.op };
      case 'role.merge': return { op: op.op, from: checkId(op.from, 'from'), into: checkId(op.into, 'into') };
      default: return malformed(`Unbekannte Änderung „${clean(op.op, true).slice(0, 40)}“.`);
    }
  });
}

/** An empty working copy as it is stored. */
export const emptySource = () => ({ roles: [], scenes: [], notes: [], cards: [], blocks: [] });

/** An entry as clients see it. `person` resolves the author of a note. */
export function publicEntry(type, entry, person = id => id) {
  if (!entry) return null;
  const { fields, legacy, ...rest } = entry;
  if (type === 'card') return rest;
  const full = { ...defaults[type], ...rest };
  return type === 'note' ? { ...full, by: person(entry.by) } : full;
}

export class ScriptDraft {
  /**
   * `source`: `{ roles, scenes, notes, cards, blocks, merged, byNumber, jointMics }`, the blocks in
   * playing order.
   * `memory` answers for entries that are no longer there: `deleted(type, id)` the last state of a
   * deleted entry, `before(type, id, sceneId)` `{ id }` of the entry it stood behind (`id` null:
   * it was the first), or null if nobody knows. `goneAt(type, id)` says with which change it went.
   * `then(type, id)` answers for the moment the batch was written against: `{ changed, text }`, whether
   * somebody has written in that line or in the free text of that scene since, and what stood there
   * before; undefined if nobody knows.
   */
  constructor(source, { memory = null, author = null, at = null } = {}) {
    this.roles = source.roles; this.scenes = source.scenes; this.notes = source.notes ?? []; this.cards = source.cards ?? [];
    this.merged = new Map(source.merged ?? []);
    // Scenes of an imported table in the order of their numbers, see script-document.mjs.
    this.byNumber = source.byNumber === true;
    // The microphone cues of an import, see there too.
    this.jointMics = source.jointMics === true;
    this.blocks = new Map(); this.lists = new Map(this.scenes.map(s => [s.id, []]));
    for (const block of source.blocks) { this.blocks.set(block.id, block); this.lists.get(block.sceneId).push(block); }
    this.memory = memory; this.author = author; this.at = at;
    // Entries that left during this batch: `type id sceneId` -> { type, id, sceneId, prev, entry }.
    this.gone = new Map(); this.deleted = new Map();
    this.touched = new Set();
    this.changed = false; this.published = false;
  }
  get source() {
    return { roles: this.roles, scenes: this.scenes, notes: this.notes, cards: this.cards, merged: [...this.merged], ...(this.byNumber ? { byNumber: true } : {}), ...(this.jointMics ? { jointMics: true } : {}), blocks: this.scenes.flatMap(s => this.lists.get(s.id)) };
  }
  role(id) { return this.roles.find(r => r.id === id); }
  scene(id) { return this.scenes.find(s => s.id === id); }
  note(id) { return this.notes.find(n => n.id === id); }
  card(id) { return this.cards.find(c => c.id === id); }
  entry(type, id) { return type === 'block' ? this.blocks.get(id) : this[type](id); }
  /** The role `id` stands for now: itself, or the one it was merged into; undefined for none. */
  roleId(id) {
    for (const seen = new Set(); !seen.has(id);) {
      if (this.role(id)) return id;
      seen.add(id); id = this.merged.get(id);
    }
    return undefined;
  }
  roleIds(ids) { return [...new Set(ids.map(id => this.roleId(id)).filter(id => id !== undefined))]; }
  hasLines(roleId) { for (const block of this.blocks.values()) if (block.roles.includes(roleId)) return true; return false; }

  /** Applies one op of `readOps`: `{ applied: [ops as they took effect] }` or `{ reason, current }`. */
  apply(op) {
    if (op.invalid) return { reason: 'invalid', current: this.entry(op.op.split('.')[0], op.id) ?? null };
    switch (op.op) {
      case 'block.insert': return this.insertBlock(op);
      case 'block.update': return this.updateBlock(op);
      case 'block.move': return this.moveBlocks(op);
      case 'block.delete': return this.deleteBlocks(op);
      case 'scene.insert': return this.insertScene(op);
      case 'scene.update': return this.updateScene(op);
      case 'scene.move': return this.moveScene(op);
      case 'scene.delete': return this.deleteScene(op);
      case 'scene.renumber': return this.renumber();
      case 'role.insert': return this.insertRole(op);
      case 'role.update': return this.updateRole(op);
      case 'role.merge': return this.mergeRoles(op);
      case 'role.delete': return this.deleteRole(op);
      case 'note.insert': return this.insertNote(op);
      case 'note.update': return this.update('note', this.note(op.id), op);
      case 'note.delete': return this.deleteNote(op);
      case 'card.insert': return this.insertCard(op);
      case 'card.update': return this.update('card', this.card(op.id), { ...op, values: this.followRoles(op.id, op.values) });
      case 'card.delete': return this.deleteCard(op);
    }
  }

  // --- all entries ---
  mark(published) { this.changed = true; if (published) this.published = true; }
  /** Remembers an entry that leaves its place; `entry` only when it is deleted. */
  leave(type, id, sceneId, prev, entry = null) {
    this.gone.set(`${type} ${id} ${sceneId}`, { type, id, sceneId, prev, entry });
    if (entry) this.deleted.set(`${type} ${id}`, entry);
  }
  deletedEntry(type, id) { return this.deleted.get(`${type} ${id}`) ?? this.memory?.deleted(type, id) ?? null; }
  /** The change that deleted the entry, the present one being the last; null if nobody knows. */
  goneAt(type, id) { return this.deleted.has(`${type} ${id}`) ? Infinity : this.memory?.goneAt(type, id) ?? null; }
  /**
   * A new entry, or one that was deleted and comes back (undo): then its rev goes on, so nothing
   * written against the time before slips through, and what only the server keeps is restored.
   */
  revive(type, id, values) {
    const old = this.deletedEntry(type, id);
    if (!old) return { id, ...values, rev: 1 };
    const rev = old.rev + 1, differ = Object.keys(values).filter(f => !same(old[f] ?? defaults[type][f], values[f]));
    const fields = { ...old.fields, ...Object.fromEntries(differ.map(f => [f, rev])) };
    const kept = old.legacy && (!differ.some(f => publishedFields[type].includes(f)) ? old.legacy : type === 'scene' && old.legacy.cue ? { cue: old.legacy.cue } : null);
    return { id, ...values, rev, ...(Object.keys(fields).length ? { fields } : {}), ...(kept ? { legacy: kept } : {}) };
  }
  /**
   * The text of an entry that comes back with `own`. If somebody had written there before it went, and
   * the device did not know, that is the newer one; what was new in `own` as well stands behind it.
   */
  newerText(type, id, field, own) {
    const newer = this.deletedEntry(type, id)?.[field] ?? '';
    if (!newer.trim() || newer === own) return own;
    const { text, changed } = this.memory?.then?.(type, id) ?? {};
    if (!changed) return own;
    return text === own ? newer : bothTexts(newer, own, type === 'scene' ? '\n\n' : '\n');
  }
  /** Whether `set` meets a field somebody else changed since `rev`; changes of this batch never do. */
  conflicts(type, entry, set, rev) {
    return Object.keys(set).some(f => !same(entry[f] ?? defaults[type][f], set[f]) && (entry.fields?.[f] ?? 0) > rev && !this.touched.has(`${type} ${entry.id} ${f}`));
  }
  write(type, entry, set) {
    const changed = Object.keys(set).filter(f => !same(entry[f] ?? defaults[type][f], set[f]));
    if (changed.length) {
      entry.rev++;
      entry.fields = { ...entry.fields, ...Object.fromEntries(changed.map(f => [f, entry.rev])) };
      for (const f of changed) { if (type === 'card' && unfilled(f, set[f])) delete entry[f]; else entry[f] = set[f]; this.touched.add(`${type} ${entry.id} ${f}`); }
    }
    return changed;
  }
  update(type, entry, { id, op, values, rev }) {
    if (!entry) return { reason: 'missing', current: null };
    if (this.conflicts(type, entry, values, rev)) return { reason: 'conflict', current: entry };
    if (this.write(type, entry, values).length) this.mark(false);
    return { applied: [{ op, id, rev: entry.rev, set: values }] };
  }
  /** An insert of an id that is there: the same again is fine, anything else is not. */
  present(type, entry, values) {
    return Object.keys(values).every(f => same(entry[f] ?? defaults[type][f], values[f])) ? { applied: [] } : { reason: 'exists', current: entry };
  }

  // --- blocks ---
  isPublished(sceneId) { const scene = this.scene(sceneId); return !!scene && scene.parked !== true; }
  /** `after`, or the nearest place before it that is still there; `moving` ids do not count. */
  blockAnchor(sceneId, after, moving = new Set()) {
    const list = this.lists.get(sceneId), seen = new Set();
    for (let id = after; id !== null;) {
      const block = this.blocks.get(id), here = block?.sceneId === sceneId;
      if (here && !moving.has(id)) return id;
      if (seen.has(id)) break;
      seen.add(id);
      if (here) { id = list[list.indexOf(block) - 1]?.id ?? null; continue; }
      const before = this.gone.has(`block ${id} ${sceneId}`) ? { id: this.gone.get(`block ${id} ${sceneId}`).prev } : this.memory?.before('block', id, sceneId);
      if (!before) break;
      id = before.id;
      if (id === null) return null;
    }
    // Nobody knows the anchor: the end of the scene, where writing usually goes on.
    return after === null ? null : list.findLast(b => !moving.has(b.id))?.id ?? null;
  }
  place(sceneId, after, blocks) {
    const list = this.lists.get(sceneId);
    list.splice(after === null ? 0 : list.indexOf(this.blocks.get(after)) + 1, 0, ...blocks);
  }
  insertBlock({ id, sceneId, after, values }) {
    if (!this.lists.has(sceneId)) return { reason: 'missing', current: null };
    // A role nobody has any more must not cost the text: the line then waits for a new one.
    const wanted = { ...values, roles: values.kind === 'dialogue' ? this.roleIds(values.roles) : [] };
    const there = this.blocks.get(id);
    if (there) return there.sceneId === sceneId ? this.present('block', there, wanted) : { reason: 'exists', current: there };
    if (this.scenes.some(s => s.legacy?.cue === id)) return { reason: 'exists', current: null };
    if (this.blocks.size >= scriptLimits.blocks) throw new AppError(413, 'Das Drehbuch hat zu viele Zeilen.');
    wanted.text = this.newerText('block', id, 'text', wanted.text);
    if (wanted.text.length > fieldRules.block.text.max) return { reason: 'invalid', current: null };
    const { id: _, ...entry } = this.revive('block', id, wanted), block = { id, sceneId, ...entry }, anchor = this.blockAnchor(sceneId, after);
    this.blocks.set(id, block); this.place(sceneId, anchor, [block]);
    this.mark(this.isPublished(sceneId));
    return { applied: [{ op: 'block.insert', ...publicEntry('block', block), after: anchor }] };
  }
  /** Puts a deleted line back as it was and where it was; null if nobody knows it any more. */
  reviveBlock(id) {
    const old = this.deletedEntry('block', id);
    if (!old) return null;
    const { sceneId, kind, roles, text, microphone } = old;
    // Behind itself: the anchor of a line that is gone is what stood before it.
    return this.insertBlock({ id, sceneId, after: id, values: { kind, roles, text, microphone } });
  }
  updateBlock({ op, id, rev, values }) {
    const block = this.blocks.get(id);
    if (!block) return { reason: 'missing', current: null };
    const set = { ...values }, kind = set.kind ?? block.kind;
    // Only spoken lines have roles.
    if (kind !== 'dialogue') { if (set.roles || block.roles.length) set.roles = []; }
    else if (set.roles?.length) {
      set.roles = this.roleIds(set.roles);
      if (!set.roles.length) { delete set.roles; if (!Object.keys(set).length) return { reason: 'missing', current: block }; }
    }
    if (this.conflicts('block', block, set, rev)) return { reason: 'conflict', current: block };
    const changed = this.write('block', block, set);
    if (changed.length) {
      this.mark(this.isPublished(block.sceneId));
      this.forgetLegacy(block, changed.includes('kind') || changed.includes('roles'));
    }
    return { applied: [{ op, id, rev: block.rev, set }] };
  }
  /** An edited line is what the editor shows, no longer the odd row of the old table. */
  forgetLegacy(block, speaker = false) {
    if (!block.legacy) return;
    const { category, scene, ...rest } = block.legacy;
    if (speaker) { delete rest.speaker; delete rest.roles; }
    if (Object.keys(rest).length) block.legacy = rest; else delete block.legacy;
  }
  moveBlocks({ op, ids, sceneId, after }) {
    if (!this.lists.has(sceneId)) return { reason: 'missing', current: null };
    const present = ids.filter(id => this.blocks.has(id));
    if (!present.length) return { reason: 'missing', current: null };
    const moving = new Set(present), anchor = this.blockAnchor(sceneId, after, moving);
    let published = this.isPublished(sceneId);
    const blocks = present.map(id => this.blocks.get(id)), before = this.lists.get(sceneId).slice();
    for (const block of blocks) if (block.sceneId !== sceneId) {
      published ||= this.isPublished(block.sceneId);
      this.leave('block', block.id, block.sceneId, this.previous(block));
    }
    for (const id of new Set(blocks.map(b => b.sceneId))) this.lists.set(id, this.lists.get(id).filter(b => !moving.has(b.id)));
    for (const block of blocks) if (block.sceneId !== sceneId) { block.sceneId = sceneId; this.forgetLegacy(block); }
    this.place(sceneId, anchor, blocks);
    if (!same(before, this.lists.get(sceneId))) this.mark(published);
    return { applied: [{ op, ids: present, sceneId, after: anchor }] };
  }
  previous(block) { const list = this.lists.get(block.sceneId); return list[list.indexOf(block) - 1]?.id ?? null; }
  removeBlock(block) {
    const list = this.lists.get(block.sceneId), i = list.indexOf(block);
    this.leave('block', block.id, block.sceneId, list[i - 1]?.id ?? null, block);
    list.splice(i, 1); this.blocks.delete(block.id);
  }
  deleteBlocks({ op, ids }) {
    const present = ids.filter(id => this.blocks.has(id));
    if (!present.length) return { reason: 'missing', current: null };
    for (const id of present) {
      const block = this.blocks.get(id);
      this.mark(this.isPublished(block.sceneId));
      this.removeBlock(block);
    }
    return { applied: [{ op, ids: present }] };
  }

  // --- scenes: the parked ones ("Ablage") stand at the end and have no number ---
  sceneAnchor(after, parked, movingId = null) {
    const seen = new Set();
    let anchor = null;
    for (let id = after; id !== null;) {
      if (id !== movingId && this.scene(id)) { anchor = id; break; }
      if (seen.has(id)) { anchor = this.scenes.findLast(s => s.id !== movingId)?.id ?? null; break; }
      seen.add(id);
      const i = this.scenes.findIndex(s => s.id === id);
      const before = i >= 0 ? { id: this.scenes[i - 1]?.id ?? null } : this.gone.has(`scene ${id} `) ? { id: this.gone.get(`scene ${id} `).prev } : this.memory?.before('scene', id, '');
      if (!before) { anchor = this.scenes.findLast(s => s.id !== movingId)?.id ?? null; break; }
      id = before.id;
    }
    return parked !== (this.scene(anchor)?.parked === true) ? this.lastPlayed(movingId) : anchor;
  }
  lastPlayed(exceptId = null) { return this.scenes.findLast(s => s.parked !== true && s.id !== exceptId)?.id ?? null; }
  putScene(scene, after) { this.scenes.splice(after === null ? 0 : this.scenes.findIndex(s => s.id === after) + 1, 0, scene); }
  insertScene({ id, after, values }) {
    const wanted = { ...values, ...(values.parked ? { number: '' } : {}) }, there = this.scene(id);
    if (there) return this.present('scene', there, wanted);
    if (this.scenes.length >= scriptLimits.scenes) throw new AppError(413, 'Das Drehbuch hat zu viele Szenen.');
    wanted.draft = wanted.draft === undefined ? this.deletedEntry('scene', id)?.draft ?? '' : this.newerText('scene', id, 'draft', wanted.draft);
    if (wanted.draft.length > scriptLimits.draft) return { reason: 'invalid', current: null };
    const scene = this.revive('scene', id, wanted);
    const wish = this.sceneAnchor(after, wanted.parked);
    // Put behind a played scene, a parked one goes to the very end.
    const anchor = wanted.parked && this.scene(wish)?.parked !== true ? this.scenes.at(-1)?.id ?? null : wish;
    this.putScene(scene, anchor); this.lists.set(id, []);
    if (!wanted.parked) this.byNumber = false;
    this.mark(!wanted.parked);
    return { applied: [{ op: 'scene.insert', ...publicEntry('scene', scene), after: anchor }] };
  }
  updateScene({ op, id, rev, values }) {
    const scene = this.scene(id);
    if (!scene) return { reason: 'missing', current: null };
    const set = { ...values }, parked = set.parked ?? scene.parked === true;
    if (parked && (set.number || scene.number)) set.number = '';
    // Made free on a device that has not heard of the last lines. There is no other free text it could
    // stand against, and what it does not know of the lines is taken along (free-text.mjs).
    const { draft, ...others } = set, begins = () => { const then = draft?.trim() && !scene.draft?.trim() && this.memory?.then?.('scene', id); return then && then.changed && !then.text?.trim(); };
    if (this.conflicts('scene', scene, set, rev) && (!begins() || this.conflicts('scene', scene, others, rev))) return { reason: 'conflict', current: scene };
    const was = scene.parked === true, changed = this.write('scene', scene, set);
    const applied = [{ op, id, rev: scene.rev, set }];
    if (changed.length) this.mark((!was || !parked) && changed.some(f => publishedFields.scene.includes(f)));
    if (changed.includes('number') || changed.includes('title')) this.forgetSceneLegacy(scene, changed.includes('number'));
    if (was !== parked) {
      this.byNumber = false;
      this.scenes.splice(this.scenes.indexOf(scene), 1);
      const anchor = parked ? this.scenes.at(-1)?.id ?? null : this.lastPlayed(id);
      this.putScene(scene, anchor);
      // Said as an op of its own, so every device puts the scene to the same place.
      applied.push({ op: 'scene.move', id, after: anchor });
    }
    return { applied };
  }
  /** A renamed scene of the old table gets the heading it may have lacked and stands for itself. */
  forgetSceneLegacy(scene, number) {
    if (number) {
      const id = scene.legacy?.part ?? scene.id;
      for (const s of this.scenes) if (s.legacy?.part === id) { const { part, ...rest } = s.legacy; s.legacy = rest; }
      this.byNumber = false;
    }
    if (!scene.legacy) return;
    if (scene.legacy.scene !== undefined) for (const block of this.lists.get(scene.id)) this.forgetLegacy(block);
    const { none, blank, scene: _, ...rest } = scene.legacy;
    if (Object.keys(rest).length) scene.legacy = rest; else delete scene.legacy;
  }
  moveScene({ op, id, after }) {
    const scene = this.scene(id);
    if (!scene) return { reason: 'missing', current: null };
    const parked = scene.parked === true, anchor = this.sceneAnchor(after, parked, id), from = this.scenes.indexOf(scene);
    this.scenes.splice(from, 1); this.putScene(scene, anchor);
    if (this.scenes.indexOf(scene) !== from) { if (!parked) this.byNumber = false; this.mark(!parked); }
    return { applied: [{ op, id, after: anchor }] };
  }
  deleteScene({ op, id }) {
    const scene = this.scene(id);
    if (!scene) return { reason: 'missing', current: null };
    for (const block of [...this.lists.get(id)].reverse()) this.removeBlock(block);
    const i = this.scenes.indexOf(scene);
    this.leave('scene', id, '', this.scenes[i - 1]?.id ?? null, scene);
    this.scenes.splice(i, 1); this.lists.delete(id);
    this.mark(scene.parked !== true);
    return { applied: [{ op, id }] };
  }
  /** Gives 1…n. Every device counts the same, so the op says no more than that. */
  renumber() {
    let n = 0;
    for (const scene of this.scenes) if (scene.parked !== true && this.write('scene', scene, { number: String(++n) }).length) { this.forgetSceneLegacy(scene, true); this.mark(true); }
    return { applied: [{ op: 'scene.renumber' }] };
  }

  // --- roles: names are unique in a play, also against the ids of other roles, because the reader
  // finds a role by either ---
  takenBy(name, id) { const key = nameKey(name), others = this.roles.filter(r => r.id !== id); return others.find(r => nameKey(r.name) === key) ?? others.find(r => nameKey(r.id) === key); }
  insertRole({ op, id, values }) {
    const there = this.role(id);
    if (there) return this.present('role', there, values);
    const taken = this.takenBy(values.name, id) ?? this.roles.find(r => nameKey(r.name) === nameKey(id));
    if (taken) {
      // Two people added the same role at once: what follows for the new one goes to the first.
      if (nameKey(taken.name) === nameKey(values.name)) this.alias(id, taken.id);
      return { reason: 'duplicate', current: taken };
    }
    if (this.roles.length >= scriptLimits.roles) throw new AppError(413, 'Das Drehbuch hat zu viele Rollen.');
    const role = this.revive('role', id, values);
    this.merged.delete(id); this.roles.push(role); this.mark(true);
    return { applied: [{ op, ...publicEntry('role', role) }] };
  }
  alias(from, into) {
    this.merged.delete(from); this.merged.set(from, into); this.changed = true;
    if (this.merged.size > scriptLimits.merged) this.merged.delete(this.merged.keys().next().value);
  }
  updateRole({ op, id, rev, values }) {
    const role = this.role(id);
    if (!role) return { reason: 'missing', current: null };
    if (values.name !== undefined && values.name !== role.name && this.takenBy(values.name, id)) return { reason: 'duplicate', current: role };
    if (this.conflicts('role', role, values, rev)) return { reason: 'conflict', current: role };
    const changed = this.write('role', role, values);
    if (changed.length) this.mark(changed.some(f => publishedFields.role.includes(f)));
    if (changed.includes('name')) this.renamed(id);
    return { applied: [{ op, id, rev: role.rev, set: values }] };
  }
  /** Lines of the table said "ROMEO UND JULIA"; from now on the names decide. */
  renamed(id) { for (const block of this.blocks.values()) if (block.legacy?.speaker && block.roles.includes(id)) { const { speaker, ...rest } = block.legacy; if (Object.keys(rest).length) block.legacy = rest; else delete block.legacy; } }
  mergeRoles({ op, from, into }) {
    const source = this.role(from), target = this.role(this.roleId(into));
    if (!source && target && this.roleId(from) === target.id) return { applied: [] };
    if (!source || !target) return { reason: 'missing', current: null };
    if (source === target) return { reason: 'invalid', current: source };
    this.renamed(from);
    for (const block of this.blocks.values()) {
      const swap = ids => [...new Set(ids.map(x => x === from ? target.id : x))];
      if (block.roles.includes(from)) this.write('block', block, { roles: swap(block.roles) });
      if (block.legacy?.roles?.includes(from)) block.legacy = { ...block.legacy, roles: swap(block.legacy.roles) };
    }
    this.leave('role', from, '', null, source);
    this.roles.splice(this.roles.indexOf(source), 1);
    for (const [id, to] of this.merged) if (to === from) this.merged.set(id, target.id);
    this.alias(from, target.id); this.mark(true);
    const applied = [{ op, from, into: target.id }], set = {};
    for (const f of ['actor', 'microphone']) if (!target[f] && source[f]) set[f] = source[f];
    if (source.description && source.description !== target.description) {
      const both = [target.description, source.description].filter(Boolean).join('\n\n');
      if (both.length <= fieldRules.role.description.max) set.description = both;
    }
    if (Object.keys(set).length) { this.write('role', target, set); applied.push({ op: 'role.update', id: target.id, rev: target.rev, set }); }
    return { applied: [...applied, ...this.relinkCards(source, target.id)] };
  }
  deleteRole({ op, id }) {
    const role = this.role(id);
    if (!role) return { reason: 'missing', current: null };
    if (this.hasLines(id)) return { reason: 'used', current: role };
    this.leave('role', id, '', null, role);
    this.roles.splice(this.roles.indexOf(role), 1); this.mark(true);
    return { applied: [{ op, id }] };
  }

  // --- notes ---
  insertNote({ op, id, on, target, values }) {
    const there = this.note(id);
    if (there) return this.present('note', there, values);
    const place = on === 'role' ? this.roleId(target) : this.entry(on, target)?.id;
    if (place === undefined) return { reason: 'missing', current: null };
    if (this.notes.length >= scriptLimits.notes) throw new AppError(413, 'Das Drehbuch hat zu viele Notizen.');
    const old = this.deletedEntry('note', id), { id: _, ...entry } = this.revive('note', id, values);
    const note = { id, on, target: place, by: old ? old.by : this.author, at: old?.at ?? this.at, ...entry };
    this.notes.push(note); this.mark(false);
    return { applied: [{ op, ...publicEntry('note', note) }] };
  }
  deleteNote({ op, id }) {
    const note = this.note(id);
    if (!note) return { reason: 'missing', current: null };
    this.leave('note', id, '', null, note);
    this.notes.splice(this.notes.indexOf(note), 1); this.mark(false);
    return { applied: [{ op, id }] };
  }

  // --- cards: what they link to is not checked, a link to something deleted waits for it ---
  insertCard({ op, id, kind, values }) {
    const there = this.card(id), wanted = this.followRoles(id, values);
    if (there) return there.kind === kind ? this.present('card', there, wanted) : { reason: 'exists', current: there };
    if (this.cards.length >= scriptLimits.cards) throw new AppError(413, 'Das Drehbuch hat zu viele Karten.');
    const { id: _, ...entry } = this.revive('card', id, wanted), card = filled({ id, kind, ...entry });
    this.cards.push(card); this.mark(false);
    return { applied: [{ op, ...publicEntry('card', card) }] };
  }
  deleteCard({ op, id }) {
    const card = this.card(id);
    if (!card) return { reason: 'missing', current: null };
    this.leave('card', id, '', null, card);
    this.cards.splice(this.cards.indexOf(card), 1); this.mark(false);
    return { applied: [{ op, id }] };
  }
  /** Whether a role has a sheet, other than the card `exceptId`. */
  hasSheet(roleId, exceptId = null) { return this.cards.some(c => c.kind === 'figure' && c.role === roleId && c.id !== exceptId); }
  /**
   * What the story says about the merged role `from` now belongs to `into`. If that has a sheet
   * already, the other one stays as a character without a role. The app does the same
   * (`_relinkCards` in script_model.dart).
   */
  relinkCards(from, into) {
    const applied = [];
    let sheet = this.hasSheet(into);
    for (const card of this.cards) {
      const set = {};
      if (card.kind === 'figure' && card.role === from.id) {
        set.role = sheet ? '' : into;
        if (sheet && !card.title) set.title = from.name;
        sheet = true;
      }
      if (card.links?.includes(`role:${from.id}`)) set.links = [...new Set(card.links.map(x => x === `role:${from.id}` ? `role:${into}` : x))];
      if (Object.keys(set).length) { this.write('card', card, set); applied.push({ op: 'card.update', id: card.id, rev: card.rev, set }); }
    }
    return applied;
  }
  /** `values` of the card `id`, written for a role that was merged meanwhile: as if it had been there. */
  followRoles(id, values) {
    const merged = role => (this.role(role) ? undefined : this.roleId(role)), set = { ...values }, into = set.role && merged(set.role);
    if (into) set.role = this.hasSheet(into, id) ? '' : into;
    if (set.links) set.links = [...new Set(set.links.map(x => { const now = x.startsWith('role:') && merged(x.slice(5)); return now ? `role:${now}` : x; }))];
    return set;
  }
  /** Takes somebody out of the cards that wish for them: the updates that say so. */
  forgetPerson(personId) {
    return this.cards.filter(c => c.people?.some(id => Number(id) === personId))
      .flatMap(c => this.update('card', c, { op: 'card.update', id: c.id, rev: c.rev, values: { people: c.people.filter(id => Number(id) !== personId) } }).applied);
  }
}
