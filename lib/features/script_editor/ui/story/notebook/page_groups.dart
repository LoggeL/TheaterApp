import '../../../domain/story/story_card.dart';
import '../../../domain/story/story_words.dart';

/// The folder a page is in; '' when it is in none.
String folderOf(StoryCard page) => page.folder.trim();

/// The folders in use: first those a new notebook offers, then all others by
/// name, and what was given up at the very end.
List<String> foldersOf(List<StoryCard> pages) => _sorted({
  for (final page in pages)
    if (folderOf(page) case final folder when folder.isNotEmpty) folder,
});

/// The same with the ones a new notebook offers.
List<String> allFolders(List<StoryCard> pages) =>
    _sorted({...pageFolders, ...foldersOf(pages)});

List<String> _sorted(Set<String> folders) {
  int rank(String folder) => switch (pageFolders.indexOf(folder)) {
    -1 => pageFolders.length,
    final last when last == pageFolders.length - 1 => pageFolders.length + 1,
    final at => at,
  };
  return folders.toList()..sort((a, b) {
    final by = rank(a).compareTo(rank(b));
    return by != 0 ? by : a.toLowerCase().compareTo(b.toLowerCase());
  });
}

/// Pages that stand together in the list, in their order.
class PageGroup {
  const PageGroup(this.id, this.title, this.pages, {this.folder});
  final String id;

  /// Empty where the list needs none.
  final String title;
  final List<StoryCard> pages;

  /// What the pages have as `folder`, '' for none; null where that varies.
  final String? folder;

  bool get isFolder => folder?.isNotEmpty ?? false;

  static const pinnedId = 'pinned', openId = 'open', doneId = 'done';
  static const shelfTitle = 'Ohne Mappe';
  static String folderId(String folder) => 'folder:$folder';

  /// The whole notebook, or with [state] only its questions or tasks.
  static List<PageGroup> of(List<StoryCard> pages, {String state = ''}) {
    if (state.isNotEmpty) {
      final those = pages.where((page) => page.state == state);
      final done = those.where((page) => page.done).toList();
      return [
        PageGroup(openId, '', those.where((page) => !page.done).toList()),
        if (done.isNotEmpty) PageGroup(doneId, 'Erledigt', done),
      ];
    }
    final pinned = <StoryCard>[], by = <String, List<StoryCard>>{'': []};
    for (final page in pages) {
      (page.pinned ? pinned : by[folderOf(page)] ??= []).add(page);
    }
    final folders = _sorted({...by.keys}..remove(''));
    return [
      if (pinned.isNotEmpty) PageGroup(pinnedId, 'Angeheftet', pinned),
      if (by['']!.isNotEmpty || folders.isNotEmpty)
        PageGroup(folderId(''), shelfTitle, by['']!, folder: ''),
      for (final folder in folders)
        PageGroup(folderId(folder), folder, by[folder]!, folder: folder),
    ];
  }
}

/// How a page is called in the list, and what else stands on it.
({String title, String more}) pageLook(StoryCard page) {
  // Of a long text a row only shows the beginning.
  final text = page.text.length > _look
      ? page.text.substring(0, _look)
      : page.text;
  final lines = [
    for (final line in text.split('\n'))
      if (line.replaceFirst(_sign, '').trim() case final plain
          when plain.isNotEmpty)
        plain,
  ];
  final title = page.title.trim();
  return title.isNotEmpty
      ? (title: title, more: lines.join(' '))
      : (title: lines.firstOrNull ?? '', more: lines.skip(1).join(' '));
}

const _look = 400;
final _sign = RegExp(r'^\s*(?:[-–*•] )?(?:\[[ xX]\] )?');
