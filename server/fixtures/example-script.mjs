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

/** Creates the play as `uid`, two editions and a draft beyond them. Does nothing the second time. */
export function seedExampleScript(theater, uid) {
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
  return id;
}
