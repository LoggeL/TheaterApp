import { createHash } from 'node:crypto';
import { stableScriptHash } from './script-engine/canonical.mjs';
import { generateSceneMicCues } from './script-engine/mic-cues.mjs';
import { compareSceneIds, toScriptDocument } from './mobile-scripts.mjs';
import { isGroupSpeaker, speakerLabel, speakerSeparator } from './shared-speakers.mjs';
import { blockKinds, nameKey } from './script-ops.mjs';

// Two ways between the working copy of a script (script-ops.mjs) and the document the ensemble
// reads: `publishedDocument` builds the document, `sourceFromRows` makes a working copy from the
// table of the old Skript service.
//
// The document keeps the form older apps know: `ordinal` counts up, every line is a cue with a
// `category`, each scene begins with a cue of category `scene`, and the automatic microphone cues
// come from the engine shared with the old service. An unchanged play that was taken over gives
// exactly the document of its import. What the table says beyond the model stays in `legacy`:
//   block  category  shown category if it is none of the kinds (`unknown`, `role`, `scene`)
//          speaker   the speaker as written, "ROMEO UND JULIA", for the microphone cues
//          roles     roles of a line that is no spoken text for the ensemble
//          scene     the scene as written if it is not the one the line stands in ('' or '0')
//   scene  cue       id of its heading; `none`: it has none; `blank`: without text;
//          after     the line the heading stands behind; `role`, `roles`, `microphone` of the heading
//          part      the scene it goes on with after another one in between
//          scene     as for blocks, for lines before the first scene

const engineCategory = { dialogue: 'Schauspieler', direction: 'Anweisung' };
const digest = value => createHash('sha256').update(JSON.stringify(value)).digest('hex');
const upper = value => String(value ?? '').trim().toUpperCase();

/** Lines of spoken text without a role; they cannot be published. */
export const linesWithoutRole = source => {
  const parked = new Set(source.scenes.filter(s => s.parked === true).map(s => s.id));
  return source.blocks.filter(b => b.kind === 'dialogue' && !b.roles.length && !parked.has(b.sceneId)).map(b => b.id);
};

/** The roles of a script, as shown with a production. */
export const publishedRoles = source => source.roles.map(r => ({ id: r.id, name: upper(r.name), actor: r.actor ?? '', ...(r.legacy?.aliases ? { directionAliases: r.legacy.aliases } : {}) }));

// The scene for what scene 0 of the old table held besides the roles, which everybody knew.
const tableAside = '~aside';
/**
 * The roles the ensemble gets to see: without those that only speak in parked scenes, because they
 * might give something away. Whoever is cast already knows, and `listed` are known anyway.
 */
function ensembleRoles(source, casting, listed) {
  const parked = new Set(source.scenes.filter(s => s.parked === true && s.id !== tableAside).map(s => s.id)), played = new Set(), aside = new Set();
  for (const b of source.blocks) for (const id of [...b.roles, ...b.legacy?.roles ?? []]) (parked.has(b.sceneId) ? aside : played).add(id);
  return publishedRoles(source).filter(r => !aside.has(r.id) || played.has(r.id) || casting[r.id] != null || listed.includes(r.id));
}

/** Scenes that count: the parked ones do not, and parts of one scene are one. */
export const playedScenes = source => new Set(source.scenes.filter(s => s.parked !== true && s.legacy?.scene === undefined).map(s => s.legacy?.part ?? s.id)).size;

/**
 * Ids of the automatic microphone cues that survive an edit nearby, so bookmarks and comments stay
 * attached. `known` are the cues of earlier editions, newest first; a cue is the same when scene and
 * kind agree and it is for the same people, or failing that for the most people of one of them.
 * Keys are role ids, joined for lines spoken together in the cues of an import.
 */
