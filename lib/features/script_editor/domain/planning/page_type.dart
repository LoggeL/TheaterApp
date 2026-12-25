import 'dart:typed_data';

import 'page_format.dart';

/// The styles of the manuscript page.
enum PageFace { regular, bold, italic }

/// How wide the signs of the three typefaces are, in units of which
/// [perEm] make up the size of the type. Arial is as wide as Helvetica, and
/// Times and Courier New as the fonts of a PDF, so that the page of a word
/// processor, of a printout and this one end at the same words.
class PageType {
  PageType._(this.natural, this._descent, this._tables);

  static final _types = {
    PageFont.sans: PageType._(2355 / perEm, 434 / perEm, {
      PageFace.regular: _read(_sans),
      PageFace.bold: _read(_sansBold),
      // Arial only leans.
      PageFace.italic: _read(_sans),
    }),
    PageFont.serif: PageType._(2355 / perEm, 443 / perEm, {
      PageFace.regular: _read(_serif),
      PageFace.bold: _read(_serifBold),
      PageFace.italic: _read(_serifItalic),
    }),
    PageFont.mono: PageType._(2320 / perEm, 615 / perEm, const {}),
  };
  static PageType of(PageFont font) => _types[font]!;

  static const perEm = 2048;
  static const _cell = 1229;

  /// The height of a line set solid, as a multiple of the size: what stands
  /// above and below the letters and the gap the font itself asks for.
  final double natural;
  final double _descent;

  /// By the codes of Windows-1252, the signs a PDF knows by itself; empty
  /// where every sign is as wide as the other.
  final Map<PageFace, Uint16List> _tables;

  /// Where the letters stand in a line of [height] points, from its top. More
  /// room between the lines lies above them.
  double baseline(double size, double height) => height - _descent * size;

  /// The width of [rune]. Signs that only steer the text have none; one the
  /// typeface lacks is as wide as the letter it comes from, or as its kind
  /// usually is.
  int widthOf(int rune, PageFace face) {
    if (rune < 0x7f && rune >= 0x20) return _at(rune, face);
    if (_unseen(rune)) return 0;
    final code = winAnsi(rune);
    if (code != null) return _at(code, face);
    if (rune >= 0x2002 && rune <= 0x200a || rune == 0x202f || rune == 0x205f) {
      return _tables.isEmpty ? _cell : _spaces[rune] ?? 410;
    }
    if (rune >= 0x1f000) return 2560; // Emoji, wider than high.
    if (rune >= 0x2190) return perEm; // Arrows, symbols, Chinese.
    if (rune >= 0x100 && rune < 0x180) {
      return _at(_base.codeUnitAt(rune - 0x100), face);
    }
    if (rune < 0x20) return _at(0x20, face);
    // Other alphabets, by a letter of usual width.
    final sign = String.fromCharCode(rune);
    return _at(sign == sign.toLowerCase() ? 0x6e : 0x4e, face);
  }

  int _at(int code, PageFace face) =>
      _tables.isEmpty ? _cell : _tables[face]![code];

  /// The width of [text] on one line, in points.
  double measure(String text, PageFace face, double size) {
    var width = 0;
    for (final rune in text.runes) {
      width += widthOf(rune, face);
    }
    return width * size / perEm;
  }

  /// The code of [rune] in Windows-1252, or of the sign that looks the same;
  /// null when it has none.
  static int? winAnsi(int rune) =>
      rune >= 0x20 && rune < 0x7f || rune >= 0xa0 && rune < 0x100
      ? rune
      : _windows[rune];

  static bool _unseen(int rune) =>
      rune == 0xad ||
      rune >= 0x300 && rune < 0x370 ||
      rune >= 0x200b && rune <= 0x200f ||
      rune >= 0x2060 && rune <= 0x2064 ||
      rune >= 0x20d0 && rune < 0x2100 ||
      rune >= 0xfe00 && rune <= 0xfe0f ||
      rune == 0xfeff ||
      rune >= 0x1f3fb && rune <= 0x1f3ff ||
      rune >= 0xe0000;

  static const _windows = {
    0x20ac: 0x80, 0x201a: 0x82, 0x192: 0x83, 0x201e: 0x84, 0x2026: 0x85, //
    0x2020: 0x86, 0x2021: 0x87, 0x2c6: 0x88, 0x2030: 0x89, 0x160: 0x8a, //
    0x2039: 0x8b, 0x152: 0x8c, 0x17d: 0x8e, 0x2018: 0x91, 0x2019: 0x92, //
    0x201c: 0x93, 0x201d: 0x94, 0x2022: 0x95, 0x2013: 0x96, 0x2014: 0x97, //
    0x2dc: 0x98, 0x2122: 0x99, 0x161: 0x9a, 0x203a: 0x9b, 0x153: 0x9c, //
    0x17e: 0x9e, 0x178: 0x9f,
    // Hyphens that do not break, minus and a longer dash.
    0x2010: 0x2d, 0x2011: 0x2d, 0x2212: 0x96, 0x2015: 0x97, //
  };

