import '../story_desk.dart';
import 'played_cast.dart';

/// What the page remembers while another one is shown in its place.
class FiguresMemory {
  FiguresMemory._();
  static final _all = Expando<FiguresMemory>();
  static FiguresMemory of(StoryDesk desk) => _all[desk] ??= FiguresMemory._();

  FigureSort sort = FigureSort.play;

  /// What is looked for; null while the field is closed.
  String? query;

  /// The links in the order the list shows them.
  List<String> order = const [];

  /// What stands beside the list while nobody has been chosen. It stays, also
  /// when somebody else becomes the first.
  String? first;

  /// Just added: their sheet begins with the caret in it.
  String? fresh;

  /// Whether the lines come with their cues; kept from one character to the
  /// next.
  bool cues = false;

  /// The questions that were passed over, by the link of the character.
  final passed = <String, Set<String>>{};
}