function assignAutoIds(cues, known, taken) {
  const left = new Set(known);
  const claim = (cue, entry) => { cue.id = entry.id; left.delete(entry); taken.add(entry.id); };
  const fits = (cue, entry) => entry.scene === cue.scene && entry.type === cue.type && !taken.has(entry.id);
  for (const cue of cues) { const entry = [...left].find(x => fits(cue, x) && x.keys.length === cue.keys.length && x.keys.every(k => cue.keys.includes(k))); if (entry) claim(cue, entry); }
  const people = keys => [...new Set(keys.flatMap(k => k.split('+')))];
  for (const cue of cues.filter(c => !c.id)) {
    let best = null, most = 0;
    const own = people(cue.keys);
    for (const entry of left) if (fits(cue, entry)) { const n = people(entry.keys).filter(k => own.includes(k)).length; if (n > most) { best = entry; most = n; } }
    if (best) claim(cue, best);
  }
  for (const cue of cues.filter(c => !c.id)) {
    for (let n = 0; !cue.id; n++) { const id = `cue-a-${stableScriptHash(JSON.stringify([cue.scene, cue.type, cue.keys]))}-${n}`; if (!taken.has(id)) { cue.id = id; taken.add(id); } }
  }
}
const autoCuesKept = 1000;

/** What each scene to play is called by; one that somebody left without a number by its place. */
export function sceneNumbers(source) {
  const taken = new Set(source.scenes.map(s => s.number)), played = source.scenes.filter(s => s.parked !== true);
  return new Map(played.map((s, i) => [s.id, s.number || (s.legacy || taken.has(String(i + 1)) ? '' : String(i + 1))]));
}

/** The lines in playing order as rows for the microphone engine, each with its cue. */
function rowsOf(source, numbers) {
  const roles = new Map(source.roles.map(r => [r.id, r])), rows = [];
  const name = id => upper(roles.get(id)?.name ?? id), names = ids => speakerLabel(ids.map(name));
  const blocks = new Map(source.scenes.map(s => [s.id, []]));
  for (const b of source.blocks) blocks.get(b.sceneId).push(b);
  for (const scene of source.scenes) {
    if (scene.parked === true) continue;
    const number = numbers.get(scene.id), own = scene.legacy ?? {}, id = own.part ?? scene.id, lines = blocks.get(scene.id);
    const add = (sceneId, category, ids, text, microphone, cue, speaker) => {
      const label = names(ids);
      rows.push({
        Szene: sceneId, Kategorie: engineCategory[category] ?? '', Charakter: speaker ?? label, Mikrofon: microphone, 'Text/Anweisung': text,
        ...(category === 'dialogue' && ids.length > 1 && !source.jointMics ? { speakers: ids.map(name) } : {}),
        ref: { scene, number, keys: ids, cue: { id: cue, sceneId, category, role: label, ...(ids.length ? { roles: ids } : {}), text, microphone, isAutoMic: false, micCueType: null } },
      });
    };
    const heading = () => add(id, 'scene', own.roles ?? [], scene.title.trim() || (own.blank ? '' : number ? `Szene ${number}` : 'Szene'), own.microphone ?? '', own.cue ?? `scene-${scene.id}`);
    const headed = !own.none || !lines.length, after = headed && lines.some(b => b.id === own.after) ? own.after : null;
    if (headed && after === null) heading();
    for (const b of lines) {
      const old = b.legacy ?? {};
      add(old.scene ?? own.scene ?? id, old.category ?? b.kind, (old.category ?? b.kind) === 'dialogue' ? b.roles : old.roles ?? [], b.text.trim(), b.microphone.trim(), b.id, old.speaker);
      if (b.id === after) heading();
    }
  }
  return rows;
}

const speakerKey = cue => (cue.roles ?? [cue.role]).join('+');
// "Szene 4" after renumbering is no new text.
const plainHeading = cue => cue.category === 'scene' && /^Szene(?: \S+)?$/.test(cue.text);

/**
 * The document of `source` as edition `edition`. `previous` is the document it replaces and tells
 * which lines changed (`changedIn`); `auto` are the microphone cues of the edition before, returned
 * again as `{ document, auto }` with the current ones first. `origin` (of a play taken over):
 * `{ revision, content }`; the same content keeps the revision of the import. `autoIds` are given
 * ids for the microphone cues, in order. `casting` is that of the production; `listed` are roles that
 * stay in the list, because a small change does not decide about them. `numbers` are those of the scenes.
 */
