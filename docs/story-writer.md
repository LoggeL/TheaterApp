# Story Writer

Der Drehbuch-Editor ist mehr als die Seite, auf der geschrieben wird: Hier entsteht das Stück, vom ersten Einfall bis zur letzten Zeile. Dieses Dokument legt fest, was neben dem Text entsteht: Stoff, Figuren, Stränge, Aufbau, Zeitleiste und Notizbuch. Für Text, Veröffentlichen und Abgleich gilt [script-editor.md](script-editor.md).

## Grundsätze

- **Für Sebastian gemacht.** Er denkt mal in Figuren, mal in Bildern, mal in einem einzelnen Satz. Jeder Einstieg ist gleich gut, und nichts ist Pflicht: kein Feld, keine Reihenfolge, keine Besetzung.
- **Erst festhalten, dann einordnen.** Ein Gedanke braucht einen Tastendruck und keinen Platz. Einordnen lässt er sich später.
- **Eine Welt.** Eine Figur ist überall dieselbe: im Bogen, in den Beziehungen, im Strang und im Manuskript. Was zusammengehört, ist verlinkt und einen Klick entfernt.
- **Neben dem Text.** Beim Schreiben steht rechts, was die Szene leisten soll. Planen und Schreiben sind keine zwei Programme.
- **Die Story gehört dem, der sie schreibt.** Niemand sonst sieht davon etwas, auch kein Admin, und freigeben lässt sie sich nicht. Nichts davon wird veröffentlicht, auch keine Rollennamen aus Einfällen. Näheres unter „Wer was sieht“.
- **Nichts geht verloren.** Es gelten dieselben Regeln wie für den Text: automatisch gespeichert, offline weiterschreiben, Rückgängig, bei gleichzeitigen Änderungen beide Fassungen zur Wahl.

## Wer was sieht

Eine Story gehört genau einem Konto. Beginnen kann sie nur, wer das Recht `author` („Autor“) hat, siehe [auth-and-approval.md](auth-and-approval.md). Admins haben es nicht von selbst, und auch mit dem Recht sehen sie nur eigene Storys. Die Regeln stehen in `server/src/story-access.mjs`.

