import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../casting/ui/production_overview_screen.dart';
import '../../rehearsal/ui/event_line.dart' show relativeDay;
import '../data/learn_preferences.dart';
import '../data/reader_preferences.dart';
import '../data/script_writing.dart';
import '../domain/scene_numbers.dart';
import '../domain/script_roles.dart';
import 'line_learning_screen.dart';
import 'open_editor.dart';
import 'script_reader_screen.dart';
import 'script_title_dialog.dart';
import 'writing_actions.dart';

/// Opens the script of [productionId], at [sceneId] or where the person
/// stopped reading.
Future<void> openScript(
  BuildContext context,
  AppController controller,
  String productionId, {
  String? sceneId,
}) => openPage(
  context,
  ScriptReaderScreen(
    controller: controller,
    productionId: productionId,
    initialSceneId: sceneId,
  ),
);

/// The short name of a scene, 'Szene 4'; titles are too long for a button.
/// Null as long as its number is not known, see [sceneNumber].
String? sceneName(ScriptDocument? document, String sceneId) {
  final number = sceneNumber(document, sceneId);
  return number == null ? null : 'Szene $number';
}

/// The scene of the last looked-up line: a script has thousands of them.
final _lastScene = Expando<(String, String?)>('lastScene');

/// What the button into a script says: 'Weiterlesen · Szene 4', or [unread]
/// as long as it has not been opened on this device.
String readLabel(
  AppController controller,
  String productionId, {
  String unread = 'Lesen',
}) {
  final cueId =
      controller.preferences[ReaderPreferences.key(productionId, 'lastCueId')];
  if (cueId is! String || cueId.isEmpty) return unread;
  final document = controller.scripts[productionId];
  if (document == null) return 'Weiterlesen';
  var known = _lastScene[document];
  if (known == null || known.$1 != cueId) {
    final sceneId = document.cues
        .where((cue) => cue.id == cueId)
        .firstOrNull
        ?.sceneId;
    known = (cueId, sceneId == null ? null : sceneName(document, sceneId));
    _lastScene[document] = known;
  }
  return known.$2 == null ? 'Weiterlesen' : 'Weiterlesen · ${known.$2}';
}

/// The names of the person's roles in [production]; may be empty.
List<String> _roles(AppController controller, Production production) =>
    cardRoleNames(
      production,
      controller.preferences,
      controller.user?.personId,
    );

/// The current play: read on, learn the lines, see the cast.
class ProductionCard extends StatelessWidget {
  const ProductionCard({
    super.key,
    required this.production,
    required this.controller,
  });
  final Production production;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final id = production.id;
    final roles = _roles(controller, production);
    final learning =
        roles.isNotEmpty ||
        jsonList(
          controller.preferences[LearnPreferences.key(id, 'roles')],
        ).isNotEmpty;
    final cached = controller.scripts.containsKey(id);
    // Those who write see how far the script is; to everybody else it is a
    // play without one.
    final begun = controller.canEditScript(id) && production.isUnpublished;
    final missing = controller.canStartScript(id);
    final outlined = OutlinedButton.styleFrom(
      foregroundColor: Colors.white,
      side: const BorderSide(color: SpotlightCard.outline),
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(
        horizontal: StageSpace.m,
        vertical: StageSpace.s,
      ),
    );
    final learn = OutlinedButton(
      key: ValueKey('production-learn.$id'),
      style: outlined,
      onPressed: () => openPage(
        context,
        LineLearningScreen(controller: controller, productionId: id),
      ),
      child: Text(
        learning ? 'Text lernen' : 'Rolle wählen',
        textAlign: TextAlign.center,
      ),
    );
    final cast = OutlinedButton(
      key: ValueKey('production-cast.$id'),
      style: outlined,
      onPressed: () => openPage(
        context,
        ProductionOverviewScreen(controller: controller, productionId: id),
      ),
      child: const Text('Besetzung', textAlign: TextAlign.center),
    );
    final unreadable = begun || missing;
    void write() => writeScript(context, controller, id);
    return SpotlightCard(
      tone: SpotlightTone.brown,
      eyebrow: switch (roles.length) {
        0 => 'Aktuelles Stück',
        1 => 'Deine Rolle: ${roles.single}',
        _ => 'Deine Rollen: ${roles.join(', ')}',
      },
      title: production.title,
      subtitle: [
        if (production.subtitle.isNotEmpty) production.subtitle,
        [
          if (begun)
            'Drehbuch noch nicht veröffentlicht'
          else if (missing)
            'Noch kein Drehbuch'
          else if (cached)
            'Auf diesem Gerät gespeichert'
          else if (controller.isOffline)
            // The editor keeps a copy of its own.
            controller.canEditScript(id)
                ? 'Lesen nur online möglich'
                : 'Nur online verfügbar'
          else
            'Wird beim Öffnen gespeichert',
          // Many subtitles already say it: „Komödie in 18 Szenen“.
          if (production.sceneCount > 0 &&
              !production.subtitle.contains('Szene'))
            Fmt.count(production.sceneCount, 'Szene', 'Szenen'),
        ].join(' · '),
      ].join('\n'),
      onTap: () => openScript(context, controller, id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            key: ValueKey(
              unreadable ? 'production-edit.$id' : 'production-read.$id',
            ),
            style: FilledButton.styleFrom(
              backgroundColor: StageTheme.orangeDeep,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 48),
            ),
            onPressed: unreadable
                ? write
                : () => openScript(context, controller, id),
            icon: Icon(
              unreadable ? Icons.edit_outlined : Icons.menu_book_outlined,
              size: 20,
            ),
            label: Text(
              missing
                  ? 'Drehbuch schreiben'
                  : begun
                  ? 'Bearbeiten'
                  : readLabel(controller, id),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: StageSpace.s),
          if (unreadable)
            cast
          else if (StageText.isLarge(context)) ...[
            learn,
            const SizedBox(height: StageSpace.s),
            cast,
          ] else
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: learn),
                  const SizedBox(width: StageSpace.s),
                  Expanded(child: cast),
                ],
              ),
            ),
          if (!unreadable && controller.canEditScript(id)) ...[
            const SizedBox(height: StageSpace.s),
            OutlinedButton.icon(
              key: ValueKey('production-edit.$id'),
              style: outlined,
              onPressed: write,
              icon: const Icon(Icons.edit_outlined, size: 20),
              label: const Text('Bearbeiten', textAlign: TextAlign.center),
            ),
          ],
        ],
      ),
    );
  }
}

