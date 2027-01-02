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

## Anmeldung für andere Seiten

Freigegebene Mitglieder können sich mit ihrem Theaterkonto auf einer anderen Seite anmelden. Einziger Kunde ist das Kartenspiel Curtainfall auf `https://curtainfall.logge.top/`. Die Kennung `theaterblatt` bleibt bestehen. Auch die bisherige Rücksprungadresse `https://blatt.logge.top/` ist noch registriert. Beim Einlösen muss die Adresse exakt der aus der Anfrage entsprechen. Der Ablauf ist OAuth 2.0 mit Authorization Code und PKCE (RFC 6749, 7636, 9700). Der Server steht in `server/src/oauth.mjs`, die App-Seite unter `lib/features/oauth`.

1. Die andere Seite öffnet `https://app.kolpingtheater-ramsen.de/oauth/authorize` mit `response_type=code`, `client_id`, `redirect_uri`, `scope`, `state`, `code_challenge` und `code_challenge_method=S256`. Das ist die Web-App. Die Anfrage bleibt in der Adresse stehen und übersteht dadurch Anmeldung, Registrierung und Neuladen.
2. Wer nicht angemeldet ist, meldet sich zuerst wie gewohnt an. Wer auf die Freigabe wartet, erfährt das und kann zurückgehen.
3. Die App lässt den Server die Anfrage prüfen (`GET /oauth/authorize`) und zeigt, wer sich wo anmeldet und was weitergegeben wird. Ohne ausdrückliche Bestätigung geht es nie weiter.
4. „Weiter“ holt einen Code (`POST /oauth/authorize`) und ersetzt die Seite durch die Rücksprungadresse mit `code` und `state`. „Abbrechen“ führt mit `error=access_denied` und `state` zurück. Wer danach im Browser zurückgeht, wird erneut gefragt; die andere Seite muss einen `state`, der schon verbraucht ist, ablehnen.
5. Der Server der anderen Seite tauscht den Code mit dem `code_verifier` gegen ein Zugriffstoken (`POST /oauth/token`) und liest damit `GET /oauth/userinfo` und `GET /oauth/picture`.

Alle API-Pfade liegen unter `/api/mobile/v1`. Dass es den Ablauf gibt, meldet `/config` mit `oauth.authorizePath`. `oauth.runnerSync: true` kündigt den separaten Figurenabgleich an.

| Umfang | Was die andere Seite bekommt |
| --- | --- |
| `profile` (Pflicht) | `sub` (Firebase-UID), Name, ob es ein Profilbild gibt, und das Bild selbst |
| `runner` | freigeschaltete Figuren, Kulissen, Hindernisse und Effekte aus dem Bühnenlauf; leer, wenn die Person nie gespielt hat |
| `runner_sync` (statt `runner`, nur Curtainfall) | nur eigene Figuren einschließlich Kostümen und Unikaten, bei Anmeldung und für 90 Tage über einen eigenen Lesezugang |

Regeln:

- **Kunden:** Kennung, Name und die genauen Rücksprungadressen stehen fest im Server. Bei einem unbekannten Kunden oder einer anderen Adresse zeigt die App den Fehler an und leitet nie dorthin weiter. Zusätzlich folgt sie einer Antwort des Servers nur, wenn sie mit der angefragten Adresse beginnt.
- **Code:** 256 Bit Zufall, 60 Sekunden gültig, einmal einlösbar, gebunden an Konto, Kunde, Adresse, Challenge und Umfang. Auch ein Versuch mit falschem Verifier verbraucht ihn. Wird ein Code ein zweites Mal eingelöst, verfallen alle daraus ausgegebenen Token.
- **Profil-Token:** 5 Minuten gültig, ohne lesbaren Inhalt, ohne Erneuerung. Es öffnet nur `userinfo` und `picture`; alle anderen Pfade lehnen es ab, und diese beiden nehmen kein Firebase-Token. Bei jedem Aufruf prüft der Server die Freigabe neu, eine Sperre wirkt also sofort.
- **Figurenabgleich:** Nur bei `profile runner_sync` enthält die Antwort zusätzlich `runner_token` und `runner_expires_in` (Sekunden). Dieses Token gilt ausschließlich für `GET /oauth/runner`, auch hier nur bei weiter bestehender Kontofreigabe. Die Antwort enthält `sub` und `runner.owned` mit den Kennungen `character.*`. Wer nie gespielt hat, erhält eine leere Liste und keinen Ranglisteneintrag. Weder Profilbild noch Name noch andere Gegenstände können mit diesem Token gelesen werden. Nach 90 Tagen ist eine neue Zustimmung nötig.
- **Speicherung:** Die Tabellen `oauth_codes` und `oauth_tokens` enthalten nur SHA-256-Werte von Code und Token. Kontolöschung räumt sie mit weg, Abgelaufenes verschwindet beim nächsten Vorgang und beim täglichen Aufräumen. Das Audit hält fest, wer sich bei welchem Kunden angemeldet hat, ohne Code und Token.
- **Wer nicht darf:** Konten ohne Freigabe und das Prüfkonto der App-Stores bekommen keinen Code.
- **Browser:** `token`, `userinfo`, `picture` und `runner` sind für Server gedacht; Anfragen mit `Origin` werden abgelehnt. Die Bestätigungsseite lässt sich nicht in fremde Seiten einbetten (`X-Frame-Options: DENY`, `frame-ancestors 'none'`).
- **Grenzen:** 30 Codes je Konto und 60 fehlgeschlagene Einlösungen je Adresse in 10 Minuten. Erfolgreiche Einlösungen zählen nicht, denn der Server der anderen Seite ruft immer von derselben Adresse aus auf.

