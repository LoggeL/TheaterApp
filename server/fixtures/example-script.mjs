// An invented play written in the app, for local work on the script editor (scripts/dev-seed.mjs).
import { createScript, publishScript, saveScriptOps, scriptSource } from '../src/script-source.mjs';

const roles = [
  { id: 'demo-hedwig', name: 'HEDWIG', microphone: '1', description: 'Führt das Café seit vierzig Jahren. Redet mit den Tassen, wenn niemand da ist.' },
  { id: 'demo-ole', name: 'OLE', microphone: '2', description: 'Ihr Enkel. Will alles neu machen und traut sich nicht, es zu sagen.' },
  { id: 'demo-fremde', name: 'DIE FREMDE', microphone: '3', description: '' },
];
// Ids of scenes as the editor gives them: older apps show them as the scene's number.
const scenes = [
  { id: 'HW4K7', number: '1', title: 'Vor dem Öffnen', summary: 'Hedwig zählt den Kuchen, ein Stück fehlt. Ole weicht aus.', setting: 'Café, früher Morgen', status: 'done', lines: [
    ['lighting', '', 'Kaltes Morgenlicht durch das Fenster'], ['direction', '', 'Hedwig steht hinter der Theke und zählt.'], ['dialogue', 'demo-hedwig', 'Neun, zehn, elf. Gestern waren es zwölf.'],
    ['direction', '', 'Ole kommt mit einem Karton herein.'], ['dialogue', 'demo-ole', 'Guten Morgen, Oma. Du bist ja schon da.'], ['dialogue', 'demo-hedwig', 'Ich bin immer schon da. Wo ist das zwölfte Stück?'],
    ['props', '', 'Karton mit neuen Tassen'], ['dialogue', 'demo-ole', 'Vielleicht hat es jemand gebraucht.'], ['audio', '', 'Ladenglocke']] },
  { id: 'BT8N3', number: '2', title: 'Besuch', summary: 'Eine Fremde bestellt genau das, was fehlt.', setting: 'Café, etwas später', status: 'draft', lines: [
    ['direction', '', 'Die Fremde setzt sich ans Fenster.'], ['dialogue', 'demo-fremde', 'Einen Kaffee, bitte. Und das zwölfte Stück.'], ['dialogue', 'demo-hedwig demo-ole', 'Das zwölfte Stück?'],
    ['technical', '', 'Die Uhr über der Tür bleibt stehen.'], ['dialogue', 'demo-fremde', 'Ich habe es vor vierzig Jahren bestellt.']] },
  { id: 'RQ5X9', number: '3', title: 'Die alte Rechnung', summary: 'Hedwig findet den Zettel von damals.', setting: 'Hinterzimmer', status: 'idea', lines: [
    ['direction', '', 'Hedwig öffnet eine Schublade.'], ['dialogue', 'demo-hedwig', 'Ein Stück Apfelkuchen, bezahlt. Nie abgeholt.'], ['dialogue', 'demo-ole', 'Dann bekommt sie es jetzt.'], ['lighting', '', 'Warmes Licht, langsam']] },
];

