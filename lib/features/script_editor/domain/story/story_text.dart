/// [text] on one line and no longer than [most], cut between two words. No
/// full stop or comma is left before the dots.
String shortened(String text, int most) {
  final line = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (line.length <= most) return line;
  final start = line.substring(0, cutBefore(line, most));
  final bare = start.replaceFirst(RegExp(r'[\s.,;:…–-]+$'), '');
  return '${bare.isEmpty ? start : bare}…';
}

/// Where to cut [text], which is longer than [most]: between two words, else
/// anywhere but within a letter.
int cutBefore(String text, int most) {
  final space = text.lastIndexOf(' ', most);
  if (space > most ~/ 2) return space;
  final within = text.codeUnitAt(most) & 0xfc00 == 0xdc00;
  return within ? most - 1 : most;
}
