import 'dart:convert';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

import '../../../domain/export/export_docx.dart';
import '../../../domain/export/export_text.dart';
import '../../../domain/export/script_export.dart';
import '../../../domain/planning/page_format.dart';

/// [export] as the bytes of a file; the pages of a Word document are [pages].
Uint8List fileOf(ScriptExport export, ExportFormat format, PageFormat pages) =>
    switch (format) {
      ExportFormat.word => wordDocumentOf(export, pages),
      ExportFormat.markdown => utf8.encode(markdownOf(export)),
      ExportFormat.text => utf8.encode(plainTextOf(export)),
    };

/// Hands [export] over: a download in the browser of a computer, elsewhere
/// the share sheet, which an iPad opens beside [origin].
Future<void> saveExport(
  ScriptExport export,
  ExportFormat format,
  PageFormat pages, {
  Rect? origin,
}) async {
  final bytes = fileOf(export, format, pages), name = export.fileName(format);
  final phone = switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => true,
    _ => false,
  };
  if (kIsWeb && !phone) {
    await FileSaver.instance.saveFile(
      name: name,
      bytes: bytes,
      includeExtension: false,
      mimeType: MimeType.custom,
      customMimeType: format.mimeType,
    );
    return;
  }
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: format.mimeType, name: name)],
      fileNameOverrides: [name],
      sharePositionOrigin: origin,
    ),
  );
}
