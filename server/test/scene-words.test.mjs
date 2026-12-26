import test from 'node:test';
import assert from 'node:assert/strict';
import { disguise, fitLines, wordsOf } from '../src/scene-words.mjs';
import { random } from './script-fixture.mjs';

// The promise that putting a scene into lines changes no word (docs/script-editor.md, „Die Wortgarantie“).
// Lines are written down as `['Mia', 'Kalt heute.']` for a speech and `'Mia kommt.'` for a direction.

const roles = ['Mia', 'Tom', 'Schorsch', 'Frau Klein', 'Ensemble 1', 'Ensemble 2'];
const answer = lines => lines.map(x => typeof x === 'string' ? { kind: 'direction', role: null, text: x } : { kind: 'dialogue', role: x[0], text: x[1] });
const short = lines => lines && lines.map(({ kind, role, text }) => { assert.equal(kind, role === null ? 'direction' : 'dialogue'); return role === null ? text : [role, text]; });
/** What becomes of `text` if the model answers with `lines`. */
const fit = (text, lines, known = roles) => short(fitLines(text, wordsOf(text), answer(lines), known));
/** The answer is taken over as it is, or as `want`. */
const takes = (text, lines, want = lines, known) => assert.deepEqual(fit(text, lines, known), want, JSON.stringify(text));
const refuses = (text, lines, known) => assert.equal(fit(text, lines, known), null, `${JSON.stringify(text)} as ${JSON.stringify(lines)}`);

test('the ways people write down who speaks', () => {
  const lines = ['Mia kommt.', ['Mia', 'Kalt heute.'], ['Tom', 'Geht so.']];
  for (const text of [
    'Mia kommt.\nMia: Kalt heute.\nTom: Geht so.', 'Mia kommt.\n\nMIA: Kalt heute.\n\nTOM: Geht so.', 'Mia kommt.\nmi: Kalt heute.\nto: Geht so.', 'Mia kommt.\nM.: Kalt heute.\nT.: Geht so.',
    'Mia kommt.\nMia\nKalt heute.\nTom\nGeht so.', 'Mia kommt.\n\nMIA\nKalt heute.\n\nTOM\n\nGeht so.\n', 'Mia kommt.\nmia:\nKalt heute.\ntom:\nGeht so.',
    'Mia kommt.\nMia - Kalt heute.\nTom - Geht so.', 'Mia kommt.\nMia – Kalt heute.\nTom — Geht so.', 'Mia kommt. Mia - Kalt heute. Tom - Geht so.', 'Mia kommt. Mia: Kalt heute. Tom: Geht so.',
    'Mia kommt.\nMia\tKalt heute.\nTom\tGeht so.', 'Mia kommt.\nMia    Kalt heute.\nTom    Geht so.', 'Mia kommt.\nMIA Kalt heute.\nTOM Geht so.', 'Mia kommt.\nMIA. Kalt heute.\nTOM. Geht so.',
    'Mia kommt.\n- Mia: Kalt heute.\n- Tom: Geht so.', 'Mia kommt.\n**Mia:** Kalt heute.\n**Tom:** Geht so.', 'Mia kommt.\n*Mia*: Kalt heute.\n*Tom*: Geht so.',
    'Mia kommt.\r\nMia: Kalt heute.\r\nTom: Geht so.\r\n', '\n\n  Mia kommt.  \n  Mia:   Kalt heute.  \n\tTom: Geht so.\n\n', 'Mia kommt.\nMia= Kalt heute.\nTom= Geht so.',
  ]) takes(text, lines);
});

