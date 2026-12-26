part of 'writing_desk.dart';

/// Cmd on Apple devices, Ctrl elsewhere. Not both: Ctrl+F, K and the like
/// move the caret in every text field of a Mac.
bool get appleKeys =>
    defaultTargetPlatform == TargetPlatform.macOS ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// The modifiers held with a key.
class _Held {
  _Held()
    : shift = HardwareKeyboard.instance.isShiftPressed,
      alt = HardwareKeyboard.instance.isAltPressed,
      control = HardwareKeyboard.instance.isControlPressed,
      meta = HardwareKeyboard.instance.isMetaPressed;
  final bool shift, alt, control, meta;

  bool get none => !shift && !alt && !control && !meta;
  bool get onlyShift => shift && !alt && !control && !meta;

  /// VoiceOver uses Ctrl+Alt with the arrows.
  bool get onlyAlt => alt && !shift && !control && !meta;

  /// AltGr counts as Ctrl+Alt on Windows and types characters.
  bool get command => !alt && (appleKeys ? meta && !control : control && !meta);
}

/// Every key of the editor. Text itself goes to the field.
extension DeskKeys on WritingDesk {
  /// While an accent or a word is being put together, the keys belong to the
  /// input method.
  KeyEventResult _onFieldKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _place == null) return KeyEventResult.ignored;
    if (text.composing) return KeyEventResult.ignored;
    if (_adrift) view?.show(_place!.row);
    return _press(event, _Held())
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  bool _press(KeyEvent event, _Held held) {
    if (sheetId != null) return _pressOnSheet(event, held);
    final key = event.logicalKey;
    final open = menu.value is ChoiceMenu<Object?>;
    final part = _place!.part;
    switch (key) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (held.command && !held.shift) {
          newScene();
        } else if (held.onlyAlt && part == LinePart.text) {
          writeSpeaker();
        } else if (held.onlyShift) {
          _breakLine();
        } else if (held.none) {
          enter();
        } else {
          return false;
        }
        return true;
      case LogicalKeyboardKey.tab:
        if (held.none || held.onlyShift) {
          _tab(held.shift ? -1 : 1);
          return true;
        }
        return false;
      case LogicalKeyboardKey.escape:
        escape();
        return true;
      case LogicalKeyboardKey.backspace:
        if (!text.collapsed || text.extent > 0 || held.command) return false;
        backspaceAtStart();
        return true;
      case LogicalKeyboardKey.delete:
        if (!text.collapsed || text.extent < text.line.length) return false;
        if (part == LinePart.text) _deleteAtEnd();
        return true;
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        final step = key == LogicalKeyboardKey.arrowUp ? -1 : 1;
        if (held.onlyAlt) {
          moveLines(step);
        } else if (held.none && open) {
          _markNext(step);
        } else if (held.none || held.onlyShift) {
          _upDown(step, extend: held.shift);
        } else if (appleKeys && held.command) {
          _toEnd(step);
        } else {
          return false;
        }
        return true;
      case LogicalKeyboardKey.arrowLeft:
        if (held.command || !text.collapsed || text.extent > 0) return false;
        if (held.shift) return _chooseFrom(-1);
        _sideways(-1);
        return true;
      case LogicalKeyboardKey.arrowRight:
        if (held.command || !text.collapsed || text.extent < text.line.length) {
          return false;
        }
        if (part == LinePart.role) {
          choose();
          return true;
        }
        if (held.shift) return _chooseFrom(1);
        _sideways(1);
        return true;
      case LogicalKeyboardKey.pageUp || LogicalKeyboardKey.pageDown:
        if (!held.none) return false;
        _turnPage(key == LogicalKeyboardKey.pageUp ? -1 : 1);
        return true;
      case LogicalKeyboardKey.home || LogicalKeyboardKey.end:
        final step = key == LogicalKeyboardKey.home ? -1 : 1;
        if (held.command && !held.shift) {
          _toEnd(step);
        } else if (held.none || held.onlyShift) {
          // A Mac's browser would scroll the page instead.
          _lineEdge(step, extend: held.shift);
        } else {
          return false;
        }
        return true;
      case LogicalKeyboardKey.keyA when held.command && !held.shift:
        final all = text.end - text.start == text.line.length;
        if (!all || part != LinePart.text) return false;
        chooseScene(sceneOf(_place!.id)!);
        return true;
    }
    return _shortcut(event, held);
  }

  /// Keys that mean the same with and without a caret on the page.
  bool _shortcut(KeyEvent event, _Held held) {
    if (!held.command) return false;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.keyZ:
        held.shift ? redo() : undo();
        return true;
      case LogicalKeyboardKey.keyY when !appleKeys && !held.shift:
        redo();
        return true;
    }
    return false;
  }

  /// Without a caret the keys work on the chosen lines.
  KeyEventResult _onPageKey(FocusNode node, KeyEvent event) {
    // The field and buttons on the page answer for themselves.
    if (event is KeyUpEvent || !page.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    return _pressOnPage(event, _Held())
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  bool _pressOnPage(KeyEvent event, _Held held) {
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        final step = event.logicalKey == LogicalKeyboardKey.arrowUp ? -1 : 1;
        if (held.onlyAlt) {
          moveLines(step);
        } else if (held.none) {
          _chooseNext(step);
        } else if (held.onlyShift) {
          _chooseFrom(step);
        } else {
          return false;
        }
        return true;
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (!held.none) return false;
        final id = _head ?? subject.lastOrNull;
        if (id != null) {
          write(WritingPlace(id));
        } else if (_rested case (final place, final at)?
            when _index.containsKey(place.row)) {
          write(place, offset: at);
        } else if (_lastLine case final last?) {
          write(WritingPlace(last));
        } else if (_rows.where(canReach).lastOrNull case final last?) {
          write(WritingDesk._placeOf(last));
        } else {
          return false;
        }
        return true;
      case LogicalKeyboardKey.backspace || LogicalKeyboardKey.delete:
        if (_chosen.isEmpty) return false;
        deleteLines();
        return true;
      case LogicalKeyboardKey.escape:
        escape();
        return true;
      case LogicalKeyboardKey.keyC when held.command && _chosen.isNotEmpty:
        copyLines();
        return true;
      case LogicalKeyboardKey.keyX when held.command && _chosen.isNotEmpty:
        copyLines();
        deleteLines();
        return true;
      case LogicalKeyboardKey.keyV when held.command:
        _pasteOnPage();
        return true;
      case LogicalKeyboardKey.keyA when held.command:
        final scene = _head == null ? null : sceneOf(_head!);
        final whole = scene == null || linesOf(scene).every(_chosen.contains);
        whole ? _chooseAll() : chooseScene(scene);
        return true;
    }
    return _shortcut(event, held);
  }

  // -------------------------------------------------------- Single keys

  /// A new line, or what the open menu offers.
  void enter() {
    final place = _place;
    if (place == null) return;
    if (menu.value case final ChoiceMenu<Object?> open) {
      choose();
      // The sentence is written: on to the next line.
      final item = open.items.elementAtOrNull(open.marked);
      if (item is RoleChoice && item.direction) enter();
      return;
    }
    switch (place.part) {
      case LinePart.role:
        choose();
        if (_place?.part == LinePart.role) write(WritingPlace(place.id));
      case LinePart.sheet:
        insertText('\n');
      case LinePart.title when isSheet(place.id):
        write(WritingPlace(place.id, LinePart.sheet), offset: 0);
      case LinePart.title:
        final first = linesOf(place.id).firstOrNull;
        if (first != null && (block(first)?.text.isEmpty ?? false)) {
          write(WritingPlace(first));
        } else {
          _newLine(place.id, null);
        }
      case LinePart.text:
        menu.value = null;
        final line = text.line;
        if (line.trim().isEmpty) return _enterEmpty(place.id);
        final scene = sceneOf(place.id)!;
        if (text.end == 0) {
          // The text keeps its line, with all that hangs on it.
          final lines = linesOf(scene), at = lines.indexOf(place.id);
          _addLine(scene, at == 0 ? null : lines[at - 1]);
          write(place, offset: 0);
          return;
        }
        if (text.start == line.length) return _newLine(scene, place.id);
        final next = editor.together(() {
          final cut = text.start;
          if (!text.collapsed) {
            editor.updateBlock(
              place.id,
              text: line.replaceRange(cut, text.end, ''),
            );
          }
          return editor.splitBlock(place.id, cut);
        });
        write(WritingPlace(next), offset: 0);
    }
  }

  /// Once for a direction, twice to stop writing.
  void _enterEmpty(String id) {
    if (kind != BlockKind.direction) return setKind(BlockKind.direction);
    final row = _rows[_index[PageRow(RowKind.line, id)]! - 1];
    _leave();
    editor.deleteBlocks([id]);
    if (row.kind == RowKind.line && !touchKeyboard) {
      chooseOnly(row.id);
    } else {
      rest();
      if (!touchKeyboard) page.requestFocus();
      _tell();
    }
  }

  void _newLine(String sceneId, String? after) {
    final id = _addLine(sceneId, after, answered: true);
    // Without anybody to propose the name comes first.
    final silent =
        block(id)?.kind == BlockKind.dialogue && block(id)!.roles.isEmpty;
    write(WritingPlace(id, silent ? LinePart.role : LinePart.text));
    if (!silent) _proposedIn = id;
  }

  /// [answered] asks for a name while the script has one role only, and it
  /// spoke last: a second one is about to come.
  String _addLine(String sceneId, String? after, {bool answered = false}) {
    final role = _proposed(sceneId, after);
    final alone =
        answered &&
        after != null &&
        _roles.length == 1 &&
        block(after)?.roles.singleOrNull == role;
    return editor.insertBlock(
      sceneId: sceneId,
      after: after,
      kind: BlockKind.dialogue,
      roles: [if (!alone) ?role],
    );
  }

  String? _proposed(String sceneId, String? after) =>
      editor.suggestRoles(sceneId: sceneId, after: after).firstOrNull?.id;

  void _breakLine() {
    if (_place?.part != LinePart.text) return enter();
    final at = text.start;
    text.setLine(text.line.replaceRange(at, text.end, '\n'), offset: at + 1);
  }

  void _tab(int step) {
    final place = _place!;
    if (place.part == LinePart.title) {
      if (step > 0) enter();
      return;
    }
    if (menu.value is KindMenu) return _markNext(step);
    if (place.part == LinePart.role && step > 0 && _namedBeside) {
      return choose();
    }
    final now = lineKinds.indexOf(kind ?? BlockKind.dialogue);
    final next = lineKinds[(now + step) % lineKinds.length];
    if (place.part == LinePart.role) {
      _setText('', offset: 0);
      write(WritingPlace(place.id));
    }
    setKind(next);
  }

  /// Something was written into the name that is not taken over yet.
  bool get _namedBeside {
    final now = block(lineId ?? '');
    return now != null &&
        text.line.trim().isNotEmpty &&
        text.line != speakers(now);
  }

  /// Backspace with the caret at the very start of the line.
  void backspaceAtStart() {
    final place = _place;
    if (place == null) return;
    if (_bracket case final bracket?
        when bracket.id == place.id && text.line.isEmpty) {
      // It was meant as text.
      return _speakAgain(bracket, '(');
    }
    switch (place.part) {
      case LinePart.role:
        break;
      case LinePart.sheet when canReach(PageRow(RowKind.scene, place.id)):
        write(WritingPlace(place.id, LinePart.title));
      case LinePart.sheet:
        _joinSheet(place.id);
      case LinePart.title:
        _joinScene(place.id);
      case LinePart.text:
        final id = place.id, scene = sceneOf(id)!;
        final lines = linesOf(scene), at = lines.indexOf(id);
        final before = at > 0 ? lines[at - 1] : null;
        if (text.line.isEmpty) {
          final after = at + 1 < lines.length ? lines[at + 1] : null;
          _command = false;
          _leave();
          editor.deleteBlocks([id]);
          if (before != null) {
            write(WritingPlace(before));
          } else if (after != null) {
            write(WritingPlace(after), offset: 0);
          } else {
            write(WritingPlace(scene, LinePart.title));
          }
        } else if (before == null) {
          write(WritingPlace(scene, LinePart.title));
        } else if (block(before)?.text.isEmpty ?? false) {
          // This line stays as it is, speaker and notes included.
          editor.deleteBlocks([before]);
          view?.show(place.row);
        } else if (editor.mergeWithPrevious(id) case (
          id: final joined,
          :final offset,
        )) {
          write(WritingPlace(joined), offset: offset);
        }
    }
  }

  void _deleteAtEnd() {
    final id = _place!.id, lines = linesOf(sceneOf(id)!);
    final at = lines.indexOf(id);
    if (at + 1 >= lines.length) return;
    final next = lines[at + 1];
    if (block(next)?.text.isEmpty ?? false) {
      editor.deleteBlocks([next]);
    } else if (text.line.isEmpty) {
      _leave();
      editor.deleteBlocks([id]);
      write(WritingPlace(next), offset: 0);
    } else if (editor.mergeWithPrevious(next) case (
      id: final joined,
      :final offset,
    )) {
      write(WritingPlace(joined), offset: offset);
    }
  }

  /// Leaves the menu, then the name, then the line, then the choice.
  void escape() {
    final place = _place;
    if (place == null) {
      if (_chosen.isNotEmpty) {
        clearChoice();
      } else {
        onEscape?.call();
      }
      return;
    }
    if (_command) return _dropCommand();
    if (place.part == LinePart.role) {
      if (!_sentenceBeside) _setText('', offset: 0);
      write(WritingPlace(place.id));
      return;
    }
    menu.value = null;
    if (place.part == LinePart.text) {
      chooseOnly(place.id);
    } else {
      rest();
      page.requestFocus();
    }
    onLeave?.call();
  }

  // ------------------------------------------------------------- Arrows

  /// The next row above or below the caret can go to.
  PageRow? _neighbour(PageRow row, int step) {
    for (var i = _index[row]! + step; i >= 0 && i < _rows.length; i += step) {
      if (canReach(_rows[i])) return _rows[i];
    }
    return null;
  }

  void _upDown(int step, {required bool extend}) {
    final place = _place!, view = this.view;
    if (view == null) return;
    final line = text.line;
    final laid = view.laid(place, line, kind);
    final extent = text.extent;
    final caret = laid.caret(
      TextPosition(offset: extent, affinity: text.selection.affinity),
    );
    final left = view.startOf(place.part, kind);
    final column = _column ?? left + caret.dx;
    final y = caret.dy + laid.lineHeight * (step + .5);
    if (y >= 0 && y < laid.height) {
      final to = laid.at(Offset(column - left, y));
      _setText(
        line,
        offset: to.offset,
        base: extend ? text.base : null,
        affinity: to.affinity,
      );
    } else if (extend) {
      // To the end of the line first, then on over whole lines.
      final edge = step < 0 ? 0 : line.length;
      if (extent != edge) {
        _setText(line, offset: edge, base: text.base);
      } else {
        _chooseFrom(step);
      }
    } else if (_neighbour(place.row, step) case final row?) {
      _enterRow(row, column, fromBelow: step < 0);
    } else {
      _setText(line, offset: step < 0 ? 0 : line.length);
    }
    laid.dispose();
    if (_place == place && place.part == LinePart.sheet) view.show(place.row);
    _column = column;
  }

  /// To the start or end of the line as it is broken on the page.
  void _lineEdge(int step, {required bool extend}) {
    final view = this.view;
    if (view == null) return;
    final laid = view.laid(_place!, text.line, kind);
    final edge = laid.line(
      TextPosition(offset: text.extent, affinity: text.selection.affinity),
    );
    laid.dispose();
    _column = null;
    _setText(
      text.line,
      offset: step < 0 ? edge.start : edge.end,
      base: extend ? text.base : null,
      affinity: step < 0 ? TextAffinity.downstream : TextAffinity.upstream,
    );
  }

  /// Puts the caret into the last or first line of [row], or the one at [y]
  /// of it, at [column].
  void _enterRow(
    PageRow row,
    double column, {
    required bool fromBelow,
    double? y,
  }) {
    final place = WritingDesk._placeOf(row), view = this.view!;
    final kind = place.part == LinePart.text ? block(place.id)?.kind : null;
    final laid = view.laid(place, _textAt(place) ?? '', kind);
    final half = laid.lineHeight / 2;
    final to = laid.at(
      Offset(
        column - view.startOf(place.part, kind),
        y ?? (fromBelow ? laid.height - half : half),
      ),
    );
    laid.dispose();
    write(place, offset: to.offset, affinity: to.affinity);
    _column = column;
  }

  void _sideways(int step) {
    final row = _neighbour(_place!.row, step);
    if (row == null) return;
    write(WritingDesk._placeOf(row), offset: step < 0 ? null : 0);
  }

  void _turnPage(int step) {
    final place = _place!, view = this.view;
    if (view == null) return;
    final laid = view.laid(place, text.line, kind);
    final caret = laid.caret(TextPosition(offset: text.extent));
    laid.dispose();
    final column = _column ?? view.startOf(place.part, kind) + caret.dx;
    view.turnPage(step, place.row, (row, y) {
      if (_place != place) return;
      if (row.kind == RowKind.sheet) {
        _enterRow(row, column, fromBelow: false, y: y);
      } else if (row != place.row && canReach(row)) {
        _enterRow(row, column, fromBelow: false);
      }
    });
  }

  void _toEnd(int step) {
    final ends = _rows.where(canReach);
    if (ends.isEmpty) return;
    write(
      WritingDesk._placeOf(step < 0 ? ends.first : ends.last),
      offset: step < 0 ? 0 : null,
    );
  }

  String? get _lastLine {
    for (final row in _rows.reversed) {
      if (row.kind == RowKind.line) return row.id;
    }
    return null;
  }
}
