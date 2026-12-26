part of 'writing_desk.dart';

/// Line breaks that are none everywhere: Word has its own within a paragraph
/// and between two pages.
final _breaks = RegExp(r'\r\n?|[\u000b\u000c\u2028\u2029]');
final _noText = RegExp('[\u0000-\u0008\u000e-\u001f\u007f]');

/// Scenes written freely: one page of text without names, kinds and lines.
extension DeskSheets on WritingDesk {
  /// Whether [sceneId] stands on the page as free text.
  bool isSheet(String sceneId) => _sheets.contains(sceneId);

  /// Whether the caret can go to [row]. A page without a title begins with
  /// its text.
  bool canReach(PageRow row) =>
      row.writable &&
      !(row.kind == RowKind.scene &&
          isSheet(row.id) &&
          _scenes[row.id]!.title.trim().isEmpty);

  void _sortSheets(ScriptSource source) {
    final free = source.scenes.any((scene) => scene.isFree);
    // What was chosen counts from the first page on. Nobody asked before
    // that, and a play begins freely.
    _begins =
        free || (_prefers ?? source.blocks.every((b) => b.text.trim().isEmpty));
    bool stands(SourceScene scene) {
      final id = scene.id;
      if (scene.isFree || _emptied.contains(id)) return true;
      if (!_freely) return false;
      if (_opened.contains(id)) return true;
      if (_lines.containsKey(id) || _lined.contains(id)) return false;
      return _begins || _place == WritingPlace(id, LinePart.sheet);
    }

    _sheets = {
      for (final scene in source.scenes)
        if (stands(scene)) scene.id,
    };
  }

  /// Notices what became of free texts elsewhere: put in order or given up,
  /// a scene stands on the page in lines again. A page that is merely blank
  /// now stays one.
  void _forgetSheets() {
    final source = editor.source;
    final lined = {for (final block in source.blocks) block.sceneId};
    for (final scene in source.scenes) {
      final was = _scenes[scene.id]?.isFree ?? false;
      if (scene.isFree) {
        _emptied.remove(scene.id);
      } else if (was && !lined.contains(scene.id)) {
        _emptied.add(scene.id);
      } else if (was && !_passing && !_undoing) {
        _opened.remove(scene.id);
        _emptied.remove(scene.id);
      }
    }
  }

  /// Whether something was written into [sceneId] that is in no line yet.
  bool hasFreeText(String sceneId) =>
      editor.draft(sceneId).value.contains(_something);
  static final _something = RegExp(r'\S');

  bool _isDrawn(String sceneId) =>
      _opened.contains(sceneId) &&
      !_emptied.contains(sceneId) &&
      linesBeneath(sceneId).isNotEmpty &&
      editor.draft(sceneId).value.trim().isEmpty;

  String _sheetText(String sceneId) =>
      _isDrawn(sceneId) ? _drawingOf(sceneId) : editor.draft(sceneId).value;

  /// What the lines of a scene say as free text.
  String _drawingOf(String sceneId) {
    final source = editor.source, last = _drawing;
    if (last != null && last.id == sceneId && last.source == source) {
      return last.text;
    }
    final text = freeTextOf(source, sceneId);
    _drawing = (source: source, id: sceneId, text: text);
    return text;
  }

  /// Where the line [blockId] is found in the free text of its scene, from
  /// the character [offset] on; null when it says something else by now.
  int? offsetBeneath(String blockId, [int offset = 0]) {
    final scene = _sceneOf[blockId];
    if (scene == null) return null;
    final said = _sheetText(scene);
    var from = 0;
    for (final id in linesBeneath(scene)) {
      final line = block(id);
      if (line == null || !isOnPage(line)) continue;
      // Each of its own line breaks has a few blanks behind it there.
      final parts = trimmedLines(line.text).split('\n');
      final at = said.indexOf(parts.first, from);
      var end = at + parts.first.length, inside = at + offset;
      for (var i = 1, own = parts.first.length; i < parts.length; i++) {
        final next = at < 0 ? -1 : said.indexOf(parts[i], end);
        if (next < 0) break;
        if (offset > own) inside += next - end - 1;
        own += parts[i].length + 1;
        end = next + parts[i].length;
      }
      if (id == blockId) return at < 0 ? null : inside.clamp(at, end);
      if (at >= 0) from = end;
    }
    return null;
  }

