import '../../../core/json.dart';
import 'script_document.dart';

class ScriptRole {
  const ScriptRole({
    required this.id,
    required this.name,
    this.actor = '',
    this.personId,
    this.directionAliases = const [],
  });
  final String id, name, actor;
  final int? personId;

  /// Alternate names in this production's instructions, never extra speakers.
  final List<String> directionAliases;
  factory ScriptRole.fromJson(JsonMap json) => ScriptRole(
    id: textValue(json['id']),
    name: textValue(json['name']),
    actor: textValue(json['actor']),
    directionAliases: jsonList(
      json['directionAliases'],
    ).whereType<String>().toList(),
    personId: json['personId'] == null ? null : intValue(json['personId']),
  );
  JsonMap toJson() => {
    'id': id,
    'name': name,
    'actor': actor,
    if (directionAliases.isNotEmpty) 'directionAliases': directionAliases,
    'personId': personId,
  };
}

class Production {
  const Production({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.revision = '',
    this.roles = const [],
    this.sceneCount = 0,
    this.premiereAt,
    this.createdAt,
    this.archived = false,
    this.version = 1,
    this.ensemble = const [],
    this.scriptSource = '',
    this.scriptEdition,
    this.scriptDraft = false,
    this.scriptSecret = false,
    this.scriptPrivate = false,
    this.scriptClosed = false,
    this.scriptLeft = false,
    this.canDeleteScript = false,
    this.scriptMine,
    this.scriptEditedAt,
    this.sceneNumbers = const {},
  });
  final String id, title, subtitle, revision;
  final List<ScriptRole> roles;
  final int sceneCount;
  final DateTime? premiereAt, createdAt;
  final bool archived;
  final int version;

  /// Cast, directors and crew added by hand; computed by the server.
  final List<int> ensemble;

  /// Where the script is written: `app`, `legacy` (the old script service) or
  /// empty with servers that do not say.
  final String scriptSource;

  /// The last published edition of a script written in the app.
  final int? scriptEdition;

  /// Never published so far; only sent to those who may write it.
  final bool scriptDraft;

  /// Until it is published, only the author of the script knows of it, and who
  /// writes along; only sent to these.
  final bool scriptSecret;

  /// Published, but what is written since belongs to the author and who writes
  /// along. [scriptPrivate] is sent to these, [scriptClosed] to all others who
  /// edit scripts: for them there is only the edition.
  final bool scriptPrivate, scriptClosed;

  /// The author of a closed script is gone; only sent to admins, who can let
  /// others go on from the edition.
  final bool scriptLeft;

  /// The signed-in member may delete the script, which nobody has published.
  final bool canDeleteScript;

  /// Whether the signed-in member began the script or its story is theirs;
  /// only sent to those who may write it. See [isOwnScript].
  final bool? scriptMine;

  /// When somebody last wrote in a script the member works on. The latest one
  /// comes with its hour only.
  final DateTime? scriptEditedAt;

  /// The numbers of the published scenes whose id is not their number, by id.
  final Map<String, String> sceneNumbers;

  bool get isAppScript => scriptSource == 'app';
  bool get isLegacyScript => scriptSource == 'legacy';

  /// Being written, but there is nothing to read so far: a draft, or a script
  /// begun for a play that was there before. Everybody sees such a play, but
  /// only those who write scripts are told about the script.
  bool get isUnpublished => scriptDraft || isAppScript && scriptEdition == null;

  /// A play of one's own, published or not. Servers before 0.23 only say
  /// which drafts may be deleted, mostly by who began them.
  bool get isOwnScript => isAppScript && (scriptMine ?? canDeleteScript);

  /// With servers that keep the scripts themselves, see [scriptSource].
  bool get hasNoScript => scriptSource.isEmpty && revision.isEmpty;

  static final _yearPattern = RegExp(r'(?:^|\D)((?:19|20)\d{2})(?=\D|$)');

  /// When the production ran, as far as known: the premiere, else the
  /// season in the title or id ("Winterstück 2026" is December 2026).
  /// Null when neither says anything; mirrors `productionSeasonTime` on
  /// the server.
  DateTime? get seasonDate {
    if (premiereAt != null) return premiereAt!.toUtc();
    final label = '$title $id'.toLowerCase();
    final years = _yearPattern
        .allMatches(label)
        .map((match) => int.parse(match.group(1)!))
        .toList();
    if (years.isNotEmpty) {
      years.sort();
      final month = label.contains('winter')
          ? 12
          : label.contains('sommer')
          ? 7
          : 1;
      return DateTime.utc(years.last, month);
    }
    return null;
  }

