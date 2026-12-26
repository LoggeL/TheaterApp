# Kostümreferenzen für die fehlenden Skinpacks

Stand: 27.10.2026. Die Bestandsaufnahme erfolgte vor der Aktivierung der neuen Figuren. Sie umfasst 149 deaktivierte Katalogeinträge: 139 menschliche Rollen, vier Unique-Figuren und sechs Platzhalter für Bühnenbilder/Hindernisse. Für keinen dieser Einträge lag zu diesem Zeitpunkt die referenzierte Bilddatei vor.

## Quellen und Zugang

Die Quelle ist das geschützte [Theater-Fotoarchiv](https://photo.rittmann.cloud), Immich 3.3.5. Ein Leseschlüssel liegt im macOS-Schlüsselbund unter dem Dienst `photo.rittmann.cloud TheaterApp API`, Konto `Theater@rittmann.cloud`. Der Schlüssel gehört weder ins Repository noch in ein Export- oder Protokolldokument.

`tool/wardrobe-photo-references.py` liest den Schlüssel ausschließlich aus dem Schlüsselbund. Das Werkzeug kann Alben auflisten, Metadaten durchsuchen und ausgewählte Vorschauen mit bereits vorhandenen Personenbeschriftungen abrufen. Es verändert keine Alben, Bilder oder Personen. Downloads und Referenzmetadaten werden unter `.secrets/wardrobe-photo-references/` abgelegt; dieses Verzeichnis ist durch `.gitignore` ausgeschlossen. Fremde Weiterleitungsziele erhalten den Schlüssel nicht.

```sh
python3 tool/wardrobe-photo-references.py albums
python3 tool/wardrobe-photo-references.py album 63188669-f972-4dff-9d30-4ab7f9a919af --year 2024
python3 tool/wardrobe-photo-references.py download 270825e8-70f0-4ec4-9982-f0226495b3ae --faces
```

Die Zuordnung nutzt vorhandene Textbeschriftungen in Immich und ausdrücklich beschriftete Szenen auf der [offiziellen Hölle-Galerie](https://kolpingtheater-ramsen.de/gallery/hell). Es wurde keine Gesichtserkennung durchgeführt. Ein Personenname in einem Gruppenfoto allein legt noch nicht fest, welche Figur im Bild gemeint ist. Vorhandene beschriftete Koordinaten helfen beim Ausschnitt; Rollen und Kostüme müssen zusätzlich zum jeweiligen Stück passen.

## Eine höllische Herausforderung

Das Album "Kreativbühne Theaterfest" enthält 16 Bühnenfotos vom 27. und 28.12.2024. Die offizielle Galerie ergänzt die Professorin und Willi. Damit gibt es Bildvorlagen für die zehn zuvor eingetragenen menschlichen Rollen, die zusätzlich belegte Asmodia und Willi. Die Szenenbeschriftungen belegen die Kostüme. Für Fernanda und Hatice gelten die am 9. November 2026 von Sebastian Sattler bestätigten Rollennamen:

- Fernanda spielt Mammonia, die Assistentin des Teufels. Das Kostüm besteht aus weißer Bluse, dunkler Weste und Hose; ein Klemmbrett ist auf dem Foto zu sehen (Szene 4).
- Hatice spielt Asmodia. Szene 7 ist ihr Kostümbeleg; die Schreibweise der Rolle in der Galerie weicht ab. Immich schreibt den vorhandenen Namen "Hatiche". Diese Figur ist von Fernandas Assistentin zu trennen.
- Vanessa ist ein Engel undercover. Schwarzes Kleid und rote Hörner sind daher das belegte Bühnenkostüm, obwohl die Rollenbezeichnung Engel lautet (Szene 6).
- Nora ist als Prof. Dr. Dr. Glutheiß beschriftet. Szene 4 zeigt einen roten Blazer über weißer Bluse, schwarze Hose, Brille und kleine rote Hörner.
- Willi ist die Handpuppe auf Szene 3, mit grünbraunem Körper, hellerem Bauch und rotem Maul.
- Der Katalogname Niko gehört zur Rolle, die in Szene 5 als Belzebub (Nikodem) bezeichnet wird. Die vorhandene Rollen-ID bleibt erhalten.

Die lokalen Dateien `hell-2024/role-references.json` und `hell-2024/*-reference.jpg` enthalten zwölf vorbereitete Zuordnungen bzw. Ausschnitte. Die JSON-Datei benennt jeweils Asset-ID, bestehende Beschriftung, Quelldatei und Ausschnitt. `website-scene-3.jpg` und `website-scene-4.jpg` bewahren die vollständigen Ergänzungsbilder. `hell-2024/contact-sheet.jpg` zeigt die 16 Archivfotos; `*-labels.jpg` zeigt vorhandene Immich-Beschriftungen an ihren gespeicherten Bildpositionen.

## Weitere Stücke

Die "Theaterfest"-Alben sind kuratierte Sammlungen alter Bühnenfotos, keine bloßen Fotos vom Theaterfest. Je zwei Bilder aus sieben historischen Alben wurden visuell geprüft. Die Anzahl schließt die jeweilige Titelfolie ein. "Namensbelege" bedeutet nur, dass der Katalogname bereits in den Personenmetadaten vorkommt; es ist keine Abnahme des Kostüms oder der Rollenzuordnung. Die drei Namensvarianten Niko/Nikodem, Carina/Caro und Tobias/Tobi sind gesonderte Kandidaten und wurden nicht automatisch als identische Personen zusammengeführt.

| Stück | Fehlende menschliche Rollen | Archivbilder in der geprüften Auswahl | Exakte Namensbelege | Weitere Namensvarianten | Offene Zuordnung in dieser Auswahl |
| --- | ---: | ---: | ---: | ---: | --- |
| Traum von Freiheit | 24 | 43 | 21 | 3 | Vollständige Kandidatenmenge, Kostüme einzeln prüfen |
| Goldfieber | 21 | 30 | 16 | 3 | Till, Maximilian |
| Malleus Maleficarum | 16 | 36 | 12 | 2 | Jonas, Maximilian |
| Der Kristall der Träume | 12 | 27 | 4 | 1 | Till, Maria, Maximilian, Nora, Sebastian, Tobias, Logge |
| Dystopia | 9 | 27 | 7 | 1 | Nora |
| Bluttribut | 9 | 25 | 5 | 1 | Julian, Nora, Logge |
| Verrat im Kloster | 8 | 16 | 3 | 1 | Till, Leon, Maximilian, Logge |
| Sagenhaft | 13 | 13 | 9 | 1 | Logge, Raphael, Tobias |
| Die Geschichte der Black Swan | 2 | 0 | 0 | 0 | Kein eigenes Album gefunden; Anton, Carina |
| Anno 1146 | 3 | 46 | 2 | 1 | Zusätzlich fehlt eine belegte Vorlage der Unique-Ritterpuppe |
| Nexus | 1 | 36 | 1 | 0 | Fynns frühere Ensemblerolle benötigt Kostümprüfung |
| Creepshow | 2 | 244 | 2 | 0 | Vorhandene Rollenfotos einzeln prüfen |
| Romeo und Julia | 12 | 0 | 0 | 0 | Stand 27.10.: Album "Winterstück-2026" leer. Seit 3.12.2026 umgesetzt, siehe [Romeo und Julia](#romeo-und-julia) |

Die zusätzlichen Unique-Figuren Kristall und Rabe haben in dieser Prüfung noch keine eindeutig bezeichneten Bildvorlagen. Fehlende Namen in der Auswahl beweisen nicht, dass kein Foto der Person existiert: Weitere Szenen können unbeschriftet sein, und größere Alben enthalten zusätzliche Bilder. Daraus darf keine unbestätigte Zuordnung abgeleitet werden.

`source-coverage.json` im privaten Referenzverzeichnis enthält pro Rollen-ID die gefundenen Asset-Kandidaten. Für Hölle ist die ergänzte Datei `hell-2024/role-references.json` maßgeblich. `historical-samples/contact-sheet.jpg` dokumentiert die Sichtprüfung der alten Bühnenfotos.

## Creepshow

Louis trägt als Graf Thaddäus in der nächtlichen Küchenszene ein weißes Nachthemd, einen dunkel gestreiften Morgenmantel und eine petrolfarbene Zipfelmütze mit weißem Bommel. Das Treppenfoto DSC02356 zeigt die weißen Socken und dunklen Pantoffeln. Auf DSC02364 steht er in diesem Kostüm bei Koch Jacques. Beide Fotos sind auf Seite 74 des Fotobuchs (Vorschau v8) zu sehen. Porträt und Posen des Schlafanzug-Skins beruhen auf der vorhandenen Creepshow-Figur von Louis. [Fotovorlagen und Bildprompts](design/louis-schlafanzug-2026-12-07.json)

## Sagenhaft

Das ergänzend bereitgestellte Google-Fotos-Album „Skins Sagenhaft Referenzmaterial“ umfasst 17 Aufnahmen vom 29.12.2023. Drei Aufnahmen sind bildgleich mit der beschrifteten Produktionsgalerie. Bei Zählung ab eins entspricht Albumfoto 2 dem Galeriebild 9 (Emma und Berthold bei der Hochzeit), Foto 7 dem Bild 1 (die jungen Schwestern) und Foto 14 dem Bild 10 (Logge als Bote). Weitere Aufnahmen zeigen unter anderem die Jagd mit dem Knappen, den Heiratsanwärter im blauen Kostüm, den Bären und den Waldgeist. Die Galeriebilder 4, 6, 7 und 15 benennen diese Rollen. [Produktionsgalerie Sagenhaft](https://kolpingtheater-ramsen.de/gallery/sagenhaft)

Die vorhandenen Archivbeschriftungen lösen die Zuordnung der Schwesterkostüme auf. In `DSC00050.jpg` ist Nela (junge Marie) links im dunklen Kleid über weißer Bluse markiert, Lina R. (junge Johanna) rechts in heller Bluse und beigem Rock. In `DSC00154.jpg` und `DSC00291.jpg` trägt Elena (Johanna) das rot-dunkle Kleid und Nele (Marie) das blaue Kleid mit hellem Mittelteil. Die 13 Figuren des Rollenpakets sind nach diesen Vorlagen gezeichnet. Bei Doppelrollen zeigt der Skin das im Album belegte Kostüm.

| Figur im Spiel | Albumfoto | Kostüm der Produktion |
| --- | --- | --- |
| Theresa als Emma | 2, 4, 8 | Helles, ärmelloses Schnürkleid |
| Jonas als Berthold | 2, 4, 9 | Zweifarbiger Waffenrock, silberne Hals- und Schulterpanzerung |
| Elena als Johanna | 8, 11, 14 | Rot-schwarzes Kleid mit schmaler heller Borte |
| Nele als Marie | 3, 8 | Blaues Kleid mit hellem Mittelteil und weiten Ärmeln |
| Nora als Chronistin | 7, 10 | Langer roter Mantel mit kurzem Schultercape, weiße Ärmel, dunkle Kappe |
| Vanessa als Waldgeist | 15, 16 | Dunkles Kleid mit grünen Blattranken |
| Fernanda als Magd | 3, 13 | Langärmeliges dunkelrotes Kleid, Brille und Dutt |
| Logge als Bote | 4, 14 | Dunkles Wams, blaue Ärmel, weiche braune Mütze und hohe Stiefel |
| Raphael als Heiratsanwärter | 11, 12 | Blaue Tunika und Kopfbedeckung mit herabhängender Stoffbahn |
| Tobias als Bär | 1, 17 | Heller Plüschanzug mit runden Ohren, sichtbarem Gesicht und schwarzer Nase |
| Niko als Knappe | 4, 9 | Braun gesteppte Weste über hellem Hemd |
| Lina R. als junge Johanna | 7 | Helle Bluse und langer beiger Rock |
| Nela als junge Marie | 7 | Dunkles Trägerkleid über weißer Bluse und dunkler Strumpfhose |

## Romeo und Julia

Sebastian Sattler hat am 2.12.2026 das Album „Bühnenlauf Skins Romeo und Julia“ (12 Aufnahmen vom 25.11. und 2.12.2026) als Vorlage geschickt. Neun Aufnahmen tragen vorhandene Namensbeschriftungen. Die drei unbeschrifteten (DSC06391, DSC06452, DSC06503) hat der Nutzer am 3.12.2026 Emilia, Elea und Lucia zugeordnet; im Album sind sie weiterhin unbeschriftet. Bei den ersten neun stammen Gesicht, Statur, Malweise und Posen auf Vorgabe aus der Creepshow-Figur derselben Person, Kleidung und Frisur aus dem Foto. Emilia, Elea und Lucia haben noch keine Figur: Gesicht, Statur und Kostüm kommen aus dem eigenen Foto (nach Angabe des Nutzers liegt ihr Einverständnis vor), Malweise und Posen aus einer fertigen Romeo-und-Julia-Figur. Lina K. behält die runde Brille ihrer vorhandenen Figuren, obwohl sie auf dem Kostümfoto keine trägt.

| Figur im Spiel | Aufnahme | Kostüm der Produktion |
| --- | --- | --- |
| Jule als Julia Capulet | DSC06764 | Puderbeiges Kleid mit spitz zulaufendem Mieder, durchsichtige Puffärmel, Ballerinas |
| Niko als Romeo Montague | DSC06083 | Dunkelgraues besticktes Wams mit Schulterflügeln, Schnürhemd, graue Hose |
| Nela als Prinzessin Escalus | DSC06547 | Weißes Kleid, durchsichtige weite Ärmel mit Manschetten, goldene Kette |
| Vanessa als Lady Capulet | DSC06770 | Bodenlanges cremefarbenes Kleid mit Schulterflügeln und Bindegürtel |
| Jakob als Tybalt | DSC06626 | Cremefarbene Steppweste mit spitzen Schulterflügeln, Schnürhemd, weite Hose |
| Hendrik als Mercutio | DSC06267 | Dunkelgraues Wams mit Stehkragen und Schulterflügeln, graue Hose |
| Lina K. als Amme | DSC06772 | Helles greiges Kleid mit Ballonärmeln und Kordeltaille, Haar zurückgebunden |
| Marcella als Benvolia | DSC06101 | Dunkelgraue Tunika mit gerafften Ärmeln, weite graue Hose |
| Sophie als Paris | DSC06768 | Weißes Hemd, kurze Steppweste, weite weiße Hose, Haar zurückgebunden |
| Emilia als Schwester Laurentia | DSC06391 | Weißes langes Gewand mit weiten Ärmeln, weißer Schulterkragen, graues Skapulier, Haar zurückgebunden |
| Elea als Gloria | DSC06452 | Weißes Leinenkleid mit kurzen Flügelärmeln, Ballerinas |
| Lucia als Francesca | DSC06503 | Weißes Leinenkleid mit weiten Trompetenärmeln und Kordelgürtel, Ballerinas |
| Maren als Lady Montague | Separat bereitgestelltes Bühnenfoto | Dunkelgraues Kleid in Romeos Kostümfarbe mit weiten Ärmeln, breiter gewickelter Stoffgürtel, tiefer Dutt und helle Ballerinas mit Riemchen |

Auf dem zusätzlichen Foto steht Maren links der Bildmitte. Die Besetzung im Drehbuch bestätigt ihre Rolle als Lady Montague. Gesicht und Statur orientieren sich an ihrer Creepshow-Figur. Wie auf dem Foto trägt sie das Haar hochgesteckt und tritt ohne Brille auf. Für die Malweise und die Schuhe dienten die anderen Figuren aus Romeo und Julia als Vorlage. Im Bühnenlicht wirkt das Kleid braun. Für die Stofffarbe von Kleid und Wickelgürtel ist nach Rückmeldung vom 27.12.2026 Nikos Kostüm als Romeo Montague maßgeblich.

Prompts, Bildwerkzeug und Seilpunkte stehen in [der Begleitdatei](design/romeo-julia-skins-2026-12-03.json).

## Freigabe der Bilder

Ein Skin wird erst aktiviert, wenn seine Rolle durch eine Textquelle zugeordnet, sein Kostüm anhand eines passenden Fotos umgesetzt und Atlas, Porträt sowie Seilpunkte im Spiel geprüft sind. Ein Referenztreffer allein ist noch kein fertiger Skin.

Geprüft wurden die Hilfe des Werkzeugs und ein echter Metadatenabruf für die 16 Hölle-Fotos. Der API-Schlüssel wurde nicht ausgegeben. Die privaten Referenzdateien wurden nicht in den Katalog übernommen oder als Spielgrafiken aktiviert.

## Fertiggestellte Spielgrafiken

Die elf Höllen-Rollen und Willi wurden anschließend mit dem eingebauten Imagegen anhand dieser Referenzen erstellt. Je Figur liegen ein Atlas mit acht Posen, ein Porträt und geprüfte Seilpunkte vor. Maße, Transparenz und Bildbudgets wurden geprüft; die Optimierung reduzierte die neuen Spielbilder ohne Änderung ihrer Atlasfelder. Die Figuren sind für die Freischaltung am 08.11.2026 vorbereitet. Der Vergleich für Sagenhaft steht oben im Abschnitt zum Stück. Prompts und Integrationsdaten liegen lokal in `artifacts/hell-art-a` bis `artifacts/hell-art-d`; private Fotoquellen bleiben in `.secrets/`.
