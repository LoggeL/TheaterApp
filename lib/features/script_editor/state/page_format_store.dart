import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/planning/page_format.dart';

/// The page by which this person measures how long a play is, remembered on
/// this device for all plays. Without storage, and for whatever is stored but
/// cannot be read, it is the default one.
class PageFormatStore extends ValueNotifier<PageFormat> {
  PageFormatStore({
    @visibleForTesting Future<SharedPreferences> Function()? loadPreferences,
  }) : _loadPreferences = loadPreferences ?? SharedPreferences.getInstance,
       super(const PageFormat()) {
    loaded = _restore();
  }

  @visibleForTesting
  static const key = 'script_page_format';

  final Future<SharedPreferences> Function() _loadPreferences;
  bool _restoring = false, _changed = false, _disposed = false;

  /// Completes even when storage is unavailable.
  late final Future<void> loaded;

  Future<void> _restore() async {
    try {
      final stored = (await _loadPreferences()).getString(key);
      // What was chosen in the meantime is newer.
      if (_disposed || _changed || stored == null) return;
      final json = jsonDecode(stored);
      if (json is! Map<String, Object?>) return;
      _restoring = true;
      value = PageFormat.fromJson(json);
    } catch (_) {
      // Only a convenience: the pages are those of a new document.
    } finally {
      _restoring = false;
    }
  }

  /// Applies at once and is kept for the next visit.
  @override
  set value(PageFormat format) {
    if (_disposed) return;
    if (!_restoring) _changed = true;
    super.value = format;
    if (!_restoring) _save(format);
  }

  Future<void> _save(PageFormat format) async {
    try {
      final preferences = await _loadPreferences();
      // Quick changes one after the other: the last one counts.
      if (format == value) {
        await preferences.setString(key, jsonEncode(format.toJson()));
      }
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
