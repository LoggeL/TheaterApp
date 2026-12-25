import 'package:flutter/material.dart';

import '../../../../shared/layout/breakpoints.dart';
import '../../../../shared/widgets.dart';
import '../../../../shared/widgets/one_line_segmented_button.dart';
import '../../../scripts/ui/widgets/reader_sheet_frame.dart';
import '../../domain/planning/page_format.dart';
import '../../domain/planning/script_timeline.dart' show aboutTime;
import 'page_count.dart';
import 'workbench.dart';

/// How long the play is, and the type and margins that is measured by. Every
/// choice applies at once. [here] is the page one is on, null for none.
Future<void> showPageSheet(
  BuildContext context, {
  required PageCount pages,
  required ScriptInsight insight,
  required int? Function() here,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _PageSheet(pages: pages, insight: insight, here: here),
);

class _PageSheet extends StatefulWidget {
  const _PageSheet({
    required this.pages,
    required this.insight,
    required this.here,
  });
  final PageCount pages;
  final ScriptInsight insight;
  final int? Function() here;

  @override
  State<_PageSheet> createState() => _PageSheetState();
}

class _PageSheetState extends State<_PageSheet> {
  bool _more = false;

  PageCount get _pages => widget.pages;
  void _set(PageFormat format) => _pages.format.value = format;

  /// 11, 1,15, 2,5: no more digits than it has.
  static String _number(double value) =>
      '${double.parse(value.toStringAsFixed(2))}'
          .replaceFirst(RegExp(r'\.0$'), '')
          .replaceFirst('.', ',');

  /// One of [usual], or what was set elsewhere.
  Widget _choice<T extends Object>(
    List<T> usual,
    T now,
    String Function(T value) label,
    PageFormat Function(T value) format,
  ) {
    final values = [...usual, if (!usual.contains(now)) now];
    if (values case final List<double> numbers) numbers.sort();
    return OneLineSegmentedButton<T>(
      segments: [
        for (final value in values)
          ButtonSegment(value: value, label: Text(label(value))),
      ],
      selected: {now},
      showSelectedIcon: false,
      onSelectionChanged: (chosen) => _set(format(chosen.single)),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _pages,
    builder: (context, _) {
      final format = _pages.format.value;
      final all = pagesText(_pages.count), here = widget.here();
      final statistics = widget.insight.statistics;
      final narrow =
          MediaQuery.sizeOf(context).width < Breakpoints.compact ||
          StageText.isLarge(context);
      return ReaderSheetFrame(
        title: here == null ? all : 'Seite $here von ${_pages.count}',
        subtitle: [
          if (statistics.duration > Duration.zero)
            aboutTime(statistics.duration),
          Fmt.count(statistics.words, 'Wort', 'Wörter'),
        ].join(' · '),
        child: ListView(
          shrinkWrap: true,
          padding: ReaderSheetFrame.padding,
          children: [
            const SectionHead('Schrift', top: 0),
            _choice(
              PageFont.values,
              format.font,
              // The whole name where there is room for it.
              (font) => narrow ? font.label.split(' New').first : font.label,
              (font) => format.copyWith(font: font),
            ),
            const SectionHead('Größe'),
            _choice(
              const [10.0, 11.0, 12.0, 13.0, 14.0],
              format.size,
              _number,
              (size) => format.copyWith(size: size),
            ),
            const SizedBox(height: StageSpace.m),
            Text(
              'Gemessen auf A4, für alle Stücke auf diesem Gerät. Das gilt '
              'für Länge und Ausdruck, nicht für die Anzeige in der App.',
              style: StageText.note.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: StageSpace.l),
            RowSheet(
              leading: false,
              children: [
                SheetRow(
                  key: const ValueKey('page-more'),
                  title: 'Mehr',
                  expanded: _more,
                  trailing: Icon(
                    _more
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                  ),
                  onTap: () => setState(() => _more = !_more),
                ),
                if (_more)
                  SwitchRow(
                    title: 'Seitenumbrüche anzeigen',
                    value: _pages.marks.value,
                    last: true,
                    onChanged: (shown) => _pages.marks.value = shown,
                  ),
              ],
            ),
            if (_more) ...[
              const SectionHead('Zeilenabstand'),
              _choice(
                const [1.0, 1.15, 1.5, 2.0],
                format.lineHeight,
                _number,
                (height) => format.copyWith(lineHeight: height),
              ),
              const SectionHead('Absatzabstand'),
              _choice(
                ParagraphGap.values,
                format.gap,
                (gap) => gap.label,
                (gap) => format.copyWith(gap: gap),
              ),
              const SectionHead('Rand'),
              _choice(
                const [15.0, 20.0, 25.4, 30.0],
                format.margin,
                (margin) => '${_number((margin).round() / 10)} cm',
                (margin) => format.copyWith(margin: margin),
              ),
              if (format != const PageFormat())
                Padding(
                  padding: const EdgeInsets.only(top: StageSpace.m),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () => _set(const PageFormat()),
                      child: const Text('Auf Vorgabe zurücksetzen'),
                    ),
                  ),
                ),
            ],
          ],
        ),
      );
    },
  );
}
