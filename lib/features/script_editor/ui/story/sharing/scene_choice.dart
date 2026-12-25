import 'package:flutter/material.dart';

import '../../../../../shared/widgets.dart';
import '../../../../scripts/data/story_sharing.dart';
import '../../../domain/planning/scene_plan.dart' show sceneName;
import '../../../domain/script_source.dart';
import 'shared_scenes_view.dart' show standText;
import 'sharable_scenes.dart';

/// Which scenes somebody reads: all there are now, those of a role, or one by
/// one. [plays] are the roles to offer first.
class SceneChoice extends StatelessWidget {
  const SceneChoice({
    super.key,
    required this.scenes,
    required this.chosen,
    required this.onChanged,
    this.plays = const [],
    this.shares,
  });
  final SharableScenes scenes;
  final Set<String> chosen;

  /// Null while it cannot be changed.
  final ValueChanged<Set<String>>? onChanged;
  final List<String> plays;

  /// Knows since when a scene reads as it is shared.
  final StoryShares? shares;

  @override
  Widget build(BuildContext context) {
    if (scenes.scenes.isEmpty) {
      return const EmptyRow('Noch keine Szene, die du freigeben kannst.');
    }
    final all = scenes.scenes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (scenes.roles.isNotEmpty) ...[
          _roles(context),
          const SizedBox(height: StageSpace.m),
        ],
        RowSheet(
          leading: false,
          children: [
            SwitchRow(
              tileKey: const ValueKey('share-scenes-all'),
              title: 'Alle Szenen',
              subtitle: 'Die von jetzt; neue kommen nicht von selbst dazu',
              value: chosen.containsAll(scenes.ids),
              first: true,
              onChanged: onChanged == null
                  ? null
                  : (on) => onChanged!(on ? {...scenes.ids} : {}),
            ),
            for (final scene in all)
              SwitchRow(
                tileKey: ValueKey('share-scene-${scene.id}'),
                title: sceneName(scene),
                subtitle: _stand(scene),
                value: chosen.contains(scene.id),
                last: scene == all.last,
                onChanged: onChanged == null
                    ? null
                    : (on) => onChanged!(
                        on
                            ? {...chosen, scene.id}
                            : ({...chosen}..remove(scene.id)),
                      ),
              ),
          ],
        ),
      ],
    );
  }

  String? _stand(SourceScene scene) {
    final stand = shares?.stands[scene.id];
    if (stand == null) return null;
    final since = standText(stand.at);
    return stand.changed ? '$since, seitdem geändert' : since;
  }

  Widget _roles(BuildContext context) {
    final first = [
      for (final role in scenes.roles)
        if (plays.contains(role.id)) role,
    ];
    final others = [
      for (final role in scenes.roles)
        if (!first.contains(role)) role,
    ];
    void add(SourceRole role) =>
        onChanged!({...chosen, ...scenes.scenesWith(role.id)});
    return Wrap(
      spacing: StageSpace.s,
      runSpacing: FilterChips.runSpacing(context),
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final role in first)
          ActionChip(
            key: ValueKey('share-role-${role.id}'),
            label: Text('Szenen mit ${role.name}'),
            onPressed: onChanged == null ? null : () => add(role),
          ),
        if (others.isNotEmpty)
          PopupMenuButton<SourceRole>(
            key: const ValueKey('share-roles'),
            tooltip: 'Szenen einer Rolle wählen',
            enabled: onChanged != null,
            onSelected: add,
            itemBuilder: (_) => [
              for (final role in others)
                PopupMenuItem(
                  key: ValueKey('share-role-${role.id}'),
                  value: role,
                  child: Text(role.name),
                ),
            ],
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: StageSpace.s),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        first.isEmpty ? 'Szenen mit …' : 'Andere Rolle …',
                        style: StageText.button.copyWith(
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.arrow_drop_down_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
