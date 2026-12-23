import 'package:flutter/material.dart';

import '../../../../core/models.dart';
import '../../../../shared/widgets.dart';
import 'form_field_editor.dart' show formFieldNames;

/// The questions of a form in their order: a tap edits one, dragging the
/// handle or the menu moves it.
class FormFieldList extends StatelessWidget {
  const FormFieldList({
    super.key,
    required this.fields,
    required this.enabled,
    required this.onEdit,
    required this.onMove,
    required this.onRemove,
  });
  final List<JsonMap> fields;
  final bool enabled;
  final ValueChanged<int> onEdit, onRemove;

  /// The place the question had, and the one it gets.
  final void Function(int from, int to) onMove;

  static String _summary(JsonMap field) {
    final type = textValue(field['type']);
    return [
      formFieldNames[type] ?? type,
      field['required'] == true ? 'Pflichtfeld' : 'Optional',
      if (type == 'choice') jsonList(field['options']).join(' / '),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => RowSheet(
    children: [
      ReorderableListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        // The default lifts the row with a shadow.
        proxyDecorator: (child, _, _) => Material(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: StageRadius.sheetAll,
          child: child,
        ),
        itemCount: fields.length,
        onReorderItem: onMove,
        itemBuilder: (context, i) => Column(
          key: ObjectKey(fields[i]),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (i > 0) Divider(height: 1, indent: SheetRow.textEdge()),
            SheetRow(
              leading: ReorderableDragStartListener(
                index: i,
                enabled: enabled,
                child: const SizedBox.square(
                  dimension: SheetRow.leadingSize,
                  child: Icon(Icons.drag_indicator),
                ),
              ),
              title: '${i + 1}. ${textValue(fields[i]['label'])}',
              titleMaxLines: 4,
              subtitle: _summary(fields[i]),
              onTap: enabled ? () => onEdit(i) : null,
              trailing: PopupMenuButton<VoidCallback>(
                tooltip: 'Feld ${i + 1} verschieben oder entfernen',
                enabled: enabled,
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: () => onEdit(i),
                    child: const Text('Bearbeiten'),
                  ),
                  if (i > 0)
                    PopupMenuItem(
                      value: () => onMove(i, i - 1),
                      child: const Text('Nach oben'),
                    ),
                  if (i < fields.length - 1)
                    PopupMenuItem(
                      value: () => onMove(i, i + 1),
                      child: const Text('Nach unten'),
                    ),
                  PopupMenuItem(
                    value: () => onRemove(i),
                    child: const Text('Entfernen'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
