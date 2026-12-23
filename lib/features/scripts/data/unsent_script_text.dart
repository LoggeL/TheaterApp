import '../../../core/app_controller.dart';

/// What was written into scripts and is only on this device, for pages that
/// say whether everything got to the server.
extension UnsentScriptText on AppController {
  /// Goes out by itself once there is a connection.
  Set<String> get waitingScripts => unsentScripts.value.waiting;

  /// Stays here until somebody has decided about it.
  bool get hasScriptTextToDecide {
    final unsent = unsentScripts.value;
    return unsent.undecided.isNotEmpty || unsent.lost.isNotEmpty;
  }

  bool get hasUnsentScriptText =>
      waitingScripts.isNotEmpty || hasScriptTextToDecide;

  /// The titles of the plays with such text, as far as they are known.
  List<String> get unsentScriptTitles {
    final unsent = unsentScripts.value;
    return {
      for (final id in {...unsent.waiting, ...unsent.undecided})
        productionById(id)?.title ?? '',
      for (final script in unsent.lost.values) script.title,
    }.where((title) => title.isNotEmpty).toList();
  }

  /// E.g. 'Drehbuchtext zu „Das zwölfte Stück“'.
  String get unsentScriptTextName {
    final titles = [for (final title in unsentScriptTitles) '„$title“'];
    if (titles.isEmpty) return 'Drehbuchtext';
    final last = titles.removeLast();
    return 'Drehbuchtext zu ${titles.isEmpty ? last : '${titles.join(', ')} und $last'}';
  }
}