- **Besitz.** Legt ein Autor ein Stück an oder beginnt er das Drehbuch zu einer vorhandenen Produktion, gehört ihm die Story sofort, auch ohne eine einzige Karte. Bei einem Stück ohne Story gehört sie dem Autor, der die erste Karte schreibt. Besitz hängt am Konto, nicht an der Person: Wer einer Person ein anderes Konto zuordnet, öffnet damit nichts.
- **Drei Gruppen.** Der **Autor** schreibt allein. **Reviewer** sucht er namentlich aus; sie lesen die Szenen, die er für Reviewer oder für das Ensemble freigibt, ändern nichts und können etwas dazu anmerken. Das **Ensemble** sind alle freigegebenen Konten, auch später dazukommende: dieselben, die ein veröffentlichtes Stück lesen. Es liest, was für das Ensemble freigegeben ist, mehr nicht.
- **Freigeben lassen sich nur Szenen** (Editor, Knopf „Freigeben“ → „Szenen freigeben …“, nur für den Besitzer), siehe unten. Notizbuch, Figuren, Beziehungen, Wunschbesetzung, Szenenbögen, Stränge, Aufbau, Zeitleiste und Stoff sieht immer nur der Besitzer, ganz oder gar nicht: Der Server nennt ihm in `story.areas` alle Bereiche (`storyAreas`, `StoryArea`), jedem anderen keinen (`StoryAccess.hasStory`). Einen Co-Autor gibt es nicht.
- **Ohne Story** ist der Editor, was er vor ihr war: Text, Szenen, Rollen. So öffnen ihn alle mit dem Recht `script` bei Stücken, die offen sind. Auch Word-Datei, Druck und Ensemble-Übersicht enthalten dann nichts aus der Story (`visibleSource`).
- **Private Entwürfe** (von einem Autor begonnen, nie veröffentlicht) sieht nur der Besitzer, sie stehen auch in keiner Liste für Admins. Einzelne Szenen daraus kann er zu lesen geben. Veröffentlichen und löschen kann sie nur er.
- **Nach der ersten Ausgabe** lesen alle die Ausgabe, und die Arbeitsfassung bleibt, wie sie war: privat (`script_copies.private`). Editor, Verlauf, Sicherungen, Randnotizen, Ablage und ob es Unveröffentlichtes gibt, erfährt weiter nur der Besitzer. Alle anderen, auch Reviewer und Admins, bekommen auf jede Frage danach dieselbe Antwort (`404 private_script`). Der Autor muss dafür nichts einstellen, und öffnen kann er sie nicht. Mit dem Recht `script` oder `cues` lassen sich nur die Cues der Ausgabe ändern ([script-editor.md](script-editor.md), „Nur Cues“).
- **Stücke von vor 0.23.** Was veröffentlicht oder offen war, bleibt für alle mit dem Recht `script` offen, private Entwürfe bleiben privat, auch nach ihrer ersten Ausgabe. Bis 0.22 sperrte die erste Karte eines Autors auch die aus, die einen Entwurf angelegt oder schon darin geschrieben hatten; solche Entwürfe sind für alle mit dem Recht `script` wieder offen, die Karten bleiben zu. Text von Mitschreibenden öffnet nichts. Das entscheidet der Server beim ersten Start einmal je Stück (`decideCopies`).
- **Freigaben von vor 0.23.** Wer mitschreiben durfte, ist beim ersten Start Reviewer (`takeOverAccess`). Zu lesen hat er dadurch noch nichts: Von selbst wird keine Szene für jemanden sichtbar. Wer nur Bereiche gelesen hat, verliert sie. Was ein Mitschreibender noch nicht gesendet hatte, bietet die App zum Kopieren an.
- **Drehbuch zu einer vorhandenen Produktion.** Die Produktion sehen weiter alle, und Admins verwalten sie wie immer: umbenennen, besetzen, archivieren. Am Drehbuch ändert das nichts. Dass es eins gibt, erfahren nur der Besitzer und wem er etwas daraus zu lesen gibt; für alle anderen ist es eine Produktion ohne Drehbuch. Wer dort selbst eins beginnen oder übernehmen will, bekommt `409 secret_script`, ohne Namen und Inhalt. Schreibt ein Autor erst später die erste Karte in einen offenen Entwurf oder ein offen begonnenes Drehbuch, wird es nur privat, wenn sonst niemand es angelegt oder darin geschrieben hat. Sonst gehören ihm die Karten, und das Drehbuch bleibt offen: Die anderen schreiben, veröffentlichen und löschen wie vorher. Löschen nimmt dann auch die Karten mit.
- **Das Recht kommt später.** Bekommt ein Konto `author`, gehen seine nie veröffentlichten Entwürfe ohne Besitzer an es über (`script_sources.created_by` ist die Person des Kontos), auf jedem Weg, der Rechte vergibt, und für vorhandene Autoren beim Start des Servers (`claimDrafts`). Hat jemand anderes darin geschrieben, bleibt der Entwurf offen wie bisher: Niemand verliert den Zugang zur eigenen Arbeit. Er bleibt es auch, wenn der Anfang des Verlaufs schon gelöscht ist (nach 90 Tagen), denn dann lässt sich das nicht mehr feststellen.
- **Was der Server nicht herausgibt, steht auch nicht auf dem Gerät.** `source`, `ops` und `changes` enthalten Karten nur für den Besitzer. Ändert sich, wem sie gehören, oder das Recht, laden alle Geräte die Quelle neu (`reset`), und die Kopie auf dem Gerät wird ersetzt. Das gilt auch für Apps vor 0.21. Eine Kopie, die 0.20.0 gespeichert hat, zeigt die App nicht mehr an, bevor der Server gesagt hat, was darin sichtbar ist.
- **Selbst Geschriebenes bleibt.** Was ein Gerät erst nach dem Entzug sendet, lehnt der Server mit `missing` ab, ohne zu verraten, was dort steht. Die eigenen Worte bietet der Editor zum Kopieren an.
- **Wird das Konto des Besitzers gelöscht,** bleibt die Story geschlossen. Niemand erbt sie. „Personen & Zugänge“ warnt davor (`stories` in `/admin/accounts`). Ein nie veröffentlichtes Drehbuch bleibt mit ihr geschlossen, und zu einer vorhandenen Produktion lässt sich dann auch kein neues beginnen. Dasselbe gilt, solange dem Besitzer das Recht fehlt.
- **Ein veröffentlichtes Stück ohne seinen Autor** (Konto gelöscht oder gesperrt, Person nicht mehr aktiv, Recht entzogen) bleibt lesbar. Von selbst öffnet sich nichts; kommt der Autor oder das Recht zurück, ist alles wie vorher. Muss jemand anderes daran weiterarbeiten, wählt ein Admin in der Produktion „Drehbuch weiterführen“ (`reopen`): Eine neue, offene Arbeitsfassung beginnt beim Text der letzten Ausgabe. Die bisherige mit Randnotizen und Ablage wird ungelesen als Sicherung beiseitegelegt (`sealed`), ebenso die älteren Sicherungen. Sehen und zurückholen kann sie nur der Besitzer, sobald er das Recht wieder hat. Karten bleiben, wo sie sind, und bleiben zu.
- **Storys aus 0.20.0** gehören dem, der die erste Karte geschrieben hat. Lässt sich das nicht mehr feststellen, sind sie für alle zu (`assignStories`).