test('short names, and names of more than one word', () => {
  takes('sch: Prost.\nmi: Prost.\nfr. klein: Schluss jetzt.\nklein: Raus.', [['Schorsch', 'Prost.'], ['Mia', 'Prost.'], ['Frau Klein', 'Schluss jetzt.'], ['Frau Klein', 'Raus.']]);
  takes('FK: Raus.\nE1: Ohje.\nE2: Ohje.\nEns. 1: Schon wieder.', [['Frau Klein', 'Raus.'], ['Ensemble 1', 'Ohje.'], ['Ensemble 2', 'Ohje.'], ['Ensemble 1', 'Schon wieder.']]);
  takes('bw: Alles aussteigen!\nder Bahnwärter: Endstation.', [['Bahnwärter', 'Alles aussteigen!'], ['Bahnwärter', 'Endstation.']], undefined, ['Bahnwärter']);
  takes('sch - Prost.\nsch - Noch eins.', [['Schorsch', 'Prost.'], ['Schorsch', 'Noch eins.']]);
  // The wrong one of the two, or somebody else altogether.
  refuses('E1: Ohje.', [['Ensemble 2', 'Ohje.']]);
  refuses('E1: Ohje.\nE1: Nein.', [['Ensemble 1', 'Ohje.'], ['Ensemble 2', 'Nein.']]);
  refuses('Tom: Prost.', [['Mia', 'Prost.']]);
  // The text does not say which one, so nobody may decide it.
  refuses('Ensemble: Ohje.', [['Ensemble 1', 'Ohje.']]);
  takes('Ensemble: Ohje.', [['Ensemble', 'Ohje.']]);
  refuses('m: Prost.\nm: Noch eins.', [['Mia', 'Prost.'], ['Marlene', 'Noch eins.']], ['Mia', 'Marlene']);
  // MIA is a role of its own, whatever it could be short for.
  refuses('Mia: Prost.', [['Miranda Albers', 'Prost.']], ['Mia', 'Miranda Albers']);
});

test('names on lines of their own', () => {
  takes('Es regnet.\n\nschorsch\nPasst auf!\nHalt!\n\nfrau klein\nWarum?', ['Es regnet.', ['Schorsch', 'Passt auf!\nHalt!'], ['Frau Klein', 'Warum?']]);
  takes('Mia\n(leise)\nKomm.', [['Mia', '(leise)\nKomm.']]);
  // Nothing written for him yet: then the role is all there is of the line.
  takes('Mia: Und du?\nTom', [['Mia', 'Und du?'], ['Tom', '']]);
  takes('Mia: Und du?\nTom:', [['Mia', 'Und du?'], ['Tom', '']]);
});

test('text without any line breaks', () => {
  takes('Mia sitzt am Fenster. Mia - Es regnet. Tom - Schon wieder? Tom steht auf. Er schließt das Fenster. Mia - Danke.',
    ['Mia sitzt am Fenster.', ['Mia', 'Es regnet.'], ['Tom', 'Schon wieder?'], 'Tom steht auf. Er schließt das Fenster.', ['Mia', 'Danke.']]);
  takes('Mia: Kalt. Tom: Ja. Mia: Sehr.', [['Mia', 'Kalt.'], ['Tom', 'Ja.'], ['Mia', 'Sehr.']]);
  takes('(Mia kommt.) Mia: Kalt. (Tom geht.) Tom: Ja!', ['(Mia kommt.)', ['Mia', 'Kalt.'], '(Tom geht.)', ['Tom', 'Ja!']]);
  // Within one line a speech and what happens then.
  takes('Tom: Bis gleich. Er geht ab.', [['Tom', 'Bis gleich.'], 'Er geht ab.']);
});

