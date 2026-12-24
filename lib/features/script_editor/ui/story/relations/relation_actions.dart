import 'package:flutter/material.dart';

import '../../../domain/planning/source_memo.dart';
import '../../../domain/story/relation_layout.dart';
import '../kit/kit.dart';

export '../../../domain/story/relation_layout.dart';

/// The part of the net that is seen: [scale], and where its origin is.
typedef NetView = ({double scale, Offset offset});

/// What this page keeps while another one is shown in its place.
class RelationsMemory {
  RelationsMemory._();
  static final _of = Expando<RelationsMemory>();
  static RelationsMemory of(StoryDesk desk) =>
      _of[desk] ??= RelationsMemory._();

  /// The list instead of the net; null leaves it to the text size and the
  /// screen reader.
  final asList = ValueNotifier<bool?>(null);

  /// Whether the net hints at those who are on stage together and have no
  /// relation yet.
  final hints = ValueNotifier(true);

  /// Who is chosen here. On a wide screen that is `StoryDesk.figure`; on a
  /// phone it is not, as „Bögen“ would open the sheet right away.
  final figure = ValueNotifier<String?>(null);

  /// Null while the net fits itself into its place.
  NetView? view;

  /// The relation that was just begun: its title waits for the caret.
  String? fresh;

  final _shared = SourceMemo((source) => SharedStage.of(StoryBook.of(source)));
  SharedStage sharedIn(StoryBook book) => _shared.of(book.source);
}

/// What a character is called on this page.
String nameOf(Figure figure) =>
    figure.name.trim().isEmpty ? 'Figur ohne Namen' : figure.name.trim();

String pairOf(Bond bond) => '${nameOf(bond.first)} und ${nameOf(bond.second)}';

String scenesWord(int count) => count == 1 ? '1 Szene' : '$count Szenen';

/// Opens what two characters are to each other, and begins it when nobody
/// has said anything yet.
void connect(StoryDesk desk, String a, String b) {
  final editor = desk.editor, there = bondBetween(editor.story, a, b);
  if (there != null) {
    desk.relation.value = there.card.id;
    return;
  }
  final id = editor.addRelation(a, b);
  RelationsMemory.of(desk).fresh = id;
  desk.relation.value = id;
}

/// Asks for the second one, and for the first when [from] is missing.
Future<void> askToConnect(
  BuildContext context,
  StoryDesk desk, {
  String? from,
}) async {
  Future<String?> ask(String title, Set<String> without) => pickRef(
    context,
    desk.editor.story,
    kinds: const {RefKind.figure},
    title: title,
    without: without,
  );
  final a = from ?? await ask('Wen willst du verbinden?', const {});
  if (a == null || !context.mounted) return;
  final figure = desk.editor.story.figure(a);
  if (figure == null) return;
  final b = await ask('${nameOf(figure)} verbinden mit', {a});
  if (b != null) connect(desk, a, b);
}

void deleteBond(BuildContext context, StoryDesk desk, Bond bond) {
  final messenger = ScaffoldMessenger.of(context);
  if (desk.relation.value == bond.card.id) desk.relation.value = null;
  desk.editor.deleteCard(bond.card.id);
  showUndo(
    messenger,
    desk.editor,
    'Beziehung zwischen ${pairOf(bond)} gelöscht',
  );
}
