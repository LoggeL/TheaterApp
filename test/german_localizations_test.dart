import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
// The tables Flutter's own delegates use, to compare with.
// ignore: implementation_imports
import 'package:flutter_localizations/src/l10n/generated_date_localizations.dart'
    as flutter_dates;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbols.dart';
import 'package:intl/intl.dart' as intl;
// ignore: implementation_imports
import 'package:intl/src/date_format_internal.dart' as loaded;
import 'package:theater_app/app/german_localizations.dart';

const _german = Locale('de');

Future<T> _load<T>(List<LocalizationsDelegate<dynamic>> delegates) async =>
    await delegates
            .firstWhere((d) => d.type == T && d.isSupported(_german))
            .load(_german)
        as T;

/// Everything Flutter's date and time widgets show, over a whole year.
List<String> _material(MaterialLocalizations l) => [
  for (var day = 0; day < 366; day++)
    for (final date in [DateTime(2028, 1, 1 + day)])
      for (final format in [
        l.formatFullDate,
        l.formatMediumDate,
        l.formatShortDate,
        l.formatCompactDate,
        l.formatMonthYear,
        l.formatShortMonthDay,
        l.formatYear,
      ])
        format(date),
  for (var hour = 0; hour < 24; hour++)
    for (final always24 in [false, true])
      l.formatTimeOfDay(
        TimeOfDay(hour: hour, minute: 5),
        alwaysUse24HourFormat: always24,
      ),
  '${l.narrowWeekdays} ${l.firstDayOfWeekIndex} ${l.dateHelpText}',
  '${l.parseCompactDate('24.12.2026')}',
  l.formatDecimal(1234567),
  l.selectedRowCountTitle(3),
  l.pageRowsInfoTitle(1, 10, 1200, true),
  l.tabLabel(tabIndex: 2, tabCount: 5),
  l.aboutListTileTitle('Theater-App'),
  l.scrimOnTapHint('Menü'),
  l.licensesPackageDetailText(2),
  l.remainingTextFieldCharacterCount(1),
];

List<String> _cupertino(CupertinoLocalizations l) => [
  for (var month = 1; month <= 12; month++) ...[
    l.datePickerMonth(month),
    l.datePickerStandaloneMonth(month),
    l.datePickerMediumDate(DateTime(2027, month, month)),
    l.datePickerDayOfMonth(month, month % 7),
  ],
  for (var i = 0; i < 24; i++) ...[
    l.datePickerHour(i),
    l.datePickerHourSemanticsLabel(i) ?? '-',
    l.datePickerMinute(i),
    l.datePickerMinuteSemanticsLabel(i) ?? '-',
    l.timerPickerHour(i),
    l.timerPickerHourLabel(i) ?? '-',
    l.timerPickerSecond(i),
  ],
  '${l.datePickerDateOrder} ${l.datePickerDateTimeOrder}',
  l.datePickerYear(2027),
  l.tabSemanticsLabel(tabIndex: 1, tabCount: 5),
];

void main() {
  // First: Flutter's delegates fill the same tables once they load.
  test('dates and formats need no other language', () async {
    initializeGermanDates();
    expect(intl.Intl.defaultLocale, 'de');
    final day = DateTime(2026, 3, 3, 19, 5);
    // Formats that name no language must not ask for American English.
    expect(
      intl.DateFormat('EEEE, d. MMMM y').format(day),
      'Dienstag, 3. März 2026',
    );
    expect(
      intl.DateFormat('dd.MM.yyyy, HH:mm').format(day),
      '03.03.2026, 19:05',
    );
    expect(intl.DateFormat('EEE d. MMM', 'de').format(day), 'Di. 3. März');
    expect(intl.NumberFormat.decimalPattern().format(12345.5), '12.345,5');

    expect((loaded.dateTimeSymbols as Map).keys, ['de']);
    final symbols = loaded.dateTimeSymbols['de'] as DateSymbols;
    final flutter = flutter_dates.dateSymbols['de']!;
    expect(symbols.serializeToMap(), flutter.serializeToMap());
    expect(loaded.dateTimePatterns['de'], flutter_dates.datePatterns['de']);
  });

  test('Flutter says the same as with all of its languages', () async {
    final material = _material(await _load(germanLocalizations));
    final cupertino = _cupertino(await _load(germanLocalizations));
    final all = GlobalMaterialLocalizations.delegates;
    expect(material, _material(await _load(all)));
    expect(cupertino, _cupertino(await _load(all)));
    expect(material, contains('Donnerstag, 24. Februar 2028'));
    // The classes hold every other text: labels, hints, what is read out.
    expect(
      [
        (await _load<MaterialLocalizations>(germanLocalizations)).runtimeType,
        (await _load<CupertinoLocalizations>(germanLocalizations)).runtimeType,
        (await _load<WidgetsLocalizations>(germanLocalizations)).runtimeType,
      ],
      [
        (await _load<MaterialLocalizations>(all)).runtimeType,
        (await _load<CupertinoLocalizations>(all)).runtimeType,
        (await _load<WidgetsLocalizations>(all)).runtimeType,
      ],
    );
  });

  testWidgets('the calendar and its labels are German', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: _german,
        supportedLocales: const [_german],
        localizationsDelegates: germanLocalizations,
        home: Scaffold(
          appBar: AppBar(),
          body: DatePickerDialog(
            initialDate: DateTime(2026, 12, 24),
            firstDate: DateTime(2026),
            lastDate: DateTime(2027, 12, 31),
          ),
        ),
      ),
    );
    final handle = tester.ensureSemantics();
    expect(find.text('Dezember 2026'), findsOneWidget);
    expect(find.text('Datum auswählen'), findsOneWidget);
    expect(find.text('Abbrechen'), findsOneWidget);
    expect(find.byTooltip('Nächster Monat'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('24, Donnerstag, 24. Dezember 2026')),
      findsOneWidget,
    );
    handle.dispose();
  });
}