test('how something is said stays with the speech', () => {
  takes('MIA (leise): Komm.\nTOM (laut) Nein!\nMia: (flüstert) Doch.\nTom (zu Mia) - Na gut.', [['Mia', '(leise) Komm.'], ['Tom', '(laut) Nein!'], ['Mia', '(flüstert) Doch.'], ['Tom', '(zu Mia) Na gut.']]);
  takes('Mia [leise]: Komm.', [['Mia', '[leise] Komm.']]);
  // The model may have moved the colon; the words are what counts, and they are the ones of the text.
  takes('Mia (leise): Komm.', [['Mia', '(leise): Komm.']], [['Mia', '(leise) Komm.']]);
  takes('Mia leise: Komm.', [['Mia', 'leise: Komm.']]);
  takes('Mia, leise: Komm.', [['Mia', 'leise: Komm.']]);
  takes('Mia, leise: Komm.', [['Mia', ', leise: Komm.']], [['Mia', 'leise: Komm.']]);
  takes('Tom: Wer war es?\nMia, ohne sich umzudrehen: Er, wer sonst?\nTom: Ach.', [['Tom', 'Wer war es?'], ['Mia', 'ohne sich umzudrehen: Er, wer sonst?'], ['Tom', 'Ach.']]);
  // It must not drop it, make a direction of the inside, or of the brackets something else.
  refuses('Mia (leise): Komm.', [['Mia', 'Komm.']]);
  refuses('Mia leise: Komm.', [['Mia', 'Komm.']]);
  refuses('Mia, leise: Komm.', [['Mia', 'Komm.']]);
  // Without the colon she is spoken to, and in the middle of a line, too.
  refuses('Mia, komm her.', [['Mia', 'komm her.']]);
  refuses('Tom: Hör auf. Mia, sag ihm: Es reicht.', [['Tom', 'Hör auf.'], ['Mia', 'sag ihm: Es reicht.']]);
  refuses('Mia, Tom und noch wer: Komm.', [['Mia', 'Tom und noch wer: Komm.']]);
  refuses('Mia: (leise) Komm.', [['Mia', '(flüstert) Komm.']]);
});

test('the signs are those of the author, however the model writes them', () => {
  const text = 'Mia: „Ach …“ – so ist das!\nTom: \'Nein\' ...\nEs klingelt - dreimal.';
  const want = [['Mia', '„Ach …“ – so ist das!'], ['Tom', '\'Nein\' ...'], 'Es klingelt - dreimal.'];
  takes(text, want);
  takes(text, [['Mia', '"Ach..." - so ist das!'], ['Tom', '‚Nein‘ …'], 'Es klingelt – dreimal.'], want);
  takes(text, [['Mia', 'Ach so ist das'], ['Tom', 'Nein'], 'Es klingelt dreimal'], want);
  // Quotes around the whole speech, before and after.
  takes('Mia: „Komm.“\n„Wohin?“, fragt Tom.', [['Mia', 'Komm.'], 'Wohin?, fragt Tom.'], [['Mia', '„Komm.“'], '„Wohin?“, fragt Tom.']);
  takes('„Komm.“ „Wohin?“', ['Komm.', 'Wohin?'], ['„Komm.“', '„Wohin?“']);
  takes('Mia: Nein! … Tom: … Doch.', [['Mia', 'Nein! …'], ['Tom', '… Doch.']]);
  // Speeches that are nothing but signs.
  takes('Mia: Sag was.\nTom: …\nMia: Aha.', [['Mia', 'Sag was.'], ['Tom', '…'], ['Mia', 'Aha.']]);
  takes('Mia: Sag was.\nTom: …\nMia: Aha.', [['Mia', 'Sag was.'], ['Tom', '...'], ['Mia', 'Aha.']], [['Mia', 'Sag was.'], ['Tom', '…'], ['Mia', 'Aha.']]);
  takes('Mia: Sag was.\nTom: ???\nMia: Aha.', [['Mia', 'Sag was.'], ['Tom', ''], ['Mia', 'Aha.']], [['Mia', 'Sag was.'], ['Tom', '???'], ['Mia', 'Aha.']]);
});

test('letters count, however they are encoded', () => {
  takes('Mia: Schöne Größe.'.normalize('NFD'), [['Mia', 'Schöne Größe.']], [['Mia', 'Schöne Größe.'.normalize('NFD')]]);
  takes('Mia: Ge\u00adsund\u200bheit.', [['Mia', 'Gesundheit.']], [['Mia', 'Ge\u00adsund\u200bheit.']]);
  takes('MIA: STRASSE.', [['Mia', 'Straße.']], [['Mia', 'STRASSE.']]);
  takes('Mia: Um 7 Uhr 30.', [['Mia', 'Um 7 Uhr 30.']]);
  refuses('Mia: Um 7 Uhr 30.', [['Mia', 'Um 7 Uhr 31.']]);
  // An umlaut is another letter.
  refuses('Mia: Schon gut.', [['Mia', 'Schön gut.']]);
});

