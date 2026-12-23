import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/stage_theme.dart';
import '../../../../app/theme/stage_tokens.dart';
import '../actions/line_actions.dart';
import '../workspace/workbench.dart';

/// Leads to any scene or role, or does something, by a few letters.
Future<void> showJumpPalette(
  BuildContext context,
  Workbench bench, {
  required List<DeskAction> actions,
  required ValueChanged<String> onFind,
}) async {
  final run = await showDialog<VoidCallback>(
    context: context,
    barrierColor: Colors.black38,
    builder: (_) => _Palette(bench: bench, actions: actions, onFind: onFind),
  );
  run?.call();
}

class _Entry {
  const _Entry(this.icon, this.title, this.note, this.run, {this.keys});
  final IconData icon;
  final String title, note;
  final VoidCallback run;
  final String? keys;
}

class _Palette extends StatefulWidget {
  const _Palette({
    required this.bench,
    required this.actions,
    required this.onFind,
  });
  final Workbench bench;
  final List<DeskAction> actions;
  final ValueChanged<String> onFind;

  @override
  State<_Palette> createState() => _PaletteState();
}

class _PaletteState extends State<_Palette> {
  final _text = TextEditingController(), _scroll = ScrollController();
  static const _height = 48.0;
  int _marked = 0;
  late List<_Entry> _entries = _find('');

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<_Entry> _find(String query) {
    final bench = widget.bench, desk = bench.desk;
    final wanted = query.trim().toLowerCase();

    /// How well [text] fits; 0 not at all.
    int fit(String text) {
      final words = text.toLowerCase();
      if (wanted.isEmpty) return 1;
      if (words.startsWith(wanted)) return 3;
      if (words.contains(' $wanted')) return 2;
      return words.contains(wanted) ? 1 : 0;
    }

    final found = <(int, _Entry)>[];
    for (final scene in desk.scenes) {
      final name = desk.sceneName(scene);
      final score = [
        fit(scene.title),
        fit(name),
        if (wanted.isNotEmpty && scene.number.toLowerCase() == wanted) 5,
      ].reduce((a, b) => a > b ? a : b);
      if (score == 0) continue;
      found.add((
        score * 2 + 1,
        _Entry(
          scene.parked
              ? Icons.inventory_2_outlined
              : Icons.movie_creation_outlined,
          scene.title.isEmpty ? 'Ohne Titel' : scene.title,
          scene.parked ? 'Ablage' : name,
          () => bench.openScene(scene.id),
        ),
      ));
    }
    if (wanted.isNotEmpty) {
      for (final role in desk.roles) {
        final score = fit(role.name);
        final lines = bench.insight.role(role.id)?.lines ?? 0;
        if (score == 0 || lines == 0) continue;
        found.add((
          score * 2,
          _Entry(
            Icons.person_outline_rounded,
            role.name,
            'Nächste Zeile',
            () => bench.openRole(role.id),
          ),
        ));
      }
      for (final action in widget.actions) {
        final score = fit(action.label);
        if (score == 0 || action.run == null) continue;
        found.add((
          score * 2,
          _Entry(action.icon, action.label, '', action.run!, keys: action.keys),
        ));
      }
    }
    // Keeps the playing order among equals.
    final order = [for (final (i, f) in found.indexed) (i, f.$1, f.$2)]
      ..sort((a, b) => a.$2 != b.$2 ? b.$2 - a.$2 : a.$1 - b.$1);
    return [
      for (final (_, _, entry) in order) entry,
      if (wanted.length > 1)
        _Entry(
          Icons.search_rounded,
          'Nach „${query.trim()}“ suchen',
          'Im Text',
          () => widget.onFind(query.trim()),
        ),
    ];
  }

  void _mark(int index) {
    if (_entries.isEmpty) return;
    setState(() => _marked = index % _entries.length);
    if (!_scroll.hasClients) return;
    final position = _scroll.position, top = _marked * _rowHeight;
    if (top < position.pixels) {
      _scroll.jumpTo(top);
    } else if (top + _rowHeight >
        position.pixels + position.viewportDimension) {
      _scroll.jumpTo(top + _rowHeight - position.viewportDimension);
    }
  }

  double get _rowHeight {
    final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
    return _height * (scale > 1 ? scale : 1);
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _mark(_marked + 1);
      case LogicalKeyboardKey.arrowUp:
        _mark(_marked - 1);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        _go(_marked);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _go(int index) {
    if (index < _entries.length) Navigator.pop(context, _entries[index].run);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.fromLTRB(16, 72, 16, 24),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(StageSpace.m),
              child: Focus(
                onKeyEvent: _key,
                child: TextField(
                  controller: _text,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'Szene, Nummer, Rolle oder Aktion',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                  // The keyboard on a screen sends no key.
                  onSubmitted: (_) => _go(_marked),
                  onChanged: (text) => setState(() {
                    _entries = _find(text);
                    _marked = 0;
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                  }),
                ),
              ),
            ),
            if (_entries.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Text('Nichts gefunden.'),
              )
            else
              Flexible(
                child: ListView.builder(
                  controller: _scroll,
                  shrinkWrap: true,
                  itemExtent: _rowHeight,
                  itemCount: _entries.length,
                  itemBuilder: (context, i) {
                    final entry = _entries[i];
                    return Semantics(
                      button: true,
                      selected: i == _marked,
                      child: InkWell(
                        onTap: () => _go(i),
                        child: ColoredBox(
                          color: i == _marked
                              ? StageTheme.selectedTint(theme.brightness)
                              : Colors.transparent,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Row(
                              children: [
                                Icon(
                                  entry.icon,
                                  size: 18,
                                  color: scheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: StageSpace.m),
                                Expanded(
                                  child: Text(
                                    entry.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: StageText.button.copyWith(
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: StageSpace.s),
                                Text(
                                  entry.keys ?? entry.note,
                                  style: StageText.note.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