/// 'heute bearbeitet', 'am 3. Dezember bearbeitet'.
String _editedText(DateTime at, DateTime now) => switch (relativeDay(at, now)) {
  final day && ('heute' || 'gestern') => '$day bearbeitet',
  _ =>
    'am ${(at.year == now.year ? Fmt.dayMonth : Fmt.dayMonthYear).format(at)} '
        'bearbeitet',
};

/// A play of the member, published or not: opens in the editor. The one
/// written in last ([latest]) says so with a button.
class OwnPlayRow extends StatelessWidget {
  const OwnPlayRow({
    super.key,
    required this.production,
    required this.controller,
    this.latest = false,
  });
  final Production production;
  final AppController controller;
  final bool latest;

  @override
  Widget build(BuildContext context) {
    final id = production.id, title = production.title;
    final edited = production.scriptEditedAt?.toLocal();
    void write() => goOnWriting(context, controller, id);
    return SheetRow(
      icon: Icons.edit_document,
      title: title,
      strong: latest,
      subtitle: [
        production.isUnpublished ? 'Entwurf' : 'Veröffentlicht',
        if (edited != null) _editedText(edited, controller.now.toLocal()),
      ].join(' · '),
      trailing: production.canDeleteScript
          ? DraftMenu(
              production: production,
              controller: controller,
              onRename: controller.canRename(production)
                  ? () => changeScriptTitle(context, controller, production)
                  : null,
            )
          : production.isUnpublished
          ? null
          : IconButton(
              key: ValueKey('production-read.$id'),
              tooltip: '„$title“ lesen',
              icon: const Icon(Icons.menu_book_outlined),
              onPressed: () => openScript(context, controller, id),
            ),
      below: !latest
          ? null
          : FilledButton.icon(
              key: const ValueKey('go-on-writing'),
              icon: const Icon(Icons.edit_outlined, size: 20),
              label: const WholeText('Weiterschreiben', style: TextStyle()),
              onPressed: write,
            ),
      onTap: write,
    );
  }
}

/// What there is to do with a draft besides writing it.
class DraftMenu extends StatelessWidget {
  const DraftMenu({
    super.key,
    required this.production,
    required this.controller,
    this.onRename,
  });
  final Production production;
  final AppController controller;

  /// Null where the title is not up to the member.
  final VoidCallback? onRename;

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    key: ValueKey('draft-menu.${production.id}'),
    tooltip: 'Entwurf „${production.title}“ verwalten',
    onSelected: (action) => action(),
    itemBuilder: (_) => [
      if (onRename case final rename?)
        PopupMenuItem(value: rename, child: const Text('Titel ändern')),
      PopupMenuItem(
        value: () => deleteDraft(context, controller, production.id),
        child: const Text('Entwurf löschen'),
      ),
    ],
  );
}

/// A script somebody else has begun and nobody has published so far: opens
/// in the editor.
class DraftRow extends StatelessWidget {
  const DraftRow({
    super.key,
    required this.production,
    required this.controller,
  });
  final Production production;
  final AppController controller;

  @override
  Widget build(BuildContext context) => SheetRow(
    icon: Icons.edit_document,
    title: production.title,
    subtitle: production.scriptSecret
        ? 'Du schreibst mit'
        : 'Noch nicht veröffentlicht',
    trailing: production.canDeleteScript
        ? DraftMenu(production: production, controller: controller)
        : null,
    onTap: () => openScriptEditor(context, controller, production.id),
  );
}

/// Any other play as a row of a sheet: the script opens right away.
class ProductionRow extends StatelessWidget {
  const ProductionRow({
    super.key,
    required this.production,
    required this.controller,
  });
  final Production production;
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final missing = controller.canStartScript(production.id);
    final roles = _roles(controller, production);
    final cached = controller.scripts.containsKey(production.id);
    final line = [
      if (roles.isNotEmpty) roles.join(', '),
      if (production.sceneCount > 0)
        Fmt.count(production.sceneCount, 'Szene', 'Szenen'),
      if (missing)
        'Noch kein Drehbuch'
      else if (cached)
        'gespeichert'
      else if (controller.isOffline)
        controller.canEditScript(production.id)
            ? 'Lesen nur online möglich'
            : 'nur online verfügbar',
    ].join(' · ');
    return SheetRow(
      icon: Icons.theater_comedy_outlined,
      title: production.title,
      subtitle: line.isEmpty ? null : line,
      trailing: missing || controller.canEditScript(production.id)
          ? IconButton(
              key: ValueKey('production-edit.${production.id}'),
              tooltip: missing
                  ? 'Drehbuch zu „${production.title}“ schreiben'
                  : '„${production.title}“ bearbeiten',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => writeScript(context, controller, production.id),
            )
          : null,
      onTap: () => openScript(context, controller, production.id),
    );
  }
}
