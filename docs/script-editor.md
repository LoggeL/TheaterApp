# Drehbuch-Editor

Die Theater-App ist die Quelle der Drehbücher. Geschrieben wird im Editor der App, nicht mehr in der Google-Tabelle. Dieses Dokument legt Datenmodell, Schnittstellen und Bedienung fest. Was neben dem Text entsteht (Stoff, Figuren, Stränge, Aufbau, Zeitleiste, Notizbuch), beschreibt [story-writer.md](story-writer.md).

## Grundsätze

- **Zwei Fassungen je Stück.** Die *Arbeitsfassung* bearbeiten alle mit dem Recht `script` gemeinsam, die eines Autors nur er. Die *veröffentlichte Fassung* liest das Ensemble. „Veröffentlichen“ macht die Arbeitsfassung zur neuen Ausgabe.
- **Kleine Änderungen ohne Veröffentlichen.** Wer im Leser eine Zeile ändert oder einen Cue einträgt, ändert beide Fassungen in einem Schritt, ohne den übrigen Entwurf mit zu veröffentlichen. Andere Leser holen das beim nächsten Abgleich, offene spätestens nach 45 Sekunden.
- **Neue Stücke sind Entwürfe** und nur mit dem Recht `script` sichtbar, bis sie zum ersten Mal veröffentlicht werden. Legt ihn ein Autor an, sieht ihn nur er. Dasselbe gilt für ein Drehbuch, das ein Autor zu einer vorhandenen Produktion beginnt; die Produktion selbst sehen weiter alle ([story-writer.md](story-writer.md), „Wer was sieht“). Einzelne Szenen daraus kann er Reviewern oder dem ganzen Ensemble zu lesen geben (ebenda, „Szenen freigeben“).
- **Feste IDs.** Zeilen, Szenen und Rollen behalten ihre ID, egal wie sich Text, Name, Nummer oder Platz ändern. Notizen, Lesezeichen, Kommentare, Besetzung und Terminszenen hängen daran.
- **Nichts geht verloren.** Jede Änderung steht im Verlauf, jede Ausgabe lässt sich wiederherstellen, ungespeicherte Eingaben überleben Verbindungsabbruch und Neustart. Endgültig löschen lässt sich nur ein Entwurf, den nie jemand veröffentlicht hat.

## Rechte

`script` („Drehbuch bearbeiten“) gilt für alle Stücke: schreiben, Cues eintragen, neue Stücke anlegen, ein Drehbuch zu einer vorhandenen Produktion beginnen, veröffentlichen, Ausgaben wiederherstellen. Admins haben es immer. Einen Entwurf löschen dürfen Admins und wer ihn angelegt hat; einen privaten nur, wem er gehört. Nur Admins übernehmen Stücke aus dem alten Skriptdienst. Feature-Flag des Servers: `scriptEditor`.

`cues` („Technik“) gilt nur für die Cues der veröffentlichten Fassung, im Leser und in der Cue-Liste. `script` schließt es ein. Feature-Flag: `cueEditing`.

**Private Arbeitsfassung.** Was ein Autor beginnt, ist privat und bleibt es auch nach der ersten Ausgabe ([story-writer.md](story-writer.md), „Wer was sieht“). Alle Wege unten gibt es dann nur für ihn. Alle anderen mit dem Recht `script`, auch Admins und Reviewer, bekommen bei einem veröffentlichten Stück überall dieselbe Antwort, `404 private_script`, egal was sie senden. Nur Cues der Ausgabe können sie ändern, wie die Technik (unten, „Nur Cues“). Dass es ein `404` ist, hat einen Grund: Auch ältere Apps verwerfen dann ihre Kopie und bieten Ungesendetes zum Kopieren an. Öffnen lässt sie sich nicht; nur ein Admin kann ein Stück ohne seinen Autor weiterführen (`reopen`). Ob sie privat ist, steht in `script_copies`, nicht in der Produktion.

## Datenmodell der Quelle

```json
{
  "productionId": "winterstueck2027",
  "seq": 128,
  "roles":  [{ "id": "ROMEO", "name": "ROMEO", "actor": "", "microphone": "1", "description": "", "rev": 1 }],
  "scenes": [{ "id": "1", "number": "1", "title": "Auf dem Marktplatz", "summary": "", "setting": "", "status": "", "parked": false, "draft": "", "rev": 1 }],
  "blocks": [{ "id": "…", "sceneId": "1", "kind": "dialogue", "roles": ["ROMEO"], "text": "…", "microphone": "", "rev": 3 }],
  "notes":  [{ "id": "…", "on": "block", "target": "…", "text": "Pointe schärfen", "done": false, "by": { "id": 7, "name": "…" }, "at": "…", "rev": 1 }]
}
```

- `kind`: `dialogue`, `direction`, `technical`, `lighting`, `audio`, `props`, `microphone`. Nur `dialogue` hat Rollen; mehrere sprechen gemeinsam. In der Arbeitsfassung darf die Rolle noch fehlen, weil eine neue Zeile gespeichert wird, bevor sie gewählt ist. Veröffentlichen und `live` verlangen mindestens eine.
- `scenes` steht in Spielreihenfolge, `blocks` ebenso. Die Blöcke einer Szene stehen zusammen.
- `number` ist frei („10.5“). In einem Entwurf nummeriert der Editor selbst fortlaufend. Nach der ersten Veröffentlichung bleiben Nummern stehen, eine neue Szene zwischen 10 und 11 heißt 10.5; „Neu nummerieren“ ist eine eigene Aktion.
- `seq` steigt mit jedem angenommenen Paket, `rev` mit jeder Änderung des einzelnen Eintrags.
- Der Server darf weitere Felder führen (z. B. die ursprüngliche Sprecherangabe aus der Tabelle). Der Client reicht unbekannte Felder unverändert durch und wertet sie nicht aus.
- **Nur für Schreibende**, nie im veröffentlichten Dokument: `roles[].description` (Figurennotiz), `scenes[].summary` (Inhalt), `setting` (Ort und Zeit), `status` (leer, `idea`, `draft`, `done`), `draft` (freier Text, siehe „Frei schreiben und gliedern“) und alle `notes`. Eine Notiz hängt an einer Zeile, Szene oder Rolle (`on`: `block`, `scene`, `role`). `by` und `at` setzt der Server.
- `parked: true` legt eine Szene in die **Ablage**: Sie steht am Ende, hat keine Nummer, zählt nicht mit und wird nicht veröffentlicht. So bleiben gestrichene Szenen und lose Zeilen erhalten. Rollen, die nur dort sprechen, fehlen mit der Veröffentlichung auch in der Rollenliste des Ensembles, weil ihr Name etwas verraten könnte; besetzte Rollen und solche ganz ohne Zeilen stehen weiter darin. Darüber entscheidet nur das Veröffentlichen: Was später in der Ablage dazukommt oder wegfällt, eine andere Besetzung und `live`-Änderungen nehmen keine Rolle von der Liste. Auf die Liste kommt zwischendurch nur, wer durch eine `live`-Änderung spricht.
- Fehlen diese Felder oder `notes`, gelten sie als leer.
- Automatische Mikrofon-Cues stehen nicht in der Quelle. Sie entstehen beim Veröffentlichen nach demselben Verfahren wie im alten Skriptdienst und behalten ihre ID, solange sie dieselben Rollen in derselben Szene betreffen. Anders als dort zählt gemeinsam gesprochener Text für jede Rolle einzeln („HEDWIG, MIRA“ statt „HEDWIG, MIRA, HEDWIG & MIRA“); eine an so einer Zeile eingetragene Mikrofonnummer gehört niemandem allein und steht nicht im Cue. Ein übernommenes Stück behält die Cues der Tabelle samt IDs, auch über `live`-Änderungen hinweg, und bekommt die neue Zählung mit seiner nächsten Ausgabe. Auch dann behalten die Cues ihre IDs. Entfallen kann nur einer, dessen Personen danach in einem anderen Cue derselben Art und Szene stehen, meist der für „HEDWIG & MIRA“ allein. Das Verfahren sucht den Rollennamen in den Regieanweisungen: Heißt eine Rolle anders, müssen auch Anweisungen wie „Bruno geht ab“ den neuen Namen nennen, sonst rückt ihr AUS ans Szenenende. Die Mikrofonnummer einer Rolle (`roles[].microphone`) wirkt nicht auf diese Cues.
- **Grenzen:** 10.000 Zeilen, 500 Szenen, 500 Rollen, 5.000 Notizen; 20.000 Zeichen je Zeile, 60.000 im freien Text einer Szene, 5.000 je Notiz, Inhalt oder Figurennotiz. Ein Paket fasst 10.000 Ops und 8 MB.
- **IDs:** 1 bis 200 Zeichen, nicht mit `__` am Anfang. Zeilen-IDs bestehen aus Buchstaben, Ziffern und `_ . : -`, beginnen mit Buchstabe oder Ziffer und nicht mit `cue-a-` oder `scene-` (die vergibt das veröffentlichte Dokument selbst). Eine Szene darf nicht `0` heißen.

## Änderungen (Ops)

| Op | Felder |
| --- | --- |
| `block.insert` | `id`, `sceneId`, `after` (Block-ID oder `null` = Szenenanfang), `kind`, `roles`, `text`, `microphone` |
| `block.update` | `id`, `rev`, `set` mit den geänderten Feldern (`text`, `kind`, `roles`, `microphone`) |
| `block.move` | `ids`, `sceneId`, `after` |
| `block.delete` | `ids` |
| `scene.insert` | `id`, `after` (Szenen-ID oder `null` = Anfang), `number`, `title`, `summary`, `setting`, `status`, `parked`, `draft` |
| `scene.update` | `id`, `rev`, `set` (`number`, `title`, `summary`, `setting`, `status`, `parked`, `draft`) |
| `scene.move` | `id`, `after` (nimmt ihre Blöcke mit) |
| `scene.delete` | `id` (samt Blöcken) |
| `scene.renumber` | keine; vergibt 1…n |
| `role.insert` | `id`, `name`, `actor`, `microphone`, `description` |
| `role.update` | `id`, `rev`, `set` (`name`, `actor`, `microphone`, `description`) |
| `role.merge` | `from`, `into` (Zeilen und Besetzung wandern) |
| `role.delete` | `id`, nur ohne Zeilen |
| `note.insert` | `id`, `on`, `target`, `text` |
| `note.update` | `id`, `rev`, `set` (`text`, `done`) |
| `note.delete` | `id` |

Wird das Ziel einer Notiz gelöscht, bleibt die Notiz stehen und gilt als „ohne Stelle“.

Jede Op nennt ihren Namen im Feld `op`, etwa `{ "op": "block.delete", "ids": ["…"] }`. Ein `*.insert` darf weitere Felder tragen, der Server übergeht sie; ein `*.update` mit unbekanntem Feld lehnt er ab.

IDs neuer Einträge vergibt der Client, damit offline geschrieben werden kann: UUIDs für Zeilen, Rollen und Notizen, für Szenen eine kurze Form.

**Szenen-IDs** sieht man: Die App bis 0.18.1 kennt `number` nicht und schreibt die ID an ihre Stelle, im Leser über jede Szene („SZENE …“) und in der Szenenplanung („Szene … · Titel“). Eine neue Szene heißt deshalb nicht nach einer UUID, sondern mit fünf Zeichen wie `K7M4X`:

- ein Buchstabe aus `BCDFGHJKMNPQRSTVWXZ`, dann vier Zeichen aus diesen Buchstaben und `23456789`, zufällig gewählt. Ohne Vokale entstehen keine Wörter, und eine ID mit Buchstaben vorn hält die alte App nicht für eine Szenennummer.
- Der Client würfelt neu, solange eine Szene der Arbeitsfassung so heißt. Dass zwei Leute gleichzeitig dieselbe ziehen, ist bei 10 Millionen Möglichkeiten nicht zu erwarten; der Server lehnte die zweite mit `exists` ab.
- Die Nummer gehört nicht in die ID. Beim Umsortieren ändert sie sich, die ID bleibt.

Der Server nimmt weiter jede gültige ID an. Bei übernommenen Szenen ist die ID die Nummer aus der Tabelle: Nach „Neu nummerieren“ zeigt die alte App dort die frühere Nummer. Ein `*.insert` mit der ID eines gelöschten Eintrags ist erlaubt, auch im selben Paket (Rückgängig nach dem Löschen); der Server stellt dabei dessen zusätzliche Felder wieder her. Neuerer Text, den das Paket nicht kannte, geht dabei nicht verloren (siehe „Gelöscht und zurückgeholt“).

