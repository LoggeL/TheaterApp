import 'dart:convert';

import '../../../core/account_permissions.dart';
import '../../../core/app_controller.dart';
import '../../../core/ids.dart';
import '../../../core/json.dart';
import '../../../data/api_client.dart';
import '../../script_editor/domain/script_ops.dart';
import '../../script_editor/domain/script_source.dart';
import '../domain/production.dart';
import '../domain/script_document.dart';

/// A new id in the form of a UUID, for lines and packages of changes.
String newScriptId() {
  final h = randomHex();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-4${h.substring(13, 16)}-'
      'a${h.substring(17, 20)}-${h.substring(20)}';
}

/// A script before its first edition: who may delete it, and what would go.
typedef ScriptDraft = ({
  bool canDelete,
  bool published,
  int seq,
  int scenes,
  int lines,
  List<String> editors,
});

/// Writing scripts in the app, as far as it happens outside the editor.
extension ScriptWriting on AppController {
  /// The server keeps the scripts itself and the member may write them.
  bool get canEditScripts =>
      supports('scriptEditor') && user?.can(scriptPermission) == true;

  /// The server can publish a subset of scenes as a regular edition.
  bool get canPublishPartial => supports('partialPublish');

  /// A script begun by the member is theirs alone until it is published.
  bool get writesInSecret =>
      canEditScripts &&
      supports('storyShares') &&
      user?.can(authorPermission) == true;

  /// Scripts of the old service have to be taken over first, and what others
  /// keep to themselves is not for the member to edit.
  bool canEditScript(String productionId) =>
      canEditScripts &&
      switch (productionById(productionId)) {
        final play? => play.isAppScript && !play.scriptClosed,
        null => false,
      };

  /// The cues of a published play, but not its text: for the crew, and for
  /// whoever may edit scripts, also one that others keep to themselves.
  bool canEditCues(String productionId) =>
      switch (productionById(productionId)) {
        final play? when play.isAppScript && play.scriptEdition != null =>
          canEditScript(productionId) ||
              supports('cueEditing') &&
                  !play.archived &&
                  user?.can(cuesPermission) == true,
        _ => false,
      };

  /// The play has no script at all, neither here nor in the old service.
  bool canStartScript(String productionId) =>
      canEditScripts && productionById(productionId)?.hasNoScript == true;

  /// The plays the member writes, published or not, the one written in last
  /// first.
  List<Production> get ownPlays => !canEditScripts
      ? const []
      : ([
          for (final p in activeProductions)
            if (p.isOwnScript) p,
        ]..sort((a, b) {
          final last = _lastEdit(b).compareTo(_lastEdit(a));
          return last != 0 ? last : a.title.compareTo(b.title);
        }));

  /// Nobody has published the play, and it began with its script: then its
  /// title is up to the one it belongs to.
  bool canRename(Production play) =>
      canEditScripts &&
      play.isOwnScript &&
      play.scriptDraft &&
      play.isUnpublished;

  static DateTime _lastEdit(Production p) =>
      p.scriptEditedAt ?? p.createdAt ?? DateTime.utc(0);

  String _script(String productionId, String what) =>
      '/productions/${Uri.encodeComponent(productionId)}/script/$what';

  /// Creates a draft and returns its id. The same [requestId] creates it once.
  Future<String> createScript({
    required String title,
    required String requestId,
  }) async {
    final answer = await remote(
      '/scripts',
      method: 'POST',
      body: {'title': title, 'requestId': requestId},
    );
    final id = textValue(answer['id']);
    if (id.isEmpty) {
      throw const ApiException('Das Stück konnte nicht angelegt werden.');
    }
    return id;
  }

  /// Gives a play without a script an empty one. Changes nothing if it has
  /// one by now.
  Future<void> startScript(String productionId) =>
      remote(_script(productionId, 'start'), method: 'POST', body: const {});

  /// Gives a play another title, see [canRename]. Refused with
  /// `version_conflict` when the play is not the one of [version] any more.
  Future<void> renameScript(
    String productionId, {
    required String title,
    required int version,
  }) => remote(
    _script(productionId, 'title'),
    method: 'PUT',
    body: {'title': title, 'version': version},
  );

  /// What there is to know before a script is deleted.
  Future<ScriptDraft> scriptDraft(String productionId) async {
    final answer = await remote(_script(productionId, 'source'));
    final source = jsonMap(answer['source']);
    return (
      canDelete: answer['canDelete'] == true,
      published: answer['status'] == 'published',
      seq: intValue(source['seq']),
      scenes: jsonList(source['scenes']).length,
      lines: jsonList(source['blocks']).length,
      editors: [
        for (final e in jsonList(answer['editors']).map(jsonMap))
          textValue(e['name']),
      ],
    );
  }

  /// Deletes a script nobody has published, for good, as it was at [seq]. A
  /// play that was created with it goes as well.
  Future<void> deleteScriptDraft(String productionId, {required int seq}) =>
      remote(
        _script(productionId, 'draft'),
        method: 'DELETE',
        body: {'seq': seq},
      );

  /// Lets all who edit scripts go on with a published play whose author is
  /// gone, from its last edition.
  Future<void> reopenScript(String productionId) =>
      remote(_script(productionId, 'reopen'), method: 'POST', body: const {});

  /// Moves a script of the old service into the app, for good. Returns what
  /// the server has to say about it.
  Future<JsonMap> takeOverScript(String productionId) =>
      remote(_script(productionId, 'takeover'), method: 'POST', body: const {});
}

/// What became of a change made in the reader.
enum LiveOutcome {
  saved,

  /// Somebody else changed the same; see [LiveScript.theirs].
  conflict,

