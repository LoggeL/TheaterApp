import test from 'node:test';
import assert from 'node:assert/strict';
import {
  aiActions, aiEffort, aiPromptMaxBytes, aiSchemas, beatSteps, buildAiJob,
  contentHash, figureFields, maskSegments, mentionedRoleSet, resultCount,
} from '../src/story-ai-prompts.mjs';

// Pure unit tests for prompts, OpenAI strict JSON schemas, single-pass ensemble masking, content
// fingerprints, and server-side guards across all 5 KI-Hilfe actions. All plays are invented.

function sampleSource() {
  return {
    roles: [
      { id: 'anna', name: 'Anna', actor: 'Ruben Muster', microphone: '1', description: 'Geheime Figurennotiz', rev: 1 },
      { id: 'bruno', name: 'Bruno', actor: '', microphone: '2', description: '', rev: 1, legacy: { aliases: ['Brüni'] } },
      { id: 'aenne', name: 'Änne', actor: '', microphone: '3', description: '', rev: 1 },
    ],
    scenes: [
      { id: 's1', number: '1', title: 'Im Garten bei Jana Beispiel', summary: 'Geheime Zusammenfassung', setting: 'Morgens am Zaun', status: 'draft', parked: false, draft: '', rev: 1 },
      { id: 's2', number: '2', title: 'In der Werkstatt', summary: '', setting: 'Abends', status: '', parked: false, draft: 'Änne kommt rein.\nAnna: (leise) Ich hab das nciht gewollt.\nBruno: Komm, wir suchen Janas Schlüssel.', rev: 1 },
      { id: 's3', number: '', title: 'Geheime Ablage', summary: '', setting: '', status: '', parked: true, draft: '', rev: 1 },
    ],
    blocks: [
      { id: 'b1', sceneId: 's1', kind: 'direction', roles: [], text: 'Anna und Änne kommen herein. Bruno wartet schon am Zaun mit Brunos Tasche.', microphone: '', rev: 1 },
      { id: 'b2', sceneId: 's1', kind: 'dialogue', roles: ['anna'], text: '(leise) Das ist wirklch nicht gut, Jana. Wirklch nicht!', microphone: '', rev: 2 },
      { id: 'b3', sceneId: 's1', kind: 'dialogue', roles: ['bruno'], text: 'Ich stehe seit fünf Uhr im Gewächshaus und warte auf Jana Beispiel.', microphone: '', rev: 1 },
      { id: 'b4', sceneId: 's1', kind: 'props', roles: [], text: 'Eine rote Gießkanne', microphone: '', rev: 1 },
      { id: 'b5', sceneId: 's1', kind: 'lighting', roles: [], text: 'Spot 3 an', microphone: '', rev: 1 },
      { id: 'b6', sceneId: 's1', kind: 'direction', roles: [], text: 'Bruno geht links ab. Änne lacht und geht rechts ab.', microphone: '', rev: 1 },
      { id: 'b7', sceneId: 's3', kind: 'dialogue', roles: ['anna'], text: 'Geheimer Ablagetext darf nie rausgehen.', microphone: '', rev: 1 },
    ],
    notes: [{ id: 'n1', on: 'block', target: 'b1', text: 'Geheime Randnotiz', done: false, by: 1, at: '2026-12-01T18:00:00Z', rev: 1 }],
    cards: [{ id: 'c1', kind: 'page', title: 'Geheime Karte', text: 'Geheimer Karteninhalt', rev: 1 }],
  };
}

/** Recursively verifies OpenAI Structured Outputs strict JSON schema requirements. */
function assertStrictOpenAiSchema(node, path = '$') {
  assert.equal(typeof node, 'object', `${path}: object expected`);
  assert.ok(node !== null, `${path}: non-null`);
  const allowedKeys = new Set(['type', 'properties', 'required', 'additionalProperties', 'items', 'enum']);
  for (const key of Object.keys(node)) assert.ok(allowedKeys.has(key), `${path}: unsupported keyword ${key}`);
  if (node.type === 'object') {
    assert.equal(node.additionalProperties, false, `${path}: additionalProperties must be false`);
    assert.ok(node.properties && typeof node.properties === 'object', `${path}: properties required`);
    assert.ok(Array.isArray(node.required), `${path}: required array`);
    assert.deepEqual([...node.required].sort(), Object.keys(node.properties).sort(), `${path}: every property must be in required`);
    for (const [k, v] of Object.entries(node.properties)) assertStrictOpenAiSchema(v, `${path}.${k}`);
  } else if (node.type === 'array') {
    assert.ok(node.items, `${path}: array must define items`);
    assertStrictOpenAiSchema(node.items, `${path}[]`);
  }
}

