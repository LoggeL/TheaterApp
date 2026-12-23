import 'package:flutter/material.dart';

import '../../app/theme/stage_tokens.dart';
import '../../core/app_controller.dart';
import '../../core/models.dart';
import '../format.dart';
import '../widgets/filter_chips.dart';
import '../widgets/one_line_segmented_button.dart';
import '../widgets/row_sheet.dart';
import 'audience_picker_screen.dart';
import 'recipients.dart';

/// The one field for who an event, message, poll or form is meant for:
/// everyone or a selection of plays, roles and people, and whom it reaches.
///
/// The three id lists stay as the data has them, see [Recipients.fromIds].
class AudienceField extends StatelessWidget {
  const AudienceField({
    super.key,
    required this.controller,
    required this.value,
    required this.onChanged,
    this.pickerTitle = 'Empfänger',
    this.enabled = true,
  });
  final AppController controller;
  final Recipients value;
  final ValueChanged<Recipients> onChanged;

  /// Title of the selection, e.g. "Eingeladene".
  final String pickerTitle;
  final bool enabled;

  Future<void> _add(BuildContext context) async {
    final picked = await pickAudience(
      context,
      controller,
      value,
      title: pickerTitle,
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reached = value.chosen
        ? value.members(controller)
        : const <TheaterMember>[];
    final count = Fmt.count(reached.length, 'Person', 'Personen');
    final everyone = value.everyone
        ? reached.length
        : const Recipients().members(controller).length;
    return RowSheet(
      children: [
        Padding(
          padding: const EdgeInsets.all(StageSpace.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OneLineSegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: true, label: Text('Alle ($everyone)')),
                  const ButtonSegment(value: false, label: Text('Auswahl')),
                ],
                selected: {value.everyone},
                onSelectionChanged: enabled
                    ? (s) => onChanged(value.copyWith(everyone: s.single))
                    : null,
              ),
              if (!value.everyone) ...[
                const SizedBox(height: StageSpace.s),
                Wrap(
                  spacing: StageSpace.s,
                  runSpacing: FilterChips.runSpacing(context),
                  children: [
                    for (final (label, without) in _chosen())
                      InputChip(
                        label: Text(label),
                        backgroundColor: scheme.surface,
                        onDeleted: enabled ? () => onChanged(without) : null,
                        deleteButtonTooltipMessage: '$label entfernen',
                      ),
                    ActionChip(
                      avatar: Icon(Icons.add, size: 18, color: scheme.primary),
                      label: Text(
                        'Hinzufügen',
                        style: TextStyle(color: scheme.primary),
                      ),
                      onPressed: enabled ? () => _add(context) : null,
                    ),
                  ],
                ),
              ],
              const SizedBox(height: StageSpace.s),
              if (reached.isEmpty)
                _Reach(
                  icon: Icons.info_outline,
                  text: value.chosen
                      ? 'Erreicht zurzeit niemanden.'
                      : 'Noch niemand ausgewählt.',
                )
              else
                InkWell(
                  borderRadius: StageRadius.controlAll,
                  onTap: () => showAudienceNames(context, controller, reached),
                  child: _Reach(
                    icon: Icons.people_alt_outlined,
                    text: 'Erreicht $count · ',
                    link: 'Namen ansehen',
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Every chosen entry with its label and the selection without it.
  Iterable<(String, Recipients)> _chosen() sync* {
    for (final id in value.productionIds) {
      yield (
        controller.productionById(id)?.title ?? 'Gelöschtes Stück',
        value.copyWith(productionIds: {...value.productionIds}..remove(id)),
      );
    }
    for (final id in value.roleIds) {
      final name = controller.roleNames({id});
      yield (
        name.isEmpty ? 'Gelöschte Rolle' : name,
        value.copyWith(roleIds: {...value.roleIds}..remove(id)),
      );
    }
    for (final id in value.personIds) {
      yield (
        controller.memberById(id)?.name ?? 'Gelöschte Person',
        value.copyWith(personIds: {...value.personIds}..remove(id)),
      );
    }
  }
}

class _Reach extends StatelessWidget {
  const _Reach({required this.icon, required this.text, this.link});
  final IconData icon;
  final String text;
  final String? link;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Icon(icon, size: 20, color: scheme.primary),
          const SizedBox(width: StageSpace.s),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: text,
                children: [
                  if (link != null)
                    TextSpan(
                      text: link,
                      style: TextStyle(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
              style: StageText.note.copyWith(
                fontSize: 14,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
