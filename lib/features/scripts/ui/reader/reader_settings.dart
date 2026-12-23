part of '../script_reader_screen.dart';

/// Text size, names, hints and context lines.
extension _ReaderSettings on _ScriptReaderScreenState {
  /// Short names for the filter chips; the rest is called as in the data.
  static const _chipLabels = {
    'direction': 'Regie',
    'microphone': 'Mikrofone',
    'autoMicrophone': 'Auto-Mikrofone',
  };

  static String _chipLabel(MapEntry<String, CueCategoryInfo> category) =>
      _chipLabels[category.key] ?? category.value.setting;

  void _showSettings() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, update) {
          void change(VoidCallback apply) {
            _update(apply);
            update(() {});
          }

          return ReaderSheetFrame(
            title: 'Leseeinstellungen',
            footer: FilledButton(
              onPressed: () => Navigator.pop(sheet),
              child: const Text('Fertig'),
            ),
            child: ListView(
              shrinkWrap: true,
              padding: ReaderSheetFrame.padding.copyWith(bottom: 0),
              children: [
                RowSheet(
                  leading: false,
                  children: [
                    _sliderRow(
                      'Schriftgröße',
                      value: '${(_fontScale * 100).round()}\u00a0%',
                      slider: Slider(
                        value: _fontScale,
                        min: .85,
                        max: 1.6,
                        divisions: 15,
                        label: '${(_fontScale * 100).round()} %',
                        semanticFormatterCallback: (v) =>
                            'Schriftgröße ${(v * 100).round()} %',
                        onChanged: (v) => change(() => _fontScale = v),
                        onChangeEnd: (v) => _preference('fontScale', v),
                      ),
                    ),
                    SwitchListTile(
                      title: const Text('Echte Namen anzeigen'),
                      subtitle: const Text(
                        'In Klammern hinter dem Rollennamen',
                      ),
                      value: _showActorNames,
                      onChanged: (enabled) {
                        change(() => _showActorNames = enabled);
                        _preference('showActorNames', enabled, notify: false);
                      },
                    ),
                  ],
                ),
                const SectionHead('Hinweise im Text'),
                Wrap(
                  spacing: StageSpace.s,
                  children: [
                    for (final category in cueCategories.entries)
                      FilterChip(
                        key: ValueKey('reader-category-${category.key}'),
                        label: Text(_chipLabel(category)),
                        tooltip: category.value.setting,
                        selected: _categories.contains(category.key),
                        onSelected: (enabled) {
                          change(() => _showCategory(category.key, enabled));
                          _preference('categories', _categories.toList());
                          _preference('showTechnical', _showTechnical);
                          _preference('showDirections', _showDirections);
                        },
                      ),
                  ],
                ),
                const SectionHead('Kontextzeilen'),
                RowSheet(
                  leading: false,
                  children: [
                    _sliderRow(
                      'Um eigene Texte',
                      value: '$_contextLines',
                      slider: Slider(
                        value: _contextLines.toDouble(),
                        max: 6,
                        divisions: 6,
                        label: '$_contextLines',
                        semanticFormatterCallback: (v) =>
                            '${v.round()} Kontextzeilen',
                        onChanged: (v) => change(() {
                          _contextLines = v.round();
                          _rebuildEntries();
                        }),
                        onChangeEnd: (v) =>
                            _preference('contextLines', v.round()),
                      ),
                    ),
                    if (_mode == ReaderMode.cues)
                      for (final category in cueCategories.entries)
                        if (_categories.contains(category.key))
                          _categoryContextRow(category, change),
                  ],
                ),
                const SizedBox(height: StageSpace.s),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showCategory(String category, bool enabled) {
    if (enabled) {
      _categories.add(category);
    } else {
      _categories.remove(category);
    }
    _showDirections = _categories.contains('direction');
    _showTechnical = _categories.any((c) => c != 'direction');
    _rebuildEntries();
  }

  Widget _sliderRow(
    String title, {
    required String value,
    required Widget slider,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(
      StageSpace.l,
      StageSpace.m,
      StageSpace.l,
      StageSpace.xs,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            text: title,
            children: [
              TextSpan(
                text: '  $value',
                style: const TextStyle(fontWeight: FontWeight.w400),
              ),
            ],
          ),
          style: StageText.row,
        ),
        slider,
      ],
    ),
  );

  /// How many lines around a hint „Nur Cues“ shows.
  Widget _categoryContextRow(
    MapEntry<String, CueCategoryInfo> category,
    void Function(VoidCallback) change,
  ) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: StageSpace.l),
    child: Row(
      children: [
        Expanded(
          child: Text('Um ${_chipLabel(category)}', style: StageText.row),
        ),
        DropdownButton<int>(
          value: _categoryContext[category.key] ?? 0,
          underline: const SizedBox.shrink(),
          items: [
            for (var i = 0; i <= 6; i++)
              DropdownMenuItem(value: i, child: Text('$i')),
          ],
          onChanged: (v) {
            change(() {
              _categoryContext[category.key] = v!;
              _rebuildEntries();
            });
            _preference('categoryContext', _categoryContext);
          },
        ),
      ],
    ),
  );
}
