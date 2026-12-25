import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../planning/page_format.dart';
import '../planning/page_layout.dart' show ScriptPages;
import '../script_source.dart';
import 'exported_text.dart';
import 'script_export.dart';

/// [export] as a Word document on pages like [format]. Every kind of line has
/// a style of its own, so that one change in Word changes all of them; acts
/// and scenes are its headings 1 and 2, which make up the outline.
///
/// The page is that of [ScriptPages]: the gap of [format] between two
/// paragraphs, an empty line more above a scene. The play begins on page 1,
/// behind the title and the cast.
Uint8List wordDocumentOf(ScriptExport export, PageFormat format) {
  final document = _Document(export, format);
  final body = document.body();
  final commented = document.comments.isNotEmpty;
  final archive = Archive();
  void add(String name, String content) =>
      archive.add(ArchiveFile.string(name, '$_xml$content'));
  add('[Content_Types].xml', _contentTypes(commented));
  add(
    '_rels/.rels',
    _relations([
      ('$_office/officeDocument', 'word/document.xml'),
      ('$_package/metadata/core-properties', 'docProps/core.xml'),
    ]),
  );
  add('docProps/core.xml', document.properties());
  add('word/document.xml', body);
  add('word/styles.xml', document.styles());
  add('word/settings.xml', _settings);
  add('word/footer1.xml', _footer);
  if (commented) add('word/comments.xml', document.commentPart());
  add(
    'word/_rels/document.xml.rels',
    _relations([
      ('$_office/styles', 'styles.xml'),
      ('$_office/settings', 'settings.xml'),
      ('$_office/footer', 'footer1.xml'),
      if (commented) ('$_office/comments', 'comments.xml'),
    ]),
  );
  return ZipEncoder().encodeBytes(archive, modified: export.day);
}

const _xml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
const _office =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _package = 'http://schemas.openxmlformats.org/package/2006/relationships';
const _word =
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:r="$_office"';
const _type = 'application/vnd.openxmlformats-officedocument.wordprocessingml';

String _contentTypes(bool commented) =>
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" '
    'ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/docProps/core.xml" '
    'ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
    '${[('document', '$_type.document.main+xml'), ('styles', '$_type.styles+xml'), ('settings', '$_type.settings+xml'), ('footer1', '$_type.footer+xml'), if (commented) ('comments', '$_type.comments+xml')].map((p) => '<Override PartName="/word/${p.$1}.xml" ContentType="${p.$2}"/>').join()}'
    '</Types>';

/// The ids count from `r1` on.
String _relations(List<(String, String)> targets) =>
    '<Relationships xmlns="$_package">'
    '${[for (final (i, (type, target)) in targets.indexed) '<Relationship Id="r${i + 1}" Type="$type" Target="$target"/>'].join()}'
    '</Relationships>';

/// Without the mode, Word would lay the pages out as in 2007.
const _settings =
    '<w:settings $_word><w:zoom w:percent="100"/><w:defaultTabStop w:val="708"/>'
    '<w:characterSpacingControl w:val="doNotCompress"/>'
    '<w:compat><w:compatSetting w:name="compatibilityMode" '
    'w:uri="http://schemas.microsoft.com/office/word" w:val="15"/></w:compat>'
    '<w:themeFontLang w:val="de-DE"/><w:decimalSymbol w:val=","/>'
    '<w:listSeparator w:val=";"/></w:settings>';

const _footer =
    '<w:ftr $_word><w:p><w:pPr><w:pStyle w:val="Footer"/></w:pPr>'
    '<w:r><w:fldChar w:fldCharType="begin"/></w:r>'
    '<w:r><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r>'
    '<w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>1</w:t></w:r>'
    '<w:r><w:fldChar w:fldCharType="end"/></w:r></w:p></w:ftr>';

/// For text and values alike. Signs XML does not know are left out.
String _safe(String text) => text
    .replaceAll(
      RegExp('[\u0000-\u0008\u000b-\u001f\u007f-\u009f\ufffe\uffff]'),
      '',
    )
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

class _Document {
  _Document(this.export, this.format);
  final ScriptExport export;
  final PageFormat format;
  final comments = <SourceNote>[];

  static int _twips(double millimetres) => (millimetres * 1440 / 25.4).round();
  static int _points(double points) => (points * 20).round();

  late final _line = _points(ScriptPages.lineOf(format)),
      _gap = _points(ScriptPages.gapOf(format)),
      _above = _points(ScriptPages.lineOf(format) + ScriptPages.gapOf(format));

  // ------------------------------------------------------------- text