**Konflikte:** Der Server wendet ein Paket der Reihe nach an. Ein `*.update` mit alter `rev` gilt trotzdem, wenn seither nur andere Felder geändert wurden; bei demselben Feld wird die Op abgelehnt (`conflict`, mit aktuellem Eintrag). Mehrere Updates eines Eintrags im selben Paket dürfen dieselbe `rev` tragen, solange sie verschiedene Felder ändern. Ops auf Gelöschtes werden abgelehnt (`missing`). Fehlt nur der Anker `after`, landet der Block am nächstliegenden noch vorhandenen Platz seiner Szene. Abgelehnte Ops halten das übrige Paket nicht auf. Ungültige Pakete (falsches Format, zu groß) lehnt der Server ganz ab.

| `reason` | Bedeutung |
| --- | --- |
| `conflict` | Dasselbe Feld wurde seit `rev` geändert; `current` ist der jetzige Eintrag |
| `missing` | Eintrag, Zielszene oder alle gewählten Rollen gibt es nicht mehr |
| `exists` | `*.insert` mit der ID eines vorhandenen Eintrags, der anders aussieht. Sieht er gleich aus, gilt die Op als erledigt |
| `duplicate` | Der Rollenname ist vergeben (Groß- und Kleinschreibung zählt nicht, auch nicht gegen die ID einer anderen Rolle); `current` ist bei `role.insert` die vorhandene Rolle, bei `role.update` die unveränderte eigene. Zeilen, die danach die ID der nicht angelegten Rolle nennen, bekommen die vorhandene |
| `used` | `role.delete`, obwohl die Rolle Zeilen hat |
| `invalid` | Wert zu lang, nicht vorgesehen oder unbekanntes Feld |
| `missing_role` | Nur bei `live`: Sprechtext ohne Rolle |

`rev` steigt auch bei jedem Eintrag, den `scene.renumber` oder `role.merge` ändert. Wird eine Szene geparkt oder zurückgeholt, folgt in `batches` auf das `scene.update` ein `scene.move` mit ihrem neuen Platz; `role.merge` kann ein `role.update` nach sich ziehen. Der Client wendet einfach alle Ops der Reihe nach an.

## Schnittstelle

Alle Wege verlangen das Recht `script`, sofern nichts anderes steht. Mit `cues` geht nur `ops` mit `live: true` („Nur Cues“).

