import 'story_card.dart';

/// What a field is called on the page. The same words everywhere: on the
/// sheets, in print and where two versions of a text are to choose from.
String cardFieldLabel(String field, [CardKind? kind]) => switch ((
  field,
  kind,
)) {
  ('title', CardKind.figure) => 'Name',
  ('title', CardKind.relation) => 'Verhältnis',
  ('title', _) => 'Titel',
  ('text', CardKind.concept) => 'Exposé',
  ('text', CardKind.figure) => 'Kurz gesagt',
  ('text', CardKind.scene) => 'Gedanken zur Szene',
  ('text', CardKind.relation) => 'So sieht es die eine Seite',
  ('text', CardKind.strand) => 'Worum es geht',
  ('text', CardKind.beat || CardKind.act || CardKind.event) => 'Was passiert',
  ('text', _) => 'Text',
  ('logline', _) => 'In einem Satz',
  ('premise', _) => 'Prämisse',
  ('theme', _) => 'Thema',
  ('tone', _) => 'Ton und Stil',
  ('world', _) => 'Ort, Zeit, Welt',
  ('genre', _) => 'Genre',
  ('audience', _) => 'Publikum',
  ('minutes', _) => 'Geplante Dauer in Minuten',
  ('folder', _) => 'Mappe',
  ('guest', _) => 'Jemand außerhalb der App',
  ('age', _) => 'Alter',
  ('job', _) => 'Beruf oder Stand',
  ('look', _) => 'Aussehen und Kostüm',
  ('traits', _) => 'Eigenschaften',
  ('want', _) => 'Will',
  ('need', _) => 'Braucht eigentlich',
  ('fear', _) => 'Fürchtet',
  ('secret', _) => 'Geheimnis',
  ('past', _) => 'Vorgeschichte',
  ('voice', _) => 'So spricht die Figur',
  ('arc', _) => 'Entwicklung',
  ('goal', _) => 'Ziel',
  ('conflict', CardKind.strand) => 'Was im Weg steht',
  ('conflict', _) => 'Widerstand',
  ('turn', _) => 'Wendung',
  ('outcome', _) => 'Ausgang',
  ('question', _) => 'Dramatische Frage',
  ('stakes', _) => 'Was auf dem Spiel steht',
  ('back', _) => 'So sieht es die andere Seite',
  ('when', _) => 'Wann',
  _ => field,
};

/// How much a character or strand weighs in the play; '' is not said.
const weights = {'main': 'Haupt', 'side': 'Neben', 'small': 'Klein'};

/// What a page of the notebook is; '' is a plain note.
const pageStates = {'question': 'Offene Frage', 'task': 'Aufgabe'};

/// What a beat does for its strand; '' is a step like any other.
const beatSteps = {
  'setup': 'Anfang',
  'turn': 'Wendepunkt',
  'climax': 'Höhepunkt',
  'end': 'Auflösung',
};

/// The colours of strands, pages, relations and acts, in the order they are
/// given out. `StoryColor` of the kit knows how they look.
const storyColors = [
  'red',
  'amber',
  'green',
  'teal',
  'blue',
  'violet',
  'pink',
  'grey',
];

/// The folders a new notebook offers.
const pageFolders = ['Ideen', 'Recherche', 'Dialogschnipsel', 'Verworfen'];
