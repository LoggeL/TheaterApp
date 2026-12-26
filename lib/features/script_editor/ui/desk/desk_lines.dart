part of 'writing_desk.dart';

/// Changes to whole lines and scenes, and choosing several of them.
extension DeskLines on WritingDesk {
  // ------------------------------------------------------------- History

  void undo() => _travel(editor.undo, back: true);
  void redo() => _travel(editor.redo, back: false);

  void _travel(String? Function() step, {required bool back}) {
    final source = editor.source;
    final before = {for (final b in source.blocks) b.id: b.text};
    final sheets = {
      for (final s in source.scenes)
        s.id: isSheet(s.id) ? _sheetText(s.id) : s.draft,
    };
    final pages = _sheets;
    _command = false;
    _proposedIn = null;
    _bracket = null;
    menu.value = null;
    final place = _place, at = text.extent;
    _undoing = back;
    final id = step();
    _undoing = false;
    // A page written freely may have changed on its own, or with it a line
    // that is out of sight.
    final kept = {for (final s in source.scenes) s.id: s.draft};
    final written = [
      for (final s in editor.source.scenes)
        if (s.draft != (kept[s.id] ?? '')) s.id,
    ];
    final sheet = written.contains(place?.id)
        ? place!.id
        : written.firstOrNull ??
              (id != null && isSheet(sceneOf(id) ?? '') ? sceneOf(id) : null);
    final now = id == null || sheet != null && isSheet(sheet)
        ? null
        : block(id);
    void show() {
      if (now == null && sheet != null) {
        final said = isSheet(sheet) ? _sheetText(sheet) : '';
        final change = textChange(sheets[sheet] ?? '', said);
        final same = change.inserted.isEmpty && change.start == change.oldEnd;
        // Put in order before, it is as it was left.
        final left = pages.contains(sheet) ? null : _carets[sheet];
        return write(
          WritingPlace(sheet, LinePart.sheet),
          offset: left != null && !same
              ? math.min(left, said.length)
              : same
              ? (place?.id == sheet ? at : 0)
              : change.start + change.inserted.length,
        );
      }
      if (now == null) {
        // The change was in no line, or took the line away.
        if (place != null && _place == place) {
          final line = _textAt(place);
          if (line != null) write(place, offset: math.min(at, line.length));
        }
        return;
      }
      final change = textChange(before[id] ?? '', now.text);
      final same = change.inserted.isEmpty && change.start == change.oldEnd;
      if (place == null && _chosen.isNotEmpty) {
        chooseOnly(id!);
      } else {
        if (_place?.part == LinePart.role) _setText('', offset: 0);
        write(
          WritingPlace(id!),
          offset: same
              ? (place?.id == id ? at : null)
              : change.start + change.inserted.length,
        );
      }
    }

    if (onTravel?.call(source, now?.id ?? sheet, show) ?? false) return;
    show();
  }

  // --------------------------------------------------------------- Lines

  /// Makes the line being written a [kind] of line, with [text] if given.
  void setKind(BlockKind kind, {String? text}) {
    final id = lineId, now = id == null ? null : block(id);
    if (now == null) return;
    if (_command) {
      _command = false;
      menu.value = null;
    }
    if (menu.value is RoleHint) menu.value = null;
    _proposedIn = null;
    _bracket = null;
    if (kind == now.kind && text == null) return;
    if (now.roles.isNotEmpty) _spoke[id!] = now.roles;
    editor.updateBlock(
      id!,
      text: text,
      kind: kind,
      roles: _rolesFor(id, now, kind),
    );
  }

  List<String> _rolesFor(String id, SourceBlock now, BlockKind kind) {
    if (kind != BlockKind.dialogue) return const [];
    if (now.roles.isNotEmpty) return now.roles;
    final spoke = _spoke[id]?.where(_roles.containsKey).toList();
    if (spoke != null && spoke.isNotEmpty) return spoke;
    final lines = linesOf(now.sceneId), at = lines.indexOf(id);
    return [?_proposed(now.sceneId, at > 0 ? lines[at - 1] : null)];
  }