test('the mistakes of the author stay, and nobody corrects them', () => {
  takes('mia: Ich glaub das ich spinne', [['Mia', 'Ich glaub das ich spinne']]);
  refuses('mia: Ich glaub das ich spinne', [['Mia', 'Ich glaub, dass ich spinne.']]);
  refuses('mia: Des is ned nett.', [['Mia', 'Das ist nicht nett.']]);
  refuses('mia: Wir sollten garnciht hier sein.', [['Mia', 'Wir sollten garnicht hier sein.']]);
});

test('a word too few or too many is found wherever it is', () => {
  const text = 'Mia kommt.\nMia: Kalt heute.\nTom: Geht so, geht so.\nEr lacht. Mia lacht auch.';
  for (const lines of [
    ['Mia kommt.', ['Mia', 'Kalt.'], ['Tom', 'Geht so, geht so.'], 'Er lacht. Mia lacht auch.'], ['Mia kommt.', ['Mia', 'Kalt heute.'], ['Tom', 'Geht so.'], 'Er lacht. Mia lacht auch.'],
    ['Mia kommt.', ['Mia', 'Kalt heute.'], 'Er lacht. Mia lacht auch.'], [['Mia', 'Kalt heute.'], ['Tom', 'Geht so, geht so.'], 'Er lacht. Mia lacht auch.'], ['Mia kommt.', ['Mia', 'Kalt heute.'], ['Tom', 'Geht so, geht so.'], 'Er lacht.'], [], ['Mia kommt.'],
    ['Mia kommt herein.', ['Mia', 'Kalt heute.'], ['Tom', 'Geht so, geht so.'], 'Er lacht. Mia lacht auch.'], ['Mia kommt.', ['Mia', 'Kalt heute.'], ['Tom', 'Geht so, geht so.'], 'Er lacht. Mia lacht auch.', 'Vorhang.'], ['Szene 1', 'Mia kommt.', ['Mia', 'Kalt heute.'], ['Tom', 'Geht so, geht so.'], 'Er lacht. Mia lacht auch.'],
    // Another order, and a line said twice.
    ['Mia kommt.', ['Tom', 'Geht so, geht so.'], ['Mia', 'Kalt heute.'], 'Er lacht. Mia lacht auch.'], ['Mia kommt.', ['Mia', 'heute Kalt.'], ['Tom', 'Geht so, geht so.'], 'Er lacht. Mia lacht auch.'], ['Mia kommt.', ['Mia', 'Kalt heute.'], ['Mia', 'Kalt heute.'], ['Tom', 'Geht so, geht so.'], 'Er lacht. Mia lacht auch.'],
  ]) refuses(text, lines);
});

test('a name that is a part of the text is not lost', () => {
  takes('Mia: Tom, Tom! Wo ist Tom?\nTom: Hier.', [['Mia', 'Tom, Tom! Wo ist Tom?'], ['Tom', 'Hier.']]);
  // "Tom" at the beginning of a direction or a speech is no label.
  takes('Mia: Wer war das?\nTom war es nicht.', [['Mia', 'Wer war das?'], 'Tom war es nicht.']);
  refuses('Mia: Wer war das?\nTom war es nicht.', [['Mia', 'Wer war das?'], ['Tom', 'war es nicht.']]);
  refuses('Mia: Komm, Tom. Geh weg.', [['Mia', 'Komm,'], ['Tom', 'Geh weg.']]);
  refuses('Mia: Ich heiße Mia. Und du?', [['Mia', 'Ich heiße'], ['Mia', 'Und du?']]);
  refuses('Tom geht ab.', [['Tom', 'geht ab.']]);
  refuses('Mia: Hallo Tom! Tom, komm her.', [['Mia', 'Hallo Tom!'], ['Tom', 'komm her.']]);
  refuses('Mia und Tom kommen.', [['Mia', 'und Tom kommen.']]);
  refuses('MIA geht ab.\nTOM: Hallo.', [['Mia', 'geht ab.'], ['Tom', 'Hallo.']]);
  // And one the model has left in the text goes to where it belongs.
  takes('Mia: Kalt.\nTom: Ja.', [['Mia', 'Mia: Kalt.'], ['Tom', 'Tom: Ja.']], [['Mia', 'Kalt.'], ['Tom', 'Ja.']]);
});