  /// Where the character [at] of the free text [said] is found in the lines
  /// that were made of it.
  (WritingPlace, int)? _placeBeneath(String sceneId, String said, int at) {
    (WritingPlace, int)? last;
    var from = 0;
    for (final id in linesOf(sceneId)) {
      final line = block(id);
      if (line == null || line.text.trim().isEmpty) continue;
      final parts = trimmedLines(line.text).split('\n');
      final begin = said.indexOf(parts.first, from);
      if (begin < 0) continue;
      from = begin;
      for (final part in parts) {
        final next = said.indexOf(part, from);
        if (next >= 0) from = next + part.length;
      }
      final place = WritingPlace(id), length = line.text.length;
      if (at <= from) return (place, (at - begin).clamp(0, length));
      last = (place, length);
    }
    return last;
  }

  /// Where to write instead of [place], which is not on the page: a line
  /// beneath a free text is found in that, and a free text put in order in
  /// its lines.
  (WritingPlace, int?)? _instead(WritingPlace place, int? offset) {
    switch (place.part) {
      case LinePart.title:
        return null;
      case LinePart.sheet:
        if (isSheet(place.id) || !_scenes.containsKey(place.id)) return null;
        final first = linesOf(place.id).firstOrNull;
        return first == null
            ? (WritingPlace(place.id, LinePart.title), null)
            : (WritingPlace(first), 0);
      case LinePart.text || LinePart.role:
        final scene = _sceneOf[place.id];
        if (scene == null || !isSheet(scene)) return null;
        final length = block(place.id)?.text.length ?? 0;
        return (
          WritingPlace(scene, LinePart.sheet),
          offsetBeneath(place.id, offset ?? length) ?? 0,
        );
    }
  }

  /// The scene being written stands on the page in the other way now, by
  /// another hand: the caret goes along if it was there at all.
  void _otherWay(WritingPlace place) {
    final scene = place.part == LinePart.sheet ? place.id : _sceneOf[place.id];
    if (scene == null || !_scenes.containsKey(scene)) return;
    if (isSheet(scene) == (place.part == LinePart.sheet)) return;
    var at = text.extent, said = text.line;
    if (_taken case (final id, final all)? when id == scene && said.isEmpty) {
      (at, said) = (_carets[scene] ?? 0, all);
    }
    _taken = null;
    // The order of the rows is announced after the text itself.
    scheduleMicrotask(() {
      if (_disposed || _place != place || _index.containsKey(place.row)) return;
      _command = false;
      final beneath = place.part == LinePart.sheet
          ? _placeBeneath(scene, said, at)
          : null;
      if (place.part == LinePart.role) _setText('', offset: 0);
      // After the preview the focus is on its way back.
      if (field.hasFocus || !touchKeyboard && !(view?.covered ?? true)) {
        write(beneath?.$1 ?? place, offset: beneath?.$2 ?? at);
      } else {
        rest();
      }
    });
  }

  void _prefer(bool freely) {
    _prefers = freely;
    onPrefer?.call(freely);
  }

  /// Shows the scene as free text from now on, with all that its lines say.
  void writeFreely(String sceneId) {
    if (isSheet(sceneId) || !_freely) return;
    final line = lineId, at = text.extent;
    final here = _place?.id == sceneId || sceneOf(line ?? '') == sceneId;
    final part = _place?.part;
    if (here) {
      _leave();
      _setText('', offset: 0);
    }
    clearChoice(notify: false);
    _lined.remove(sceneId);
    if (linesBeneath(sceneId).isNotEmpty) _opened.add(sceneId);
    _prefer(true);
    _restack();
    final cues = linesBeneath(sceneId).map(block).nonNulls;
    if (cues.any((line) => line.kind.isCue && line.text.trim().isNotEmpty)) {
      onNotice?.call(
        'Licht, Ton und alles andere für die Technik bleibt. Es steht wieder '
        'da, sobald die Szene gegliedert ist.',
      );
    }
    final blank = _sheetText(sceneId).trim().isEmpty;
    // On a phone the keyboard would cover what one wants to see.
    if (here || blank || !touchKeyboard) {
      write(
        WritingPlace(sceneId, LinePart.sheet),
        offset: here && line != null
            ? offsetBeneath(line, part == LinePart.text ? at : 0) ?? 0
            : 0,
        show: here,
      );
    } else {
      _tell();
    }
  }