  /// A new line at the end of [sceneId], or after [after].
  void addLine(String sceneId, {String? after}) =>
      _newLine(sceneId, after ?? linesOf(sceneId).lastOrNull);

  /// A new line right above [id].
  void addLineAbove(String id) {
    final scene = sceneOf(id)!, lines = linesOf(scene), at = lines.indexOf(id);
    _newLine(scene, at == 0 ? null : lines[at - 1]);
  }

  /// Moves the chosen lines, or the one being written, by one line; at the
  /// edge of a scene into the next.
  void moveLines(int step) {
    final ids = subject;
    if (ids.isEmpty) return;
    final moving = ids.toSet();
    final edge = PageRow(RowKind.line, step < 0 ? ids.first : ids.last);
    for (var i = _index[edge]! + step; i > 0 && i < _rows.length; i += step) {
      final row = _rows[i];
      switch (row.kind) {
        case RowKind.line when !moving.contains(row.id):
          final scene = sceneOf(row.id)!;
          if (step > 0) return _put(ids, scene, row.id);
          final lines = linesOf(scene);
          var at = lines.indexOf(row.id) - 1;
          while (at >= 0 && moving.contains(lines[at])) {
            at--;
          }
          return _put(ids, scene, at < 0 ? null : lines[at]);
        // Lines have no place on a page written freely: on to the next scene.
        case RowKind.scene when step > 0 && isSheet(row.id):
          break;
        case RowKind.scene when step < 0 && _rows[i - 1].kind == RowKind.sheet:
          break;
        case RowKind.scene when step > 0:
          return _put(ids, row.id, null);
        case RowKind.scene when i > 1:
          // Over the heading into the scene before.
          final above = _rows[i - 1];
          final scene = switch (above.kind) {
            RowKind.line => sceneOf(above.id)!,
            RowKind.vacant => above.id,
            _ => null,
          };
          if (scene == null) return;
          return _put(ids, scene, linesOf(scene).lastOrNull);
        case RowKind.shelf || RowKind.tail || RowKind.cover:
          return;
        default:
          break;
      }
    }
  }

  void _put(List<String> ids, String sceneId, String? after) {
    editor.moveBlocks(ids, sceneId: sceneId, after: after);
    view?.show(PageRow(RowKind.line, ids.last));
  }

  /// Whether lines can be put below [row].
  bool takesLines(PageRow row) => switch (row.kind) {
    RowKind.vacant || RowKind.line => true,
    RowKind.scene => !isSheet(row.id),
    _ => false,
  };

  /// Puts [ids] after the row [above], as dropped with the pointer.
  void dropLines(List<String> ids, PageRow above) {
    if (!takesLines(above)) return;
    final moving = ids.toSet();
    final (scene, after) = switch (above.kind) {
      RowKind.scene || RowKind.vacant => (above.id, null),
      RowKind.line => (sceneOf(above.id), above.id),
      _ => (null, null),
    };
    if (scene == null) return;
    var anchor = after;
    if (anchor != null && moving.contains(anchor)) {
      final lines = linesOf(scene);
      var at = lines.indexOf(anchor);
      while (at >= 0 && moving.contains(lines[at])) {
        at--;
      }
      anchor = at < 0 ? null : lines[at];
    }
    editor.moveBlocks(ids, sceneId: scene, after: anchor);
  }

