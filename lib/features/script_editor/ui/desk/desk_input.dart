part of 'writing_desk.dart';

/// Sees every change of the text before it takes effect: line breaks and
/// pasted lines never get into the field, and a few characters at the start
/// of a line mean something else.
class DeskFormatter extends TextInputFormatter {
  DeskFormatter(this.desk);
  final WritingDesk desk;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => desk._edited(oldValue, newValue);
}

/// Cue names written in front of a colon.
const _kindWords = {
  'REGIE': BlockKind.direction,
  'LICHT': BlockKind.lighting,
  'TON': BlockKind.audio,
  'EINSPIELER': BlockKind.audio,
  'TECHNIK': BlockKind.technical,
  'REQUISITE': BlockKind.props,
  'REQUISITEN': BlockKind.props,
  'MIKRO': BlockKind.microphone,
  'MIKROFON': BlockKind.microphone,
};

final _between = RegExp(r'\s*[,;/&+]\s*|\s+(?:und|UND)\s+');
final _letter = RegExp(r'\p{L}', unicode: true);

/// „KLAUS (leise)“: how it is said, behind the name.
final _aside = RegExp(r'^(.*?)\s*(\([^()]*\))$');

/// Words in capitals that head a scene and speak in none.
final _headingWord = RegExp(
  r'^(?:\d|(?:SZENE|AKT|BILD|TEIL|AUFTRITT|AUFZUG|PROLOG|EPILOG|VORSPIEL|'
  r'NACHSPIEL|ZWISCHENSPIEL|FINALE|PAUSE)(?!\p{L}))',
  unicode: true,
);

/// The end of a sentence with another word after it; „Dr.“ and „Prof.“ are
/// too short for one.
final _sentenceGoesOn = RegExp(r'\p{L}{5,}[.!?…]\s+\S', unicode: true);
final _sentenceEnds = RegExp(
  r'([\p{L}\p{N}]+)["“”»«’)\s]*[.!?…]["“”»«’)]*$',
  unicode: true,
);

/// Names are written in capitals, and at least two of them.
bool _isShouted(String word) =>
    word.toUpperCase() == word && _letter.allMatches(word).length > 1;

int _words(String text) =>
    text.split(RegExp(r'\s+')).where((word) => word.isNotEmpty).length;

/// Whether [line], written where a name belongs, can hardly be one.
bool _isSentence(String line) {
  final said = line.trim();
  final parts = said.split(_between);
  if (parts.any((name) => name.length > 60)) return true;
  if (_isShouted(said)) return false;
  if (_sentenceGoesOn.hasMatch(said)) return true;
  if (_sentenceEnds.firstMatch(said) case final end?) {
    return end[1]!.length > 3 || _words(said) > 2;
  }
  return parts.any((name) => name.length > 40 || _words(name) > 5);
}

/// Typing: what a changed text means.
extension DeskInput on WritingDesk {
  /// The change is judged now and carried out once the field has taken it:
  /// what a formatter does to the text would be overwritten by the field.
  void _soon(VoidCallback act) => scheduleMicrotask(() {
    if (!_disposed) act();
  });

