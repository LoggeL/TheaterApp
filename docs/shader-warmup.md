# Grafik vorbereiten in Safari (Shader-Vorwärmen)

Zeichnet die App in Safari eine Form zum ersten Mal, übersetzt das System dafür ein Grafikprogramm. CanvasKit fragt sofort nach dem Ergebnis, deshalb steht die Seite so lange still. Auf dem iPhone waren das die Hänger von mehreren Sekunden. Ein zweiter Thread übersetzt die bekannten Programme jetzt, bevor die App sie braucht.

| Datei | Aufgabe |
|---|---|
| `web/shader-seed.json` | Liste der Programme in der Reihenfolge ihres ersten Auftretens, enthält nur Shader-Quelltexte |
| `web/shader-warmup.js` | Worker: übersetzt die Liste und speichert, was das Gerät dazulernt |
| `web/flutter_bootstrap.js` | startet den Worker, zählt neue Programme und Wartezeiten |
| `web/shader-check.html` | Prüfseite für ein echtes Gerät |
| `tool/shader-seed.mjs` | nimmt die Liste auf und prüft sie |

> **Wirkt nur auf dem Mac.** Flutter zeichnet in Safari auf iPhone und iPad mit WebGL 1 (`_workAroundBug91333` in `browser_detection.dart` der Engine 83675ed2), Liste, Worker und Zählung kennen nur WebGL 2. Mit nachgestelltem iPhone (`navigator.platform`) wärmte der Worker am 23.12.2026 alle 125 Programme, die Seite nutzte keines davon und zählte `programs: 0`. Auf einem echten Gerät ist das noch nicht geprüft; die Telemetrie zeigt es an iPhones mit `warmed` über 0 und `programs` gleich 0. Eine Liste für diese Geräte bräuchte eine eigene Aufnahme mit WebGL 1.

## Ablauf

1. Nur WebKit (Safari und alle iOS-Browser, dort läuft CanvasKit), nur mit `OffscreenCanvas`, WebGL 2 und `KHR_parallel_shader_compile`. Fehlt etwas, startet die App wie ohne Vorwärmen.
2. Die Programme des Startbildschirms (`first`) übersetzt der Worker sofort, den Rest ab 1,5 Sekunden nach dem ersten Bild, höchstens vier gleichzeitig. Im Hintergrund pausiert er. Danach endet er.
3. Programme, die nicht in der Liste stehen, merkt sich das Gerät (IndexedDB `theater-shaders`, höchstens 80 Programme und 600.000 Zeichen, nur für dieselbe Engine-Version). Beim nächsten Start kommen sie vor dem Rest der Liste dran. Kam nach acht Programmen keines aus der Liste, schreibt das Gerät andere Shader; dann entfällt der Rest der Liste und nur Gelerntes wird vorbereitet.
4. Bei einem Fehler endet der Worker. Nach einem verlorenen WebGL-Kontext wärmt die App in dieser Sitzung nicht mehr und setzt beim nächsten Start aus. Dasselbe gilt für den Start nach einer Sitzung, die im Vordergrund mitten im Wärmen endete (möglicher Absturz).
5. Beides zählt das Gerät (`localStorage.theaterShaderFails`). Nach dem zweiten Mal wärmt es nicht mehr, `state` ist dann `off`. Ein vollständiger Durchlauf setzt den Zähler zurück. Er gilt für eine Fassung aus Engine, Liste und Worker: Ändert sich eine davon, versucht es das Gerät erneut. Eine neue App-Version allein reicht nicht, weil am Vorwärmen dann nichts anders ist.

Davon unabhängig erholt sich die App in Flutter mit Engine 83675ed2 nicht von einem verlorenen Kontext: `onContextLost` in `canvaskit/surface.dart` der Engine wirft, bevor eine neue Zeichenfläche entsteht, und der Bildschirm bleibt bis zum Neuladen leer. Kommt der Kontext nicht binnen drei Sekunden zurück und ist die App im Vordergrund, zeigt `web/flutter_bootstrap.js` deshalb neben Flutters Fläche den Hinweis „Die Anzeige wurde unterbrochen.“ mit „Neu laden“ (Farben in `web/index.html`). Von selbst lädt die Seite nie neu, es könnte etwas Ungespeichertes offen sein. Ersetzt Flutter die Zeichenfläche selbst, erscheint kein Hinweis. Nach einem Flutter-Update mit `WEBGL_lose_context` erneut prüfen.

## Liste neu aufnehmen

**Nötig nach jedem Flutter-Update** und sinnvoll nach größeren Änderungen am Aussehen. `test/shader_seed_test.dart` schlägt fehl, wenn die Liste nicht zur Flutter-Version gehört. Passt sie in einem Build trotzdem nicht, ignoriert der Worker sie.

Voraussetzungen: ein Mac, ein `playwright-core`-Paket mit installiertem WebKit (nicht Teil dieses Projekts) und der lokale Stand aus dem README („Lokal starten“).

```sh
# 1. Auth-Emulator, Beispieldaten und Server wie im README starten. Release-Builds verweigern den Emulator, deshalb Debug:
flutter build web --debug --dart-define-from-file=config/local.json --pwa-strategy=none
# 2. Aufnehmen. Alle Bildschirme in fünf Kombinationen aus Größe und Farbschema, mit 18 Seiten gleichzeitig rund 15 Minuten:
PLAYWRIGHT=/pfad/zu/node_modules/playwright-core node tool/shader-seed.mjs record --parallel 18
# 3. Prüfen
node tool/shader-seed.mjs check && flutter test test/shader_seed_test.dart
```

