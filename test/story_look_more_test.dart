import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'story_fixture.dart';
import 'story_look.dart';
import 'story_strands_fixture.dart' show longStory;

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadStoryFonts();
  });

  look('above', fullStory, lookAbove, quality: true);
  look('blank', blankStory, lookViews, quality: true);
  look('long', longStory, lookViews);
}
