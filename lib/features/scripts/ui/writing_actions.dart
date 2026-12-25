import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../data/api_client.dart';
import '../../../shared/feedback.dart';
import '../../../shared/format.dart';
import '../data/script_writing.dart';
import 'open_editor.dart';

/// Plays with a request on its way: a second tap does nothing.
final _busy = <String>{};

/// Who gets to see a script the member begins, before it is published.
String seenUntilPublished(AppController controller) => controller.writesInSecret
    ? 'Nur du siehst es, bis du es veröffentlichst oder etwas davon freigibst.'
    : 'Bis du es veröffentlichst, sehen es nur alle, die Drehbücher '
          'bearbeiten.';

/// Opens the editor of one of the member's own plays. Asks the server again
/// afterwards: their list has the one written in last first.
Future<void> goOnWriting(
  BuildContext context,
  AppController controller,
  String productionId,
) async {
  await openScriptEditor(context, controller, productionId);
  await controller.refresh(silent: true);
}

/// Opens the editor of a play. One without a script gets an empty one first,
/// see [seenUntilPublished].
Future<void> writeScript(
  BuildContext context,
  AppController controller,
  String productionId,
) async {
  if (!controller.canStartScript(productionId)) {
    return openScriptEditor(context, controller, productionId);
  }
  if (!_busy.add(productionId)) return;
  // The row that was tapped moves to the drafts meanwhile.
  final page = Navigator.of(context).context;
  final route = ModalRoute.of(context);
  try {
    await controller.startScript(productionId);
    await controller.refresh();
  } catch (e) {
    if (page.mounted) showProblem(page, e);
    return;
  } finally {
    _busy.remove(productionId);
  }
  if (!page.mounted || route?.isCurrent == false) return;
  await goOnWriting(page, controller, productionId);
}

/// Deletes a script that was never published, after a question. True once it
/// is gone.
Future<bool> deleteDraft(
  BuildContext context,
  AppController controller,
  String productionId,
) async {
  final production = controller.productionById(productionId);
  if (production == null || !_busy.add(productionId)) return false;
  final page = Navigator.of(context).context;
  try {
    final draft = await controller.scriptDraft(productionId);
    if (!page.mounted) return false;
    if (!draft.canDelete) {
      showProblem(
        page,
        draft.published
            ? '„${production.title}“ ist inzwischen veröffentlicht und lässt '
                  'sich nicht mehr löschen.'
            : production.scriptSecret
            ? 'Löschen kann diesen Entwurf nur, wem er gehört.'
            : 'Löschen können diesen Entwurf nur Admins und wer ihn angelegt '
                  'hat.',
      );
      if (draft.published) await controller.refresh();
      return false;
    }
    final content = draft.lines == 0
        ? 'Darin steht noch kein Text.'
        : 'Darin stehen ${Fmt.count(draft.scenes, 'Szene', 'Szenen')} mit '
              '${Fmt.count(draft.lines, 'Zeile', 'Zeilen')}.';
    final confirmed = await confirmDestructive(
      page,
      title: 'Entwurf löschen?',
      message: [
        production.scriptDraft
            ? '„${production.title}“ verschwindet für alle. $content'
            : 'Das Drehbuch zu „${production.title}“ verschwindet für alle. '
                  '$content Das Stück selbst bleibt, mit Terminen, Team und '
                  'Galerien.',
        if (draft.editors.isNotEmpty)
          'Gerade daran: ${draft.editors.join(', ')}.',
        'Das lässt sich nicht rückgängig machen.',
      ].join('\n\n'),
      confirmLabel: 'Löschen',
      scrollable: true,
    );
    if (!confirmed) return false;
    try {
      await controller.deleteScriptDraft(productionId, seq: draft.seq);
      await controller.refresh();
    } catch (e) {
      await controller.refresh();
      // It may be gone already: deleted without an answer, or by somebody else.
      if ((e is! ApiException || e.statusCode != 404) &&
          controller.productionById(productionId)?.isAppScript == true) {
        if (page.mounted) showProblem(page, e);
        return false;
      }
    }
    if (page.mounted) showDone(page, 'Entwurf gelöscht.');
    return true;
  } catch (e) {
    if (page.mounted) showProblem(page, e);
    if (e is ApiException && e.statusCode == 404) await controller.refresh();
    return false;
  } finally {
    _busy.remove(productionId);
  }
}
