import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/app_controller.dart';
import '../../../../core/json.dart';
import '../../../../shared/widgets.dart';
import '../../../scripts/ui/widgets/reader_sheet_frame.dart';
import '../../domain/planning/casting_check.dart' show Player;
import '../../domain/planning/ensemble_names.dart' show DirectionReader;
import '../../domain/planning/ensemble_plan.dart';
import '../../domain/script_editor.dart';
import '../../domain/script_source.dart';
import '../actions/line_actions.dart' show DeskAction, menuButtons, menuStyle;
import 'ensemble_reading.dart';

/// The suggestions of a play the author does not want to see again. Kept on
/// the device like the hints of the story.
class PassedNames extends ValueNotifier<Set<String>> {
  PassedNames(this._controller, String productionId)
    : _preference = 'story.$productionId.passedNames',
      super(const {}) {
    value = {
      for (final key in jsonList(_controller?.preferences[_preference])) '$key',
    };
  }
  final AppController? _controller;
  final String _preference;

  List<CastSuggestion> open(EnsemblePlan plan) => [
    for (final s in plan.suggestions)
      if (!value.contains(s.key)) s,
  ];

  void pass(CastSuggestion suggestion) {
    value = {...value, suggestion.key};
    unawaited(
      _controller?.setPreference(_preference, value.toList(), notify: false),
    );
  }
}

/// '3 Namen aus dem Text zuordnen'.
String suggestionWords(int count) =>
    '${Fmt.count(count, 'Name', 'Namen')} aus dem Text zuordnen';

/// Whom the text names beside a part, to be taken over with a tap. Nothing is
/// cast before that.
Future<void> showCastSuggestions(
  BuildContext context, {
  required ScriptEditor editor,
  AppController? controller,
  required PassedNames passed,
  required ValueChanged<String> onOpenBlock,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _Suggestions(
    editor: editor,
    controller: controller,
    passed: passed,
    onOpenBlock: onOpenBlock,
  ),
);

class _Suggestions extends StatefulWidget {
  const _Suggestions({
    required this.editor,
    required this.controller,
    required this.passed,
    required this.onOpenBlock,
  });
  final ScriptEditor editor;
  final AppController? controller;
  final PassedNames passed;
  final ValueChanged<String> onOpenBlock;

  @override
  State<_Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends State<_Suggestions> {
  /// How many steps of undo were made here.
  int _taken = 0;

  void _take(List<(SourceRole, Player)> parts) {
    widget.editor.together(() {
      for (final (role, player) in parts) {
        castPart(widget.editor, role, player);
      }
    });
    setState(() => _taken++);
  }

  void _undo() {
    widget.editor.undo();
    setState(() => _taken--);
  }

  @override
  Widget build(BuildContext context) => EnsemblePlanBuilder(
    editor: widget.editor,
    controller: widget.controller,
    builder: (context, plan) => ValueListenableBuilder(
      valueListenable: widget.passed,
      builder: (context, _, _) => _sheet(widget.passed.open(plan)),
    ),
  );

  Widget _sheet(List<CastSuggestion> open) {
    final clear = [
      for (final s in open)
        // A part of one's own for everybody is a choice to make one by one.
        if (s.isClear && s.role != null) (s.role!, s.people.single),
    ];
    final all = clear.length > 1;
    return ReaderSheetFrame(
      title: 'Namen aus dem Text',
      subtitle:
          'Übernommen stehen sie bei der Rolle unter „Gespielt von“. Nach '
          'dem nächsten Veröffentlichen sieht sie dort auch das Ensemble.',
      footer: !all && _taken == 0
          ? null
          : Wrap(
              alignment: WrapAlignment.end,
              spacing: StageSpace.m,
              runSpacing: StageSpace.s,
              children: [
                if (_taken > 0)
                  TextButton(onPressed: _undo, child: const Text('Rückgängig')),
                if (all)
                  FilledButton(
                    onPressed: () => _take(clear),
                    child: Text('Alle ${clear.length} eindeutigen übernehmen'),
                  ),
              ],
            ),
      child: ListView(
        shrinkWrap: true,
        padding: ReaderSheetFrame.padding,
        children: [
          if (open.isEmpty)
            const EmptyRow('Alles zugeordnet.', icon: Icons.check_rounded)
          else
            RowSheet(
              leading: false,
              children: [
                for (final s in open)
                  _SuggestionRow(
                    key: ValueKey(s.key),
                    suggestion: s,
                    onTake: (role, player) => _take([(role, player)]),
                    onPass: () => widget.passed.pass(s),
                    onOpen: s.at.blockId.isEmpty
                        ? null
                        : () => widget.onOpenBlock(s.at.blockId),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    super.key,
    required this.suggestion,
    required this.onTake,
    required this.onPass,
    required this.onOpen,
  });
  final CastSuggestion suggestion;
  final void Function(SourceRole role, Player player) onTake;
  final VoidCallback onPass;
  final VoidCallback? onOpen;

  /// So many choices as buttons, more of them in a menu.
  static const _few = 2;

  @override
  Widget build(BuildContext context) {
    final CastSuggestion(:role, :people, :choices, :written, :at) = suggestion;
    final one = people.length == 1 ? people.single : null;
    final options = <(String, VoidCallback)>[
      if (role != null)
        for (final player in people)
          (one == null ? player.name : 'Übernehmen', () => onTake(role, player))
      else if (one != null)
        for (final part in choices)
          (
            DirectionReader.isUnlisted(part) && part == choices.last
                ? 'Neu als ${part.name}'
                : 'Als ${part.name}',
            () => onTake(part, one),
          ),
    ];
    return SheetRow(
      title: role != null
          ? '${role.name}: ${one?.name ?? '$written?'}'
          : one?.name ?? '$written?',
      titleMaxLines: null,
      subtitle: [
        '„${at.text}“',
        if (one == null && role == null)
          'Das kann ${_or(people)} sein. Mit Nachnamen ist es eindeutig.'
        else if (one == null)
          'Wer ist gemeint?',
      ].join('\n'),
      trailing: IconButton(
        tooltip: 'Nicht zuordnen',
        onPressed: onPass,
        icon: const Icon(Icons.close_rounded, size: 20),
      ),
      below: options.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.only(left: StageSpace.xs),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: options.length > _few
                    ? _Menu(options)
                    : Wrap(
                        spacing: StageSpace.s,
                        runSpacing: StageSpace.s,
                        children: [
                          for (final (label, take) in options)
                            FilledButton.tonal(
                              onPressed: take,
                              child: Text(label),
                            ),
                        ],
                      ),
              ),
            ),
      onTap: onOpen,
    );
  }

  static String _or(List<Player> people) {
    final names = [for (final p in people) p.name];
    return '${names.take(names.length - 1).join(', ')} oder ${names.last}';
  }
}

class _Menu extends StatelessWidget {
  const _Menu(this.options);
  final List<(String, VoidCallback)> options;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    style: menuStyle(context),
    menuChildren: menuButtons(context, [
      for (final (label, take) in options)
        DeskAction(Icons.person_outline_rounded, label, take),
    ]),
    builder: (context, menu, _) => FilledButton.tonalIcon(
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      icon: const Icon(Icons.expand_more_rounded),
      iconAlignment: IconAlignment.end,
      label: const Text('Zuordnen'),
    ),
  );
}
