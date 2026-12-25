import 'package:theater_app/features/ensemble/domain/theater_member.dart';
import 'package:theater_app/features/script_editor/domain/planning/ensemble_plan.dart';
import 'package:theater_app/features/script_editor/domain/script_source.dart';

import 'script_editor_planning_fixture.dart' show readPlay;

/// An invented play whose author writes the small parts to people.
const innPlay = '''
# 1 | Vor dem Gasthaus | Marktplatz | draft |
(Die WIRTIN fegt den Hof. Ensemble 1 und 3 tragen einen Tisch herein.)
WIRTIN: Dorthin damit. Nein, dorthin!
ENSEMBLE 1: Wohin denn nun?
(ENSEMBLE 2 (Robin) schläft auf der Bank.)
BOTE: Ein Brief für die Wirtin!
# 2 | In der Küche | Küche | draft |
(Ensemble 3 trägt das Tablett herein. Dann stolpert es über die Katze.)
WIRTIN: Das war das gute Geschirr.
KOCH: Das war das letzte Geschirr.
(Kim lacht hinter der Tür.)
# 3 | Das Fest | Festsaal | draft |
(Das Ensemble tanzt.)
ENSEMBLE: Hoch soll sie leben!
KOCH: Und wer spült ab?
(Der BOTE geht ab.)
# 4 | Danach | Festsaal | idea |
ENSEMBLE 2: Ich nicht.
''';

const _people = [
  'Kim Beispiel',
  'Robin Muster',
  'Alex Fern',
  'Toni Wald',
  'Toni Berg',
  'Sascha Klein',
];

/// Numbered from 1.
final innMembers = [
  for (final (i, name) in _people.indexed) TheaterMember(id: i + 1, name: name),
];

ScriptSource innSource([String play = innPlay]) => readPlay(play);

EnsemblePlan planOf(
  String play, {
  Map<String, int> casting = const {},
  Map<String, String> actors = const {},
  List<TheaterMember>? members,
}) {
  final source = readPlay(play);
  final played = ScriptSource(
    productionId: source.productionId,
    roles: [
      for (final role in source.roles)
        role.copyWith(actor: actors[role.id] ?? ''),
    ],
    scenes: source.scenes,
    blocks: source.blocks,
  ).played;
  return EnsemblePlan.of(
    played,
    EnsembleCast(members: members ?? innMembers, casting: casting),
  );
}

/// A play of eight scenes with six small parts, written to people here and
/// there.
const fairPlay = '''
# 1 | Aufbau | Marktplatz, früh am Morgen | done |
(Ensemble 1 und 2 schieben einen Karren herein. ENSEMBLE 3 fegt den Platz.)
WIRTIN: Den Karren dort hinüber, und zwar bevor die Glocke schlägt!
ENSEMBLE 1: Welche Glocke? Die ist seit Ostern stumm.
WIRTIN: Dann eben, bevor ich schlage.
(BÜRGERMEISTER tritt auf und stolpert über den Besen.)
BÜRGERMEISTER: Wer hat das hier hingestellt?
ENSEMBLE 3: Ich fege. Das gehört so.
# 2 | Der erste Kunde | Stand der Wirtin | done |
WIRTIN: Frische Brezeln! Von gestern, aber frisch erzählt.
KUNDE: Dann nehme ich zwei Geschichten.
(Kim trägt das Tablett herein und stellt es auf den Tresen. Dann wartet sie auf Trinkgeld.)
KUNDE: Und wer ist das?
WIRTIN: Das ist Kim. Die wartet auf Trinkgeld.
# 3 | Die Versammlung | Rathaus | draft |
(Das Ensemble drängt durch die Tür.)
ENSEMBLE: Wir wollen die Glocke zurück!
BÜRGERMEISTER: Eins nach dem anderen, bitte, und möglichst keiner.
ENSEMBLE 4: Dann fange ich an.
BÜRGERMEISTER: Genau das meinte ich.
# 4 | Im Turm | Glockenturm, Nacht | draft |
(Ensemble 5 (Robin) hängt kopfüber am Seil und schnarcht.)
KUNDE: Leise. Sonst wacht er auf.
WIRTIN: Der wacht nicht auf, der ist der Glöckner.
# 5 | Der Handel | Marktplatz | draft |
KUNDE: Ich gebe Ihnen die Glocke für den Karren.
(Ensemble 1, 2 und 6 stellen sich vor den Karren.)
ENSEMBLE 2: Nur über unsere Brezeln.
# 6 | Das Fest | Marktplatz, abends | idea |
(ENSEMBLE tanzt um die Glocke. Toni wirft Konfetti.)
WIRTIN & BÜRGERMEISTER: Auf den Markt!
ALLE: Auf den Markt!
''';