test('all 5 AI schemas obey OpenAI strict mode and stay far under SCHEMA_MAX', () => {
  assert.deepEqual(aiActions, ['proofread', 'logic', 'figures', 'strands', 'summary']);
  for (const action of aiActions) {
    const schema = aiSchemas[action];
    assert.equal(schema.type, 'object');
    assertStrictOpenAiSchema(schema, action);
    const bytes = Buffer.byteLength(JSON.stringify(schema), 'utf8');
    assert.ok(bytes < 4096, `${action} schema too large: ${bytes}`);
  }
  assert.deepEqual(aiEffort, { proofread: 'low', logic: 'medium', figures: 'medium', strands: 'medium', summary: 'low' });
});

test('single-pass maskSegments keeps numbering consistent, avoids collisions, and handles boundaries', () => {
  const members = [
    'Jana Beispiel', 'P2 Test', 'P3 Test', 'P4 Test', 'P5 Test',
    'P6 Test', 'P7 Test', 'P8 Test', 'P9 Test', 'Klara Zehn',
  ];
  const segments = [
    'Jana ruft P2 Test, P3 Test, P4 Test, P5 Test, P6 Test, P7 Test, P8 Test, P9 Test und Klara Zehn.',
    'Jana Beispiel trifft Klara und Janas Bruder. Person1 bleibt.',
  ];
  const masked = maskSegments(segments, members, ['Anna']);
  assert.equal(masked.hasMasks, true);
  // Collides with "Person1" in text -> shifts stem to PersonX!
  assert.ok(masked.sent[0].includes('PersonX1'));
  assert.ok(masked.sent[0].includes('PersonX10'));
  assert.ok(!masked.sent.join('\n').includes('Jana'));
  assert.ok(!masked.sent.join('\n').includes('Klara'));
  // PersonX1 and PersonX10 never interfere during unmaskProse!
  assert.equal(
    masked.unmaskProse('PersonX1 spricht mit PersonX10 über PersonX1s Hut.'),
    'Jana Beispiel spricht mit Klara Zehn über Janas Hut.',
  );
  // Unknown placeholder returns null so the caller drops the entry.
  assert.equal(masked.unmaskProse('PersonX99 fehlt.'), null);

  // Span location in segment 0 restores exact surface form "Jana" (NOT "Jana Beispiel"!).
  const loc = masked.locateSpan(0, 'PersonX1 ruft', null, 'PersonX1 fragt');
  assert.deepEqual(loc, { ambiguous: false, quote: 'Jana ruft', start: 0, end: 9, replacement: 'Jana fragt' });

  // Splitting a placeholder returns null; targeting solely a placeholder returns null.
  assert.equal(masked.locateSpan(0, 'PersonX1', null, 'PersonX1'), null);
  assert.equal(masked.locateSpan(0, 'sonX1 ruft', null, 'sonX1 fragt'), null);

  // Dropping a placeholder in replacement clears replacement to null (never deletes a real name!).
  const dropped = masked.locateSpan(0, 'PersonX1 ruft', null, 'ruft');
  assert.deepEqual(dropped, { ambiguous: false, quote: 'Jana ruft', start: 0, end: 9, replacement: null });
});

