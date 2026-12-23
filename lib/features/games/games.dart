/// Public API of the games feature: a small game for the ensemble with a
/// shared leaderboard, reached through [SecretTap]: five quick taps on the
/// [HeaderLogo] or seven on the logo in "Über die App". Admins also find
/// the Skin-Viewer of all its skins in the settings ([openAdminSkinViewer])
/// and the dates of its drops ([openAdminReleaseSchedule]).
/// Who has run more than ten times also finds it in the navigation
/// ([gameEntryShown]).
///
/// The game's pages load on first use (`ui/open_games.dart`); nothing here
/// may import them directly.
library;

export 'data/admin_releases_api.dart' show adminReleasesAvailable;
export 'data/admin_skins_api.dart' show adminSkinsAvailable;
export 'ui/game_entry.dart';
export 'ui/header_logo.dart';
export 'ui/open_games.dart' hide prepareGame;
export 'ui/secret_tap.dart';