  static String _run(String text, [String properties = '']) {
    if (text.isEmpty) return '';
    final out = StringBuffer('<w:r>');
    if (properties.isNotEmpty) out.write('<w:rPr>$properties</w:rPr>');
    for (final (i, line) in text.split('\n').indexed) {
      if (i > 0) out.write('<w:br/>');
      for (final (n, part) in line.split('\t').indexed) {
        if (n > 0) out.write('<w:tab/>');
        if (part.isEmpty) continue;
        out.write('<w:t xml:space="preserve">${_safe(part)}</w:t>');
      }
    }
    out.write('</w:r>');
    return '$out';
  }

  static final _aside = RegExp(r'\([^()]*\)|\[[^\[\]]*\]');

  /// What is in brackets says how, and stands in italics.
  static String _spoken(String text) {
    final out = StringBuffer();
    var from = 0;
    for (final match in _aside.allMatches(text)) {
      out
        ..write(_run(text.substring(from, match.start)))
        ..write(_run(match[0]!, '<w:i/>'));
      from = match.end;
    }
    out.write(_run(text.substring(from)));
    return '$out';
  }

  static const _strong = '<w:rStyle w:val="Sprecher"/>';

  String _runs(ExportLine line) {
    final ExportLine(:style, :label, :text) = line;
    return switch (style) {
      ExportStyle.setting => _run('${ExportWords.setting}: $text'),
      ExportStyle.person =>
        _run(label, _strong) + _run(text.isEmpty ? '' : ' – $text'),
      ExportStyle.speech => _run('$label:', _strong) + _spoken(' $text'),
      ExportStyle.cue => _run('$label: $text'),
      _ =>
        _run(label.isEmpty ? '' : '$label:', _strong) +
            _run(label.isEmpty ? text : ' $text'),
    };
  }

  /// [text] between the marks of its comments.
  String _noted(String text, List<SourceNote> notes) {
    if (notes.isEmpty) return text;
    final first = comments.length;
    comments.addAll(notes);
    final ids = [for (var i = first; i < comments.length; i++) i];
    return [
      for (final id in ids) '<w:commentRangeStart w:id="$id"/>',
      text,
      for (final id in ids)
        '<w:commentRangeEnd w:id="$id"/><w:r><w:rPr>'
            '<w:rStyle w:val="CommentReference"/></w:rPr>'
            '<w:commentReference w:id="$id"/></w:r>',
    ].join();
  }

  String body() {
    const front = {
      ExportStyle.title,
      ExportStyle.subtitle,
      ExportStyle.stamp,
      ExportStyle.person,
    };
    final lines = export.lines;
    bool isFront(ExportLine line) =>
        front.contains(line.style) ||
        line.style == ExportStyle.section && line.text == ExportWords.cast;
    final start = lines.indexWhere((line) => !isFront(line));
    final out = StringBuffer('<w:document $_word><w:body>');
    for (final (i, line) in lines.indexed) {
      // What begins a page of its own has nothing above.
      final next = i + 1 < lines.length && i + 1 != start ? lines[i + 1] : null;
      final section = line.style == ExportStyle.section;
      final cast = section && isFront(line);
      // The title and the cast are a section of their own. It ends in a line
      // that is not seen: at the last name, previews would show a sign.
      if (i == start && i > 0) {
        out.write(
          '<w:p><w:pPr><w:pStyle w:val="Abschnitt"/>'
          '${_section(numbered: false)}</w:pPr></w:p>',
        );
      }
      final turns = section && !cast && i != start;
      out
        ..write('<w:p><w:pPr><w:pStyle w:val="')
        ..write(cast ? 'Personenliste' : _styleOf[line.style]!.id)
        ..write('"/>')
        ..write(turns ? '<w:pageBreakBefore/>' : '')
        ..write(_spacing(line, next, top: turns || i == start))
        ..write('</w:pPr>')
        ..write(_noted(_runs(line), line.notes))
        ..write('</w:p>');
    }
    out.write('${_section(numbered: true)}</w:body></w:document>');
    return '$out';
  }

  /// What has room above it. All else has the gap below: a program drops that
  /// at the end of a page, but may keep it at the [top] of one.
  static const _headings = {
    ExportStyle.section,
    ExportStyle.act,
    ExportStyle.scene,
    ExportStyle.topic,
    ExportStyle.heading,
  };

  /// Where a paragraph stands closer than its style says. Between two of them
  /// there is only the room above the one or below the other: some programs
  /// take the larger, some both.
  String _spacing(ExportLine line, ExportLine? next, {required bool top}) {
    final close =
        _headings.contains(next?.style) ||
        switch (next?.style) {
          ExportStyle.setting => line.style == ExportStyle.scene,
          ExportStyle.remark => line.style == ExportStyle.heading,
          _ => false,
        };
    if (!top && (!close || _gap == 0)) return '';
    return '<w:spacing${top ? ' w:before="0"' : ''}'
        '${close ? ' w:after="0"' : ''}/>';
  }