  void deleteLines([List<String>? these]) {
    final ids = these ?? subject;
    if (ids.isEmpty) return;
    final gone = ids.toSet();
    PageRow? next;
    for (
      var i = _index[PageRow(RowKind.line, ids.last)]! + 1;
      i < _rows.length;
      i++
    ) {
      if (_rows[i].kind == RowKind.line && !gone.contains(_rows[i].id)) {
        next = _rows[i];
        break;
      }
    }
    final writing = gone.contains(lineId);
    if (writing) {
      _command = false;
      _leave();
      _setText('', offset: 0);
    }
    final wasChosen = _chosen.isNotEmpty;
    editor.deleteBlocks(ids);
    if (wasChosen && !touchKeyboard && next != null) {
      chooseOnly(next.id);
    } else {
      clearChoice(notify: false);
      if (writing && !touchKeyboard) page.requestFocus();
      _tell();
    }
    onNotice?.call(
      ids.length == 1 ? 'Zeile gelöscht' : '${ids.length} Zeilen gelöscht',
      undoable: true,
    );
  }

  /// Lets [ids] be spoken by [roles].
  void speakLines(List<String> ids, List<String> roles) => editor.together(() {
    for (final id in ids) {
      editor.updateBlock(id, kind: BlockKind.dialogue, roles: roles);
    }
  });

  /// Keeps [ids] without playing them.
  void shelveLines(List<String> ids) {
    if (ids.isEmpty) return;
    if (ids.contains(lineId)) rest();
    clearChoice(notify: false);
    editor.parkBlocks(ids);
    _tell();
    onNotice?.call(
      ids.length == 1
          ? 'Zeile liegt in der Ablage'
          : '${ids.length} Zeilen liegen in der Ablage',
      undoable: true,
    );
  }

  void shelveScene(String id) {
    final scene = _scenes[id];
    if (scene == null || scene.parked) return;
    if (_place != null && (_place!.id == id || sceneOf(_place!.id) == id)) {
      rest();
    }
    final name = sceneName(scene);
    editor.shelveScene(id);
    onNotice?.call('$name liegt in der Ablage', undoable: true);
  }

  void kindOfLines(BlockKind kind) {
    if (_chosen.isEmpty) return setKind(kind);
    editor.together(() {
      for (final id in subject) {
        final now = block(id);
        if (now == null || now.kind == kind) continue;
        if (now.roles.isNotEmpty) _spoke[id] = now.roles;
        editor.updateBlock(id, kind: kind, roles: _rolesFor(id, now, kind));
      }
    });
  }

  /// The chosen lines as text the editor recognizes again when pasted.
  String asText(Iterable<String> ids) {
    final out = StringBuffer();
    String? scene;
    final several = {for (final id in ids) sceneOf(id)}.length > 1;
    for (final id in ids) {
      final block = this.block(id);
      if (block == null) continue;
      if (several && block.sceneId != scene) {
        scene = block.sceneId;
        if (out.isNotEmpty) out.writeln();
        out.writeln(_headingOf(_scenes[scene]!));
      }
      out.writeln(switch (block.kind) {
        BlockKind.dialogue when block.roles.isEmpty => block.text,
        BlockKind.dialogue => '${speakers(block)}: ${block.text}',
        BlockKind.direction => '(${block.text})',
        final kind => '${kind.label.toUpperCase()}: ${block.text}',
      });
    }
    return out.toString().trimRight();
  }

  Future<void> copyLines() => _copy(subject);

  /// The whole play, for when it can no longer be saved.
  Future<void> copyAll() {
    if (_sheets.isEmpty) {
      return _copy([for (final scene in scenes) ...linesOf(scene.id)]);
    }
    final parts = [
      for (final scene in scenes)
        [
          _headingOf(scene),
          isSheet(scene.id) ? _sheetText(scene.id) : asText(linesOf(scene.id)),
        ].where((part) => part.isNotEmpty).join('\n\n'),
    ];
    return _copyText(parts.join('\n\n\n'), 'Alle Szenen kopiert');
  }

  static String _headingOf(SourceScene scene) => [
    'Szene ${scene.number}',
    if (scene.title.isNotEmpty) scene.title,
  ].join(' – ');