test('the first word of a speech is not taken for a short name', () => {
  // What a swallowed word could be excused with.
  refuses('Mia: Hallo.\nSo - das war es.', [['Mia', 'Hallo.'], ['Sophie', 'das war es.']], ['Mia', 'Sophie']);
  refuses('Da: ein Schiff!', [['Daniel', 'ein Schiff!']], ['Daniel']);
  refuses('Er wartet. Klein - und doch groß.', ['Er wartet.', ['Frau Klein', 'und doch groß.'], 'Klein ist das Zimmer.']);
  refuses('Mia: Klein\nist es hier. Ganz klein.', [['Mia', ''], ['Frau Klein', 'ist es hier. Ganz klein.']]);
  // Used again and again it is one, and where others are written like that, too.
  takes('dan: Hallo.\nso: Hallo.', [['Daniel', 'Hallo.'], ['Sophie', 'Hallo.']], undefined, ['Sophie', 'Daniel']);
  refuses('dan - Hallo.\nSo - das war es.', [['Daniel', 'Hallo.'], ['Sophie', 'das war es.']], ['Sophie', 'Daniel']);
  // Two words with a dash between them are no name.
  refuses('mar - Ja.', [['Maria', '']], ['Maria']);
  takes('so: Hallo.\nda: Hallo.\nso: Wie geht es?\nda: Gut.', [['Sophie', 'Hallo.'], ['Daniel', 'Hallo.'], ['Sophie', 'Wie geht es?'], ['Daniel', 'Gut.']], undefined, ['Sophie', 'Daniel']);
});

test('no label stays hidden in the middle of a line', () => {
  refuses('Mia: Kalt heute.\nTom: Geht so.', [['Mia', 'Kalt heute.\nTom: Geht so.']]);
  refuses('Mia: Kalt. Tom: Ja. Mia: Sehr.', [['Mia', 'Kalt. Tom: Ja.'], ['Mia', 'Sehr.']]);
  refuses('Mia kommt.\nMia: Kalt heute.', ['Mia kommt.\nMia: Kalt heute.']);
  refuses('Mia\nKalt.\nTom\nJa.\nMia\nSehr.', [['Mia', 'Kalt.\nTom\nJa.'], ['Mia', 'Sehr.']]);
  // A line that begins like one but was meant for somebody else.
  refuses('Mia: Kalt heute.', [['Tom', 'Mia: Kalt heute.']]);
  // A colon behind something else is no label.
  takes('Mia: Eins sag ich dir: Nie wieder. Und noch was: Danke.', [['Mia', 'Eins sag ich dir: Nie wieder. Und noch was: Danke.']]);
});

test('light, sound and the rest keep their word', () => {
  const text = 'LICHT: Blau.\nMia: Kalt.\nTON: Donner\nREGIE: Tom kommt.\nTechnik - Nebel an';
  const want = ['LICHT: Blau.', ['Mia', 'Kalt.'], 'TON: Donner', 'REGIE: Tom kommt.', 'Technik - Nebel an'];
  takes(text, want);
  // Also if the model takes it for a speaker or leaves it out.
  takes(text, [['LICHT', 'Blau.'], ['Mia', 'Kalt.'], ['TON', 'Donner'], ['Regie', 'Tom kommt.'], ['Technik', 'Nebel an']], want);
  takes(text, ['Blau.', ['Mia', 'Kalt.'], 'Donner', 'Tom kommt.', 'Nebel an'], want);
  // Somebody may be called like that.
  takes('Musik: La la.', [['Musik', 'La la.']], undefined, ['Musik']);
});