export function publishedDocument(productionId, source, { edition = 1, previous = null, auto = [], autoIds = null, origin = null, casting = {}, listed = [], numbers = sceneNumbers(source), at = new Date().toISOString() } = {}) {
  const rows = generateSceneMicCues(rowsOf(source, numbers)), keys = new Map();
  for (const { Charakter, speakers, ref } of rows) if (ref) (speakers ?? [Charakter]).forEach((name, i) => { if (!keys.has(name)) keys.set(name, speakers ? ref.keys[i] : ref.keys.join('+')); });
  const taken = new Set(rows.filter(r => r.ref).map(r => r.ref.cue.id)), generated = [];
  const cues = rows.map(row => {
    if (row.ref) return row.ref.cue;
    const cue = { id: null, sceneId: row.Szene, category: 'microphone', role: '', text: row['Text/Anweisung'], microphone: '', isAutoMic: true, micCueType: row.micCueType };
    generated.push({ cue, id: autoIds?.[generated.length] ?? null, scene: row.Szene, type: row.micCueType, keys: row.cueActors.map(name => keys.get(name) || name) });
    return cue;
  });
  if (!autoIds) assignAutoIds(generated, auto, taken);
  for (const g of generated) g.cue.id = g.id;
  const scenes = new Map();
  for (const { Szene: id, ref } of rows) {
    if (!ref || !id || id === '0') continue;
    const scene = scenes.get(id) ?? { id, title: ref.number ? `Szene ${ref.number}` : 'Szene', number: ref.number };
    if (ref.cue.category === 'scene' && ref.cue.text) scene.title = ref.cue.text;
    scenes.set(id, scene);
  }
  const ordered = [...scenes.values()];
  if (source.byNumber) ordered.sort((a, b) => compareSceneIds(a.id, b.id));
  const before = new Map((previous?.cues ?? []).map(c => [c.id, c]));
  const previousScenes = new Set((previous?.scenes ?? []).map(s => s.id));
  const document = {
    productionId, edition,
    cues: cues.map(({ id, ...cue }, ordinal) => {
      const old = before.get(id), now = { id, ordinal, ...cue };
      if (!previous || cue.isAutoMic || (cue.sceneId && cue.sceneId !== '0' && !previousScenes.has(cue.sceneId))) return now;
      const changed = !old || speakerKey(old) !== speakerKey(now) || (old.text !== now.text && !(plainHeading(old) && plainHeading(now)));
      const changedIn = changed ? edition : old.changedIn;
      return changedIn === undefined ? now : { ...now, changedIn };
    }),
    roles: ensembleRoles(source, casting, listed),
    scenes: ordered.map((scene, ordinal) => ({ ...scene, ordinal })),
    cache: { fetchedAt: at, stale: false },
  };
  // Apps load a script again when its revision changes, so it covers everything they show.
  const content = digest([document.cues, document.roles, document.scenes]);
  document.revision = origin && edition === 1 && origin.content === content ? origin.revision : `script-v2-${digest([edition, content]).slice(0, 16)}`;
  const current = generated.map(({ id, scene, type, keys: k }) => ({ id, scene, type, keys: k })), ids = new Set(current.map(x => x.id));
  return { document, content, auto: [...current, ...auto.filter(x => !ids.has(x.id))].slice(0, autoCuesKept) };
}

// --- single scenes, for those they are shared with before the play is published (scene-shares.mjs) ---

/**
 * What the ensemble would read of one scene, to be kept as it is now: `{ title, legacy, roles,
 * blocks }`. It says nothing about the rest of the play, not even in fields nobody gets to see:
 * the number is that of the present play, and the roles are those the scene shows as speaking.
 */