// The story behind it (docs/story-writer.md): every kind of card, and a sheet left out here and there,
// as it is while somebody is writing.
const cards = [
  { id: 'concept', kind: 'concept', logline: 'Eine Fremde bestellt in einem alten Café das Stück Kuchen, das seit dem Morgen fehlt.', premise: 'Was man jemandem schuldig bleibt, wartet.', theme: 'Schuld, Erinnerung, Loslassen', tone: 'Leise, mit trockenem Witz. Das Seltsame wird von niemandem erklärt.', world: 'Ein Café in einer Kleinstadt, ein einziger Tag im November.', genre: 'Tragikomödie', audience: 'Ab 10 Jahren', minutes: '45',
    text: 'Hedwig führt ihr Café, wie sie es immer geführt hat. Ihr Enkel Ole will es übernehmen und sagt es nicht.\n\nDann kommt eine Frau, die genau das bestellt, was fehlt, und behauptet, sie warte seit vierzig Jahren darauf.' },
  { id: 'figure:demo-hedwig', kind: 'figure', title: 'HEDWIG', role: 'demo-hedwig', weight: 'main', age: 'Anfang 70', job: 'Wirtin', want: 'Dass alles seine Ordnung behält.', need: 'Jemandem das Café anvertrauen.', fear: 'Dass ohne sie niemand mehr kommt.', secret: 'Sie hat die Rechnung von damals nie weggeworfen.', voice: 'Zählt, stellt fest, fragt selten. Kurze Sätze.', arc: 'Von der Wirtin, die alles zählt, zu einer, die etwas verschenkt.', guest: 'Oles echte Oma?' },
  { id: 'figure:demo-ole', kind: 'figure', title: 'OLE', role: 'demo-ole', weight: 'main', age: '24', want: 'Neue Tassen, neue Karte, neues Licht.', fear: 'Seine Großmutter zu verletzen.', secret: 'Er hat das zwölfte Stück gegessen.', voice: 'Weicht aus, redet in Vielleicht.' },
  { id: 'figure:demo-fremde', kind: 'figure', title: 'DIE FREMDE', role: 'demo-fremde', weight: 'side', look: 'Mantel aus einer anderen Zeit, trocken trotz Regen.', voice: 'Höflich und genau, als läse sie vor.' },
  { id: 'demo-lieferant', kind: 'figure', title: 'Der Lieferant', text: 'Bringt jeden Morgen die Eier und weiß alles über alle.', weight: 'small', order: 'i' },
  { id: 'scene:HW4K7', kind: 'scene', scene: 'HW4K7', goal: 'Hedwig will wissen, wo das Stück geblieben ist.', conflict: 'Ole will nicht darüber reden.', outcome: 'Der Verdacht bleibt in der Luft, dann klingelt es.', level: '2' },
  { id: 'scene:BT8N3', kind: 'scene', scene: 'BT8N3', goal: 'Die Fremde will, was ihr zusteht.', conflict: 'Es ist nicht mehr da.', turn: 'Sie hat es vor vierzig Jahren bestellt.', level: '4' },
  { id: 'demo-strang-kuchen', kind: 'strand', title: 'Das fehlende Stück', text: 'Wer hat es genommen, und wem gehört es?', question: 'Bekommt die Fremde ihren Kuchen?', stakes: 'Hedwigs Ruf und ihr Gewissen.', color: 'red', weight: 'main', order: 'i' },
  { id: 'demo-strang-cafe', kind: 'strand', title: 'Wer übernimmt das Café?', color: 'teal', weight: 'side', order: 'j' },
  { id: 'demo-schritt-1', kind: 'beat', strand: 'demo-strang-kuchen', scene: 'HW4K7', title: 'Es sind nur elf', step: 'setup', done: true, order: 'i' },
  { id: 'demo-schritt-2', kind: 'beat', strand: 'demo-strang-cafe', scene: 'HW4K7', title: 'Der Karton mit den neuen Tassen', text: 'Hedwig sieht ihn und sagt nichts.', done: true, order: 'j' },
  { id: 'demo-schritt-3', kind: 'beat', strand: 'demo-strang-kuchen', scene: 'BT8N3', title: 'Die Fremde bestellt', step: 'turn', done: true, order: 'k' },
  { id: 'demo-schritt-4', kind: 'beat', strand: 'demo-strang-kuchen', scene: 'RQ5X9', title: 'Bezahlt und nie abgeholt', step: 'climax', order: 'l' },
  { id: 'demo-schritt-5', kind: 'beat', strand: 'demo-strang-cafe', title: 'Hedwig gibt Ole den Schlüssel', step: 'end', order: 'm' },
  { id: 'demo-akt-1', kind: 'act', title: 'Ein Stück fehlt', scene: 'HW4K7' },
  { id: 'demo-akt-2', kind: 'act', title: 'Die Rechnung', scene: 'RQ5X9' },
  { id: 'demo-beziehung-1', kind: 'relation', title: 'Großmutter und Enkel', text: 'Sie hält ihn für zu jung.', back: 'Er wartet, dass sie ihn fragt.', color: 'amber', links: ['role:demo-hedwig', 'role:demo-ole'], order: 'i' },
  { id: 'demo-ereignis-1', kind: 'event', title: 'Die Fremde bestellt und kommt nicht wieder', when: 'Vor vierzig Jahren', links: ['role:demo-fremde', 'role:demo-hedwig'], order: 'i' },
  { id: 'demo-ereignis-2', kind: 'event', title: 'Ole isst das zwölfte Stück', when: 'In der Nacht davor', links: ['role:demo-ole'], order: 'j' },
  { id: 'demo-ereignis-3', kind: 'event', title: 'Die Fremde sitzt am Fenster', when: 'Am Vormittag', scene: 'BT8N3', order: 'k' },
  { id: 'demo-seite-1', kind: 'page', title: 'Ist sie ein Geist?', text: 'Lieber nie beantworten. Aber wir müssen es wissen, sonst spielt es niemand.', state: 'question', links: ['role:demo-fremde', 'scene:BT8N3'], order: 'i' },
  { id: 'demo-seite-2', kind: 'page', title: 'Sätze für Hedwig', text: 'Wer zählt, der bleibt.\nKuchen fragt nicht, für wen er ist.', folder: 'Dialogschnipsel', pinned: true, links: ['role:demo-hedwig'], order: 'j' },
  { id: 'demo-seite-3', kind: 'page', title: 'Was kostete Apfelkuchen vor vierzig Jahren?', folder: 'Recherche', state: 'task', order: 'k' },
];

