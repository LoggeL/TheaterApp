import '../script_editor.dart';
import '../script_source.dart';
import 'story_book.dart';
import 'story_edits.dart';
import 'story_rank.dart';

/// A part of a [StoryStructure].
class StructureAct {
  const StructureAct(this.title, this.hint, {required this.at});
  final String title, hint;

  /// Where it begins in the play, 0 to 1.
  final double at;
}

/// A step the strand of the plot takes in a [StoryStructure].
class StructureStep {
  const StructureStep(
    this.title,
    this.hint, {
    this.step = '',
    required this.at,
    required this.tension,
  });
  final String title, hint;

  /// As the field `step` of a beat: `setup`, `turn`, `climax`, `end` or ''.
  final String step;

  /// Roughly where in the play, 0 to 1.
  final double at;

  /// How tense it is there, 1 to 5 like the `level` of a scene.
  final double tension;
}

/// A well-known way to build a play: something to start from, no rule.
class StoryStructure {
  const StoryStructure({
    required this.id,
    required this.name,
    required this.about,
    required this.acts,
    required this.steps,
  });

  /// The field `structure` of the concept.
  final String id;
  final String name;

  /// What it is good for, in two sentences.
  final String about;
  final List<StructureAct> acts;

  /// From the first to the last.
  final List<StructureStep> steps;

  /// Where the climax belongs.
  double get climaxAt => steps.firstWhere((s) => s.step == 'climax').at;

  /// How tense it is [at] a place of the play, even between two steps.
  double tensionAt(double at) {
    for (var i = 1; i < steps.length; i++) {
      final before = steps[i - 1], next = steps[i];
      if (at > next.at) continue;
      final part = ((at - before.at) / (next.at - before.at)).clamp(0, 1);
      return before.tension + (next.tension - before.tension) * part;
    }
    return steps.last.tension;
  }

  /// The most it gets between two places.
  double _peak(double from, double to) {
    var most = tensionAt(from);
    for (final step in steps) {
      if (step.at > from && step.at < to && step.tension > most) {
        most = step.tension;
      }
    }
    final last = tensionAt(to);
    return last > most ? last : most;
  }
}

