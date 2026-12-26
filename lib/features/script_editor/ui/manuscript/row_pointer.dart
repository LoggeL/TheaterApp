import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../desk/writing_desk.dart';
import '../line_look.dart';
import 'manuscript_list.dart';

/// Mouse and touch on the page. A press puts the caret where it lands, in the
/// text at rest as in a field; dragging selects within the line and, once it
/// leaves the line, whole lines.
class RowPointer {
  RowPointer(this.desk, this.list) : edge = EdgeScroll(list);
  final WritingDesk desk;
  final ManuscriptListController list;
  final EdgeScroll edge;

  /// The press belongs to a button within the row.
  int? _claimed;

  PageRow? _from;
  int _base = 0;

  /// The press began on a line at rest; in the line being written the field
  /// selects by itself.
  bool _selecting = false;
  bool _choosing = false;

  DateTime _lastPress = DateTime(0);
  Offset _lastPlace = Offset.zero;
  int _presses = 0;
  Timer? _word;

  void claim(PointerDownEvent event) => _claimed = event.pointer;

  void dispose() {
    _word?.cancel();
    edge.stop();
  }

  /// Beside the number of a scene without a title its page begins.
  WritingPlace? _placeIn(PageRow row) => switch (row.kind) {
    RowKind.line => WritingPlace(row.id),
    RowKind.scene when !desk.canReach(row) && desk.place?.row != row =>
      WritingPlace(row.id, LinePart.sheet),
    RowKind.scene => WritingPlace(row.id, LinePart.title),
    RowKind.sheet => WritingPlace(row.id, LinePart.sheet),
    _ => null,
  };

  String _text(WritingPlace place) => desk.textOf(place) ?? '';

  /// The character at [global] in the text of [place].
  int _offset(WritingPlace place, GlobalKey textKey, Offset global) {
    final text = _text(place);
    final box = textKey.currentContext?.findRenderObject();
    final view = desk.view;
    if (box is! RenderBox || !box.hasSize || view == null) return text.length;
    final laid = view.laid(
      place,
      text,
      place.part == LinePart.text ? desk.block(place.id)?.kind : null,
    );
    final at = laid.at(box.globalToLocal(global)).offset;
    laid.dispose();
    return at;
  }

  void down(PageRow row, GlobalKey textKey, PointerDownEvent event) {
    if (event.pointer == _claimed || event.buttons != kPrimaryButton) return;
    final place = _placeIn(row);
    if (place == null) return;
    final keys = HardwareKeyboard.instance;
    _from = row;
    _selecting = _choosing = false;
    final own =
        desk.place == place &&
        textKey.currentContext?.findRenderObject() is RenderBox &&
        _inside(textKey, event.position);
    if (row.kind == RowKind.line && !own) {
      if (keys.isShiftPressed) return desk.chooseTo(row.id);
      if (appleKeys ? keys.isMetaPressed : keys.isControlPressed) {
        return desk.toggleChoice(row.id);
      }
    }
    final now = DateTime.now();
    final again =
        now.difference(_lastPress) < kDoubleTapTimeout &&
        (event.position - _lastPlace).distance < kDoubleTapSlop / 4;
    _presses = again ? _presses + 1 : 1;
    _lastPress = now;
    _lastPlace = event.position;
    final beside = place.row != row;
    final at = beside ? 0 : _offset(place, textKey, event.position);
    if (!own) {
      _selecting = !beside;
      _base = at;
      desk.write(place, offset: at, show: false);
    }
    if (_presses > 1) _selectWord(place, at, all: _presses > 2);
  }

  /// Puts the caret where [global] is in what the press began in, and scrolls
  /// on while that is beyond the edge of the page.
  void _selectIn(WritingPlace place, GlobalKey textKey, Offset global) {
    void select() {
      if (desk.place != place) return edge.stop();
      desk.select(_base, _offset(place, textKey, global));
    }

    select();
    if (place.part != LinePart.sheet) return;
    edge
      ..onScroll = select
      ..follow(list.toView(global).dy);
  }

  static bool _inside(GlobalKey key, Offset global) {
    final box = key.currentContext!.findRenderObject()! as RenderBox;
    return box.size.contains(box.globalToLocal(global));
  }

