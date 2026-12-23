import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Which groups of the collection are open, remembered on this device. Only
/// what somebody opened or closed by hand is kept: every other group follows
/// the page's own choice. Without storage that choice always applies and a
/// failed save is ignored.
class WardrobePreferences extends ChangeNotifier {
  WardrobePreferences({
    @visibleForTesting Future<SharedPreferences> Function()? loadPreferences,
  }) : _loadPreferences = loadPreferences ?? SharedPreferences.getInstance {
    loaded = _restore();
  }

  static const openKey = 'stageRunner.wardrobe.openGroups';
  static const closedKey = 'stageRunner.wardrobe.closedGroups';

  final Future<SharedPreferences> Function() _loadPreferences;
  final _chosen = <String, bool>{};
  bool _disposed = false;

  /// Completes even when storage is unavailable.
  late final Future<void> loaded;

  Future<void> _restore() async {
    try {
      final preferences = await _loadPreferences();
      if (_disposed) return;
      final open = preferences.getStringList(openKey) ?? const [];
      final closed = preferences.getStringList(closedKey) ?? const [];
      for (final id in open) {
        _chosen.putIfAbsent(id, () => true);
      }
      for (final id in closed) {
        _chosen.putIfAbsent(id, () => false);
      }
      if (_chosen.isNotEmpty) notifyListeners();
    } catch (_) {
      // Only a convenience: the groups start as the page chooses.
    }
  }

  /// Whether the group [id] was opened (true) or closed (false) by hand;
  /// null for one nobody touched.
  bool? operator [](String id) => _chosen[id];

  void setOpen(String id, bool open) {
    if (_disposed || _chosen[id] == open) return;
    _chosen[id] = open;
    notifyListeners();
    _save();
  }

  Future<void> _save() async {
    try {
      final preferences = await _loadPreferences();
      List<String> ids(bool open) => [
        for (final e in _chosen.entries)
          if (e.value == open) e.key,
      ];
      await preferences.setStringList(openKey, ids(true));
      await preferences.setStringList(closedKey, ids(false));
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