export function sceneStand(source, sceneId) {
  const scene = source.scenes.find(s => s.id === sceneId), only = (object, keys) => Object.fromEntries(keys.filter(k => object?.[k] !== undefined).map(k => [k, object[k]]));
  const legacy = only(scene.legacy, ['cue', 'none', 'blank', 'after', 'roles', 'microphone']);
  const blocks = source.blocks.filter(b => b.sceneId === sceneId).map(b => {
    const spoken = (b.legacy?.category ?? b.kind) === 'dialogue', own = only(b.legacy, ['category', 'speaker', ...(spoken ? [] : ['roles'])]);
    return { id: b.id, kind: b.kind, roles: spoken ? b.roles : [], text: b.text.trim(), microphone: b.microphone.trim(), ...(Object.keys(own).length ? { legacy: own } : {}) };
  });
  const shown = new Set([...legacy.roles ?? [], ...blocks.flatMap(b => [...b.roles, ...b.legacy?.roles ?? []])]);
  const roles = source.roles.filter(r => shown.has(r.id)).map(r => ({ id: r.id, name: upper(r.name), ...(r.legacy?.aliases ? { aliases: r.legacy.aliases } : {}) }));
  return { title: scene.title.trim(), legacy, roles, blocks };
}

/** The id of the heading of a scene among the lines. */
export const headingId = (sceneId, stand) => stand.legacy.cue ?? `scene-${sceneId}`;

/**
 * The document of the kept scenes `[{ id, number, at, stand }]`, in this order, in the form of a
 * published one. Each scene is made by itself, so nothing in it can come from any other.
 */
export function sharedDocument(productionId, shared) {
  const cues = [], scenes = [], roles = new Map();
  for (const { id, number, at, stand } of shared) {
    const source = { roles: stand.roles.map(({ aliases, ...r }) => ({ ...r, ...(aliases ? { legacy: { aliases } } : {}) })), scenes: [{ id, number: '', title: stand.title, legacy: stand.legacy }], blocks: stand.blocks.map(b => ({ ...b, sceneId: id })) };
    const { document } = publishedDocument(productionId, source, { numbers: new Map([[id, number]]), at });
    for (const cue of document.cues) cues.push({ ...cue, ordinal: cues.length });
    for (const scene of document.scenes) scenes.push({ ...scene, ordinal: scenes.length, releasedAt: at });
    // Somebody who was renamed in between has the name of the scene released last.
    for (const role of document.roles) if (!roles.has(role.id) || roles.get(role.id).at < at) roles.set(role.id, { at, role });
  }
  const all = [...roles.values()].map(x => x.role);
  return { productionId, revision: `shared-${digest([cues, all, scenes]).slice(0, 16)}`, cues, roles: all, scenes };
}

const kindOf = Object.freeze({ __proto__: null, schauspieler: 'dialogue', anweisung: 'direction', technik: 'technical', licht: 'lighting', einspieler: 'audio', ton: 'audio', requisiten: 'props', mikrofon: 'microphone' });
const listed = 100;

/**
 * A working copy from the raw rows of the old service. Lines keep the id of their cue. Returns
 * `{ source, document, auto, origin, notes }`: `document` is the first edition, equal to the import
 * of the same rows; `notes` say in words what is odd about the table, nothing is left out silently.
 * `aliases` are other names of roles in directions, kept from the imported script. If the document
 * would differ, which would be a mistake here, the answer is only `{ difference }`: where.
 */
