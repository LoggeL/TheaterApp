import 'package:flutter_test/flutter_test.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';
import 'package:theater_app/features/script_editor/domain/story/story_book.dart';
import 'package:theater_app/features/script_editor/domain/story/story_dossier.dart';
import 'package:theater_app/features/script_editor/domain/story/story_edits.dart';

import 'story_fixture.dart';

void main() {
  final day = DateTime(2026, 12, 3);
  final everything = DossierPart.values.toSet();
  StoryDossier dossier(
    StoryBook book, {
    Set<DossierPart> parts = DossierPart.usual,
    bool wishes = false,
    String? Function(String)? nameOf,
  }) => buildDossier(
    book,
    title: 'Der letzte Bus',
    day: day,
    parts: parts,
    wishes: wishes,
    nameOf: nameOf,
  );
  String text(
    StoryBook book, {
    Set<DossierPart> parts = DossierPart.usual,
    bool wishes = false,
    String? Function(String)? nameOf,
  }) =>
      dossierText(dossier(book, parts: parts, wishes: wishes, nameOf: nameOf));

  test('the whole story as text', () {
    expect(text(storyEditor().story, parts: everything), '''
Der letzte Bus
Stoffmappe vom 03.12.2026
Nur für Schreibende


STOFF

Ein Ausflug ins Blaue endet an einer Haltestelle, an der seit Jahren kein Bus mehr hält.

Genre: Tragikomödie
Publikum: Ab 12 Jahren
Geplante Dauer: 90 Minuten
Prämisse: Wer immer nur mitfährt, kommt nirgends an.
Thema: Mut, Heimat, verpasste Gelegenheiten

Exposé

Marta organisiert jedes Jahr die Fahrt ihres Vereins. Diesmal fährt nur noch eine Handvoll mit.

Niemand sagt, warum.


FIGUREN

PAUL
Hauptfigur

Will: Nicht beim Umzug helfen müssen.

MARTA
Hauptfigur · Mitte 50

Hält den Verein zusammen und hat selbst keinen Halt.

Will: Dass alles bleibt, wie es war.
Braucht eigentlich: Loslassen dürfen.
Fürchtet: Dass am Samstag niemand kommt.
So spricht die Figur: Kurze Sätze, beantwortet Fragen mit Aufträgen.

KIND

Geheimnis: Es ist der Busfahrer, als er klein war.

Der letzte Fahrgast
noch keine Rolle

Sitzt hinten im Bus und wird von niemandem bemerkt.

Außerdem

WIRT, BUSFAHRER, FRAU KRÖGER


BEZIEHUNGEN

MARTA und PAUL
Alte Freunde

So sieht es MARTA: Sie verlässt sich auf ihn.
So sieht es PAUL: Er weiß es und drückt sich.

KIND und BUSFAHRER
Dieselbe Person


STRÄNGE

Kommt der Bus noch?
Hauptstrang

Die Gruppe strandet und muss sich selbst helfen.

Dramatische Frage: Kommen sie vor Mitternacht heim?

– Szene 1: Der Aushang (Anfang, erzählt)
– Szene 3: Der Schlüssel ist weg (Wendepunkt)
  Der Busfahrer tut, als hätte er ihn nie gehabt.
– Ohne Szene: Der Bus fährt ohne sie (Höhepunkt)

Marta und Paul

– Szene 1: Er hält ihr den Stuhl
– Szene 3: Nur eine Bank für drei


AUFBAU UND SZENEN

Aufbruch
Szene 1 bis 2

Szene 1 – Der Aushang
Vereinsheim, Dienstagabend

MARTA hängt den Zettel auf. PAUL liest ihn und will nicht mit.

Ziel: Marta will Paul zum Mitfahren bringen.
Widerstand: Paul hat keine Lust.
Ausgang: Er fährt mit, aus den falschen Gründen.
Spannung: 2 von 5
Es sprechen: PAUL, MARTA, WIRT
Schritte: Der Aushang · Er hält ihr den Stuhl

Szene 2 – Fahrt ins Blaue
Im Bus, Samstag

Der BUSFAHRER hat sich verfahren und gibt es nicht zu.

Es sprechen: BUSFAHRER, FRAU KRÖGER, MARTA, PAUL

Stillstand
Szene 3 bis 6

Szene 3 – An der Haltestelle
Landstraße, später Abend

Alle warten. Der BUSFAHRER verschwindet mit dem Schlüssel.

Spannung: 4 von 5
Es sprechen: MARTA, FRAU KRÖGER, PAUL, KIND
Schritte: Der Schlüssel ist weg · Nur eine Bank für drei

Szene 4 – Der Schlüssel
Haltestelle, kurz vor Mitternacht

KIND und BUSFAHRER.

Es sprechen: KIND, BUSFAHRER

Szene 5 – Mitternacht

WIRT und FRAU KRÖGER warten im Vereinsheim. MARTA ruft an, aber keiner geht ans Telefon.


ZEITLEISTE

– Vor 30 Jahren: Die Buslinie wird eingestellt (BUSFAHRER)
– Samstag, 18 Uhr: Die Fahrt beginnt (Szene 2)


NOTIZBUCH

Warum merkt niemand den Fahrgast?
Offene Frage · Der letzte Fahrgast, Szene 3 – An der Haltestelle

Ideen

Titel?

Endstation
Letzte Fahrt
Der Bus um Mitternacht

Recherche

Wie eine Vereinsfahrt abläuft

Kaffee um drei, Rückfahrt spätestens um elf.
''');
  });

  test('has only the parts asked for, and no notebook by itself', () {
    final book = storyEditor().story;
    expect({for (final s in dossier(book).sections) s.part}, DossierPart.usual);
    final figures = dossier(book, parts: {DossierPart.figures});
    expect(
      [for (final s in figures.sections) s.title],
      ['Figuren', 'Beziehungen'],
    );
    expect(figures.summaryOf(DossierPart.figures), '7 Figuren, 2 Beziehungen');
    expect(figures.summaryOf(DossierPart.strands), isNull);
  });

  test('says whom the author imagines only when asked', () {
    final book = storyEditor().story;
    String? nameOf(String id) =>
        const {'7': 'Greta Vogel', '3': 'Ben Köhler'}[id];
    expect(dossier(book, nameOf: nameOf).hasWishes, isFalse);
    expect(text(book, nameOf: nameOf), isNot(contains('Greta')));
    expect(text(book), isNot(contains('Nichte von Clara')));
    final asked = text(book, wishes: true, nameOf: nameOf);
    // 12 has left; the id says nothing to anybody.
    expect(asked, contains('Wunschbesetzung: Greta Vogel\n'));
    expect(asked, contains('Wunschbesetzung: Ben Köhler\n'));
    expect(asked, contains('Wunschbesetzung: Nichte von Clara\n'));
    expect(asked, isNot(contains('12\n')));
  });

  test('of a play with nothing planned is empty', () {
    final editor = MemoryEditor(
      const ScriptSource(
        productionId: 'x',
        roles: [SourceRole(id: 'A', name: 'A')],
      ),
    );
    expect(dossier(editor.story, parts: everything).sections, isEmpty);
    // Cards of which nothing is filled in are no reason for a heading.
    editor
      ..addStrand()
      ..addPage()
      ..addEvent()
      ..addBeat()
      ..addRelation('role:A', 'role:gone')
      ..addAct(scene: 'gone');
    expect(dossier(editor.story, parts: everything).sections, isEmpty);
  });

  test('is there before the first scene', () {
    final editor = MemoryEditor(const ScriptSource(productionId: 'x'));
    editor
      ..writeConcept({'logline': 'Ein Bus fährt ab.'})
      ..addFigure('Fährmann')
      ..addBeat(
        strand: editor.addStrand(title: 'Abfahrt'),
        title: 'Stau',
      )
      ..addBeat(title: 'Ankunft')
      ..addAct(scene: 'gone', title: 'Aufbruch');
    final out = text(editor.story);
    expect(out, contains('STOFF\n\nEin Bus fährt ab.\n'));
    expect(out, contains('FIGUREN\n\nEinfälle\n\nFährmann\n'));
    // No scene at all goes without saying.
    expect(out, contains('Abfahrt\n\n– Stau\n\nOhne Strang\n\n– Ankunft'));
    expect(out, contains('Aufbruch\nNoch ohne Szene'));
  });

  test('numbers an act nobody has named', () {
    final editor = storyEditor();
    for (final act in editor.story.acts) {
      editor.deleteCard(act.id);
    }
    final scenes = editor.story.scenes;
    editor
      ..addAct(scene: scenes.first.id)
      ..addAct(scene: scenes[2].id, title: 'Die Nacht')
      ..addAct(scene: 'gone');
    final headings = [
      for (final section in dossier(editor.story).sections)
        for (final item in section.items)
          if (item case DossierHeading(level: 1, :final text)) text,
    ];
    expect(headings, containsAllInOrder(['Akt 1', 'Die Nacht']));
    expect(headings, isNot(contains('Akt 3')));
  });

  test('heads a page without a title with how it begins', () {
    final editor = MemoryEditor(const ScriptSource(productionId: 'x'))
      ..addPage(text: 'Geräusche\nWind.\nDann Stille.')
      ..addPage(text: 'Nur ein Gedanke')
      ..addPage(
        text:
            'Wer hat eigentlich zuletzt die Tür zum Bootshaus abgeschlossen, '
            'und warum fragt niemand danach?',
      );
    final notebook = text(
      editor.story,
      parts: {DossierPart.notebook},
    ).split('NOTIZBUCH\n\n').last;
    expect(notebook, contains('Geräusche\n\nWind.\nDann Stille.\n'));
    expect('Geräusche'.allMatches(notebook), hasLength(1));
    expect('Nur ein Gedanke'.allMatches(notebook), hasLength(1));
    // Too long for a heading: nothing of it is lost.
    expect(notebook, contains('Bootshaus…\n\nWer hat eigentlich'));
    expect(notebook, contains('und warum fragt niemand danach?'));
    expect(notebook, isNot(contains('Ohne Titel')));
  });

  test('keeps paragraphs, and headings on one line', () {
    final editor = MemoryEditor(
      const ScriptSource(
        productionId: 'x',
        scenes: [
          SourceScene(
            id: 's',
            number: '1',
            setting: 'Hof\nAbend',
            summary: 'Eins.  \n\n \n\nZwei.\nDrei.\n\n',
          ),
        ],
      ),
    );
    expect(
      text(editor.story),
      endsWith('SZENEN\n\nSzene 1\nHof Abend\n\nEins.\n\nZwei.\nDrei.\n'),
    );
  });
}