test('proofread structured scene: verifies quotes, protects role names (incl. umlauts & mic cues), embedded directions, repetitions, ambiguity, and overlaps', () => {
  const source = sampleSource();
  const job = buildAiJob(source, 'proofread', 's1', ['Jana Beispiel', 'Ruben Muster']);
  assert.ok(!job.error);
  assert.equal(job.effort, 'low');
  // Never leaks notes, cards, actor names, parked scenes, or ensemble names.
  assert.ok(!/Geheim|Ruben|Muster|Jana|Beispiel|Spot 3|Gießkanne|Ablage/i.test(job.prompt), job.prompt);
  assert.ok(job.prompt.includes('Person1'));

  const parsed = job.parse({
    befunde: [
      // 1. Valid typo with real ensemble placeholder nearby -> restored to exact surface form "Jana"
      { zeile: 'Z2', kategorie: 'rechtschreibung', stelle: 'wirklch nicht gut, Person1', umfeld: null, ersatz: 'wirklich nicht gut, Person1', erklaerung: 'Tippfehler vor Person1.' },
      // 2. Overlapping replacement on Z2 -> demoted to replacement: null
      { zeile: 'Z2', kategorie: 'rechtschreibung', stelle: 'wirklch', umfeld: '(leise) Das ist wirklch', ersatz: 'wirklich', erklaerung: 'Überlappend.' },
      // 3. Ambiguous word without umfeld -> ambiguous: true, start/end/replacement: null
      { zeile: 'Z2', kategorie: 'wiederholung', stelle: 'nicht', umfeld: null, ersatz: 'keineswegs', erklaerung: 'Doppeltes Wort.' },
      // 4. Repetition with unique span -> ALWAYS replacement: null
      { zeile: 'Z2', kategorie: 'wiederholung', stelle: 'Wirklch', umfeld: null, ersatz: 'Echt', erklaerung: 'Wortwiederholung.' },
      // 5. Embedded direction removal in dialogue -> replacement cleared to null
      { zeile: 'Z2', kategorie: 'grammatik', stelle: '(leise) Das', umfeld: null, ersatz: 'Das', erklaerung: 'Klammer entfernen?' },
      // 6. Role name with umlaut in direction (`Änne` -> `Anne`) -> replacement cleared to null!
      { zeile: 'Z1', kategorie: 'rechtschreibung', stelle: 'Änne kommen', umfeld: null, ersatz: 'Anne kommen', erklaerung: 'Umlaut ändern?' },
      // 7. Genitive `Brunos` -> `Bruno` in direction ADDS a mention & shifts mic cues -> replacement cleared to null!
      { zeile: 'Z1', kategorie: 'grammatik', stelle: 'mit Brunos Tasche', umfeld: null, ersatz: 'mit Bruno Tasche', erklaerung: 'Kasus.' },
      // 8. Direction typo that does NOT affect any role name or mic cue -> allowed!
      { zeile: 'Z4', kategorie: 'rechtschreibung', stelle: 'lacht und', umfeld: null, ersatz: 'lächelt und', erklaerung: 'Tippfehler.' },
      // 9. Creative rewrite (>3 changed words) -> replacement cleared to null
      { zeile: 'Z3', kategorie: 'grammatik', stelle: 'Ich stehe seit fünf Uhr im Gewächshaus', umfeld: null, ersatz: 'Seit dem frühen Morgen arbeite ich draußen', erklaerung: 'Umformulierung.' },
      // 10. Hallucinated quote -> dropped completely
      { zeile: 'Z3', kategorie: 'rechtschreibung', stelle: 'gibts gar nicht', umfeld: null, ersatz: 'gibt es nicht', erklaerung: 'Fantasie.' },
      // 11. Solely a role name -> dropped completely
      { zeile: 'Z1', kategorie: 'rechtschreibung', stelle: 'Änne', umfeld: null, ersatz: 'Anne', erklaerung: 'Unbekannter Name.' },
      // 12. Unknown placeholder in explanation -> dropped
      { zeile: 'Z3', kategorie: 'rechtschreibung', stelle: 'Gewächshaus', umfeld: null, ersatz: 'Gewaechshaus', erklaerung: 'Siehe Person99.' },
    ],
  });

  assert.equal(parsed.sceneId, 's1');
  assert.equal(parsed.inDraft, false);
  assert.equal(parsed.findings.length, 9);

  // Check #1: exact UTF-16 span in b2, surface form "Jana" preserved in replacement, canonical "Jana Beispiel" in explanation
  const f1 = parsed.findings[0];
  assert.equal(f1.blockId, 'b2');
  assert.equal(f1.blockRev, 2);
  assert.equal(f1.quote, 'wirklch nicht gut, Jana');
  assert.equal(f1.replacement, 'wirklich nicht gut, Jana');
  assert.equal(source.blocks[1].text.slice(f1.start, f1.end), f1.quote);
  assert.equal(f1.explanation, 'Tippfehler vor Jana Beispiel.');
  assert.equal(f1.ambiguous, false);
  assert.equal('line' in f1, false, 'line field dropped per contract');

  // Check #2: overlapping on b2 -> replacement demoted to null
  assert.equal(parsed.findings[1].quote, 'wirklch');
  assert.equal(parsed.findings[1].replacement, null);

  // Check #3: ambiguous -> start/end/replacement all null
  const f3 = parsed.findings[2];
  assert.deepEqual([f3.ambiguous, f3.start, f3.end, f3.replacement], [true, null, null, null]);

  // Check #4: repetition -> replacement ALWAYS null
  assert.equal(parsed.findings[3].category, 'repetition');
  assert.equal(parsed.findings[3].replacement, null);

  // Check #5: embedded direction protected -> replacement null
  assert.equal(parsed.findings[4].replacement, null);

  // Check #6: umlaut role Änne in direction protected -> replacement null
  assert.equal(parsed.findings[5].replacement, null);

  // Check #7: Brunos -> Bruno protected -> replacement null
  assert.equal(parsed.findings[6].replacement, null);

  // Check #8: safe direction fix allowed
  assert.equal(parsed.findings[7].blockId, 'b6');
  assert.equal(parsed.findings[7].replacement, 'lächelt und');

  // Check #9: creative rewrite (>3 words) -> replacement null
  assert.equal(parsed.findings[8].replacement, null);
});

