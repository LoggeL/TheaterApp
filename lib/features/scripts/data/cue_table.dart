import 'dart:convert';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/cue_list.dart';

final _lineBreak = RegExp(r'\r\n?');
final _quoted = RegExp('[;"\n]');

/// What a spreadsheet would work out instead of showing it, also in the wide
/// letters of East Asian keyboards.
final _formula = RegExp(r'^[=+\-@＝＋－＠]');

/// [text] as one field of a table: quoted where it has to be, and with an
/// apostrophe in front where a spreadsheet would take it for a formula.
String csvField(String text) {
  var field = text.replaceAll(_lineBreak, '\n').replaceAll('\t', ' ').trim();
  if (_formula.hasMatch(field)) field = "'$field";
  return _quoted.hasMatch(field) ? '"${field.replaceAll('"', '""')}"' : field;
}

/// [scenes] as a table, one cue in a row. The scene stands there as
/// 'Szene 10.5': the bare number would become a date.
String cueTable(List<CueScene> scenes) => [
  for (final row in [
    ['Art', 'Nr.', 'Szene', 'Titel', 'Stichwort von', 'Stichwort', 'Cue'],
    for (final scene in scenes)
      for (final cue in scene.cues)
        [
          cueKindLabel(cue.kind),
          '${cue.number}',
          scene.label,
          scene.title,
          ...switch (cue.after) {
            null => ['', CueSignal.none],
            CueSignal(isDirection: true, :final words) => ['Regie', words],
            CueSignal(:final speaker, :final words) => [speaker, words],
          },
          cue.text,
        ],
  ])
    '${row.map(csvField).join(';')}\r\n',
].join();

/// The file for [table]. A German Excel separates by semicolons, and takes
/// the text for UTF-8 only with the mark in front.
Uint8List cueTableFile(String table) => utf8.encode('\ufeff$table');

/// A name for the file that every system takes: 'Der letzte Bus – Cue-Liste
/// (Ausgabe 3)'.
String cueTableName(String title, {String version = ''}) =>
    '$title – Cue-Liste${version.isEmpty ? '' : ' ($version)'}'
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

/// Where on the screen the button behind [context] is: an iPad opens the
/// share sheet beside it.
Rect? shareOrigin(BuildContext context) => switch (context.findRenderObject()) {
  final RenderBox box when box.hasSize =>
    box.localToGlobal(Offset.zero) & box.size,
  _ => null,
};

/// Hands the table over as [name].csv: a download in the browser of a
/// computer, elsewhere the share sheet, which an iPad opens beside [origin].
Future<void> saveCueTable(
  List<CueScene> scenes, {
  required String name,
  Rect? origin,
}) async {
  final bytes = cueTableFile(cueTable(scenes));
  final computer = switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => false,
    _ => true,
  };
  if (kIsWeb && computer) {
    await FileSaver.instance.saveFile(
      name: name,
      bytes: bytes,
      fileExtension: 'csv',
      mimeType: MimeType.csv,
    );
    return;
  }
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: 'text/csv', name: '$name.csv')],
      fileNameOverrides: ['$name.csv'],
      sharePositionOrigin: origin,
    ),
  );
}