  String _section({required bool numbered}) {
    final margin = _twips(format.margin);
    final foot = math.min(708, margin ~/ 2);
    return '<w:sectPr>${numbered ? '<w:footerReference w:type="default" r:id="r3"/>' : ''}'
        '<w:type w:val="nextPage"/>'
        '<w:pgSz w:w="${_twips(PageFormat.width)}" w:h="${_twips(PageFormat.height)}"/>'
        '<w:pgMar w:top="$margin" w:right="$margin" w:bottom="$margin" '
        'w:left="$margin" w:header="$foot" w:footer="$foot" w:gutter="0"/>'
        '${numbered ? '<w:pgNumType w:start="1"/>' : ''}</w:sectPr>';
  }

  // ------------------------------------------------------------ styles

  static const _styleOf = {
    ExportStyle.title: _Style('Title', 'Title'),
    ExportStyle.subtitle: _Style('Subtitle', 'Subtitle'),
    ExportStyle.stamp: _Style('Stand', 'Stand'),
    ExportStyle.section: _Style('Heading1', 'heading 1'),
    ExportStyle.act: _Style('Heading1', 'heading 1'),
    ExportStyle.scene: _Style('Heading2', 'heading 2'),
    ExportStyle.setting: _Style('OrtundZeit', 'Ort und Zeit'),
    ExportStyle.person: _Style('Person', 'Person'),
    ExportStyle.speech: _Style('Sprechzeile', 'Sprechzeile'),
    ExportStyle.direction: _Style('Regieanweisung', 'Regieanweisung'),
    ExportStyle.cue: _Style('Cue', 'Cue'),
    ExportStyle.note: _Style('Notiz', 'Notiz'),
    ExportStyle.topic: _Style('Stoffmappe', 'Stoffmappe'),
    ExportStyle.heading: _Style('Heading3', 'heading 3'),
    ExportStyle.remark: _Style('Vermerk', 'Vermerk'),
    ExportStyle.prose: _Style('Normal', 'Normal'),
    ExportStyle.field: _Style('Normal', 'Normal'),
    ExportStyle.point: _Style('Normal', 'Normal'),
  };

  String styles() {
    final font = _safe(format.font.label);
    final size = (format.size * 2).round();
    String type(double by) => _size((size * by).round());
    String own(
      ExportStyle style, {
      String paragraph = '',
      String text = '',
      String? next,
    }) => _paragraphStyle(
      _styleOf[style]!,
      paragraph: paragraph,
      text: text,
      next: next,
    );
    String above(int before) => '<w:spacing w:before="$before"/>';
    String level(int n) => '<w:outlineLvl w:val="$n"/>';
    const keep = '<w:keepNext/>';
    const grey = '<w:color w:val="5C5C5C"/>';
    final speech = _styleOf[ExportStyle.speech]!.id;
    final body =
        '<w:rFonts w:ascii="$font" w:hAnsi="$font" w:eastAsia="$font" '
        'w:cs="$font"/>${_size(size)}';
    return '<w:styles $_word><w:docDefaults><w:rPrDefault><w:rPr>$body'
        '<w:lang w:val="de-DE" w:eastAsia="de-DE" w:bidi="ar-SA"/>'
        '</w:rPr></w:rPrDefault><w:pPrDefault><w:pPr>'
        '<w:spacing w:before="0" w:after="$_gap" '
        'w:line="${(format.lineHeight * 240).round()}" w:lineRule="auto"/>'
        '</w:pPr></w:pPrDefault></w:docDefaults>'
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal">'
        // Said once more: the preview of iOS and macOS knows no defaults.
        '<w:name w:val="Normal"/><w:qFormat/><w:rPr>$body</w:rPr></w:style>'
        '<w:style w:type="character" w:default="1" '
        'w:styleId="DefaultParagraphFont">'
        '<w:name w:val="Default Paragraph Font"/><w:uiPriority w:val="1"/>'
        '<w:semiHidden/></w:style>'
        '${own(ExportStyle.title, paragraph: keep + above(1200), text: '<w:b/>${type(2)}')}'
        '${own(ExportStyle.subtitle, paragraph: keep, text: type(1.3))}'
        '${own(ExportStyle.stamp, text: grey)}'
        '${own(ExportStyle.section, paragraph: keep + above(_above) + level(0), text: '<w:b/>${type(1.2)}', next: _styleOf[ExportStyle.scene]!.id)}'
        '${own(ExportStyle.scene, paragraph: keep + above(_above) + level(1), text: '<w:b/>', next: speech)}'
        '${own(ExportStyle.topic, paragraph: keep + above(_above) + level(1), text: '<w:b/>${type(1.1)}')}'
        '${own(ExportStyle.heading, paragraph: keep + above(_above) + level(2), text: '<w:b/>')}'
        '${_paragraphStyle(const _Style('Personenliste', 'Personenliste'), paragraph: keep + above(_line * 2), text: '<w:b/>')}'
        '${own(ExportStyle.person)}'
        '${own(ExportStyle.setting, paragraph: keep, text: '<w:i/>', next: speech)}'
        '${own(ExportStyle.speech)}'
        '${own(ExportStyle.direction, text: '<w:i/>', next: speech)}'
        '${own(ExportStyle.cue, text: grey, next: speech)}'
        '${own(ExportStyle.note)}'
        '${own(ExportStyle.remark, text: '<w:i/>$grey')}'
        '<w:style w:type="paragraph" w:customStyle="1" w:styleId="Abschnitt">'
        '<w:name w:val="Abschnitt"/><w:basedOn w:val="Normal"/><w:semiHidden/>'
        '<w:pPr><w:spacing w:after="0" w:line="20" w:lineRule="exact"/></w:pPr>'
        '<w:rPr><w:color w:val="FFFFFF"/>${_size(2)}</w:rPr></w:style>'
        '${_paragraphStyle(const _Style('Footer', 'footer'), paragraph: '<w:spacing w:after="0"/><w:jc w:val="center"/>', text: _size(18))}'
        '${_paragraphStyle(const _Style('CommentText', 'annotation text'), text: _size(20))}'
        '<w:style w:type="character" w:customStyle="1" w:styleId="Sprecher">'
        '<w:name w:val="Sprecher"/><w:qFormat/><w:rPr><w:b/></w:rPr></w:style>'
        '<w:style w:type="character" w:styleId="CommentReference">'
        '<w:name w:val="annotation reference"/>'
        '<w:rPr>${_size(16)}</w:rPr></w:style>'
        '</w:styles>';
  }