test('proofread free-text draft: returns blockId: null, exact UTF-16 draft offsets, protects speaker labels, roles, and brackets', () => {
  const source = sampleSource();
  const job = buildAiJob(source, 'proofread', 's2', ['Jana Beispiel']);
  assert.ok(!job.error);
  const draft = source.scenes[1].draft;
  assert.ok(job.prompt.includes('Person1s Schlüssel'));
  assert.ok(!job.prompt.includes('Jana'));

  const parsed = job.parse({
    befunde: [
      // Safe typo in dialogue line of draft
      { zeile: 'Z2', kategorie: 'rechtschreibung', stelle: 'nciht', umfeld: null, ersatz: 'nicht', erklaerung: 'Buchstabendreher.' },
      // Touching speaker prefix "Anna:" -> blocked!
      { zeile: 'Z2', kategorie: 'rechtschreibung', stelle: 'Anna: (leise)', umfeld: null, ersatz: 'Anne: (leise)', erklaerung: 'Sprecher ändern.' },
      // Touching umlaut role name "Änne" in draft direction -> blocked!
      { zeile: 'Z1', kategorie: 'rechtschreibung', stelle: 'Änne kommt', umfeld: null, ersatz: 'Anne kommt', erklaerung: 'Umlaut.' },
      // Touching embedded direction "(leise)" in draft -> blocked!
      { zeile: 'Z2', kategorie: 'grammatik', stelle: '(leise) Ich', umfeld: null, ersatz: 'Ich', erklaerung: 'Klammer weg.' },
    ],
  });

  assert.equal(parsed.inDraft, true);
  assert.equal(parsed.findings.length, 4);
  const [ok, speaker, role, bracket] = parsed.findings;
  assert.equal(ok.blockId, null);
  assert.equal(ok.blockRev, null);
  assert.equal(draft.slice(ok.start, ok.end), 'nciht');
  assert.equal(ok.replacement, 'nicht');
  assert.equal(speaker.replacement, null);
  assert.equal(role.replacement, null);
  assert.equal(bracket.replacement, null);
});

test('logic: enforces verified places, strict blockId: null only for draft, drops solution proposals via prompt, includes props and excludes parked scenes', () => {
  const source = sampleSource();
  const job = buildAiJob(source, 'logic', null, ['Jana Beispiel']);
  assert.ok(!job.error);
  assert.equal(job.effort, 'medium');
  assert.match(job.prompt, /NIEMALS Lösungsvorschläge/);
  assert.ok(job.prompt.includes('Gießkanne'), 'props included for logic');
  assert.ok(!job.prompt.includes('Spot 3'), 'lighting cues excluded');
  assert.ok(!job.prompt.includes('Ablagetext'), 'parked scenes excluded');
  assert.ok(!job.prompt.includes('Jana'), 'ensemble masked');

  const parsed = job.parse({
    befunde: [
      {
        art: 'auftritt',
        titel: 'Bruno spricht in Szene 2 nach Abgang',
        beschreibung: 'Bruno ging am Ende von Szene 1 ab und spricht bei Person1s Schlüssel wieder.',
        stellen: [
          { szene: 'S1', zeile: 'Z4', zitat: 'Bruno geht links ab.' },
          { szene: 'S2', zeile: null, zitat: 'Komm, wir suchen Person1s Schlüssel.' },
        ],
      },
      // Structured scene with omitted zeile -> resolved via quote match to b3!
      {
        art: 'requisite',
        titel: 'Gießkanne vergessen',
        beschreibung: 'Die Gießkanne wird nicht mehr erwähnt.',
        stellen: [{ szene: 'S1', zeile: null, zitat: 'Eine rote Gießkanne' }],
      },
      // Zero valid places (structured scene with unmatchable quote) -> finding dropped!
      {
        art: 'faden',
        titel: 'Unbelegter Fund',
        beschreibung: 'Ohne echte Stelle.',
        stellen: [{ szene: 'S1', zeile: null, zitat: 'Existiert nicht im Text' }],
      },
    ],
  });

  assert.equal(parsed.findings.length, 2);
  assert.equal(parsed.findings[0].id, 'l1');
  assert.equal(parsed.findings[0].kind, 'stage');
  assert.ok(parsed.findings[0].detail.includes('Janas Schlüssel'));
  assert.deepEqual(parsed.findings[0].places, [
    { sceneId: 's1', blockId: 'b6', quote: 'Bruno geht links ab.' },
    { sceneId: 's2', blockId: null, quote: 'Komm, wir suchen Janas Schlüssel.' },
  ]);
  assert.deepEqual(parsed.findings[1].places, [
    { sceneId: 's1', blockId: 'b4', quote: 'Eine rote Gießkanne' },
  ]);
  assert.equal(resultCount('logic', parsed), 2);
});

