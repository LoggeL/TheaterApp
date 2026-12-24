/// [text] on one line and no longer than [most], cut between two words.
String shortened(String text, int most) {
  final line = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return line.length <= most
      ? line
      : '${line.substring(0, cutBefore(line, most))}…';
}

/// Where to cut [text], which is longer than [most]: between two words, else
/// anywhere but within a letter.
int cutBefore(String text, int most) {
  final space = text.lastIndexOf(' ', most);
  if (space > most ~/ 2) return space;
  final within = text.codeUnitAt(most) & 0xfc00 == 0xdc00;
  return within ? most - 1 : most;
}