  TextEditingValue _edited(TextEditingValue old, TextEditingValue next) {
    final place = _place;
    if (place == null) return next;
    final hidden = text.hidden;
    if (hidden.isNotEmpty && !next.text.startsWith(hidden)) {
      final rest = old.text.startsWith(hidden)
          ? old.text.substring(hidden.length)
          : old.text;
      final untouched = next.text.endsWith(rest);
      final left = next.text.length - rest.length;
      if (untouched && left >= 0 && left < hidden.length) {
        _soon(backspaceAtStart);
        return old;
      }
      // Everything was replaced, the hidden start included.
      next = TextEditingValue(
        text: hidden + next.text,
        selection: next.selection.isValid
            ? TextSelection(
                baseOffset: next.selection.baseOffset + hidden.length,
                extentOffset: next.selection.extentOffset + hidden.length,
              )
            : TextSelection.collapsed(offset: hidden.length + next.text.length),
      );
    }
    if (place.part == LinePart.sheet) return _onSheet(old, next);
    final (:start, :oldEnd, :inserted) = textChange(old.text, next.text);
    if (inserted.isEmpty) return next;
    final at = start - hidden.length;
    final atStart = at <= 0 && oldEnd <= math.max(start, hidden.length);

    if (inserted.contains('\n') || '\t'.allMatches(inserted).length > 1) {
      return _broken(place, old, next, start, oldEnd, inserted);
    }
    if (_dropSpace) {
      _dropSpace = false;
      final before = text.line.substring(0, math.max(at, 0));
      if (inserted == ' ' && (before.isEmpty || before.endsWith(' '))) {
        return old;
      }
    }
    if (place.part == LinePart.role) {
      final line = next.text.substring(hidden.length);
      if (line == '/' || line == '(') {
        _soon(() => _beginText(line));
        return old;
      }
      final colon = line.indexOf(':');
      if (colon < 0) return next;
      if (colon > 0) {
        final names = line.substring(0, colon);
        if (_known(names) == null && _isSentence(names) && _silent) {
          _soon(() => _asDirection(line));
        } else {
          _soon(() => _endNames(names, line.substring(colon + 1)));
        }
      }
      return old;
    }
    if (place.part == LinePart.title) {
      final line = next.text.substring(hidden.length);
      if (!_untitled || !inserted.contains(':') || !speaksIn(line)) {
        return next;
      }
      _soon(() => _speakInstead(line));
      return old;
    }
    if (_bracket case final bracket?
        when bracket.closed == text.line &&
            place.id == bracket.id &&
            at == text.line.length) {
      if (inserted == ' ') {
        bracket.space = true;
      } else {
        _soon(() => _goOnAfter(bracket, inserted));
      }
      return old;
    }
    if (inserted.length > 1) {
      if (at <= 0 && text.line.isEmpty && _speakerIn(inserted) != null) {
        _soon(() => _nameSpeaker(inserted));
        return old;
      }
      return next;
    }
    switch (inserted) {
      case '/' when atStart && !_command:
        // Not passed on until it is clear that no command follows.
        _command = true;
      case '('
          when at <= 0 &&
              text.line.isEmpty &&
              (kind == BlockKind.direction || _proposedIn == place.id):
        _soon(_openBracket);
        return old;
      case ')'
          when _bracket?.id == place.id &&
              at == text.line.length &&
              '('.allMatches(text.line).length <=
                  ')'.allMatches(text.line).length:
        _bracket!
          ..closed = text.line
          ..space = false;
        return old;
      case ':' when _speakerIn('${text.line.substring(0, at)}:') != null:
        final name = text.line.substring(0, at);
        _soon(() => _nameSpeaker('$name:', rest: text.line.substring(at)));
        return old;
    }
    return next;
  }