  /// Writes the scene in lines. A text of its own has to be put in order for
  /// that, which is up to [WritingDesk.onStructure].
  void writeInLines(BuildContext context, String sceneId) {
    final scene = _scenes[sceneId];
    if (scene == null || !isSheet(sceneId)) return;
    final said = _sheetText(sceneId), lines = linesBeneath(sceneId);
    final same =
        said.trim().isEmpty ||
        _isDrawn(sceneId) ||
        lines.isNotEmpty && said == _drawingOf(sceneId);
    if (!same) {
      // One goes on writing freely: only this scene is done.
      _prefer(true);
      unawaited(onStructure?.call(context, sceneId));
      return;
    }
    _prefer(false);
    final here = sheetId == sceneId;
    final at = here ? text.extent : 0;
    // Those that are not on the page have no place in it.
    final line = lines.where((id) {
      final begins = offsetBeneath(id);
      return begins != null && begins <= at;
    }).lastOrNull;
    if (here) {
      _emptied.remove(sceneId);
      _leave();
      _setText('', offset: 0);
      _rested = null;
    }
    _opened.remove(sceneId);
    _emptied.remove(sceneId);
    if (lines.isEmpty) _lined.add(sceneId);
    if (editor.draft(sceneId).value.isNotEmpty) {
      editor.updateScene(sceneId, draft: '');
    }
    _restack();
    if (lines.isEmpty) {
      addLine(sceneId);
    } else if (here || !touchKeyboard) {
      write(WritingPlace(line ?? lines.first), show: here);
    } else {
      _tell();
    }
  }

  /// All of a free text was deleted, and one went on elsewhere: what was in
  /// lines before stands there again.
  void _returnLines(String sceneId) {
    if (_place?.id == sceneId || linesBeneath(sceneId).isEmpty) return;
    if (!_emptied.remove(sceneId)) return;
    _opened.remove(sceneId);
    if (!_scenes.containsKey(sceneId)) return;
    _restack();
    if (isSheet(sceneId)) return;
    onNotice?.call(
      'Das Blatt war leer. Die Szene ist wieder gegliedert.',
      undoable: true,
    );
  }

  // -------------------------------------------------------------- Typing

  /// Everything typed stays as it is; only several scenes in one go are asked
  /// about.
  TextEditingValue _onSheet(TextEditingValue old, TextEditingValue next) {
    final hidden = text.hidden.length;
    var (:start, :oldEnd, :inserted) = textChange(old.text, next.text);
    if (inserted.isEmpty) return next;
    // Where the same letters follow, the selection knows better what came.
    final from = old.selection.start, to = next.selection.end;
    final grown = next.text.length - old.text.length;
    if (from >= hidden &&
        to > from &&
        to - from == grown + old.selection.end - from) {
      start = from;
      oldEnd = old.selection.end;
      inserted = next.text.substring(from, to);
    }
    final clean = inserted.replaceAll(_breaks, '\n').replaceAll(_noText, '');
    if (clean.length > 1 && clean.contains('\n') && onScenes != null) {
      final scenes = splitScenes(clean);
      final parked = _scenes[_place!.id]?.parked ?? true;
      if (scenes != null && scenes.length > 1 && !parked) {
        final before = start - hidden, after = oldEnd - hidden;
        _soon(() => _askForScenes(clean, scenes, before, after));
        return old;
      }
    }
    final length = next.text.length - hidden - inserted.length + clean.length;
    if (length > freeTextLimit && next.text.length > old.text.length) {
      _soon(
        () => onNotice?.call(
          'So viel passt nicht auf ein Blatt. Verteile den Text auf mehrere '
          'Szenen.',
        ),
      );
      return old;
    }
    if (clean == inserted) return next;
    return TextEditingValue(
      text: next.text.replaceRange(start, start + inserted.length, clean),
      selection: TextSelection.collapsed(offset: start + clean.length),
    );
  }

  /// Puts [typed] in place of the selection, as the keyboard would.
  void insertText(String typed) {
    if (sheetId == null) return;
    final now = text.value;
    text.value = _edited(now, now.replaced(now.selection, typed));
  }

