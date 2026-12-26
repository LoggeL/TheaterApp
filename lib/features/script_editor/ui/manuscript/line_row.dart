import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../domain/script_source.dart';
import '../desk/line_text.dart' show PaintedText;
import '../desk/writing_desk.dart';
import '../line_look.dart';
import '../workspace/page_count.dart';
import 'conflict_card.dart';
import 'page_marks.dart';
import 'row_marks.dart';
import 'row_pointer.dart';
import 'writing_field.dart';

/// All about a line that is not its own text. Every line looks it up when
/// something on the page changes, and builds only when it is different.
typedef _State = ({
  LinePart? writing,
  bool chosen,
  String speakers,
  String presence,
  int notes,
  int remarks,
  bool conflict,
  int found,
});

/// One line of the script: name and text, a direction or a cue.
class LineRow extends StatefulWidget {
  const LineRow({
    super.key,
    required this.desk,
    required this.pointer,
    required this.id,
    this.pages,
  });
  final WritingDesk desk;
  final RowPointer pointer;
  final String id;

  /// Shows where pages of paper begin within the text.
  final PageCount? pages;

  @override
  State<LineRow> createState() => _LineRowState();
}

class _LineRowState extends State<LineRow> with AutomaticKeepAliveClientMixin {
  final _text = GlobalKey();
  late final Listenable _page;
  late final ValueListenable<SourceBlock?> _line = _desk.editor.block(
    widget.id,
  );
  late SourceBlock? _block = _line.value;
  late _State _state = _look();

  WritingDesk get _desk => widget.desk;

  /// The line keeps its field while it is scrolled out of sight.
  @override
  bool get wantKeepAlive => _state.writing != null;

  @override
  void initState() {
    super.initState();
    _line.addListener(_lineChanged);
    _page = Listenable.merge([_desk, _desk.headings, _desk.find, _desk.editor])
      ..addListener(_pageChanged);
  }

  @override
  void dispose() {
    _line.removeListener(_lineChanged);
    _page.removeListener(_pageChanged);
    super.dispose();
  }

  _State _look() {
    final id = widget.id, place = _desk.place, find = _desk.find;
    final hits = find.on(id);
    return (
      writing: place?.id == id && place!.part != LinePart.title && !_desk.adrift
          ? place.part
          : null,
      chosen: _desk.isChosen(id),
      speakers: _block == null ? '' : _desk.speakers(_block!),
      presence: _desk.editor.others
          .where((other) => other.blockId == id)
          .map((other) => other.name)
          .join(', '),
      notes: _desk.notesOn(id),
      remarks: _desk.remarksOn(id),
      conflict: _desk.editor.conflicts.any((c) => c.id == id),
      found: hits.isEmpty
          ? 0
          : Object.hash(
              Object.hashAll(hits.map((h) => Object.hash(h.start, h.end))),
              find.hit?.blockId == id ? find.hit!.start : -1,
            ),
    );
  }

  void _pageChanged() {
    final now = _look();
    if (now == _state) return;
    setState(() => _state = now);
    updateKeepAlive();
  }

  void _lineChanged() {
    final before = _block, now = _line.value;
    _block = now;
    if (now == null) return; // The row goes in a moment.
    final sameButText =
        before != null &&
        before.kind == now.kind &&
        before.microphone == now.microphone &&
        listEquals(before.roles, now.roles);
    // The field shows what is typed by itself.
    if (sameButText && _state.writing == LinePart.text) return;
    setState(() => _state = _look());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final block = _block;
    if (block == null) return const SizedBox.shrink();
    final look = ManuscriptStyle.of(context), metrics = look.metrics;
    final Widget line = metrics.stacked
        ? _stacked(look, block)
        : _beside(look, block);
    final row = RowPointerRegion(
      pointer: widget.pointer,
      row: PageRow(RowKind.line, block.id),
      textKey: _text,
      child: DecoratedBox(
        decoration: BoxDecoration(color: _state.chosen ? look.chosen : null),
        child: line,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // While it is written the field speaks for itself.
        if (_state.writing != null)
          row
        else
          Semantics(
            container: true,
            label: _spoken(block),
            selected: _state.chosen ? true : null,
            onTap: () => _desk.write(WritingPlace(block.id)),
            onTapHint: 'Zeile schreiben',
            onLongPress: () => _desk.toggleChoice(block.id),
            onLongPressHint: 'Zeile auswählen',
            excludeSemantics: true,
            child: row,
          ),
        if (_state.conflict) ConflictCard(desk: _desk, id: block.id),
      ],
    );
  }