test('figures: drops forbidden fields (text/title), deduplicates (figure, field), enforces evidence and verbatim name for roleId: null', () => {
  const source = sampleSource();
  const job = buildAiJob(source, 'figures', null, ['Jana Beispiel']);
  assert.ok(!job.error);
  assert.ok(!job.prompt.includes('Geheime Figurennotiz'));
  assert.ok(!job.prompt.includes('Geheime Karte'));

  const parsed = job.parse({
    figuren: [
      {
        rolle: 'R2',
        name: 'BRUNO',
        vorschlaege: [
          { feld: 'job', wert: 'Gärtner\nmit Gewächshaus', belege: [{ szene: 'S1', zeile: 'Z3', zitat: 'Ich stehe seit fünf Uhr im Gewächshaus' }] },
          // Duplicate field for Bruno -> ignored
          { feld: 'job', wert: 'Bäcker', belege: [{ szene: 'S1', zeile: 'Z3', zitat: 'Gewächshaus' }] },
          // Forbidden field 'text' -> ignored (B12)
          { feld: 'text', wert: 'Sollte nicht erlaubt sein', belege: [{ szene: 'S1', zeile: 'Z3', zitat: 'Gewächshaus' }] },
          // Empty evidence -> ignored
          { feld: 'age', wert: '40', belege: [] },
        ],
      },
      // Invented character NOT in text -> dropped (Contract #6)
      {
        rolle: null,
        name: 'Graf Fantasie',
        vorschlaege: [{ feld: 'traits', wert: 'Erfunden', belege: [{ szene: 'S1', zeile: 'Z1', zitat: 'Zaun' }] }],
      },
      // Character present verbatim in draft text -> allowed with roleId: null
      {
        rolle: null,
        name: 'Person1',
        vorschlaege: [{ feld: 'traits', wert: 'Hat einen Schlüssel verloren', belege: [{ szene: 'S2', zeile: null, zitat: 'Person1s Schlüssel' }] }],
      },
    ],
  });

  assert.equal(parsed.figures.length, 2);
  assert.equal(parsed.figures[0].roleId, 'bruno');
  assert.equal(parsed.figures[0].name, 'Bruno');
  assert.equal(parsed.figures[0].suggestions.length, 1);
  // Single-line cleaning for `job`
  assert.equal(parsed.figures[0].suggestions[0].value, 'Gärtner mit Gewächshaus');
  assert.equal(parsed.figures[1].roleId, null);
  assert.equal(parsed.figures[1].name, 'Jana Beispiel');
  assert.equal(resultCount('figures', parsed), 2);
});

