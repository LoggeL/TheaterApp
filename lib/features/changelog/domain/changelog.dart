/// One app version in "Was ist neu".
class ChangelogEntry {
  const ChangelogEntry({
    required this.version,
    required this.date,
    required this.items,
  });

  /// Version name as in pubspec.yaml, e.g. "0.7.0".
  final String version;

  /// Release date as shown to members, e.g. "18. Oktober 2026".
  final String date;

  /// Short points in everyday language.
  final List<String> items;
}

/// Was ist neu – newest version first.
///
/// Written for ensemble members, not developers: say in the "du" form what
/// they can do now or what got better. No technical terms (server, sync,
/// push token, refactoring …) and no internal rebuilds. Things only the
/// admins see go into one short "Für die Theaterleitung: …" point.
///
/// Add an entry with every version bump; a test checks that the first entry
/// matches the app version.
const changelog = [
  ChangelogEntry(
    version: '0.27.0',
    date: '2. Januar 2027',
    items: [
      'Für Technik und Autoren: Deine Vereinsrollen wie „Technik“ oder „Autor“ bringen die passenden App-Rechte jetzt direkt mit – etwa Cues im Drehbuch eintragen oder eigene Stücke schreiben.',
      'Für die Theaterleitung: Rollen und App-Rechte liegen jetzt an genau einem Ort. Unter „Rollen verwalten“ legst du fest, welche App-Rechte an einer Rolle hängen (einschließlich „Admin“), und unter „Person bearbeiten“ sowie bei der Kontofreigabe weist du Rollen gesammelt zu – auch „Autor“ für dich selbst, während dein eigenes Admin-Recht geschützt bleibt. Ältere App-Versionen können Personen mit bestehender Admin-Rolle erst nach dem Update freigeben.',
    ],
  ),
  ChangelogEntry(
    version: '0.26.0',
    date: '2. Januar 2027',
    items: [
      'Für alle, die Stücke schreiben: Du kannst jetzt auch einzelne Szenen als reguläre Ausgabe veröffentlichen und weitere Szenen später nachreichen. Unveröffentlichte Szenen bleiben dabei ganz in deiner Arbeitsfassung.',
      'Für alle: Auch teilweise veröffentlichte Stücke erscheinen wie gewohnt als Drehbuch – mit „Text lernen“, Besetzung und Cues für die veröffentlichten Szenen. „Text lernen“ holt neu erschienene Szenen automatisch nach, ohne einen laufenden Durchgang zu unterbrechen.',
      'Für Autoren: In deinen eigenen Stücken gibt es jetzt auf Abruf die KI-Hilfe – für Lektorat, Logik & Vergessenes, Steckbrief-Vorschläge, Zeitleiste & Stränge sowie Zusammenfassungen. Nichts wird automatisch geändert; du wählst einzeln aus, was du übernimmst. Für die Prüfung geht der Text des Stücks ohne Namen des Ensembles an OpenAI.',
    ],
  ),
  ChangelogEntry(
    version: '0.25.1',
    date: '1. Januar 2027',
    items: [
      'Wenn du dich mit deinem Theater-Konto bei einem anderen Angebot anmeldest, siehst du vor der Bestätigung, welche Daten es später erneut abrufen darf und wie lange.',
    ],
  ),
  ChangelogEntry(
    version: '0.25.0',
    date: '31. Dezember 2026',
    items: [
      'Mit deinem Theater-Konto kannst du dich jetzt auch bei anderen Angeboten anmelden. Ein eigenes Passwort brauchst du dort nicht.',
      'Vorher fragt dich die App und zeigt dir, was weitergegeben wird. Deine E-Mail-Adresse und dein Passwort bleiben immer hier.',
    ],
  ),
  ChangelogEntry(
    version: '0.24.3',
    date: '27. Dezember 2026',
    items: [
      'Für ein kommendes Figurenpaket haben wir die Farbe eines Kleides korrigiert.',
    ],
  ),
  ChangelogEntry(
    version: '0.24.2',
    date: '26. Dezember 2026',
    items: [
      'Für ein kommendes Figurenpaket haben wir eine weitere Rolle vorbereitet.',
    ],
  ),
  ChangelogEntry(
    version: '0.24.1',
    date: '26. Dezember 2026',
    items: [
      'Für Autoren: „Gliedern“ legt sofort los und fragt nicht mehr nach. Was die App nicht selbst zuordnen kann, geht dafür wie bisher an OpenAI.',
    ],
  ),
  ChangelogEntry(
    version: '0.24.0',
    date: '26. Dezember 2026',
    items: [
      'Für alle, die Stücke schreiben: Du kannst jetzt frei schreiben wie auf einem leeren Blatt, ohne Rollen und Zeilen einzuteilen. Neue Stücke beginnen so. Sonst wechselst du oben an der Szene zwischen „Frei“ und „Gegliedert“.',
      'Ist eine Szene fertig, macht „Gliedern“ daraus Sprechzeilen und Regieanweisungen. Kein Wort wird geändert. Du siehst das Ergebnis vorher und kannst es berichtigen.',
      'Für Autoren: Was die App nicht selbst zuordnen kann, ordnet in deinen eigenen Stücken eine KI. Dafür geht der Text der Szene an OpenAI.',
      '„Freigeben“ steht in deinen eigenen Stücken jetzt oben rechts. Dort gibst du einzelne Szenen frei oder veröffentlichst das ganze Stück.',
    ],
  ),
  ChangelogEntry(
    version: '0.23.0',
    date: '25. Dezember 2026',
    items: [
      'Für Autoren: Ein Stück, das du neu beginnst, siehst nur du, auch nach dem Veröffentlichen. Alle anderen lesen die Ausgabe, die du zuletzt veröffentlicht hast.',
      'Du kannst einzelne Szenen vorab freigeben, für ausgewählte Reviewer oder für das ganze Ensemble. Reviewer schreiben dir Anmerkungen zu einer Zeile oder zur ganzen Szene. Notizen, Figuren und Stoff siehst immer nur du; wer bisher bei dir mitschreiben durfte, ist jetzt Reviewer.',
      'Unter „Meine Stücke“ fängst du mit einem Titel an und schreibst sofort los. „Weiterschreiben“ öffnet dein Stück dort, wo du aufgehört hast.',
      'Beim Schreiben siehst du, wie viele A4-Seiten dein Stück hat. Unter „Drucken & Exportieren …“ bekommst du es mit einem Tipp als Word-Datei.',
      'Die neue „Übersicht“ im Drehbuch-Editor zeigt, wer in welcher Szene welche Rolle spielt und was dort zu tun ist, auch bei stummen Auftritten.',
      'Für alle: Zu jedem Drehbuch aus der App gibt es eine Cue-Liste für Licht, Ton, Technik und Requisiten, zum Drucken oder als Tabelle. Freigegebene Szenen findest du unter „Drehbücher“ bei „Für dich freigegeben“.',
      'Für die Technik: Mit dem neuen Recht „Technik“ kannst du Cues direkt im Drehbuch und in der Cue-Liste ändern, ergänzen und löschen. Alle sehen es sofort.',
      'Für die Theaterleitung: Das Recht „Technik“ vergebt ihr unter „Personen & Zugänge“. Private Stücke verwaltet ihr wie immer, nur den Text seht ihr erst nach der Veröffentlichung.',
    ],
  ),
  ChangelogEntry(
    version: '0.21.0',
    date: '24. Dezember 2026',
    items: [
      'Für alle, die Stücke schreiben: Was du neben dem Text festhältst, von Figuren bis Notizbuch, gehört jetzt dir allein. Sonst sieht es niemand in der App, auch kein Admin.',
      'Du entscheidest je Stück und je Person, welche Teile jemand lesen oder daran mitschreiben darf. Das geht im Drehbuch-Editor unter „Story freigeben …“, und du kannst es jederzeit zurücknehmen.',
      'Hat jemand dir etwas aus einem Stück freigegeben, findest du es unter „Drehbücher“ bei „Für dich freigegeben“.',
      'Für die Theaterleitung: Eigene Storys schreibt nur, wer das neue Recht „Autor“ hat. Ihr vergebt es unter „Personen & Zugänge“, auch an Admins.',
    ],
  ),
  ChangelogEntry(
    version: '0.20.0',
    date: '24. Dezember 2026',
    items: [
      'Für alle, die Stücke schreiben: Neben dem Text ist jetzt Platz für alles, woraus er entsteht. Figuren, Beziehungen, Handlungsstränge, Zeitleiste, Notizbuch und der Stoff stehen direkt beim Drehbuch.',
      'Ein Einfall zwischendurch? Mit der Glühbirne hältst du ihn fest, ohne deine Stelle im Text zu verlassen.',
      'Ein neues Stück beginnt, womit du willst: mit einer Szene, einer Idee, einer Figur oder einem einzigen Satz. Diese Vorarbeit sehen nur die, die das Drehbuch bearbeiten dürfen.',
    ],
  ),
  ChangelogEntry(
    version: '0.19.1',
    date: '23. Dezember 2026',
    items: [
      'Wer in der App Regie führt, steuert damit wieder die Bühnenansicht auf skript.logge.top. Jede angetippte Zeile erscheint dort sofort.',
      'Umgekehrt folgst du in der App auch dann der Regie, wenn sie jemand auf skript.logge.top führt.',
      'Auf iPhone und iPad sollte es jetzt seltener haken, wenn du einen Bereich zum ersten Mal öffnest. Hakt es bei dir trotzdem noch, schreib uns über „Feedback geben“.',
    ],
  ),
  ChangelogEntry(
    version: '0.19.0',
    date: '23. Dezember 2026',
    items: [
      'Drehbücher entstehen jetzt direkt in der App. Wer am Stück schreibt, veröffentlicht eine neue Ausgabe, und du liest sie hier.',
      'Ein Strich am Rand zeigt dir im Drehbuch, welche Zeilen sich in der neuesten Ausgabe geändert haben. Deine Notizen, Lesezeichen und Kommentare bleiben an ihrer Zeile.',
      'Hinweise mit „Rückgängig“ verschwinden nach ein paar Sekunden von selbst und liegen nicht mehr auf dem Text.',
      'Für die Theaterleitung: Mit dem neuen Recht „Drehbuch bearbeiten“ können ausgewählte Personen Stücke schreiben, Zeilen berichtigen und Cues eintragen. Eure bisherigen Drehbücher übernehmt ihr in der Verwaltung.',
    ],
  ),
  ChangelogEntry(
    version: '0.18.1',
    date: '23. Dezember 2026',
    items: ['Kleine Verbesserungen bei Darstellung und Übersicht.'],
  ),
  ChangelogEntry(
    version: '0.18.0',
    date: '23. Dezember 2026',
    items: [
      'Die App ist übersichtlicher geworden. „Heute“ sammelt alles, was noch auf dich wartet, in einer Liste. Unter „Termine“ siehst du mehr auf einen Blick und sagst direkt in der Liste zu oder ab.',
      '„Post“ zeigt Mitteilungen, Abstimmungen, Formulare und den Terminfinder zusammen. Was auf deine Antwort wartet, steht oben.',
      '„Skript“ heißt jetzt „Drehbuch“. Beim Lesen hat der Text mehr Platz; Szenen, Einsätze und deine Rolle findest du unten.',
      'Benachrichtigungen, Passwort, Anmeldearten und Abmelden findest du jetzt unter „Ich › Einstellungen“.',
      'Wir haben viel dafür getan, dass die App flüssiger läuft, vor allem auf iPhones. Hakt es bei dir noch, schreib uns über „Feedback geben“.',
      'Für die Theaterleitung: Rückmeldungen und Anwesenheit eines Termins stehen auf einer Seite, und der Speichern-Knopf sagt, wie viele Personen er informiert.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.17',
    date: '16. Dezember 2026',
    items: [
      'Das Drehbuch hebt deine Regieanweisungen auch in Szenen hervor, in denen du sprichst. Bei Romeo und Julia erkennt es Paris auch als Graf.',
      'Bei Romeo und Julia stehen die Mikrofonnummern jetzt an den Dialogen und in den Ein- und Ausschalthinweisen.',
      'Ein Fehler bei der Anmeldung mit Passkey wurde behoben.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.16',
    date: '16. Dezember 2026',
    items: [
      'In den Leseeinstellungen kannst du die echten Namen in Klammern hinter den Rollennamen einblenden.',
      'Die Szenenübersicht markiert jetzt auch deine Einsätze ohne Text. Im Drehbuch steht der Hinweis direkt unter der Szenenüberschrift.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.15',
    date: '15. Dezember 2026',
    items: [
      'Für einen der nächsten Termine haben wir eine neue Bühne mit eigenen Requisiten vorbereitet.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.14',
    date: '14. Dezember 2026',
    items: [
      'Wir haben bei 13 Figuren die Gesichter, Haare und Körperproportionen überarbeitet.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.13',
    date: '14. Dezember 2026',
    items: [
      'Neue Bühnen erscheinen erst zum geplanten Termin in der Garderobe und in den Kisten.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.12',
    date: '14. Dezember 2026',
    items: [
      'Die bisherigen Legacy-Skins findest du jetzt in den Farbstufen. Dein Glanz bleibt erhalten.',
      'Jeder abgeschlossene Lauf erhöht die Glanzchance deiner angelegten Skins um 0,25 Prozentpunkte, wenn du sie wieder ziehst. In der Garderobe siehst du deine Chance für die Zufallskiste.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.11',
    date: '13. Dezember 2026',
    items: [
      'Wenn du nach einer Zusage doch nicht kannst, öffne den Termin, wähle „Kann nicht“ und bestätige mit „Absagen“.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.10',
    date: '9. Dezember 2026',
    items: [
      'Auf dem Handy erreichst du die Schaltflächen im Querformat leichter.',
      'Auf iPhone und iPad bleiben die Tippflächen der Web-App nach dem Drehen an der richtigen Stelle.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.9',
    date: '9. Dezember 2026',
    items: [
      'Du siehst jetzt auf einen Blick, welche Kostüme du schon freigeschaltet hast.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.8',
    date: '7. Dezember 2026',
    items: [
      'Louis trägt als Graf Thaddäus jetzt auch den Schlafanzug aus der Küchenszene.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.7',
    date: '5. Dezember 2026',
    items: ['Korrigierte Figuren-Animation und kleine Verbesserungen.'],
  ),
  ChangelogEntry(
    version: '0.17.6',
    date: '30. November 2026',
    items: ['Überarbeitete Figuren-Grafik und kleine Verbesserungen.'],
  ),
  ChangelogEntry(
    version: '0.17.5',
    date: '30. November 2026',
    items: ['Kleine Verbesserungen und Fehlerbehebungen.'],
  ),
  ChangelogEntry(
    version: '0.17.4',
    date: '30. November 2026',
    items: [
      'Überarbeitete Figuren-Grafiken sowie kleine Verbesserungen und Fehlerbehebungen.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.3',
    date: '24. November 2026',
    items: [
      'Überarbeitete Sagenhaft-Figuren mit ihren vertrauten Kostümen im einheitlichen Stil der übrigen Figuren.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.2',
    date: '24. November 2026',
    items: [
      'Behebt einen Darstellungsfehler im Querformat im Browser, bei dem die Anzeige nach dem Drehen dunkel bleiben konnte.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.1',
    date: '24. November 2026',
    items: [
      'Flüssigere Darstellung und schnellere Ladezeiten in der ganzen App sowie im Browser.',
      'Gewertete Läufe der Wochenprobe zählen jetzt auch für die Gesamt- und Monatsrangliste, während Training getrennt bleibt.',
      'Überarbeitete Figuren-Grafiken und kleine Verbesserungen im Hintergrund.',
    ],
  ),
  ChangelogEntry(
    version: '0.17.0',
    date: '23. November 2026',
    items: [
      'Mehrfachauswahl-Abstimmungen kannst du jetzt direkt auf „Heute“ ankreuzen, und offene Formulare erscheinen dort sowie als eigener Filter im Postfach.',
      'Automatische Mikrofon-Hinweise (EIN/AUS und Kanal) sind jetzt im Drehbuch und im PDF klar sichtbar, und die App startet aus dem Zwischenspeicher sofort ohne Wartezeit.',
      'Weitere Verbesserungen an Pause, Darstellung, Tagesaufgaben, Wochenprobe, Kisten und Sammlung (mit Suche, Filtern, Sortierung und Schnell-Anlegen).',
      'Für die Theaterleitung: Anwesenheitsliste mit festem Speichern-Balken, Statusfiltern und Rollensuche sowie Suche in den Rückmeldungen und Statusübersicht im Skin-Plan.',
    ],
  ),
  ChangelogEntry(
    version: '0.16.8',
    date: '23. November 2026',
    items: [
      'Dein Ergebnis der Wochenprobe erscheint jetzt beim Öffnen der App. Noch ungelesene Ergebnisse werden nacheinander angezeigt.',
      'Die Wochenprobe endet pünktlich um Mitternacht. Später beendete Läufe zählen als Training, nicht mehr für die Wochenwertung.',
    ],
  ),
  ChangelogEntry(
    version: '0.16.7',
    date: '19. November 2026',
    items: [
      'Bei Abstimmungen mit Mehrfachauswahl kannst du mehrere Antworten ankreuzen. Ein zweiter Tipp nimmt das Häkchen zurück.',
      'Für die Theaterleitung: Du kannst die Mehrfachauswahl auch bei laufenden Abstimmungen einschalten, Antworten ergänzen und Tippfehler korrigieren. Die Stimmen bleiben bei der jeweiligen Antwort.',
    ],
  ),
  ChangelogEntry(
    version: '0.16.6',
    date: '18. November 2026',
    items: ['Kleine Verbesserungen und Feinschliff im Hintergrund.'],
  ),
  ChangelogEntry(
    version: '0.16.5',
    date: '17. November 2026',
    items: ['Kleine Verbesserungen und Fehlerbehebungen.'],
  ),
  ChangelogEntry(
    version: '0.16.4',
    date: '17. November 2026',
    items: ['Für die Theaterleitung: Kleine Verbesserungen in der Verwaltung.'],
  ),
  ChangelogEntry(
    version: '0.16.3',
    date: '17. November 2026',
    items: [
      'Für die Theaterleitung: Im Release-Zeitplan der Verwaltung siehst du, wann neue Inhalte erscheinen, und kannst die Termine ohne neues Update anpassen.',
    ],
  ),
  ChangelogEntry(
    version: '0.16.2',
    date: '10. November 2026',
    items: [
      'Für die Theaterleitung: Im Skin-Viewer kannst du Figuren, Bühnenbilder, Hindernisse und Effekte in einer vergrößerbaren Spielszene ansehen.',
    ],
  ),
  ChangelogEntry(
    version: '0.16.1',
    date: '9. November 2026',
    items: [
      'Für die Theaterleitung: Im Skin-Viewer siehst du jetzt auch Kistenstapel, Soffitten und die vollständige Lichttraverse der geplanten Bühnenbilder.',
    ],
  ),
  ChangelogEntry(
    version: '0.16.0',
    date: '8. November 2026',
    items: [
      'Du kannst dich jetzt mit einem Passkey anmelden, zum Beispiel per Fingerabdruck oder Gerätesperre. Hinterlege ihn nach der Anmeldung unter "Anmeldearten > Passkeys". Passwort und Google bleiben verfügbar.',
      'Anmeldung, Registrierung und Freigabewartebildschirm sind neu gestaltet. Auch Termin-E-Mails sind übersichtlicher und besser lesbar.',
    ],
  ),
  ChangelogEntry(
    version: '0.15.3',
    date: '8. November 2026',
    items: [
      'Unter "Termine" findest du "Kalender abonnieren" jetzt im Drei-Punkte-Menü rechts oben. Dort kannst du deine Termine zu Google Kalender oder deiner Kalender-App hinzufügen.',
      'Anleitungen helfen dir beim Einrichten des Abos. Du kannst den persönlichen Link kopieren oder deine Termine einmalig als Kalenderdatei herunterladen.',
    ],
  ),
  ChangelogEntry(
    version: '0.15.2',
    date: '8. November 2026',
    items: ['Kleinere Verbesserungen an der Sammlung.'],
  ),
  ChangelogEntry(
    version: '0.15.1',
    date: '8. November 2026',
    items: ['Weitere Verbesserungen an Belohnungen und Sammlung.'],
  ),
  ChangelogEntry(
    version: '0.15.0',
    date: '8. November 2026',
    items: ['Weitere Verbesserungen an Darstellung und Sammlung.'],
  ),
  ChangelogEntry(
    version: '0.14.1',
    date: '8. November 2026',
    items: [
      'Unter „Unser Ensemble“ und in der Personensuche siehst du nur aktive Mitglieder.',
    ],
  ),
  ChangelogEntry(
    version: '0.14.0',
    date: '6. November 2026',
    items: [
      'Fällt ein Termin aus, siehst du ihn weiterhin im Spielplan, deutlich als „Abgesagt“ markiert und auf Wunsch mit Grund. Hattest du zugesagt, bekommst du eine Benachrichtigung.',
      'Für die Theaterleitung: Termine lassen sich absagen und die Absage wieder zurücknehmen.',
    ],
  ),
  ChangelogEntry(
    version: '0.13.8',
    date: '4. November 2026',
    items: [
      'Auf der Creepshow-Bühne erkennst du die Hindernisse besser: Die Guillotine glänzt, der Hackblock ist blutrot und der Stoff darüber helllila.',
      'Das Bücherregal hat viele bunte Buchrücken, der Sarkophag ist golden und ägyptisch gestaltet.',
    ],
  ),
  ChangelogEntry(
    version: '0.13.7',
    date: '2. November 2026',
    items: [
      'Sammlung und Kisten sind übersichtlicher aufgeteilt.',
      'Kisten sind jetzt günstiger.',
    ],
  ),
  ChangelogEntry(
    version: '0.13.6',
    date: '2. November 2026',
    items: [
      'Neu: monatliche Belohnungen für die Aktivsten des Monats.',
      'Weitere Möglichkeiten, Kisten zu öffnen.',
      'Eine Tagesaufgabe wird jetzt richtig gewertet.',
    ],
  ),
  ChangelogEntry(
    version: '0.13.5',
    date: '1. November 2026',
    items: ['Weitere Verbesserungen an Darstellung und Sammlung.'],
  ),
  ChangelogEntry(
    version: '0.13.4',
    date: '1. November 2026',
    items: [
      'Für die Theaterleitung: Du kannst einen Passwort-Link erzeugen und persönlich weitergeben, wenn jemand sein E-Mail-Postfach nicht öffnen kann.',
      'Verbesserungen an Darstellung und Sammlung.',
    ],
  ),
  ChangelogEntry(
    version: '0.13.3',
    date: '31. Oktober 2026',
    items: ['Verbesserungen an Darstellung und Sammlung.'],
  ),
  ChangelogEntry(
    version: '0.13.2',
    date: '30. Oktober 2026',
    items: [
      'Die App startet deutlich schneller: Deine gespeicherten Daten sind sofort da, Neues kommt im Hintergrund dazu.',
      'Termine, Nachrichten und Drehbücher öffnen zügiger, und alles läuft flüssiger.',
      'Bilder in der Garderobe laden schneller und werden nicht mehr jedes Mal neu geholt.',
      'Weitere Verbesserungen an Darstellung und Sammlung.',
    ],
  ),
  ChangelogEntry(
    version: '0.13.1',
    date: '29. Oktober 2026',
    items: [
      'Die Garderobe zeigt übersichtlich, was dir je Stufe und Stück noch fehlt. Jede gefundene Figur hat eine eigene Seite mit Animation.',
      'Jede Person bekommt eine eigene Figur geschenkt. Weitere eigene Rollen gibt es in Kisten.',
      'Weitere Verbesserungen an Darstellung und Sammlung.',
    ],
  ),
  ChangelogEntry(
    version: '0.13.0',
    date: '27. Oktober 2026',
    items: [
      'Neue Kostümsets kommen nach und nach in die Garderobe. Jedes Set bringt ein eigenes gemeinsames Laufziel mit.',
      'Wer zum neuen Ziel beiträgt, bekommt beim Erreichen drei Kisten nur aus diesem Kostümset.',
      'Am 30. Oktober wird die Creepshow-Bühne für alle freigeschaltet, am 29. November folgt die Weihnachtsbühne.',
    ],
  ),
  ChangelogEntry(
    version: '0.12.3',
    date: '25. Oktober 2026',
    items: ['Weitere Verbesserungen an Darstellung und Sammlung.'],
  ),
  ChangelogEntry(
    version: '0.12.2',
    date: '25. Oktober 2026',
    items: [
      'Die Bewegung von Hintergrund und Dekoration lässt sich jetzt ausschalten. Deine Auswahl bleibt auf dem Gerät gespeichert.',
      'Bei reduzierter Bewegung im System bleiben Hintergrund und Dekoration automatisch ruhig.',
    ],
  ),
  ChangelogEntry(
    version: '0.12.1',
    date: '25. Oktober 2026',
    items: [
      'In der Garderobe siehst du direkt deine Sammlung und wählst die gewünschte Kategorie. Kisten, Tagesmissionen und Ensemble haben einen eigenen Reiter; längere Erklärungen klappst du bei Bedarf auf.',
      'Mit großer Schrift bleiben die Reiter lesbar und die Figuren in den Karten gut sichtbar.',
      'Den Post-Reiter erkennst du jetzt am Briefsymbol.',
    ],
  ),
  ChangelogEntry(
    version: '0.12.0',
    date: '25. Oktober 2026',
    items: [
      'Formulare in Mitteilungen kannst du direkt ausfüllen, unterschreiben und abgeben oder als PDF exportieren.',
      'Deine abgegebenen Antworten kannst du nachlesen und bei Bedarf löschen. Gesundheitsangaben bleiben freiwillig und werden gesondert bestätigt.',
      'Für die Theaterleitung: Eigene Formulare erstellen, als Vorlage speichern und an Mitteilungen anhängen. Eine bearbeitbare Vorlage für die Probenfreizeit ist dabei.',
    ],
  ),
  ChangelogEntry(
    version: '0.11.7',
    date: '25. Oktober 2026',
    items: ['Weitere Verbesserungen im Hintergrund.'],
  ),
  ChangelogEntry(
    version: '0.11.6',
    date: '25. Oktober 2026',
    items: ['Kleine Verbesserungen im Hintergrund.'],
  ),
  ChangelogEntry(
    version: '0.11.5',
    date: '24. Oktober 2026',
    items: ['Kleine Verbesserungen und mehr Stabilität.'],
  ),
  ChangelogEntry(
    version: '0.11.4',
    date: '24. Oktober 2026',
    items: ['Kleine Verbesserungen und Fehlerbehebungen.'],
  ),
  ChangelogEntry(
    version: '0.11.3',
    date: '24. Oktober 2026',
    items: [
      'Für die Theaterleitung: Nach einem Termin erinnert eine Benachrichtigung '
          'daran, die Anwesenheit zu erfassen. Erfasst niemand, werden nach '
          '24 Stunden die eigenen Zusagen als „da“ übernommen; korrigieren geht '
          'jederzeit.',
      'Kleinere Verbesserungen und Feinschliff.',
    ],
  ),
  ChangelogEntry(
    version: '0.11.2',
    date: '24. Oktober 2026',
    items: [
      'Neue Einstellung „Leistungsdaten senden“ unter Benachrichtigungen & '
          'Darstellung: Sie hilft uns, Ruckler auf verschiedenen Geräten zu '
          'finden, und lässt sich jederzeit abschalten.',
      'Kleinere Verbesserungen und Feinschliff.',
    ],
  ),
  ChangelogEntry(
    version: '0.11.1',
    date: '24. Oktober 2026',
    items: ['Weitere kleine Verbesserungen und Feinschliff.'],
  ),
  ChangelogEntry(
    version: '0.11.0',
    date: '24. Oktober 2026',
    items: ['Kleine Verbesserungen und Feinschliff hinter den Kulissen.'],
  ),
  ChangelogEntry(
    version: '0.10.2',
    date: '21. Oktober 2026',
    items: [
      'Kleine Verbesserungen und Feinschliff, damit die App im Browser auf dem '
          'iPhone flüssiger läuft.',
    ],
  ),
  ChangelogEntry(
    version: '0.10.1',
    date: '21. Oktober 2026',
    items: [
      'Kleine Verbesserungen und Feinschliff, damit die App besonders auf dem '
          'iPhone flüssiger läuft.',
    ],
  ),
  ChangelogEntry(
    version: '0.10.0',
    date: '21. Oktober 2026',
    items: [
      'Neu: Bei manchen Proben bist du automatisch eingeplant und sagst nur '
          'ab, wenn du nicht kannst. Zwei Tage vorher erinnert dich die App '
          'mit „Ok“ und „Komme nicht“.',
      'Hast du das Recht „Termine verwalten“, legst du Termine selbst an, '
          'änderst sie und siehst die Rückmeldungen – alles im Reiter '
          '„Termine“.',
      'Für die Theaterleitung: „Personen & Zugänge“ zeigt alle Personen mit '
          'Zugang und Rechten an einem Ort; neue Registrierungen stehen ganz '
          'oben.',
      'Terminserien bearbeitest du jetzt als Ganzes: Im Termin-Editor wählst '
          'du „Nur dieser Termin“ oder „Ganze Serie“ und kannst die Serie über '
          '„Wiederholen bis“ verlängern oder früher beenden.',
      'Kleine Verbesserungen und Feinschliff.',
    ],
  ),
  ChangelogEntry(
    version: '0.9.1',
    date: '19. Oktober 2026',
    items: [
      'Neu: Kalender abonnieren – deine Termine erscheinen automatisch in '
          'deinem eigenen Kalender und bleiben dort aktuell. Termine, bei '
          'denen du abgesagt hast, tauchen nicht auf. Du findest es unter '
          '„Benachrichtigungen & Darstellung“.',
      'Speicherst du einen einzelnen Termin für deinen Kalender, trägt die '
          'Datei jetzt den Namen des Termins.',
      'Kleine Verbesserungen und Feinschliff.',
    ],
  ),
  ChangelogEntry(
    version: '0.9.0',
    date: '19. Oktober 2026',
    items: [
      'Neu: „Text lernen“ – du siehst das Stichwort, deckst deinen Text '
          'Schritt für Schritt auf und merkst dir, was schon sitzt. Du '
          'findest es bei jedem Stück unter „Skript“.',
      'Zu jedem Stück siehst du jetzt, wer welche Rolle spielt und wer in '
          'Regie und Team dabei ist – auch bei älteren Stücken.',
      'Unter „Benachrichtigungen & Darstellung“ wählst du selbst, welche '
          'Push-Nachrichten du bekommst.',
      'Fällt ein Termin aus, bekommst du eine Push-Nachricht. Bei '
          'Änderungen meldet sich die App nur noch, wenn sich Zeit oder Ort '
          'ändern.',
      '„Dein nächster Termin“ zeigt keine Termine mehr, die abgesagt sind '
          'oder bei denen du nicht kommst.',
      'Tippst du auf den Ort eines Termins, öffnet sich die Karte.',
      'Galerien und deine Rollen im Profil stehen jetzt mit dem Neuesten '
          'zuerst.',
      'Kürzere Namen unten in der Leiste: Skript, Post und Ich. „Mein '
          'Bereich“ ist übersichtlicher sortiert.',
      'Bessere Lesbarkeit durch stärkere Kontraste, hell wie dunkel.',
      'Fotos in Galerien laden zuverlässiger hoch, wenn gerade viel los ist.',
      'Für die Theaterleitung: Admin-Rechte vergeben und entziehen, '
          'Ortsvorschläge beim Anlegen von Terminen und eigene Push-Schalter '
          'für Meldungen an die Leitung.',
    ],
  ),
  ChangelogEntry(
    version: '0.8.2',
    date: '19. Oktober 2026',
    items: [
      'Kurze Botschutz-Frage bei der ersten Anmeldung.',
      'Kleine Verbesserungen.',
    ],
  ),
  ChangelogEntry(
    version: '0.8.1',
    date: '18. Oktober 2026',
    items: ['Kleine Verbesserungen und Feinschliff.'],
  ),
  ChangelogEntry(
    version: '0.8.0',
    date: '18. Oktober 2026',
    items: [
      'Sprechen mehrere Rollen eine Textstelle gemeinsam, steht sie im '
          'Drehbuch jetzt bei jeder dieser Rollen – auch beim Lernen.',
      'Unter „Unser Ensemble“ hat jede Person ein eigenes Profil mit Foto, '
          'Rollen und Aufgaben hinter den Kulissen. Unter „Profil bearbeiten“ '
          'schreibst du ein paar Sätze über dich.',
      'Die Theaterleitung kann dir auf dein Feedback antworten. Unter „Mein '
          'Feedback“ liest du die Antworten und schreibst zurück.',
      'Alle Neuerungen findest du jetzt auch unter „Mein Bereich › App › '
          'Changelog“.',
      'Im Browser startet und läuft die App auf vielen Geräten flüssiger.',
      'Auswahlknöpfe brechen ihre Beschriftung nicht mehr mitten im Wort um.',
      'Für die Theaterleitung: unter „Ensembles & Verteiler“ festlegen, wer zu '
          'welchem Stück gehört – neu Hinzugefügte bekommen eine '
          'Benachrichtigung – und Feedback direkt beantworten.',
    ],
  ),
  ChangelogEntry(
    version: '0.7.1',
    date: '18. Oktober 2026',
    items: [
      'Neu: Über „Mein Bereich › Feedback geben“ schickst du Ideen, Fehler '
          'oder Anregungen direkt an die Theaterleitung.',
      'Wartest du noch auf deine Freigabe, kannst du schon Benachrichtigungen '
          'einschalten – dann erfährst du sofort, wenn dein Zugang '
          'freigegeben ist.',
      'Im Browser scrollst du jetzt spürbar flüssiger durch Termine, '
          'Mitteilungen und Listen.',
      'Für die Theaterleitung: das Feedback der Mitglieder in der Verwaltung '
          'lesen, neue Anmeldungen mit Google direkt zuordnen und die Termine '
          'eines Stücks mit einem Tipp nur fürs Ensemble sichtbar machen.',
    ],
  ),
  ChangelogEntry(
    version: '0.7.0',
    date: '11. Oktober 2026',
    items: [
      'Aufgeräumte Navigation: Abstimmungen findest du jetzt bei '
          '„Mitteilungen“, den Terminfinder und „Abwesenheit melden“ bei '
          '„Termine“.',
      'Auf „Heute“ beantwortest du offene Termine und Abstimmungen mit einem '
          'Tipp.',
      'Bevor etwas gelöscht wird oder ungespeicherte Änderungen verloren '
          'gehen, fragt die App nach. Vieles lässt sich mit „Rückgängig“ '
          'zurücknehmen.',
      'Für die Theaterleitung: Abstimmungen per Benachrichtigung ankündigen '
          'und Terminserien „ab diesem Termin“ ändern.',
    ],
  ),
  ChangelogEntry(
    version: '0.6.0',
    date: '10. Oktober 2026',
    items: [
      'Mitteilungen haben einen eigenen Reiter. Du kannst nach ungelesenen '
          'filtern und alles auf einmal als gelesen markieren.',
      'Im Terminfinder suchst du dir ein freies Zeitfenster aus – es steht '
          'danach direkt bei deinen Terminen.',
      '„Heute“ zeigt das Wichtigste zuerst; Erledigtes klappt sich '
          'zusammen.',
      'Eine Stunde vor Beginn kannst du nicht mehr absagen. Zusagen oder '
          '„Komme später“ geht weiterhin.',
      'Auf dem iPhone zeigt dir eine Anleitung, wie du die App auf den '
          'Home-Bildschirm legst.',
      'Für die Theaterleitung: wiederkehrende Termine, „Besetzung & Team“ '
          'für jedes Stück und eine Übersicht aller Rückmeldungen mit '
          '„Offene erinnern“.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.1',
    date: '6. Oktober 2026',
    items: [
      'Der Terminplan zeigt Rückmeldungen kompakter, und alle Filter bleiben '
          'auch auf kleinen Bildschirmen sichtbar.',
      'Anmeldung und Kalender kommen besser mit großer Schrift zurecht.',
      'Hast du deine E-Mail-Adresse bestätigt, geht es beim Zurückkehren in '
          'die App direkt weiter.',
      'Viele kleine Verbesserungen im Drehbuch, in den Galerien und im '
          'Profil.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.0',
    date: '5. Oktober 2026',
    items: [
      'Das aktuelle Stück steht ganz oben und ist hervorgehoben; ältere '
          'Drehbücher findest du im Archiv.',
      'Abstimmungen können anonym oder mit Namen sein und auf Wunsch zu '
          'einem festen Zeitpunkt enden.',
      'Bei der Registrierung gibst du deinen Namen an, damit die '
          'Theaterleitung dich schnell zuordnen kann.',
      'Im Browser lässt sich die App wie eine normale App installieren.',
    ],
  ),
  ChangelogEntry(
    version: '0.4.1',
    date: '14. September 2026',
    items: [
      'Benachrichtigungen zu Terminen zeigen Datum, Uhrzeit und Ort.',
      'Unter Android antwortest du direkt in der Benachrichtigung mit '
          '„Komme“ oder „Komme nicht“.',
      'Kleine Zähler zeigen dir offene Rückmeldungen und ungelesene '
          'Mitteilungen.',
    ],
  ),
  ChangelogEntry(
    version: '0.4.0',
    date: '13. September 2026',
    items: [
      'Jeder Termin hat eine eigene Seite mit allen Details.',
      'Neu: Abstimmungen im Ensemble.',
    ],
  ),
];
