import 'exported_text.dart';
import 'script_export.dart';

/// [export] as plain text. The mark in front tells programs that guess that
/// the umlauts are UTF-8.
String plainTextOf(ScriptExport export) {
  final out = StringBuffer('\uFEFF');
  ExportStyle? before;
  for (final ExportLine(:style, :label, :text, :close) in export.lines) {
    out
      ..write(switch (style) {
        _ when before == null => '',
        _ when close => '\n',
        // A list, and what belongs to the line above.
        ExportStyle.subtitle ||
        ExportStyle.stamp ||
        ExportStyle.setting => '\n',
        ExportStyle.person ||
        ExportStyle.field ||
        ExportStyle.point when before == style => '\n',
        ExportStyle.section || ExportStyle.act => '\n\n\n',
        ExportStyle.scene when before != ExportStyle.act => '\n\n\n',
        ExportStyle.topic => '\n\n\n',
        ExportStyle.remark when before == ExportStyle.heading => '\n',
        _ => '\n\n',
      })
      ..write(switch (style) {
        ExportStyle.setting => '${ExportWords.setting}: $text',
        ExportStyle.person => text.isEmpty ? label : '$label – $text',
        ExportStyle.topic => text.toUpperCase(),
        ExportStyle.point =>
          '– ${[if (label.isNotEmpty) '$label:', text].join(' ')}'.replaceAll(
            '\n',
            '\n  ',
          ),
        _ => label.isEmpty ? text : '$label: $text',
      });
    before = style;
  }
  return '$out\n';
}

/// [export] as Markdown. Names are bold and directions in italics, so that
/// it reads well as it is; the app takes the marks off again.
String markdownOf(ScriptExport export) {
  // The scenes stand below the acts, if there are any.
  final acts = export.lines.any((l) => l.style == ExportStyle.act);
  final out = StringBuffer();
  ExportStyle? before;
  for (final ExportLine(:style, :label, :text, :close) in export.lines) {
    final body = _escaped(text), name = _escaped(label);
    final list = switch (style) {
      ExportStyle.person || ExportStyle.point => before == style,
      _ => false,
    };
    if (before != null) {
      out.write(
        close
            ? '\\\n'
            : list
            ? '\n'
            : '\n\n',
      );
    }
    out.write(switch (style) {
      ExportStyle.title => '# $body',
      ExportStyle.stamp || ExportStyle.remark => '*$body*',
      ExportStyle.section || ExportStyle.act => '## $body',
      ExportStyle.scene => '${acts ? '###' : '##'} $body',
      ExportStyle.topic => '### $body',
      ExportStyle.heading => '#### $body',
      ExportStyle.setting => '*${ExportWords.setting}: $body*',
      ExportStyle.person => '- **$name**${body.isEmpty ? '' : ' – $body'}',
      ExportStyle.speech ||
      ExportStyle.note ||
      ExportStyle.field => '**$name:** $body',
      ExportStyle.direction => '*$body*',
      ExportStyle.cue => '$name: $body',
      ExportStyle.point =>
        '- ${[if (name.isNotEmpty) '**$name:**', body].join(' ').replaceAll('\n', '\n  ')}',
      ExportStyle.subtitle || ExportStyle.prose => _begun(body),
    });
    before = style;
  }
  return '$out\n';
}

final _marks = RegExp(r'[\\`*_~<\[\]|]|&(?=#?\w+;)');

/// Without a sign that means something in Markdown, and with line breaks
/// that stay.
String _escaped(String text) => text
    .replaceAllMapped(_marks, (m) => '\\${m[0]}')
    .replaceAll('\n\n', '\n${ExportWords.goesOn}\n')
    .replaceAll('\n', '\\\n');

/// Signs that only mean something where a line begins.
String _begun(String text) => text
    .replaceFirstMapped(RegExp(r'^([#>+-])'), (m) => '\\${m[1]}')
    .replaceFirstMapped(RegExp(r'^(\d+)([.)])'), (m) => '${m[1]}\\${m[2]}');
