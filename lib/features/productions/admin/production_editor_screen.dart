import 'package:flutter/material.dart';

import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/feedback.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../casting/domain/casting.dart';
import '../../casting/ui/casting_screen.dart';
import '../../scripts/data/script_writing.dart';
import '../../scripts/ui/new_script_screen.dart';
import '../../scripts/ui/open_editor.dart';
import '../../scripts/ui/writing_actions.dart';
import 'ensembles_admin_screen.dart';

/// Creates or edits a production. After creating one, the route pops with
/// the new production's id (null while it still waits for a connection), so
/// the caller can continue in its editor.
class ProductionEditorScreen extends StatefulWidget {
  const ProductionEditorScreen({
    super.key,
    required this.controller,
    this.production,
  });
  final AppController controller;
  final JsonMap? production;
  @override
  State<ProductionEditorScreen> createState() => _ProductionEditorScreenState();
}

class _ProductionEditorScreenState extends State<ProductionEditorScreen> {
  late final TextEditingController _title, _subtitle;
  // Casting changes elsewhere raise the version; it is re-read on return.
  late int _version;
  final _titleField = GlobalKey();
  final _titleFocus = FocusNode();
  bool _busy = false, _saving = false, _touched = false;

  /// Why the server refused to save; shown in the bar until the next try.
  String? _error;

  bool get _titleMissing => _title.text.trim().isEmpty;

  /// Title or subtitle differ from what was saved.
  bool get _dirty =>
      !_busy &&
      (_title.text != textValue(widget.production?['title']) ||
          _subtitle.text != textValue(widget.production?['subtitle']));

  @override
  void initState() {
    super.initState();
    // Typing builds only the field and the bar again.
    _title = TextEditingController(text: textValue(widget.production?['title']))
      ..addListener(
        () => _touched |= _title.text != textValue(widget.production?['title']),
      );
    _subtitle = TextEditingController(
      text: textValue(widget.production?['subtitle']),
    );
    _version = intValue(widget.production?['version'] ?? 1);
  }

  JsonMap? get _current => widget.controller.productionRecords
      .where((p) => p['id'] == widget.production?['id'])
      .firstOrNull;

  Future<void> _openCasting() async {
    final id = textValue(widget.production?['id']);
    final before = intValue(_current?['version'] ?? _version);
    await openPage(
      context,
      CastingScreen(controller: widget.controller, productionId: id),
    );
    final after = intValue(_current?['version'] ?? _version);
    // Only casting changes made meanwhile are adopted; other edits still conflict.
    if (mounted && before == _version) setState(() => _version = after);
  }

  /// Same record as the casting; a changed version is adopted like there.
  Future<void> _openEnsemble() async {
    final id = textValue(widget.production?['id']);
    final before = intValue(_current?['version'] ?? _version);
    await openPage(
      context,
      EnsemblesAdminScreen(controller: widget.controller, productionId: id),
    );
    final after = intValue(_current?['version'] ?? _version);
    if (mounted && before == _version) setState(() => _version = after);
  }