  static const _spaces = {
    0x2002: 1024, 0x2003: 2048, 0x2004: 683, 0x2005: 512, 0x2006: 341, //
    0x2007: 1139, 0x2008: 569, 0x200a: 205, //
  };

  /// The letters U+0100 to U+017F without their marks.
  static const _base =
      'AaAaAaCcCcCcCcDdDdEeEeEeEeEeGgGgGgGgHhHhIiIiIiIiIiMnJjKkkLlLlLlL'
      'lLlNnNnNnnNnOoOoOoOoRrRrRrSsSsSsSsTtTtTtUuUuUuUuUuUuWwYyYZzZzZzf';

  static Uint16List _read(String table) {
    final widths = Uint16List(256);
    final all = table.split(' ');
    var at = 0;
    for (var code = 0x20; code < 0x100; code++) {
      if (_free.contains(code)) continue;
      widths[code] = int.parse(all[at++]);
    }
    return widths;
  }

  /// Codes without a sign.
  static const _free = {0x7f, 0x81, 0x8d, 0x8f, 0x90, 0x9d};
}

// The widths of all signs of Windows-1252 in the order of their codes.

const _sans =
    '569 569 727 1139 1139 1821 1366 391 682 682 797 1196 569 682 569 569 '
    '1139 1139 1139 1139 1139 1139 1139 1139 1139 1139 569 569 1196 1196 1196 '
    '1139 2079 1366 1366 1479 1479 1366 1251 1593 1479 569 1024 1366 1139 '
    '1706 1479 1593 1366 1593 1479 1366 1251 1479 1366 1933 1366 1366 1251 '
    '569 569 569 961 1139 682 1139 1139 1024 1139 1139 569 1139 1139 455 455 '
    '1024 455 1706 1139 1139 1139 1139 682 1024 569 1139 1024 1479 1024 1024 '
    '1024 684 532 684 1196 1139 455 1139 682 2048 1139 1139 682 2048 1366 682 '
    '2048 1251 455 455 682 682 717 1139 2048 682 2048 1024 682 1933 1024 1366 '
    '569 682 1139 1139 1139 1139 532 1139 682 1509 758 1139 1196 682 1509 '
    '1131 819 1124 682 682 682 1180 1100 682 682 682 748 1139 1708 1708 1708 '
    '1251 1366 1366 1366 1366 1366 1366 2048 1479 1366 1366 1366 1366 569 569 '
    '569 569 1479 1479 1593 1593 1593 1593 1593 1196 1593 1479 1479 1479 1479 '
    '1366 1366 1251 1139 1139 1139 1139 1139 1139 1821 1024 1139 1139 1139 '
    '1139 569 569 569 569 1139 1139 1139 1139 1139 1139 1139 1124 1251 1139 '
    '1139 1139 1139 1024 1139 1024';
const _sansBold =
    '569 682 971 1139 1139 1821 1479 487 682 682 797 1196 569 682 569 569 '
    '1139 1139 1139 1139 1139 1139 1139 1139 1139 1139 682 682 1196 1196 1196 '
    '1251 1997 1479 1479 1479 1479 1366 1251 1593 1479 569 1139 1479 1251 '
    '1706 1479 1593 1366 1593 1479 1366 1251 1479 1366 1933 1366 1366 1251 '
    '682 569 682 1196 1139 682 1139 1251 1139 1251 1139 682 1251 1251 569 569 '
    '1139 569 1821 1251 1251 1251 1251 797 1139 682 1251 1139 1593 1139 1139 '
    '1024 797 573 797 1196 1139 569 1139 1024 2048 1139 1139 682 2048 1366 '
    '682 2048 1251 569 569 1024 1024 717 1139 2048 682 2048 1139 682 1933 '
    '1024 1366 569 682 1139 1139 1139 1139 573 1139 682 1509 758 1139 1196 '
    '682 1509 1131 819 1124 682 682 682 1180 1139 682 682 682 748 1139 1708 '
    '1708 1708 1251 1479 1479 1479 1479 1479 1479 2048 1479 1366 1366 1366 '
    '1366 569 569 569 569 1479 1479 1593 1593 1593 1593 1593 1196 1593 1479 '
    '1479 1479 1479 1366 1366 1251 1139 1139 1139 1139 1139 1139 1821 1139 '
    '1139 1139 1139 1139 569 569 569 569 1251 1251 1251 1251 1251 1251 1251 '
    '1124 1251 1251 1251 1251 1251 1139 1251 1139';
