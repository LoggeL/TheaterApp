# Google Play aus GitHub Actions

Der Workflow `.github/workflows/checks.yml` reicht nach einem erfolgreichen Prüfjob jeden Push auf `main` im geschlossenen Google-Play-Test `alpha` zur Veröffentlichung ein. Das ist der feste Zielkanal für alle Android-Releases. Pull Requests bekommen keine Release-Credentials und veröffentlichen nichts. Ein manueller Workflow-Start auf `main` verwendet ebenfalls den geschlossenen Test.

Die sichtbare Versionsnummer kommt aus `pubspec.yaml`. Der Android-Versionscode ist mindestens der dort eingetragene Code und immer höher als die bereits zu Google Play hochgeladenen Bundles. Auch ein erneut gestarteter Workflow erhält dadurch einen neuen Code. Play-Veröffentlichungen laufen nacheinander; ein inzwischen überholter Commit wird vor dem Build übersprungen.

## GitHub-Secrets

- `ANDROID_UPLOAD_KEYSTORE_BASE64`: Base64 des bestehenden Upload-Keystores.
- `ANDROID_SIGNING_JSON`: JSON mit `storePassword`, `keyPassword` und `keyAlias`.
- `PLAY_SERVICE_ACCOUNT_JSON`: Schlüssel eines eigenen Google-Play-CI-Servicekontos. Dieses Konto braucht in Play Console nur Zugriff auf die Theater-App, Leserechte und das Recht, Releases in Test-Tracks zu veröffentlichen. Keine Produktions-, Finanz- oder Nutzerverwaltungsrechte vergeben.

Die Google Play Android Developer API muss im Google-Cloud-Projekt aktiviert sein. Das CI-Konto braucht keine Firebase-Administratorrolle. Schlüsseldateien werden nur im temporären Runner-Verzeichnis angelegt und am Ende entfernt. Das Build-Artefakt enthält das signierte Bundle und einen Release-Nachweis, keine Schlüssel.

## Prüfung und Verwendung

Der Release-Job lädt das AAB hoch, validiert die Änderung und reicht den vollständigen Rollout im Track `alpha` ausdrücklich zur Prüfung ein (`changesNotSentForReview=false`). Anschließend liest er den Release-Lebenszyklus über die Play-API zurück. Direkt nach dem Einreichen meldet Google die Version noch einige Zeit als `RELEASE_LIFECYCLE_STATE_NOT_SENT_FOR_REVIEW` oder gar nicht. Die Prüfung fragt deshalb alle 20 Sekunden nach, höchstens 15 Minuten lang (`PLAY_VERIFY_INTERVAL_MS`, `PLAY_VERIFY_TIMEOUT_MS`). Sie unterscheidet „in Prüfung“ (`in_review`), „freigegeben, wartet auf Veröffentlichung“ (`approved_not_published`, nur bei verwalteter Veröffentlichung), „verfügbar“ (`available`), „abgelehnt“ (`rejected`) und „nicht eingereicht“ (`not_submitted`). Ein grüner Release-Job belegt eines der ersten drei. Der konkrete Status steht in der Job-Zusammenfassung und als `reviewStatus` in `play-release.json` im Artefakt `theater-google-play`, auch wenn die Prüfung fehlschlägt. Eine nicht eingereichte oder abgelehnte Version lässt die Prüfung fehlschlagen. Die tatsächliche Installation auf einem Gerät und die zeitverzögerte Store-Verteilung sind separate Prüfungen.

Testlink: https://play.google.com/apps/testing/de.kolpingtheater.ramsen.theaterapp

Tester müssen in der ausgewählten Liste des geschlossenen Tests stehen und den Testbeitritt annehmen. Geräte mit aktivierten Play-Auto-Updates erhalten veröffentlichte Versionen nach der Verteilung durch Google. Die Google-Prüfung erfolgt vor der Verfügbarkeit. Bei ausgeschalteter verwalteter Veröffentlichung veröffentlicht Google nach der Freigabe automatisch; bei eingeschalteter verwalteter Veröffentlichung ist die Freigabe zur Veröffentlichung in der Play Console nötig. Der Workflow veröffentlicht nicht in Produktion.

Der Workflow und `server/scripts/play-release.mjs` sind vertrauenswürdiger Release-Code: Änderungen daran auf `main` können auf die Release-Secrets zugreifen. Private Schlüssel niemals committen oder in Logs ausgeben.

## Prüferzugang und Datenschutz

Die öffentliche Datenschutzerklärung liegt unter `/privacy.html`, der Löschweg unter
`/privacy.html#konto-loeschen`. Anmeldung und Freigabewartebildschirm verlinken
beide Seiten; angemeldet führen „Ich → Über die App → Datenschutz“ und
„Ich → Einstellungen → Konto und Daten löschen“ dorthin. Löschanfragen werden manuell über die veröffentlichte
Kontaktadresse bearbeitet; es gibt keine automatische serverseitige Kontolöschung.

Für Google Play gibt es einen getrennten Datenbestand. Die serverseitige Datei
`/run/secrets/play-review.json` enthält ausschließlich die exakte Firebase-UID und
E-Mail des Prüferkontos. Erst nach Prüfung des Firebase-Tokens wählt der Server
für diese UID `review.sqlite` und `review-media`; normale Konten verwenden weiterhin
den normalen Datenbestand. Skriptimporte stammen im Testbereich aus Beispieldaten,
die externe Regiesynchronisierung mit dem echten Ensemble ist dort deaktiviert.
Push-Zustellung arbeitet getrennt mit den Geräten des Prüferkontos.
Die normalen Rollen- und Freigabeprüfungen bleiben aktiv. Kein Queryparameter,
Header oder vom Client gewählter Mandant kann den Datenbestand umschalten.

Die Zugangsdaten liegen lokal in `.secrets/play-review-credentials.json` und werden
nur im Abschnitt „Sign in details“ der Play Console hinterlegt.
Vor der Anmeldung stellt die App einmal die Botschutz-Frage „In welchem Ort ist
das Kolpingtheater?“. In den Anweisungen der „Sign in details“ deshalb ergänzen:
„Beim ersten Start fragt die App nach dem Ort des Kolpingtheaters. Antwort: Ramsen“.
Bei einer geänderten Frage in `server/src/bot-check.json` diese Anweisung mit ändern. Nicht in Git,
Workflows, Screenshots oder öffentliche Release-Artefakte übernehmen. Bei einer
UID-Änderung ist eine explizite Migration des Testbereichs nötig; der Server startet
bei widersprüchlicher Konfiguration nicht. Anfragen zur Kontolöschung müssen auch
bei diesem Testkonto bearbeitet werden; danach den Prüferzugang in Play ersetzen.