Eine weitere Seite braucht einen Eintrag in `oauthClients`, ihren Namen in `OAuthRequest` (für den Hinweis vor der Anmeldung) und bei neuen Daten einen eigenen Umfang samt Text auf der Bestätigungsseite.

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

## Berechtigungen und einheitliche Rollen

App-Rechte hängen an den Rollen der Personenverwaltung (`personRoles`, Feature-Flag `rolePermissions` ab 0.27.0): Es gibt genau **einen** Ort, an dem Rollen zugewiesen werden („Person bearbeiten“ sowie beim Freigeben neuer Konten). Jede Rolle kann neben ihrem Namen null, eines oder mehrere App-Rechte tragen: `admin` („Admin“), `events` („Termine verwalten“), `cues` („Technik“), `script` („Drehbuch bearbeiten“) und `author` („Autor“). Die Rechte einer Rolle liegen im eigenen Store-Kind `rolePermissions` (damit ein Rückfall auf ältere Server beim Umbenennen einer Rolle keine Rechte überschreibt); `snapshot.personRoles` liefert `permissions` nur an Admins.

Die effektiven Kontorechte (`account.role` und `account.permissions`) werden für jedes freigegebene oder gesperrte verknüpfte Konto aus den Rollen seiner Person (`member.roleIds`) abgeleitet und synchron gehalten. Admins haben `events`, `cues` und `script` immer; `script` schließt `cues` ein. `author` ist die Ausnahme: Es schließt `script` ein, gilt aber nur, wenn eine Rolle der Person `author` trägt – auch bei Admins. Bei Admin-Konten steht in `account.permissions` deshalb höchstens `author`. Admins können sich die Rolle `Autor` (und andere Rollen) selbst geben oder entziehen (ohne Push an sich selbst); nur das eigene `Admin`-Recht ist geschützt (`409 own_admin_protected`), und der letzte aktive freigegebene Admin bleibt immer erhalten (`409 last_admin`). Unbekannte gespeicherte Werte meldet das Profil nicht.

Bei der einmaligen Migration auf 0.27.0 (`migrations['role-permissions-v1']`) erhält die vorhandene Rolle „Technik“ das Recht `cues`, eine vorhandene Rolle „Autor“ erhält `author` (sonst wird sie neu angelegt), und es entsteht eine Rolle „Admin“ mit `admin` (eine gleichnamige Bestandsrolle wird nur wiederverwendet, wenn kein Nicht-Admin sie trägt). Bestehende Admins erhalten die Admin-Rolle, bestehende Autoren die Autor-Rolle, und bestehende Einzelrechte (`events`, `script`, `cues`) anderer Konten werden über eigene dedizierte Rechte-Rollen (`role-right-*`) erhalten, ohne Personen ungewollt in Vereinsgruppen wie „Technik“ aufzunehmen.

Das Recht `events` gilt für alle Termine, nicht nur für eingeladene:

- `event.save` und `event.delete` (auch Serien), `event.remindOpen`, `event.script`, `checkin.save`
- Terminfinder: `slotPool.save`, `slotPool.close`, `slotPool.delete`, `slotPool.remindOpen`, `slot.assign`
- `GET /admin/events/:id` (Rückmeldungen mit Absagegründen, Anwesenheit und die Abwesenheiten der Eingeladenen am Termintag; Abwesenheiten anderer Personen liefert der Server auch Admins hier nicht mehr)
- im Snapshot alle Termine und Terminfinder (nicht eingeladene mit „nicht eingeladen“), `memberAttendanceByEvent`, `arrivalsByEvent`, `checkinsByEvent`, `checkinVersions`, `implicitAttendanceByEvent` und die Erinnerungszeitpunkte an Terminen und Terminfindern
- Push „Kurzfristige Absage“ (abschaltbar)