| Weg | Zweck |
| --- | --- |
| `POST /scripts` `{ title, subtitle, requestId }` | Neues Stück als Entwurf; liefert `{ id }`. Die App fragt nur nach dem Titel und lässt `subtitle` weg. Wiederholung mit gleicher `requestId` legt nichts doppelt an. |
| `POST /productions/:id/script/start` | Leeres Drehbuch für eine vorhandene Produktion ohne Drehbuch; liefert `{ id }`. Gibt es schon eins in der App, ändert der Aufruf nichts. `409 legacy_script`, wenn das Stück noch aus dem alten Dienst kommt, `409 secret_script`, wenn jemand anderes dort ein privates begonnen hat |
| `PUT /productions/:id/script/title` `{ title, version }` | Ändert den Titel eines nie veröffentlichten neuen Stücks; liefert `{ version }`, die neue `version` der Produktion. Nur wem es gehört (`scriptMine`), auch Admins sonst nicht (`403`; bei privaten `404` wie bei einem, das es nicht gibt). `409 version_conflict`, wenn die Produktion inzwischen eine andere `version` hat, `409 not_a_draft` nach der ersten Ausgabe und bei einer Produktion, die es vor dem Drehbuch gab: Dort ändern ihn Admins mit `production.save`. Derselbe Titel noch einmal ändert nichts. Wie laufendes Schreiben steht es nicht im Änderungsprotokoll |
| `DELETE /productions/:id/script/draft` `{ seq }` | Löscht einen nie veröffentlichten Entwurf endgültig, `{ ok: true }`. Nur Admins und wer ihn angelegt hat, einen privaten nur, wem er gehört (sonst `403`), siehe `canDelete` in `source`. `409 version_conflict`, wenn `seq` nicht aktuell ist, `409 already_published` nach der ersten Ausgabe. Eine Wiederholung nach geglücktem Löschen meldet `404` |
| `GET /productions/:id/script/source` | `{ source, status, canDelete, published, editors }`; `status` ist `draft` oder `published`, `published` ist `null` oder `{ edition, seq, at, by, note }` (bei Teilausgaben zusätzlich `partial: true, sceneIds: [...]` und `seq: 0`), `canDelete` sagt, ob das eigene Konto diesen Entwurf löschen darf. Der Besitzer einer Story bekommt dazu `remarks`, siehe [story-writer.md](story-writer.md#schnittstelle), sowie `structure` (Gliedern) und `ai` (KI-Hilfe): ob der Dienst gerade erreichbar ist |
| `POST /productions/:id/script/ops` `{ batchId, base, ops, live }` | Paket anwenden. Antwort `{ seq, batches, rejected: [{ index, reason, current }], published }`; `batches` sind alle Pakete nach `base`, auch das eigene; ein kleineres `base` als der eigene Stand ist erlaubt. Reicht der Verlauf nicht bis `base`, steht `reset: true` dabei und `batches` ist leer: Das Paket ist gespeichert, der Client lädt die Quelle neu. Wiederholung mit gleicher `batchId` liefert dasselbe Ergebnis; mit anderem Inhalt `409 request_reused`. `live: true` (aus dem Leser, nur `block.insert`, `block.update` und `block.delete`, sonst `400`) ändert zusätzlich die veröffentlichte Fassung. |
| `GET /productions/:id/script/changes?since=<seq>&editing=<blockId>` | `{ seq, batches, editors, published }` oder `{ reset: true, … }`, wenn der Verlauf nicht so weit reicht. Meldet nebenbei, wo man gerade schreibt. Mit `remarks`, `structure` und `ai` wie `source` |
| `POST /productions/:id/script/structure` `{ sceneId, text }` | Freien Text gliedern lassen, nur für den Besitzer der Story; liefert `{ job, state: "waiting" }`. Siehe „Frei schreiben und gliedern“ |
| `GET /productions/:id/script/structure/:job` | Wie weit der Lauf ist und am Ende die Zeilen; `DELETE` bricht ihn ab, `{ ok: true }` |
| `GET /productions/:id/script/ai` | Übersicht der KI-Hilfe, nur für den Besitzer der Story: `{ available, active, runs }`. Siehe „KI-Hilfe auf Abruf“ |
| `GET /productions/:id/script/ai/last?action=<action>&sceneId=<sceneId>` | Gespeichertes letztes Ergebnis einer KI-Aktion (`sceneId` nur bei `proofread`), sonst `404 not_found` |
| `POST /productions/:id/script/ai` `{ action, sceneId, seq }` | Startet eine der fünf KI-Aktionen auf der Arbeitsfassung, nur für den Besitzer der Story; liefert `{ job, state, action, sceneId, startedAt }`. `409 version_conflict`, wenn `seq` nicht aktuell ist |
| `GET /productions/:id/script/ai/jobs/:job` | Stand eines KI-Laufs (`waiting`, `running`, `done` mit `result`, `failed` mit `reason`); `DELETE` bricht ihn ab, `{ ok: true }` |
| `POST /productions/:id/script/publish` `{ seq, note }` | Neue Ausgabe; `409 version_conflict`, wenn `seq` nicht aktuell ist, `409 missing_role` mit den Zeilen in `blocks`, `400 empty_script` ohne Szene. Liefert `{ edition, revision }`; ohne Änderung seit der letzten Ausgabe deren Werte (eine Teilausgabe, die inzwischen der ganzen Arbeitsfassung entspricht, wird dabei ohne neue Nummer zur vollständigen Ausgabe). Notiz bis 500 Zeichen. |
| `POST /productions/:id/script/publishscenes` `{ seq, note, sceneIds }` | Teilausgabe einzelner Szenen (Feature-Flag `partialPublish`). `sceneIds` nennt die Szenen, die aus der Arbeitsfassung übernommen werden; bereits veröffentlichte, aber nicht gewählte Szenen bleiben auf dem Stand der letzten Ausgabe (mit aktuellen Rollennamen und Zusammenführungen), noch nie veröffentlichte Szenen bleiben unsichtbar, abgelegte oder gelöschte entfallen. `400 unknown_scene`, `parked_scene`, `split_scene` (geteilte Übernahmeszenen nur zusammen), `empty_script`; `409 missing_role` prüft nur die gewählten Szenen. Entspricht das Ergebnis am Ende allen gespielten Szenen der Arbeitsfassung, entsteht automatisch eine vollständige Ausgabe (`{ edition, revision }`); sonst liefert der Aufruf `{ edition, revision, partial: true, sceneIds }`. |
| `GET /productions/:id/script/editions` | `{ editions: [{ edition, seq, at, by, note, scenes, blocks, partial?, sceneIds? }], backups: [{ backup, at, by, scenes, blocks }] }`, neueste zuerst. `backups` sind durch Wiederherstellen ersetzte Arbeitsfassungen. `sealed: true` steht an denen, die beim Weiterführen ohne den Autor beiseitegelegt wurden; nur er bekommt sie |
| `POST /productions/:id/script/reopen` (Admin) | Führt ein veröffentlichtes Stück weiter, dessen Autor nicht mehr da ist (`scriptLeft`): neue, offene Arbeitsfassung ab der letzten Ausgabe, `{ ok: true }`. Eine Teilausgabe verliert dabei ihre Teilmarkierung. Ist sie schon offen, ändert der Aufruf nichts. `404 private_script`, solange der Autor selbst daran arbeiten kann |
| `GET /productions/:id/script/editions/:n` | `{ source }` dieser Ausgabe, ohne Notizen; `…/script/backups/:n` ebenso für eine Sicherung |
| `POST /productions/:id/script/restore` `{ edition, seq }` | Ausgabe in die Arbeitsfassung holen; die bisherige Arbeitsfassung bleibt als Sicherung im Verlauf (die letzten 20). `{ backup, seq }` holt eine Sicherung zurück. Antwort wie `GET …/source`, `409 version_conflict` wie beim Veröffentlichen. Notizen und die Ablage der Arbeitsfassung bleiben, eine beiseitegelegte Sicherung bringt ihre Notizen mit. Beim Zurückholen einer Teilausgabe bleiben auch unveröffentlichte Szenen, deren Rollen und Szenen-Freigaben erhalten. Zum freien Text siehe „Frei schreiben und gliedern“; andere Geräte bekommen `reset` |
| `POST /productions/:id/script/takeover` (Admin) | Einmalige Übernahme aus dem alten Skriptdienst, danach ist kein Import mehr möglich. Antwort und Fehler siehe unten |

`published` sagt in jeder Antwort, wie weit die Ausgabe ist: Ist `published.seq` gleich `seq`, gibt es nichts zu veröffentlichen. Bei einer Teilausgabe ist `published.seq` immer `0` (`partial: true`), sodass unveröffentlichte Szenen für den Autor sichtbar offen bleiben und ältere Clients „Veröffentlichen“ weiter anbieten. Änderungen, die niemanden im Ensemble betreffen (Notizen, Ablage, Inhalt, Stand, freier Text), und `live`-Änderungen lassen beide gleich, wenn sie es vorher waren (bei einer Teilausgabe behalten `live`-Änderungen die Szenennummern und `partial: true`). Eine `live`-Änderung, nach der die Zeile in der Arbeitsfassung anders oder in der Ablage steht, tut das nicht.

Gleich heißt: Dieselbe Arbeitsfassung noch einmal zu veröffentlichen, änderte für das Ensemble nichts, weder Zeilen noch Szenen, Cues oder deren IDs. Zwei Ausnahmen sind gewollt und enden mit der nächsten Ausgabe: die Mikrofon-Cues der ersten Ausgabe eines übernommenen Stücks und die Rollen der Rollenliste, die im gespielten Stück nicht sprechen (siehe oben zur Ablage). Der Test „whatever is changed in whatever order…“ prüft genau das.

Stücke ohne Drehbuch in der App beantworten diese Wege mit `409 legacy_script` (kommt noch aus dem alten Dienst), `404 no_script` (hat keins, `start` legt es an, oder eins, das für das eigene Konto privat und noch nicht veröffentlicht ist), `404 private_script` (veröffentlicht, die Arbeitsfassung ist privat) oder `404` (Produktion gibt es nicht). Ohne das Recht antwortet jeder Weg mit `403`, bevor er etwas über das Stück oder das Paket sagt.

**`live`** verlangt eine veröffentlichte Ausgabe (`409 not_published`). Die Ausgabe behält ihre Nummer, bekommt aber eine neue `revision`. Das Ensemble bekommt dabei nur zu sehen, was jemand im Leser gesehen und ausdrücklich geändert hat, nie etwas aus dem übrigen Entwurf:

- **Ändern:** In beiden Fassungen ändern sich nur die gesendeten Felder. Weicht die Art im Entwurf ab, bleibt sie in der Ausgabe, wie sie ist; wer die ganze Zeile durchsetzen will, sendet `kind` mit. Für `rev` und `conflict` zählt die Arbeitsfassung, `missing_role` gilt, wenn die Zeile in einer der beiden Fassungen ohne Rolle dastünde.
- **Einfügen:** `block.insert` nimmt hier statt `after` auch `before` (Zeilen-ID). Die neue Zeile steht in jeder Fassung direkt neben der genannten, auch wenn die an verschiedenen Stellen steht.
- **Löschen und Rückgängig:** Ein `block.insert` mit der ID einer im Leser gelöschten Zeile stellt in jeder Fassung deren eigene Zeile wieder her, Text, Art, Rollen und Platz, egal was die Op sonst sendet. Der Client sendet, was im Leser stand. Gibt es die Szene nicht mehr, kommt `missing`, gibt es keine ihrer Rollen mehr, `missing_role`; der Leser sagt dann, dass die Zeile gelöscht bleibt.
- Zeilen und Szenen, die in der Ausgabe fehlen (nur im Entwurf oder dort in der Ablage), gelten als `missing`.

**Nur Cues.** So wirkt `live` für alle, die an die Arbeitsfassung nicht herankommen: Konten, die nur `cues` haben, und bei privaten Arbeitsfassungen alle mit `script` außer dem Autor, auch Admins und Reviewer.

- **Erlaubt** sind Cues ohne Rollen, von einer Art in eine andere, aber nie zu oder aus Sprechtext und Regieanweisung. Sonst wird das ganze Paket abgelehnt, `403 only_cues`, mit dem Recht `script` wie überall `404 private_script`. Zeilen einer unbekannten Kategorie aus der alten Tabelle zählen als Text.
- **Allein die Ausgabe entscheidet**, und nur sie steht in der Antwort: `{ rejected }`, ohne `seq`, `batches` und `published`, `current` ohne `rev`. `base` und `rev` haben keine Bedeutung. Dafür sagt `block.update` mit `was: { text, kind, … }`, was vorher dastand; steht in der Ausgabe inzwischen etwas anderes, kommt `conflict` mit der Zeile aus der Ausgabe.
- **Entwürfe gibt es nicht:** Was nie veröffentlicht wurde, meldet dasselbe `404` wie ein Stück oder Drehbuch, das es nicht gibt. Stücke im Archiv ändern sich nicht mehr, `409 archived`.
- **Die Arbeitsfassung zieht mit**, wo der Cue dort noch so steht wie in der Ausgabe, Feld für Feld. Ein neuer Cue kommt neben dieselbe Zeile, sonst neben die nächste, die in der Szene noch steht; ist die Szene weg, dorthin, wo Zeilen daraus geblieben sind. Hat der Autor den Cue selbst umgeschrieben oder gestrichen, bleibt es in der Arbeitsfassung dabei. Die Fassungen unterscheiden sich dann, und der Autor sieht den Unterschied vor dem nächsten Veröffentlichen in der Liste der Änderungen; veröffentlicht er, gilt seine Fassung. Wer den Cue geändert hat, steht wie immer im Verlauf.

Ein Paket in `batches`: `{ id, seq, at, by: { id, name }, ops }`. Die Ops stehen darin so, wie sie angewendet wurden: `after` ist der tatsächlich benutzte Anker, `ids` enthält keine fehlenden Einträge, abgelehnte Ops fehlen. So kommen alle Geräte auf denselben Stand. `*.update` und `*.insert` tragen darin die neue `rev`. `editors`: `[{ id, name, blockId }]`, nur andere und nur der letzten 30 Sekunden.

Im Snapshot trägt eine Produktion `scriptSource` (`app` oder `legacy`), `scriptEdition` und bei Entwürfen `scriptDraft: true`. Entwürfe liefert der Server niemandem ohne das Recht und private nur dem Besitzer, auch nicht über Umwege wie Termine, Galerien, Kommentare oder Drehbuchabruf. Ihm sagt `scriptSecret: true`, dass das Drehbuch privat ist.

- Nach der ersten Ausgabe steht an einem Stück mit privater Arbeitsfassung für den Besitzer `scriptPrivate: true`, für alle anderen mit dem Recht `script` `scriptClosed: true`: Dort bietet die App keinen Editor an und löscht eine Kopie, die noch auf dem Gerät liegt. Admins sehen zusätzlich `scriptLeft: true`, wenn der Autor nicht mehr da ist. Ohne das Recht `script` steht nichts davon da.

- `canDelete: true` steht vor der ersten Ausgabe an Stücken, deren Drehbuch das eigene Konto löschen darf, wie in `source`; sonst fehlt es. So braucht die Liste die Quelle nicht.
- `scriptMine` steht an jedem Drehbuch der App, das das eigene Konto schreiben darf: `true`, wenn ihm die Story gehört, ohne Story, wenn es das Drehbuch begonnen hat. Übernommene Stücke hat niemand begonnen. Danach trennt die Seite „Drehbücher“ „Meine Stücke“ von den anderen.
- `scriptEditedAt` steht nur an eigenen Stücken und ordnet „Meine Stücke“. Es zählt, was das eigene Konto geschrieben hat: Ändert die Technik einen Cue oder schreibt jemand anderes mit, führt „Weiterschreiben“ trotzdem dorthin, wo man selbst zuletzt war. Beim zuletzt bearbeiteten ist es auf die Stunde gekürzt, bleibt aber das neueste: Sonst wäre der Snapshot während des Schreibens jedes Mal ein anderer.
- `sceneNumbers` ordnet Szenen-IDs ihre Nummer zu, für alle Szenen der letzten Ausgabe, deren ID nicht schon die Nummer ist. Damit nennen Termine ihre Szenen auch ohne das Drehbuch auf dem Gerät. Gibt es keine solche Szene, fehlt das Feld; was noch nicht veröffentlicht ist, steht für niemanden darin.

**Entwurf oder begonnenes Drehbuch.** Bis zur ersten Ausgabe fehlt `scriptEdition`. Bei der Produktion heißt das je nach Herkunft:

| | Neues Stück (`POST /scripts`) | Drehbuch zu vorhandener Produktion (`start`) |
| --- | --- | --- |
| Mit dem Recht `script` | `scriptSource: app`, `scriptDraft: true` | `scriptSource: app`, kein `scriptDraft` |
| Privat, für den Besitzer | dazu `scriptSecret: true` | dazu `scriptSecret: true` |
| Ohne das Recht, und bei privaten für alle anderen | gar nicht da | wie vorher: eine Produktion ohne Drehbuch, ohne `scriptSource` |
| Termine, Umfragen, Mitteilungen, Galerien | lehnen sie ab (`script_draft`, private wie eine unbekannte Produktion) | wie bei jeder Produktion ohne Drehbuch, also ohne Szenen |
| `GET /productions/:id/script` | `404` | `404` |
| Rollen in der Produktion, damit Admins sie besetzen können | sofort | erst mit der ersten Ausgabe, weil die Produktion für alle sichtbar ist |
| `PUT …/script/title` | ändert den Titel | `409 not_a_draft` |
| `DELETE …/script/draft` | löscht Drehbuch und Produktion | löscht nur das Drehbuch; Termine, Team und Galerien bleiben |

Eine Produktion ganz ohne Drehbuch trägt kein `scriptSource`, und ihre `revision` ist leer. Wer beim Löschen gerade schreibt, bekommt beim nächsten Speichern `404`. Als gelöscht gilt der Entwurf nur bei einem `404` mit Fehlercode dieses Servers, jede andere Antwort zählt als fehlende Verbindung. Was noch nicht gespeichert war, bleibt auf dem Gerät und steht unter „Drehbücher“ zum Kopieren und Verwerfen.

Das veröffentlichte Dokument (`GET /productions/:id/script`) behält sein bisheriges Format, damit ältere Apps es lesen. Neu sind `edition`, `scenes[].number` und `cues[].changedIn` (Ausgabe, in der sich Text oder Sprecher zuletzt geändert haben; fehlt seit der ersten Ausgabe und in Szenen, die erstmals in einer Ausgabe erscheinen). Das Ensemble erhält damit auch bei Teilausgaben ein reguläres Drehbuch samt „Text lernen“, Besetzung, Lesezeichen und Cues für die veröffentlichten Szenen, ohne dass Titel, Rollen, Zahlen oder Cues unveröffentlichter Szenen sichtbar werden. Im Lernmodus („Text lernen“) prüft die App beim Öffnen und bei einem neuen `scriptStamp` im Hintergrund auf neuere Ausgaben; läuft gerade ein Durchgang, wird das neue Drehbuch erst danach übernommen.

## Frei schreiben und gliedern

Eine Szene lässt sich ohne Rollenspalte herunterschreiben wie in einer Textverarbeitung. Ist sie fertig, teilt „Gliedern“ den Text in Sprechzeilen und Regieanweisungen. Feature-Flag des Servers: `scriptDraft`.

**Das Feld.** `scenes[].draft` ist der freie Text, höchstens 60.000 Zeichen, mit Zeilenumbrüchen und Leerzeichen, wie sie geschrieben wurden.

- **Nicht leer heißt: Die Szene ist gerade frei.** Einen zweiten Schalter gibt es nicht. Ihre Zeilen bleiben darunter stehen, mit Cues, Randnotizen und Anmerkungen, und sind bis zum Gliedern der letzte gegliederte Stand.
- **Nur für Schreibende**, wie `summary`: nie in einer Ausgabe, einem freigegebenen Stand, der Cue-Liste oder einer Mitteilung, und keine Änderung, die auf das Veröffentlichen wartet. Veröffentlichen und Freigeben nehmen auf dem Server die Zeilen, wie sie sind. Dass freie Szenen erst zu gliedern sind, sagt die App.
- **Gliedern übernehmen** ist ein Paket aus den geänderten Zeilen und `draft: ""`, **verwerfen** nur `draft: ""`.
- **Tippen** sendet jedes Mal den ganzen Text. Von solchen Änderungen in Folge, derselben Person an derselben Szene, behält der Verlauf wie bei Karten nur die letzte. Wird der Text geleert, bleibt der Stand davor im Verlauf.
- **Zwei Geräte:** Hat inzwischen jemand anders oder ein anderes Gerät den freien Text geändert oder gegliedert, wird die Op mit `conflict` abgelehnt, und `current.draft` ist die andere Fassung. War die Szene für das Gerät noch gar nicht frei und ist sie es auch jetzt nicht, steht keine zweite Fassung dagegen: siehe unten, „Frei gemacht, ohne die letzten Zeilen zu kennen“.
- **Wiederherstellen** lässt freien Text nie verschwinden. Eine Ausgabe hat keinen: Er bleibt an seiner Szene. Eine Szene mit freiem Text, die es in der Ausgabe nicht gibt, kommt samt Zeilen und Rollen in die Ablage. Eine Sicherung hat ihren freien Text und bringt ihn mit; was an seiner Stelle stand, ist in der Sicherung, die dabei entsteht.
- Apps bis 0.23 kennen das Feld nicht. Nehmen sie das Löschen einer Szene zurück, ist ihr freier Text trotzdem wieder da.

**Was sich darunter ändert, kommt mit** (`server/src/free-text.mjs`). Beim Gliedern gewinnt der freie Text. Ein Tippfehler, den jemand im Leser verbessert, oder eine Zeile aus einer App bis 0.23 wäre damit weg. Der Server schreibt solche Änderungen deshalb auch in `draft`:

- **Was:** Rede und Regie, die im Paket einen neuen Wortlaut bekommen, dazukommen, aus einer anderen Szene hierher wandern oder vorher ein Cue waren. Cues bleiben beim Gliedern ohnehin. Löschen ändert den freien Text nicht, eine neue Reihenfolge auch nicht.
- **Neuer Wortlaut:** Er ersetzt den alten, wo klar ist, welche Stelle gemeint ist. Ab drei Wörtern findet er sich auch mitten in einem Satz, kürzere nur als ganze Rede oder Regieanweisung. Bei mehreren gleichen („Nein.“) entscheiden die Rolle davor und die Zeilen ringsum, die es nur einmal gibt. Was jemand anders sagt, bleibt unberührt.
- **Sonst ein eigener Absatz:** „ROLLE: Text“ oder die Regie in Klammern, hinter der nächsten Zeile darüber, die im Text zu finden ist, sonst am Ende. Die erste Zeile einer Szene kommt an den Anfang. Steht dasselbe dort schon, ändert sich nichts. Doppelt sieht der Autor, Fehlendes nicht: Im Zweifel steht etwas zweimal da.
- **Wie:** als zusätzliches `scene.update` mit `draft` am Ende desselben Pakets, für alle Geräte. Wer gerade in dieser Szene tippt, bekommt `conflict` mit beiden Fassungen. Der Verlauf behält solche Pakete ganz. Auf Ausgabe und `published.seq` hat das keinen Einfluss.
- **Nicht**, wenn das Paket den `draft` der Szene selbst setzt: Übernehmen, Umbenennen und Ersetzen der App ab 0.24 haben beides schon in Ordnung gebracht. Bringt Rückgängig einen freien Text zurück, gilt der nächste Absatz.
- Was den Text über 60.000 Zeichen brächte, bleibt nur in der Zeile.

**Frei gemacht, ohne die letzten Zeilen zu kennen.** Ein Gerät ohne Netz macht eine Szene frei, während andere ihre Zeilen ändern oder sie selbst frei schreiben und wieder gliedern. Wechselt `draft` von leer auf nicht leer, sucht der Server im Verlauf, wie die Zeilen beim Stand `base` waren, und trägt alles nach, was seither anders ist, nach denselben Regeln.

- Die App nennt als `base` den Stand, von dem aus die Szene frei wurde, auch wenn vorher noch ein anderes Paket hinausging (`_freed` in `script_sync.dart`). Eigene Pakete und solche, die an den Zeilen der Szene nichts ändern, schieben ihn weiter.
- Bringt Rückgängig oder Wiederholen einen freien Text zurück, ist er so alt wie der Augenblick, in dem er zuletzt geleert wurde (`_pages`). Auch was jemand seither an den Zeilen geändert hat und längst auf dem Bildschirm steht, kommt so hinein.
- Wie eine Zeile war, die aus einem übernommenen Stück stammt, sagt die Ausgabe. Weiß es niemand mehr, etwa weil der Verlauf gelöscht ist, zählt die Zeile als neu und kommt als Absatz dazu, wenn sie im Text nicht schon steht.
- Passt das nicht mehr in den Text, wird die Op mit `invalid` abgelehnt, und die App behält den Text bei den ungesendeten.

**Gelöscht und zurückgeholt.** Hatte jemand vor dem Löschen noch etwas geschrieben, von dem das Paket nichts wusste (nach `base`), gewinnt bei `scene.insert` der neuere `draft` und bei `block.insert` der neuere `text`. Hat auch das Paket selbst etwas Neues, steht das dahinter: beim freien Text jeder Absatz, der sonst fehlte, bei einer Zeile in einer weiteren Zeile. Kannte das Paket den neueren Stand, gilt, was es sendet.

- **Ein leerer `draft` ersetzt nie einen vollen.** Hat jemand den Text inzwischen gegliedert, sind dessen Zeilen mit dem Löschen weg gewesen, und die Szene käme leer zurück. Die App lässt den freien Text deshalb stehen, mit den Zeilen darunter; was in ihnen neu ist, trägt der Server nach wie oben. Die Szene ist wieder frei, einmal Gliedern bringt sie in Ordnung. Als zweites Netz gibt der Server einer Szene, die ohne `draft` und ohne Rede und Regie zurückkäme, den Text, den das Paket noch kannte (`keepText`), auch bei einer App bis 0.23.
- **Zeilen, die beim Löschen niemand sah**, weil sie jemand gerade erst geschrieben oder hierher verschoben hatte, bringt die App an ihrem Platz mit zurück (`_swept`). Was man selbst kannte und gelöscht hat, bleibt weg.
- **Mehrmals gelöscht und zurückgeholt:** Was andere inzwischen geschrieben haben, merkt sich die App bis zum letzten Mal (`_removed`), auch über einen Neustart.
- **War dort noch etwas zu entscheiden**, wird danach wieder gefragt.

**Ein Lauf.** Was die App nicht selbst sicher erkennt, gibt sie dem Server mit genau dem Text, der auf dem Gerät steht. Gliedern darf nur, wem die Story gehört (`403`, sonst `404` wie überall). `sceneId` sagt dem Server, wessen Rollen er zuerst nennt; er muss die Szene noch nicht kennen.

| Fehler | Bedeutung |
| --- | --- |
| `400 empty_text` | Da steht nichts |
| `413 too_long` | Mehr als 30.000 Zeichen |
| `409 busy` | Dieses Konto hat schon einen Lauf |
| `429 limit` | 100 Läufe am Tag (Berliner Zeit) und Konto |
| `503 unavailable` | Codex ist gerade nicht erreichbar, wie `structure: false` |

`GET …/structure/:job` liefert `{ state: "waiting" }`, `{ state: "running" }`, `{ state: "done", lines: [{ kind, role, text }] }` oder `{ state: "failed", reason }`. `reason` ist `words` (die Antwort hielt die Wortgarantie zweimal nicht), `timeout` oder `failed`. `404 not_found` heißt: vergessen, abgebrochen, nach einem Neustart oder von jemand anderem.

- `kind` ist `dialogue` oder `direction`. `role` steht so da, wie die Rolle im Stück heißt, sonst wie im Text, bei Regie `null`. Sprechen mehrere zusammen, steht „ & “ dazwischen. `text` kann Zeilenumbrüche enthalten und bei einem Namen, hinter dem noch nichts steht, leer sein.
- Läufe stehen nur im Speicher. Sie dauern höchstens 15 Minuten und sind 17 nach ihrem Beginn vergessen. Gemessen (26.12.2026, `low`): 7.000 Zeichen in 73 Sekunden, 14.000 in 142. Hochgerechnet braucht die größte erlaubte Szene (30.000 Zeichen) gut fünf Minuten; der Dienst gibt einem Auftrag sieben, danach endet er mit `timeout`. Vom Text steht dabei nichts in der Datenbank, im Log oder in einer Fehlermeldung. Der Server ändert dabei nichts am Stück: Die App zeigt die Zeilen und sendet, was übernommen wird, als gewöhnliches Paket.

**Was hinausgeht.** Der Text der Szene und die Namen der Rollen, sonst nichts: weder Titel noch Szenentitel, Notizen, Karten, Besetzung oder andere Szenen. Steht im Text jemand aus dem Ensemble, geht ein Platzhalter hinaus („Person1“): bei vollem Namen immer, beim Vornamen, wenn ihn nur eine Person hat und keine Rolle so heißt. Klein geschrieben gilt ein Name als gewöhnliches Wort, außer als Sprecher. In den Zeilen steht wieder der richtige Name.

**Die Wortgarantie** (`server/src/scene-words.mjs`). Das Modell sagt nur, wo eine Zeile beginnt und wer spricht. Der Server legt seine Antwort an den gesendeten Text an und gibt Ausschnitte daraus zurück, nie die Worte des Modells.

- Verglichen werden Buchstaben und Ziffern in ihrer Reihenfolge. Groß- und Kleinschreibung, Leerraum und Satzzeichen dürfen in der Antwort anders sein; es gelten immer die des Autors. Ein anderes, fehlendes, zusätzliches oder verschobenes Wort lehnt die ganze Antwort ab, auch ein verbesserter Tippfehler.
- Wegfallen darf allein der Sprecher am Anfang einer Rede samt Zeichen dahinter: „Mia: …“, „mi: …“, „Mia - …“, „MIA (leise): …“, „Mia, ganz leise: …“, der Name auf eigener Zeile oder vor einem Tabulator. In diesen Beispielen bleibt „leise“ in der Rede. Er muss zur genannten Rolle passen, als Name oder Kürzel, und im ganzen Text dasselbe bedeuten. „So - das war es“ ist kein Kürzel für Sophie, „Tom geht ab“ keine Rede von Tom.
- Steht mitten in einer Zeile noch ein „Name:“, hat das Modell einen Wechsel übersehen, und die Antwort gilt nicht. „LICHT: …“ und „TON: …“ bleiben als Regie mit ihrem Wort stehen; Cues macht daraus die App.
- Eine Rolle, die weder das Stück noch der Text kennt, wird nicht erfunden: Die Zeile wird Regie. Ein vertippter Name bleibt, wie er dasteht, als neue Rolle.
- Zum Schluss prüft eine zweite Rechnung, die von der Antwort nichts weiß, dass die Ausschnitte lückenlos sind. Im Zweifel ist ein abgelehnter Lauf richtig: Er kostet eine Minute, ein still verlorenes Wort bemerkt niemand.
- Passt die Antwort nicht, folgt ein zweiter Versuch mit mehr Bedenkzeit, wenn dafür noch sieben Minuten bleiben.

**Der Auftragsordner** (`server/src/ai-desk.mjs`). Der Server hat keinen Zugang zu einem Modell. Er legt Aufträge neben die Datenbank, in `ai/` (im Container `/data/ai`), ein kleines Programm auf dem Rechner führt sie mit der Codex CLI aus. Alles entsteht unter anderem Namen und wird dann umbenannt; Ordner haben die Rechte 0700, Dateien 0600.

| Datei | Inhalt |
| --- | --- |
| `in/<id>.json` | Auftrag vom Server: `{ v: 1, id, prompt, schema, effort: "low" \| "medium", at }` |
| `run/<id>.json` | Derselbe, solange der Dienst daran arbeitet |
| `out/<id>.json` | Antwort: `{ v: 1, id, ok: true, result }` oder `{ v: 1, id, ok: false, reason: "timeout" \| "failed" \| "limit" }`. Der Server liest und löscht sie |
| `cancel/<id>` | Leer. Auf die Antwort wartet niemand mehr |
| `alive` | Berührt der Dienst alle zehn Sekunden. Fehlt sie oder ist sie älter als 45 Sekunden, ist er nicht erreichbar |

- `<id>` sind 16 bis 40 Zeichen aus `a-z0-9`, für jeden Versuch neu und eine andere als `job`. Den Prompt baut der Server; der Dienst weiß nichts von Drehbüchern und macht einen Auftrag nach dem anderen. Gliedern und KI-Hilfe teilen sich denselben `AiDesk`: Es liegt immer höchstens ein KI-Hilfe-Auftrag im Ordner, weitere warten im Speicher, und „Gliedern“ hat dazwischen Vorrang.
- Ist der Dienst während eines Laufs 45 Sekunden weg, ist der Lauf gescheitert. Nach `limit` fragt der Server zehn Minuten nicht mehr (für Gliedern und KI-Hilfe gemeinsam). Beim Start räumt der Server auf, was von früher liegt; beide Seiten werfen weg, was älter als 15 Minuten ist.
- In eine Sicherung kommt der Ordner nie: Sie enthält nur die Datenbank und die Bilder, und das Archiv nimmt andere Dateinamen nicht an. Ein Test prüft das.

## KI-Hilfe auf Abruf

Fünf Prüf- und Extraktionshilfen über denselben Auftragsordner und Codex-Dienst (`server/src/story-ai.mjs`, `story-ai-prompts.mjs`, `story-ai-store.mjs`). Feature-Flag des Servers: `storyAi`. Nur für den Besitzer der Story (`script` + `ownsStory`); für alle anderen gelten dieselben `403`-/`404`-/`404 private_script`-Antworten wie für alle übrigen Editor-Wege. Die KI ändert niemals selbst das Drehbuch und schreibt keinen kreativen Text.

| Aktion (`action`) | Umfang | Aufwand | Zweck |
| --- | --- | --- | --- |
| `proofread` | Eine Szene (`sceneId`) | `low` | Lektorat: Rechtschreibung (`spelling`), Grammatik (`grammar`), Wortwiederholungen (`repetition`). Keine Stil- oder Satzumschreibungen |
| `logic` | Ganzes Stück | `medium` | Kontinuität und Vergessenes (`stage`, `prop`, `thread`, `contradiction`) mit Textstellen – streng **ohne Lösungsvorschläge** |
| `figures` | Ganzes Stück | `medium` | Vorschläge für Figuren-Steckbriefe (`age`, `job`, `look`, `traits`, `want`, `need`, `fear`, `secret`, `past`, `voice`, `arc`) streng mit wörtlichem Textbeleg; kein `title`/`text` |
| `strands` | Ganzes Stück | `medium` | Vorhandene Handlungsstränge, Beats (`setup`, `turn`, `climax`, `end` oder leer) und chronologische Ereignisse aus dem Text |
| `summary` | Ganzes Stück | `low` | Nüchterne Zusammenfassung als Rohstoff: `logline`, `synopsis` (für `concept.text`) und `scenes[].summary` |

**Schutzregeln und was hinausgeht.**

- **Datensparsamkeit:** Bei `proofread` gehen nur Dialoge und Regieanweisungen der gewählten Szene (oder ihr freier Text `draft`) sowie die Rollennamen hinaus. Bei den vier Stück-Aktionen gehen nur alle nicht geparkten Szenen (Titel, Ort/Zeit, Dialoge, Regieanweisungen, bei `logic` auch Requisiten-Cues; bei freien Szenen `draft`) und Rollennamen hinaus. Randnotizen, Story-Karten, Figurenbeschreibungen, Wunschbesetzungen, Besetzung und Ablage-Szenen bleiben immer auf dem Server.
- **Personennamen:** Ein einziger Durchlauf von `disguise` (`scene-words.mjs`) ersetzt echte Ensemble-Namen im gesamten Prompt einheitlich durch Platzhalter (`Person1`, …) und stellt sie in den Antworten wieder her. Unbekannte Platzhalter in einer Antwort führen zum Verwerfen des jeweiligen Eintrags.
- **Lektorat-Schutz (`proofread`):** Zitate werden wörtlich im Text geprüft und auf exakte UTF-16-Grenzen (`start`, `end`) abgebildet. Mehrdeutige Fundstellen erhalten `ambiguous: true`, `start: null`, `end: null`, `replacement: null`. Bei `repetition` ist `replacement` immer `null`. Ersetzungen dürfen höchstens drei Wörter verändern, keine Zeilenumbrüche enthalten, keine eingebetteten Regieanweisungen (`(...)`/`[...]`) oder Sprechervorsätze im Freitext antasten und in Regieanweisungen oder Freitext die erkannten Rollennamen (einschließlich Umlauten und Aliasen) und automatischen Mikrofon-Cues nicht verändern. Überlappende Ersetzungen in derselben Zeile werden auf Hinweise ohne Direktübernahme zurückgestuft.
- **Grenzen und Fehler:** Höchstens 460 KB UTF-8 für den fertigen Prompt (`413 too_long`), 50 Läufe am Tag (Berliner Zeit) je Konto (`429 limit`), ein laufender KI-Hilfe-Lauf je Konto über alle Stücke (`409 busy`), `400 empty_text` ohne Text, `400 invalid_action`, `400 unknown_scene`, `409 version_conflict` bei veraltetem `seq`, `503 unavailable` ohne Dienst oder nach Quota-Pause. Fundstellen/Vorschläge werden je Antwort auf höchstens 200 begrenzt; alle Textfelder werden auf die Feldgrenzen von `script-ops.mjs` gekürzt.

**Letzter Lauf und Speicherung.** Jeder erfolgreich beendete Lauf wird in `script_ai_runs` in `theater.sqlite` je `(production_id, action, scope)` (`scope = ''` für das ganze Stück, sonst `sceneId`) zusammen mit `owner_uid`, Zeitpunkt `at`, `seq` und einem SHA-256-Fingerabdruck des geprüften Textes (`text_hash`) gespeichert. Ein fehlgeschlagener oder abgebrochener Lauf überschreibt das letzte Ergebnis nicht. `changed: true` zeigt an, dass sich der geprüfte Text seither geändert hat; Änderungen an Notizen, Karten oder Szenenzusammenfassungen zählen dafür nicht. Einträge werden nach 90 Tagen automatisch gelöscht (`retention.mjs`), ebenso beim Löschen des Entwurfs, der Szene oder des Kontos. Da `script_ai_runs` in `theater.sqlite` liegt, ist die Tabelle wie Arbeitsfassung und Karten Teil der Serversicherungen (siehe Datenschutzerklärung, `#speicherdauer`); nur der Auftragsordner `ai/` bleibt außerhalb jeder Sicherung.

## Was am Drehbuch hängt

- **Besetzung:** Bei `role.merge` wandert sie zur Zielrolle, sofern die noch frei ist. Fällt eine Rolle weg, merkt sich der Server ihre Besetzung und trägt sie wieder ein, wenn die Rolle zurückkommt. Wer nur über eine weggefallene Rolle dabei war, gehört nicht mehr zum Ensemble, ohne Benachrichtigung und genau wie nach einer Umbesetzung in „Besetzung & Team“ (`production.cast`). Regie und von Hand eingetragene Mitwirkende bleiben. Für die Leser gilt das alles mit der nächsten Ausgabe, bei Entwürfen sofort. Die `version` der Produktion steigt nur, wenn sich die Besetzung ändert.
- **Regie:** Die Marke bleibt an ihrer Zeile, auch wenn die Ausgabe wechselt. Ist die Zeile gestrichen, rückt sie zur nächsten.
- **Kommentare und Terminszenen** hängen nur an der ID. Gestrichene Zeilen und Szenen löschen nichts; eine schon eingetragene Szene lässt sich an ihrem Termin weiter speichern, neu wählen lässt sie sich nicht.
- **Entwürfe** lassen sich nirgends anhängen, wo andere sie sähen: Termine, Umfragen, Mitteilungen, Pushes, Galerien lehnen sie mit `400 script_draft` ab, private mit derselben Antwort wie eine Produktion, die es nicht gibt.
- **Verlauf:** Einzelne Änderungen löscht der Server nach 90 Tagen, Ausgaben nie. Verlässt jemand das Theater, bleibt der Text, der Name dazu nicht.

## Übernahme und alter Skriptdienst

- Die Übernahme liest die Rohzeilen (`api/script/:id`) und setzt als Block-ID die bisherige Cue-ID. Unveränderter Text ergibt nach der Übernahme dieselbe `revision`, dieselben Cue-IDs samt automatischen Mikrofon-Cues und dieselben Rollen. Besonderheiten der Tabelle (Zeilen ohne Kategorie, anders geschriebene Kategorien wie „schauspieler“, Szenenbeginn nicht am Anfang, getrennte Szenenteile, unbekannte Sprecher) meldet sie, statt etwas wegzulassen.
- Antwort: `{ edition: 1, revision, scenes, blocks, notes: [{ code, text, count, rows, blocks }] }`. `text` ist fertig formuliert, `rows` sind Zeilennummern der Tabelle, `blocks` die Zeilen-IDs dazu (höchstens die ersten 100). Die Rohzeilen bleiben gesichert.
- Vor dem Speichern vergleicht der Server das Ergebnis mit dem bisherigen Import; weicht etwas ab, bricht er mit `409 takeover_differs` ab, nennt Szene und Tabellenzeile der ersten Abweichung und ändert nichts. Ebenso, wenn der alte Dienst nicht oder unbrauchbar antwortet (`503 script_unavailable`), nicht eingerichtet ist (`409 script_not_configured`) oder die Tabelle leer ist (`409 empty_script`). Hat sich die Tabelle seit dem letzten Import geändert, kommt `409 changed_since_import`: Erst neu importieren und ansehen, denn die Übernahme ist endgültig, und geänderte Zeilen verlieren ihre Notizen. Ein zweiter Versuch nach geglückter Übernahme meldet `409 already_taken_over`. Ein nicht eingerichteter Dienst betrifft nur Übernahme und Import.
- Regie führen übernommene und neue Stücke in der App. Bei übernommenen zieht die alte Seite nach, solange `SCRIPT_FOCUS_BRIDGE` eingeschaltet ist: Jede Markierung geht an die Bühnenansicht auf skript.logge.top, und wer dort Regie führt, dem folgt die App. Eine in der App neu geschriebene Zeile kennt die alte Seite nicht, sie zeigt dann die letzte davor. Einzelheiten und Verhalten bei Ausfall stehen in [operations.md](operations.md#gemeinsame-skript-regie-mit-dem-alten-skriptdienst).

### Umleitung von skript.logge.top

skript.logge.top leitet nach der Umstellung auf die Theater-App um. Reihenfolge:

1. Editor veröffentlichen.
2. Alle Stücke übernehmen. Die Übernahme liest aus dem alten Dienst, er muss bis dahin antworten.
3. Wenn niemand mehr die alte Bühnenansicht braucht: `SCRIPT_SERVICE_URL` und `SCRIPT_FOCUS_BRIDGE` am Server abschalten.
4. Umleitung scharf schalten.

Vorbereitet ist das im Skript-Projekt hinter der Umgebungsvariable `REDIRECT_TARGET` (`https://app.kolpingtheater-ramsen.de/`), ohne sie bleibt dort alles wie bisher. Alle Seiten leiten auf `/umzug`, eine kleine Seite der alten Adresse, die sofort weitergeht. Sie ist nötig, weil nur sie die installierte Offline-Kopie entfernen und die Notizen im Browser lesen kann. `/sw.js` antwortet direkt (ohne Weiterleitung) mit einem Service Worker, der seine Caches löscht, sich abmeldet und offene Seiten neu lädt.

- `?play=<id>` führt zu `/?target=theaterapp%3A%2F%2Fapp%2Fproductions%2F<id>`; die IDs sind in beiden Systemen gleich, `default` wird übersetzt. Unbekannte Stücke landen in der Liste.
- Private Notizen der alten Seite liegen nur im jeweiligen Browser (`script-notes:<id>`) und kommen nicht mit. Wer welche hat, kann sie auf `/umzug` kopieren.
- Die Schnittstellen `/api/*` bleiben erreichbar, eine nachträgliche Übernahme geht also noch.

## Bedienung des Editors

Ziel: Sebastian schreibt ein ganzes Stück, ohne die Hände von der Tastatur zu nehmen, und findet sich nach Monaten sofort zurecht. Vorbild sind gute Schreibprogramme, nicht Tabellen oder Formulare. Die Seite sieht aus wie ein Manuskript: Rollenname, Text, Regieanweisung kursiv, Cues als schmale farbige Zeilen in den Farben aus `cue_category.dart`.

**Aufbau.** Oben sechs Ansichten desselben Stücks: Schreiben, Szenen, Figuren, Stränge, Notizbuch, Stoff. Bei „Schreiben“ stehen breit links die Szenen (Nummer, Titel, Länge in Seiten und Minuten, Rollen; ziehen zum Umsortieren), in der Mitte das Manuskript, rechts eine einklappbare Spalte mit Story, Rollen, Prüfung, Notizen, Besetzung und Verlauf. Schmal: nur das Manuskript, Szenen und Spalte als Blätter, über der Bildschirmtastatur eine Leiste mit Zeilenart, Rollenvorschlägen und Rückgängig. „Nur schreiben“ blendet alles außer der Seite aus. Die anderen Ansichten haben die ganze Breite.

**Zwischen den Ansichten.**

- Jede Ansicht bleibt, wie man sie verlassen hat (`ui/workspace/kept_pages.dart`). Was verdeckt ist, baut nicht mit.
- Passen die Reiter nicht nebeneinander, rücken sie erst zusammen, dann lassen sie sich schieben, und „Alle Ansichten“ zeigt sie als Liste (`tab_line.dart`; ebenso in der rechten Spalte). Wo ihnen auch dafür die Höhe fehlt, etwa quer auf dem Handy oder über der Bildschirmtastatur, steht „Ansicht wechseln“ unter „Mehr“.
- „Zurück“ am Handy und im Browser schließt erst Suche und „Nur schreiben“, geht dann den Weg der Verweise zurück, dann dorthin, wo man angefangen hat, und verlässt erst danach den Editor. Der Pfeil oben links verlässt ihn sofort.
- Ein Verweis schließt, was über dem Editor liegt und sein Ziel verdecken würde.
- Rückgängig führt dorthin, wo sich etwas geändert hat, außer es ist schon zu sehen (`undo_trail.dart`). In den Feldern der Ansichten gilt Strg/Cmd+Z dem Stück, nicht dem einzelnen Feld (`ui/story/story_undo.dart`).

**Der Anfang.** Ein eigenes Stück ohne Text und Pläne öffnet sich auf einem leeren Blatt, wo noch niemand frei schreiben kann in seiner ersten Zeile, mit Schreibmarke und Tastatur; die erste Szene legt es dafür an, eine leere Zeile vom letzten Mal nimmt es wieder (`begin` in `editor_workspace.dart`). Solange in Szene und Zeile nichts steht, gibt es sie nur auf dem Gerät (`_onlyRoom` in `script_sync.dart`): Bloßes Öffnen ist keine Bearbeitung, steht in keinem Verlauf und ändert `scriptEditedAt` nicht. Beides geht mit dem ersten Zeichen hinaus und weicht, wenn das Stück inzwischen auf einem anderen Gerät begonnen wurde. Die Startseite mit fünf Einstiegen (losschreiben, eine Idee, eine Figur, den Stoff in einem Satz, vorhandener Text) kommt nur noch, wenn ein Stück danach wieder ganz leer ist oder jemand anderem gehört. Solange es nur Geplantes gibt und keinen Text, öffnet es sich dort, wo man zuletzt war; das merkt sich das Gerät (`script_view:<Stück>`, mit dem Abmelden gelöscht). Danach beginnt es immer beim Text, und zwar an der Zeile, die auf diesem Gerät mit diesem Konto zuletzt bearbeitet wurde (`script_place:<Stück>`, ebenso gelöscht; nur IDs und Positionen, kein Text). Gibt es die Zeile nicht mehr, ist es die, die an ihrem Platz steht (`domain/last_place.dart`). Am Rechner steht dort die Schreibmarke, auf Handy und Tablet bleibt die Tastatur zu. Ein Ziel aus dem Leser oder einem Verweis geht vor.

Ein leeres Stück zeigt weniger: Szenenliste und rechte Spalte sind zu, Rückgängig, Wiederholen, Suchen und „Veröffentlichen“ kommen erst mit dem ersten Text oder der ersten Karte, an ihren festen Platz (`bare` in `workbench.dart`). Die Reihe der Ansichten bleibt. Von allein geht beim Schreiben keine Spalte auf; beim nächsten Öffnen sieht das Stück aus wie jedes andere.

**Schreiben.**

| Eingabe | Wirkung |
| --- | --- |
| Enter | Neue Zeile. Nach Sprechtext wieder Sprechtext, vorgeschlagen ist die Rolle, die vor der letzten sprach. Solange es im Stück erst eine Rolle gibt, kommt zuerst der Name; Enter nimmt dieselbe noch einmal |
| Tippen im Rollenfeld | Vorschläge aus der Rollenliste; ein neuer Name legt die Rolle an. Ein ganzer Satz (Satzzeichen am Ende, viele Wörter) wird als Regieanweisung angeboten und nie zum Namen; `/` und `(` wirken wie am Zeilenanfang |
| Enter in leerer Zeile | Wird zur Regieanweisung, noch einmal Enter beendet die Eingabe |
| Tab / Umschalt+Tab | Zeilenart wechseln; im Rollenfeld übernimmt Tab, was dort getippt wurde |
| `/` am Zeilenanfang | Menü: Text, Regie, Licht, Ton, Technik, Requisite, Mikrofon, Szene |
| `LICHT:`, `TON:`, `TECHNIK:`, `REQUISITE:`, `MIKRO:` am Zeilenanfang | Die Zeile wird ein Cue dieser Art. In einer neuen Zeile geht auch `Licht:`; war das Wort gemeint, nimmt Rückgängig es zurück, und es bleibt Text |
| `(` am Anfang einer neuen, leeren Zeile | Regieanweisung, solange die Rolle nur vorgeschlagen ist. Geht es nach der schließenden Klammer weiter („(leise) Komm!“), wird daraus wieder Sprechtext samt Klammern und Rolle; Rücktaste oder Rückgängig direkt nach `(` ebenso. Wer die Rolle selbst gesetzt hat, bekommt immer Sprechtext |
| `ROMEO:` am Zeilenanfang | Setzt die Rolle |
| `ROMEO (leise): …` am Zeilenanfang | Setzt die Rolle, „(leise)“ steht am Anfang des Texts, wie beim Einfügen |
| `ROMEO: …` in einem leeren Szenentitel | Wird zur ersten Zeile der Szene; Überschriften wie `AKT 1: …` bleiben Titel |
| Umschalt+Enter | Zeilenumbruch in der Zeile |
| Rücktaste am Zeilenanfang | Mit der Zeile davor verbinden, leere Zeile löschen |
| Pfeile | Über Zeilengrenzen hinweg |
| Alt+Pfeil hoch/runter | Zeile verschieben |
| Strg/Cmd+Enter | Neue Szene |
| Strg/Cmd+Z, Umschalt dazu | Rückgängig, wiederholen |
| Strg/Cmd+F | Suchen und ersetzen; im Notizbuch dessen Suche, in den anderen Ansichten wie Strg/Cmd+K |
| Strg/Cmd+K | Springen: findet Ansichten, Szenen, Figuren, Schritte, Notizen und alles andere im Stück, auch nach dem, was darin steht, dazu Aktionen. Bei Rollen führt Umschalt+Enter zur nächsten Zeile |
| Strg/Cmd+J | Einen Gedanken festhalten, aus jeder Ansicht |
| Alt+1 bis Alt+6, am Mac Ctrl+1 bis Ctrl+6 | Ansicht wechseln |
| Umschalt+Klick | Mehrere Zeilen wählen: verschieben, löschen, kopieren, Rolle ändern |

Die Tasten der anderen Ansichten stehen in der Tastenhilfe unter „Mehr“, die der offenen Ansicht zuerst (`dialogs/keys_help.dart`).

**Einfügen.** Mehrzeiliger Text wird erkannt: `ROLLE: Text`, Rollenname allein in Großbuchstaben mit Text darunter, `(Regieanweisung)`, `Szene 3 – Titel`, `LICHT: …`, `TON: …` sowie aus einer Tabelle kopierte Zeilen mit den Spalten Szene, Kategorie, Charakter, Mikrofon, Text. Vor dem Übernehmen zeigt eine Vorschau das Ergebnis, erkannte neue Rollen und Unklares. Rückgängig nimmt das Einfügen in einem Schritt zurück. Text aus einer exportierten Datei erkennt die App an der Zeile „Arbeitsfassung vom … aus der Theater-App“ und liest ihn genau: Personen mit Beschreibung, `Szene 10.5 – Titel`, `Ort und Zeit: …`, Akte (nur in der eigenen Story) und die Ablage. Randnotizen und Stoffmappe kommen nicht zurück.

**Überblick.** Je Rolle Zeilen, Wörter und Szenen; geschätzte Spieldauer je Szene und gesamt. Prüfung mit Sprung zur Stelle: Rolle ohne Text, fast gleiche Rollennamen, leere Szene oder Zeile, ungewöhnliche Mikrofonnummer. Gezählt wird erst, wenn etwas geschrieben ist.

**Übersicht.** Unter „Mehr“ und bei den Rollen, mit zwei Reitern: „Rollen“ zeigt Szene × Rolle mit der Zahl der Sprechzeilen und einem Punkt, wo die Rolle ohne eigene Zeile dabei ist, „Ensemble“, wer wann welche Rolle spielt und was dort zu tun ist.

- *Nach Person oder nach Szene*, am Rechner als Tabelle, auf dem Handy als Liste. Ein Tipp führt an die Stelle im Text. Rollen, die noch niemand spielt, stehen am Ende.
- *Wer spielt:* zuerst die Besetzung der App, dann „Gespielt von“ im Drehbuch, zuletzt die Wunschbesetzung. Die ist mit „Wunsch“ gekennzeichnet und fehlt allen, die sie nicht sehen dürfen.
- *Was passiert:* die Sätze aus Regieanweisungen, in denen die Rolle vorkommt. „Ensemble 1, 2 und 4“ und „Ensemble 1 bis 3“ meinen die einzelnen Rollen, „ENSEMBLE“ meint sie alle, außer wer in der Szene schon jemand anderes ist, und „ALLE“, wer ohnehin auf der Bühne ist. Der Name einer Person in einer Regieanweisung zählt für ihre Ensemble-Rolle.
- *Hinweise* auf doppelte Besetzung, Umzüge und unbesetzte Rollen stehen nur hier, in einer Zeile; die Einzelheiten kommen beim Tippen.
- *Namen aus dem Text:* Steht bei einer Rolle ein Name, etwa „Ensemble 3 (Kim)“, „Ensemble 3: Kim“ oder „Kim als Ensemble 3“, wird er vorgeschlagen, gesammelt an einer Stelle. Zugeordnet wird erst mit einem Tipp, und zwar in „Gespielt von“; die Besetzung der App bleibt, wie sie ist. Passen mehrere Personen zu einem Vornamen, wird nichts geraten. Was man nicht zuordnen will, merkt sich nur das Gerät.
- *Nicht erkannt* werden „alle“ klein im Satz, Ausnahmen wie „Ensemble ohne 3“, Namen im Genitiv, Tippfehler und Vornamen, die zugleich in einem Rollennamen stehen. Vorschläge kommen nur zu Personen aus der Mitgliederliste.

**Seiten im Blick.** Oben unter dem Titel steht eine Zahl („38 Seiten“), an jeder Szene in Szenenliste und Szenenplan ihre Länge („1,5 Seiten“). Alles Weitere kommt erst auf Tippen und hat bewusst keinen Menüpunkt:

- Ein Tipp auf die Seitenzahl zeigt „Seite 12 von 38“, Dauer und Wörter, dazu Schrift und Größe. Unter „Mehr“ stehen Zeilenabstand, Absatzabstand, Rand, „Seitenumbrüche anzeigen“ und „Auf Vorgabe zurücksetzen“ (`ui/workspace/page_sheet.dart`). Jede Wahl gilt sofort, für alle Stücke auf diesem Gerät, und ändert an der Anzeige des Textes nichts.
- „Seite 12“ meint die Zeile, in der die Schreibmarke steht, sonst die, die man gerade liest.
- Im Manuskript steht eine sehr leise Linie mit „Seite 12“, wo eine Seite beginnt. Beginnt sie mitten in einem Absatz, steht nur die Zahl am Rand neben der Zeile; der Text wird nicht zerschnitten. Die Marken sind gemalt (`ui/manuscript/page_marks.dart`): Sie brauchen keinen Platz, und Schreibmarke, Auswahl, Suche und Vorleseprogramme begegnen ihnen nicht.
- Zahlen und Marken folgen in der Schreibpause, nicht bei jeder Taste (`ui/workspace/page_count.dart`). Neu gebaut werden dann nur Zeilen mit einer Marke.
- Ist etwas nicht gespeichert, geht die Meldung vor. Wo der Platz für beides nicht reicht, steht statt „Gespeichert“ nur die Wolke.
- Ob die Marken zu sehen sind, merkt sich das Gerät (`script_page_marks`).

**Planen.** Szenen lassen sich als Karten planen, bevor eine Zeile Text steht: Nummer, Titel, Inhalt, Ort und Zeit, Stand (Idee, Rohfassung, fertig), Rollen und Dauer; umsortieren durch Ziehen, in die Ablage legen und zurückholen. Was der Plan darüber hinaus zeigt und was die anderen Ansichten können, steht in [story-writer.md](story-writer.md).

**Randnotizen.** An Zeile, Szene oder Rolle, mit Person und Datum, abhakbar, gesammelt in einer Liste mit Sprung zur Stelle. Das Ensemble sieht sie nicht.

**Besetzung.** Mit der Besetzung der App: Wer zwei Rollen in derselben Szene spielt, ist ein Fehler; wer in direkt folgenden Szenen verschiedene Rollen spielt, ein Hinweis auf schnellen Umzug mit der Zeit dazwischen. Dazu die Verteilung der Textmenge auf Personen.

**Leseprobe.** Das Stück oder eine Szene Zeile für Zeile durchgehen, im Browser auch vorgelesen mit verschiedenen Stimmen je Rolle. Nur Stimmen, die auf dem Gerät selbst laufen, damit kein Text an fremde Server geht. Misst die Dauer.

**Seiten.** Wie lang ein Stück ist, misst man an A4-Seiten in normaler Schrift. Schrift (Arial, Times New Roman, Courier New), Größe, Zeilenabstand, Absatzabstand und Rand merkt sich das Gerät für alle Stücke (`PageFormatStore`); vorgegeben sind Arial 11, Zeilenabstand 1,15 und 2,54 cm Rand wie in Google Docs, dazu ein kleiner Absatzabstand. `ScriptPages` rechnet daraus die Seiten, und Bildschirm wie Ausdruck nehmen sie von dort:

- Gerechnet wird mit den echten Zeichenbreiten und Zeilenhöhen dieser Schriften (`page_type.dart`). Eine Zeile endet an einem Leerzeichen oder nach einem Bindestrich im Wort.
- Szenenkopf fett mit einer Leerzeile davor, Ort und Zeit kursiv direkt darunter; `NAME:` fett vor dem Text in derselben Zeile; Regie kursiv, Cues als `LICHT: …`. Zwischen allem liegt der Absatzabstand: keiner, klein (6 pt) oder eine Leerzeile in der gewählten Schrift. Vor dem Szenenkopf kommt er zur Leerzeile dazu, am Seitenanfang fällt beides weg.
- Kein Szenenkopf allein am Seitenende, keine einzelne Zeile eines Absatzes auf einer Seite. Eine Szene beginnt keine neue Seite.
- Ablage, leere Zeilen, Randnotizen und Inhaltsangaben zählen nicht. Ohne Text sind es 0 Seiten.
- Jede Zeile merkt sich ihren Umbruch. Nach einer Eingabe wird nur sie neu umbrochen, danach nur noch addiert.

**Drucken & Exportieren.** Manuskript (Arbeitsfassung mit dem Vermerk „Entwurf“), Rollenheft je Rolle mit Stichworten, Cue-Liste für die Technik, die Ensemble-Übersicht nach Person oder nach Szene, dazu die Stoffmappe. Wünsche stehen in der Ensemble-Übersicht nur, wenn man sie ausdrücklich mitdruckt. Die Stoffmappe lässt sich drucken, sobald etwas geplant ist, auch ohne Text. Das Manuskript beginnt mit Titelblatt, Personen und Szenen; der Text dahinter steht auf genau den gezählten Seiten, ab Seite 1. Ohne Cues sind es entsprechend weniger, das Titelblatt nennt die Zahl.

Das Manuskript gibt es auch als Datei zum Weiterschreiben: ein Tipp auf „Als Word-Datei“, unter „Mehr“ auch Markdown oder reiner Text. Die Datei entsteht auf dem Gerät (`domain/export`), der Server ist nicht beteiligt.

- Darin stehen Titel, Personen, Akte, Szenen, Zeilen, Regie und Cues. Randnotizen, Ablage und Stoffmappe nur auf Wunsch, die Stoffmappe nur für den, dem die Story gehört, und nie mit der Wunschbesetzung.
- Nicht enthalten sind Mikrofonnummern, Inhaltsangaben (außer in der Stoffmappe) und Anmerkungen von Reviewern.
- In Word hat jede Art von Zeile eine eigene Formatvorlage, Akt und Szene sind Überschrift 1 und 2, Randnotizen sind Kommentare. Schrift, Größe, Zeilenabstand, Absatzabstand und Rand kommen aus `PageFormat`. Zwischen zwei Absätzen ist immer nur „Abstand nach“ oder „Abstand vor“ gesetzt, weil manche Programme beide addieren und andere den größeren nehmen. Das Stück beginnt auf Seite 1, Titel und Personen zählen nicht mit.
- Was exportiert ist, lässt sich ohne Verlust wieder einfügen. `test/script_export_test.dart` prüft das für alle drei Formate, auch mit zufälligen Texten. Wer an `domain/export` oder `script_parser.dart` etwas ändert, ändert beides. Weitere Zeilen derselben Zeile beginnen deshalb in der Datei mit einem geschützten Leerzeichen. Regie, die ganz in Klammern stand, kommt ohne sie zurück.

**Cue-Liste.** Der Autor schreibt die Cues als Zeilen in den Text; die Liste für die Technik entsteht daraus, ohne dass jemand sie pflegt. Lesen kann sie jeder, der das veröffentlichte Stück liest: im Leser unter „Weitere Aktionen“ → „Cue-Liste“, wenn das Stück eigene Cues hat. Sie zu lesen braucht kein Recht und keine Verbindung, denn sie kommt aus dem Drehbuch auf dem Gerät (`lib/features/scripts/domain/cue_list.dart`).

- **Nummern** zählen je Art durch das ganze Stück: Licht 1, 2, 3 …, daneben Ton 1, 2, 3 … Sie sind abgeleitet und werden nicht gespeichert; mit einer neuen Ausgabe oder einem neuen Cue können sie sich verschieben. Deshalb steht die Ausgabe auf der Liste, dem Ausdruck und im Dateinamen. Ein Filter ändert keine Nummer. Leser, Ausdruck und Tabelle zählen gleich.
- **Stichwort** sind die letzten Worte davor in derselben Szene und wer sie spricht, sonst die Regieanweisung davor oder „Am Anfang der Szene“. Mehrere Cues hintereinander warten auf dasselbe.
- **Automatische Mikrofon-Cues** stehen unter „Alle“ und „Auto-Mikro“ und zählen für sich, damit sie die Nummern des Autors nicht verschieben. Der Ausdruck aus dem Editor kennt sie nicht, weil sie erst beim Veröffentlichen entstehen.
- **Antippen** führt zur Stelle im Text, auch wenn die Ansicht diese Art gerade ausblendet.
- **Ändern:** Wer Cues ändern darf (`cues` oder `script`), hat an jeder Zeile einen Stift: „Cue ändern“, „Cue ergänzen“ (davor oder danach) und „Cue löschen“ mit „Rückgängig“. Es ist derselbe Weg wie im Leser und gilt gleich für alle. Automatische Cues und die Cue-Liste freigegebener Szenen haben keinen.
- **Mitnehmen:** drucken oder als Tabelle speichern, jeweils mit dem gewählten Filter. Im Editor geht beides unter „Drucken & Exportieren …“ → „Cue-Liste“. Die Tabelle ist CSV mit Semikolon und UTF-8 mit BOM, damit ein deutsches Excel sie mit Umlauten öffnet. Felder, die wie eine Formel beginnen (`=`, `+`, `-`, `@`), bekommen ein Hochkomma davor (`lib/features/scripts/data/cue_table.dart`).

**Dialoge.** Escape und ein Klick daneben fragen nach, sobald etwas getippt ist; nur „Abbrechen“ verwirft ohne Rückfrage. Ein Notizentwurf in der Seitenspalte bleibt beim Wechsel des Reiters stehen.

**Speichern.** Automatisch, etwa eine Sekunde nach der letzten Eingabe, mit ruhiger Anzeige („Gespeichert“, „Wird gespeichert“, „Offline, wird nachgereicht“). Änderungen anderer erscheinen nach wenigen Sekunden, auch in der Zeile, in der man steht; Schreibmarke und Leseposition bleiben, wo sie waren. Löscht jemand diese Zeile, geht die Schreibmarke in die nächste. Wer gerade wo schreibt, ist an der Zeile zu sehen.

**Konflikte.** Haben zwei dasselbe Feld geändert, bevor der eine die Änderung des anderen hatte, geht kein Text verloren:

- *In einer Zeile* stehen beide Fassungen darunter zur Wahl, mit dem Namen der anderen Person. Der eigene Text bleibt in der Zeile, man kann weiterschreiben.
- *Überall sonst* (Titel, Inhalt, Ort und Zeit, Rollenname, Figurennotiz, Randnotiz) nennt eine Leiste, wie viele eigene Texte nicht im Drehbuch stehen. „Ansehen“ zeigt sie alle, jeden mit „Meinen Text nehmen“ und „Anderen lassen“.
- *Gibt es die Stelle nicht mehr,* weil jemand Szene, Rolle oder Notiz gelöscht hat, lässt sich der Text dort lesen, kopieren und verwerfen.

Solange etwas davon offen ist, steht oben „Entscheidung offen“ statt „Gespeichert“. Veröffentlichen und Zurückholen gehen erst, wenn jede Wahl getroffen ist; ein Text ohne Stelle hält nicht auf. Offenes bleibt auf dem Gerät, auch nach einem Neustart, dem Versand im Hintergrund oder dem Abmelden. Unter „Drehbücher“ führt eine Zeile zurück in den Editor.

Umsortieren und Stand einer Szene fragen nicht nach. Wer etwas löscht und zurückholt, bekommt es so zurück, wie andere es inzwischen geändert haben. Löschen selbst gewinnt: Hat jemand kurz vorher noch etwas an der Stelle gespeichert, steht es danach nur noch in den Änderungen am Server.

**Umbenennen.** Ein neuer Rollenname gilt sofort in allen Zeilen, auf Wunsch auch in Regie und Cues. Die Vorschau zeigt die Stellen. „Ottos Hut“ wird „Onkel Ottos Hut“, bei Namen auf s, ß, x und z „Klaus’ Hut“. Wo der neue Name schon steht, ändert sich nichts.

**Gliedern.** Macht aus dem freien Text einer Szene Zeilen (`ui/free/structure_flow.dart`).

- Was das Gerät selbst sicher erkennt, bleibt auf dem Gerät. Den Rest ordnet Codex, ohne Rückfrage. „Selbst zuordnen“ steht an der Szene, wenn das nicht geklappt hat.
- Solange es läuft, steht das im Kopf der Szene, und man schreibt weiter. Die Vorschau geht nur von selbst auf, wenn seitdem niemand etwas geschrieben hat und die Seite noch vorn ist. Sonst wartet sie im Kopf („Ansehen“).
- Die Vorschau zeigt jede Zeile, wie sie im Drehbuch steht, unklare bernsteinfarben. Ändern lässt sich nur, wer spricht, nie der Text. Tastatur: Pfeile, Enter für die Auswahl, 0 = Regie, 1 bis 9 = Rolle, Strg+Enter übernimmt.
- Hat sich der Text inzwischen geändert oder stimmt ein Wort nicht, lässt sich nichts übernehmen. Übernehmen ist ein Schritt für Rückgängig.

**Freigeben.** Der eine Knopf oben rechts nennt beide Wege und wer danach was liest: einzelne Szenen ([story-writer.md](story-writer.md#szenen-freigeben)) oder das ganze Stück.

**Veröffentlichen.** Zeigt vorher, was sich ändert (neu, geändert, gestrichen, betroffene Rollen), und nimmt eine kurze Notiz an. Frei geschriebene Szenen nennt der Dialog; von ihnen geht nur hinaus, was schon gegliedert war. Es gibt keine Benachrichtigung an das Ensemble. Im Leser sind Zeilen, die sich in der neuesten Ausgabe geändert haben, dezent markiert.

**Verlauf.** Ausgaben mit Datum, Person und Notiz, ansehen, vergleichen, in die Arbeitsfassung holen.

**Tempo.** Ein Stück mit 2.000 Zeilen muss sich flüssig schreiben und scrollen lassen: nur die aktive Zeile ist ein Textfeld, eine Eingabe baut nur ihre Zeile neu. Auch eine neue Zeile baut nur sich selbst und was rundherum anders aussieht, unabhängig von der Länge des Stücks (`ui/watch.dart`).

## Frei schreiben in der App

Was eine freie Szene ist und was der Server dazu beiträgt, steht unter „Frei schreiben und gliedern“. Hier steht, wie die App damit rechnet.

**Eine Szene ist frei**, solange in `draft` mehr als Leerraum steht (`isFree`). Dann zählt überall ihr freier Text statt der Zeilen darunter: Seiten, Wörter, Dauer, Suchen und Ersetzen, Sprungsuche, Manuskript, Word, Markdown und Text. Dafür liest `freeLinesOf` ihn mit demselben Parser wie eingefügten Text; Namen am Anfang einer Rede zählen nicht als gesprochen, gedruckt wird, was dasteht. Hinweise gibt es zu einer freien Szene keine, nur `freeScenes` nennt sie. Wird eine Rolle umbenannt, folgt ihr Name auch hier. Rollenheft, Cue-Liste, Leseprobe und Besetzung kennen weiter nur gegliederte Zeilen.

**Das Blatt** (`ui/free`, `ui/desk/desk_sheet.dart`)

- Unter „Schreiben“ ist eine freie Szene ein einziges mehrzeiliges Textfeld (`RowKind.sheet`, `LinePart.sheet`) ohne Rollenspalte, Griffe und Zeilenart. Enter macht einen Absatz, Tab einen Abstand, Strg+Enter eine neue Szene; die Rücktaste am Anfang verbindet mit dem Blatt davor. Pfeiltasten, Rückgängig und Suche gehen über Blätter und Zeilen hinweg.
- `WritingDesk.isSheet` sagt, welche Szenen Blätter sind: freie, leere bei Vorgabe „frei“, und gegliederte, die man mit „Frei“ geöffnet hat. Diese zeigen `freeTextOf`; gespeichert wird erst mit der ersten Änderung. Vorgabe ist „frei“, wenn das Stück leer ist oder freie Szenen hat, sonst die letzte Wahl auf dem Gerät (`script_free:<Stück>`, mit dem Abmelden gelöscht).
- Der Umschalter „Frei“ / „Gegliedert“ steht am Szenenkopf und fehlt bei „Nur schreiben“. Hat die Szene eigenen freien Text, heißt die zweite Wahl „Gliedern“ und ruft `onStructure`; neue Szenen beginnen danach trotzdem frei. `EditorWorkspace` verbindet das mit `SceneStructuring`. Was das Gliedern gerade macht, zeigt `structureStatus` unter der Szenennummer; der Platz dafür entsteht nach oben, der Text darunter bleibt stehen (`ManuscriptListController.pin`).
- Nach dem Übernehmen steht die Schreibmarke am Rechner an derselben Stelle in den Zeilen, am Handy bleibt die Tastatur zu. Rückgängig bringt den freien Text und die Schreibmarke darin zurück (`_carets`).
- Wird ein Blatt leer, bleibt es ein Blatt. Stehen darunter noch Zeilen, kommen sie zurück, sobald man woanders weiterschreibt; ein Hinweis nennt es und nimmt es zurück.
- Ohne Titel stehen in Szenenliste, Szenenplan und Sprungsuche die ersten Worte (`firstWords`). In der Szenenliste bleibt das auch nach dem Gliedern so. Auf der Freigabeseite und vor dem Veröffentlichen stehen sie auch (`sceneBeginnings`), aber nur beim Besitzer: Es sind Worte aus dem Stück.
- Kommt Text von einem anderen Gerät, bleibt die Schreibmarke in ihrem Absatz (`movedCaret`) und die Zeile an ihrer Höhe im Fenster (`DeskPage.hold`).
- Ohne `scriptDraft` in `features` (`writesFreely`) ist nichts davon zu sehen.

**Gliedern** (`domain/free`)

- `freeTextOf` macht aus Zeilen freien Text, `applyStructure` aus einem Vorschlag wieder Zeilen, beides in einem Rückgängig-Schritt mit dem Leeren von `draft`. Hin und zurück ohne Änderung ändert nichts, auch bei zufälligen Szenen (`test/script_free_structure_test.dart`).
- `applyStructure` sucht zu jeder Zeile des Vorschlags die alte: erst gleiche, dann ähnliche, dann die am selben Platz. Sie behält ID, Randnotizen und Anmerkungen. Cues, die die Szene schon hat, stehen nicht im freien Text und bleiben neben den Zeilen, bei denen sie standen. Was für eine Zeile zu lang ist (20.000 Zeichen), verteilt es auf mehrere, möglichst an Absätzen.
- `planLocally` gliedert ohne Netz. `sure` heißt, dass keine Zeile geraten ist; nur dann braucht es keine Vorschau. Geratene Zeilen sind `unclear`.
- **Der Name vor einer Rede** fällt nur weg, wenn genau diese Rolle spricht. In „Emmi – komm her!“ ist „Emmi“ für EMMI die Bezeichnung und für ANNA ein Wort, das im Text bleibt (`StructuredLine.copyWith`). Das gilt auch, wenn die Zeile von Hand einer anderen Rolle gegeben wird. Sagt jemand oben in der Vorschau „Das ist BENNO“ zu einer neuen Rolle BENNI, bleibt „Benni“ eine Bezeichnung, jetzt für BENNO (`meant`).
- **„LICHT: …“** und jede andere Bezeichnung, die der Parser beim Einfügen kennt, macht aus einer Zeile einen neuen Cue, auch in Klammern (`cueIn`). Heißt eine Rolle so, spricht sie. Mit Strich statt Doppelpunkt kann es ein Satz sein („Musik – die braucht man hier“): Dann ist es Regie und unklar, und die Vorschau bietet den Cue an. Für Codex ist beides Regie; `planFrom` sucht darin die Cues, die das Gerät liest, auch wenn eine Zeile der Antwort mehrere umfasst oder in einem endet. Wird ein Cue zu Regie oder Rede, steht die Bezeichnung wieder im Text, und wegfallen darf nur die der gewählten Art (`labelsCue`).
- **Das letzte Netz** ist `sameWords`: Die Vorschau vergleicht nach jeder Änderung neu, und `applyStructure` übernimmt nichts, was nicht zum freien Text passt. Kürzel wie „TL“ für TANTE LOTTE zählen als Bezeichnung, ein Tippfehler nicht. Zufällige Folgen von Änderungen prüft `test/free_structure_words_test.dart`, mit einer eigenen Rechnung.
- `planFrom` prüft die Antwort des Servers noch einmal gegen den gesendeten Text (`sameWords`). Fehlt ein Wort, gibt es keinen Vorschlag. `unclear` ist hier eine Zeile, die das Gerät sicher anders gelesen hat, und die erste einer neuen Rolle, deren Name nicht eindeutig dasteht.
- `splitScenes` trennt an Szenenüberschriften. Eingefügtes mit Zeilen kommt nie in eine freie Szene, sondern in eine neue dahinter.

**Der Lauf** (`state/scene_structure.dart`). `SceneStructure` hält je Szene einen Lauf und fragt alle zwei Sekunden nach. Ohne Verbindung fragt es rund zwei Minuten weiter. Kennt der Server den Lauf nicht mehr, etwa nach einem Neustart, beginnt es einmal von vorn. Bricht jemand ab oder schließt den Editor, erfährt es der Server. `isOutdated` sagt, dass die Szene inzwischen anders lautet als gesendet; dann darf nichts übernommen werden. Ob es gerade geht, steht als `structure` an `source` und `changes`.

**Abgleich.** Freier Text wird wie jedes Feld gesendet, Rückgängig fasst Tippen zusammen wie bei Karten. Im Protokoll auf dem Gerät steht von mehreren Fassungen in Folge nur die letzte. Bei einem Konflikt bleiben beide Fassungen erreichbar, und was nicht gesendet werden konnte, steht bei den ungesendeten Texten.

Bekannte Grenzen, wenn zwei gleichzeitig arbeiten:

- Löschen ohne Rückgängig gewinnt. Was jemand zur selben Zeit in die Szene oder Zeile geschrieben hat, ist mit ihr weg.
- Wer das Teilen einer Szene rückgängig macht, während jemand in der zweiten Hälfte schreibt, nimmt dessen Text nicht sicher mit.
- Schalten zwei im selben Moment dieselbe Szene zwischen Frei und Gegliedert um und macht einer davon mehrfach rückgängig, kann Text fehlen oder doppelt dastehen.
- Tippen zwei mit weniger als zwei Sekunden Abstand im selben Text, gelten beide Eingaben als ein Schritt: Rückgängig nimmt dann auch die Worte des anderen mit.
- Ungesehene Zeilen bringt erst die App ab 0.24 mit zurück, und auch sie nicht, wenn sie dabei das ganze Stück neu laden muss, etwa weil jemand gerade eine Ausgabe wiederhergestellt hat.

**Tempo.** Ein Buchstabe im freien Text meldet nur `draft(sceneId)`, nicht `structure`, und rechnet nichts am übrigen Stück neu (`test/script_free_speed_test.dart`, 100 Szenen, 1.000 Zeilen).

## Aufteilung im Code

| Bereich | Ort |
| --- | --- |
| Server: Wege | `server/src/script-routes.mjs` |
| Server: Datenbank, Speichern, Ausgaben, Wiederherstellen, Übernahme | `server/src/script-source.mjs` |
| Server: Modell und Ops, rein im Speicher | `server/src/script-ops.mjs` |
| Server: Gliedern, Läufe, Prompt | `server/src/scene-structure.mjs` |
| Server: Wortgarantie, Platzhalter für Namen, rein im Speicher | `server/src/scene-words.mjs` |
| Server: Änderungen unter freiem Text mitnehmen, rein im Speicher | `server/src/free-text.mjs` |
| Server: Auftragsordner | `server/src/ai-desk.mjs` |
| Server: veröffentlichtes Dokument, Rohzeilen zur Quelle | `server/src/script-document.mjs` |
| Server: Tests, erfundenes Beispielstück | `server/test/script-*.test.mjs`, `scene-words.test.mjs`, `scene-structure.test.mjs`, `server/fixtures/example-script.mjs` |
| Quelle, Ops, Rückgängig, Abgleich, Einfügen-Erkennung, Auswertung, Prüfung | `lib/features/script_editor/domain`, `…/state`, `…/data` |
| Oberfläche des Editors | `lib/features/script_editor/ui`; Rahmen, Reiter, Startseite und Wege in `…/ui/workspace` |
| Das Blatt: Textfeld, Szenenkopf, Umschalter, Verteilen auf Szenen | `…/ui/free`, `…/ui/desk/desk_sheet.dart` |
| Szenenplan, Randnotizen, Besetzung, Leseprobe, Drucken | `lib/features/script_editor/ui/planning`, `…/domain/planning` |
| Seiten: Umbruch, Schriftmaße, gemerkte Norm | `…/domain/planning/page_layout.dart`, `page_type.dart`, `page_format.dart`, `…/state/page_format_store.dart` |
| Freier Text: lesen, gliedern, einsetzen, Lauf beim Server | `…/domain/free`, `…/state/scene_structure.dart`, `…/data/scene_structuring.dart` |
| Übersicht: Namen und Rollen in Regieanweisungen, Zuordnung | `…/domain/planning/ensemble_names.dart`, `ensemble_plan.dart` |
| Übersicht: Seite, Ansichten, Ausdruck | `…/ui/dialogs/overview_screen.dart`, `…/ui/planning/ensemble_*.dart`, `…/ui/planning/printing/ensemble_printout.dart` |
| Export als Word, Markdown und Text | `…/domain/export`, `…/ui/planning/export_options.dart`, `…/ui/planning/printing/export_file.dart` |
| Figuren, Stränge, Notizbuch, Stoff | `…/ui/story`, `…/domain/story`, siehe [story-writer.md](story-writer.md) |
| Cue-Liste: Zählung, Seite, Tabelle, Ausdruck | `lib/features/scripts/domain/cue_list.dart`, `…/ui/cue_list_screen.dart`, `…/data/cue_table.dart`, `…/data/cue_list_pdf_exporter.dart` |
| Leser, Produktionen, Rechte, Einstieg in den Editor | `lib/features/scripts`, `lib/features/productions`, `lib/features/accounts` |

Die Nahtstelle zwischen Zustand und Oberfläche ist `lib/features/script_editor/domain/script_editor.dart`. Ein Dialog, der ein Textfeld speichert, nimmt dafür `writeText` mit dem Text, den er beim Öffnen gezeigt hat; so überschreibt er nichts, was inzwischen jemand anders geändert hat.

**Ungesendetes auf dem Gerät.** Jede Sitzung des Editors legt ab, was der Server noch nicht hat und was zu entscheiden ist, unter einem eigenen Schlüssel (`script_open:<Stück>/<Sitzung>`, Text aus gelöschten Entwürfen unter `script_lost:…`), getrennt vom übrigen Konto, damit es das Abmelden übersteht. Zwei Tabs desselben Browsers kommen sich so nicht in die Quere.

**Die Kopie des Drehbuchs** (`script_source:…`, `script_log:…`) geht nach dem nächsten vollständigen Abgleich, sobald das Konto das Stück nicht mehr bearbeiten darf, auch wenn niemand den Editor öffnet. Nach einem Fehler, ohne Verbindung und ohne Stückliste (`scriptService.available: false`) bleibt sie. Wartet noch ungesendeter Text, entscheidet zuerst der Versand im Hintergrund darüber: So steht beim Kopieren dabei, zu welcher Szene und Rolle er gehört.

- Eine Sitzung hält eine Sperre auf ihren Schlüssel, solange sie lebt (Web Locks, sonst ein Zeitstempel im `localStorage`, der nach drei Minuten Stille als erloschen gilt; `data/session_claim*.dart`).
- Beim Öffnen, beim Versand im Hintergrund und danach jede Minute übernimmt eine Sitzung die Ablagen, deren Sperre frei ist. Die alte Ablage verschwindet erst, wenn ihr Inhalt in der eigenen steht.
- Gilt eine lebende Sitzung doch einmal als erloschen, senden beide. Pakete behalten ihre ID, und bei `exists` mit anderem Text wird die eigene Fassung nachgesendet, wenn sie nur mehr enthält, sonst ein Konflikt.

Echte Drehbuchtexte gehören nicht ins Repository, auch nicht als Testdaten.
