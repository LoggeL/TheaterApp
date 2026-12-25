import '../../script_editor/domain/script_source.dart';
import '../../script_editor/ui/planning/printing/print_job.dart';
import '../../script_editor/ui/planning/printing/printout_pdf_exporter.dart';
import '../domain/cue_list.dart';

/// Sets the cues of the published script as the editor prints them and opens
/// the print dialog of the system.
Future<void> printCueList(
  List<CueScene> scenes, {
  required String title,
  int? edition,
}) => printJob(cueListJob(scenes, title: title, edition: edition));

PrintJob cueListJob(
  List<CueScene> scenes, {
  required String title,
  int? edition,
}) => PrintJob(
  kind: PrintKind.cues,
  title: title,
  played: const ScriptSource(productionId: ''),
  cues: scenes,
  edition: edition,
);
