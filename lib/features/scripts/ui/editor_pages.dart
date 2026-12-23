/// The script editor with its pages. Imported only deferred, by
/// `open_editor.dart`: few write scripts, so the start does not wait for it.
/// `test/deferred_parts_test.dart` holds that.
library;

import '../../script_editor/state/script_editor_session.dart'
    show ScriptEditorSession;
import '../../script_editor/ui/dialogs/edition_screen.dart' show EditionScreen;
import '../../script_editor/ui/planning/planning.dart' show ReadThroughScreen;
import '../../script_editor/ui/script_editor_screen.dart'
    show ScriptEditorScreen;

export '../../script_editor/ui/script_editor_screen.dart'
    show ScriptEditorScreen;

/// See [ScriptEditorSession.sendWaiting].
const sendWaitingScripts = ScriptEditorSession.sendWaiting;

/// Goes with `perfScreenNames` in `lib/app/perf_screens.dart`.
const Map<Type, String> editorScreenNames = {
  EditionScreen: 'EditionScreen',
  ReadThroughScreen: 'ReadThroughScreen',
  ScriptEditorScreen: 'ScriptEditorScreen',
};
