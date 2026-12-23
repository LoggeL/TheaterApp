# Grafik vorbereiten in Safari (Shader-Vorwärmen)

Zeichnet die App in Safari eine Form zum ersten Mal, übersetzt das System dafür ein Grafikprogramm. CanvasKit fragt sofort nach dem Ergebnis, deshalb steht die Seite so lange still. Auf dem iPhone waren das die Hänger von mehreren Sekunden. Ein zweiter Thread übersetzt die bekannten Programme jetzt, bevor die App sie braucht.

| Datei | Aufgabe |
|---|---|
| `web/shader-seed.json` | Liste für Safari auf dem Mac (WebGL 2): Programme in der Reihenfolge ihres ersten Auftretens, nur Shader-Quelltexte |
| `web/shader-seed-webgl1.json` | dieselbe Liste für iPhone und iPad (WebGL 1) |
| `web/shader-warmup.js` | Worker: übersetzt die Liste und speichert, was das Gerät dazulernt |
| `web/flutter_bootstrap.js` | startet den Worker, zählt neue Programme und Wartezeiten |
| `web/shader-check.html` | Prüfseite für ein echtes Gerät |
| `tool/shader-seed.mjs` | nimmt die Listen auf und prüft sie |

## Zwei Listen: WebGL 1 und WebGL 2

Flutter zeichnet auf jedem iPhone und iPad mit WebGL 1, auch wenn das Gerät WebGL 2 kann (`_workAroundBug91333` in `browser_detection.dart` der Engine 83675ed2, im Dezember 2026 auch in Flutters Hauptzweig noch so). Skia schreibt für WebGL 1 andere Shader-Texte. Was für WebGL 2 vorbereitet ist, hilft dort nicht: In WebKit auf dem Mac wartete eine WebGL-1-Seite auf sechs neue Programme 296 ms ohne Vorbereitung, 274 ms nach Vorbereitung mit WebGL 2 und 24 ms nach Vorbereitung mit WebGL 1. Bis Version 0.19.0 gab es nur die Liste für WebGL 2, auf iPhone und iPad half das Vorwärmen deshalb nicht: Nachgestellt in WebKit kam dort kein einziges Programm der App aus der Liste. Auf einem echten Gerät zeigt es die Prüfseite, siehe unten.

- Der Worker startet vor Flutter. `web/flutter_bootstrap.js` rät deshalb mit derselben Regel wie Flutter (`navigator.platform`, `navigator.maxTouchPoints`), welche Liste passt.
- Das erste Programm, das die Seite übersetzt, entscheidet: Zeichnet Flutter doch mit der anderen Version, startet der Worker mit der anderen Liste neu. Gibt Flutter die Ausnahme eines Tages auf, wärmt die App also weiter das Richtige.
- Die Version steht als `webgl: 1` in der Liste. Der Worker öffnet danach seinen Kontext und schaltet bei WebGL 1 die Erweiterungen ein, die CanvasKit benutzt.
- Gezählt wird für beide Versionen gleich.
- Der Offline-Cache enthält beide Listen (zusammen etwa 29 KB übertragen), übersetzt wird nur die passende.

## Ablauf

1. Nur WebKit (Safari und alle iOS-Browser, dort läuft CanvasKit), nur mit `OffscreenCanvas`, WebGL und `KHR_parallel_shader_compile`. Fehlt etwas, startet die App wie ohne Vorwärmen.
2. Die Programme des Startbildschirms (`first`) übersetzt der Worker sofort, den Rest ab 1,5 Sekunden nach dem ersten Bild, höchstens vier gleichzeitig. Im Hintergrund pausiert er. Danach endet er.
3. Programme, die nicht in der Liste stehen, merkt sich das Gerät (IndexedDB `theater-shaders`, höchstens 80 Programme und 600.000 Zeichen, nur für dieselbe Engine-Version). Beim nächsten Start kommen sie vor dem Rest der Liste dran. Kam nach acht Programmen keines aus der Liste, schreibt das Gerät andere Shader; dann entfällt der Rest der Liste und nur Gelerntes wird vorbereitet.
4. Bei einem Fehler endet der Worker. Nach einem verlorenen WebGL-Kontext wärmt die App in dieser Sitzung nicht mehr und setzt beim nächsten Start aus. Dasselbe gilt für den Start nach einer Sitzung, die im Vordergrund mitten im Wärmen endete (möglicher Absturz).
5. Beides zählt das Gerät (`localStorage.theaterShaderFails`). Nach dem zweiten Mal wärmt es nicht mehr, `state` ist dann `off`. Ein vollständiger Durchlauf setzt den Zähler zurück. Er gilt für eine Fassung aus Engine, Liste und Worker: Ändert sich eine davon, versucht es das Gerät erneut. Eine neue App-Version allein reicht nicht, weil am Vorwärmen dann nichts anders ist.

