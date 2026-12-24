import '../../../../scripts/data/story_sharing.dart';
import '../../../domain/story/story_access.dart';
import '../../../domain/story/story_book.dart';
import '../../../domain/story/story_dossier.dart';

/// The shared parts of a story in order, without anything that only names
/// what is not shared.
StoryDossier sharedDossier(SharedStoryText text) {
  final access = text.story.access;
  final whole = buildDossier(
    StoryBook.of(text.source),
    title: text.story.title,
    subtitle: text.story.subtitle,
    parts: {
      if (access.sees(StoryArea.concept)) DossierPart.concept,
      if (access.sees(StoryArea.figures)) DossierPart.figures,
      if (access.sees(StoryArea.strands)) DossierPart.strands,
      if (access.sees(StoryArea.scenes) || access.sees(StoryArea.structure))
        DossierPart.scenes,
      if (access.sees(StoryArea.timeline)) DossierPart.timeline,
      if (access.sees(StoryArea.notebook)) DossierPart.notebook,
    },
    wishes: access.sees(StoryArea.wishes),
    nameOf: text.personName,
  );
  return StoryDossier(
    title: whole.title,
    subtitle: whole.subtitle,
    day: whole.day,
    sections: [
      for (final section in whole.sections)
        if (section.part != DossierPart.scenes)
          section
        else
          ?_scenes(section, sheets: access.sees(StoryArea.scenes)),
    ],
  );
}

final _range = RegExp(r'^Szene (.+?)(?: bis .+)?$');

/// The acts and scenes. Of the scenes the server only sends those a card
/// speaks of: where an act begins is known, where it ends is not. Without the
/// [sheets] of the scenes only the acts are left.
DossierSection? _scenes(DossierSection section, {required bool sheets}) {
  // Without acts the scenes themselves are the first level.
  final hasActs = section.title == DossierPart.scenes.label;
  if (!hasActs) return sheets ? section : null;
  final items = <DossierItem>[];
  var inScene = false;
  for (final item in section.items) {
    if (item is DossierHeading) inScene = item.level > 1;
    if (inScene) {
      if (sheets) items.add(item);
    } else if (item is DossierHeading) {
      final first = _range.firstMatch(item.note)?.group(1);
      items.add(
        first == null
            ? item
            : DossierHeading(item.text, note: 'Ab Szene $first'),
      );
    } else {
      items.add(item);
    }
  }
  return items.isEmpty
      ? null
      : DossierSection(
          section.part,
          sheets ? section.title : StoryArea.structure.label,
          items,
          summary: section.summary,
        );
}
