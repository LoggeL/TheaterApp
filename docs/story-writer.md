# Story Writer

Der Drehbuch-Editor ist mehr als die Seite, auf der geschrieben wird: Hier entsteht das Stück, vom ersten Einfall bis zur letzten Zeile. Dieses Dokument legt fest, was neben dem Text entsteht: Stoff, Figuren, Stränge, Aufbau, Zeitleiste und Notizbuch. Für Text, Veröffentlichen und Abgleich gilt [script-editor.md](script-editor.md).

## Grundsätze

- **Für Sebastian gemacht.** Er denkt mal in Figuren, mal in Bildern, mal in einem einzelnen Satz. Jeder Einstieg ist gleich gut, und nichts ist Pflicht: kein Feld, keine Reihenfolge, keine Besetzung.
- **Erst festhalten, dann einordnen.** Ein Gedanke braucht einen Tastendruck und keinen Platz. Einordnen lässt er sich später.
- **Eine Welt.** Eine Figur ist überall dieselbe: im Bogen, in den Beziehungen, im Strang und im Manuskript. Was zusammengehört, ist verlinkt und einen Klick entfernt.
- **Neben dem Text.** Beim Schreiben steht rechts, was die Szene leisten soll. Planen und Schreiben sind keine zwei Programme.
- **Nur für Schreibende.** Nichts davon sieht das Ensemble, nichts davon wird veröffentlicht, auch keine Rollennamen aus Einfällen. Wer das Recht `script` hat, sieht alles. Private Notizen einzelner Personen gibt es hier nicht.
- **Nichts geht verloren.** Es gelten dieselben Regeln wie für den Text: automatisch gespeichert, offline weiterschreiben, Rückgängig, bei gleichzeitigen Änderungen beide Fassungen zur Wahl.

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

**Wunschbesetzung.** `people` (IDs von Mitgliedern, Favorit zuerst) und `guest` (frei) sagen, wen sich jemand beim Schreiben vorstellt. Das ist nicht die Besetzung der App: Niemand wird benachrichtigt, niemand sonst sieht es. Verlässt jemand das Theater, entfernt der Server die Person aus allen Karten, auch aus Verlauf und Gelöschtem. Offene Geräte erfahren das als `card.update` eines eigenen Pakets. IDs, zu denen es kein Mitglied gibt, streicht er beim Speichern, damit weder Rückgängig noch ein Gerät ohne Netz jemanden zurückbringt.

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

**Stoffmappe.** Unter „Drucken“ gibt es alles außer dem Manuskript als PDF oder Text: Stoff, Figuren, Beziehungen, Stränge, Szenen, auf Wunsch das Notizbuch.

## Aufteilung im Code

| Bereich | Ort |
| --- | --- |
| Karten, Felder, Plätze | `domain/story/story_card.dart`, `story_rank.dart` |
| Lesesicht: Figuren, Stränge, Akte, Verweise | `domain/story/story_book.dart` |
| Alle Änderungen | `domain/story/story_edits.dart` |
| Szenen verschieben, ohne dass Akte mitwandern | `domain/story/scene_order.dart` |
| Bezeichnungen, Kürzen von Texten | `domain/story/story_words.dart`, `story_text.dart` |
| Dramaturgische Hinweise, Vorlagen, Suche, Stoffmappe, Wunschbesetzung | `domain/story/` |
| Wege zwischen den Seiten | `ui/story/story_desk.dart` |
| Gemeinsame Bausteine | `ui/story/kit/` |
| Seiten | `ui/story/<Seite>/` |
| Server | `server/src/script-ops.mjs`, `script-source.mjs` |
| Tests, erfundene Beispielgeschichte | `test/story_*.dart`, `test/story_fixture.dart` |