  static String _size(int half) =>
      '<w:sz w:val="$half"/><w:szCs w:val="$half"/>';

  static String _paragraphStyle(
    _Style style, {
    String paragraph = '',
    String text = '',
    String? next,
  }) =>
      '<w:style w:type="paragraph"'
      '${style.own ? ' w:customStyle="1"' : ''} w:styleId="${style.id}">'
      '<w:name w:val="${style.name}"/><w:basedOn w:val="Normal"/>'
      '${next == null ? '' : '<w:next w:val="$next"/>'}<w:qFormat/>'
      '${paragraph.isEmpty ? '' : '<w:pPr>$paragraph</w:pPr>'}'
      '${text.isEmpty ? '' : '<w:rPr>$text</w:rPr>'}</w:style>';

  // ------------------------------------------------------- other parts

  String commentPart() {
    final out = StringBuffer('<w:comments $_word>');
    for (final (id, note) in comments.indexed) {
      final by = note.byName.trim().isEmpty ? 'Theater-App' : note.byName;
      final initials = by
          .split(RegExp(r'\s+'))
          .where((word) => word.isNotEmpty)
          .map((word) => String.fromCharCode(word.runes.first))
          .take(3)
          .join();
      out.write(
        '<w:comment w:id="$id" w:author="${_safe(by)}" '
        'w:initials="${_safe(initials)}"'
        '${note.at == null ? '' : ' w:date="${_stamp(note.at!)}"'}>',
      );
      final text = [
        if (note.done) 'Erledigt.',
        note.text.trim().replaceAll(RegExp('\r\n?'), '\n'),
      ].join('\n');
      for (final (i, line) in text.split('\n').indexed) {
        out.write(
          '<w:p><w:pPr><w:pStyle w:val="CommentText"/></w:pPr>'
          '${i > 0 ? '' : '<w:r><w:rPr><w:rStyle w:val="CommentReference"/></w:rPr><w:annotationRef/></w:r>'}'
          '${_run(line)}</w:p>',
        );
      }
      out.write('</w:comment>');
    }
    out.write('</w:comments>');
    return '$out';
  }

  static String _stamp(DateTime at) =>
      '${at.toUtc().toIso8601String().split('.').first}Z';

  String properties() =>
      '<cp:coreProperties '
      'xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/" '
      'xmlns:dcterms="http://purl.org/dc/terms/" '
      'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
      '<dc:title>${_safe(export.title)}</dc:title>'
      '<dc:language>de-DE</dc:language>'
      '<dcterms:created xsi:type="dcterms:W3CDTF">${_stamp(export.day)}</dcterms:created>'
      '<dcterms:modified xsi:type="dcterms:W3CDTF">${_stamp(export.day)}</dcterms:modified>'
      '</cp:coreProperties>';
}

/// A style by its id in the file and its name in Word, which shows those of
/// its own in the language of whoever reads it.
class _Style {
  const _Style(this.id, this.name);
  final String id, name;

  bool get own => !const {
    'Title',
    'Subtitle',
    'Normal',
    'heading 1',
    'heading 2',
    'heading 3',
    'footer',
    'annotation text',
  }.contains(name);
}