  DateTime get sortDate =>
      seasonDate ??
      createdAt?.toUtc() ??
      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  static int compareNewestFirst(Production left, Production right) {
    final chronology = right.sortDate.compareTo(left.sortDate);
    if (chronology != 0) return chronology;
    final titleOrder = right.title.toLowerCase().compareTo(
      left.title.toLowerCase(),
    );
    return titleOrder != 0 ? titleOrder : left.id.compareTo(right.id);
  }

  factory Production.fromJson(JsonMap json) => Production(
    id: textValue(json['id']),
    title: textValue(json['title'] ?? json['name']),
    subtitle: textValue(json['subtitle']),
    revision: textValue(json['revision']),
    sceneCount: intValue(json['sceneCount']),
    premiereAt: dateValue(json['premiereAt']),
    createdAt: dateValue(json['createdAt']),
    archived: json['archived'] == true,
    version: intValue(json['version'] ?? 1),
    ensemble: jsonList(json['ensemble']).map(intValue).toList(),
    scriptSource: textValue(json['scriptSource']),
    scriptEdition: json['scriptEdition'] == null
        ? null
        : intValue(json['scriptEdition']),
    scriptDraft: json['scriptDraft'] == true,
    scriptSecret: json['scriptSecret'] == true,
    scriptPrivate: json['scriptPrivate'] == true,
    scriptClosed: json['scriptClosed'] == true,
    scriptLeft: json['scriptLeft'] == true,
    canDeleteScript: json['canDelete'] == true,
    scriptMine: json['scriptMine'] is bool ? json['scriptMine'] as bool : null,
    scriptEditedAt: dateValue(json['scriptEditedAt']),
    sceneNumbers: {
      for (final e in jsonMap(json['sceneNumbers']).entries)
        e.key: textValue(e.value),
    },
    roles: jsonList(
      json['roles'],
    ).map((e) => ScriptRole.fromJson(readJsonMap(e))).toList(),
  );
  Production withScript(ScriptDocument doc) => Production(
    id: id,
    title: title,
    subtitle: subtitle,
    revision: doc.revision,
    roles: doc.roles,
    sceneCount: doc.scenes.length,
    premiereAt: premiereAt,
    createdAt: createdAt,
    archived: archived,
    version: version,
    ensemble: ensemble,
    scriptSource: scriptSource,
    scriptEdition: scriptEdition,
    scriptDraft: scriptDraft,
    scriptSecret: scriptSecret,
    scriptPrivate: scriptPrivate,
    scriptClosed: scriptClosed,
    scriptLeft: scriptLeft,
    canDeleteScript: canDeleteScript,
    scriptMine: scriptMine,
    scriptEditedAt: scriptEditedAt,
    sceneNumbers: sceneNumbers,
  );
  JsonMap toJson() => {
    'id': id,
    'title': title,
    'subtitle': subtitle,
    'revision': revision,
    'roles': roles.map((e) => e.toJson()).toList(),
    'sceneCount': sceneCount,
    'premiereAt': premiereAt?.toUtc().toIso8601String(),
    'createdAt': createdAt?.toUtc().toIso8601String(),
    'archived': archived,
    'version': version,
    'ensemble': ensemble,
    if (scriptSource.isNotEmpty) 'scriptSource': scriptSource,
    'scriptEdition': ?scriptEdition,
    if (scriptDraft) 'scriptDraft': true,
    if (scriptSecret) 'scriptSecret': true,
    if (scriptPrivate) 'scriptPrivate': true,
    if (scriptClosed) 'scriptClosed': true,
    if (scriptLeft) 'scriptLeft': true,
    if (canDeleteScript) 'canDelete': true,
    'scriptMine': ?scriptMine,
    'scriptEditedAt': ?scriptEditedAt?.toUtc().toIso8601String(),
    if (sceneNumbers.isNotEmpty) 'sceneNumbers': sceneNumbers,
  };
}