**Was nicht dazugehört.** Randnotizen (`notes`), Szenentitel mit Zusammenfassung, Rollen mit Kurzbeschreibung und der Text selbst gehören zur Arbeitsfassung, nicht zur Story: Ist sie offen, sehen sie alle mit dem Recht `script`, ist sie privat, nur der Besitzer.

**Grenze.** Karten und Arbeitsfassung liegen unverschlüsselt in der Datenbank. Wer Zugang zum Server oder zu seinen Sicherungen hat, kann sie dort lesen. Die Regeln oben gelten für alles, was über die App und ihre Schnittstelle geht.

## Szenen freigeben

Jede Szene hat genau einen von drei Zuständen: **nur du** (die Vorgabe), **Reviewer** oder **Ensemble**. „Ensemble“ schließt die Reviewer ein, und auch dort können sie anmerken. Alle Reviewer eines Stücks lesen dieselben Szenen; eine Auswahl für einzelne Personen gibt es nicht. Was gespeichert ist, steht in `server/src/scene-shares.mjs`, die Anmerkungen in `story-remarks.mjs`.

- **Die Seite „Freigeben“** zeigt alle Szenen mit ihrem Zustand und darunter die Reviewer. Man wählt eine, mehrere oder alle Szenen, dann, wer sie liest; vor dem Knopf steht, welchen Text diese Personen danach lesen. Eine Szene lässt sich auch aus ihrem Menü freigeben und ist dann schon gewählt.
- **Frei geschriebene Szenen** werden erst gegliedert. Solange lassen sie sich auf der Seite nicht wählen, ein Tipp führt zur Szene. War eine schon freigegeben, lesen ihre Leser den letzten gegliederten Stand weiter; zurücknehmen lässt sie sich.
- **Gelesen wird ein Stand, nie die Arbeitsfassung.** Beim Freigeben hält der Server fest, wie die Szene gerade ist. Alle, die sie haben, lesen dasselbe. Neue Worte sehen sie erst, wenn der Autor sie wieder freigibt („Neuen Stand freigeben“). `changed` sagt ihm, dass sich etwas geändert hat, das man lesen würde: Zeilen, Titel, Rollennamen. Nummer, Randnotizen und Inhalt zählen nicht. Die App gibt immer den Text von jetzt frei, auch wenn eine geänderte Szene von den Reviewern an das Ensemble geht. Hat sich nichts geändert, behält der Stand sein Datum.
- **Nummer und Reihenfolge** sind die des Stücks von jetzt, damit alle von derselben Szene sprechen, auch nach „Neu nummerieren“.
- **Neue Szenen** sieht zuerst immer nur der Autor.
- **Ablage:** Solange eine Szene dort liegt, liest sie niemand, und sie lässt sich nicht freigeben. Kommt sie zurück, ist sie wieder da.
- **Gelöscht** ist sie auch für Leser weg, samt Freigabe. Das gilt auch, wenn das Zurückholen einer Ausgabe sie entfernt. Kommt sie mit Rückgängig wieder, muss der Besitzer sie neu freigeben.
- **Zusammengeführte und umbenannte Rollen** heißen für Leser wie im Stand. Wem eine Rolle gehört, stimmt trotzdem.
- **Veröffentlichen** löscht alle Stände, denn jetzt lesen alle die Ausgabe. Bei einer Teilausgabe (`publishscenes`) werden nur die Stände der dabei neu veröffentlichten Szenen gelöscht; freigegebene Stände anderer Szenen bleiben erhalten. Wer welche Szenen liest, bleibt gewählt. Einen neuen Stand gibt es erst mit „Neuen Stand freigeben“, nicht schon, wenn ein Reviewer dazukommt: Sonst sähen andere unveröffentlichten Text, ohne dass es jemand wollte.
- **Zurückgenommen** ist eine Szene sofort zu, auf den Geräten mit dem nächsten Abgleich. Beim nächsten Mal fängt sie neu an.
- **Von allem anderen erfahren Leser nichts:** keine Randnotizen, Karten, Zusammenfassungen, keine anderen Szenen und nicht, wie viele es sind, keine Rolle, die in ihren Szenen nicht vorkommt, und keine Wunschbesetzung. Jede Szene wird für sich zu einem Dokument, deshalb verraten auch die automatischen Mikrofon-Cues nichts. Eine Szene, die es gibt und die jemand nicht hat, sieht aus wie eine, die es nicht gibt.
- **Cue-Liste:** Haben ihre Szenen Cues, können auch Leser sie als Liste öffnen (Menü oben rechts). Sie entsteht auf dem Gerät nur aus diesen Szenen, und die Nummern zählen nur darin; sie verraten also nicht, was davor steht, und stimmen nicht mit denen des ganzen Stücks überein. Automatische Mikrofon-Cues fehlen, und drucken oder speichern lässt sie sich nicht.
- **Eigene Rollen** (`myRoleIds`) kommen nur aus der Besetzung der Produktion (einschließlich gemerkter früherer Besetzungen der eigenen Person, wenn eine Rolle vorübergehend nur in unveröffentlichten Szenen steht). Wer die anderen spielt, steht nur dabei, wenn die Person die Produktion ohnehin sieht.
- **Eine Mitteilung** bekommen nur Reviewer und nur, wenn sie zum ersten Mal etwas zu lesen haben: „Sam hat dir Szenen aus einem Stück freigegeben.“ Den Titel nennt sie nicht, weil Admins die Liste der Mitteilungen sehen. Das Ensemble bekommt keine; die Szenen stehen unter „Drehbücher“ bei „Für dich freigegeben“.

