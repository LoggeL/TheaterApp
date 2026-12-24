/// The parts all pages of the story are made of. This import is enough for a
/// page: it brings the tokens, the shared widgets, the book and its edits.
///
/// A page with a list is a [StorySplit]; what is chosen in it is a
/// [StoryScroll] of a [StoryPageHead], [StoryField]s and [StorySection]s with
/// [QuietFields] and [RefChips]. Everything begins at the left edge of its
/// place and brings targets of 44 with it. A page without a list wraps itself
/// in one [StoryBuilder].
library;

export '../../../../../app/theme/stage_theme.dart';
export '../../../../../shared/layout/breakpoints.dart';
export '../../../../../shared/navigation.dart' show openPage;
export '../../../../../shared/widgets.dart';
export '../../../domain/story/story_edits.dart';
export '../../../domain/story/story_text.dart';
export '../../../domain/story/story_words.dart';
export '../../actions/line_actions.dart' show DeskAction;
export '../../planning/planning_parts.dart'
    show InlineField, announce, commandKey, hasKeyboard;
export '../../undo_message.dart';
export '../story_desk.dart';
export 'choice_menu.dart';
export 'done_mark.dart';
export 'more_menu.dart';
export 'pick_refs.dart';
export 'story_builder.dart';
export 'story_color.dart';
export 'story_field.dart';
export 'story_page.dart';
export 'story_refs.dart';
export 'story_split.dart';
