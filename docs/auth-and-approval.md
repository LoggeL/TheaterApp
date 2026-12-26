# Anmeldung und Freigabe

Stand: 12. September 2026. Verbindliche Produktentscheidung: Selbstregistrierung mit Firebase Auth; eine Personenzuordnung und Freigabe durch einen Admin sind Voraussetzung für den Theaterzugang. Die folgenden Abläufe und Datenfelder sind der Umsetzungsvertrag, noch keine implementierte Funktion.

## Anmeldearten

E-Mail/Passwort, Google, Apple, Microsoft, Facebook und GitHub bilden die geplante Auswahl. Google, Apple und E-Mail sind direkt erreichbar; „Weitere Anmeldearten“ öffnet die übrigen eingerichteten Anbieter. X/Twitter und Yahoo sind mögliche Ergänzungen. Jeder Anbieter benötigt seine eigene Firebase- und Plattformkonfiguration. Die Anzeige folgt der tatsächlich eingerichteten Auswahl. [Firebase: Federated identity and social sign-in](https://firebase.google.com/docs/auth/flutter/federated-auth)

E-Mail/Passwort erhält E-Mail-Bestätigung, erneuten Versand und „Passwort vergessen“. Bestätigung und Theaterfreigabe sind getrennte Voraussetzungen. Social Logins verwenden die vom Anbieter bestätigte Identität. Eine fehlende oder verborgene E-Mail, etwa bei Apple, ist keine Grundlage für eine automatische Personenzuordnung. Der Admin sieht, welche Identitätsmerkmale vorliegen; eine Kontaktadresse kann bei Bedarf gesondert bestätigt werden.

Unter „Ich → Einstellungen → Anmeldearten“ lassen sich weitere Anbieter nach erneuter Authentifizierung mit demselben Konto verbinden. Firebase unterstützt mehrere Zugangsdaten unter einer UID. Zugangsdaten, die bereits einem anderen Konto gehören, erfordern eine ausdrückliche Konfliktbehandlung; E-Mail-Gleichheit allein führt nicht zum Zusammenführen. Die letzte nutzbare Anmeldeart darf nicht ersatzlos entfernt werden. [Firebase: Account linking](https://firebase.google.com/docs/auth/flutter/account-linking)

## Passkeys mit Firebase Custom Tokens

Passkeys ergänzen ein bestehendes, freigegebenes Konto mit bestätigter E-Mail-Adresse. Unter „Anmeldearten → Passkeys“ lassen sich bis zu zehn Passkeys benennen, hinzufügen und entfernen. Hinzufügen und Entfernen erfordern eine erneute Anmeldung mit einer verknüpften Anmeldeart; der Server akzeptiert dafür ein `auth_time` von höchstens fünf Minuten. Passwort oder ein weiterer Firebase-Anbieter bleibt für die Wiederherstellung erforderlich. Die Geräteabfrage kann abgebrochen werden, ohne die Passwortanmeldung zu verlieren.

Der Server erstellt eine einmalige, fünf Minuten gültige WebAuthn-Challenge. Bei der Registrierung prüft `@simplewebauthn/server` Challenge, erlaubte Origin, RP-ID und die Bestätigung am Gerät (`userVerification: required`). Es werden auffindbare Passkeys verlangt (`residentKey: required`). Ein zufälliger User-Handle bindet sie fest an die bestehende Firebase-UID; weder E-Mail-Gleichheit noch ein vom Client übermittelter Kontoname wählt das Konto aus. Private Schlüssel und biometrische Daten erhält der Server nicht.

Die Anmeldung beginnt ohne E-Mail-Eingabe über „Mit Passkey anmelden“. Nach erfolgreicher Signaturprüfung und aktueller Prüfung des Firebase- und Theaterkontos stellt das Firebase Admin SDK ein Custom Token für genau diese UID aus. Die App tauscht es mit `signInWithCustomToken` gegen ihre normale Firebase-Sitzung ein. Es entsteht kein zweites Konto. Der zusätzliche Claim `theater_passkey` benennt den verwendeten Passkey. Bei jeder API-Anfrage mit einer solchen Sitzung muss dieser Passkey weiterhin zum Konto gehören. Entfernen sperrt deshalb auch bereits ausgestellte Sitzungen beim nächsten Serverkontakt. Freigabe, Personenzuordnung, Sperren und Rechte gelten weiterhin aus der Theaterdatenbank. [Firebase Custom Authentication](https://firebase.google.com/docs/auth/flutter/custom-auth), [SimpleWebAuthn Server](https://simplewebauthn.dev/docs/packages/server)

Öffentlich sind nur `POST /auth/passkeys/options` und `/auth/passkeys/verify`. Verwaltung erfolgt authentifiziert über `GET /passkeys`, `POST /passkeys/options`, `POST /passkeys/verify` und `DELETE /passkeys/:id`. Alle Pfade liegen unter `/api/mobile/v1`; Antworten werden nicht gecacht. Änderungen laufen unmittelbar online, niemals über die Offline-Warteschlange. Die Serverprüfung verbraucht Challenges nur einmal, begrenzt Anfragen, prüft Signaturzähler und verhindert parallele Änderungen desselben Passkey-Stands. Kontowechsel oder Abmeldung während der Geräteabfrage brechen den Client-Ablauf ab.

Die SQLite-Tabellen `passkeys` und `passkey_users` enthalten öffentliche Schlüssel, Credential-ID, zufälligen User-Handle, Kontobindung, Namen, Zähler und Nutzungszeitpunkte. Sie werden bei Kontolöschung mitgelöscht. `passkey_challenges` enthält kurzfristige Anfragen, die bei Verwendung gelöscht werden; abgelaufene Einträge werden bei neuen Anfragen und beim täglichen Aufräumen entfernt. Das Audit hält Hinzufügen und Entfernen fest, keine Antworten, Custom Tokens oder privaten Schlüssel. Wiederherstellung aus einem älteren Datenbank-Backup kann einen seitdem entfernten Passkey wiederherstellen; vor Wiederinbetriebnahme müssen solche Entzüge erneut angewendet werden.

## Konto und Person

Die Firebase UID bezeichnet das Login-Konto. Die bestehende Personen-ID bezeichnet den Menschen im Ensemble und bleibt Bezug für Rollen, Termine und Anwesenheit. Personen können weiterhin ohne Login existieren.

Vorgeschlagener Backend-Datensatz:

| Feld | Bedeutung |
| --- | --- |
| `firebaseUid` | Eindeutiger Bezug zur geprüften Firebase-Identität |
| `personId` | Vor Freigabe leer, danach ausgewählte bestehende Person |
| `status` | `pending`, `approved`, `rejected` oder `suspended` |
| `permissions` | Mitgliedszugriff sowie ausdrücklich vergebene Verwaltungsrechte |
| `approvedBy`, `approvedAt` | Nachweis der Admin-Freigabe |
| `version` | Erkennen gleichzeitiger Änderungen |

Als Ausgangsregel hat jede Person höchstens ein aktiv zugeordnetes Konto, das mehrere Anmeldearten haben kann. Diese Eindeutigkeit wird in der Datenbank erzwungen. Eine spätere Kontowiederherstellung oder Neuzuordnung läuft über einen gesonderten Admin-Ablauf und übernimmt keine Rechte allein anhand einer E-Mail.

## Ablauf

1. Mitglied registriert sich. Der Server legt für die verifizierte UID genau einmal einen Datensatz mit `pending` an. Wiederholte Aufrufe überschreiben keine bestehende Freigabe oder Sperrung.
2. Bis zur Freigabe sieht das Konto ausschließlich seinen eigenen Wartestatus und seine Kontofunktionen. Es erhält weder Ensemblelisten noch interne Termine, Drehbücher oder Mitteilungen. „Status aktualisieren“ und erneutes Öffnen prüfen den aktuellen Zustand.
3. Admin öffnet „Admin → Personen & Zugänge“; neue Konten stehen dort oben unter „Wartet auf Zuordnung“. Angezeigt werden Kontoname, vorhandene bestätigte Identitätsmerkmale, Anmeldeart und Registrierungszeit.
4. Admin wählt eine vorhandene Person. Fehlt sie, führt eine Aktion zur Personenanlage. Die App kennzeichnet bereits gebundene Personen und schlägt keine stille Übernahme vor.
5. „Verknüpfen & freigeben“ prüft Adminrecht, aktuellen Status und freie Zuordnung und speichert Person, Berechtigung und Freigabenachweis gemeinsam in einer Transaktion. Bei einem Konflikt bleibt der vorherige Zustand erhalten.
6. Nach bestätigter Freigabe lädt die App die bestehenden Daten der zugeordneten Person. Standard ist Mitgliedszugriff; Adminrechte sind eine ausdrückliche zusätzliche Entscheidung.

Ablehnen setzt `rejected`; eine spätere Sperrung setzt `suspended`. Erneute Registrierung mit derselben UID hebt beides nicht auf. Eine Wiederfreigabe erfolgt ausdrücklich durch einen berechtigten Admin. Der erste Admin wird im vertrauenswürdigen Einrichtungsprozess angelegt; es gibt keine öffentliche Selbstvergabe dieser Rolle.

## Berechtigungen

Die Rolle (`role`: `member` oder `admin`) bleibt die Grundlage. Zusätzlich kann ein Admin einzelnen Mitgliedskonten Rechte geben, gespeichert als `permissions` im Konto (Feature-Flag `accountPermissions`): `events`, „Termine verwalten“, `cues`, „Technik“, `script`, „Drehbuch bearbeiten“, und `author`, „Autor“. Admins haben `events`, `cues` und `script` immer, `script` schließt `cues` ein. `author` ist die Ausnahme: Es schließt `script` ein, gilt aber nur, wenn es ausdrücklich vergeben ist, auch bei Admins. Bei ihnen steht in `permissions` deshalb höchstens `author`. Unbekannte gespeicherte Werte meldet das Profil nicht.

Das Recht `events` gilt für alle Termine, nicht nur für eingeladene:

- `event.save` und `event.delete` (auch Serien), `event.remindOpen`, `event.script`, `checkin.save`
- Terminfinder: `slotPool.save`, `slotPool.close`, `slotPool.delete`, `slotPool.remindOpen`, `slot.assign`
- `GET /admin/events/:id` (Rückmeldungen mit Absagegründen, Anwesenheit und die Abwesenheiten der Eingeladenen am Termintag; Abwesenheiten anderer Personen liefert der Server auch Admins hier nicht mehr)
- im Snapshot alle Termine und Terminfinder (nicht eingeladene mit „nicht eingeladen“), `memberAttendanceByEvent`, `arrivalsByEvent`, `checkinsByEvent`, `checkinVersions`, `implicitAttendanceByEvent` und die Erinnerungszeitpunkte an Terminen und Terminfindern
- Push „Kurzfristige Absage“ (abschaltbar)

Das Recht `cues` ist für die Technik: Cues (Licht, Ton, Technik, Requisite, Mikrofon) der veröffentlichten Drehbücher ändern, einfügen und löschen, sonst nichts. Es öffnet genau einen Weg, `POST …/script/ops` mit `live: true`, und auch dort nur Änderungen an Cues; Text, Entwürfe, Verlauf und Randnotizen bleiben zu wie für alle anderen ([script-editor.md](script-editor.md), „Nur Cues“). Die App bietet es nur an, wenn der Server `cueEditing` meldet. Apps bis 0.22 kennen es nicht und lassen es beim Speichern der Rechte, wie es war (`known`, siehe unten). Die Rolle „Technik“ in der Personenverwaltung ist nur eine Bezeichnung und gibt kein Recht.

Das Recht `script` gilt für alle Drehbücher, die in der App liegen, nicht nur für das eigene Stück (Vertrag: [script-editor.md](script-editor.md)). Ausgenommen ist die private Arbeitsfassung eines Autors, auch für Admins und auch nach der Veröffentlichung ([story-writer.md](story-writer.md), „Wer was sieht“):

- `POST /scripts` (neues Stück) und `POST /productions/:id/script/start` (Drehbuch für eine Produktion ohne Drehbuch)
- `GET …/script/source`, `…/changes`, `…/editions` und `…/backups/:n` (Arbeitsfassung samt Randnotizen, Verlauf, Ausgaben)
- `POST …/script/ops` (Zeilen, Cues, Szenen, Rollen, Notizen; auch die sofort sichtbaren Änderungen aus dem Leser), `…/publish` und `…/restore`
- `PUT …/script/title`: nur neue Stücke, die nie veröffentlicht wurden, und nur wem sie gehören, auch Admins sonst nicht
- `DELETE …/script/draft`: nur Entwürfe, die nie veröffentlicht wurden, und nur wer sie angelegt hat; Admins alle, außer den privaten eines Autors
- im Snapshot Entwürfe und begonnene Drehbücher, die alle anderen nicht sehen, außer den privaten eines Autors

Es gibt keine Regierechte: Eine Regiesitzung führen weiter nur Admins und die Regie des Stücks. Ebenso wenig erlaubt es Besetzung, Archiv, Übernahme aus dem alten Skriptdienst (`…/script/takeover`) und Import; das bleibt Admins vorbehalten. Lesen dürfen veröffentlichte Drehbücher weiterhin alle freigegebenen Mitglieder.

Die App bietet es nur an, wenn der Server `scriptEditor` meldet, denn ein älterer Server lehnt eine Rechteänderung mit einem unbekannten Recht ganz ab. Umgekehrt kennt die App bis 0.18.1 das Recht nicht: Speichert ein Admin dort die Rechte eines Kontos, bleibt `script`, wie es war (`known`, siehe unten).

Das Recht `author` erlaubt, eigene Storys anzulegen: alles, was neben dem Text entsteht, von Figuren bis Notizbuch. Was darin steht, sieht nur das Konto, dem die Story gehört; freigeben kann es daraus nichts, nur einzelne Szenen des Drehbuchs. Auch beim Gliedern verlässt nichts davon den Server: An OpenAI geht nur, wenn der Besitzer es auslöst und zugestimmt hat, der Text einer Szene samt den Rollennamen des Stücks (`POST …/script/structure`, nur für den Besitzer). Das Recht öffnet keine fremde Story, auch nicht für Admins. Die Regeln stehen in [story-writer.md](story-writer.md) unter „Wer was sieht“. Vergeben und entziehen können es Admins. Nach dem Entzug ist die Story für den Besitzer zu, bis er es wieder hat; gelöscht wird nichts. Wer das Recht bekommt, dem gehören ab dann auch die eigenen, nie veröffentlichten Entwürfe, in denen sonst niemand geschrieben hat. Die App bietet es nur an, wenn der Server `storyShares` meldet.

Admin-only bleiben Konten (`account.*`, `/admin/accounts`, Kontolöschung), Personen, Rollen, Produktionen einschließlich `production.scopeEvents`, Drehbuchimport und -übernahme, Mitteilungen, eigene Pushes, Abstimmungen, Feedback, Galerien, Website-Profile, offene Registrierungen, die Teilnahmeübersicht aller Personen sowie die Push-Arten „Neue Registrierungen“ und „Feedback“. Der Admin-Bereich der App bleibt Admins vorbehalten; Inhaber von `events` erreichen die Terminverwaltung über den Reiter „Termine“.

Vergabe und Rücksetzung:

- `account.permissions` (`{ uid, version, permissions, known }`, nur Admins): für verknüpfte Konten im Status `approved` oder `suspended`; bei Admin-Konten lässt sich nur `author` ändern, alles andere lehnt der Server mit `admin_has_all` ab. `known` nennt alle Rechte, die die App zur Wahl gestellt hat. Rechte, die dort fehlen, lässt der Server unverändert; fehlt `known` ganz (App bis 0.18.1), kennt die App nur `events`. Die Person erhält bei freigegebenem Konto einen Push beim Erhalten oder Verlieren eines Rechts; mehrere Änderungen auf einmal stehen zusammen in einem. Ein Recht, das in einem anderen enthalten ist, das die Person hat, zählt dabei nicht.
- `account.approve` übernimmt optional `permissions`; bei der Rolle `admin` nur `author`, der Rest entfällt.
- `account.role` zu `admin` leert `permissions` bis auf `author`; zu `member` gilt das mitgesendete `permissions` (ältere Apps senden keins, dann bleibt kein Recht).
- `account.status` auf `suspended` behält die Rechte (sie ruhen und gelten nach erneuter Freigabe wieder), auf `rejected` werden sie gelöscht; `account.reconsider` leert sie ebenfalls.

Der Server prüft Rolle und Rechte bei jeder Anfrage aus der eigenen Datenbank; eine Änderung gilt sofort mit der nächsten Anfrage. Vorgemerkte Offline-Änderungen nach einem Entzug scheitern mit `forbidden` und bleiben als fehlgeschlagen sichtbar. Inhaber von `events` können wie Admins Termine samt Push („Neuer Termin“, Änderungen, Absagen, Terminfinder) an die Eingeladenen auslösen. Deshalb speichert der Server an Terminen und Terminfindern `createdBy` und `updatedBy` (Personen-ID). Die App zeigt allen mit dem Recht unter „Probenleitung“ „Zuletzt geändert von …“; anderen Mitgliedern liefert der Server diese Felder nicht. Zusätzlich hält das Änderungsprotokoll jede Aktion mit ausführendem Konto fest. Ausgenommen ist das laufende Speichern am Drehbuch: Es steht mit Person und Zeit im Verlauf des Stücks, auch jede Änderung der Technik. Den Verlauf sehen nur Inhaber von `script`, bei privaten Arbeitsfassungen nur der Autor; er wird nach 90 Tagen gelöscht; anlegen, veröffentlichen, wiederherstellen, löschen und übernehmen stehen im Änderungsprotokoll.

## Übersicht „Personen & Zugänge“

Admins sehen unter „Admin → Personen & Zugänge“ ganz oben einen eigenen Block „Wartet auf Zuordnung (n)“ mit den Registrierungen, die sich freigeben lassen, samt „Prüfen & verknüpfen“. Suche und Filter verändern diesen Block nicht, damit keine Registrierung in der Liste untergeht. Darunter steht jede aktive Person mit Foto, Rollen und ihrem Konto (oder „Kein Konto“), danach die übrigen Konten ohne Person (unbestätigt, abgelehnt, gesperrt) und am Ende, standardmäßig eingeklappt, „Nicht aktiv (n)“; eine Suche oder ein Filter klappt den Abschnitt auf. Der Status kommt allein aus dem Konto: „Freigegeben“, „Wartet auf Freigabe“ (`pending` mit bestätigter Identität), „E-Mail unbestätigt“, „Gesperrt“, „Abgelehnt“ oder „Kein Konto“. Unabhängig davon stehen „Person inaktiv“ (der Server verweigert dann den Zugang) und „Konto ohne Person“ (`personId` leer, gleich welcher Status). Der Block „Wartet auf Zuordnung“ zählt wie Hub, Heute und die Registrierungs-Push nur Konten, die sich freigeben lassen; die Registrierungs-Push hebt das Konto darin hervor.

Die Rechte einer Zeile erscheinen als Pillen: „Admin“, „Termine verwalten“, „Technik“, „Drehbuch bearbeiten“, „Autor“, „Regie: <Stück>“ für nicht archivierte Produktionen (aus `directorMemberIds`, nur Anzeige) oder „Mitglied“. Rolle und Rechte gesperrter Konten sind gedämpft mit „ruht“ markiert, weil sie mit „Wieder freigeben“ wieder gelten. Abgelehnte Konten zeigen keine Rechte: Sie kommen nur über „Erneut prüfen“ als neue Registrierung zurück, die Rolle und Rechte zurücksetzt. Die Zusammenfassung zählt Admins und Rechte nur, wo sie gerade gelten (nicht bei gesperrten Konten oder inaktiven Personen); die Rechte-Filter finden gesperrte Inhaber weiterhin. Filter gibt es nach Status, Rechten und Rollen; die Zusammenfassung springt in den passenden Filter.

Ein Tipp auf eine Person öffnet den Personeneditor. Sein Abschnitt „App-Zugang“ bündelt alles zu dieser Person: Status- und Rechte-Pillen, Login-Adresse mit Anbieter, Bestätigung, letzter Aktivität und Freigabedatum, „Rechte bearbeiten…“, „Zugang sperren“, „Wieder freigeben“ und „Konto löschen“; ohne Konto „Konto verknüpfen“ mit den wartenden Registrierungen und anschließender Freigabe. Das Drei-Punkte-Menü einer Zeile bietet dieselben Aktionen als Abkürzung. Ohne Verbindung zeigt die Seite die Personen aus dem lokalen Stand ohne Zugangsangaben, damit sie sich weiter bearbeiten lassen.

„Rechte bearbeiten…“ öffnet ein Blatt mit dem Schalter „Admin“ und je einem Kästchen pro Recht. Speichern fragt einmal nach und sendet `account.role`, sonst `account.permissions`, beide mit `permissions` und `known`. Rechteänderungen brauchen eine Verbindung: ohne Verbindung wird nichts vorgemerkt, damit eine zweite Änderung nicht an einer veralteten Version scheitert. Bei gesperrten Konten lassen sich nur die ruhenden Rechte ändern. Die eigene Zeile bietet nur „Person bearbeiten“, der eigene App-Zugang ändert sich nur durch einen anderen Admin. Die Übersicht liest `/admin/accounts` und braucht keine Serveränderung; ältere Aufrufe mit den früheren Ansichts- und Filternamen öffnen weiter die passende Liste, die frühere Ansicht „Drehbuchrollen“ öffnet die Drehbuchrollen unter „Produktionen & Besetzung“.

## Passwort-Link durch einen Admin

Unter „Personen & Zugänge“ bietet das Drei-Punkte-Menü eines anderen Kontos „Passwort-Link erzeugen…“. Dieselbe Aktion steht im Personeneditor unter „App-Zugang“. Im Dialog erzeugt der Admin den Link und kopiert ihn, um ihn der Person zum Beispiel per Messenger zu schicken. Es wird keine E-Mail versendet. Die Person setzt ihr neues Passwort über das vorhandene Firebase-Webformular. Für das eigene Konto bleibt „Passwort vergessen“ bei der Anmeldung zuständig.

`POST /admin/accounts/:uid/password-reset-link` erwartet `{ version }` und liefert `{ link, email }`. Die Funktion braucht eine Verbindung und wird mit `accountPasswordResetLink` angekündigt. Der Server prüft den freigegebenen Admin, die Kontoversion und die tatsächlichen Firebase-Anmeldearten. Konten mit E-Mail/Passwort, auch zusätzlich zu Google, werden unterstützt; reine Anbieter-Anmeldungen erhalten einen Hinweis auf ihren Anbieter. Die Login-Adresse kommt aus dem ausgewählten Konto und wird mit Firebase abgeglichen. Adminrecht und Kontostand werden nach den asynchronen Firebase-Aufrufen erneut geprüft. Review-Konten haben keinen Zugriff auf die produktive Link-Erzeugung.

Der Link wird über [Firebase Admin SDK](https://firebase.google.com/docs/auth/admin/email-action-links) erzeugt. Firebase prüft den Aktionscode beim Zurücksetzen. Der Link bleibt nur im geöffneten Dialog und gegebenenfalls in der Zwischenablage, niemals im App-Cache, der Offline-Warteschlange oder der Datenbank. Das Änderungsprotokoll hält nur den ausführenden Admin, `account.passwordResetLink`, das Zielkonto und den Zeitpunkt fest. Der Link darf nur direkt an die betroffene Person gehen: Wer ihn besitzt, kann das Passwort ändern. Theaterfreigabe, Personenzuordnung und Rechte werden durch die Link-Erzeugung nicht verändert.

Für Konten, hinter denen eine Story steht (Recht `author`, eigene Story oder eine Freigabe, auch von einzelnen Szenen, solange es davon etwas zu lesen gibt), gibt es keinen solchen Link (`409 story_protected`): Mit ihm könnte sich ein Admin als diese Person anmelden und die Story lesen. Diese Personen setzen ihr Passwort selbst über „Passwort vergessen“ zurück.

## Server, lokale Daten und Migration

Der Client übergibt sein Firebase-ID-Token über HTTPS. Das Backend prüft es mit dem Firebase Admin SDK einschließlich Widerrufsprüfung und liest anschließend den aktuellen Freigabe-, Personen- und Berechtigungsstand aus der eigenen Datenbank. Eine vom Client gesendete Personen-ID oder Rolle ist keine Berechtigung. [Firebase: Verify ID tokens](https://firebase.google.com/docs/auth/admin/verify-id-tokens)

Custom Claims können Rollen zusätzlich abbilden. Sie ersetzen die aktuelle Freigabeprüfung nicht: geänderte Claims erscheinen erst in einem neu ausgestellten Token. Ein serverseitig gesperrtes Konto muss auch mit einem alten gültigen Token am nächsten geschützten Zugriff scheitern. [Firebase: Custom claims](https://firebase.google.com/docs/auth/admin/custom-claims)

Vor Freigabe werden keine internen Inhalte zwischengespeichert. Cache und Offline-Warteschlange sind kontogebunden; Abmeldung und Kontowechsel entfernen den Zugriff auf Inhalte des vorigen Kontos. Die App überträgt keine vorgemerkte Änderung unter einer anderen Identität. Eine während vollständiger Offline-Nutzung ausgesprochene Sperrung kann das Gerät erst beim nächsten Kontakt erkennen; bereits heruntergeladene Inhalte lassen sich nicht aus der Ferne sofort zurückholen.

Das Referenzpaket verwendet bisher eine eigene Anmeldung und enthält Firebase Messaging. Die Anmeldemaske mit dem Hinweis auf durch die Verwaltung angelegte Konten wird durch Selbstregistrierung ersetzt. Die vorhandenen Personen-IDs und fachlichen Daten bleiben erhalten. Die Migration muss alte Mobile- und Web-Zugänge auf dieselbe Freigabeprüfung umstellen oder gezielt außer Betrieb nehmen. Passwörter werden nicht pauschal aus dem Altsystem übernommen; der konkrete Übergang wird anhand des vorhandenen Bestands festgelegt.

## Prüfung bei der Implementierung

Die durchgängigen Fälle stehen in [requirements.md](requirements.md#durchgängige-abnahmefälle). Zusätzlich werden E-Mail-Bestätigung und Wiederherstellung, abgebrochene Social Logins, Provider-Konflikte, doppelte Freigabeversuche, Sperrung bei bestehender Sitzung und Kontowechsel geprüft. Firebase Auth ist bisher weder eingerichtet noch mit Android-/iOS-Anmeldungen abgenommen.