const _serif =
    '512 682 836 1024 1024 1706 1593 369 682 682 1024 1155 512 682 512 569 '
    '1024 1024 1024 1024 1024 1024 1024 1024 1024 1024 569 569 1155 1155 1155 '
    '909 1886 1479 1366 1366 1479 1251 1139 1479 1479 682 797 1479 1251 1821 '
    '1479 1479 1139 1479 1366 1139 1251 1479 1479 1933 1479 1479 1251 682 569 '
    '682 961 1024 682 909 1024 909 1024 909 682 1024 1024 569 569 1024 569 '
    '1593 1024 1024 1024 1024 682 797 569 1024 1024 1479 1024 1024 909 983 '
    '410 983 1108 1024 682 1024 909 2048 1024 1024 682 2048 1139 682 1821 '
    '1251 682 682 909 909 717 1024 2048 682 2007 797 682 1479 909 1479 512 '
    '682 1024 1024 1024 1024 410 1024 682 1556 565 1024 1155 682 1556 1024 '
    '819 1124 614 614 682 1180 928 682 682 614 635 1024 1536 1536 1536 909 '
    '1479 1479 1479 1479 1479 1479 1821 1366 1251 1251 1251 1251 682 682 682 '
    '682 1479 1479 1479 1479 1479 1479 1479 1155 1479 1479 1479 1479 1479 '
    '1479 1139 1024 909 909 909 909 909 909 1366 909 909 909 909 909 569 569 '
    '569 569 1024 1024 1024 1024 1024 1024 1024 1124 1024 1024 1024 1024 1024 '
    '1024 1024 1024';
const _serifBold =
    '512 682 1137 1024 1024 2048 1706 569 682 682 1024 1167 512 682 512 569 '
    '1024 1024 1024 1024 1024 1024 1024 1024 1024 1024 682 682 1167 1167 1167 '
    '1024 1905 1479 1366 1479 1479 1366 1251 1593 1593 797 1024 1593 1366 '
    '1933 1479 1593 1251 1593 1479 1139 1366 1479 1479 2048 1479 1479 1366 '
    '682 569 682 1190 1024 682 1024 1139 909 1139 909 682 1024 1139 569 682 '
    '1139 569 1706 1139 1024 1139 1139 909 797 682 1139 1024 1479 1024 1024 '
    '909 807 451 807 1065 1024 682 1024 1024 2048 1024 1024 682 2048 1139 682 '
    '2048 1366 682 682 1024 1024 717 1024 2048 682 2048 797 682 1479 909 1479 '
    '512 682 1024 1024 1024 1024 451 1024 682 1530 614 1024 1167 682 1530 '
    '1024 819 1124 614 614 682 1180 1106 683 682 614 676 1024 1536 1536 1536 '
    '1024 1479 1479 1479 1479 1479 1479 2048 1479 1366 1366 1366 1366 797 797 '
    '797 797 1479 1479 1593 1593 1593 1593 1593 1167 1593 1479 1479 1479 1479 '
    '1479 1251 1139 1024 1024 1024 1024 1024 1024 1479 909 909 909 909 909 '
    '569 569 569 569 1024 1139 1024 1024 1024 1024 1024 1124 1024 1139 1139 '
    '1139 1139 1024 1139 1024';
const _serifItalic =
    '512 682 860 1024 1024 1706 1593 438 682 682 1024 1382 512 682 512 569 '
    '1024 1024 1024 1024 1024 1024 1024 1024 1024 1024 682 682 1382 1382 1382 '
    '1024 1884 1251 1251 1366 1479 1251 1251 1479 1479 682 909 1366 1139 1706 '
    '1366 1479 1251 1479 1251 1024 1139 1479 1251 1706 1251 1139 1139 797 569 '
    '797 864 1024 682 1024 1024 909 1024 909 569 1024 1024 569 569 909 569 '
    '1479 1024 1024 1024 1024 797 797 569 1024 909 1366 909 909 797 819 563 '
    '819 1108 1024 682 1024 1139 1821 1024 1024 682 2048 1024 682 1933 1139 '
    '682 682 1139 1139 717 1024 1821 682 2007 797 682 1366 797 1139 512 797 '
    '1024 1024 1024 1024 563 1024 682 1556 565 1024 1382 682 1556 1024 819 '
    '1124 614 614 682 1180 1071 512 682 614 635 1024 1536 1536 1536 1024 1251 '
    '1251 1251 1251 1251 1251 1821 1366 1251 1251 1251 1251 682 682 682 682 '
    '1479 1366 1479 1479 1479 1479 1479 1382 1479 1479 1479 1479 1479 1139 '
    '1251 1024 1024 1024 1024 1024 1024 1024 1366 909 909 909 909 909 569 569 '
    '569 569 1024 1024 1024 1024 1024 1024 1024 1124 1024 1024 1024 1024 1024 '
    '909 1024 909';