test('strands: assigns run-local ids, normalizes empty strings and beat steps, verifies sceneIds, enforces cardFieldLimit caps', () => {
  const source = sampleSource();
  const job = buildAiJob(source, 'strands', null, ['Jana Beispiel']);
  const parsed = job.parse({
    straenge: [
      {
        titel: '  Suche nach dem Schlüssel\nmit Zeilenumbruch  ',
        frage: 'Wo ist Person1s Schlüssel?',
        einsatz: '',
        konflikt: '',
        ausgang: '',
        beschreibung: 'x'.repeat(25_000),
        schritte: [
          { titel: 'Schlüssel gesucht', beschreibung: 'In der Werkstatt', szene: 'S2', schritt: 'setup' },
          { titel: 'Ungültiger Schritt', beschreibung: '', szene: 'S99', schritt: 'bogus' },
        ],
      },
    ],
    ereignisse: [
      { titel: 'Schlüssel verschwindet', wann: 'Vor dem Stück', beschreibung: 'Person1 verliert ihn.', szene: null },
      { titel: 'Treffen am Zaun', wann: 'Morgens', beschreibung: 'Im Garten.', szene: 'S1' },
    ],
  });

  assert.equal(parsed.strands.length, 1);
  const st = parsed.strands[0];
  assert.equal(st.id, 'st1');
  assert.equal(st.title, 'Suche nach dem Schlüssel mit Zeilenumbruch');
  assert.equal(st.question, 'Wo ist Janas Schlüssel?');
  assert.equal(st.stakes, '');
  assert.equal(st.text.length, 20_000);
  assert.deepEqual(st.beats, [
    { id: 'b1', title: 'Schlüssel gesucht', text: 'In der Werkstatt', sceneId: 's2', step: 'setup' },
    { id: 'b2', title: 'Ungültiger Schritt', text: '', sceneId: null, step: '' },
  ]);
  assert.deepEqual(parsed.events, [
    { id: 'e1', title: 'Schlüssel verschwindet', when: '', text: 'Jana Beispiel verliert ihn.', sceneId: null },
    { id: 'e2', title: 'Treffen am Zaun', when: 'Morgens', text: 'Im Garten.', sceneId: 's1' },
  ]);
  assert.equal(resultCount('strands', parsed), 3);
  assert.deepEqual(beatSteps, ['', 'setup', 'turn', 'climax', 'end']);
});

test('summary: restores ensemble names, orders scenes in playing order, and respects field limits', () => {
  const source = sampleSource();
  const job = buildAiJob(source, 'summary', null, ['Jana Beispiel']);
  const parsed = job.parse({
    logline: 'Anna, Bruno und Änne suchen Person1s Schlüssel.',
    expose: 'Im Garten beginnt die Suche nach Person1s Schlüssel und führt in die Werkstatt.',
    szenen: [
      { szene: 'S2', inhalt: 'In der Werkstatt geht es um Person1s Schlüssel.' },
      { szene: 'S1', inhalt: 'Am Zaun wartet Bruno auf Person1.' },
      { szene: 'S1', inhalt: 'Duplikat ignoriert.' },
      { szene: 'S99', inhalt: 'Unbekannte Szene ignoriert.' },
    ],
  });
  assert.equal(parsed.logline, 'Anna, Bruno und Änne suchen Janas Schlüssel.');
  assert.deepEqual(parsed.scenes, [
    { sceneId: 's1', summary: 'Am Zaun wartet Bruno auf Jana Beispiel.' },
    { sceneId: 's2', summary: 'In der Werkstatt geht es um Janas Schlüssel.' },
  ]);
  assert.equal(resultCount('summary', parsed), 2);
});

test('contentHash ignores notes, cards, scene summaries, actors, and parked scenes, but detects text changes', () => {
  const base = sampleSource();
  const hProof = contentHash(base, 'proofread', 's1');
  const hLogic = contentHash(base, 'logic');
  const hFig = contentHash(base, 'figures');

  const metaEdit = structuredClone(base);
  metaEdit.notes.push({ id: 'n2', on: 'scene', target: 's1', text: 'Neue Notiz' });
  metaEdit.cards.push({ id: 'c2', kind: 'figure', role: 'anna', job: 'Gärtnerin' });
  metaEdit.scenes[0].summary = 'Geänderte Zusammenfassung';
  metaEdit.roles[0].description = 'Geänderte Beschreibung';
  metaEdit.roles[0].actor = 'Jemand anderes';
  metaEdit.blocks.find(b => b.id === 'b5').text = 'Spot 9 an'; // lighting cue
  metaEdit.blocks.find(b => b.id === 'b7').text = 'Ablage geändert'; // parked scene

  assert.equal(contentHash(metaEdit, 'proofread', 's1'), hProof);
  assert.equal(contentHash(metaEdit, 'logic'), hLogic);
  assert.equal(contentHash(metaEdit, 'figures'), hFig);

  // Editing scene 2 does NOT invalidate scene 1 proofread, but DOES invalidate whole-script hashes!
  const s2Edit = structuredClone(base);
  s2Edit.scenes[1].draft += '\nAnna: Noch ein Satz.';
  assert.equal(contentHash(s2Edit, 'proofread', 's1'), hProof);
  assert.notEqual(contentHash(s2Edit, 'logic'), hLogic);
  assert.notEqual(contentHash(s2Edit, 'figures'), hFig);

  // Editing a props cue affects logic, NOT figures!
  const propEdit = structuredClone(base);
  propEdit.blocks.find(b => b.id === 'b4').text = 'Eine blaue Gießkanne';
  assert.notEqual(contentHash(propEdit, 'logic'), hLogic);
  assert.equal(contentHash(propEdit, 'figures'), hFig);
});