test('new names are spelled like in the text', () => {
  takes('Es klopft.\nBOTE: Ein Brief!\nDer Bote geht.\nbote: Noch einer!', ['Es klopft.', ['Bote', 'Ein Brief!'], 'Der Bote geht.', ['Bote', 'Noch einer!']], ['Es klopft.', ['BOTE', 'Ein Brief!'], 'Der Bote geht.', ['BOTE', 'Noch einer!']]);
  takes('wache: Halt!\nalte frau: Wer da?', [['wache', 'Halt!'], ['alte frau', 'Wer da?']], [['Wache', 'Halt!'], ['Alte Frau', 'Wer da?']]);
  takes('Alte Frau: Wer da?', [['ALTE FRAU', 'Wer da?']], [['Alte Frau', 'Wer da?']]);
  takes('Der Wirt: Prost!', [['Wirt', 'Prost!']]);
  // One letter off stays what the author has written, for the author to decide.
  takes('Schorch: Prost!\nSchorsch: Prost!', [['Schorsch', 'Prost!'], ['Schorsch', 'Prost!']], [['Schorch', 'Prost!'], ['Schorsch', 'Prost!']]);
  takes('Marie: Hallo!', [['Maria', 'Hallo!']], [['Marie', 'Hallo!']], ['Maria']);
  // Nobody the text or the play knows: the words stay, the invention does not.
  takes('Es klopft. Herein!', ['Es klopft.', ['Butler', 'Herein!']], ['Es klopft.', 'Herein!']);
  // Known ones the model may have found out by itself.
  takes('Tom öffnet. Wer da? Niemand.', ['Tom öffnet.', ['Tom', 'Wer da?'], 'Niemand.']);
  takes('Kalt.', [[null, 'Kalt.']], ['Kalt.']);
});

test('several who speak together', () => {
  const lines = [['Mia & Tom', 'Prost!']];
  for (const text of ['Mia und Tom: Prost!', 'MIA & TOM: Prost!', 'Mia, Tom: Prost!', 'Mia/Tom: Prost!', 'Mia + Tom - Prost!', 'mi u. to: Prost!', 'Mia und Tom\nProst!'])
    for (const role of ['Mia & Tom', 'Mia und Tom', 'Mia, Tom', 'Mia/Tom']) takes(text, [[role, 'Prost!']], lines);
  takes('Mia, Tom und Schorsch: Prost!', [['Mia, Tom und Schorsch', 'Prost!']], [['Mia & Tom & Schorsch', 'Prost!']]);
  refuses('Mia und Tom: Prost!', [['Mia', 'Prost!']]);
  refuses('Mia und Tom: Prost!', [['Tom', 'Prost!']]);
  refuses('Mia: Prost!', [['Mia & Tom', 'Prost!']]);
  refuses('Mia: Prost!', [['Mia', ''], ['Tom', 'Prost!']]);
  refuses('Mia und Tom: Prost!', [['Tom & Mia', 'Prost!']]);
  takes('Ali und Baba: Prost!', [['Ali und Baba', 'Prost!']], [['Ali und Baba', 'Prost!']], ['Ali und Baba']);
});

test('the words of the model are never given back', () => {
  const text = 'mia: „Kalt“ …\nTom geht.', lines = fitLines(text, wordsOf(text), [{ kind: 'dialogue', role: 'mia', text: 'KALT' }, { kind: 'direction', role: 'Tom', text: 'tom GEHT' }], roles);
  assert.deepEqual(lines, [{ kind: 'dialogue', role: 'Mia', text: '„Kalt“ …' }, { kind: 'direction', role: null, text: 'Tom geht.' }]);
  // Whatever else it may say.
  for (const said of ['Ich kann dabei nicht helfen.', '', '…', 'mia', 'Tom', 'Kalt', 'mia: „Kalt“ … Tom geht. mia: „Kalt“ … Tom geht.']) refuses(text, [said]);
});

test('long rows of signs do not hold anybody up', () => {
  const started = performance.now();
  takes(`Mia: Kalt.${'\n'.repeat(1500)}Tom: Ja.`, [['Mia', 'Kalt.'], ['Tom', 'Ja.']]);
  refuses(`Mia: Kalt.${'-'.repeat(20000)}\nTom: Ja.`, [['Mia', 'Kalt.'], ['Tom', 'Ja.']]);
  const many = Array.from({ length: 1500 }, (_, i) => [i % 2 ? 'Mia' : 'Tom', 'Ja ja ja, ja ja.']), text = many.map(([who, said]) => `${who}: ${said}`).join('\n');
  takes(text, many);
  refuses(text, many.slice(1));
  refuses('('.repeat(1900) + 'Mia', ['Mia', ['Tom', '(']]);
  assert.ok(performance.now() - started < 4000);
});

