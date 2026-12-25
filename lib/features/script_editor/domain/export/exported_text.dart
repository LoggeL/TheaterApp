import '../script_source.dart';

/// What a file of the app is written with, so that the app understands it
/// again when its text is pasted ([ExportedText]). `script_export.dart`
/// writes it, `script_parser.dart` reads it.
abstract final class ExportWords {
  static const cast = 'Personen';

  /// Below it stand the scenes put aside.
  static const store = 'Ablage';

  /// From here on nothing belongs to the play.
  static const notes = 'Randnotizen', dossier = 'Stoffmappe';

  /// The name before a line nobody speaks yet.
  static const nobody = 'OHNE ROLLE';
  static const setting = 'Ort und Zeit';

  /// Begins a further line of the same speech, direction or cue: a space that
  /// survives every program, and is hardly seen.
  static const goesOn = '\u00A0';

  static String stamp(DateTime day) =>
      'Arbeitsfassung vom ${'${day.day}'.padLeft(2, '0')}.'
      '${'${day.month}'.padLeft(2, '0')}.${day.year} aus der Theater-App';

  /// 'Szene 10.5 – Am Steg'; a number that is a word stands for itself.
  static String scene(String number, String title) {
    // In one piece, so that the title is not taken for a part of it.
    final whole = number
        .replaceAll(' ', goesOn)
        .replaceAll(RegExp('[–:]'), '.');
    final name = _named.hasMatch(whole)
        ? whole
        : whole.isEmpty
        ? 'Szene'
        : 'Szene $whole';
    return title.isEmpty ? name : '$name – $title';
  }

  static ({String number, String title})? readScene(String line) {
    final match = _scene.firstMatch(line);
    return match == null
        ? null
        : (
            number: match[1] ?? match[2]?.replaceAll(goesOn, ' ') ?? '',
            title: match[3] ?? '',
          );
  }

  static String act(int number, String title) =>
      title.isEmpty ? 'Akt $number' : 'Akt $number – $title';

  /// The title of an act; null for any other line.
  static String? readAct(String line) {
    final match = _act.firstMatch(line);
    return match == null ? null : match[1] ?? '';
  }

  static const _names = 'Prolog|Epilog|Vorspiel|Nachspiel|Zwischenspiel';
  static final _named = RegExp('^(?:$_names)\$');
  static final _scene = RegExp(
    '^(?:($_names)|Szene(?: ([^ –:]+))?)(?: – (.*))?\$',
  );
  static final _act = RegExp(r'^Akt \d+(?: – (.*))?$');
}

final _breaks = RegExp('\r\n?|[\u000B\u000C\u0085\u2028\u2029]');

/// A play as the app wrote it into a file, found again in the text that was
/// copied out of it. Only what frames the play is read here; the lines go
/// through the parser like any others, for somebody has worked on them.
class ExportedText {
  const ExportedText._(this.cast, this.lines);

  /// The roles with what is said about them.
  final List<SourceRole> cast;

  /// Headings, speeches, directions and cues, each whole: further lines of
  /// the same one follow after a line break.
  final List<String> lines;

  static final _stamp = RegExp(
    r'^\*?Arbeitsfassung vom \d{2}\.\d{2}\.\d{4} aus der Theater-App\*?$',
  );
  static final _bullet = RegExp(r'^•\s+'), _dash = RegExp(r'^[-*]\s+');

  /// Null when [text] comes from somewhere else, or is only a part.
  static ExportedText? of(String text) {
    if (!text.contains(' aus der Theater-App')) return null;
    final all = <String>[];
    for (final line in text.replaceAll(_breaks, '\n').split('\n')) {
      if (line.startsWith(ExportWords.goesOn) && all.isNotEmpty) {
        all.last += '\n${line.substring(1).trimRight()}';
      } else {
        all.add(line.trimRight());
      }
    }
    final stamp = all.indexWhere((l) => _stamp.hasMatch(l.trim()));
    if (stamp < 0) return null;
    // The title above it is that of the play.
    final markdown = all[stamp].trim().startsWith('*');
    final cast = <SourceRole>[], lines = <String>[];
    var listed = false;
    for (final raw in all.skip(stamp + 1)) {
      final line = markdown ? _fromMarkdown(raw) : raw.trimLeft();
      if (line == ExportWords.notes || line == ExportWords.dossier) break;
      if (line == ExportWords.cast && lines.every((l) => l.isEmpty)) {
        listed = true;
        continue;
      }
      if (line == ExportWords.store ||
          ExportWords.readAct(line) != null ||
          line.startsWith(RegExp(r'Szene\b')) ||
          ExportWords.readScene(line) != null) {
        listed = false;
      }
      if (!listed) {
        lines.add(line);
        continue;
      }
      final entry = line.replaceFirst(markdown ? _dash : _bullet, '');
      if (entry.isEmpty) continue;
      final at = entry.indexOf(' – ');
      cast.add(
        SourceRole(
          id: '',
          name: roleName(at < 0 ? entry : entry.substring(0, at)),
          description: at < 0 ? '' : entry.substring(at + 3).trim(),
        ),
      );
    }
    return ExportedText._(cast, lines);
  }

  static final _heading = RegExp(r'^#{1,6}\s+');
  static final _slanted = RegExp(r'^\*(?!\*)((?:\\[^]|[^\\])*)\*$');
  static final _bold = RegExp(r'^((?:[-*]\s+)?)\*\*((?:\\[^]|[^\\*])+)\*\*');
  static final _escaped = RegExp(r'\\([!-/:-@\[-`{-~\n])');

  /// Without the marks the app sets itself.
  static String _fromMarkdown(String line) => line
      .trimLeft()
      .replaceFirst(_heading, '')
      .replaceFirstMapped(_slanted, (m) => m[1]!)
      .replaceFirstMapped(_bold, (m) => '${m[1]}${m[2]}')
      .replaceAllMapped(_escaped, (m) => m[1]!);
}