/// All of them, the most common first.
const storyStructures = [
  StoryStructure(
    id: 'three',
    name: 'Dreiakter',
    about:
        'Der vertraute Bau für fast jeden Abend: erst die Welt, dann der '
        'Ärger, dann die Entscheidung. Er hilft, wenn eine Figur etwas '
        'unbedingt will und du herausfinden möchtest, wie weit sie geht.',
    acts: [
      StructureAct(
        'Anfang',
        'Wir lernen die Menschen kennen, und etwas bringt sie in Bewegung.',
        at: 0,
      ),
      StructureAct(
        'Zuspitzung',
        'Jeder Versuch macht die Sache größer und den Ausweg kleiner.',
        at: .25,
      ),
      StructureAct(
        'Entscheidung',
        'Was aufgeschoben wurde, muss jetzt ausgetragen werden.',
        at: .75,
      ),
    ],
    steps: [
      StructureStep(
        'So war es immer',
        'Ein gewöhnlicher Tag zeigt, was allen selbstverständlich ist.',
        step: 'setup',
        at: 0,
        tension: 1,
      ),
      StructureStep(
        'Etwas kommt dazwischen',
        'Ein Ereignis, nach dem es nicht einfach weitergehen kann.',
        step: 'turn',
        at: .1,
        tension: 2.5,
      ),
      StructureStep(
        'Kein Zurück',
        'Die Hauptfigur lässt sich darauf ein, und die Tür hinter ihr fällt '
            'zu.',
        step: 'turn',
        at: .25,
        tension: 3,
      ),
      StructureStep(
        'Es scheint zu gelingen',
        'Erste Erfolge machen Mut und wecken die Gegenseite auf.',
        at: .37,
        tension: 2.5,
      ),
      StructureStep(
        'Die Mitte kippt',
        'Eine Nachricht oder eine Tat verändert, worum es eigentlich geht.',
        step: 'turn',
        at: .5,
        tension: 3.5,
      ),
      StructureStep(
        'Es wird eng',
        'Die alten Lösungen helfen nicht mehr, und die Zeit läuft davon.',
        at: .63,
        tension: 4,
      ),
      StructureStep(
        'Alles scheint verloren',
        'Die Hoffnung zerbricht, und die Hauptfigur steht allein da.',
        step: 'turn',
        at: .75,
        tension: 4,
      ),
      StructureStep(
        'Die Entscheidung',
        'Sie muss wählen, und an der Wahl sieht man, wer sie geworden ist.',
        step: 'climax',
        at: .9,
        tension: 5,
      ),
      StructureStep(
        'Danach',
        'Ein letzter Blick auf das, was geblieben ist, und auf das, was fehlt.',
        step: 'end',
        at: 1,
        tension: 2,
      ),
    ],
  ),
  StoryStructure(
    id: 'five',
    name: 'Fünfakter',
    about:
        'Der klassische Bau nach Gustav Freytag, mit dem Höhepunkt in der '
        'Mitte und einem langen Weg zum Ausgang. Er passt, wenn dich die '
        'Folgen einer Tat mehr beschäftigen als die Tat selbst.',
    acts: [
      StructureAct(
        'Ausgangslage',
        'Wer hier lebt, was gilt und was längst nicht mehr stimmt.',
        at: 0,
      ),
      StructureAct(
        'Verwicklung',
        'Absichten kreuzen sich, und jemand geht einen Schritt zu weit.',
        at: .2,
      ),
      StructureAct(
        'Höhepunkt',
        'Der Konflikt bricht offen aus, und das Blatt wendet sich.',
        at: .4,
      ),
      StructureAct(
        'Folgen',
        'Was geschehen ist, holt einen nach dem anderen ein.',
        at: .6,
      ),
      StructureAct(
        'Ausgang',
        'Untergang oder Versöhnung: Der Konflikt findet seinen Schluss.',
        at: .8,
      ),
    ],
    steps: [
      StructureStep(
        'Die Verhältnisse',
        'Wir sehen, wie alle miteinander auskommen und wen das etwas kostet.',
        step: 'setup',
        at: 0,
        tension: 1,
      ),
      StructureStep(
        'Der Funke',
        'Ein erstes Ereignis bringt Unruhe in die festen Verhältnisse.',
        step: 'turn',
        at: .13,
        tension: 2.5,
      ),
      StructureStep(
        'Die Fäden ziehen sich zu',
        'Pläne geraten aneinander, und aus Unbehagen wird offener Streit.',
        at: .3,
        tension: 3.5,
      ),
      StructureStep(
        'Der Umschlag',
        'Etwas geschieht, das sich nicht mehr zurücknehmen lässt.',
        step: 'climax',
        at: .5,
        tension: 5,
      ),
      StructureStep(
        'Die Rechnung',
        'Bündnisse zerfallen, und alle bekommen zu spüren, was sie getan haben.',
        at: .65,
        tension: 3.5,
      ),
      StructureStep(
        'Eine letzte Hoffnung',
        'Für einen Moment sieht es aus, als ließe sich das Ende aufhalten.',
        step: 'turn',
        at: .8,
        tension: 3,
      ),
      StructureStep(
        'Der letzte Vorhang',
        'Es kommt, wie es kommen musste, und doch anders als gedacht.',
        step: 'end',
        at: 1,
        tension: 4,
      ),
    ],
  ),
  StoryStructure(
    id: 'hero',
    name: 'Heldenreise',
    about:
        'Jemand bricht aus dem Vertrauten auf, besteht Prüfungen und kommt '
        'verändert zurück. Sie trägt Märchen, Abenteuer und Stücke, in denen '
        'ein Mensch über sich hinauswächst.',
    acts: [
      StructureAct(
        'Aufbruch',
        'Das Vertraute wird zu eng, und etwas lockt oder zwingt hinaus.',
        at: 0,
      ),
      StructureAct(
        'In der Fremde',
        'Neue Regeln, neue Freunde und Gegner, und am Ende die Gefahr selbst.',
        at: .25,
      ),
      StructureAct(
        'Rückkehr',
        'Der Heimweg zeigt, ob die Veränderung hält.',
        at: .75,
      ),
    ],
    steps: [
      StructureStep(
        'Zu Hause',
        'Der Alltag der Hauptfigur, und was ihr darin fehlt.',
        step: 'setup',
        at: 0,
        tension: 1,
      ),
      StructureStep(
        'Der Ruf',
        'Eine Aufgabe, eine Einladung oder ein Unglück verlangt eine Antwort.',
        step: 'turn',
        at: .08,
        tension: 2,
      ),
      StructureStep(
        'Das Zögern',
        'Sie hat gute Gründe zu bleiben, und einer davon ist Angst.',
        at: .14,
        tension: 2,
      ),
      StructureStep(
        'Jemand gibt etwas mit',
        'Ein Rat, ein Gegenstand oder ein Tritt in die richtige Richtung.',
        at: .2,
        tension: 2,
      ),
      StructureStep(
        'Über die Schwelle',
        'Sie geht los, und die neue Welt hält sich nicht an die alten Regeln.',
        step: 'turn',
        at: .27,
        tension: 3,
      ),
      StructureStep(
        'Freunde, Gegner, Proben',
        'An kleinen Aufgaben zeigt sich, wem sie trauen kann.',
        at: .38,
        tension: 3,
      ),
      StructureStep(
        'Vor dem Tor',
        'Das Ziel ist nah, und alle sammeln noch einmal Mut.',
        at: .47,
        tension: 3,
      ),
      StructureStep(
        'Die schwerste Prüfung',
        'Sie begegnet dem, wovor sie sich am meisten fürchtet.',
        step: 'turn',
        at: .56,
        tension: 4.5,
      ),
      StructureStep(
        'Der Lohn',
        'Sie hat gewonnen, was sie wollte, und ahnt schon den Preis.',
        at: .65,
        tension: 3,
      ),
      StructureStep(
        'Der Rückweg',
        'Die Gegenseite gibt nicht auf, und zu Hause wartet niemand still.',
        step: 'turn',
        at: .76,
        tension: 4,
      ),
      StructureStep(
        'Die letzte Probe',
        'Noch einmal geht es um alles, und nur das Gelernte hilft.',
        step: 'climax',
        at: .89,
        tension: 5,
      ),
      StructureStep(
        'Wieder da',
        'Sie bringt etwas mit, das auch den anderen nützt.',
        step: 'end',
        at: 1,
        tension: 2,
      ),
    ],
  ),
  StoryStructure(
    id: 'four',
    name: 'Vier Teile',
    about:
        'Aufgebaut wie das japanische Kishōtenketsu: Die Spannung entsteht '
        'nicht aus einem Gegner, sondern aus einer überraschenden Wendung. '
        'Das passt zu leisen Stücken, zu Erinnerungen und zu Komik aus dem '
        'Alltag.',
    acts: [
      StructureAct(
        'Kennenlernen',
        'Menschen, ein Ort, eine Stimmung, noch ohne Streit.',
        at: 0,
      ),
      StructureAct(
        'Vertiefen',
        'Wir sehen genauer hin und gewinnen jemanden lieb.',
        at: .25,
      ),
      StructureAct(
        'Wendung',
        'Etwas ganz anderes tritt auf, scheinbar ohne Zusammenhang.',
        at: .5,
      ),
      StructureAct(
        'Zusammenführen',
        'Beides gehört zusammen, und das Bild wird vollständig.',
        at: .75,
      ),
    ],
    steps: [
      StructureStep(
        'Ein Tag wie jeder andere',
        'Wer ist da, und was tun sie, wenn niemand etwas von ihnen will?',
        step: 'setup',
        at: 0,
        tension: 1,
      ),
      StructureStep(
        'Eine kleine Gewohnheit',
        'Etwas Nebensächliches, das später Gewicht bekommt.',
        at: .15,
        tension: 1.5,
      ),
      StructureStep(
        'Näher heran',
        'Dieselben Menschen, aber jetzt wissen wir, was sie beschäftigt.',
        at: .3,
        tension: 2,
      ),
      StructureStep(
        'Es passt nicht ganz',
        'Eine Kleinigkeit stört das Bild, und niemand spricht darüber.',
        at: .43,
        tension: 2.5,
      ),
      StructureStep(
        'Und plötzlich etwas anderes',
        'Ein neuer Ort, eine fremde Person oder ein Blick aus anderer Zeit.',
        step: 'turn',
        at: .55,
        tension: 4,
      ),
      StructureStep(
        'Beides berührt sich',
        'Das Fremde und das Vertraute treffen sich und erklären einander.',
        step: 'climax',
        at: .8,
        tension: 4.5,
      ),
      StructureStep(
        'Das ganze Bild',
        'Der Anfang noch einmal, und jetzt verstehen wir ihn anders.',
        step: 'end',
        at: 1,
        tension: 2,
      ),
    ],
  ),
];

