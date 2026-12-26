import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../desk/writing_desk.dart';
import '../line_look.dart';
import '../manuscript/row_pointer.dart';

/// Whether a scene is written freely or in lines, as two quiet words in its
/// head. Of a free text, lines have to be made first: that is something to do
/// rather than to choose, and is called so.
class FreeChoice extends StatelessWidget {
  const FreeChoice({
    super.key,
    required this.desk,
    required this.pointer,
    required this.id,
    this.written = false,
  });
  final WritingDesk desk;
  final RowPointer pointer;

  /// Of the scene.
  final String id;

  /// It has a free text of its own.
  final bool written;

  static const _freely = 'Frei';
  static String _inLines(bool written) => written ? 'Gliedern' : 'Gegliedert';

  /// Beside each of the words.
  static const side = StageSpace.s;

  /// How high one of the words can be hit.
  static const height = 44.0;

  static TextStyle _style(ManuscriptLook look, {required bool chosen}) =>
      look.number.copyWith(
        fontSize: 13,
        letterSpacing: 0,
        fontWeight: chosen ? FontWeight.w700 : FontWeight.w400,
        color: chosen ? look.scheme.onSurface : look.scheme.onSurfaceVariant,
      );

  /// The room it needs beside the number of the scene.
  static double widthOf(ManuscriptLook look, {required bool written}) {
    var width = 0.0;
    for (final word in [_freely, _inLines(written)]) {
      final painter = TextPainter(
        text: TextSpan(text: word, style: _style(look, chosen: true)),
        textDirection: TextDirection.ltr,
        textScaler: look.scaler,
      )..layout();
      width += (painter.width + 2 * side).clamp(height, double.infinity);
      painter.dispose();
    }
    return width.ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final look = ManuscriptStyle.of(context);
    final free = desk.isSheet(id);
    Widget word(String word, String more, bool chosen, VoidCallback choose) =>
        Semantics(
          container: true,
          button: true,
          selected: written && !chosen ? null : chosen,
          inMutuallyExclusiveGroup: written ? null : true,
          child: Tooltip(
            message: more,
            excludeFromSemantics: true,
            waitDuration: const Duration(milliseconds: 600),
            child: InkWell(
              borderRadius: StageRadius.controlAll,
              onTap: chosen ? null : choose,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: height,
                  minHeight: height,
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: side),
                    child: Text(
                      word,
                      maxLines: 1,
                      style: _style(look, chosen: chosen),
                      textScaler: look.scaler,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    // The press is not meant for the title below.
    return Listener(
      onPointerDown: pointer.claim,
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            word(
              _freely,
              'Einfach schreiben, wie auf Papier',
              free,
              () => desk.writeFreely(id),
            ),
            word(
              _inLines(written),
              written
                  ? 'Zeilen daraus machen, mit Rollen und Regie'
                  : 'In Zeilen, mit Rollen und Regie',
              !free,
              () => desk.writeInLines(context, id),
            ),
          ],
        ),
      ),
    );
  }
}