export function sourceFromRows(productionId, rows, { aliases = new Map(), at } = {}) {
  const imported = toScriptDocument(productionId, rows), cues = imported.cues.filter(c => !c.isAutoMic);
  const numbered = rows.map((row, i) => ({ row, line: i + 2 })), played = numbered.filter(x => x.row.Szene !== '0');
  const value = (row, field) => row[field]?.trim() ?? '';
  const found = new Map();
  const note = (code, { line, id = null }) => { const n = found.get(code) ?? { rows: [], blocks: [], count: 0 }; n.count++; if (n.rows.length < listed) n.rows.push(line); if (id !== null && n.blocks.length < listed) n.blocks.push(id); found.set(code, n); };

  // Scenes as the table has them: a new one wherever the number changes.
  const scenes = [], blocks = [], seen = new Map();
  let segment = null;
  played.forEach(({ row, line }, i) => {
    const cue = cues[i], number = value(row, 'Szene'), named = number !== '' && number !== '0';
    if (named && segment?.number !== number) {
      const parts = seen.get(number) ?? 0;
      seen.set(number, parts + 1);
      segment = { number, id: parts ? `${number}~${parts + 1}` : number, part: parts > 0, lines: [] };
      if (parts) note('split_scene', { line, id: cue.id });
      scenes.push(segment);
    } else if (!segment) scenes.push(segment = { number: '', id: '~0', lead: number, lines: [] });
    if (!named) note('no_scene', { line, id: cue.id });
    segment.lines.push({ row, line, cue, scene: named ? undefined : number });
  });
  const known = new Map(imported.roles.map(r => [r.id, r]));
  const listedRoles = new Map();
  for (const { row, line } of numbered) if (value(row, 'Kategorie') === 'Rolle' && value(row, 'Charakter')) {
    const id = upper(row.Charakter);
    if (listedRoles.has(id)) note('duplicate_role', { line });
    listedRoles.set(id, value(row, 'Mikrofon'));
  }
  // The import takes "ROMEO UND JULIA" for somebody of their own when it comes to microphones. The
  // first edition is the same; publishScript() leaves this out of the next one.
  const source = { roles: [], scenes: [], notes: [], merged: [], jointMics: true, blocks };
  for (const role of imported.roles) source.roles.push({ id: role.id, name: role.name, actor: role.actor ?? '', microphone: listedRoles.get(role.id) ?? '', description: '', rev: 1, ...(aliases.get(role.id)?.length ? { legacy: { aliases: aliases.get(role.id) } } : {}) });
  for (const { number, id, part, lead, lines } of scenes) {
    const headings = lines.filter(l => l.cue.category === 'scene' && l.scene === undefined);
    // The last heading with a text names the scene; others stay lines.
    const heading = headings.findLast(l => l.cue.text) ?? headings[0], legacy = {};
    if (part) legacy.part = number;
    if (lead !== undefined) legacy.scene = lead;
    if (!heading) { legacy.none = true; if (lead === undefined && !part) note('no_heading', { line: lines[0].line, id: lines[0].cue.id }); }
    else {
      const place = lines.indexOf(heading), { cue } = heading;
      legacy.cue = cue.id;
      if (!cue.text) legacy.blank = true;
      if (cue.microphone) legacy.microphone = cue.microphone;
      if (cue.roles?.length) legacy.roles = cue.roles;
      if (place > 0) { legacy.after = lines[place - 1].cue.id; note('late_heading', { line: heading.line, id: cue.id }); }
    }
    const title = heading && heading.cue.text !== `Szene ${number}` ? heading.cue.text : '';
    source.scenes.push({ id, number, title, summary: '', setting: '', status: '', parked: false, rev: 1, legacy });
    for (const l of lines) {
      if (l === heading) continue;
      const { cue, row, line } = l, category = value(row, 'Kategorie'), old = {};
      const kind = blockKinds.includes(cue.category) ? cue.category : kindOf[category.toLowerCase()] ?? 'direction';
      if (cue.category !== kind) old.category = cue.category;
      if (cue.category === 'scene') note('second_heading', { line, id: cue.id });
      else if (cue.category === 'role') note('role_in_scene', { line, id: cue.id });
      else if (cue.category === 'unknown') note(!category ? cue.text || cue.role ? 'no_category' : 'empty_line' : 'unknown_category', { line, id: cue.id });
      const roles = cue.roles ?? [];
      if (kind === 'dialogue' && cue.category === 'dialogue') {
        if (!roles.length) note('no_speaker', { line, id: cue.id });
        else if (upper(row.Charakter) !== speakerLabel(roles)) old.speaker = upper(row.Charakter);
        for (const id of roles) if (!listedRoles.has(id)) note(isGroupSpeaker(id) ? 'group_speaker' : 'unknown_speaker', { line, id: cue.id });
      } else {
        if (roles.length) old.roles = roles;
        if (kind === 'dialogue' && !roles.some(r => known.has(r))) note('no_speaker', { line, id: cue.id });
      }
      if (l.scene !== undefined && l.scene !== lead) old.scene = l.scene;
      blocks.push({ id: cue.id, sceneId: id, kind, roles: kind === 'dialogue' ? roles.filter(r => known.has(r)) : [], text: cue.text, microphone: cue.microphone, rev: 1, ...(Object.keys(old).length ? { legacy: old } : {}) });
    }
  }
  const inOrder = [...new Set(played.map(({ row }) => value(row, 'Szene')).filter(n => n && n !== '0'))];
  if (inOrder.some((n, i) => n !== imported.scenes[i]?.id)) { source.byNumber = true; found.set('scene_order', { rows: [], blocks: [], count: 1 }); }
  // The import never showed what scene 0 holds besides the roles; here it is kept aside.
  const aside = numbered.filter(({ row }) => row.Szene === '0' && value(row, 'Kategorie') !== 'Rolle' && ['Charakter', 'Mikrofon', 'Text/Anweisung'].some(f => value(row, f)));
  if (aside.length) {
    source.scenes.push({ id: tableAside, number: '', title: 'Szene 0 der Tabelle', summary: '', setting: '', status: '', parked: true, rev: 1 });
    aside.forEach(({ row, line }, i) => {
      const speaker = upper(row.Charakter), kind = kindOf[value(row, 'Kategorie').toLowerCase()] ?? 'direction', id = `cue-0-${stableScriptHash(JSON.stringify([i, value(row, 'Text/Anweisung')]))}`;
      const spoken = kind === 'dialogue' && known.has(speaker);
      blocks.push({ id, sceneId: tableAside, kind, roles: spoken ? [speaker] : [], text: speaker && !spoken ? `${speaker}: ${value(row, 'Text/Anweisung')}` : value(row, 'Text/Anweisung'), microphone: value(row, 'Mikrofon'), rev: 1 });
      note('scene_zero', { line, id });
    });
  }
  const columns = [...new Set(rows.flatMap(row => Object.keys(row).filter(k => !['Szene', 'Kategorie', 'Charakter', 'Mikrofon', 'Text/Anweisung'].includes(k) && value({ [k]: String(row[k] ?? '') }, k))))];
  if (columns.length) found.set('extra_columns', { rows: [], blocks: [], count: columns.length, columns });

  const autoIds = imported.cues.filter(c => c.isAutoMic).map(c => c.id);
  const first = publishedDocument(productionId, source, { autoIds, at });
  if (!sameAsImport(first.document, imported)) return { difference: firstDifference(first.document, imported, rows) };
  const origin = { revision: imported.revision, content: first.content };
  return { source, origin, auto: first.auto, document: { ...first.document, revision: imported.revision }, notes: [...found].map(([code, n]) => ({ code, text: noteText(code, n), count: n.count, rows: n.rows, blocks: n.blocks })) };
}

