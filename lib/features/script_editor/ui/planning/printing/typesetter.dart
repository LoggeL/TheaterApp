import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// The faces a script is set in.
class PrintFonts {
  PrintFonts._(this.regular, this.bold, this.italic, this.symbols);
  final pw.Font regular, bold, italic;

  /// For the rare sign Roboto lacks; null when [text] has none.
  final pw.Font? symbols;

  static Future<PrintFonts> forText(Iterable<String> text) async {
    Future<ByteData> load(String name) =>
        rootBundle.load('assets/fonts/$name.ttf');
    final roboto = await load('roboto/Roboto-Regular');
    final known = TtfParser(roboto).charToGlyphIndexMap;
    final complete = text.every(
      (t) => printable(t).runes.every((r) => r <= 0x20 || known.containsKey(r)),
    );
    return PrintFonts._(
      pw.Font.ttf(roboto),
      pw.Font.ttf(await load('roboto/Roboto-Bold')),
      pw.Font.ttf(await load('roboto/Roboto-Italic')),
      complete ? null : pw.Font.ttf(await load('DejaVuSans')),
    );
  }
}

/// Letters by the mark that may follow them on its own: diaeresis, acute,
/// grave, circumflex, cedilla and tilde.
const _composed = {
  0x308: ('aouAOUeiEI', 'äöüÄÖÜëïËÏ'),
  0x301: ('aeiouAEIOU', 'áéíóúÁÉÍÓÚ'),
  0x300: ('aeiouAEIOU', 'àèìòùÀÈÌÒÙ'),
  0x302: ('aeiouAEIOU', 'âêîôûÂÊÎÔÛ'),
  0x327: ('cC', 'çÇ'),
  0x303: ('nNaoAO', 'ñÑãõÃÕ'),
};
final _split = RegExp(r'([a-zA-Z])([\u0300-\u0327])');
final _unseen = RegExp(r'[\u00ad\u200b-\u200d\u2060\ufe00-\ufe0f\ufeff]');

/// [text] without signs that only steer a screen, and with umlauts in one
/// piece: text copied from a Mac may bring the dots separately, and a PDF
/// would set them beside the letter.
String printable(String text) => text
    .replaceAllMapped(_split, (m) {
      final (letters, whole) = _composed[m[2]!.codeUnitAt(0)] ?? ('', '');
      final at = letters.indexOf(m[1]!);
      return at < 0 ? m[0]! : whole[at];
    })
    .replaceAll(_unseen, '')
    .replaceAll('\r\n', '\n')
    .replaceAll('\t', ' ');

enum Face { regular, bold, italic }

/// A stretch of text in one style.
class Run {
  const Run(
    this.text, {
    this.face = Face.regular,
    this.size = 11,
    this.color = PdfColors.black,
  });
  final String text;
  final Face face;
  final double size;
  final PdfColor color;

  Run _with(String text) => Run(text, face: face, size: size, color: color);
}

typedef Line = List<Run>;

/// A column of set lines; [lead] is the size its first line keeps the
/// baseline of, for smaller type beside larger.
class Column {
  const Column(this.lines, {required this.width, this.lead});
  final List<Line> lines;
  final double width;
  final double? lead;
}

class _Word {
  final parts = <Run>[];
  double width = 0;

  /// The space before it, which goes away at the beginning of a line.
  double gap = 0;
}

/// Breaks text into lines itself, so that a page can end after any of them
/// but the first and the last.
class Typesetter {
  Typesetter(this.fonts, pw.Document document)
    : _context = pw.Context(document: document.document);
  final PrintFonts fonts;
  final pw.Context _context;
  final _widths = <(Face, String), double>{};

  /// Height of a line.
  static const leading = 15.0;
  static const _ascent = .927;

  late final _pdfFonts = {
    Face.regular: fonts.regular.getFont(_context),
    Face.bold: fonts.bold.getFont(_context),
    Face.italic: fonts.italic.getFont(_context),
  };
  late final _symbols = fonts.symbols?.getFont(_context);

  pw.Font _font(Face face) => switch (face) {
    Face.regular => fonts.regular,
    Face.bold => fonts.bold,
    Face.italic => fonts.italic,
  };

  bool _known(Face face, int rune) =>
      _pdfFonts[face]!.isRuneSupported(rune) ||
      (_symbols?.isRuneSupported(rune) ?? false);

  double widthOf(String text, Face face, double size) =>
      size *
      (_widths[(face, text)] ??= () {
        final font = _pdfFonts[face]!;
        if (text.runes.every(font.isRuneSupported)) {
          return font.stringMetrics(text).advanceWidth;
        }
        var width = 0.0;
        for (final rune in text.runes) {
          final of = font.isRuneSupported(rune) ? font : _symbols ?? font;
          width += of.stringMetrics(String.fromCharCode(rune)).advanceWidth;
        }
        return width;
      }());

  /// Signs no font has show as an empty box.
  String _drawable(String text, Face face) =>
      text.runes.every((r) => r <= 0x20 || _known(face, r))
      ? text
      : String.fromCharCodes([
          for (final r in text.runes)
            if (r <= 0x20 || _known(face, r))
              r
            else if (_known(face, 0x25a1))
              0x25a1
            else
              0x3f,
        ]);

