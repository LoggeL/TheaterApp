import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'story_fixture.dart';
import 'story_look.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('de');
    await loadStoryFonts();
  });

  look('full', fullStory, lookViews, members: true, quality: true);
  look('chosen', fullStory, lookChosen, members: true, quality: true);
}