**Anmerkungen** schreiben nur Reviewer, zu einer Zeile oder zur ganzen Szene, solange sie die Szene haben. Jede ist höchstens 2.000 Zeichen lang, je Person und Stück gehen 500. Der Server merkt sich den Wortlaut der Zeile (`quote`, höchstens 300 Zeichen, danach „…“) aus dem Stand, den die Person gelesen hat. Reviewer sehen nur ihre eigenen und ob sie erledigt sind; schreiben sie eine erledigte um, ist sie wieder offen. Der Besitzer sieht alle mit Namen, an der Stelle im Text und unter „Notizen“, und hakt sie ab; sonst sieht sie niemand, auch kein Admin. Endet die Freigabe oder erscheint das Stück, bleiben sie beim Autor. „Anmerkung“ heißen sie, weil es im veröffentlichten Drehbuch schon Kommentare gibt, und die lesen alle. Wird eine Person gelöscht, steht dort „Ehemaliges Mitglied“. Wird ihr Konto gelöscht, bleibt ihr Name, aber kein neues Konto findet die Anmerkungen wieder.

## Schnittstelle

| Weg | Zweck |
| --- | --- |
| `GET /stories?scenes=1` | `{ stories: [{ productionId, title, subtitle, by, reviewer, scenes, updatedAt }] }`: Stücke mit Szenen, die das eigene Konto lesen darf. `scenes` sagt, wie viele, `reviewer`, ob es anmerken kann. Ohne `scenes=1` fragen Apps bis 0.21.1 nach Bereichen: `{ stories: [] }` |
| `GET /productions/:id/story?scenes=1` | Dazu `myRoleIds`, `script` (wie `GET …/script`, je Szene `releasedAt`) und `remarks`, die eigenen: `[{ id, sceneId, blockId, quote, text, at, done }]`. Sonst, und immer ohne `scenes=1`, `404 not_shared` |
| `GET /productions/:id/story/shares` | Nur für den Besitzer (sonst `404 not_your_story`): `{ people: [{ id, name }], reviewers: [{ id, name }], scenes: [{ id, readers, at, changed, published? }] }`. `people` sind alle, die Reviewer sein können. `scenes` nennt nur freigegebene, `readers` ist `review` oder `all`; ohne `at` lesen alle die Szene, wie sie veröffentlicht ist. Bei Teilausgaben nennt `published`, ob die Szene in der aktuellen Ausgabe steht |
| `PUT /productions/:id/story/shares` `{ scenes: [{ id, readers }], reviewers: [{ id, reviews }], release: [id], seq }` | Ändert nur, was genannt ist, alles oder nichts; `readers: null` nimmt zurück, `release` gibt den Text von jetzt frei. Mit `seq` lehnt der Server neuen Text mit `409 version_conflict` ab, wenn seither jemand geschrieben hat. Antwort wie `GET`. `400 unknown_scene`, `parked_scene` und `unshared_scene` (neuer Stand für eine Szene, die niemand hat) |
| `PUT /productions/:id/story/shares` `{ personId, areas, writes }` | Von Apps bis 0.21.1. Alles entziehen geht noch, alles andere lehnt der Server mit `409 app_outdated` und einem Satz dazu ab |
| `POST /productions/:id/story/remarks` `{ id, sceneId, blockId, text }` | Legt eine Anmerkung an oder ändert die eigene mit dieser `id`, `{ remark }`. Nur für Reviewer (sonst `403 not_a_reviewer`). `blockId` ist `null` für die ganze Szene. `409 line_gone`, wenn der Stand die Zeile nicht (mehr) hat, auch bei automatischen Mikrofon-Cues |
| `DELETE /productions/:id/story/remarks/:id` | Löscht eine eigene, `{ ok: true }` |
| `GET /productions/:id/story/remarks` | Alle, dazu `by: { id, name }`. Nur für den Besitzer (sonst `404 not_your_story`) |
| `PUT /productions/:id/story/remarks/:id/done` `{ done }` | Hakt eine ab oder öffnet sie wieder, `{ remark }` |