  Future<void> _askForScenes(
    String pasted,
    List<({String title, String text})> scenes,
    int start,
    int end,
  ) async {
    final id = sheetId;
    if (id == null) return;
    final spread = await onScenes!(scenes);
    if (_disposed || spread == null || !isSheet(id)) return;
    final length = _sheetText(id).length;
    final from = math.min(start, length), to = math.min(end, length);
    if (spread && scenes.every((s) => s.text.length <= freeTextLimit)) {
      _spread(id, scenes, from, to);
      return;
    }
    final place = WritingPlace(id, LinePart.sheet);
    write(place, base: from, offset: to);
    final now = text.value, said = now.replaced(now.selection, pasted);
    if (said.text.length - text.hidden.length > freeTextLimit) {
      onNotice?.call(
        'So viel passt nicht auf ein Blatt. Verteile den Text auf mehrere '
        'Szenen.',
      );
    } else {
      text.value = said;
    }
  }

  /// Puts [scenes] in place of the text from [start] to [end], the first of
  /// them into this scene as far as it is blank.
  void _spread(
    String id,
    List<({String title, String text})> scenes,
    int start,
    int end,
  ) {
    final said = _sheetText(id), title = _scenes[id]!.title.trim();
    final head = said.substring(0, start).trimRight();
    final tail = said.substring(end).trimLeft();
    final first = scenes.first;
    final joins =
        first.title.isEmpty ||
        head.isEmpty && (title.isEmpty || title == first.title);
    final rest = joins ? scenes.skip(1).toList() : scenes;
    String upTo(String text, String more) =>
        [text, more].where((part) => part.isNotEmpty).join('\n\n');
    var last = id, length = 0;
    _leave();
    _setText('', offset: 0);
    editor.together(() {
      if (joins) {
        editor.updateScene(
          id,
          title: title.isEmpty && first.title.isNotEmpty ? first.title : null,
          draft: upTo(head, first.text),
        );
      } else if (said != head) {
        editor.updateScene(id, draft: head);
      }
      for (final (i, scene) in rest.indexed) {
        length = scene.text.length;
        last = editor.insertScene(
          after: last,
          title: scene.title,
          draft: i == rest.length - 1 ? upTo(scene.text, tail) : scene.text,
        );
      }
    });
    if (!isSheet(last)) {
      _opened.add(last);
      _restack();
    }
    write(WritingPlace(last, LinePart.sheet), offset: length);
    onNotice?.call('${scenes.length} Szenen eingefügt', undoable: true);
  }

  // -------------------------------------------------------------- Scenes

  /// Into a scene just made: onto its page at once, or to its title where it
  /// is written in lines.
  void _openNew(String sceneId) => write(
    WritingPlace(sceneId, isSheet(sceneId) ? LinePart.sheet : LinePart.title),
    offset: 0,
  );

  /// A new scene at the caret of a page written freely. What stands below
  /// goes along; at the very beginning that is all of it, with its title.
  String _splitSheet() {
    final id = sheetId!, said = text.line, cut = text.extent;
    final above = said.substring(0, cut).trimRight();
    final below = said.substring(cut).replaceFirst(RegExp(r'^[ \t]*\n+'), '');
    if (below.trim().isEmpty) return editor.insertScene(after: id);
    if (above.isEmpty) {
      final at = _sceneOrder.indexOf(id);
      editor.insertScene(after: at > 0 ? _sceneOrder[at - 1] : null);
      return id;
    }
    return editor.together(() {
      editor.updateScene(id, draft: above);
      return editor.insertScene(after: id, draft: below);
    });
  }