  static final _space = RegExp(r'[ \u2002-\u200a\u3000]+');
  static final _afterHyphen = RegExp(
    r'(?<=[\p{L}\d][-–/])(?=\p{L})',
    unicode: true,
  );

  /// The font that has the sign [rune], with what to draw in it. A sign none
  /// of them has is an empty box, or null without [box].
  (PdfFont, String)? signFor(int rune, Face face, {bool box = true}) {
    if (!_known(face, rune) && !box) return null;
    final sign = _drawable(String.fromCharCode(rune), face);
    final font = _pdfFonts[face]!;
    return font.isRuneSupported(sign.runes.first)
        ? (font, sign)
        : (_symbols!, sign);
  }

  /// [runs] in lines of at most [width].
  List<Line> lay(List<Run> runs, double width) {
    final lines = <Line>[];
    var line = <Run>[], used = 0.0;
    void breakLine() {
      lines.add(_joined(line));
      line = [];
      used = 0;
    }

    void place(_Word word) {
      if (line.isNotEmpty && used + word.gap + word.width > width + .01) {
        breakLine();
      }
      if (line.isNotEmpty && word.gap > 0) {
        line.add(line.last._with(' '));
        used += word.gap;
      }
      if (word.width <= width) {
        line.addAll(word.parts);
        used += word.width;
        return;
      }
      // Longer than a whole line: broken where it ends.
      for (final part in word.parts) {
        var text = '';
        for (final rune in part.text.runes) {
          final sign = String.fromCharCode(rune);
          final step = widthOf(sign, part.face, part.size);
          if (used + step > width && (line.isNotEmpty || text.isNotEmpty)) {
            if (text.isNotEmpty) line.add(part._with(text));
            breakLine();
            text = '';
          }
          text += sign;
          used += step;
        }
        if (text.isNotEmpty) line.add(part._with(text));
      }
    }

    var word = _Word();
    void flush() {
      if (word.parts.isNotEmpty) place(word);
      word = _Word();
    }

    for (final run in runs) {
      final paragraphs = _drawable(printable(run.text), run.face).split('\n');
      for (final (i, paragraph) in paragraphs.indexed) {
        if (i > 0) {
          flush();
          breakLine();
        }
        final pieces = paragraph.split(_space);
        for (final (j, piece) in pieces.indexed) {
          if (j > 0) {
            flush();
            word.gap = widthOf(' ', run.face, run.size);
          }
          if (piece.isEmpty) continue;
          for (final (k, part) in piece.split(_afterHyphen).indexed) {
            if (k > 0) flush();
            word.parts.add(run._with(part));
            word.width += widthOf(part, run.face, run.size);
          }
        }
      }
    }
    flush();
    if (line.isNotEmpty || lines.isEmpty) breakLine();
    return lines;
  }

  static Line _joined(Line line) {
    final joined = <Run>[];
    for (final run in line) {
      final last = joined.lastOrNull;
      if (last != null &&
          last.face == run.face &&
          last.size == run.size &&
          last.color == run.color) {
        joined.last = last._with(last.text + run.text);
      } else {
        joined.add(run);
      }
    }
    return joined;
  }

  pw.TextStyle _style(Run run) => pw.TextStyle(
    font: _font(run.face),
    fontNormal: _font(run.face),
    fontBold: _font(run.face),
    fontItalic: _font(run.face),
    fontBoldItalic: _font(run.face),
    fontSize: run.size,
    color: run.color,
    fontFallback: [?fonts.symbols],
  );

  /// One line of text that is never broken.
  pw.Widget single(List<Run> runs) => pw.RichText(
    softWrap: false,
    text: pw.TextSpan(
      children: [
        for (final run in runs)
          pw.TextSpan(
            text: _drawable(printable(run.text), run.face),
            style: _style(run),
          ),
      ],
    ),
  );

  pw.Widget _column(Column column, int from, int to) => pw.SizedBox(
    width: column.width,
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (var i = from; i < math.min(to, column.lines.length); i++)
          pw.SizedBox(
            height: leading,
            child: column.lines[i].isEmpty
                ? null
                : pw.Padding(
                    padding: pw.EdgeInsets.only(
                      top: column.lead == null
                          ? 0
                          : math.max(
                              0,
                              (column.lead! - column.lines[i].first.size) *
                                  _ascent,
                            ),
                    ),
                    child: single(column.lines[i]),
                  ),
          ),
      ],
    ),
  );

  /// The [columns] side by side in rows a page can end after: the first two
  /// lines stay together, as do the last two, and whatever stands beside the
  /// longest column never runs over to the next page.
  List<pw.Widget> rows(List<Column> columns, {double gap = 10}) {
    final lengths = [for (final c in columns) c.lines.length]..sort();
    final length = lengths.last;
    final beside = lengths.length > 1 ? lengths[lengths.length - 2] : 0;
    final head = math.max(2, beside);
    final cuts = [
      0,
      if (length >= head + 2) ...[for (var i = head; i <= length - 2; i++) i],
      length,
    ];
    return [
      for (var i = 0; i + 1 < cuts.length; i++)
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (final (at, column) in columns.indexed) ...[
              if (at > 0) pw.SizedBox(width: gap),
              _column(column, cuts[i], cuts[i + 1]),
            ],
          ],
        ),
    ];
  }
}