`script/source`, `script/ops` und `script/changes` nennen dazu `story: { owner, writes, areas }`, `areas` enthält alle Bereiche oder keinen. Fehlt `story`, ist der Server älter und alles offen. Dem Besitzer nennen `source` und `changes` außerdem `remarks`: eine Zahl, die mit jeder Änderung an Anmerkungen steigt. Dann holt der Editor sie neu. Feature-Flags: `sceneShares` für Szenen und Anmerkungen; `storyShares` sagt noch, dass es das Recht `author` gibt, und Apps bis 0.21.1 zeigen damit ihre alte Seite.

## Datenmodell: Karten

Alles steht in einer Liste `cards` der Quelle, neben `roles`, `scenes`, `blocks` und `notes`:

```json
{ "id": "…", "kind": "beat", "title": "Der Schlüssel ist weg", "strand": "…", "scene": "K7M4X", "order": "k", "rev": 3 }
```

Leere Felder fehlen. `kind` steht fest, sobald es die Karte gibt.

| `kind` | Was es ist | ID | Eigene Felder |
| --- | --- | --- | --- |
| `concept` | Stoff, einmal je Stück | `concept` | `logline`, `premise`, `theme`, `tone`, `world`, `genre`, `audience`, `minutes`, `structure`; `text` ist das Exposé |
| `page` | Seite im Notizbuch | UUID | `folder`, `pinned`; `state`: leer, `question`, `task` |
| `figure` | Bogen einer Figur | `figure:<Rollen-ID>`, bei Einfällen UUID | `role`, `people`, `guest`, `weight` (`main`, `side`, `small`), `age`, `job`, `look`, `traits`, `want`, `need`, `fear`, `secret`, `past`, `voice`, `arc` |
| `scene` | Szenenbogen | `scene:<Szenen-ID>` | `scene`, `goal`, `conflict`, `turn`, `outcome`, `level` (Spannung `1` bis `5`) |
| `strand` | Handlungsstrang | UUID | `question`, `stakes`, `conflict`, `outcome`, `weight` |
| `beat` | Schritt eines Strangs | UUID, aus einer Vorlage `<Strang-ID>:<Vorlage>:<Nummer>` | `strand`, `scene`, `step` (`setup`, `turn`, `climax`, `end`) |
| `act` | Akt, ab seiner ersten Szene | UUID | `scene` |
| `relation` | Beziehung zweier Figuren (`links`) | UUID | `back` (die Sicht der zweiten) |
| `event` | Ereignis in der Welt des Stücks | UUID | `when`, `scene` (falls es gezeigt wird) |