  /// The line is gone from the script that is being written, or, for whoever
  /// may only change cues, from the published one.
  missing,
}

/// Small changes out of the reader, which everybody sees at once: they go
/// into the script being written and into the published one. Made for one
/// change and its further attempts.
class LiveScript {
  LiveScript(this.controller, this.productionId)
    : cuesOnly = !controller.canEditScript(productionId);
  final AppController controller;
  final String productionId;

  /// The member may change cues and nothing else. They know the published
  /// version alone, and the server tells them about no other.
  final bool cuesOnly;

  Future<ScriptSource>? _source;

  /// The fields that were sent without an answer, and the package they went in.
  JsonMap? _unanswered;
  String? _batchId, _batch;

  /// The line as it is now, after [LiveOutcome.conflict].
  SourceBlock? theirs;

  /// The script being written; fetched once.
  Future<ScriptSource> source({bool fresh = false}) {
    if (!fresh) {
      if (_source case final known?) return known;
    }
    final loading = controller
        .remote(controller._script(productionId, 'source'))
        .then((answer) => ScriptSource.fromJson(jsonMap(answer['source'])));
    _source = loading;
    // The next one who asks tries again.
    loading.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_source, loading)) _source = null;
      },
    );
    return loading;
  }

  Future<SourceBlock?> block(String id, {bool fresh = false}) async {
    if (!cuesOnly) {
      return (await source(
        fresh: fresh,
      )).blocks.where((b) => b.id == id).firstOrNull;
    }
    if (fresh) await controller.loadScript(productionId);
    return switch (controller.scripts[productionId]?.cues
        .where((c) => c.id == id)
        .firstOrNull) {
      final cue? => asRead(cue),
      null => null,
    };
  }

  /// [cue] as the reader shows it.
  static SourceBlock asRead(ScriptCue cue) => SourceBlock(
    id: cue.id,
    sceneId: cue.sceneId,
    kind: BlockKind.parse(cue.kind),
    text: cue.text,
    microphone: cue.microphone,
    rev: 0,
  );

  /// Sets the fields in [set] on the line [base]. The same again after a lost
  /// answer counts once.
  Future<LiveOutcome> change(SourceBlock base, JsonMap set) async {
    if (_unanswered case final sent? when jsonEncode(sent) != jsonEncode(set)) {
      // Written on after a lost answer: did that attempt arrive?
      final now = await block(base.id, fresh: true);
      final json = now?.toJson();
      if (now != null &&
          sent.entries.every(
            (e) => jsonEncode(e.value) == jsonEncode(json![e.key]),
          )) {
        base = now;
      }
    }
    final was = base.toJson();
    return _send({
      ...UpdateOp(EntryType.block, base.id, rev: base.rev, set: set).toJson(),
      // How often the line was changed they do not know, only what it said.
      if (cuesOnly) 'was': {for (final field in set.keys) field: was[field]},
    }, set);
  }

  /// Adds [block] below the line [beside] or, with [before], above it: right
  /// next to it in both versions, wherever they have it. The same again after
  /// a lost answer counts once.
  Future<LiveOutcome> insert(
    SourceBlock block, {
    required String beside,
    bool before = false,
  }) async {
    final fields = {'kind': block.kind.name, 'text': block.text};
    if (_unanswered case final sent?
        when jsonEncode(sent) != jsonEncode(fields)) {
      final now = await this.block(block.id, fresh: true);
      if (now != null) return change(now, fields);
    }
    return _send({
      ...BlockInsert(block, before ? null : beside).toJson(),
      if (before) 'before': beside,
    }, fields);
  }

  Future<LiveOutcome> delete(String id) =>
      _send(BlockDelete([id]).toJson(), null);

  /// Undoes the deletion of [cue], which stood below [above]. The server puts
  /// the line back as each version had it, so nothing unpublished shows.
  Future<LiveOutcome> restore(ScriptCue cue, String? above) =>
      _send(BlockInsert(asRead(cue), above).toJson(), null);

  Future<LiveOutcome> _send(JsonMap json, JsonMap? fields) async {
    final batch = jsonEncode(json);
    if (batch != _batch) {
      _batch = batch;
      _batchId = newScriptId();
    }
    final base = cuesOnly ? 0 : (await source()).seq;
    _unanswered = fields;
    final JsonMap answer;
    try {
      answer = await controller.remote(
        controller._script(productionId, 'ops'),
        method: 'POST',
        body: {
          'batchId': _batchId,
          'base': base,
          'ops': [json],
          'live': true,
        },
      );
    } on ApiException catch (error) {
      // Refused for good, so nothing arrived.
      if (!error.retryable) _unanswered = _batch = null;
      rethrow;
    }
    _unanswered = _batch = null;
    final rejected = jsonList(answer['rejected']).map(jsonMap).firstOrNull;
    if (rejected == null) return LiveOutcome.saved;
    final current = jsonMap(rejected['current']);
    switch (rejected['reason']) {
      case 'conflict' when current.isNotEmpty:
        theirs = SourceBlock.fromJson(current);
        return LiveOutcome.conflict;
      case 'conflict' || 'missing' when current.isEmpty:
        return LiveOutcome.missing;
      // A deleted line comes back only with somebody to speak it.
      case 'missing_role' when fields == null:
        return LiveOutcome.missing;
      // Somebody has already brought the deleted line back.
      case 'exists' when fields == null:
        return LiveOutcome.saved;
      case 'missing' || 'missing_role':
        throw const ApiException(
          'Die gewählten Rollen gibt es nicht mehr. Bitte neu wählen.',
          statusCode: 409,
        );
      default:
        throw const ApiException(
          'So lässt sich die Zeile nicht speichern. Ist der Text zu lang?',
          statusCode: 400,
        );
    }
  }
}