// What imports say too; later documents have more fields.
const compared = {
  cues: ({ id, ordinal, sceneId, category, role, roles = null, text, microphone, isAutoMic, micCueType }) => [id, ordinal, sceneId, category, role, roles, text, microphone, isAutoMic, micCueType],
  roles: r => [r.id, r.name, r.actor ?? ''],
  scenes: s => [s.id, s.title, s.ordinal],
};
/** Whether a document says the same as the import, apart from the fields imports do not have. */
export const sameAsImport = (document, imported) => firstDifference(document, imported) === null;
/** Where a document says something else than the import of `rows` for the first time, in words; null for nowhere. */
export function firstDifference(document, imported, rows = []) {
  const differs = list => { const [a, b] = [document, imported].map(d => d[list].map(x => JSON.stringify(compared[list](x)))), i = Array.from({ length: Math.max(a.length, b.length) }).findIndex((_, k) => a[k] !== b[k]); return i; };
  const at = differs('cues');
  if (at >= 0) {
    const cue = imported.cues[at];
    if (!cue) return 'am Ende des Stücks';
    const above = imported.cues.slice(0, at + 1).filter(c => !c.isAutoMic), lines = rows.flatMap((row, i) => (row.Szene === '0' ? [] : [i + 2])), line = lines[above.length - 1];
    return [cue.sceneId ? `Szene ${cue.sceneId}` : 'ohne Szene', ...(line ? [`${cue.isAutoMic ? 'bei ' : ''}Zeile ${line} der Tabelle`] : [])].join(', ');
  }
  const role = differs('roles');
  if (role >= 0) return `in der Rolle ${(imported.roles[role] ?? document.roles[role]).name}`;
  const scene = differs('scenes');
  return scene < 0 ? null : `Szene ${(imported.scenes[scene] ?? document.scenes[scene]).id}`;
}