Das Recht `cues` ist für die Technik: Cues (Licht, Ton, Technik, Requisite, Mikrofon) der veröffentlichten Drehbücher ändern, einfügen und löschen, sonst nichts. Es öffnet genau einen Weg, `POST …/script/ops` mit `live: true`, und auch dort nur Änderungen an Cues; Text, Entwürfe, Verlauf und Randnotizen bleiben zu wie für alle anderen ([script-editor.md](script-editor.md), „Nur Cues“). Die App bietet es nur an, wenn der Server `cueEditing` meldet. Apps bis 0.22 kennen es nicht und lassen es beim Speichern der Rechte, wie es war (`known`, siehe unten). Ab 0.27.0 trägt die Rolle „Technik“ dieses Recht direkt (und lässt sich unter „Rollen verwalten“ jederzeit anpassen).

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

- `personRole.save` (`{ id?, version?, name, permissions?, known? }`, nur Admins, frische Token-Prüfung): legt Rollen an oder ändert Name und angehängte Rechte (`['admin', 'events', 'cues', 'script', 'author']`, minimal und kanonisch normalisiert). Fehlt `permissions` (ältere Apps bis 0.26), bleiben bestehende Rechte erhalten; `known` schützt dem Client unbekannte Rechte. Das Entfernen von `admin` scheitert, wenn der ausführende Admin selbst dadurch seine Admin-Rechte verliert (`409 own_admin_protected`) oder kein freigegebener aktiver Admin bliebe (`409 last_admin`). Änderungen werden sofort in derselben Transaktion auf alle verknüpften Konten der Rolleninhaber übertragen (inkl. `authorChanged`/`claimDrafts` und Push an andere freigegebene aktive Personen; niemals Push an sich selbst).
- `member.save` (`{ id?, version?, name, active, roleIds }`, nur Admins, frische Token-Prüfung): weist Rollen zu und leitet `role`/`permissions` eines verknüpften Kontos unmittelbar ab. Selbst-Entzug von `admin` scheitert mit `409 own_admin_protected`, letzter Admin mit `409 last_admin`; das eigene `Autor`-Recht und sonstige Rollen darf ein Admin frei umschalten (ohne Selbst-Push).
- `account.approve` (`{ uid, version, personId, roleIds?, memberVersion?, role?, permissions? }`, nur Admins): neue Apps übergeben `roleIds` und `memberVersion` (Konfliktprüfung `409 version_conflict`), aktualisieren die Rollen der Person und leiten die Kontorechte ab. Ältere Apps ohne `roleIds` übernehmen vorhandene Nicht-Admin-Rollenrechte der Person (z. B. `Technik`, `Autor` oder `events`) und scheitern mit `409 role_managed`, falls die Person bereits eine Admin-Rolle trägt und `role: 'member'` gesendet wurde.
- `account.status` auf `suspended` behält die Rechte (sie ruhen und gelten nach erneuter Freigabe wieder), auf `rejected` werden `role: 'member'` und `permissions: []` zurückgesetzt; erneute Freigabe (`approved`) leitet die Rechte wieder aus den aktuellen Rollen der Person ab. `account.reconsider` löst die Personenzuordnung und leert die Rechte.
- Übergang für ältere Apps bis 0.26 (`account.role`, `account.permissions`): Änderungen werden auf dedizierte Rechte-Rollen (`role-admin`, `role-author`, `role-right-*`) abgebildet, damit Rollen und Konten konsistent bleiben. Ein Entzug, der an einer Vereins- oder Mehrfachrolle hängt (z. B. „Technik“ oder eine eigene Sammelrolle), wird mit `409 role_managed` abgelehnt. Bei Admin-Konten lässt `account.permissions` weiterhin nur `author` zu (`409 admin_has_all` für alles andere), ohne Selbst-Push bei eigenem Konto.