/// The one called [id]; null for '' and for one of a newer app.
StoryStructure? structureNamed(String id) =>
    storyStructures.where((s) => s.id == id).firstOrNull;

/// The one the play was begun with.
StoryStructure? structureOf(StoryBook book) =>
    structureNamed(book.concept?['structure'] ?? '');

/// The id of a step that was added by a structure. It says where the step
/// comes from, so that the same one is not added twice, whatever it is called
/// by then and whichever strand it is in.
String structureBeatId(String strandId, StoryStructure structure, int step) =>
    '$strandId:${structure.id}:${step + 1}';

/// Whether the play has scenes enough to say roughly where the acts begin.
bool _spreads(StoryStructure structure, int scenes) =>
    scenes >= structure.acts.length * 2;

/// Adds the steps of [structure] to [strand], and the acts where there are
/// scenes enough and no acts yet; all of it is one step of undo. What is
/// there stays as it is, and what is missing is added, so it can be done
/// again when the play has grown. Without a [strand] they go to the main one,
/// begun when there is none. Returns the strand.
String applyStructure(
  ScriptEditor editor,
  StoryStructure structure, {
  String? strand,
}) => editor.together(() {
  final book = editor.story, scenes = book.scenes;
  if (book.concept?['structure'] != structure.id) {
    editor.writeConcept({'structure': structure.id});
  }

  final chosen = book.strands.any((s) => s.id == strand) ? strand : null;
  final id =
      chosen ??
      _mainStrand(book, structure) ??
      editor.addCard(
        CardKind.strand,
        fields: {
          'title': 'Haupthandlung',
          'weight': 'main',
          'color': nextColor([for (final s in book.strands) s.color]),
          'order': rankAfter(book.strands, null),
        },
      );

  final spreads = _spreads(structure, scenes.length);
  _addSteps(
    editor,
    book,
    structure,
    id,
    // Only the two ends are certain; where the others belong the author
    // knows best.
    sceneOf: (step) => switch (step) {
      _ when scenes.isEmpty => '',
      0 => scenes.first.id,
      _ when spreads && step == structure.steps.length - 1 => scenes.last.id,
      _ => '',
    },
  );

  addActs(editor, structure);
  return id;
});