  /// Enter of a keyboard that sends no keys, or text of several lines.
  TextEditingValue _broken(
    WritingPlace place,
    TextEditingValue old,
    TextEditingValue next,
    int start,
    int oldEnd,
    String inserted,
  ) {
    // A corrected word may come with the line break that ended it.
    final word = inserted.endsWith('\n')
        ? inserted.substring(0, inserted.length - 1)
        : null;
    final corrected =
        word != null &&
        !word.contains('\n') &&
        !old.composing.isCollapsed &&
        old.isComposingRangeValid;
    if (word != null && (word.isEmpty || corrected)) {
      _soon(enter);
      final cut = start + word.length;
      return TextEditingValue(
        text: next.text.replaceRange(cut, cut + 1, ''),
        selection: TextSelection.collapsed(offset: cut),
      );
    }
    final pasted = inserted.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = pasted.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.length == 1 && '\t'.allMatches(lines.single).length < 2 ||
        place.part == LinePart.role) {
      // A single line that came with its line break.
      final one = lines.join(' ').replaceAll('\t', ' ').trim();
      return TextEditingValue(
        text: old.text.replaceRange(start, oldEnd, one),
        selection: TextSelection.collapsed(offset: start + one.length),
      );
    }
    _soon(() {
      final title = place.part == LinePart.title;
      final scene = title ? place.id : sceneOf(place.id);
      if (scene == null) return;
      onPaste?.call(pasted, sceneId: scene, after: title ? null : place.id);
    });
    return old;
  }

  /// Takes [typed] as if it came from the keyboard.
  Future<void> type(String typed) async {
    if (sheetId != null) return insertText(typed);
    for (final character in typed.characters) {
      if (_place == null) return;
      final now = text.value;
      text.value = _edited(now, now.replaced(now.selection, character));
      // What it means is carried out by then.
      await null;
    }
  }

  /// Takes several lines into the one being written, broken as they were.
  void pasteAsLine(String pasted) {
    if (_place?.part != LinePart.text) return;
    final line = text.line.replaceRange(text.start, text.end, pasted.trim());
    text.setLine(line, offset: text.start + pasted.trim().length);
  }

  // ---------------------------------------------------------- Passing on

  void _onText() {
    if (_setting) return;
    final place = _place;
    if (place == null) return;
    _column = null;
    final line = text.line;
    if (line == _seen) {
      // Only the caret moved, or the last letter is complete.
      if (_command) _readCommand();
      if (!text.composing) _pull();
      _hintRole();
      return;
    }
    final before = _seen;
    _seen = line;
    // Scrolled away meanwhile: typing leads back.
    view?.show(place.row);
    switch (place.part) {
      case LinePart.title:
        _passOn(EntryType.scene, place.id, 'title', line, before);
      case LinePart.sheet:
        final id = place.id;
        final blank = line.trim().isEmpty;
        if (_drawn && blank && before.trim().isNotEmpty) {
          // Nothing of what its lines say was kept so far: it can be had back
          // only from here on.
          _passing = true;
          editor.together(() => editor.updateScene(id, draft: before));
          _passing = false;
          _drawn = false;
        }
        blank ? _emptied.add(id) : _emptied.remove(id);
        final from = _drawn ? editor.draft(id).value : before;
        _drawn = false;
        _passOn(EntryType.scene, id, 'draft', line, from);
      case LinePart.role:
        _offerRoles();
      case LinePart.text:
        if (_command) {
          _readCommand();
        } else {
          _passOn(EntryType.block, place.id, 'text', line, before);
          _hintRole();
        }
    }
  }

  /// [line] goes on from [before]. Should the script say something else by
  /// now, it does not replace that but becomes a conflict.
  void _passOn(
    EntryType type,
    String id,
    String field,
    String line,
    String before,
  ) {
    _passing = true;
    editor.writeText(type, id, field, line, from: before);
    _passing = false;
  }

  // ------------------------------------------------------------ Speakers

  SourceRole? _known(String name) {
    final wanted = name.trim().toLowerCase();
    if (wanted.isEmpty) return null;
    for (final role in _roles.values) {
      if (role.name.toLowerCase() == wanted) return role;
    }
    return null;
  }

  /// The role [name] is the beginning of. „ANNA“ does not mean „ANNA-LENA“,
  /// nor „KIND“ „KIND 2“: the word has to go on.
  SourceRole? _begun(String name) {
    final wanted = name.trim().toLowerCase();
    if (wanted.isEmpty) return null;
    for (final role in _rankedRoles()) {
      final full = role.name.toLowerCase();
      if (full.length > wanted.length &&
          full.startsWith(wanted) &&
          _letter.hasMatch(full[wanted.length])) {
        return role;
      }
    }
    return null;
  }

  /// All roles, those likely to speak here first.
  List<SourceRole> _rankedRoles() {
    final id = lineId, scene = id == null ? null : sceneOf(id);
    if (scene == null) return _roles.values.toList();
    final lines = linesOf(scene), at = lines.indexOf(id!);
    final likely = editor.suggestRoles(
      sceneId: scene,
      after: at > 0 ? lines[at - 1] : null,
    );
    final seen = {for (final role in likely) role.id};
    return [
      ...likely,
      for (final role in _roles.values)
        if (!seen.contains(role.id)) role,
    ];
  }

  /// The names before the colon in [line], or the kind of cue; null when the
  /// colon is just one within a sentence.
  ///
  /// In a line just begun „Licht:“ will do for „LICHT:“, as it does in pasted
  /// text: phones have no key that keeps to capitals. Whoever means the word
  /// takes it back, and it stays.
  ({List<String> names, BlockKind? kind, String rest})? _speakerIn(
    String line,
  ) {
    final now = kind;
    if (now != BlockKind.dialogue && now != BlockKind.direction) return null;
    return _namesIn(line, begun: _proposedIn == lineId);
  }

  /// Whether [line], written where a title belongs, is a line of the play:
  /// „ANNA: Kalt.“ but not „AKT 1: Am See“.
  bool speaksIn(String line) =>
      !_headingWord.hasMatch(line.trimLeft()) && _namesIn(line) != null;

  /// „leise“ of „KLAUS (leise)“ goes in front of what is said.
  static (String, String) _withoutAside(String name) =>
      switch (_aside.firstMatch(name.trim())) {
        final match? when match[1]!.isNotEmpty => (match[1]!, '${match[2]} '),
        _ => (name.trim(), ''),
      };

  ({List<String> names, BlockKind? kind, String rest})? _namesIn(
    String line, {
    bool begun = false,
  }) {
    final colon = line.indexOf(':');
    if (colon < 1) return null;
    final (head, aside) = _withoutAside(line.substring(0, colon));
    if (head.isEmpty || head.length > 60) return null;
    final rest = '$aside${line.substring(colon + 1).trimLeft()}';
    if (_kindWords[begun ? head.toUpperCase() : head] case final kind?
        when _known(head) == null) {
      return (names: const [], kind: kind, rest: rest);
    }
    if (_known(head) != null) return (names: [head], kind: null, rest: rest);
    final names = head.split(_between).where((n) => n.isNotEmpty).toList();
    if (names.isEmpty) return null;
    for (final name in names) {
      if (_known(name) == null && !_isShouted(name)) return null;
    }
    return (names: names, kind: null, rest: rest);
  }

  /// Carries out [line], „ROMEO:“ or „LICHT: Blackout“; [rest] follows it.
  void _nameSpeaker(String line, {String rest = ''}) {
    final id = lineId, found = _speakerIn(line);
    if (id == null || found == null) return;
    menu.value = null;
    _proposedIn = null;
    final (:names, :kind, rest: said) = found;
    final tail = said + rest;
    editor.together(() {
      editor.updateBlock(
        id,
        text: tail,
        kind: kind ?? BlockKind.dialogue,
        roles: kind != null
            ? const []
            : {
                for (final name in names)
                  (_known(name) ?? _begun(name))?.id ??
                      editor.roleNamed(_asWritten(name)),
              }.toList(),
      );
    });
    _setText(tail, offset: said.length);
    _dropSpace = said.isEmpty || said.endsWith(' ');
  }

  /// A colon ends the names beside the line as Enter does, so that „ANNA:
  /// Kalt.“ can be written in one go there as well; [rest] followed it.
  void _endNames(String typed, String rest) {
    final id = lineId, now = id == null ? null : block(id);
    if (now == null || _place?.part != LinePart.role) return;
    final (head, aside) = _withoutAside(typed);
    final whole = _known(head), said = '$aside${rest.trimLeft()}';
    final kind = whole == null ? _kindWords[head.toUpperCase()] : null;
    final names = whole != null || kind != null
        ? [?whole?.name]
        : head.split(_between).where((n) => n.isNotEmpty);
    editor.together(() {
      editor.updateBlock(
        id!,
        text: said.isEmpty ? null : '$said${now.text}',
        kind: kind ?? BlockKind.dialogue,
        roles: {
          for (final name in names)
            (_known(name) ?? _begun(name))?.id ??
                editor.roleNamed(_asWritten(name)),
        }.toList(),
      );
    });
    menu.value = null;
    _setText('', offset: 0);
    write(WritingPlace(id!), offset: said.length);
    _dropSpace = said.isEmpty || said.endsWith(' ');
  }

  // ---------------------------------------------- Directions and brackets

  /// A bracket begins a direction. As the last step before it the bracket
  /// stands in the text: taking it back leaves it there.
  void _openBracket() {
    final id = lineId, now = id == null ? null : block(id);
    if (now == null) return;
    if (now.kind != BlockKind.direction) {
      editor.updateBlock(id!, text: '(');
      setKind(BlockKind.direction, text: '');
    }
    _bracket = _Bracket(id!, now.kind, now.roles);
  }

  /// More than what was in brackets: „(leise) Nicht hinsehen.“ is spoken.
  void _goOnAfter(_Bracket bracket, String typed) {
    if (lineId != bracket.id || _place?.part != LinePart.text) return;
    _speakAgain(
      bracket,
      '(${bracket.closed})${bracket.space ? ' ' : ''}$typed',
    );
  }

  void _speakAgain(_Bracket bracket, String line) {
    _bracket = null;
    editor.updateBlock(
      bracket.id,
      text: line,
      kind: bracket.kind,
      roles: bracket.roles,
    );
    _setText(line, offset: line.length);
  }

  /// „/“ or „(“ beside the line, where a name belongs: the text begins.
  void _beginText(String mark) {
    final id = lineId, now = id == null ? null : block(id);
    if (now == null || _place?.part != LinePart.role) return;
    _setText('', offset: 0);
    write(WritingPlace(id!), offset: 0);
    if (mark == '/') {
      _command = true;
      _setText('/${now.text}', offset: 1);
      _readCommand();
    } else if (now.text.isEmpty && now.roles.isEmpty) {
      _openBracket();
    } else {
      final line = '(${now.text}';
      editor.updateBlock(id, text: line);
      _setText(line, offset: 1);
    }
  }

  /// The line being written has no text yet.
  bool get _silent => block(lineId ?? '')?.text.isEmpty ?? false;

  /// A sentence stands where the name of the speaker belongs.
  bool get _sentenceBeside {
    final now = block(lineId ?? '');
    return now != null &&
        _place?.part == LinePart.role &&
        now.text.isEmpty &&
        text.line != speakers(now) &&
        _known(text.line) == null &&
        _isSentence(text.line);
  }

  /// What was written beside the line is no name: it becomes a direction.
  void _asDirection(String said, {int? offset}) {
    final id = lineId;
    if (id == null) return;
    menu.value = null;
    // Nothing is left to take over from the field.
    _setText('', offset: 0);
    editor.updateBlock(
      id,
      text: said,
      kind: BlockKind.direction,
      roles: const [],
    );
    write(WritingPlace(id), offset: offset);
  }

  /// „ANNA: Kalt.“ in place of a title is the first line of the scene.
  void _speakInstead(String line) {
    final scene = _place?.id;
    if (scene == null || _place!.part != LinePart.title) return;
    final id = editor.together(() {
      editor.updateScene(scene, title: '');
      final first = linesOf(scene).firstOrNull;
      return first != null && (block(first)?.text.isEmpty ?? false)
          ? first
          : editor.insertBlock(sceneId: scene, kind: BlockKind.dialogue);
    });
    write(WritingPlace(id));
    _nameSpeaker(line);
  }

  /// A new name follows the others: capitals where all are.
  String _asWritten(String name) {
    final clean = name.trim();
    final shouted = _roles.values.every(
      (role) => role.name.toUpperCase() == role.name,
    );
    return shouted ? clean.toUpperCase() : clean;
  }

  void _hintRole() {
    if (_place?.part != LinePart.text) return;
    final line = text.line;
    final spoken = kind == BlockKind.dialogue || kind == BlockKind.direction;
    final role =
        spoken &&
            text.collapsed &&
            text.extent == line.length &&
            line.length > 1 &&
            line.length < 30 &&
            !line.endsWith(' ') &&
            _isShouted(line)
        ? _known(line) ?? _begun(line)
        : null;
    if (role == null) {
      if (menu.value is RoleHint) menu.value = null;
    } else if (menu.value case RoleHint(:final name) when name == role.name) {
      return;
    } else {
      menu.value = RoleHint(role.name);
    }
  }

  // --------------------------------------------------------------- Menus

  void _readCommand() {
    final line = text.line;
    final query = line.startsWith('/') && text.collapsed && text.extent > 0
        ? line.substring(1, text.extent)
        : null;
    final items = query == null || query.contains(' ')
        ? const <KindChoice>[]
        : [
            for (final item in KindChoice.all)
              if (item.matches(query)) item,
          ];
    if (items.isEmpty) return _dropCommand();
    menu.value = KindMenu(items, 0, query: query!);
  }

  /// What was typed is text after all.
  void _dropCommand() {
    _command = false;
    menu.value = null;
    if (lineId case final id?) editor.updateBlock(id, text: text.line);
  }

  void _offerRoles() {
    final id = lineId, block = id == null ? null : this.block(id);
    if (block == null) return;
    final sentence = _sentenceBeside;
    if (sentence && text.line.length > 60 && !text.composing) {
      return _asDirection(text.line, offset: text.extent);
    }
    final names = text.line.split(',');
    // Unchanged, the whole list is offered with the speaker marked.
    final fresh = text.line == speakers(block);
    final query = fresh ? '' : _withoutAside(names.last).$1;
    final wanted = query.toLowerCase();
    bool starts(SourceRole role) => role.name.toLowerCase().startsWith(wanted);
    final ranked = _rankedRoles();
    final found = [
      if (fresh)
        for (final id in block.roles) ?_roles[id],
      for (final role in ranked)
        if (starts(role) && !(fresh && block.roles.contains(role.id))) role,
      if (wanted.isNotEmpty)
        for (final role in ranked)
          if (!starts(role) && role.name.toLowerCase().contains(wanted)) role,
    ];
    // A few words may be either.
    final maybe =
        !sentence &&
        !fresh &&
        found.isEmpty &&
        block.text.isEmpty &&
        !_isShouted(text.line) &&
        _words(names.last) > 2;
    final direction = RoleChoice.direction(text.line.trim());
    menu.value = RoleMenu(
      [
        if (sentence) direction,
        for (final role in found)
          RoleChoice(
            role.name,
            role: role,
            speaking: block.roles.contains(role.id),
          ),
        if (query.isNotEmpty &&
            _known(query) == null &&
            !(sentence && names.length > 1))
          RoleChoice(_asWritten(query)),
        if (maybe) direction,
      ],
      0,
      query: query,
    );
  }

  void mark(int index) {
    if (menu.value case final ChoiceMenu<Object?> open) {
      if (index != open.marked) menu.value = open.mark(index);
    }
  }

  void _markNext(int step) {
    if (menu.value case final ChoiceMenu<Object?> open
        when open.items.isNotEmpty) {
      mark((open.marked + step) % open.items.length);
    }
  }

  /// Takes the marked item, or the one at [index].
  void choose([int? index]) {
    switch (menu.value) {
      case KindMenu(:final items, :final marked, :final query):
        final line = text.line;
        final rest = line.substring(math.min(query.length + 1, line.length));
        _command = false;
        menu.value = null;
        _setText(rest, offset: 0);
        final kind = items[index ?? marked].kind;
        if (kind == null) {
          editor.updateBlock(lineId!, text: rest);
          newScene();
        } else {
          setKind(kind, text: rest);
        }
      case RoleMenu(:final items, :final marked):
        final id = lineId!;
        final typed = text.line.split(',');
        final fresh = typed.join(',') == speakers(block(id)!);
        final choice = items.isEmpty ? null : items[index ?? marked];
        if (choice != null && choice.direction) {
          return _asDirection(choice.name);
        }
        final aside = fresh ? '' : _withoutAside(typed.last).$2;
        if (choice != null || typed.length > 1) {
          editor.together(() {
            final before = fresh
                ? const <String>[]
                : typed.take(typed.length - 1);
            // Enter alone leaves who speaks, but nobody is no answer.
            final keep = fresh && index == null && typed.join().isNotEmpty;
            if (keep) return;
            editor.updateBlock(
              id,
              text: aside.isEmpty ? null : '$aside${block(id)!.text}',
              kind: BlockKind.dialogue,
              roles: {
                for (final name in before)
                  if (name.trim().isNotEmpty)
                    (_known(name) ?? _begun(name))?.id ??
                        editor.roleNamed(_asWritten(name)),
                if (choice != null)
                  choice.role?.id ?? editor.roleNamed(choice.name),
              }.toList(),
            );
          });
        }
        menu.value = null;
        _place = WritingPlace(id, LinePart.role);
        // Nothing is left to take over from the field.
        _setText('', offset: 0);
        write(WritingPlace(id), offset: aside.isEmpty ? null : aside.length);
      case RoleHint() || null:
        break;
    }
  }

  /// Lets [role] speak the line as well, or no longer.
  void toggleSpeaker(SourceRole role) {
    final id = lineId, block = id == null ? null : this.block(id);
    if (block == null) return;
    _proposedIn = null;
    final speaking = block.roles.contains(role.id);
    editor.updateBlock(
      id!,
      kind: BlockKind.dialogue,
      roles: [
        for (final other in block.roles)
          if (other != role.id) other,
        if (!speaking) role.id,
      ],
    );
    if (_place?.part == LinePart.role) {
      write(WritingPlace(id, LinePart.role), base: 0);
    }
  }

  /// Lets only [role] speak the line and goes on with its text.
  void setSpeaker(SourceRole role) {
    final id = lineId;
    if (id == null) return;
    menu.value = null;
    _proposedIn = null;
    editor.updateBlock(id, kind: BlockKind.dialogue, roles: [role.id]);
    if (_place?.part == LinePart.role) {
      _setText('', offset: 0);
      write(WritingPlace(id));
    }
  }

  /// Opens the name in front of the line.
  void writeSpeaker([String? blockId]) {
    final id = blockId ?? lineId;
    if (id == null) return;
    if (block(id)?.kind != BlockKind.dialogue) {
      if (lineId != id) write(WritingPlace(id));
      setKind(BlockKind.dialogue);
    }
    write(WritingPlace(id, LinePart.role), base: 0);
  }
}
