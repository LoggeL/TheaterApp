import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether the manuscript shows where pages begin, remembered on this device
/// for all plays. They are shown until somebody turns that off.
class PageMarksStore extends ValueNotifier<bool> {
  PageMarksStore() : super(true) {
    _restore();
  }

  @visibleForTesting
  static const key = 'script_page_marks';

  bool _changed = false, _disposed = false;

  Future<void> _restore() async {
    try {
      final stored = (await SharedPreferences.getInstance()).getBool(key);
      if (_disposed || _changed || stored == null) return;
      super.value = stored;
    } catch (_) {
      // Then they are shown.
    }
  }

  @override
  set value(bool shown) {
    if (_disposed) return;
    _changed = true;
    super.value = shown;
    _save(shown);
  }

  Future<void> _save(bool shown) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(key, shown);
    } catch (_) {
      // The choice still holds for now.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