Davon unabhängig erholt sich die App in Flutter mit Engine 83675ed2 nicht von einem verlorenen Kontext: `onContextLost` in `canvaskit/surface.dart` der Engine wirft, bevor eine neue Zeichenfläche entsteht, und der Bildschirm bleibt bis zum Neuladen leer. Kommt der Kontext nicht binnen drei Sekunden zurück und ist die App im Vordergrund, zeigt `web/flutter_bootstrap.js` deshalb neben Flutters Fläche den Hinweis „Die Anzeige wurde unterbrochen.“ mit „Neu laden“ (Farben in `web/index.html`). Von selbst lädt die Seite nie neu, es könnte etwas Ungespeichertes offen sein. Ersetzt Flutter die Zeichenfläche selbst, erscheint kein Hinweis. Nach einem Flutter-Update mit `WEBGL_lose_context` erneut prüfen.

## Listen neu aufnehmen

**Beide nötig nach jedem Flutter-Update** und sinnvoll nach größeren Änderungen am Aussehen. `test/shader_seed_test.dart` schlägt fehl, wenn eine Liste nicht zur Flutter-Version gehört. Passt sie in einem Build trotzdem nicht, ignoriert der Worker sie.

Voraussetzungen: ein Mac, ein `playwright-core`-Paket mit installiertem WebKit (nicht Teil dieses Projekts) und der lokale Stand aus dem README („Lokal starten“).

```sh
# 1. Auth-Emulator, Beispieldaten und Server wie im README starten. Release-Builds verweigern den Emulator, deshalb Debug:
flutter build web --debug --dart-define-from-file=config/local.json --pwa-strategy=none
# 2. Aufnehmen. Alle Bildschirme in fünf Kombinationen aus Größe und Farbschema, mit 18 Seiten gleichzeitig rund 15 Minuten:
PLAYWRIGHT=/pfad/zu/node_modules/playwright-core node tool/shader-seed.mjs record --parallel 18
# 3. Beispieldaten zurücksetzen und dasselbe für iPhone und iPad:
PLAYWRIGHT=/pfad/zu/node_modules/playwright-core node tool/shader-seed.mjs record --webgl 1 --parallel 18
# 4. Prüfen, beide Listen
node tool/shader-seed.mjs check && flutter test test/shader_seed_test.dart
```

| Option | Bedeutung |
|---|---|
| `--webgl 1` | nimmt die Liste für iPhone und iPad auf: `navigator.platform` und `maxTouchPoints` sind die eines iPhones oder iPads, daran erkennt Flutter sie. Dazu kommt eine iPad-Größe. Zeichnet die App trotzdem mit der anderen Version, bricht die Aufnahme ab. Sonst `2`. |
| `--url` | Adresse des lokalen Stands, sonst `http://127.0.0.1:8787`. Andere Rechner lehnt das Werkzeug ab. |
| `--auth` | Auth-Emulator, sonst `127.0.0.1:9099` |
| `--accounts member=…,player=…,admin=…,writer=…` | Konten im Emulator, sonst `sam@theater.test` für die Drehbuchseiten (`writer`) und `admin@theater.test` für alles andere |
| `--only name,editor*`, `--variants 1`, `--parallel 3` | einzelne Bildschirme (`*` am Ende: alle, die so beginnen) und weniger Kombinationen zum Ausprobieren, gleichzeitige Seiten (sonst 3) |
| `--out datei.json` | schreibt woandershin statt in die Liste unter `web/` |
| `--shots ordner` | legt von jedem Bildschirm ein Foto ab. Vor einer Aufnahme ansehen: Ein Schritt kann danebengehen, ohne dass ein Ziel fehlt. |

Am Ende nennt das Werkzeug je Bildschirm die Zahl neuer Programme und Ziele, die es nicht gefunden hat. Nach geänderten Beschriftungen dort in `SCREENS` (`tool/shader-walk.mjs`) die neue ergänzen. Je mehr Inhalte der lokale Stand hat, desto vollständiger die Liste. `node tool/shader-seed.mjs add datei.json` hängt die Programme einer anderen Aufnahme an die Liste derselben WebGL-Version an, zum Beispiel einer mit `--only` und `--out`. So lässt sich ein einzelner Bildschirm nachholen. Zwei vollständige Aufnahmen unterscheiden sich um einzelne seltene Programme; eine zweite anzuhängen schließt diese Lücken.

Text hat eigene Programme für zwei, drei und vier Seiten des Schriftzeichen-Speichers. Der Rundgang lädt jeden Bildschirm neu und füllt nur eine Seite. In `web/shader-seed-webgl1.json` stehen sie deshalb von Hand ergänzt direkt hinter den Programmen für den Start, aufgenommen als iPhone und iPad mit gesperrtem `fonts.gstatic.com`: Dann fragt Flutter die Ersatzschrift ständig neu an, setzt jedes Mal allen Text neu und füllt den Speicher binnen Sekunden. Nach einer neuen Aufnahme fehlen sie, also wieder ergänzen. In `web/shader-seed.json` fehlen sie noch, dort lernt sie das Gerät beim ersten Mal.