Alle Karten: `title`, `text`, `order`, `color`, `state`, `done`, `links`.

- **Fünf Arten von Feldern** (`cardFields` in `story_card.dart`, dieselbe Liste in `script-ops.mjs`): Text (5.000 Zeichen, `text` 20.000), Zeile (300), Auswahl (200), Schalter, Liste (200 Einträge). Bei Text und Zeile stehen nach einem Konflikt beide Fassungen zur Wahl, sonst gilt, was zuerst ankam.
- **`order`** ist ein Platz zwischen zwei anderen (`story_rank.dart`). Umsortieren ändert nur die eine Karte.
- **`links`** verweisen mit `role:<ID>`, `scene:<ID>` oder `card:<ID>`. Ein Verweis auf etwas Gelöschtes bleibt stehen, wird nicht gezeigt und gilt wieder, wenn es zurückkommt. Der Server prüft Verweise nicht.
- **Figuren ohne Rolle** sind Karten ohne `role`. Erst „Ins Stück übernehmen“ legt die Rolle an. So steht kein Einfall in der Rollenliste des Ensembles.
- **Kurzbeschreibung einer Rolle** bleibt `roles[].description`, der Bogen ergänzt sie.
- **`role.merge`** nimmt die Karten mit: Verweise zeigen auf die Zielrolle, und der Bogen wandert dorthin. Hat sie schon einen, bleibt der andere als Figur ohne Rolle stehen, mit dem alten Namen als Titel. Der Server nennt das in `batches` als `card.update`. Schreibt ein Gerät danach noch für die alte Rolle, landet auch das bei der Zielrolle.
- **Grenze:** 5.000 Karten je Stück.

| Op | Felder |
| --- | --- |
| `card.insert` | `id`, `kind` und alle Felder, die nicht leer sind |
| `card.update` | `id`, `rev`, `set` |
| `card.delete` | `id` |

`rev`, Ablehnungen und Wiederholungen wie bei allen Einträgen. Einen unbekannten `kind` lehnt der Server nur für diese Karte ab (`invalid`). Karten zählen nie als unveröffentlichte Änderung. Ausgaben und Sicherungen enthalten keine Karten, Wiederherstellen lässt sie stehen. Nur Verweise auf eine Rolle, die danach unter anderer Kennung denselben Namen trägt, folgen dieser. Apps vor 0.20 kennen `card.*` nicht und laden dann die Quelle neu. Ein Server ohne Karten lehnt `card.*` mit 400 ab: Er muss vor der App oder mit ihr ausgeliefert werden.

**Verlauf klein halten.** Ein langer Text geht beim Tippen jede Sekunde ganz zum Server. Folgt auf ein Paket, das nur Texte und Zeilen einer Karte ändert, eines derselben Person mit denselben Feldern derselben Karte, leert der Server die Ops des früheren.

**Wunschbesetzung.** `people` (IDs von Mitgliedern, Favorit zuerst) und `guest` (frei) sagen, wen sich jemand beim Schreiben vorstellt. Das ist nicht die Besetzung der App: Niemand wird benachrichtigt, und sehen kann es nur der Autor. Verlässt jemand das Theater, entfernt der Server die Person aus allen Karten, auch aus Verlauf und Gelöschtem. Offene Geräte erfahren das als `card.update` eines eigenen Pakets. IDs, zu denen es kein Mitglied gibt, streicht er beim Speichern, damit weder Rückgängig noch ein Gerät ohne Netz jemanden zurückbringt.

## Ansichten

Oben stehen: **Schreiben · Szenen · Figuren · Stränge · Notizbuch · Stoff**. Jede Ansicht merkt sich, wo man war.

