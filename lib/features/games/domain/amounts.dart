import 'package:intl/intl.dart';

/// Amounts the game shows. A no-break space keeps the number and its unit on
/// one line: in a narrow card "3 %" would end as "3" above "%".
const nbsp = '\u00A0';

final _number = NumberFormat.decimalPattern('de');

/// "1.240 Gage", "1 Gage".
String gageText(int gage) => '${_number.format(gage)}${nbsp}Gage';

/// "3 %": an already formatted number.
String percentText(Object number) => '$number$nbsp%';