/** Creates the play as `uid`, two editions and a draft beyond them. Does nothing the second time. */
export function seedExampleScript(theater, uid) {
  const account = theater.store.account(uid);
  // The story of it belongs to somebody, and that is an author.
  if (!account.permissions?.includes('author')) theater.store.saveAccount({ ...account, permissions: [...account.permissions ?? [], 'author'].sort() });
  const { id } = createScript(theater, uid, { title: 'Das zwölfte Stück', subtitle: 'Ein Café, drei Szenen', requestId: 'example-script' });
  if (scriptSource(theater, uid, id).source.seq > 0) return id;
  let n = 0;
  const save = ops => { const { seq, rejected } = saveScriptOps(theater, uid, id, { batchId: `example-${++n}`, base: n - 1, ops }); if (rejected.length) throw new Error(`Beispielstück: ${rejected[0].reason}`); return seq; };
  const seq = save([...roles.map(role => ({ op: 'role.insert', ...role })), ...scenes.flatMap(({ lines, ...scene }, i) => [
    { op: 'scene.insert', after: scenes[i - 1]?.id ?? null, ...scene },
    ...lines.map(([kind, speakers, text], k) => ({ op: 'block.insert', id: `${scene.id}-${k + 1}`, sceneId: scene.id, after: k ? `${scene.id}-${k}` : null, kind, roles: speakers.split(' ').filter(Boolean), text })),
  ])]);
  publishScript(theater, uid, id, { seq, note: 'Erste Fassung' });
  publishScript(theater, uid, id, { seq: save([{ op: 'block.update', id: 'HW4K7-8', rev: 1, set: { text: 'Vielleicht hat es jemand dringend gebraucht.' } }]), note: 'Ole deutlicher' });
  save([
    { op: 'block.insert', id: 'RQ5X9-5', sceneId: 'RQ5X9', after: 'RQ5X9-3', kind: 'dialogue', roles: ['demo-hedwig'], text: 'Mit Sahne. Das steht hier auch.' },
    { op: 'scene.insert', id: 'MZ6P2', after: 'RQ5X9', parked: true, title: 'Der Bürgermeister', summary: 'Gestrichen, weil die Szene die Fremde vorwegnimmt.', status: 'draft' },
    { op: 'block.insert', id: 'MZ6P2-1', sceneId: 'MZ6P2', after: null, kind: 'dialogue', roles: [], text: 'Im Namen der Gemeinde: ein Stück für mich, bitte.' },
    { op: 'note.insert', id: 'demo-notiz-1', on: 'block', target: 'BT8N3-3', text: 'Wirklich gemeinsam oder besser nacheinander?' },
    { op: 'note.insert', id: 'demo-notiz-2', on: 'scene', target: 'RQ5X9', text: 'Braucht noch einen Grund, warum Hedwig den Zettel aufgehoben hat.' },
  ]);
  save(cards.map(card => ({ op: 'card.insert', ...card })));
  return id;
}