// --- names ---

const hide = (text, people, known = roles) => { const { sent, words } = disguise(text, people, known); return { sent, words }; };

test('real people are hidden, and come back when the lines are cut out', () => {
  const text = 'Mia: Ruf doch Jana an.\nTom: Jana Beispiel? Oder Janas Bruder?\nMia: Ruben Muster-Mann auch.', people = ['Jana Beispiel', 'Ruben Muster-Mann', 'Tom Selten'];
  const { sent, words } = hide(text, people);
  assert.equal(sent, 'Mia: Ruf doch Person1 an.\nTom: Person1? Oder Person1s Bruder?\nMia: Person2 auch.');
  const lines = fitLines(text, words, answer([['Mia', 'Ruf doch Person1 an.'], ['Tom', 'Person1? Oder Person1s Bruder?'], ['Mia', 'Person2 auch.']]), roles);
  assert.deepEqual(short(lines), [['Mia', 'Ruf doch Jana an.'], ['Tom', 'Jana Beispiel? Oder Janas Bruder?'], ['Mia', 'Ruben Muster-Mann auch.']]);
  // Another one in its place, or the name guessed, is a wrong word like any other.
  for (const said of ['Ruf doch Person2 an.', 'Ruf doch Jana an.', 'Ruf doch an.']) assert.equal(fitLines(text, words, answer([['Mia', said], ['Tom', 'Person1? Oder Person1s Bruder?'], ['Mia', 'Person2 auch.']]), roles), null);
});

test('who is hidden: full names always, first names only if they are clear and no role', () => {
  // Two are called Jana, Tom and Klein are in the play.
  assert.equal(hide('Jana, Jana Eins und Jana Zwei. Tom und Tom Drei. Ina Klein.', ['Jana Eins', 'Jana Zwei', 'Tom Drei', 'Ina Klein']).sent, 'Jana, Person1 und Person2. Tom und Person3. Person4.');
  assert.equal(hide('Frau Klein kommt.', ['Frau Klein']).sent, 'Frau Klein kommt.');
  // As a word it is none.
  assert.equal(hide('Rosa mag rosa. Mark zahlt mit einer mark.', ['Rosa Test', 'Mark Test']).sent, 'Person1 mag rosa. Person2 zahlt mit einer mark.');
  assert.equal(hide('JANA lacht. Janas Hut. Janasch bleibt.', ['Jana Test']).sent, 'Person1 lacht. Person1s Hut. Janasch bleibt.');
  // First and last name without the one in between; across lines they are two words.
  assert.equal(hide('Jana Test. Jana Maria Test. Jana\nTest', ['Jana Maria Test']).sent, 'Person1. Person1. Person1\nTest');
  assert.equal(hide('Nichts zu sehen.', ['Jana Test', '', ' ']).sent, 'Nichts zu sehen.');
  assert.equal(hide('Hans-Peter kommt.', ['Hans-Peter Test']).sent, 'Person1 kommt.');
});

test('a stand-in is no word the text or a role has', () => {
  assert.equal(hide('Person1 trifft Jana.', ['Jana Test']).sent, 'Person1 trifft PersonX1.');
  assert.equal(hide('Jana kommt.', ['Jana Test'], ['Person 1']).sent, 'PersonX1 kommt.');
});

test('a member somebody speaks as gets the role back under the real name', () => {
  const text = 'jana: Hallo.\nMia: Hallo Jana.\nJANA: Wie geht es?', { sent, words } = hide(text, ['Jana Test']);
  assert.equal(sent, 'Person1: Hallo.\nMia: Hallo Person1.\nPerson1: Wie geht es?');
  assert.deepEqual(short(fitLines(text, words, answer([['Person1', 'Hallo.'], ['Mia', 'Hallo Person1.'], ['Person1', 'Wie geht es?']]), roles)), [['JANA', 'Hallo.'], ['Mia', 'Hallo Jana.'], ['JANA', 'Wie geht es?']]);
});

// --- whatever comes ---

