import 'package:flutter/material.dart';

import '../../../../shared/widgets.dart';
import '../../../scripts/ui/widgets/reader_sheet_frame.dart';
import '../../domain/planning/ensemble_plan.dart';
import '../../domain/planning/ensemble_words.dart';
import '../../domain/planning/scene_plan.dart' show sceneName;
import '../../domain/planning/script_timeline.dart' show shortTime;

/// '1 doppelt besetzt · 2 Umzüge · 3 unbesetzt'; '' when all is well.
String hintWords(EnsemblePlan plan) => [
  if (plan.doubles.isNotEmpty) '${plan.doubles.length} doppelt besetzt',
  if (plan.changes.isNotEmpty)
    Fmt.count(plan.changes.length, 'Umzug', 'Umzüge'),
  // With nobody cast yet that is no news.
  if (plan.open.isNotEmpty && plan.people.isNotEmpty)
    '${plan.open.length} unbesetzt',
].join(' · ');

/// Where the casting does not work out, each with the way to its place.
Future<void> showEnsembleHints(
  BuildContext context,
  EnsemblePlan plan, {
  required ValueChanged<String> onOpenBlock,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => ReaderSheetFrame(
    title: 'Hinweise zur Besetzung',
    child: ListView(
      shrinkWrap: true,
      padding: ReaderSheetFrame.padding,
      children: [
        if (plan.doubles.isNotEmpty) ...[
          SectionHead('Doppelt besetzt', count: plan.doubles.length, top: 0),
          RowSheet(
            leading: false,
            children: [
              for (final double in plan.doubles)
                SheetRow(
                  title: double.player.name,
                  subtitle:
                      '${double.roles.map((r) => r.name).join(' und ')}\n'
                      '${sceneName(double.scene)}'
                      '${double.certain ? '' : '\nNicht beide sprechen: Vielleicht geht es.'}',
                  onTap: () => onOpenBlock(double.blockId),
                ),
            ],
          ),
        ],
        if (plan.changes.isNotEmpty) ...[
          SectionHead(
            'Umzüge',
            count: plan.changes.length,
            top: plan.doubles.isEmpty ? 0 : StageSpace.xl,
          ),
          RowSheet(
            leading: false,
            children: [
              for (final change in plan.changes)
                SheetRow(
                  title: change.player.name,
                  subtitle:
                      '${change.from.name}, dann ${change.to.name}\n'
                      'Szene ${sceneWords([change.fromScene, change.toScene])}, '
                      '${change.time <= Duration.zero ? 'keine Zeit' : 'geschätzt ${shortTime(change.time)} Zeit'}',
                  onTap: () => onOpenBlock(change.toBlockId),
                ),
            ],
          ),
        ],
        if (plan.open.isNotEmpty && plan.people.isNotEmpty) ...[
          SectionHead(
            'Noch unbesetzt',
            count: plan.open.length,
            top: plan.doubles.isEmpty && plan.changes.isEmpty
                ? 0
                : StageSpace.xl,
          ),
          RowSheet(
            leading: false,
            children: [
              for (final row in plan.open)
                SheetRow(
                  title: row.name,
                  subtitle:
                      'Szene ${sceneWords(row.stays.map((s) => s.scene))}',
                  onTap: () => onOpenBlock(row.stays.first.parts.first.blockId),
                ),
            ],
          ),
        ],
      ],
    ),
  ),
);