/// Adds the acts of [structure] where there are scenes enough and no acts
/// yet, and leaves the steps alone.
void addActs(ScriptEditor editor, StoryStructure structure) =>
    editor.together(() {
      final book = editor.story, scenes = book.scenes;
      if (book.acts.isNotEmpty || !_spreads(structure, scenes.length)) return;
      for (final act in structure.acts) {
        editor.addCard(
          CardKind.act,
          fields: {
            'title': act.title,
            'text': act.hint,
            'scene': scenes[(act.at * scenes.length).round()].id,
          },
        );
      }
    });

/// Where the steps of [structure] are already, else the main strand.
String? _mainStrand(StoryBook book, StoryStructure structure) {
  for (final strand in book.strands) {
    for (var i = 0; i < structure.steps.length; i++) {
      if (book.card(structureBeatId(strand.id, structure, i)) != null) {
        return strand.id;
      }
    }
  }
  return book.strands.where((s) => s['weight'] == 'main').firstOrNull?.id;
}

void _addSteps(
  ScriptEditor editor,
  StoryBook book,
  StoryStructure structure,
  String strand, {
  required String Function(int step) sceneOf,
}) {
  // All beats share one order; the new ones are put in here as well.
  final beats = [...book.beats];
  final byTitle = <String, StoryCard>{}, own = <String>{};
  for (final beat in beats) {
    if (beat.strand != strand) continue;
    own.add(beat.id);
    byTitle.putIfAbsent(beat.title.trim().toLowerCase(), () => beat);
  }
  final there = [
    for (final (i, step) in structure.steps.indexed)
      book.card(structureBeatId(strand, structure, i)) ??
          byTitle[step.title.toLowerCase()],
  ];
  int placeOf(StoryCard? beat) => beat == null || !own.contains(beat.id)
      ? -1
      : beats.indexWhere((b) => b.id == beat.id);

  int? last;
  for (final (i, step) in structure.steps.indexed) {
    if (there[i] case final beat?) {
      final place = placeOf(beat);
      if (place >= 0) last = place;
      continue;
    }
    var at = last == null ? -1 : last + 1;
    if (at < 0) {
      // Before the first one that is there, else behind the whole strand.
      at = placeOf(
        there.skip(i).where((b) => b != null && own.contains(b.id)).firstOrNull,
      );
      if (at < 0) at = beats.lastIndexWhere((b) => b.strand == strand) + 1;
      if (at == 0 && own.isEmpty) at = beats.length;
    }
    final fields = {
      'strand': strand,
      'scene': sceneOf(i),
      'title': step.title,
      'text': step.hint,
      'step': step.step,
      'order': rankBetween(
        at == 0 ? '' : beats[at - 1].order,
        at < beats.length ? beats[at].order : '',
      ),
    };
    final id = structureBeatId(strand, structure, i);
    editor.addCard(CardKind.beat, id: id, fields: fields);
    beats.insert(at, StoryCard.of(CardKind.beat, id: id, fields: fields));
    last = at;
  }
}

