import 'package:pdf/pdf.dart';

import '../../../domain/planning/page_format.dart';
import '../../../domain/planning/page_layout.dart';
import '../../../domain/planning/page_type.dart';
import 'typesetter.dart';

/// Draws the lines of a [ScriptPages] in the typefaces every PDF program has.
/// Nothing is measured again: each stretch of text begins where the pages say,
/// so that the paper shows the very lines and pages the script was counted in.
class ManuscriptType {
  ManuscriptType(this._document, this._format, this._others);
  final PdfDocument _document;
  final PageFormat _format;

  /// For the signs those typefaces lack.
  final Typesetter _others;

  late final _type = PageType.of(_format.font);
  final _fonts = <PageFace, PdfFont>{};

  PdfFont _font(PageFace face) =>
      _fonts[face] ??= switch ((_format.font, face)) {
        (PageFont.sans, PageFace.regular) => PdfFont.helvetica(_document),
        (PageFont.sans, PageFace.bold) => PdfFont.helveticaBold(_document),
        (PageFont.sans, PageFace.italic) => PdfFont.helveticaOblique(_document),
        (PageFont.serif, PageFace.regular) => PdfFont.times(_document),
        (PageFont.serif, PageFace.bold) => PdfFont.timesBold(_document),
        (PageFont.serif, PageFace.italic) => PdfFont.timesItalic(_document),
        (PageFont.mono, PageFace.regular) => PdfFont.courier(_document),
        (PageFont.mono, PageFace.bold) => PdfFont.courierBold(_document),
        (PageFont.mono, PageFace.italic) => PdfFont.courierOblique(_document),
      };

  static Face _faceOf(PageFace face) => switch (face) {
    PageFace.regular => Face.regular,
    PageFace.bold => Face.bold,
    PageFace.italic => Face.italic,
  };

  /// Draws [line] with its letters standing on [y], beginning at [x].
  void draw(
    PdfGraphics canvas,
    SetLine line,
    double x,
    double y,
    PdfColor Function(PageFace face) color,
  ) {
    for (final run in line.runs) {
      canvas.setFillColor(color(run.face));
      x = _draw(canvas, printable(run.text), run.face, x, y);
    }
  }

  double _draw(
    PdfGraphics canvas,
    String text,
    PageFace face,
    double x,
    double y,
  ) {
    final font = _font(face), size = _format.size;
    final codes = <int>[];
    var start = x;
    void flush() {
      if (codes.isNotEmpty) {
        canvas.drawString(font, size, String.fromCharCodes(codes), start, y);
        codes.clear();
      }
      start = x;
    }

    for (final rune in text.runes) {
      final width = _type.widthOf(rune, face) * size / PageType.perEm;
      if (PageType.winAnsi(rune) case final code?) {
        codes.add(code);
        x += width;
        // The package knows a few signs, » and « among them, as narrower than
        // they are; what follows begins where it should all the same.
        final known = font.glyphMetrics(code).advanceWidth * size;
        if ((known - width).abs() > .05) flush();
      } else {
        flush();
        _drawOther(canvas, rune, face, x, y, width);
        start = x += width;
      }
    }
    flush();
    return x;
  }

  /// One sign of another typeface in the room the line has for it.
  void _drawOther(
    PdfGraphics canvas,
    int rune,
    PageFace face,
    double x,
    double y,
    double width,
  ) {
    final found = _others.signFor(rune, _faceOf(face), box: width > 0);
    if (found == null) return;
    final (font, sign) = found;
    final own = font.stringMetrics(sign).advanceWidth * _format.size;
    if (own <= width || width == 0) {
      final free = width == 0 ? 0 : (width - own) / 2;
      canvas.drawString(font, _format.size, sign, x + free, y);
      return;
    }
    canvas.saveContext();
    canvas.drawString(font, _format.size, sign, x, y, scale: width / own);
    canvas.restoreContext();
  }
}