test('prompt byte budget rejects oversized disguised prompts with too_long and empty scenes with empty_text', () => {
  const empty = { roles: [], scenes: [{ id: 's1', number: '1', title: '', setting: '', parked: false, draft: '' }], blocks: [] };
  assert.deepEqual(buildAiJob(empty, 'proofread', 's1', []), { error: 'empty_text' });
  assert.deepEqual(buildAiJob(empty, 'logic', null, []), { error: 'empty_text' });

  const huge = {
    roles: [{ id: 'a', name: 'Anna' }],
    scenes: [{ id: 's1', number: '1', title: '', setting: '', parked: false, draft: '' }],
    blocks: Array.from({ length: 30 }, (_, i) => ({ id: `b${i}`, sceneId: 's1', kind: 'dialogue', roles: ['a'], text: 'ä'.repeat(10_000), rev: 1 })),
  };
  // 300,000 two-byte UTF-8 chars = 600,000 bytes > 460,000 bytes
  assert.ok(Buffer.byteLength('ä'.repeat(300_000), 'utf8') > aiPromptMaxBytes);
  assert.deepEqual(buildAiJob(huge, 'proofread', 's1', []), { error: 'too_long' });
  assert.deepEqual(buildAiJob(huge, 'summary', null, []), { error: 'too_long' });
});

test('mentionedRoleSet handles ASCII and Unicode umlaut boundaries', () => {
  const set = mentionedRoleSet('Änne spricht mit Brunos Hund und Brüni.', ['Änne', 'Bruno', 'Brüni']);
  assert.deepEqual([...set].sort(), ['BRÜNI', 'ÄNNE']);
});

test('proofread blocks a direction fix that would shift an automatic microphone AUS cue', () => {
  const src = {
    roles: [{ id: 'bruno', name: 'Bruno', actor: '', microphone: '2', description: '', rev: 1 }],
    scenes: [{ id: 's1', number: '1', title: 'Test', summary: '', setting: '', status: '', parked: false, draft: '', rev: 1 }],
    blocks: [
      { id: 'b1', sceneId: 's1', kind: 'dialogue', roles: ['bruno'], text: 'Hallo.', microphone: '', rev: 1 },
      { id: 'b2', sceneId: 's1', kind: 'direction', roles: [], text: 'Brunos Tasche fällt um.', microphone: '', rev: 1 },
      { id: 'b3', sceneId: 's1', kind: 'direction', roles: [], text: 'Bruno geht ab.', microphone: '', rev: 1 },
    ],
    notes: [],
    cards: [],
  };
  const job = buildAiJob(src, 'proofread', 's1', []);
  const parsed = job.parse({
    befunde: [
      // Turning "Brunos" into "Bruno" in b2 would move Bruno's AUS cue from b3 up to b2!
      { zeile: 'Z2', kategorie: 'grammatik', stelle: 'Brunos Tasche', umfeld: null, ersatz: 'Bruno Tasche', erklaerung: 'Kasus.' },
      // Unrelated typo in b2 leaves mic cues identical -> allowed.
      { zeile: 'Z2', kategorie: 'rechtschreibung', stelle: 'fällt', umfeld: null, ersatz: 'faellt', erklaerung: 'Schreibweise.' },
    ],
  });
  assert.equal(parsed.findings.length, 2);
  assert.equal(parsed.findings[0].replacement, null);
  assert.equal(parsed.findings[1].replacement, 'faellt');
});