  /// Backspace at the very beginning of a page, or Delete at the end of the
  /// one before: it goes on where that one ends.
  void _joinSheet(String id) {
    final at = _sceneOrder.indexOf(id);
    if (at <= 0) return;
    final scene = _scenes[id]!, before = _sceneOrder[at - 1];
    final place = WritingPlace(before, LinePart.sheet);
    if (_scenes[before]!.parked != scene.parked) return;
    final said = isSheet(id) ? _sheetText(id) : '';
    final beneath = linesBeneath(id);
    final blank = said.trim().isEmpty && beneath.isEmpty;
    if (!isSheet(before) && !blank || !isSheet(id) && beneath.isNotEmpty) {
      // One of them is in lines, the other is not.
      final last = isSheet(before) ? null : linesOf(before).lastOrNull;
      return write(last == null ? place : WritingPlace(last));
    }
    final above = _sheetText(before);
    final head = above.trimRight();
    final joined = blank
        ? above
        : [head, said.trimLeft()].where((t) => t.isNotEmpty).join('\n');
    if (joined.length > freeTextLimit) {
      onNotice?.call('Beide Szenen zusammen passen nicht auf ein Blatt.');
      return;
    }
    final planned =
        scene.summary.isNotEmpty ||
        scene.setting.isNotEmpty ||
        editor.story.isPlanned(id);
    final name = sceneName(scene);
    final end = blank
        ? above.length
        : math.min(joined.length, head.isEmpty ? 0 : head.length + 1);
    _emptied.remove(id);
    _leave();
    _setText('', offset: 0);
    editor.together(() {
      if (beneath.isNotEmpty) {
        editor.moveBlocks(
          beneath,
          sceneId: before,
          after: linesBeneath(before).lastOrNull,
        );
      }
      if (!blank) editor.updateScene(before, draft: joined);
      editor.removeScene(id);
    });
    if (isSheet(before)) {
      write(place, offset: end);
    } else {
      final last = linesOf(before).lastOrNull;
      write(
        last == null
            ? WritingPlace(before, LinePart.title)
            : WritingPlace(last),
      );
    }
    if (planned) onNotice?.call('$name gelöscht', undoable: true);
  }

  /// Delete at the end of a page draws the next one up, unless that has a
  /// title of its own.
  void _drawUp(String id) {
    final next = _sceneOrder.elementAtOrNull(_sceneOrder.indexOf(id) + 1);
    if (next == null || _scenes[next]!.title.trim().isNotEmpty) return;
    if (isSheet(next) || linesBeneath(next).isEmpty) _joinSheet(next);
  }

  // ---------------------------------------------------------------- Keys

  /// As in any word processor; what the field does by itself is left to it.
  bool _pressOnSheet(KeyEvent event, _Held held) {
    switch (event.logicalKey) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (held.command && !held.shift) {
          newScene();
        } else if (held.none || held.onlyShift) {
          insertText('\n');
        } else {
          return false;
        }
        return true;
      case LogicalKeyboardKey.tab:
        if (held.none) {
          insertText('\t');
        } else if (held.onlyShift) {
          write(WritingPlace(sheetId!, LinePart.title));
        } else {
          return false;
        }
        return true;
      case LogicalKeyboardKey.escape:
        escape();
        return true;
      case LogicalKeyboardKey.backspace:
        if (!text.collapsed || text.extent > 0) return false;
        backspaceAtStart();
        return true;
      case LogicalKeyboardKey.delete:
        if (!text.collapsed || text.extent < text.line.length) return false;
        _drawUp(sheetId!);
        return true;
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        final step = event.logicalKey == LogicalKeyboardKey.arrowUp ? -1 : 1;
        if (held.none || held.onlyShift) {
          _upDown(step, extend: held.shift);
        } else if (appleKeys && held.command && !held.shift) {
          _toEnd(step);
        } else {
          return false;
        }
        return true;
      case LogicalKeyboardKey.arrowLeft when held.none:
        if (!text.collapsed || text.extent > 0) return false;
        _sideways(-1);
        return true;
      case LogicalKeyboardKey.arrowRight when held.none:
        if (!text.collapsed || text.extent < text.line.length) return false;
        _sideways(1);
        return true;
      case LogicalKeyboardKey.pageUp || LogicalKeyboardKey.pageDown:
        if (!held.none) return false;
        _turnPage(event.logicalKey == LogicalKeyboardKey.pageUp ? -1 : 1);
        return true;
      case LogicalKeyboardKey.home || LogicalKeyboardKey.end:
        final step = event.logicalKey == LogicalKeyboardKey.home ? -1 : 1;
        if (held.command && !held.shift) {
          _toEnd(step);
        } else if (held.none || held.onlyShift) {
          _lineEdge(step, extend: held.shift);
        } else {
          return false;
        }
        return true;
    }
    return _shortcut(event, held);
  }
}