Vor jeder Aufnahme die Beispieldaten zurücksetzen, sie verbraucht einen Teil davon: Gehen die Kisten aus, zeigt das Foto der letzten Größen „Gerade ist keine … da“. Die Aufnahme ist stumm (`silence` in `tool/shader-walk.mjs`). Die Termine aus `dev-seed.mjs` liegen im September 2026, ohne kommende Termine, Mitteilungen und Abstimmungen fehlen dem Rundgang Ziele.

Die Drehbuchseiten (`stueck-neu`, `editor…`, `zeile-…`, `cue-eintragen`) nimmt das Werkzeug schmal in zwei und mit der Endung `-breit` am Schreibtisch in drei Kombinationen auf, mit `--webgl 1` dort als iPad. Zwei Ziele (`editor-szenen-breit`, `editor-veroeffentlichen-breit`) fehlen auf dem hochkant gehaltenen iPad immer, dort zeigt der Editor das schmale Layout. Die Tastenleiste über der Bildschirmtastatur fehlt in beiden Listen, die Aufnahme öffnet keine Bildschirmtastatur. Nur diese Seiten nachholen: `record --only 'stueck-neu*,editor*,zeile-*,cue-*' --out editor.json`, danach `add editor.json`.

## Abschalten

- **Für alle:** `node tool/shader-seed.mjs off` schreibt zwei leere Listen. Nach dem Ausliefern der Web-App gilt das ab dem nächsten Start mit Verbindung, ohne neue App-Version. Dann ist auch das Zählen aus.
- **Auf einem Gerät:** `localStorage.theaterShaderWarmup = 'off'`. Gezählt wird weiter, das eignet sich zum Vergleichen. Wieder an: `localStorage.removeItem('theaterShaderWarmup')`.
- **Von selbst:** nach zwei Abstürzen oder verlorenen Kontexten, siehe Ablauf Punkt 5. Wieder an: `localStorage.removeItem('theaterShaderFails')`.

## Am iPhone prüfen, ohne Kabel

1. In Safari die App öffnen, durch einige Bereiche blättern und zehn Sekunden warten.
2. Im selben Safari `/shader-check.html` öffnen.

| Anzeige | Bedeutung |
|---|---|
| „… % der Programme waren bekannt“ | Nahe 100 %: Die auf dem Mac aufgenommenen Texte passen. |
| „Die mitgelieferte Liste passt nicht zu diesem Gerät“ | Ab dem zweiten Start hilft nur das Gelernte. |
| „Zu wenig Zahlen“ trotz Blättern | Die App zeichnet auf eine Weise, die nicht gezählt wird. So sah es auf iPhones bis 0.19.0 aus. |
| „Grafik … · WebGL 1“ | iPhone und iPad. Auf dem Mac steht dort WebGL 2. |
| „In der Liste“ mit hoher Wartezeit | Die Texte passen, aber Vorbereiten wirkt nicht. |
| „Probelauf“ | Misst mit garantiert neuen Programmen, was Vorbereiten auf diesem Gerät bringt. |
| „Grafik verloren“ | Mehr als 0: Verdacht auf zu wenig Speicher, Vorwärmen auf diesem Gerät beobachten. |

Die App vom Home-Bildschirm hat einen eigenen Speicher; ihre Zahlen sieht die Prüfseite in Safari nicht.

## Zahlen für die Telemetrie

`window.theaterShaders` gibt es nur in WebKit. Alle Werte gelten für diese Sitzung und wachsen nur; Zeiten in Millisekunden.

| Feld | Bedeutung |
|---|---|
| `state` | `start`, `rest` (wärmt), `done`, `off`, `unsupported`, `skipped` (ausgesetzt), `lost`, `error` |
| `webgl` | Version, mit der die Seite zeichnet: 1 auf iPhone und iPad, sonst 2 (nicht in der Telemetrie) |
| `programs`, `waitMs`, `maxWaitMs` | neue Programme der Seite, gesamte und längste Wartezeit, sofort aktuell |
| `lastAt` | `performance.now()` am Ende der letzten Wartezeit |
| `seed`, `learned`, `unknown` | Anzahl nach Herkunft: aus der Liste, auf dem Gerät gelernt, unbekannt; bis zu vier Sekunden später |
| `seedMs`, `learnedMs`, `unknownMs` | Wartezeit nach Herkunft |
| `warmed`, `startMs`, `restMs` | vorbereitete Programme, Dauer der beiden Stufen im Worker |
| `contextsLost` | verlorene WebGL-Kontexte |

Dieselben Werte liegen mit `at` (Zeitpunkt) und `engine` als JSON in `localStorage.theaterShaderStats`; daraus liest die Prüfseite.