test('locateSpan drops placeholder-only quotes even when the placeholder repeats in the same line', () => {
  const masked = maskSegments(['Jana ruft Jana und Jana Beispiel lacht.'], ['Jana Beispiel'], ['Anna']);
  assert.equal(masked.sent[0], 'Person1 ruft Person1 und Person1 lacht.');
  assert.equal(masked.locateSpan(0, 'Person1', null, 'Janna'), null);
  assert.equal(masked.locateSpan(0, 'Person1', 'ruft Person1 und', 'Janna'), null);
  // Multi-word quote containing a placeholder alongside a real typo still works.
  const ok = masked.locateSpan(0, 'ruft Person1 und', null, 'fragt Person1 und');
  assert.deepEqual(ok, { ambiguous: false, quote: 'ruft Jana und', start: 5, end: 18, replacement: 'fragt Jana und' });
});

test('resolvePlace preserves per-line surface name forms across scenes and drops hallucinated draft quotes', () => {
  const src = {
    roles: [{ id: 'anna', name: 'Anna', actor: '', microphone: '1', description: '', rev: 1 }],
    scenes: [
      { id: 's1', number: '1', title: 'Am Bahnhof', setting: '', summary: '', status: '', parked: false, draft: '', rev: 1 },
      { id: 's2', number: '2', title: 'Im Garten', setting: '', summary: '', status: '', parked: false, draft: '', rev: 1 },
      { id: 's3', number: '3', title: 'Freie Szene', setting: '', summary: '', status: '', parked: false, draft: 'Anna: Hast du Jana gesehen?', rev: 1 },
    ],
    blocks: [
      { id: 'b1', sceneId: 's1', kind: 'dialogue', roles: ['anna'], text: 'Das ist ein Brief von Jana Beispiel.', microphone: '', rev: 1 },
      { id: 'b2', sceneId: 's2', kind: 'dialogue', roles: ['anna'], text: 'Wo bleibt denn Jana heute?', microphone: '', rev: 1 },
    ],
    notes: [],
    cards: [],
  };
  const job = buildAiJob(src, 'logic', null, ['Jana Beispiel']);
  assert.ok(!job.prompt.includes('Jana'));

  const parsed = job.parse({
    befunde: [
      {
        art: 'faden',
        titel: 'Person1 bleibt offen',
        beschreibung: 'Person1 wird erwähnt, taucht aber nicht auf.',
        stellen: [
          // Structured scene with zeile: null where surface form is "Jana" (NOT canonical "Jana Beispiel")!
          { szene: 'S2', zeile: null, zitat: 'Wo bleibt denn Person1 heute?' },
          // Draft scene where surface form is "Jana" (NOT "Jana Beispiel") -> jump-to-quote matches draft verbatim!
          { szene: 'S3', zeile: null, zitat: 'Hast du Person1 gesehen?' },
        ],
      },
      // Pure hallucination in draft scene -> dropped!
      {
        art: 'widerspruch',
        titel: 'Fantasie-Beleg im Freitext',
        beschreibung: 'Steht gar nicht im Freitext.',
        stellen: [{ szene: 'S3', zeile: null, zitat: 'Der König trägt eine goldene Krone.' }],
      },
    ],
  });

  assert.equal(parsed.findings.length, 1);
  assert.deepEqual(parsed.findings[0].places, [
    { sceneId: 's2', blockId: 'b2', quote: 'Wo bleibt denn Jana heute?' },
    { sceneId: 's3', blockId: null, quote: 'Hast du Jana gesehen?' },
  ]);
  assert.ok(src.scenes[2].draft.includes(parsed.findings[0].places[1].quote));
});

test('B3: matchQuote rejects altered-word and scattered bag-of-words quotes, and slices exact original text for ellipsis quotes', () => {
  const masked = maskSegments([
    'Ich bin der Bäcker vom Dorf.',
    'Mia läuft schnell durch den Wald. Dort ist ein altes Haus und niemand wird krank.',
  ], [], ['Mia']);

  // Single altered word with >=60% word overlap MUST be rejected (never accepted as verified evidence).
  assert.equal(masked.matchQuote(0, 'Ich bin der Mörder vom Dorf.'), null);
  // Scattered words across a long draft MUST be rejected.
  assert.equal(masked.matchQuote(1, 'Mia ist krank'), null);
  // Ellipsis with fewer than 2 words in any part MUST be rejected.
  assert.equal(masked.matchQuote(0, 'Ich … Dorf'), null);
  // Valid ellipsis (>=2 words per part, in order) returns exact original author substring of first part.
  const ok = masked.matchQuote(0, 'Ich bin … vom Dorf');
  assert.deepEqual(ok, { kind: 'overlap', quote: 'Ich bin' });
});