/// How tense every played scene would be by [structure], or by the one the
/// play was begun with: 1 to 5 by scene id, in playing order. A scene counts
/// for the most tense moment in its part of the play. Empty without a
/// structure.
///
/// When the play has as many acts as the structure, each is laid over its
/// own, so that the curve follows the acts as the author has set them.
Map<String, double> expectedTension(
  StoryBook book, [
  StoryStructure? structure,
]) {
  final plan = structure ?? structureOf(book), scenes = book.scenes;
  if (plan == null || scenes.isEmpty) return const {};
  final begins = {
    for (final act in book.acts)
      if (book.sceneIndex(act.scene) case final i when i < scenes.length) i,
  }.toList();
  final marks = <({int scene, double at})>[
    if (begins.length == plan.acts.length)
      for (final (i, scene) in begins.indexed)
        (scene: scene, at: plan.acts[i].at)
    else
      (scene: 0, at: 0),
    (scene: scenes.length, at: 1),
  ];
  // The scenes before the first act are its beginning.
  double place(int scene, int act) {
    final from = marks[act], to = marks[act + 1];
    if (scene <= from.scene) return from.at;
    return from.at +
        (to.at - from.at) * (scene - from.scene) / (to.scene - from.scene);
  }

  final tension = <String, double>{};
  var act = 0;
  for (final (i, SourceScene(:id)) in scenes.indexed) {
    while (act + 2 < marks.length && marks[act + 1].scene <= i) {
      act++;
    }
    tension[id] = plan._peak(place(i, act), place(i + 1, act));
  }
  return tension;
}
