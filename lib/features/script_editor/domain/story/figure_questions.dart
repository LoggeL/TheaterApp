import 'story_book.dart';

/// A question to a character that gets the writing going again; the answer
/// belongs into [field] of its sheet.
class FigureQuestion {
  const FigureQuestion(this.id, this.field, this.text);

  /// Stays the same when the wording changes.
  final String id;
  final String field, text;
}

const figureQuestions = [
  FigureQuestion(
    'want-entrance',
    'want',
    'Was will die Figur in dem Moment, in dem sie zum ersten Mal auftritt?',
  ),
  FigureQuestion(
    'want-whom',
    'want',
    'Von wem auf der Bühne braucht die Figur etwas, und weiß dieser Mensch '
        'davon?',
  ),
  FigureQuestion(
    'want-price',
    'want',
    'Worauf würde die Figur für ihr Ziel verzichten, und worauf auf keinen '
        'Fall?',
  ),
  FigureQuestion(
    'want-seen',
    'want',
    'Woran sähe das Publikum ohne ein Wort, dass die Figur am Ziel ist?',
  ),
  FigureQuestion(
    'need-blind',
    'need',
    'Was fehlt der Figur, ohne dass sie es selbst merkt?',
  ),
  FigureQuestion(
    'need-advice',
    'need',
    'Welchen guten Rat hört die Figur immer wieder und befolgt ihn nie?',
  ),
  FigureQuestion(
    'need-drop',
    'need',
    'Was müsste die Figur loslassen, damit es ihr besser geht?',
  ),
  FigureQuestion(
    'fear-tonight',
    'fear',
    'Was darf an diesem Abend auf keinen Fall passieren, wenn es nach der '
        'Figur geht?',
  ),
  FigureQuestion(
    'fear-sentence',
    'fear',
    'Welcher Satz würde die Figur aus der Fassung bringen, und von wem?',
  ),
  FigureQuestion(
    'fear-name',
    'fear',
    'Wovor läuft die Figur davon, und wie nennt sie es stattdessen?',
  ),
  FigureQuestion(
    'secret-audience',
    'secret',
    'Was erfährt das Publikum über die Figur früher als alle anderen auf der '
        'Bühne?',
  ),
  FigureQuestion(
    'secret-lie',
    'secret',
    'Welche Lüge erzählt die Figur so oft, dass sie sie beinahe selbst '
        'glaubt?',
  ),
  FigureQuestion(
    'secret-who',
    'secret',
    'Wer darf nie erfahren, was die Figur getan hat, und wer ahnt es längst?',
  ),
  FigureQuestion(
    'secret-thing',
    'secret',
    'Welchen Gegenstand trägt die Figur bei sich, ohne ihn je zu erklären?',
  ),
  FigureQuestion(
    'past-hour',
    'past',
    'Was hat die Figur in der Stunde vor ihrem ersten Auftritt erlebt?',
  ),
  FigureQuestion(
    'past-day',
    'past',
    'Welchen Tag würde die Figur gern noch einmal anders leben?',
  ),
  FigureQuestion(
    'past-debt',
    'past',
    'Mit wem hat die Figur noch eine Rechnung offen, und seit wann?',
  ),
  FigureQuestion(
    'voice-no',
    'voice',
    'Wie sagt die Figur Nein, ohne das Wort zu benutzen?',
  ),
  FigureQuestion(
    'voice-word',
    'voice',
    'Welches Wort oder welche Wendung hört man nur von dieser Figur?',
  ),
  FigureQuestion(
    'voice-silence',
    'voice',
    'Was tut die Figur, wenn es still wird: reden, scherzen oder warten?',
  ),
  FigureQuestion(
    'voice-lie',
    'voice',
    'Wie verändern sich die Sätze der Figur, wenn sie lügt?',
  ),
  FigureQuestion(
    'voice-other',
    'voice',
    'Mit wem spricht die Figur ganz anders als mit allen übrigen?',
  ),
  FigureQuestion(
    'look-dark',
    'look',
    'Woran erkennt man die Figur, wenn sie im Dunkeln über die Bühne geht?',
  ),
  FigureQuestion(
    'look-hands',
    'look',
    'Was machen die Hände der Figur, während andere reden?',
  ),
  FigureQuestion(
    'look-clothes',
    'look',
    'Welches Kleidungsstück würde die Figur niemals ablegen?',
  ),
  FigureQuestion(
    'traits-laugh',
    'traits',
    'Worüber lacht die Figur, obwohl es sich nicht gehört?',
  ),
  FigureQuestion(
    'traits-virtue',
    'traits',
    'Welche gute Eigenschaft bringt die Figur am häufigsten in '
        'Schwierigkeiten?',
  ),
  FigureQuestion(
    'traits-best',
    'traits',
    'Was kann die Figur besser als alle anderen im Stück?',
  ),
  FigureQuestion(
    'traits-lose',
    'traits',
    'Wie benimmt sich die Figur, wenn sie verliert?',
  ),
  FigureQuestion(
    'arc-end',
    'arc',
    'Was tut die Figur am Ende, wozu sie am Anfang nicht imstande wäre?',
  ),
  FigureQuestion(
    'arc-exit',
    'arc',
    'Mit welchem Satz geht die Figur zum letzten Mal ab?',
  ),
  FigureQuestion(
    'arc-back',
    'arc',
    'Wann könnte die Figur noch umkehren und tut es nicht?',
  ),
  FigureQuestion(
    'arc-picture',
    'arc',
    'Was ist im letzten Bild anders an der Figur als im ersten?',
  ),
];

/// What to ask about first: what drives somebody, then how they are.
const _order = [
  'want',
  'fear',
  'need',
  'voice',
  'secret',
  'past',
  'traits',
  'arc',
  'look',
];

/// With a few lines, how somebody speaks and moves is what counts.
const _smallOrder = [
  'voice',
  'look',
  'want',
  'traits',
  'secret',
  'past',
  'fear',
  'need',
  'arc',
];

final _byField = <String, List<FigureQuestion>>{
  for (final field in _order)
    field: [
      for (final question in figureQuestions)
        if (question.field == field) question,
    ],
};

/// The question to put to [figure] next, leaving out the ids in [skip]; null
/// when there is none left.
///
/// Fields without an answer come first, each with one question before any gets
/// its second. The order is the figure's own and stays the same, so nothing
/// jumps. An answer moves on to the next field, though: a page that shows the
/// question while it is being answered has to hold on to it.
FigureQuestion? questionFor(Figure figure, {Set<String> skip = const {}}) {
  final order = figure.weight == 'small' ? _smallOrder : _order;
  final open = [
    for (final field in order)
      if (figure[field].trim().isEmpty) field,
  ];
  final answered = [
    for (final field in order)
      if (figure[field].trim().isNotEmpty) field,
  ];
  final start = _numberOf(figure.ref);
  for (final fields in [open, answered]) {
    for (var round = 0; round < figureQuestions.length; round++) {
      for (final field in fields) {
        final questions = _byField[field]!;
        if (round >= questions.length) continue;
        final question = questions[(start + round) % questions.length];
        if (!skip.contains(question.id)) return question;
      }
    }
  }
  return null;
}

/// A number that belongs to [ref] on every device, unlike its `hashCode`.
int _numberOf(String ref) =>
    ref.codeUnits.fold(7, (sum, unit) => (sum * 31 + unit) % 0xffffff);
