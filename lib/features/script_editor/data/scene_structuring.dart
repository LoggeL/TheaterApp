import '../../../core/app_controller.dart';
import '../../../core/json.dart';
import '../domain/free/free_text.dart';
import '../domain/script_source.dart';

/// How far the server is with a scene it puts in order.
sealed class StructureAnswer {
  const StructureAnswer();
  factory StructureAnswer.fromJson(JsonMap json) => switch (json['state']) {
    'done' => StructureLines([
      for (final line in jsonList(json['lines']).map(jsonMap))
        StructuredLine(
          kind: line['kind'] == BlockKind.dialogue.name
              ? BlockKind.dialogue
              : BlockKind.direction,
          role: switch (textValue(line['role']).trim()) {
            '' => null,
            final role => role,
          },
          text: textValue(line['text']),
        ),
    ]),
    'failed' => StructureFailed(textValue(json['reason'])),
    _ => const StructureWaiting(),
  };
}

class StructureWaiting extends StructureAnswer {
  const StructureWaiting();
}

class StructureLines extends StructureAnswer {
  const StructureLines(this.lines);
  final List<StructuredLine> lines;
}

class StructureFailed extends StructureAnswer {
  const StructureFailed(this.reason);

  /// `words`, `timeout` or `failed`.
  final String reason;
}

/// Has the server put a scene in order that is written freely
/// (docs/script-editor.md). It keeps the runs in memory only: one it does not
/// know any more is answered with 404.
extension SceneStructuring on AppController {
  /// Scenes can be written freely.
  bool get writesFreely => supports('scriptDraft');

  String _structure(String productionId, [String job = '']) =>
      '/productions/${Uri.encodeComponent(productionId)}/script/structure'
      '${job.isEmpty ? '' : '/${Uri.encodeComponent(job)}'}';

  /// Begins with [text]; returns the name of the run.
  Future<String> beginStructure(
    String productionId, {
    required String sceneId,
    required String text,
  }) async => textValue(
    (await remote(
      _structure(productionId),
      method: 'POST',
      body: {'sceneId': sceneId, 'text': text},
    ))['job'],
  );

  Future<StructureAnswer> structureAnswer(
    String productionId,
    String job,
  ) async =>
      StructureAnswer.fromJson(await remote(_structure(productionId, job)));

  /// Nobody waits for it any more.
  Future<void> dropStructure(String productionId, String job) async {
    await remote(_structure(productionId, job), method: 'DELETE');
  }
}
