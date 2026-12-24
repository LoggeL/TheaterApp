import 'dart:async';

import '../../../../../core/app_controller.dart';
import '../../../../../core/json.dart';
import '../../../domain/story/story_checks.dart';
import '../story_desk.dart';

/// The hints of a play the author does not want to see again. Kept on the
/// device like the settings of the reader; without an account they are only
/// known as long as the page is.
class HiddenHints {
  HiddenHints(this._desk)
    : _keys = {
        for (final key in jsonList(
          _desk.controller?.preferences[preference(_desk.editor.productionId)],
        ))
          '$key',
      };
  final StoryDesk _desk;
  final Set<String> _keys;

  static String preference(String productionId) =>
      'story.$productionId.hiddenHints';

  /// By what it is about, not by its words: they change with every scene.
  static String _keyOf(StoryHint hint) => '${hint.kind.name} ${hint.ref}';

  bool contains(StoryHint hint) => _keys.contains(_keyOf(hint));

  void hide(StoryHint hint) {
    if (_keys.add(_keyOf(hint))) _save();
  }

  void show(Iterable<StoryHint> hints) {
    _keys.removeAll(hints.map(_keyOf));
    _save();
  }

  void _save() => unawaited(
    _desk.controller?.setPreference(
      preference(_desk.editor.productionId),
      _keys.isEmpty ? null : _keys.toList(),
      notify: false,
    ),
  );
}