| Option | Bedeutung |
|---|---|
| `--url` | Adresse des lokalen Stands, sonst `http://127.0.0.1:8787`. Andere Rechner lehnt das Werkzeug ab. |
| `--auth` | Auth-Emulator, sonst `127.0.0.1:9099` |
| `--accounts member=…,player=…,admin=…,writer=…` | Konten im Emulator, sonst `sam@theater.test` für die Drehbuchseiten (`writer`) und `admin@theater.test` für alles andere |
| `--only name,editor*`, `--variants 1`, `--parallel 3` | einzelne Bildschirme (`*` am Ende: alle, die so beginnen) und weniger Kombinationen zum Ausprobieren, gleichzeitige Seiten (sonst 3) |
| `--out datei.json` | schreibt woandershin statt nach `web/shader-seed.json` |
| `--shots ordner` | legt von jedem Bildschirm ein Foto ab. Vor einer Aufnahme ansehen: Ein Schritt kann danebengehen, ohne dass ein Ziel fehlt. |

Am Ende nennt das Werkzeug je Bildschirm die Zahl neuer Programme und Ziele, die es nicht gefunden hat. Nach geänderten Beschriftungen dort in `SCREENS` (`tool/shader-walk.mjs`) die neue ergänzen. Je mehr Inhalte der lokale Stand hat, desto vollständiger die Liste. `node tool/shader-seed.mjs add datei.json` hängt die Programme einer anderen Aufnahme an, zum Beispiel einer mit `--only` und `--out`. So lässt sich ein einzelner Bildschirm nachholen. Zwei vollständige Aufnahmen unterscheiden sich um einzelne seltene Programme; eine zweite anzuhängen schließt diese Lücken. Vor jeder Aufnahme die Beispieldaten zurücksetzen, sie verbraucht einen Teil davon.

Die Drehbuchseiten (`stueck-neu`, `editor…`, `zeile-…`, `cue-eintragen`) nimmt das Werkzeug schmal in zwei und mit der Endung `-breit` am Schreibtisch in drei Kombinationen auf. Die Tastenleiste über der Bildschirmtastatur fehlt, sie erscheint nur auf iPhone, iPad und Android. Nur diese Seiten nachholen: `record --only 'stueck-neu*,editor*,zeile-*,cue-*' --out editor.json`, danach `add editor.json`.

## Abschalten

- **Für alle:** `node tool/shader-seed.mjs off` schreibt eine leere Liste. Nach dem Ausliefern der Web-App gilt das ab dem nächsten Start mit Verbindung, ohne neue App-Version. Dann ist auch das Zählen aus.
- **Auf einem Gerät:** `localStorage.theaterShaderWarmup = 'off'`. Gezählt wird weiter, das eignet sich zum Vergleichen. Wieder an: `localStorage.removeItem('theaterShaderWarmup')`.
- **Von selbst:** nach zwei Abstürzen oder verlorenen Kontexten, siehe Ablauf Punkt 5. Wieder an: `localStorage.removeItem('theaterShaderFails')`.

## Am iPhone prüfen, ohne Kabel

1. In Safari die App öffnen, durch einige Bereiche blättern und zehn Sekunden warten.
2. Im selben Safari `/shader-check.html` öffnen.

| Anzeige | Bedeutung |
|---|---|
| „… % der Programme waren bekannt“ | Nahe 100 %: Die auf dem Mac aufgenommenen Texte passen. |
| „Die mitgelieferte Liste passt nicht zu diesem Gerät“ | Ab dem zweiten Start hilft nur das Gelernte. |
| „In der Liste“ mit hoher Wartezeit | Die Texte passen, aber Vorbereiten wirkt nicht. |
| „Probelauf“ | Misst mit garantiert neuen Programmen, was Vorbereiten auf diesem Gerät bringt. |
| „Grafik verloren“ | Mehr als 0: Verdacht auf zu wenig Speicher, Vorwärmen auf diesem Gerät beobachten. |

Die App vom Home-Bildschirm hat einen eigenen Speicher; ihre Zahlen sieht die Prüfseite in Safari nicht.

## Zahlen für die Telemetrie

`window.theaterShaders` gibt es nur in WebKit. Alle Werte gelten für diese Sitzung und wachsen nur; Zeiten in Millisekunden.

| Feld | Bedeutung |
|---|---|
| `state` | `start`, `rest` (wärmt), `done`, `off`, `unsupported`, `skipped` (ausgesetzt), `lost`, `error` |
| `programs`, `waitMs`, `maxWaitMs` | neue Programme der Seite, gesamte und längste Wartezeit, sofort aktuell |
| `lastAt` | `performance.now()` am Ende der letzten Wartezeit |
| `seed`, `learned`, `unknown` | Anzahl nach Herkunft: aus der Liste, auf dem Gerät gelernt, unbekannt; bis zu vier Sekunden später |
| `seedMs`, `learnedMs`, `unknownMs` | Wartezeit nach Herkunft |
| `warmed`, `startMs`, `restMs` | vorbereitete Programme, Dauer der beiden Stufen im Worker |
| `contextsLost` | verlorene WebGL-Kontexte |

Dieselben Werte liegen mit `at` (Zeitpunkt) und `engine` als JSON in `localStorage.theaterShaderStats`; daraus liest die Prüfseite.