**Stoff.** Eine ruhige Seite wie das Deckblatt einer Stoffmappe: ein Satz, Prämisse, Thema, Ton, Welt, Exposé. Daneben der Stand des Stücks: Dauer gegen Plan, Szenen nach Stand, offene Fragen und Aufgaben, dramaturgische Hinweise. Jeder Hinweis führt zu seiner Stelle.

**Notizbuch.** Links Mappen und Seiten mit Suche, rechts die Seite. Schreiben wie auf Papier, ohne Formular. Eine Seite kann angeheftet, mit Figuren, Szenen und Strängen verknüpft und als offene Frage oder Aufgabe markiert werden. Aus einer Seite wird mit einem Griff eine Figur, ein Schritt oder eine Szene.

**Figuren**, mit drei Seiten:

- *Bögen:* links alle Figuren, erst die Rollen, dann die Einfälle; rechts der Bogen. Oben Name, Gewicht und „Kurz gesagt“, dann Antrieb (will, braucht, fürchtet, Geheimnis), Herkunft, Auftreten, Entwicklung. Leere Felder drängen sich nicht auf. Fragen helfen weiter, wenn einem nichts einfällt. Darunter Beziehungen, Stränge, Notizen, gemeinsame Szenen und alle Zeilen.
- *Beziehungen:* ein Netz der Figuren. Zwei verbinden, sagen, was sie einander sind, und zwar von beiden Seiten.
- *Wunschbesetzung:* wer wen spielen könnte. Freiwillig. Zeigt, wer in einer Szene zwei Rollen hätte.

**Stränge**, mit drei Seiten:

- *Stränge:* ein Raster. Spalten sind die Szenen, Zeilen die Stränge, darin die Schritte als Karten. Was keine Szene hat, liegt bereit und lässt sich hineinziehen. Man sieht, wo ein Strang abreißt.
- *Aufbau:* Akte, Spannungsbogen und Vorlagen (Dreiakter, Fünfakter, Heldenreise, Vier Teile). Eine Vorlage legt Schritte an, sie schreibt nichts vor.
- *Zeitleiste:* was in der Welt des Stücks wann geschieht, auch vor dem ersten Vorhang.

**Szenen.** Der Szenenplan wie bisher, dazu auf jeder Karte die Stränge und aufklappbar der Szenenbogen: Ziel, Widerstand, Wendung, Ausgang, Spannung. Akte gliedern den Plan.

**Schreiben.** Die Spalte rechts bekommt den Reiter „Story“: was die Szene soll, welche Schritte noch zu erzählen sind (abhakbar), wer dabei ist und wie diese Figuren sprechen, dazu passende Notizen. Strg/Cmd+J hält überall einen Gedanken fest.

**Stoffmappe.** Unter „Drucken & Exportieren“ gibt es alles außer dem Manuskript als PDF oder Text: Stoff, Figuren, Beziehungen, Stränge, Szenen, auf Wunsch das Notizbuch. Beim Manuskript lässt sie sich unter „Mehr“ an die Word-Datei anhängen, dann ohne Wunschbesetzung.

## Aufteilung im Code

| Bereich | Ort |
| --- | --- |
| Karten, Felder, Plätze | `domain/story/story_card.dart`, `story_rank.dart` |
| Lesesicht: Figuren, Stränge, Akte, Verweise | `domain/story/story_book.dart` |
| Alle Änderungen | `domain/story/story_edits.dart` |
| Szenen verschieben, ohne dass Akte mitwandern | `domain/story/scene_order.dart` |
| Bezeichnungen, Kürzen von Texten | `domain/story/story_words.dart`, `story_text.dart` |
| Dramaturgische Hinweise, Vorlagen, Suche, Stoffmappe, Wunschbesetzung | `domain/story/` |
| Wer was sieht | `domain/story/story_access.dart`, `ScriptEditor.access`; welche Ansichten es gibt: `EditorView.openFor` in `ui/workspace/workbench.dart` |
| Freigeben | `ui/story/sharing/` |
| Wege zwischen den Seiten | `ui/story/story_desk.dart` |
| Gemeinsame Bausteine | `ui/story/kit/` |
| Seiten | `ui/story/<Seite>/` |
| Server | `server/src/script-ops.mjs`, `script-source.mjs`, `story-access.mjs`, `scene-shares.mjs`, `story-remarks.mjs` |
| Tests, erfundene Beispielgeschichte | `test/story_*.dart`, `test/story_fixture.dart` |