Der Server prüft Rolle und Rechte bei jeder Anfrage aus der eigenen Datenbank; eine Änderung gilt sofort mit der nächsten Anfrage. Vorgemerkte Offline-Änderungen nach einem Entzug scheitern mit `forbidden` und bleiben als fehlgeschlagen sichtbar. Inhaber von `events` können wie Admins Termine samt Push („Neuer Termin“, Änderungen, Absagen, Terminfinder) an die Eingeladenen auslösen. Deshalb speichert der Server an Terminen und Terminfindern `createdBy` und `updatedBy` (Personen-ID). Die App zeigt allen mit dem Recht unter „Probenleitung“ „Zuletzt geändert von …“; anderen Mitgliedern liefert der Server diese Felder nicht. Zusätzlich hält das Änderungsprotokoll jede Aktion mit ausführendem Konto fest. Ausgenommen ist das laufende Speichern am Drehbuch: Es steht mit Person und Zeit im Verlauf des Stücks, auch jede Änderung der Technik. Den Verlauf sehen nur Inhaber von `script`, bei privaten Arbeitsfassungen nur der Autor; er wird nach 90 Tagen gelöscht; anlegen, veröffentlichen, wiederherstellen, löschen und übernehmen stehen im Änderungsprotokoll.

## Übersicht „Personen & Zugänge“

Admins sehen unter „Admin → Personen & Zugänge“ ganz oben einen eigenen Block „Wartet auf Zuordnung (n)“ mit den Registrierungen, die sich freigeben lassen, samt „Prüfen & verknüpfen“. Suche und Filter verändern diesen Block nicht, damit keine Registrierung in der Liste untergeht. Darunter steht jede aktive Person mit Foto, Rollen und ihrem Konto (oder „Kein Konto“), danach die übrigen Konten ohne Person (unbestätigt, abgelehnt, gesperrt) und am Ende, standardmäßig eingeklappt, „Nicht aktiv (n)“; eine Suche oder ein Filter klappt den Abschnitt auf. Der Status kommt allein aus dem Konto: „Freigegeben“, „Wartet auf Freigabe“ (`pending` mit bestätigter Identität), „E-Mail unbestätigt“, „Gesperrt“, „Abgelehnt“ oder „Kein Konto“. Unabhängig davon stehen „Person inaktiv“ (der Server verweigert dann den Zugang) und „Konto ohne Person“ (`personId` leer, gleich welcher Status). Der Block „Wartet auf Zuordnung“ zählt wie Hub, Heute und die Registrierungs-Push nur Konten, die sich freigeben lassen; die Registrierungs-Push hebt das Konto darin hervor.

Die Rechte einer Zeile erscheinen als Pillen: „Admin“, „Termine verwalten“, „Technik“, „Drehbuch bearbeiten“, „Autor“, „Regie: <Stück>“ für nicht archivierte Produktionen (aus `directorMemberIds`, nur Anzeige) oder „Mitglied“. Rolle und Rechte gesperrter Konten sind gedämpft mit „ruht“ markiert, weil sie mit „Wieder freigeben“ wieder gelten. Abgelehnte Konten zeigen keine Rechte: Sie kommen nur über „Erneut prüfen“ als neue Registrierung zurück, die Rolle und Rechte zurücksetzt. Die Zusammenfassung zählt Admins und Rechte nur, wo sie gerade gelten (nicht bei gesperrten Konten oder inaktiven Personen); die Rechte-Filter finden gesperrte Inhaber weiterhin. Filter gibt es nach Status, Rechten und Rollen; die Zusammenfassung springt in den passenden Filter.

Ein Tipp auf eine Person öffnet den Personeneditor. Dort gibt es genau **einen** Ort für Rollen und App-Rechte: die gemeinsamen Rollen-Chips (mit Vorschau der daraus folgenden App-Rechte); das eigene Admin-Recht ist dabei gegen versehentliches Entfernen geschützt, während `Autor` und alle anderen Rollen frei umschaltbar bleiben. Der Abschnitt „App-Zugang“ darunter bündelt Status- und Rechte-Pillen, Login-Adresse mit Anbieter, Bestätigung, letzter Aktivität und Freigabedatum sowie Kontoverwaltung („Konto verknüpfen“, „Prüfen & verknüpfen“, „Passwort-Link erzeugen…“, „Zugang sperren“, „Wieder freigeben“, „Konto löschen“). Das Drei-Punkte-Menü einer Zeile führt über „Person & Rollen bearbeiten“ an dieselbe Stelle; ein separates zweites Rechte-Menü gibt es ab 0.27.0 nicht mehr (ältere Server ohne `rolePermissions` zeigen weiterhin das bisherige Blatt „Rechte bearbeiten…“). Änderungen an Rollen mit App-Rechten brauchen eine Verbindung und werden nicht offline vorgemerkt. Ohne Verbindung zeigt die Seite die Personen aus dem lokalen Stand ohne Zugangsangaben, damit sie sich weiter bearbeiten lassen.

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
