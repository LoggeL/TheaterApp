import 'package:flutter/material.dart';

import '../../../app/theme/stage_theme.dart';
import '../../../core/app_controller.dart';
import '../../../core/models.dart';
import '../../../shared/navigation.dart';
import '../../../shared/widgets.dart';
import '../../casting/ui/production_overview_screen.dart';
import '../data/learn_preferences.dart';
import '../data/reader_preferences.dart';
import '../domain/script_roles.dart';
import 'line_learning_screen.dart';
import 'script_reader_screen.dart';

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

final _numbered = RegExp(r'^[1-9]\d*\w?$');

/// The short name of a scene, 'Szene 4'; titles are too long for a button.
/// Imported scripts carry the scene's number as its id. Null for any other
/// id as long as [document] is not on this device.
String? sceneName(ScriptDocument? document, String sceneId) {
  if (_numbered.hasMatch(sceneId)) return 'Szene $sceneId';
  final scene = document?.scenes.where((s) => s.id == sceneId).firstOrNull;
  return scene == null ? null : 'Szene ${scene.ordinal + 1}';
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
          if (cached)
            'Auf diesem Gerät gespeichert'
          else if (controller.isOffline)
            'Nur online verfügbar'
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
            key: ValueKey('production-read.$id'),
            style: FilledButton.styleFrom(
              backgroundColor: StageTheme.orangeDeep,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 48),
            ),
            onPressed: () => openScript(context, controller, id),
            icon: const Icon(Icons.menu_book_outlined, size: 20),
            label: Text(readLabel(controller, id), textAlign: TextAlign.center),
          ),
          const SizedBox(height: StageSpace.s),
          if (StageText.isLarge(context)) ...[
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
        ],
      ),
    );
  }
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
    final roles = _roles(controller, production);
    final cached = controller.scripts.containsKey(production.id);
    final line = [
      if (roles.isNotEmpty) roles.join(', '),
      if (production.sceneCount > 0)
        Fmt.count(production.sceneCount, 'Szene', 'Szenen'),
      if (cached)
        'gespeichert'
      else if (controller.isOffline)
        'nur online verfügbar',
    ].join(' · ');
    return SheetRow(
      icon: Icons.theater_comedy_outlined,
      title: production.title,
      subtitle: line.isEmpty ? null : line,
      onTap: () => openScript(context, controller, production.id),
    );
  }
}
