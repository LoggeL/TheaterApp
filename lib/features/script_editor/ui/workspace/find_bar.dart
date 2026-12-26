import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../../domain/script_search.dart';
import '../desk/writing_desk.dart';

/// Looks for a text and replaces it, above the manuscript.
class FindBar extends StatefulWidget {
  const FindBar({super.key, required this.desk, required this.onClose});
  final WritingDesk desk;
  final VoidCallback onClose;

  @override
  State<FindBar> createState() => FindBarState();
}

class FindBarState extends State<FindBar> {
  late final _query = TextEditingController(text: _find.search.query);
  final _replacement = TextEditingController();
  final _queryFocus = FocusNode(), _replaceFocus = FocusNode();
  bool _replacing = false;
  String? _done;

  late final _find = widget.desk.find;

  @override
  void initState() {
    super.initState();
    widget.desk.editor.addListener(_changed);
  }

  @override
  void dispose() {
    widget.desk.editor.removeListener(_changed);
    _query.dispose();
    _replacement.dispose();
    _queryFocus.dispose();
    _replaceFocus.dispose();
    super.dispose();
  }

  /// What was found may have been written over.
  void _changed() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _find.refresh();
  });

  /// Begins anew with [text], or with what was looked for before.
  void begin(String text, {({String id, int offset})? from}) {
    if (text.isNotEmpty) _query.text = text;
    _query.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _query.text.length,
    );
    _queryFocus.requestFocus();
    _look(from: from);
  }

  void _look({
    ({String id, int offset})? from,
    bool? spokenOnly,
    bool? caseSensitive,
    bool? wholeWords,
  }) {
    setState(() => _done = null);
    final before = _find.search, start = from ?? _find.place;
    _find.look(
      ScriptSearch(
        _query.text,
        spokenOnly: spokenOnly ?? before.spokenOnly,
        caseSensitive: caseSensitive ?? before.caseSensitive,
        wholeWords: wholeWords ?? before.wholeWords,
      ),
      from: start?.id,
      offset: start?.offset ?? 0,
    );
  }

  void _replaceAll() {
    final count = _find.hits.length;
    if (count == 0) return;
    final done = _find.replaceAll(_replacement.text);
    setState(() => _done = done == 1 ? '1 ersetzt' : '$done ersetzt');
    widget.desk.onNotice?.call(
      done == 1 ? 'Eine Stelle ersetzt' : '$done Stellen ersetzt',
      undoable: true,
    );
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.escape:
        widget.onClose();
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter
          when _queryFocus.hasFocus:
        _find.step(HardwareKeyboard.instance.isShiftPressed ? -1 : 1);
      case LogicalKeyboardKey.arrowDown when _queryFocus.hasFocus:
        _find.step(1);
      case LogicalKeyboardKey.arrowUp when _queryFocus.hasFocus:
        _find.step(-1);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    return Material(
      color: scheme.surface,
      elevation: 2,
      shadowColor: Colors.black26,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _key,
        child: ListenableBuilder(
          listenable: _find,
          builder: (context, _) => LayoutBuilder(
            builder: (context, box) {
              final small = box.maxWidth < 640 || StageText.isLarge(context);
              final count = _find.hits.length;
              final String told = _query.text.trim().isEmpty
                  ? ''
                  : _done ??
                        (count == 0
                            ? 'Nichts gefunden'
                            : '${_find.current + 1} von $count');
              final search = TextField(
                controller: _query,
                focusNode: _queryFocus,
                onChanged: (_) => _look(),
                decoration: _look2('Suchen', told),
              );
              final arrows = [
                IconButton(
                  tooltip: 'Vorige Stelle (Umschalt+Enter)',
                  onPressed: count == 0 ? null : () => _find.step(-1),
                  icon: const Icon(Icons.keyboard_arrow_up_rounded),
                ),
                IconButton(
                  tooltip: 'Nächste Stelle (Enter)',
                  onPressed: count == 0 ? null : () => _find.step(1),
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                ),
              ];
              final toggle = IconButton(
                tooltip: _replacing ? 'Ohne Ersetzen' : 'Ersetzen',
                isSelected: _replacing,
                onPressed: () {
                  setState(() => _replacing = !_replacing);
                  if (_replacing) _replaceFocus.requestFocus();
                },
                icon: const Icon(Icons.find_replace_rounded),
              );
              final close = IconButton(
                tooltip: 'Suche schließen (Esc)',
                onPressed: widget.onClose,
                icon: const Icon(Icons.close_rounded),
              );
              final replace = TextField(
                controller: _replacement,
                focusNode: _replaceFocus,
                onSubmitted: (_) {
                  _find.replace(_replacement.text);
                  _replaceFocus.requestFocus();
                },
                decoration: _look2('Ersetzen durch', ''),
              );
              final replaceButtons = [
                TextButton(
                  onPressed: count == 0
                      ? null
                      : () => _find.replace(_replacement.text),
                  child: const Text('Ersetzen'),
                ),
                TextButton(
                  onPressed: count == 0 ? null : _replaceAll,
                  child: const Text('Alle ersetzen'),
                ),
              ];
              final options = Wrap(
                spacing: StageSpace.s,
                children: [
                  _Option(
                    'Nur Sprechtext',
                    _find.search.spokenOnly,
                    (on) => _look(spokenOnly: on),
                  ),
                  _Option(
                    'Ganze Wörter',
                    _find.search.wholeWords,
                    (on) => _look(wholeWords: on),
                  ),
                  _Option(
                    'Groß und klein',
                    _find.search.caseSensitive,
                    (on) => _look(caseSensitive: on),
                  ),
                ],
              );
              return Padding(
                padding: const EdgeInsets.fromLTRB(
                  StageSpace.m,
                  StageSpace.s,
                  StageSpace.xs,
                  StageSpace.s,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: search),
                        if (!small) ...arrows,
                        toggle,
                        close,
                      ],
                    ),
                    if (_replacing) ...[
                      const SizedBox(height: StageSpace.s),
                      Row(
                        children: [
                          Expanded(child: replace),
                          if (small)
                            const SizedBox(width: StageSpace.s)
                          else
                            ...replaceButtons,
                        ],
                      ),
                      if (small) Wrap(children: replaceButtons),
                    ],
                    const SizedBox(height: StageSpace.xs),
                    if (small)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: options),
                          ...arrows,
                        ],
                      )
                    else
                      options,
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  InputDecoration _look2(String hint, String told) => InputDecoration(
    isDense: true,
    hintText: hint,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    suffixIcon: told.isEmpty
        ? null
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(told, style: StageText.note),
            ),
          ),
    suffixIconConstraints: const BoxConstraints(minHeight: 24),
  );
}

class _Option extends StatelessWidget {
  const _Option(this.label, this.value, this.onChanged);
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FilterChip(
      label: Text(label),
      selected: value,
      onSelected: onChanged,
      selectedColor: StageTheme.selectedTint(theme.brightness),
      visualDensity: VisualDensity.compact,
    );
  }
}