  @override
  void dispose() {
    _title.dispose();
    _subtitle.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_titleMissing || _busy) return;
    final known = widget.controller.productionRecords
        .map((p) => p['id'])
        .toSet();
    // The route pops before the confirmation shows.
    final messenger = ScaffoldMessenger.of(context);
    final isNew = widget.production?['id'] == null;
    setState(() {
      _busy = _saving = true;
      _error = null;
    });
    try {
      final outcome = await widget.controller.performAction({
        'action': 'production.save',
        'id': widget.production?['id'],
        'version': _version,
        'title': _title.text,
        'subtitle': _subtitle.text,
      });
      void confirm() => messenger.showSnackBar(
        SnackBar(
          content: Text(
            outcomeText(
              outcome,
              done: isNew ? 'Produktion angelegt.' : 'Produktion gespeichert.',
              queued: 'Produktion vorgemerkt – wird bei Verbindung gesendet.',
            ),
          ),
        ),
      );
      if (!isNew) {
        // Nothing to read so far.
        if (!_script.isUnpublished) {
          await widget.controller.loadScript(_script.id);
        }
        if (mounted) {
          Navigator.pop(context);
          confirm();
        }
        return;
      }
      // The new production has an id once the server took it.
      final created = widget.controller.productionRecords
          .map((p) => p['id'])
          .where((id) => !known.contains(id))
          .map((id) => textValue(id))
          .singleOrNull;
      if (mounted) {
        Navigator.pop(context, created);
        confirm();
      }
    } catch (e) {
      if (mounted) setState(() => _error = userMessage(e));
    } finally {
      if (mounted) setState(() => _busy = _saving = false);
    }
  }

  Future<void> _archive() async {
    final production = widget.production;
    if (production == null) return;
    final id = textValue(production['id']);
    final archive = production['archived'] != true;
    final title = textValue(production['title']);
    if (archive &&
        !await confirmDestructive(
          context,
          title: 'Ins Archiv verschieben?',
          message:
              '„$title“ verschwindet für alle aus dem Reiter „Drehbuch“ und '
              'steht danach im Drehbucharchiv.'
              '${_dirty ? ' Ungespeicherte Änderungen gehen dabei verloren.' : ''}',
          confirmLabel: 'Archivieren',
        )) {
      return;
    }
    if (!mounted) return;
    // The route pops before the confirmation shows.
    final messenger = ScaffoldMessenger.of(context);
    final controller = widget.controller;
    setState(() => _busy = true);
    try {
      final outcome = await controller.setProductionArchived(id, archive);
      if (!mounted) return;
      Navigator.pop(context);
      final done = archive
          ? '„$title“ archiviert.'
          : '„$title“ aus dem Archiv zurückgeholt.';
      final message = outcomeText(
        outcome,
        done: done,
        queued: '$done Wird bei Verbindung gesendet.',
      );
      if (!archive) {
        messenger.showSnackBar(SnackBar(content: Text(message)));
        return;
      }
      showActionMessage(
        messenger,
        message,
        actionLabel: 'Rückgängig',
        onAction: () =>
            controller.setProductionArchived(id, false).catchError((Object e) {
              messenger.showSnackBar(SnackBar(content: Text(userMessage(e))));
              return ActionOutcome.synced;
            }),
      );
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Limiting the events without an audience needs a server that can do
  /// it; archived productions have no upcoming events to limit.
  bool get _canScopeEvents =>
      widget.production != null &&
      (_current ?? widget.production)!['archived'] != true &&
      widget.controller.supports('productionScopeEvents');

  /// Asks the server how many events would change, confirms with the admin
  /// and then limits them silently (no push, no email) to the ensemble.
  Future<void> _scopeEvents() async {
    final id = textValue(widget.production?['id']);
    final title = textValue((_current ?? widget.production)?['title']);
    final controller = widget.controller;
    if (controller.isOffline) {
      showProblem(context, 'Dafür wird eine Verbindung zum Server benötigt.');
      return;
    }
    setState(() => _busy = true);
    try {
      final preview = await controller.performActionWithResult({
        'action': 'production.scopeEvents',
        'productionId': id,
        'dryRun': true,
      });
      final data = preview.data;
      if (preview.outcome == ActionOutcome.queued || data == null) {
        throw 'Die Termine konnten gerade nicht geprüft werden. Bitte mit '
            'Verbindung erneut versuchen.';
      }
      if (!mounted) return;
      final count = intValue(data['updated']);
      final people = intValue(data['ensembleSize']);
      if (count == 0) {
        showDone(
          context,
          'Alle Termine dieses Stücks haben bereits eine Zielgruppe.',
        );
        return;
      }
      final events = count == 1
          ? '1 Termin ohne Zielgruppe gilt'
          : '$count Termine ohne Zielgruppe gelten';
      final confirmed = await confirmAction(
        context,
        title: 'Termine nur fürs Ensemble?',
        message:
            '$events künftig nur für das Ensemble von „$title“ (aktuell '
            '${people == 1 ? '1 Person' : '$people Personen'}). Wer nicht '
            'dazugehört, sieht diese Termine nicht mehr. Es werden keine '
            'Benachrichtigungen verschickt.'
            '${people == 0 ? '\n\nAchtung: Das Ensemble ist noch leer. Bis die '
                      'Besetzung eingetragen ist, sieht niemand ohne '
                      'Admin-Rechte diese Termine.' : ''}',
        confirmLabel: 'Nur fürs Ensemble',
        scrollable: true,
        destructive: people == 0,
      );
      if (!confirmed || !mounted) return;
      final result = await controller.performActionWithResult({
        'action': 'production.scopeEvents',
        'productionId': id,
      });
      if (!mounted) return;
      final updated = intValue(result.data?['updated'], count);
      showDone(
        context,
        outcomeText(
          result.outcome,
          done: updated == 1
              ? '1 Termin angepasst.'
              : '$updated Termine angepasst.',
          queued: 'Änderung vorgemerkt – wird bei Verbindung gesendet.',
        ),
      );
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Production get _script => Production.fromJson(_current ?? widget.production!);

  /// The way to the script, with a button of its own; nothing with servers
  /// without the editor.
  Widget? _scriptRow() {
    if (!widget.controller.canEditScripts) return null;
    final script = _script;
    if (script.scriptLeft) {
      return SheetRow(
        key: const ValueKey('production-editor-reopen'),
        icon: Icons.edit_document,
        title: 'Drehbuch weiterführen',
        subtitle:
            'Ausgabe ${script.scriptEdition} · der Autor kann es gerade nicht '
            'bearbeiten',
        onTap: _busy ? null : _reopen,
      );
    }
    if (script.scriptClosed) {
      return SheetRow(
        key: const ValueKey('production-editor-closed'),
        icon: Icons.edit_document,
        title: 'Drehbuch',
        subtitle: 'Ausgabe ${script.scriptEdition} · daran schreibt der Autor',
      );
    }
    if (script.isAppScript) {
      return _writingRow(
        key: const ValueKey('production-editor-script'),
        subtitle: script.isUnpublished
            ? 'Entwurf, noch nicht veröffentlicht'
            : 'Ausgabe ${script.scriptEdition}',
        action: 'Drehbuch öffnen',
        onTap: () => openScriptEditor(context, widget.controller, script.id),
      );
    }
    if (script.hasNoScript) {
      return _writingRow(
        key: const ValueKey('production-editor-start'),
        subtitle: seenUntilPublished(widget.controller),
        action: 'Drehbuch schreiben',
        onTap: () => writeScript(context, widget.controller, script.id),
      );
    }
    if (!script.isLegacyScript || widget.controller.user?.isAdmin != true) {
      return null;
    }
    return SheetRow(
      key: const ValueKey('production-editor-takeover'),
      icon: Icons.move_to_inbox_outlined,
      title: 'In die App übernehmen',
      subtitle:
          'Danach wird das Drehbuch hier geschrieben, nicht mehr in der '
          'Tabelle.',
      onTap: _busy ? null : _takeOver,
    );
  }

  Widget _writingRow({
    required Key key,
    required String subtitle,
    required String action,
    required VoidCallback onTap,
  }) => SheetRow(
    key: key,
    icon: Icons.edit_document,
    title: 'Drehbuch',
    strong: true,
    subtitle: subtitle,
    trailing: const SizedBox.shrink(),
    below: FilledButton.icon(
      onPressed: _busy ? null : onTap,
      icon: const Icon(Icons.edit_outlined, size: 20),
      label: Text(action),
    ),
    onTap: _busy ? null : onTap,
  );

  /// A production is there for everybody at once. Who only wants to write
  /// gets a play of their own instead, with the title typed so far.
  Future<void> _writeInstead() async {
    final page = Navigator.of(context), controller = widget.controller;
    final id = await openPage<String>(
      context,
      NewScriptScreen(controller: controller, title: _title.text.trim()),
    );
    if (id == null || !mounted) return;
    page.pop();
    await goOnWriting(page.context, controller, id);
  }

  Future<void> _deleteDraft() async {
    final whole = _script.scriptDraft;
    setState(() => _busy = true);
    try {
      final gone = await deleteDraft(context, widget.controller, _script.id);
      // The play went with it.
      if (gone && whole && mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reopen() async {
    final controller = widget.controller, script = _script;
    final confirmed = await confirmAction(
      context,
      title: 'Drehbuch weiterführen?',
      message:
          'Danach schreiben alle an „${script.title}“ weiter, die Drehbücher '
          'bearbeiten dürfen. Es beginnt beim Text der Ausgabe '
          '${script.scriptEdition}.\n\n'
          'Was noch nicht veröffentlicht ist, bleibt verschlossen und dem '
          'Autor erhalten.',
      confirmLabel: 'Weiterführen',
      scrollable: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await controller.reopenScript(script.id);
      await controller.refresh(silent: true);
      if (mounted) showDone(context, 'Das Drehbuch lässt sich weiterführen.');
    } catch (e) {
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _takeOver() async {
    final controller = widget.controller, script = _script;
    if (controller.isOffline) {
      showProblem(context, 'Dafür wird eine Verbindung zum Server benötigt.');
      return;
    }
    final confirmed = await confirmAction(
      context,
      title: 'Drehbuch in die App übernehmen?',
      message:
          'Übernommen wird der zuletzt importierte Stand. Danach wird '
          '„${script.title}“ nur noch in der App geschrieben: Änderungen in '
          'der Tabelle kommen nicht mehr an, und ein erneuter Import ist '
          'nicht möglich.\n\n'
          'Notizen, Lesezeichen, Kommentare, Besetzung und die Szenen der '
          'Termine bleiben.\n\n'
          'Die Übernahme lässt sich nicht zurücknehmen.',
      confirmLabel: 'Übernehmen',
      scrollable: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    final before = intValue(_current?['version'] ?? _version);
    // It may have arrived without an answer, so the page looks either way.
    Future<void> reload() async {
      try {
        await controller.refresh();
        await controller.loadScript(script.id);
      } catch (_) {
        // The next sync brings it; what the server said counts here.
      }
    }

    try {
      final answer = await controller.takeOverScript(script.id);
      await reload();
      if (!mounted) return;
      // The takeover is no other edit of the title.
      final after = intValue(_current?['version'] ?? _version);
      if (before == _version) _version = after;
      final notes = jsonList(answer['notes']).map(jsonMap).toList();
      if (notes.isEmpty) {
        showDone(context, 'Drehbuch übernommen.');
        return;
      }
      final open = await showDialog<bool>(
        context: context,
        builder: (_) => _TakeoverReport(notes),
      );
      if (open == true && mounted) {
        await openScriptEditor(context, controller, script.id);
      }
    } catch (e) {
      await reload();
      if (mounted) showProblem(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The production's casting and ensemble, which are saved on their own
  /// pages.
  Widget _links() {
    final cast = ProductionCast.fromRecord(_current ?? widget.production!);
    final open = cast.roles.length - cast.castCount;
    return RowSheet(
      children: [
        SheetRow(
          key: const ValueKey('production-editor-casting'),
          icon: Icons.groups_outlined,
          title: 'Besetzung & Team',
          subtitle: cast.roles.isEmpty
              ? 'Regie und Team zuordnen'
                    '${cast.awaitsRoles ? ' · Rollen nach der ersten Ausgabe' : ''}'
              : '${cast.castCount} von ${cast.roles.length} '
                    '${cast.roles.length == 1 ? 'Rolle' : 'Rollen'} besetzt'
                    '${open > 0 ? ' · $open offen' : ''}',
          onTap: _busy ? null : _openCasting,
        ),
        SheetRow(
          key: const ValueKey('production-editor-ensemble'),
          icon: Icons.diversity_3_outlined,
          title: 'Ensemble & Verteiler',
          subtitle:
              '${Fmt.count(cast.ensemble.length, 'Person', 'Personen')} · '
              'wer zum Stück gehört und warum',
          onTap: _busy ? null : _openEnsemble,
        ),
      ],
    );
  }

  Widget _actions() {
    final archived = widget.production!['archived'] == true;
    return RowSheet(
      children: [
        if (_canScopeEvents)
          SheetRow(
            key: const ValueKey('production-editor-scope-events'),
            icon: Icons.group_work_outlined,
            title: 'Termine nur fürs Ensemble',
            subtitle:
                'Kommende Termine dieses Stücks ohne Zielgruppe gelten danach '
                'nur noch für das Ensemble. Ohne Benachrichtigung.',
            onTap: _busy ? null : _scopeEvents,
          ),
        SheetRow(
          icon: archived
              ? Icons.unarchive_outlined
              : Icons.inventory_2_outlined,
          title: archived ? 'Aus Archiv zurückholen' : 'Ins Archiv verschieben',
          subtitle: archived
              ? 'Steht danach wieder für alle im Reiter „Drehbuch“.'
              : 'Verschwindet für alle aus dem Reiter „Drehbuch“.',
          trailing: const SizedBox.shrink(),
          onTap: _busy ? null : _archive,
        ),
        if (widget.controller.canEditScripts && _script.canDeleteScript)
          SheetRow(
            key: const ValueKey('production-editor-delete-draft'),
            icon: Icons.delete_outline,
            title: 'Entwurf löschen',
            subtitle: _script.scriptDraft
                ? 'Löscht das Stück mit seinem Drehbuch endgültig.'
                : 'Löscht nur das Drehbuch. Das Stück bleibt.',
            trailing: const SizedBox.shrink(),
            onTap: _busy ? null : _deleteDraft,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.production == null;
    return EditorPage(
      controller: widget.controller,
      title: isNew ? 'Produktion anlegen' : 'Produktion bearbeiten',
      listenable: Listenable.merge([_title, _subtitle]),
      status: () => EditorStatus(
        dirty: _dirty,
        isNew: isNew,
        saving: _saving,
        missing: _titleMissing
            ? EditorGap('Titel', field: _titleField, focus: _titleFocus)
            : null,
        error: _error,
      ),
      saveLabel: isNew ? 'Produktion anlegen' : 'Speichern',
      onSave: _save,
      children: (context) => [
        if (!isNew) ...[
          if (_scriptRow() case final script?) ...[
            RowSheet(children: [script]),
            const SizedBox(height: StageSpace.m),
          ],
          _links(),
          const SizedBox(height: StageSpace.xl),
        ],
        EditorFields(
          children: [
            ListenableBuilder(
              key: _titleField,
              listenable: _title,
              builder: (context, _) => TextField(
                controller: _title,
                focusNode: _titleFocus,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Titel',
                  errorText: _titleMissing && _touched
                      ? 'Bitte einen Titel eingeben.'
                      : null,
                ),
              ),
            ),
            TextField(
              controller: _subtitle,
              decoration: const InputDecoration(labelText: 'Untertitel'),
            ),
          ],
        ),
        if (isNew) ...[
          const SizedBox(height: StageSpace.l),
          const Text(
            'Nach dem Speichern kannst du Rollen besetzen sowie Regie und Team '
            'zuordnen.',
          ),
          if (widget.controller.canEditScripts) ...[
            const SizedBox(height: StageSpace.l),
            RowSheet(
              children: [
                SheetRow(
                  key: const ValueKey('production-editor-write'),
                  icon: Icons.edit_document,
                  title: 'Lieber ein neues Stück schreiben',
                  subtitle: seenUntilPublished(widget.controller),
                  onTap: _saving ? null : _writeInstead,
                ),
              ],
            ),
          ],
        ],
      ],
      aside: isNew ? null : (context) => [_actions()],
    );
  }
}

/// What was odd about the script in the table; nothing of it was left out.
class _TakeoverReport extends StatelessWidget {
  const _TakeoverReport(this.notes);
  final List<JsonMap> notes;

  /// The rows of the table a note is about, not more than fit in a line.
  static String? _rows(JsonMap note) {
    final rows = jsonList(note['rows']);
    if (rows.isEmpty) return null;
    final shown = rows.take(8).join(', ');
    return '${rows.length == 1 ? 'Tabellenzeile' : 'Tabellenzeilen'} $shown'
        '${rows.length > 8 ? ' …' : ''}';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Drehbuch übernommen'),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Das ist dabei aufgefallen. Es ist nichts verloren.'),
        for (final note in notes) ...[
          const SizedBox(height: StageSpace.m),
          Text(textValue(note['text'])),
          if (_rows(note) case final rows?) Text(rows, style: StageText.note),
        ],
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, true),
        child: const Text('Im Editor öffnen'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Fertig'),
      ),
    ],
  );
}
