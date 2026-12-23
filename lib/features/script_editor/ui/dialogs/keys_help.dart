import 'package:flutter/material.dart';

import '../../../../app/theme/stage_tokens.dart';
import '../planning/planning_parts.dart' show commandKey;

/// All keys of the editor on one page.
Future<void> showKeysHelp(BuildContext context) => showDialog<void>(
  context: context,
  builder: (context) {
    final scheme = Theme.of(context).colorScheme;
    final groups = {
      'Schreiben': [
        ('Enter', 'Neue Zeile; vorgeschlagen ist, wer davor sprach'),
        ('Enter in leerer Zeile', 'Regieanweisung, noch einmal: fertig'),
        ('Umschalt+Enter', 'Umbruch innerhalb der Zeile'),
        ('$commandKey+Enter', 'Neue Szene'),
        ('Rücktaste am Anfang', 'Mit der Zeile davor verbinden'),
        ('Tab, Umschalt+Tab', 'Zeilenart wechseln'),
        ('Esc', 'Zeile verlassen'),
      ],
      'Am Zeilenanfang': [
        ('/', 'Menü: Text, Regie, Licht, Ton, Szene …'),
        ('(', 'Regieanweisung; „(leise) Komm!“ bleibt Sprechtext'),
        ('ANNA:', 'Setzt die Rolle, ein neuer Name legt sie an'),
        ('ANNA (leise):', 'Dazu, wie es gesagt wird'),
        ('LICHT:', 'Macht daraus einen Lichtcue, ebenso TON: und TECHNIK:'),
        ('Alt+Enter', 'Rolle ändern; mehrere mit Komma'),
      ],
      'Bewegen und ordnen': [
        ('Pfeiltasten', 'Über alle Zeilen hinweg'),
        ('Alt+Pfeil hoch, runter', 'Zeile verschieben'),
        ('Umschalt+Klick', 'Mehrere Zeilen wählen'),
        ('Umschalt+Pfeil', 'Auswahl erweitern'),
        ('Bild hoch, runter', 'Seitenweise'),
        ('$commandKey+K', 'Zu Szene oder Rolle springen'),
      ],
      'Überall': [
        ('$commandKey+Z', 'Rückgängig, mit Umschalt wiederholen'),
        ('$commandKey+F', 'Suchen und ersetzen'),
        ('$commandKey+Umschalt+M', 'Randnotiz'),
        ('$commandKey+S', 'Sofort speichern (geschieht auch von selbst)'),
      ],
    };
    Widget row((String, String) entry) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: LayoutBuilder(
        builder: (context, box) {
          final keys = Text(entry.$1, style: StageText.chip);
          final text = Text(
            entry.$2,
            style: StageText.note.copyWith(color: scheme.onSurfaceVariant),
          );
          return box.maxWidth < 380 || StageText.isLarge(context)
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
                );
        },
      ),
    );
    return AlertDialog(
      title: const Text('Tasten'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final MapEntry(key: title, value: entries)
                in groups.entries) ...[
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
