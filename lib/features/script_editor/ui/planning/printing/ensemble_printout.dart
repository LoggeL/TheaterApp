part of 'printout_pdf_exporter.dart';

/// Who of the ensemble is what in which scene, and what they do there.
extension _EnsemblePrintout on _Printout {
  static const _first = 136.0, _second = 112.0, _gap = 10.0;
  static const double _rest = _first + _second + 2 * _gap;

  void ensemble() {
    final (:plan, :byScene) = job.ensemble!;
    final pages = _Pages();
    pw.Widget heads() => pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 4),
      padding: const pw.EdgeInsets.only(bottom: 3),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _hairline, width: .6)),
      ),
      child: pw.Row(
        children: [
          for (final (name, width) in [
            (byScene ? 'Person' : 'Szene', _first + _gap),
            ('Rolle', _second + _gap),
            ('Was passiert', _width - _rest),
          ])
            pw.SizedBox(
              width: width,
              child: set.single([_Printout._small(name)]),
            ),
        ],
      ),
    );
    final name = PrintKind.ensemble.label;
    _add(pages, title: '${job.title} · $name', columns: heads(), [
      ..._titleBlock(job.title, [
        ['$name nach ${byScene ? 'Szenen' : 'Personen'}', ?_draft].join(' · '),
        if (plan.hasWishes) 'Mit Wunschbesetzung, gefragt hat sie noch niemand',
      ]),
      pw.SizedBox(height: 16),
      heads(),
      if (byScene)
        ..._byScenes(plan, pages)
      else ...[
        for (final row in plan.people) ..._person(row, pages),
        for (final (i, row) in plan.open.indexed)
          ..._person(row, pages, title: i == 0 ? 'Noch unbesetzt' : null),
      ],
    ]);
  }

  List<pw.Widget> _byScenes(EnsemblePlan plan, _Pages pages) => [
    for (final PlanScene(:scene, :parts, :groups) in plan.scenes) ...[
      ..._heading(scene, pages, compact: true),
      if (parts.isEmpty && groups.isEmpty)
        ..._paragraph([
          const Run('Noch ist hier niemand.', size: 10.5, color: _grey),
        ]),
      for (final row in [
        for (final part in parts)
          _line(
            playerWords(part),
            part.role.name,
            doingWords(part),
            open: part.cast == null,
          ),
        for (final group in groups)
          _line(groupMembers(group), group.name, groupWords(group)),
      ])
        ...row.map(
          (r) => _placed(r, (page) => pages.at(page, sceneName(scene))),
        ),
    ],
  ];

  List<pw.Widget> _person(PlanRow row, _Pages pages, {String? title}) {
    final lines = [
      for (final (:scene, :parts) in row.stays)
        for (final (i, part) in parts.indexed)
          _line(
            i == 0 ? sceneName(scene) : '',
            row.isOpen ? '' : castName(part.role, part.cast?.origin),
            doingWords(part),
          ),
      if (row.stays.isEmpty)
        _paragraph([
          const Run('Kommt in keiner Szene vor.', size: 10.5, color: _grey),
        ]),
    ];
    final head = pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        if (title != null) _section(title),
        for (final line in set.lay([
          Run(row.name, face: Face.bold, size: 12),
          if (!row.isOpen) Run('   ${rolesWords(row)}', size: 10, color: _grey),
        ], _width))
          pw.SizedBox(height: 17, child: set.single(line)),
        _rule(top: 2, bottom: 4),
      ],
    );
    return [
      // Room for the name and the first scenes.
      pw.NewPage(freeSpace: title == null ? 90 : 130),
      pw.SizedBox(height: 16),
      _placed(pw.Inseparable(child: head), (page) => pages.at(page, row.name)),
      for (final widgets in lines)
        ...widgets.map((r) => _placed(r, (page) => pages.at(page, row.name))),
    ];
  }

  List<pw.Widget> _line(
    String first,
    String second,
    String rest, {
    bool open = false,
  }) => [
    ...set.rows([
      _column([
        Run(
          first,
          face: open ? Face.regular : Face.bold,
          size: 10,
          color: open ? _grey : PdfColors.black,
        ),
      ], _first),
      _column([Run(second, size: 10)], _second),
      _column([Run(rest, size: 10.5)], _width - _rest),
    ]),
    pw.SizedBox(height: 4),
  ];
}
