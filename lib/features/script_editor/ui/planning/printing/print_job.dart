import '../../../../scripts/domain/cue_list.dart';
import '../../../domain/planning/ensemble_plan.dart';
import '../../../domain/planning/page_format.dart';
import '../../../domain/script_source.dart';
import '../../../domain/story/story_dossier.dart';

enum PrintKind {
  manuscript('Manuskript'),
  parts('Rollenheft'),
  cues('Cue-Liste'),
  ensemble('Ensemble'),
  dossier(StoryDossier.name);

  const PrintKind(this.label);
  final String label;
}

/// What is to be printed; the setting itself loads with the PDF tools.
class PrintJob {
  const PrintJob({
    required this.kind,
    required this.title,
    this.subtitle = '',
    required this.played,
    this.draft,
    this.withCues = true,
    this.format = const PageFormat(),
    this.roleIds,
    this.duplex = false,
    this.kinds,
    this.apart = false,
    this.cues,
    this.edition,
    this.dossier,
    this.ensemble,
  });
  final PrintKind kind;
  final String title;

  /// Below the title of the manuscript.
  final String subtitle;

  /// The script without what lies in the store.
  final ScriptSource played;

  /// The day of printing, as long as this is not what the ensemble reads.
  final DateTime? draft;

  /// Manuscript: light, sound and the like between the lines.
  final bool withCues;

  /// Manuscript: the page the author measures the play by.
  final PageFormat format;

  /// Booklets: the roles, null for everyone who speaks. With [duplex] each
  /// begins on a sheet of its own when both sides are printed.
  final Set<String>? roleIds;
  final bool duplex;

  /// Cue sheets: the categories, null for all; [apart] gives each its own.
  final Set<BlockKind>? kinds;
  final bool apart;

  /// Cue sheets for whoever reads the published script: its cues, which then
  /// need neither [played] nor [kinds], and its edition.
  final List<CueScene>? cues;
  final int? edition;

  /// The story in order; only [PrintKind.dossier] needs it, and nothing else.
  final StoryDossier? dossier;

  /// The type of the manuscript: 'Arial, 11 pt'.
  String get typeName {
    final size = '${format.size}'.replaceFirst(RegExp(r'\.0$'), '');
    return '${format.font.label}, ${size.replaceAll('.', ',')} pt';
  }

  /// Who is what in which scene; only [PrintKind.ensemble] needs it.
  final ({EnsemblePlan plan, bool byScene})? ensemble;

  /// A name for the file that every system takes.
  String get fileName {
    final role = kind == PrintKind.parts && roleIds?.length == 1
        ? played.roles.where((r) => roleIds!.contains(r.id)).firstOrNull
        : null;
    final what = role == null ? kind.label : '${kind.label} ${role.name}';
    final version = draft != null
        ? ' (Entwurf)'
        : edition != null
        ? ' (Ausgabe $edition)'
        : '';
    final name = '$title – $what$version'
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return '$name.pdf';
  }
}