  /// The first press fell on resting text, so the field never saw a double
  /// one. It takes its turn first.
  void _selectWord(WritingPlace place, int at, {required bool all}) {
    _word?.cancel();
    _word = Timer(Duration.zero, () {
      if (desk.place != place) return;
      final text = _text(place), view = desk.view;
      if (view == null || text.isEmpty) return;
      var (from, to) = (0, text.length);
      if (all && place.part == LinePart.sheet) {
        // A paragraph, as everywhere where there are many.
        from = at == 0 ? 0 : text.lastIndexOf('\n', at - 1) + 1;
        to = text.indexOf('\n', at);
        if (to < 0) to = text.length;
      } else if (!all) {
        final painter = view.lay(text, place.part, null);
        final word = painter.getWordBoundary(TextPosition(offset: at));
        painter.dispose();
        (from, to) = (word.start, word.end);
      }
      desk.select(from, to);
    });
  }

  void move(GlobalKey textKey, PointerMoveEvent event) {
    final from = _from;
    if (from == null || event.buttons != kPrimaryButton) return;
    if (from.kind == RowKind.line) {
      final y = list.toView(event.position).dy;
      final over = list.at(y);
      if (over != null &&
          over.kind == RowKind.line &&
          (over != from || _choosing)) {
        _choosing = true;
        desk.chooseTo(over.id);
        edge.follow(y);
        return;
      }
    }
    if (!_selecting || _choosing) return;
    final place = _placeIn(from)!;
    if (desk.place != place) return;
    _selectIn(place, textKey, event.position);
  }

  void up() {
    _from = null;
    _selecting = _choosing = false;
    edge
      ..stop()
      ..onScroll = null;
  }

  void tap(PageRow row, GlobalKey textKey, Offset global) {
    final place = _placeIn(row);
    if (place == null) return;
    if (desk.chosen.isNotEmpty && row.kind == RowKind.line) {
      HapticFeedback.selectionClick();
      return desk.toggleChoice(row.id);
    }
    final beside = place.row != row;
    desk.write(place, offset: beside ? 0 : _offset(place, textKey, global));
  }

  void hold(PageRow row, GlobalKey textKey, Offset global) {
    if (row.kind == RowKind.sheet) {
      // As in a field: the word under the finger.
      final place = _placeIn(row)!, at = _offset(place, textKey, global);
      HapticFeedback.selectionClick();
      desk.write(place, offset: at);
      return _selectWord(place, at, all: false);
    }
    if (row.kind != RowKind.line) return;
    HapticFeedback.mediumImpact();
    desk.toggleChoice(row.id);
  }
}

/// Scrolls the page while something is dragged to its upper or lower edge.
class EdgeScroll {
  EdgeScroll(this.list);
  final ManuscriptListController list;
  static const _zone = 48.0;
  Timer? _timer;
  double _speed = 0;

  /// Called after each step.
  VoidCallback? onScroll;

  void follow(double y) {
    final below = y - (list.height - _zone);
    final above = _zone - y;
    _speed = below > 0
        ? (below / 4).clamp(1.0, 18.0)
        : above > 0
        ? -(above / 4).clamp(1.0, 18.0)
        : 0;
    if (_speed == 0) return stop();
    _timer ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      list.scrollBy(_speed);
      onScroll?.call();
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}

/// Listens on a whole row for a [RowPointer].
class RowPointerRegion extends StatelessWidget {
  const RowPointerRegion({
    super.key,
    required this.pointer,
    required this.row,
    required this.textKey,
    required this.child,
  });
  final RowPointer pointer;
  final PageRow row;
  final GlobalKey textKey;
  final Widget child;

  static const _fingers = {
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
  };

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (event) {
      if (event.kind == PointerDeviceKind.mouse) {
        pointer.down(row, textKey, event);
      }
    },
    onPointerMove: (event) {
      if (event.kind == PointerDeviceKind.mouse) pointer.move(textKey, event);
    },
    onPointerUp: (_) => pointer.up(),
    onPointerCancel: (_) => pointer.up(),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      supportedDevices: _fingers,
      excludeFromSemantics: true,
      onTapUp: (details) => pointer.tap(row, textKey, details.globalPosition),
      onLongPressStart: (details) =>
          pointer.hold(row, textKey, details.globalPosition),
      child: child,
    ),
  );
}

/// A part of a row that is pressed for itself.
class PointerClaim extends StatelessWidget {
  const PointerClaim({
    super.key,
    required this.pointer,
    required this.onTap,
    required this.child,
  });
  final RowPointer pointer;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: pointer.claim,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: child,
    ),
  );
}
