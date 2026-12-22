import '../../../core/app_controller.dart';

/// Whether rounds count for the shared leaderboard: the server must offer it,
/// and the demo has no server.
bool leaderboardAvailable(AppController controller) =>
    !controller.isDemo && controller.supports('stageRunner');

/// Whether the app asks for the Monatsrangliste (`runnerMonthlyLeaderboard`):
/// the best run of each member in the current Berlin calendar month.
bool monthlyBoardAvailable(AppController controller) =>
    leaderboardAvailable(controller) &&
    controller.supports('runnerMonthlyLeaderboard');

/// Whether the app asks for the collection ranking ("wer hat die
/// kompletteste Sammlung", `runnerCollection`): the server must announce it,
/// and it needs the shared list and the wardrobe. Should a server still
/// answer with 404, [loadCollectionBoard] gives null and the menu leaves it
/// out quietly.
bool collectionBoardAvailable(AppController controller) =>
    leaderboardAvailable(controller) &&
    wardrobeAvailable(controller) &&
    controller.supports('runnerCollection');

/// Whether the "Garderobe" (costume crates for the metres run) is offered:
/// the server must announce it. The demo has no server and no wardrobe: the
/// catalog and its pictures live on the server.
bool wardrobeAvailable(AppController controller) =>
    !controller.isDemo &&
    controller.supports('stageRunner') &&
    controller.supports('runnerUnlocks');

/// Duplicates, shine, gage, trades and purchases (`runnerDupes`).
bool dupesAvailable(AppController controller) =>
    wardrobeAvailable(controller) && controller.supports('runnerDupes');

/// The shared "Ensemble-Strecke" of all players (`runnerEnsemble`).
bool ensembleAvailable(AppController controller) =>
    wardrobeAvailable(controller) && controller.supports('runnerEnsemble');

/// The Tagesbonus (`runnerDailyBonus`): the first run of a Berlin calendar
/// day counts twice for the crates. The server always credits it; the app
/// only shows it when the server announces the feature.
bool dailyBonusAvailable(AppController controller) =>
    wardrobeAvailable(controller) && controller.supports('runnerDailyBonus');

/// The private "Termin-Kiste" for an own commitment to an event
/// (`runnerEventCrates`); it opens with duplicates, like the Missionskiste.
bool eventCratesAvailable(AppController controller) =>
    dupesAvailable(controller) && controller.supports('runnerEventCrates');

/// Set-specific crates earned by contributing to a released skin pack.
bool packGoalsAvailable(AppController controller) =>
    dupesAvailable(controller) && controller.supports('runnerPackGoals');

/// Role figures (`runnerRoleFigures`): every stage role is a figure of its
/// own with its own rarity, no role variants. The app asks for them with
/// `roles`; older servers keep sending a figure per person with variants.
bool roleFiguresAvailable(AppController controller) =>
    wardrobeAvailable(controller) && controller.supports('runnerRoleFigures');

/// Unique figures (`runnerUniqueFigures`): one non-human character per play,
/// unlocked by owning all of its role figures. The app asks for them with
/// `unique`; without it the server leaves them out entirely.
bool uniqueFiguresAvailable(AppController controller) =>
    roleFiguresAvailable(controller) &&
    controller.supports('runnerUniqueFigures');

/// Crate points (`runnerCratePoints`): the own crates count the runs'
/// points, not their metres. The app reads the unit from each progress
/// (`unit: points`), so this only says whether the server announced it.
bool cratePointsAvailable(AppController controller) =>
    wardrobeAvailable(controller) && controller.supports('runnerCratePoints');

/// Crate targets (`runnerCrateTargets`): a crate of the own runs opens as
/// the Zufallskiste or aimed at a play or the Technik-Kiste.
bool crateTargetsAvailable(AppController controller) =>
    dupesAvailable(controller) && controller.supports('runnerCrateTargets');

/// The Monatsgala (`runnerMonthlyGala`): prizes from the Monatsrangliste, the
/// Gala-Kisten (they open with duplicates) and the masks of the winners.
bool monthlyGalaAvailable(AppController controller) =>
    dupesAvailable(controller) && controller.supports('runnerMonthlyGala');

/// The rewards of the Wochenprobe (`runnerWeeklyRewards`): a Wochenkiste
/// for every ranked week (they open with duplicates) and the Pokale of the
/// places 1 to 3.
bool weeklyRewardsAvailable(AppController controller) =>
    dupesAvailable(controller) &&
    weeklyAvailable(controller) &&
    controller.supports('runnerWeeklyRewards');

/// Crates bought with gage and opened at once (`runnerGageCrates`).
bool gageCratesAvailable(AppController controller) =>
    dupesAvailable(controller) && controller.supports('runnerGageCrates');

/// The "Tagesmissionen" (`runnerMissions`): three missions a day, measured
/// on the own runs. The server picks them, sets the targets, checks the runs
/// and pays out; the app shows them and tells live when a run makes one.
bool missionsAvailable(AppController controller) =>
    wardrobeAvailable(controller) && controller.supports('runnerMissions');

/// Whether the server announces the visual daily stage calendar
/// (`runnerCalendar`). Parsing embedded calendar payloads works regardless
/// so forward-compatible responses and tests render cleanly; this flag guards
/// dedicated endpoint calls to avoid 404s on older servers.
bool stageCalendarAvailable(AppController controller) =>
    wardrobeAvailable(controller) && controller.supports('runnerCalendar');

/// The Wochenprobe (`runnerWeekly`): one course for everyone per Berlin
/// calendar week, three ranked attempts each and as much training as
/// anyone likes on it, its own ranking with the runs as ghosts, and once the
/// week is over a Wochenkiste for everyone who ran a ranked attempt, plus a
/// Pokal and Gage for the places 1 to 3. Its runs count for the crates,
/// missions and Gage like any other; ranked runs also count for the
/// all-time and monthly leaderboards, training does not.
bool weeklyAvailable(AppController controller) =>
    leaderboardAvailable(controller) && controller.supports('runnerWeekly');