const noteTexts = {
  no_category: ['ohne Kategorie. Im Editor steht sie als Regieanweisung.', 'ohne Kategorie. Im Editor stehen sie als Regieanweisung.'],
  unknown_category: ['mit unbekannter Kategorie. Im Editor steht sie mit der ähnlichsten Art.', 'mit unbekannter Kategorie. Im Editor stehen sie mit der ähnlichsten Art.'],
  empty_line: ['ohne Inhalt.', 'ohne Inhalt.'],
  late_heading: ['mit einem Szenenbeginn, der nicht am Anfang seiner Szene steht. Er bleibt an seinem Platz.', 'mit einem Szenenbeginn, der nicht am Anfang seiner Szene steht. Sie bleiben an ihrem Platz.'],
  second_heading: ['mit einem weiteren Szenenbeginn in derselben Szene. Im Editor steht sie als Regieanweisung.', 'mit einem weiteren Szenenbeginn in derselben Szene. Im Editor stehen sie als Regieanweisung.'],
  no_scene: ['ohne Szene. Sie steht in der Szene davor.', 'ohne Szene. Sie stehen in der Szene davor.'],
  role_in_scene: ['mit einer Rolle innerhalb einer Szene. Im Editor steht sie als Regieanweisung.', 'mit einer Rolle innerhalb einer Szene. Im Editor stehen sie als Regieanweisung.'],
  no_speaker: ['mit Sprechtext ohne Rolle. Vor dem nächsten Veröffentlichen bitte eine Rolle wählen.', 'mit Sprechtext ohne Rolle. Vor dem nächsten Veröffentlichen bitte Rollen wählen.'],
  unknown_speaker: ['mit einer Rolle, die nicht in der Rollenliste steht. Sie ist als eigene Rolle angelegt.', 'mit Rollen, die nicht in der Rollenliste stehen. Sie sind als eigene Rollen angelegt.'],
  group_speaker: ['spricht eine Gruppe wie „ALLE“. Sie ist als eigene Rolle angelegt.', 'spricht eine Gruppe wie „ALLE“. Sie ist als eigene Rolle angelegt.'],
  duplicate_role: ['nennt eine Rolle ein zweites Mal. Es gilt die letzte Angabe.', 'nennen eine Rolle ein zweites Mal. Es gilt die letzte Angabe.'],
  scene_zero: ['aus Szene 0, die bisher nirgends zu sehen war. Sie liegt in der Ablage.', 'aus Szene 0, die bisher nirgends zu sehen waren. Sie liegen in der Ablage.'],
};
function noteText(code, { count, columns }) {
  if (code === 'scene_order') return 'Die Szenen stehen in der Tabelle nicht in der Reihenfolge ihrer Nummern. Die Szenenliste folgt bis zur ersten Änderung an den Szenen den Nummern.';
  if (code === 'extra_columns') return `Weitere Spalten der Tabelle (${columns.slice(0, 10).join(', ')}) kennt die App nicht. Sie bleiben in der gesicherten Tabelle.`;
  if (code === 'split_scene') return `${count === 1 ? 'Eine Szene geht' : `${count} Szenenteile gehen`} nach einer anderen weiter. Im Editor sind das eigene Abschnitte, im Leser gehören sie weiter zusammen.`;
  if (code === 'no_heading') return `${count === 1 ? 'Eine Szene hat' : `${count} Szenen haben`} keinen Szenenbeginn.`;
  return `${count === 1 ? 'Eine Zeile' : `${count} Zeilen`} ${noteTexts[code][count === 1 ? 0 : 1]}`;
}