const speeches = ['Kalt heute.', 'Ach …', '„Nein!“, sagt er.', 'Geht so, geht so.', 'Tom, komm her!', 'Wo ist Mia?', '(leise) Ja.', 'So - das war es.', 'Um 7.', 'Ja.', 'Ja.', 'Eins sag ich dir: Nie wieder.', 'Was?!', 'Hm …', 'Das ist, nun ja, schlecht'];
const actions = ['Mia kommt.', 'Tom geht ab.', '(Es donnert.)', 'Stille. Lange Stille.', 'Schorsch trinkt … und trinkt.', 'LICHT: Blau.', 'Frau Klein lacht.'];
const labels = [(r, s) => `${r}: ${s}`, (r, s) => `${r.toUpperCase()}: ${s}`, (r, s) => `${r} - ${s}`, (r, s) => `${r.toLowerCase()}\n${s}`, (r, s) => `${r}\t${s}`, (r, s) => `**${r}:** ${s}`];
/** An invented scene, its text in one style, and the lines it is made of. */
function scene(any) {
  const style = labels[any(labels.length)], lines = Array.from({ length: 3 + any(10) }, () => any(4) ? [roles[any(roles.length)], speeches[any(speeches.length)]] : actions[any(actions.length)]);
  return { lines, text: lines.map(x => typeof x === 'string' ? x : style(...x)).join(any(2) ? '\n' : '\n\n') };
}
const letters = text => text.replace(/\s+/g, '');

test('whatever the style, the right answer is taken over', () => {
  const any = random(24);
  for (let i = 0; i < 400; i++) { const { lines, text } = scene(any); takes(text, lines); }
});

test('whatever is changed in the answer, no word is lost or added', () => {
  const any = random(7), pick = list => any(list.length);
  let taken = 0, refused = 0;
  for (let i = 0; i < 4000; i++) {
    const { lines, text } = scene(any), said = lines.map(x => typeof x === 'string' ? [null, x] : [...x]);
    for (let k = 0; k <= any(3); k++) {
      const at = pick(said), words = said[at][1].split(' '), w = pick(words);
      [
        () => words.splice(w, 1), () => words.splice(w, 0, words[w]), () => words.splice(w, 0, 'ja'), () => { if (words[w + 1]) [words[w], words[w + 1]] = [words[w + 1], words[w]]; }, () => { words[w] = words[w].slice(1); },
        () => { const other = pick(said); [said[at], said[other]] = [said[other], said[at]]; }, () => { said[at][0] = [...roles, null, 'Butler'][any(roles.length + 2)]; },
        () => { if (said[at + 1]) { words.push(said[at + 1][1]); said.splice(at + 1, 1); } }, () => { said.splice(at, 0, [said[at][0], '']); }, () => { said.splice(at + 1, 0, [said[at][0], words.splice(w).join(' ')]); }, () => { said.splice(at, 1); },
      ][any(11)]();
      if (said[at] && any(2)) said[at][1] = words.join(' '); else for (const x of said) if (x[1].startsWith(words[0]) && words.length > 1 && x === said[at]) x[1] = words.join(' ');
      if (!said.length) said.push([null, 'Ja.']);
    }
    const lines2 = fitLines(text, wordsOf(text), said.map(([role, t]) => ({ kind: role ? 'dialogue' : 'direction', role, text: t })), roles);
    if (!lines2) { refused++; continue; }
    taken++;
    // Everything of the text is there, in its order; what is missing before a speech is who speaks.
    let rest = letters(text);
    for (const { role, text: own } of lines2) {
      const next = letters(own), who = role === null ? '' : letters(role);
      const front = [who, who.toUpperCase(), who.toLowerCase()].flatMap(name => ['', ':', '-', '**', ':**'].flatMap(sign => ['', '**'].map(open => open + name + sign)));
      const found = ['', ...front].filter(x => rest.startsWith(x + next)).sort((a, b) => b.length - a.length)[0];
      assert.notEqual(found, undefined, JSON.stringify([text, said, lines2]));
      rest = rest.slice(found.length + next.length);
    }
    assert.equal(rest, '', JSON.stringify([text, said, lines2]));
  }
  assert.ok(refused > 1500 && taken > 200, `${taken} taken, ${refused} refused`);
});
