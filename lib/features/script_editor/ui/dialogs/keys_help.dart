import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../planning/planning_parts.dart' show commandKey;
import '../story/story_desk.dart';
import '../workspace/view_tabs.dart' show viewKey;
import '../workspace/workbench.dart' show EditorView;

/// All keys of the editor on one page, those of [area] first: a page of the
/// story, or the manuscript. What is on pages the member does not have is left
/// out, and so is the blank page where scenes cannot be written [freely].
Future<void> showKeysHelp(
  BuildContext context, {
  StoryArea? area,
  StoryAccess access = StoryAccess.all,
  bool freely = false,
}) => showDialog<void>(
  context: context,
  builder: (context) {
    final scheme = Theme.of(context).colorScheme;
    final writing = [
      if (freely)
        const _Keys('Auf dem Blatt', null, [
          ('Enter', 'Neuer Absatz'),
          ('#Enter', 'Neue Szene'),
          ('Rücktaste am Anfang', 'Mit dem Blatt davor verbinden'),
        ]),
      const _Keys('Schreiben', null, [
        ('Enter', 'Neue Zeile; vorgeschlagen ist, wer davor sprach'),
        ('Enter in leerer Zeile', 'Regieanweisung, noch einmal: fertig'),
        ('Umschalt+Enter', 'Umbruch innerhalb der Zeile'),
        ('#Enter', 'Neue Szene'),
        ('Rücktaste am Anfang', 'Mit der Zeile davor verbinden'),
        ('Tab, Umschalt+Tab', 'Zeilenart wechseln'),
        ('Esc', 'Zeile verlassen'),
      ]),
      const _Keys('Am Zeilenanfang', null, [
        ('/', 'Menü: Text, Regie, Licht, Ton, Szene …'),
        ('(', 'Regieanweisung; „(leise) Komm!“ bleibt Sprechtext'),
        ('ANNA:', 'Setzt die Rolle, ein neuer Name legt sie an'),
        ('ANNA (leise):', 'Dazu, wie es gesagt wird'),
        ('LICHT:', 'Lichtcue; ebenso TON:, TECHNIK:, REQUISITE:, MIKRO:'),
        ('Alt+Enter', 'Rolle ändern; mehrere mit Komma'),
      ]),
      const _Keys('Bewegen und ordnen', null, [
        ('Pfeiltasten', 'Über alle Zeilen hinweg'),
        ('Alt+Pfeil hoch, runter', 'Zeile verschieben'),
        ('Umschalt+Klick', 'Mehrere Zeilen wählen'),
        ('Umschalt+Pfeil', 'Auswahl erweitern'),
        ('Bild hoch, runter', 'Seitenweise'),
      ]),
    ];
    final views = EditorView.openFor(access);
    final pages = const [
      _Keys('Szenen', StoryArea.scenes, [
        ('Enter im Titel', 'Nächste Szene'),
        ('#Enter', 'Neue Szene, aus jedem Feld'),
        ('Alt+Enter', 'Szenenbogen öffnen'),
        ('Esc', 'Szenenbogen schließen'),
        ('Alt+Pfeil hoch, runter', 'Szene verschieben'),
        ('Rücktaste', 'Leere Szene wieder entfernen'),
      ]),
      _Keys('Beziehungen', StoryArea.relations, [
        ('Pfeiltasten', 'Von Figur zu Figur'),
        ('Enter', 'Figur wählen, Esc lässt sie los'),
        ('Entf', 'Gewählte Beziehung löschen'),
        ('+, −, 0', 'Größer, kleiner, das ganze Netz'),
      ]),
      _Keys('Stränge', StoryArea.strands, [
        ('Pfeiltasten', 'Von Feld zu Feld; Pos1 und Ende im Strang'),
        ('Tippen', 'Neuer Schritt, mit Enter noch einer'),
        ('Enter', 'Schritt umschreiben'),
        ('Leertaste', 'Bogen öffnen und schließen'),
        ('Alt+Pfeil', 'Schritt verschieben, auch in eine andere Szene'),
        ('#Enter', 'Als erzählt abhaken'),
        ('Entf', 'Schritt löschen'),
      ]),
      _Keys('Aufbau', StoryArea.structure, [
        ('Pfeil links, rechts', 'Von Szene zu Szene'),
        ('Pfeil hoch, runter', 'Spannung ändern, auch mit 1 bis 5'),
        ('Umschalt+Pfeil', 'Aktgrenze verschieben'),
        ('Entf', 'Spannung offen lassen'),
        ('Enter', 'Szene im Text zeigen'),
      ]),
      _Keys('Zeitleiste', StoryArea.timeline, [
        ('#Enter', 'Neues Ereignis darunter'),
        ('Alt+Pfeil hoch, runter', 'Ereignis verschieben'),
        ('Rücktaste', 'Leeres Ereignis wieder entfernen'),
      ]),
      _Keys('Notizbuch', StoryArea.notebook, [
        ('#Enter', 'Neue Notiz'),
        ('#F', 'Notizen durchsuchen'),
        ('Pfeil hoch, runter', 'Von Notiz zu Notiz, Enter schreibt darin'),
        ('Alt+Pfeil hoch, runter', 'Notiz verschieben'),
        ('Entf', 'Notiz löschen'),
      ]),
    ].where((keys) => access.hasPage(keys.area!)).toList();
    final always = _Keys('Überall', null, [
      if (views.length == EditorView.values.length)
        (
          '$viewKey+1 bis $viewKey+${views.length}',
          [for (final view in views) view.label].join(', '),
        )
      else
        (
          '$viewKey+Zahl',
          [
            for (final view in views) '${view.index + 1} ${view.label}',
          ].join(', '),
        ),
      ('#K', 'Zu Szene, Figur, Notiz oder Ansicht springen'),
      if (access.hasStory) ('#J', 'Gedanke festhalten'),
      ('#Z', 'Rückgängig, mit Umschalt wiederholen'),
      ('#F', 'Suchen; beim Schreiben im Text, mit Ersetzen'),
      ('#Umschalt+M', 'Randnotiz'),
      ('#S', 'Sofort speichern; das geschieht auch von selbst'),
    ]);
    final groups = area == null
        ? [...writing, always, ...pages]
        : [
            ...pages.where((keys) => keys.area == area),
            always,
            ...writing,
            ...pages.where((keys) => keys.area != area),
          ];
    // Not by a LayoutBuilder: a dialog asks how wide its content would be.
    final stacked =
        MediaQuery.sizeOf(context).width < 520 || StageText.isLarge(context);
    Widget row((String, String) entry) {
      final keys = Text(
        entry.$1.replaceFirst('#', '$commandKey+'),
        style: StageText.chip,
      );
      final text = Text(
        entry.$2,
        style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [keys, text],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 172, child: keys),
                  Expanded(child: text),
                ],
              ),
      );
    }

    return AlertDialog(
      title: const Text('Tasten'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final _Keys(:title, :entries) in groups) ...[
              Padding(
                padding: const EdgeInsets.only(top: StageSpace.m, bottom: 2),
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: StageText.section.copyWith(fontSize: 15),
                  ),
                ),
              ),
              for (final entry in entries) row(entry),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Schließen'),
        ),
      ],
    );
  },
);

class _Keys {
  const _Keys(this.title, this.area, this.entries);
  final String title;

  /// The page they work on; null for the manuscript and for all.
  final StoryArea? area;

  /// The keys, with `#` for the one that goes with commands, and what they do.
  final List<(String, String)> entries;
}