  String _spoken(SourceBlock block) => [
    if (block.kind != BlockKind.dialogue)
      block.kind.label
    else if (block.roles.isEmpty)
      'Rolle fehlt'
    else
      _state.speakers,
    if (block.microphone.isNotEmpty) 'Mikro ${block.microphone}',
    block.text.isEmpty ? 'leere Zeile' : block.text,
    ...marksSpoken(notes: _state.notes, remarks: _state.remarks),
    if (_state.presence.isNotEmpty) '${_state.presence} schreibt hier',
  ].join(': ');

  // ------------------------------------------------------------- Layout

  /// Names in a column of their own, the text beside it.
  Widget _beside(ManuscriptLook look, SourceBlock block) {
    final metrics = look.metrics, kind = block.kind;
    final style = look.style(LinePart.text, kind);
    final shift = look.baselineShift(look.name, style);
    final Widget row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: metrics.margin),
        SizedBox(
          width: metrics.nameWidth,
          child: Padding(
            padding: EdgeInsets.only(top: shift),
            child: _head(look, block),
          ),
        ),
        SizedBox(width: metrics.gap),
        SizedBox(width: metrics.textWidth, child: _body(look, block)),
        SizedBox(
          width: metrics.margin,
          child: RowMarks(
            desk: _desk,
            notes: _state.notes,
            remarks: _state.remarks,
            presence: _state.presence,
            height: look.lineHeight(style),
          ),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.symmetric(vertical: kind.isCue ? 3 : 5),
      child: kind.isCue ? _band(look, kind, row, padding: 5) : row,
    );
  }

  /// The name above the text: on phones and in large type.
  Widget _stacked(ManuscriptLook look, SourceBlock block) {
    final metrics = look.metrics, kind = block.kind;
    final marks = RowMarks(
      desk: _desk,
      notes: _state.notes,
      remarks: _state.remarks,
      presence: _state.presence,
      wide: true,
    );
    final marked =
        _state.notes > 0 || _state.remarks > 0 || _state.presence.isNotEmpty;
    final body = SizedBox(
      width: look.widthOf(LinePart.text, kind),
      child: _body(look, block),
    );
    if (kind.isCue) {
      final style = look.cue, tint = look.tint(kind);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: _band(
          look,
          kind,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (marked)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: metrics.margin),
                  child: marks,
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: metrics.margin),
                  SizedBox(
                    width: ManuscriptLook.cueIndent,
                    height: look.lineHeight(style),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Icon(kind.icon, size: 18, color: tint.foreground),
                    ),
                  ),
                  body,
                ],
              ),
            ],
          ),
          padding: 10,
        ),
      );
    }
    final spoken = kind == BlockKind.dialogue;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        metrics.margin,
        spoken ? 8 : 10,
        metrics.margin,
        spoken ? 6 : 10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (spoken && _state.writing == LinePart.role)
            _head(look, block)
          else if (spoken)
            Row(
              children: [
                Flexible(child: _head(look, block)),
                if (marked) ...[
                  const SizedBox(width: StageSpace.s),
                  Flexible(child: marks),
                ],
              ],
            )
          else if (marked)
            marks,
          body,
        ],
      ),
    );
  }

  /// The coloured strip of a cue.
  Widget _band(
    ManuscriptLook look,
    BlockKind kind,
    Widget child, {
    required double padding,
  }) {
    final metrics = look.metrics;
    final out = metrics.stacked ? StageSpace.s : StageSpace.m;
    return Stack(
      children: [
        Positioned.fill(
          left: metrics.margin - out,
          right: metrics.margin - out,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: look.tint(kind).fill,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox(
                width: 3,
                height: double.infinity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: kind.color,
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(6),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(vertical: padding),
          child: child,
        ),
      ],
    );
  }

  /// Who speaks, or what kind of cue it is.
  Widget _head(ManuscriptLook look, SourceBlock block) {
    final kind = block.kind;
    if (kind == BlockKind.direction) return const SizedBox.shrink();
    if (kind.isCue) {
      final tone = look.tint(kind).foreground;
      return Row(
        children: [
          Icon(kind.icon, size: 16, color: tone),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              kind.label,
              style: look.name.copyWith(color: tone),
              textScaler: look.scaler,
            ),
          ),
        ],
      );
    }
    final writing = _state.writing;
    if (writing == LinePart.role) {
      return WritingSpot(
        desk: _desk,
        part: LinePart.role,
        kind: kind,
        hint: 'Rolle',
      );
    }
    final missing = block.roles.isEmpty;
    final microphone = block.microphone.trim();
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: PointerClaim(
        pointer: widget.pointer,
        onTap: () => _desk.writeSpeaker(block.id),
        child: Tooltip(
          message: 'Rolle ändern (Alt+Enter)',
          excludeFromSemantics: true,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: missing ? 'Rolle fehlt' : _state.speakers,
                  style: missing
                      ? TextStyle(
                          fontWeight: FontWeight.w500,
                          fontStyle: FontStyle.italic,
                          letterSpacing: 0,
                          color: StageTheme.amberTone.of(look.brightness),
                        )
                      : writing == null
                      ? null
                      : TextStyle(color: look.scheme.primary),
                ),
                if (microphone.isNotEmpty)
                  TextSpan(
                    text: look.metrics.stacked
                        ? '   ${_channel(microphone)}'
                        : '\n${_channel(microphone)}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0,
                      color: look.tint(BlockKind.microphone).foreground,
                    ),
                  ),
              ],
            ),
            style: look.name,
            textScaler: look.scaler,
          ),
        ),
      ),
    );
  }

  static String _channel(String value) =>
      value.toLowerCase().startsWith('mikro') ? value : 'Mikro $value';

  Widget _body(ManuscriptLook look, SourceBlock block) =>
      switch (widget.pages) {
        null => _words(look, block),
        final pages => PageMarksInside(
          pages: pages,
          row: PageRow(RowKind.line, block.id),
          laid: () {
            final text = _desk.block(block.id)?.text;
            return text == null
                ? null
                : PaintedText(look.lay(text, LinePart.text, block.kind));
          },
          textStart: look.startOf(LinePart.text, block.kind),
          child: _words(look, block),
        ),
      };

  Widget _words(ManuscriptLook look, SourceBlock block) {
    final kind = block.kind;
    if (_state.writing == LinePart.text) {
      return KeyedSubtree(
        key: _text,
        child: WritingSpot(
          desk: _desk,
          part: LinePart.text,
          kind: kind,
          hint: switch (kind) {
            BlockKind.dialogue => 'Text, oder / für Regie, Cue und Szene',
            BlockKind.direction => 'Regieanweisung',
            _ => kind.hint,
          },
        ),
      );
    }
    final style = look.style(LinePart.text, kind);
    if (block.text.isEmpty) {
      return RestingText(
        'Leere Zeile',
        key: _text,
        style: style.copyWith(color: look.scheme.onSurfaceVariant),
      );
    }
    final find = _desk.find;
    final hit = find.hit;
    return MouseRegion(
      cursor: SystemMouseCursors.text,
      child: RestingText(
        block.text,
        key: _text,
        style: style,
        marks: _state.found == 0
            ? const []
            : [for (final h in find.on(block.id)) (start: h.start, end: h.end)],
        marked: hit?.blockId == block.id
            ? (start: hit!.start, end: hit.end)
            : null,
      ),
    );
  }
}
