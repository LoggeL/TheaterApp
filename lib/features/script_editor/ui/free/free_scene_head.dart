import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../desk/writing_desk.dart';
import '../line_look.dart';
import '../manuscript/row_pointer.dart';
import 'free_choice.dart';

/// The first line of a scene: its number, what is marked at it, and how it is
/// written. Where a page written freely has no title, one can be given to it
/// here.
class FreeSceneHead extends StatelessWidget {
  const FreeSceneHead({
    super.key,
    required this.desk,
    required this.pointer,
    required this.id,
    required this.number,
    this.untitled = false,
    this.choice = false,
    this.written = false,
    this.marks,
    this.alone = false,
    required this.place,
  });
  final WritingDesk desk;
  final RowPointer pointer;

  /// Of the scene.
  final String id;
  final String number;

  /// Nothing else says the number, as it does at rest.
  final bool alone;

  /// Stands in for a title, which the page does without.
  final bool untitled;

  /// It can be chosen whether the scene is written freely.
  final bool choice;

  /// There is a free text to put in order.
  final bool written;
  final Widget? marks;
  final FreeHeadPlace place;

  @override
  Widget build(BuildContext context) {
    final look = ManuscriptStyle.of(context), margin = look.metrics.margin;
    final choices = FreeChoice(
      desk: desk,
      pointer: pointer,
      id: id,
      written: written,
    );
    final line = Row(
      children: [
        Flexible(
          child: ExcludeSemantics(
            excluding: !alone,
            child: Text(
              number.toUpperCase(),
              style: look.number,
              textScaler: look.scaler,
            ),
          ),
        ),
        if (untitled) TitleOffer(desk: desk, pointer: pointer, id: id),
        if (marks case final marks?)
          Flexible(
            child: ExcludeSemantics(excluding: !alone, child: marks),
          ),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        margin,
        place.top,
        // The last word ends where the text does.
        margin - (choice ? FreeChoice.side : 0),
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (choice && place.over)
            Align(alignment: AlignmentDirectional.centerEnd, child: choices),
          SizedBox(
            height: place.height,
            child: choice && !place.over
                ? Row(
                    children: [
                      Expanded(child: line),
                      choices,
                    ],
                  )
                : line,
          ),
        ],
      ),
    );
  }
}

/// Where the head of a scene stands in its row. A finger needs more room than
/// the line takes; the title below stands as close as ever.
class FreeHeadPlace {
  factory FreeHeadPlace.of(
    ManuscriptLook look,
    String number, {
    required bool untitled,
    required bool choice,
    required bool written,
  }) {
    final line = look.lineHeight(look.number);
    final height = math.max(FreeChoice.height, line);
    final over =
        choice &&
        _widthOf(look, '${number.toUpperCase()}${untitled ? '   Titel' : ''}') +
                StageSpace.xl +
                FreeChoice.widthOf(look, written: written) >
            look.metrics.pageWidth;
    final top = _above + (line - height) / 2;
    final before = over ? height : 0.0;
    return FreeHeadPlace._(
      top: top,
      height: height,
      over: over,
      below: untitled
          ? before + top + height
          : before + _above + line + StageSpace.xs,
    );
  }
  const FreeHeadPlace._({
    required this.top,
    required this.height,
    required this.over,
    required this.below,
  });

  static const _above = 36.0;

  /// Where the handle of a scene without a title stands beside its number.
  static const handle = 21.0;

  final double top, height;

  /// In large type the choice stands above the number.
  final bool over;

  /// Where the title begins, or the text without one.
  final double below;

  static double _widthOf(ManuscriptLook look, String text) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: look.number),
      textDirection: TextDirection.ltr,
      textScaler: look.scaler,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}

/// In place of a title that a page written freely does not need: it can have
/// one.
class TitleOffer extends StatelessWidget {
  const TitleOffer({
    super.key,
    required this.desk,
    required this.pointer,
    required this.id,
  });
  final WritingDesk desk;
  final RowPointer pointer;

  /// Of the scene.
  final String id;

  @override
  Widget build(BuildContext context) {
    final look = ManuscriptStyle.of(context);
    return Listener(
      onPointerDown: pointer.claim,
      child: Semantics(
        container: true,
        button: true,
        label: 'Titel schreiben',
        excludeSemantics: true,
        onTap: _write,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: StageRadius.controlAll,
            onTap: _write,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: FreeChoice.height,
                minHeight: FreeChoice.height,
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
                  child: Text(
                    'Titel',
                    maxLines: 1,
                    style: look.number.copyWith(
                      fontSize: 13,
                      letterSpacing: 0,
                      fontWeight: FontWeight.w400,
                    ),
                    textScaler: look.scaler,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _write() => desk.write(WritingPlace(id, LinePart.title));
}