  Future<void> _copy(List<String> ids) async {
    if (ids.isEmpty) return;
    await _copyText(
      asText(ids),
      ids.length == 1 ? 'Zeile kopiert' : '${ids.length} Zeilen kopiert',
    );
  }

  Future<void> _copyText(String all, String done) async {
    try {
      await Clipboard.setData(ClipboardData(text: all));
      onNotice?.call(done);
    } catch (_) {
      onNotice?.call('Der Browser erlaubt das Kopieren hier nicht.');
    }
  }

  Future<void> _pasteOnPage() async {
    String? pasted;
    try {
      pasted = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (_) {
      // Not allowed: the text can be pasted into the preview instead.
    }
    if (_disposed) return;
    final last = _rows.where(canReach).lastOrNull;
    if (_head == null && subject.isEmpty && last?.kind == RowKind.sheet) {
      write(WritingDesk._placeOf(last!));
      return insertText(pasted ?? '');
    }
    final after = _head ?? subject.lastOrNull ?? _lastLine;
    final scene = after == null ? _sceneOrder.lastOrNull : sceneOf(after);
    if (scene == null) return;
    onPaste?.call(pasted ?? '', sceneId: scene, after: after);
  }

  // -------------------------------------------------------------- Scenes

  /// A new scene where the caret is: what follows belongs to it.
  void newScene() {
    final place = _place;
    final String id;
    if (place == null) {
      final head = _head;
      id = head == null
          ? editor.insertScene(after: _lastPlayed)
          : _sceneAfter(head);
    } else if (place.part == LinePart.title) {
      id = editor.insertScene(after: place.id);
    } else if (place.part == LinePart.sheet) {
      id = _splitSheet();
    } else {
      final line = text.line, atStart = text.extent == 0;
      final lines = linesOf(sceneOf(place.id)!);
      if (_command) _dropCommand();
      if (line.trim().isEmpty) {
        id = editor.together(() {
          final scene = _sceneAfter(place.id);
          editor.deleteBlocks([place.id]);
          return scene;
        });
      } else if (atStart && lines.first != place.id) {
        id = editor.splitScene(place.id);
      } else {
        id = _sceneAfter(place.id);
      }
    }
    _openNew(id);
  }

  String _sceneAfter(String blockId) {
    final scene = sceneOf(blockId)!, lines = linesOf(scene);
    final at = lines.indexOf(blockId) + 1;
    return at < lines.length
        ? editor.splitScene(lines[at])
        : editor.insertScene(after: scene);
  }

  /// The last scene that is played.
  String? get _lastPlayed {
    for (final id in _sceneOrder.reversed) {
      if (!_scenes[id]!.parked) return id;
    }
    return null;
  }

  void addScene({String? after}) =>
      _openNew(editor.insertScene(after: after ?? _lastPlayed));

  /// Backspace before a title: without one the scene joins the one before.
  void _joinScene(String id) {
    final row = PageRow(RowKind.scene, id);
    final above = _neighbour(row, -1);
    final at = _sceneOrder.indexOf(id);
    if (text.line.isNotEmpty || at == 0) {
      if (above != null) write(WritingDesk._placeOf(above));
      return;
    }
    final before = _sceneOrder[at - 1], end = linesOf(before).lastOrNull;
    if (isSheet(id) || isSheet(before)) return _joinSheet(id);
    final lines = linesOf(id);
    final scene = _scenes[id]!;
    if (_scenes[before]!.parked != scene.parked) return;
    // The page shows only the title: the rest must not go without a word.
    final planned =
        scene.summary.isNotEmpty ||
        scene.setting.isNotEmpty ||
        editor.story.isPlanned(id);
    final name = sceneName(scene);
    _leave();
    editor.together(() {
      if (lines.isNotEmpty) {
        editor.moveBlocks(lines, sceneId: before, after: end);
      }
      editor.removeScene(id);
    });
    write(
      end == null ? WritingPlace(before, LinePart.title) : WritingPlace(end),
    );
    if (planned) onNotice?.call('$name gelöscht', undoable: true);
  }

  void deleteScene(String id) {
    final heading = _scenes[id];
    if (heading == null) return;
    final inside =
        _place != null && (_place!.id == id || sceneOf(_place!.id) == id);
    if (inside) {
      _command = false;
      _leave();
      _setText('', offset: 0);
    }
    editor.removeScene(id);
    if (inside) {
      if (!touchKeyboard) page.requestFocus();
      _tell();
    }
    onNotice?.call('${sceneName(heading)} gelöscht', undoable: true);
  }

  /// „Szene 3“, or its title where it has no number.
  String sceneName(SourceScene scene) => domain.sceneName(scene);

  // ------------------------------------------------------------ Choosing

  void _choice(void Function() change, {String? show}) {
    if (_place != null) {
      _leave();
      _setText('', offset: 0);
      editor.setEditing(null);
    }
    change();
    if (!page.hasPrimaryFocus) page.requestFocus();
    if (show != null) view?.show(PageRow(RowKind.line, show));
    _tell();
  }

  void chooseOnly(String id) => _choice(() {
    _chosen
      ..clear()
      ..add(id);
    _anchor = _head = id;
  }, show: id);

  /// From the line chosen first, or the one being written, to [id].
  void chooseTo(String id) {
    if (_chosen.isNotEmpty && _head == id) return;
    final from = _anchor ?? lineId ?? id;
    _choice(() {
      _anchor = _sceneOf.containsKey(from) ? from : id;
      _head = id;
      _chosen
        ..clear()
        ..addAll(_range(_anchor!, id));
    });
  }

  void toggleChoice(String id) {
    final from = lineId;
    _choice(() {
      if (from != null) _chosen.add(from);
      if (!_chosen.remove(id)) _chosen.add(id);
      _anchor = _head = id;
    });
  }

  void chooseScene(String sceneId) {
    final lines = linesOf(sceneId);
    if (lines.isEmpty) return;
    _choice(() {
      _chosen
        ..clear()
        ..addAll(lines);
      _anchor = lines.first;
      _head = lines.last;
    });
  }

  void _chooseAll() => _choice(() {
    final all = [
      for (final row in _rows)
        if (row.kind == RowKind.line) row.id,
    ];
    if (all.isEmpty) return;
    _chosen.addAll(all);
    _anchor = all.first;
    _head = all.last;
  });

  void clearChoice({bool notify = true}) {
    if (_chosen.isEmpty) return;
    _chosen.clear();
    _anchor = _head = null;
    if (notify) _tell();
  }

  Iterable<String> _range(String from, String to) {
    final a = _index[PageRow(RowKind.line, from)]!;
    final b = _index[PageRow(RowKind.line, to)]!;
    return [
      for (var i = math.min(a, b); i <= math.max(a, b); i++)
        if (_rows[i].kind == RowKind.line) _rows[i].id,
    ];
  }

  String? _nextLine(String from, int step) {
    for (
      var i = _index[PageRow(RowKind.line, from)]! + step;
      i >= 0 && i < _rows.length;
      i += step
    ) {
      if (_rows[i].kind == RowKind.line) return _rows[i].id;
    }
    return null;
  }

  /// Extends the choice by one line.
  bool _chooseFrom(int step) {
    final from = _head ?? lineId;
    if (from == null) return false;
    final next = _nextLine(from, step);
    if (next == null) return true;
    chooseTo(next);
    view?.show(PageRow(RowKind.line, next));
    return true;
  }

  void _chooseNext(int step) {
    final from = _head;
    final next = from == null
        ? (step > 0
              ? _rows.where((r) => r.kind == RowKind.line).firstOrNull?.id
              : _lastLine)
        : _nextLine(from, step);
    if (next != null) chooseOnly(next);
  }
}
