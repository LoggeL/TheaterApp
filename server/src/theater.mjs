import { berlinDateTime, customReminderMinutes, defaultReminders, eventNotificationBody } from './event-notification.mjs';
import { berlinDay, berlinParts, fromBerlin, seriesExtension, seriesOccurrences, seriesRetime, seriesRhythm, seriesSummary, seriesUntil } from './event-series.mjs';
import { compareProductionsNewestFirst } from './production-order.mjs';
import { forgetScriptAuthor } from './script-source.mjs';
import { forgetAiRunsOf } from './story-ai-store.mjs';
import { authorChanged, claimDrafts, isLeft, isPrivate, ownsStory, seesScript, storiesOwned } from './story-access.mjs';
import { forgetReviewer } from './scene-shares.mjs';
import { leadPushKinds, memberPushKinds } from './push-kinds.mjs';
import { migrateSharedSpeakers, sharedSpeakersMigrationId, splitSharedSpeakers } from './shared-speakers.mjs';
import { feedbackList, feedbackTicketsMigrationId, forgetFeedbackAccount, forgetFeedbackPerson, migrateFeedbackTickets, setFeedbackStatus, submitFeedback } from './feedback-tickets.mjs';
import { checkRunStats, missions, rerollMission, runnerCourse } from './runner-missions.mjs';
import { forgetMissionLog } from './runner-mission-log.mjs';
import { findRound, finishRound, roundOrder, startRound } from './runner-rounds.mjs';
import { autoCheckins, eventCrateNotice, forgetEventCrates, settleCheckinCrate } from './runner-event-crates.mjs';
import { buyItem, bundledCatalog, collectionBoard, ensembleSeen, galaSeen, openCrate, ownedIdsReadOnly, recordRun, runMeters, runPoints, runnerCalendar, runnerFigure, runnerOutfit, secureRandom, selectOutfit, skinFile, tradeGage, uniqueSeen, wardrobe } from './runner-wardrobe.mjs';
import { bundledContentReleases, parseContentReleases, releasedCatalog, releaseIsActive } from './runner-content-releases.mjs';
import { adventPhase, stageCalendarFields } from './runner-advent.mjs';
import { forgetNotices, noticeSeen, notices } from './notices.mjs';
import { packGoalsView } from './runner-pack-goals.mjs';
import { adminRunnerCatalog, adminRunnerSkin } from './runner-admin-catalog.mjs';
import { adminReleaseSchedule, rescheduleRelease, withReleaseOverrides } from './runner-release-schedule.mjs';
import { forgetMonthScores, periodBoard, rankedBoard, recordMonthRun } from './runner-monthly.mjs';
import { forgetGala, galaView } from './runner-gala.mjs';
import { checkGhost, forgetWeekly, recordWeeklyRun, startWeeklyRound, weeklyAnswer, weeklyResults, weeklySeen, weeklyView } from './runner-weekly.mjs';
import { createHash, randomUUID } from 'node:crypto';
import { archiveForm, attachForm, checkFormSubmissionOpen, forgetFormGenerations, forgetFormSubmissions, formStatus, saveForm, submitForm, withdrawForm } from './forms.mjs';
import {
  countApprovedActiveAdmins, deleteRolePermissions, effectiveRightsFromRoleIds, ensureAdminRole,
  ensureDedicatedRightRole, migrateRolePermissions, normalizeRolePermissions, personRolesPublic,
  personRolesWithPermissions, reconcileRolePermissions, rolePermissionKeys, rolePermissionsMigrationId,
  rolePermissionsOf, samePermissionSet, setRolePermissions, translateLegacyRightsToRoleIds,
} from './role-permissions.mjs';

// Machine-readable reasons next to the German message; clients branch on `code`, never on the text.
const defaultCodes = { 400: 'invalid', 401: 'unauthenticated', 403: 'forbidden', 404: 'not_found', 409: 'conflict', 413: 'too_large' };
export class AppError extends Error {
  constructor(status, message, code = defaultCodes[status] ?? 'error') { super(message); this.status = status; this.code = code; }
}
const fail = (status, message, code) => { throw new AppError(status, message, code); };
const text = (value, max = 250) => typeof value === 'string' ? value.trim().slice(0, max) : '';
const required = (value, label, max) => text(value, max) || fail(400, `${label} fehlt.`);
const now = () => new Date().toISOString();
// One for all: creating a formatter costs far more than using it, and a snapshot needs the day of
// every event.
const dayFormat = new Intl.DateTimeFormat('sv-SE', { timeZone: 'Europe/Berlin' });
const day = value => dayFormat.format(new Date(value));
const date = value => typeof value === 'string' && Number.isFinite(Date.parse(value)) ? new Date(value).toISOString() : fail(400, 'Ungültige Zeitangabe.');
const id = () => randomUUID();
const list = value => Array.isArray(value) ? value : [];
// Rows written before multiple answers were supported have a single optionId.
const ballotChoices = vote => vote?.optionIds ?? (vote?.optionId ? [vote.optionId] : []);

function pollOptions(input, oldOptions, ballots) {
  const rows = list(input);
  const labels = rows.map(o => required(o?.label, 'Antwort', 200));
  if (labels.length < 2 || labels.length > 12 || new Set(labels.map(x => x.toLocaleLowerCase('de'))).size !== labels.length) fail(400, 'Bitte 2 bis 12 unterschiedliche Antworten eingeben.');
  // Older editors send only labels. With votes present they can still save other fields.
  const legacy = rows.every(o => o.id == null);
  if (legacy && ballots.length && JSON.stringify(labels) !== JSON.stringify(oldOptions.map(o => o.label))) fail(409, 'Bitte aktualisiere die App, um diese Antworten zu ändern.');
  const options = rows.map((row, i) => {
    if (row.id != null && !oldOptions.some(o => o.id === row.id)) fail(400, 'Unbekannte Antwort.');
    const existingId = legacy ? oldOptions.find(o => o.label === labels[i])?.id : row.id;
    return { id: existingId ?? id(), label: labels[i] };
  });
  const retained = new Set(options.map(o => o.id));
  if (retained.size !== options.length) fail(400, 'Eine Antwort wurde doppelt angegeben.');
  if (ballots.some(v => ballotChoices(v).some(choice => !retained.has(choice)))) fail(409, 'Antworten mit Stimmen können nicht entfernt werden.');
  return options;
}
// Members can still confirm or report a late arrival, but no longer decline.
const declineCutoffMs = 60 * 60 * 1000;
// Changes are pushed only for events in the near future, like the events badge.
export const changePushWindowDays = 14;
// Participation is only summarized for recent, binding events.
export const participationWindowDays = 183;
const voluntaryEventTypes = ['social'];
// Admin reminders (nudges) per message, event, poll or slot pool are rate-limited.
export const remindCooldownMs = 10 * 60 * 1000;
// Declines this close to the start are pushed to admins, holders of the events right and the production's directors.
export const lateDeclineWindowMs = 24 * 60 * 60 * 1000;
// "Du bist eingeplant" reminders for auto-accepted events go out two days ahead (so a decline
// arrives before the late-decline window) and no longer once the start is two hours away.
export const plannedReminderLeadMs = 48 * 60 * 60 * 1000;
export const plannedReminderMinLeadMs = 2 * 60 * 60 * 1000;
// An optional reason when an event is called off (`event.cancel`); shown in the app and in the push.
export const cancelReasonMaxLength = 300;
// Additive API features this server supports; clients only offer what is listed here.
export const apiFeatures = Object.freeze(['addressedToMe', 'absenceOutcome', 'eventDetailsV2', 'pollPush', 'pollRemind', 'pollDelete', 'pollMultiSelect', 'nudges', 'errorCodes', 'slotNotices', 'lateDeclines', 'seriesEdit', 'feedback', 'feedbackTickets', 'productionScopeEvents', 'stageRunner', 'ensembleProfiles', 'pushSettings', 'accountRole', 'calendarFeed', 'autoAccept', 'accountPermissions', 'rolePermissions', 'storyShares', 'sceneShares', 'seriesManage', 'runnerUnlocks', 'perfTelemetry', 'runnerDupes', 'runnerEnsemble', 'runnerDailyBonus', 'runnerMissions', 'runnerEventCrates', 'runnerRoleFigures', 'runnerUniqueFigures', 'runnerCratePoints', 'runnerCrateTargets', 'runnerPackGoals', 'runnerContentReleases', 'forms', 'runnerGiftFigure', 'runnerCollection', 'runnerMonthlyLeaderboard', 'runnerAdminCatalog', 'accountPasswordResetLink', 'runnerMonthlyGala', 'runnerGageCrates', 'eventCancel', 'runnerWeekly', 'runnerWeeklyRewards', 'runnerWeeklyResults', 'runnerReleaseSchedule', 'serverNotices', 'runnerCalendar', 'scriptEditor', 'cueEditing', 'scriptDraft', 'partialPublish', 'storyAi']);
// Rights an admin can give single member accounts on top of their role; admins have all of them.
// `events` ("Termine verwalten") covers planning and running all events, series and Terminfinder,
// `cues` ("Technik") the cues of published scripts and nothing else in them, `script` ("Drehbuch
// bearbeiten") writing scripts and changing their lines and cues. `author` ("Autor") is the one admins
// do not have by themselves: it opens a story of one's own, never that of somebody else
// (story-access.mjs).
export const accountPermissions = Object.freeze(['events', 'cues', 'script', 'author']);
export const rolePermissions = Object.freeze(['admin', ...accountPermissions]);
const ofAdmins = accountPermissions.filter(p => p !== 'author');
/** The rights that come with another one. */
const includedIn = Object.freeze({ cues: ['script', 'author'], script: ['author'] });
const permissionTexts = Object.freeze({
  admin: { label: 'Admin' },
  events: { label: 'Termine verwalten', gained: ['Termine verwalten freigeschaltet', 'Du kannst jetzt Termine anlegen, ändern und Rückmeldungen einsehen.'], lost: ['Termine-Recht entzogen', 'Du kannst keine Termine mehr verwalten.'] },
  cues: { label: 'Technik', gained: ['Technik freigeschaltet', 'Du kannst jetzt Cues für Licht, Ton, Technik, Requisiten und Mikrofone ins veröffentlichte Drehbuch eintragen und dort ändern.'], lost: ['Technik-Recht entzogen', 'Du kannst keine Cues mehr eintragen oder ändern.'] },
  script: { label: 'Drehbuch bearbeiten', gained: ['Drehbuch bearbeiten freigeschaltet', 'Du kannst jetzt Drehbücher schreiben und Zeilen und Cues ändern.'], lost: ['Drehbuch-Recht entzogen', 'Du kannst keine Drehbücher mehr bearbeiten.'] },
  author: { label: 'Autor', gained: ['Du bist jetzt Autor', 'Du kannst Stücke schreiben und eigene Storys anlegen. Nur du siehst sie, bis du etwas freigibst.'], lost: ['Autor-Rolle entzogen', 'Du kommst nicht mehr an deine Storys. Sie bleiben gespeichert und für andere verschlossen.'] },
});
const permissionLabels = permissions => new Intl.ListFormat('de').format(permissions.map(p => `„${permissionTexts[p]?.label ?? p}“`));
/** Non-redundant account permissions in display order for demotion notices. */
const minimalDisplayPermissions = permissions => {
  const present = list(permissions);
  return accountPermissions.filter(p => present.includes(p) && !(includedIn[p] ?? []).some(parent => present.includes(parent)));
};
/** The push after a change of rights (over minimal effective privileges): the text of the single right, or one list for several. */
const permissionNotice = (beforeAccount, afterAccount) => {
  const before = minimalDisplayPermissions(beforeAccount?.permissions);
  const after = minimalDisplayPermissions(afterAccount?.permissions);
  const gained = after.filter(p => !can(beforeAccount, p) && permissionTexts[p]?.gained);
  const lost = before.filter(p => !can(afterAccount, p) && permissionTexts[p]?.lost);
  if (gained.length + lost.length === 0) return null;
  const [title, body] = gained.length + lost.length === 1
    ? gained.length ? permissionTexts[gained[0]].gained : permissionTexts[lost[0]].lost
    : ['Deine Rechte wurden geändert', [gained.length ? `Neu: ${permissionLabels(gained)}.` : '', lost.length ? `Entzogen: ${permissionLabels(lost)}.` : ''].filter(Boolean).join(' ')];
  return { title, body };
};
export const can = (a, permission) => (a?.role === 'admin' && permission !== 'author') || [permission, ...includedIn[permission] ?? []].some(p => list(a?.permissions).includes(p));
const rightsOf = a => accountPermissions.filter(p => can(a, p));
/** Whether somebody is an author, once `sent` is saved: an app that does not know of it decides nothing. */
const staysAuthor = (before, sent, known) => (Array.isArray(known) && known.includes('author') ? sent : list(before)).includes('author');
const permissionSet = value => {
  if (!Array.isArray(value)) fail(400, 'Unbekanntes Recht.');
  const p = [...new Set(value.map(String))];
  if (p.some(x => !accountPermissions.includes(x))) fail(400, 'Unbekanntes Recht.');
  return p.sort();
};
// A short self-written "Über mich" text on the ensemble profile.
export const aboutMaxLength = 600;
// Feedback from members to the admins as support tickets (see feedback-tickets.mjs).
export { feedbackMaxLength, feedbackPerHour } from './feedback-tickets.mjs';
// "Bühnenlauf", an endless runner: one best score per person, shared with all members.
// The run gets faster until failing is unavoidable. Points are metres plus pickups; the client
// places at most `pickupPointsPerMeter` per metre. A score needs a run the server started and may
// not exceed what the measured run time allows (see `runnerMaxScore`) nor what its metres can hold
// (`maxRunPoints`). Points count towards costume crates (`runnerUnlocks`, see runner-wardrobe.mjs),
// metres towards the statistics and the Ensemble-Strecke.
export const stageRunner = Object.freeze({ startSpeed: 0.55, acceleration: 0.01, maxSpeed: 2.4, metersPerUnit: 10, pickupPointsPerMeter: 6, tolerance: 1.15, slackSeconds: 5, slackPoints: 60, roundTtlMs: 30 * 60000, leaderboardSize: 10,
  // No cooldown, no daily cap, no diminishing returns: grinding is fine. Only a spam guard no person
  // reaches: the quickest crash comes after 2.6 s (the first obstacle stands 1.5 stage widths
  // ahead), then the curtain takes 1 s and "Nochmal" a tap, so a player starts at most 3 runs in
  // 10 s. The start history keeps just this window.
  startBurst: 20, startWindowMs: 10000 });
// Who has run more than `runnerEntryRounds` times (any run, the Wochenprobe's too) finds the game in
// the navigation (`runnerEntry` in the profile); everybody else only through the hidden taps.
export const runnerEntryRounds = 10;
/** Metres a run can cover in `seconds`: the speed (stage heights per second) grows linearly up to its maximum. */
export const runnerMaxMeters = seconds => {
  const { startSpeed: v0, acceleration: a, maxSpeed: v1, metersPerUnit } = stageRunner, t = Math.max(0, seconds), tc = (v1 - v0) / a;
  const units = t <= tc ? v0 * t + a * t * t / 2 : v0 * tc + a * tc * tc / 2 + v1 * (t - tc);
  return units * metersPerUnit;
};
/** Highest plausible score for a run the server measured as `ms` long. */
export const runnerMaxScore = ms => Math.ceil(runnerMaxMeters(ms / 1000 + stageRunner.slackSeconds) * (1 + stageRunner.pickupPointsPerMeter) * stageRunner.tolerance + stageRunner.slackPoints);
const seriesFields = ['title', 'description', 'place', 'type', 'locked', 'autoAccept', 'roleIds', 'personIds', 'productionIds', 'productionId'];
// Legacy records may lack fields; compare them as event.save would store them.
const sameValue = (field, x, y) => {
  const norm = v => field.endsWith('Ids') ? list(v) : field === 'locked' || field === 'autoAccept' ? v === true : field === 'type' ? v ?? 'rehearsal' : field === 'productionId' ? v || null : v ?? '';
  return JSON.stringify(norm(x)) === JSON.stringify(norm(y));
};
// Only a new date, time or place is worth a notification; typo fixes, locking and the like stay quiet.
const moved = (x, y) => ['startsAt', 'endsAt', 'place'].some(f => !sameValue(f, x[f], y[f]));
const switchedOn = (before, after) => before.autoAccept !== true && after.autoAccept === true;
// Target audiences are person roles; an empty list addresses everyone.
export const inRoles = (member, roleIds) => !list(roleIds).length || list(member?.roleIds).some(x => list(roleIds).includes(x));
// A production's ensemble: its cast, its directors and people added by hand (crew).
// Free-text team functions (e.g. "Licht") only for people on the production's team.
const teamFunctions = (functions, memberIds) => Object.fromEntries(Object.entries(functions ?? {}).filter(([personId, label]) => memberIds.includes(Number(personId)) && typeof label === 'string' && label));
export const productionEnsemble = production => [...new Set([
  ...Object.values(production?.casting ?? {}).filter(x => x != null).map(Number),
  ...list(production?.directorMemberIds).map(Number),
  ...list(production?.memberIds).map(Number),
])];
// Historical assignments stay in the database and in the casting editor. The
// member-facing production has no profile links or credits for inactive people.
function ensembleProduction(p, inactive, admin) {
  const ensemble = productionEnsemble(p);
  if (admin || !ensemble.some(id => inactive.has(id))) return { ...p, ensemble };
  const visible = id => !inactive.has(Number(id));
  const casting = Object.fromEntries(Object.entries(p.casting ?? {}).filter(([, id]) => visible(id)));
  return {
    ...p, casting, ensemble: ensemble.filter(visible),
    roles: list(p.roles).map(role => visible(p.casting?.[role.id]) ? role : { ...role, actor: '', personId: null }),
    directorMemberIds: list(p.directorMemberIds).filter(visible),
    memberIds: list(p.memberIds).filter(visible),
    ...(p.memberFunctions ? { memberFunctions: Object.fromEntries(Object.entries(p.memberFunctions).filter(([id]) => visible(id))) } : {}),
  };
}
// A member is addressed by a role, a production ensemble or by name; nothing chosen = everyone.
// Ensembles are resolved through the store, so later casting changes apply.
export const inAudience = (member, item, store) => {
  const roleIds = list(item?.roleIds), personIds = list(item?.personIds), productionIds = list(item?.productionIds);
  if (!roleIds.length && !personIds.length && !productionIds.length) return true;
  return (roleIds.length > 0 && inRoles(member, roleIds)) || personIds.includes(member?.id)
    || (member?.id != null && productionIds.some(id => productionEnsemble(store?.get('productions', id)).includes(member.id)));
};
/**
 * Auto-accept ("Alle gelten als zugesagt"): invited active people without an own yes, late or no
 * attend implicitly, unless an absence covers the event day. A withdrawn answer (`open`) counts
 * as none. A cancelled event (`cancelledAt`) has no implicit attendees. `status` is the person's stored response status (null without one); `absences` may be
 * preloaded (all of them or the person's own). Mirrored by the app's `implicitYes` (sync.dart).
 */
export const implicitYes = (store, event, member, status, absences = null) => {
  if (event?.autoAccept !== true || event.slotPoolId || event.cancelledAt || member == null || member.active === false || ['yes', 'late', 'no'].includes(status) || !inAudience(member, event, store)) return false;
  const d = day(event.startsAt);
  return !(absences ?? store.all('absences')).some(x => x.personId === member.id && x.from <= d && x.to >= d);
};
export const eventTypes = ['rehearsal', 'readthrough', 'technical', 'costume', 'dress', 'performance', 'meeting', 'workshop', 'setup', 'teardown', 'social', 'other'];
const initialRoles = ['Schauspiel', 'Regie', 'Technik', 'Kostüm', 'Maske', 'Bühnenbau', 'Organisation'];
// Free-text groups predate person roles; these names carry no role of their own.
const groupRoleAliases = { ensemble: 'Schauspiel', kostümteam: 'Kostüm' };
const groupsWithoutRole = ['', 'admin', 'alle', 'theaterleitung'];
// One-off move from the old free-text groups to person roles.
export const migrateGroupsToRoles = store => {
  const roles = store.all('personRoles');
  for (const m of store.all('members')) {
    if (!Object.hasOwn(m, 'group')) continue;
    const { group, ...rest } = m;
    const key = text(group).toLowerCase();
    let roleIds = list(m.roleIds);
    if (!groupsWithoutRole.includes(key)) {
      const name = groupRoleAliases[key] ?? text(group);
      let role = roles.find(r => r.name.toLowerCase() === name.toLowerCase());
      if (!role) {
        role = { id: id(), name, version: 1 };
        store.put('personRoles', role.id, role); roles.push(role);
      }
      if (!roleIds.includes(role.id)) roleIds = [...roleIds, role.id];
    }
    store.put('members', m.id, { ...rest, roleIds, version: (m.version ?? 0) + 1 });
  }
  for (const e of store.all('events')) {
    if (!Object.hasOwn(e, 'group')) continue;
    const { group, ...rest } = e;
    store.put('events', e.id, { ...rest, version: (e.version ?? 0) + 1 });
  }
  store.put('settings', 'groupsMigrated', { at: now() });
};
// Where the script of a production comes from; those of the old service carry no mark of their own.
// As long as the first edition of a script is missing, only those who may write in it know that there
// is one, and whether it is a secret even among those who edit scripts (`scriptSecret`). Published,
// these hear whether the working copy is private (`scriptPrivate`) or closed to them (`scriptClosed`),
// and admins whether its author is gone (`scriptLeft`, see `reopenScript`).
const productionView = (store, a, p) => {
  if (!p.scriptSource) return p.revision ? { ...p, scriptSource: 'legacy' } : p;
  if (seesScript(store, a, p)) return isPrivate(store, p) ? { ...p, [p.scriptEdition ? 'scriptPrivate' : 'scriptSecret']: true } : p;
  if (p.scriptEdition) return can(a, 'script') ? { ...p, scriptClosed: true, ...(a.role === 'admin' && isLeft(store, p) ? { scriptLeft: true } : {}) } : p;
  const { scriptSource, ...rest } = p;
  return rest;
};
/** Who may delete a script nobody has published: admins, and who created it; a private one only whose it is. */
export const mayDeleteScript = (store, a, productionId) => isPrivate(store, store.get('productions', productionId)) ? ownsStory(store, a, productionId) : a.role === 'admin' || store.db.prepare('SELECT created_by FROM script_sources WHERE production_id=?').get(productionId)?.created_by === a.personId;
/**
 * Whether the script is somebody's own: their story, or what they began, also if the cards in it are an
 * author's. One taken over from the table nobody began.
 */
export const ownsScript = (store, a, productionId) => ownsStory(store, a, productionId)
  || store.db.prepare("SELECT 1 FROM script_sources WHERE production_id=? AND created_by=? AND NOT EXISTS (SELECT 1 FROM script_backups WHERE script_backups.production_id=script_sources.production_id AND kind='takeover')").get(productionId, a.personId) !== undefined;
/**
 * When `a` last wrote in the script. What others change in it, like the crew its cues, does not lead
 * them there; the first changes are deleted some day (retention.mjs), then its last one has to do.
 */
const wroteAt = (store, a, productionId) => store.db.prepare(`SELECT coalesce(
    (SELECT at FROM script_batches x WHERE x.production_id=s.production_id AND x.person_id=? ORDER BY seq DESC LIMIT 1),
    CASE WHEN EXISTS (SELECT 1 FROM script_batches x WHERE x.production_id=s.production_id AND x.person_id IS NOT ?) THEN s.created_at ELSE s.updated_at END) AS at
  FROM script_sources s WHERE production_id=?`).get(a.personId, a.personId, productionId)?.at;
/**
 * What the list of plays has to know of the scripts `a` may write, by production: `scriptMine`, and of
 * those they work on `scriptEditedAt`. The latest of these is the one being written, and an exact time
 * would make every snapshot a new one meanwhile: it only gets its hour, but stays the latest.
 */
function writersView(store, a, productions) {
  const plays = productions.filter(p => p.scriptSource === 'app' && seesScript(store, a, p)).map(p => ({ id: p.id, mine: ownsScript(store, a, p.id) }));
  const worked = plays.filter(p => p.mine);
  for (const p of worked) p.at = wroteAt(store, a, p.id);
  const [latest, next] = worked.filter(p => p.at).sort((x, y) => y.at.localeCompare(x.at));
  if (latest) { const hour = `${latest.at.slice(0, 13)}:00:00.000Z`; latest.at = next && next.at >= hour ? new Date(Date.parse(next.at) + 1).toISOString() : hour; }
  return new Map(plays.map(p => [p.id, { scriptMine: p.mine, ...(p.at ? { scriptEditedAt: p.at } : {}) }]));
}
const cancelledEvent = e => ({ id: e.id, title: e.title, startsAt: e.startsAt, endsAt: e.endsAt, place: e.place, roleIds: e.roleIds, personIds: e.personIds, productionIds: e.productionIds });
const initials = name => name.split(/\s+/).filter(Boolean).slice(0, 2).map(n => n[0]).join('').toUpperCase();
// Keep stored finished-round results compact: strip `stageCalendar` before saving and re-attach live on replay.
const stripProgressCalendar = progress => {
  if (!progress?.missions || !Object.hasOwn(progress.missions, 'stageCalendar')) return progress;
  const { stageCalendar: _cal, ...missions } = progress.missions;
  return { ...progress, missions };
};
const attachProgressCalendar = (t, personId, progress) => {
  if (!progress?.missions || Object.hasOwn(progress.missions, 'stageCalendar')) return progress;
  const extra = stageCalendarFields(t, personId, { owned: ownedIdsReadOnly(t, personId) });
  return extra.stageCalendar ? { ...progress, missions: { ...progress.missions, ...extra } } : progress;
};

export class Theater {
  // The next request after a launch instant sees the new catalog, without restarting the server.
  get runnerCatalog() {
    const at = this.clock();
    const phase = `${this.runnerReleases.map(r => releaseIsActive(r, at) ? '1' : '0').join('')}|${adventPhase(this._runnerCatalog?.adventCalendar, at)}`;
    if (!this._releasedRunnerCatalog || this._runnerReleasePhase !== phase) {
      this._releasedRunnerCatalog = releasedCatalog(this._runnerCatalog, this.runnerReleases, at);
      this._runnerReleasePhase = phase;
    }
    return this._releasedRunnerCatalog;
  }
  set runnerCatalog(value) { this._runnerCatalog = value; this._releasedRunnerCatalog = null; }
  // The release plan: releases.json (or the plan of a test) with the admins' dates of the
  // Release-Zeitplan on top (runner-release-schedule.mjs), kept until the next change there.
  get runnerReleases() { return this._runnerReleases ??= withReleaseOverrides(this._plannedRunnerReleases, this.store); }
  set runnerReleases(value) { this._plannedRunnerReleases = value; this.reloadRunnerReleases(); }
  get plannedRunnerReleases() { return this._plannedRunnerReleases; }
  reloadRunnerReleases() { this._runnerReleases = null; this._releasedRunnerCatalog = null; }
  // `runnerCatalog` (see runner-wardrobe.mjs `loadCatalog`) and `random` replace the bundled
  // wardrobe and the secure random numbers of crate openings in tests.
  constructor(store, { bootstrapEmail = '', pushEnabled = false, emailEnabled = false, clock = () => new Date(), runnerCatalog = null, runnerReleases = null, random = secureRandom, missionRules, attendanceRules } = {}) {
    this.store = store; this.bootstrapEmail = bootstrapEmail.trim().toLowerCase(); this.pushEnabled = pushEnabled; this.emailEnabled = emailEnabled; this.clock = clock;
    this.runnerReleases = runnerReleases === null ? (runnerCatalog ? [] : bundledContentReleases()) : parseContentReleases(runnerReleases);
    this.runnerCatalog = runnerCatalog ?? bundledCatalog(); this.random = random;
    // Tagesmissionen (runner-missions.mjs); tests of other parts may switch them off with null.
    this.missionRules = missionRules;
    // Termin-Kisten: when attendance is adopted and the recorders reminded (runner-event-crates.mjs).
    this.attendanceRules = attendanceRules;
    if (!store.get('settings', 'personRolesInitialized')) store.transaction(() => {
      for (const [i, name] of initialRoles.entries()) store.put('personRoles', `role-${i + 1}`, { id: `role-${i + 1}`, name, version: 1 });
      store.put('settings', 'personRolesInitialized', { at: now() });
    });
    if (!store.get('settings', 'groupsMigrated')) store.transaction(() => migrateGroupsToRoles(store));
    // Unified role-based permissions: runs after `migrateGroupsToRoles` on both fresh and upgraded DBs;
    // on subsequent starts reconciles any drift from a <= 0.26 rollback where accounts were edited directly.
    if (!store.get('migrations', rolePermissionsMigrationId)) store.transaction(() => migrateRolePermissions(store));
    else store.transaction(() => reconcileRolePermissions(store));
    // Combined roles like "ROMEO UND JULIA" become cues with several speakers.
    if (!store.get('migrations', sharedSpeakersMigrationId)) store.transaction(() => migrateSharedSpeakers(store));
    // Existing feedback becomes tickets with its text as the first message; `done` ones are closed.
    if (!store.get('migrations', feedbackTicketsMigrationId)) store.transaction(() => migrateFeedbackTickets(store));
  }
  /**
   * Creates or refreshes the caller's account. `botCheck` is the evaluated proof of the
   * knowledge question (see bot-check.mjs): `{ status: 'passed', id }`, `missing`,
   * `invalid` or `{ status: 'trap', reason }` for a caught bot trap; undefined for trusted
   * internal callers. New accounts without a valid proof (e.g. older apps) or caught by the
   * trap still register but are marked and not announced to admins by push.
   */
  session(identity, registrationName, botCheck) {
    return this.store.transaction(() => {
      let a = this.store.account(identity.uid);
      // A proof counts once: for the account it was first presented with.
      if (botCheck?.status === 'passed' && this.store.accounts().some(x => x.botCheckId === botCheck.id && x.uid !== identity.uid)) botCheck = { status: 'invalid' };
      const provider = identity.firebase?.sign_in_provider ?? 'password';
      // A custom-token passkey login proves possession, not ownership of an
      // unverified email address. The HTTP boundary also checks its live key.
      const identityReady = provider === 'custom'
        ? identity.email_verified === true && typeof identity.theater_passkey === 'string'
        : provider !== 'password' || identity.email_verified === true;
      const identityName = text(identity.name, 120);
      let suppliedName;
      if (registrationName !== undefined) {
        if (a && a.status !== 'pending') fail(403, 'Der Name zur Zuordnung kann nur vor der Freigabe geändert werden.');
        if (typeof registrationName !== 'string' || !registrationName.trim() || registrationName.trim().length > 120 || /[\u0000-\u001f\u007f]/.test(registrationName)) fail(400, 'Bitte deinen Namen mit höchstens 120 Zeichen eingeben.');
        suppliedName = registrationName.trim();
      }
      // Keep the association name independent of later provider profile changes.
      const nameProvided = suppliedName !== undefined || a?.nameProvided === true || (a?.nameProvided === undefined && provider === 'password' && !!identityName);
      const name = suppliedName ?? (a?.nameProvided ? a.name : identityName || a?.name || text(identity.email).split('@')[0] || 'Neues Konto');
      const version = a ? a.version + (suppliedName !== undefined && (a.name !== name || !a.nameProvided) ? 1 : 0) : 1;
      const fields = { name, nameProvided, version, email: text(identity.email), emailVerified: identity.email_verified === true, identityReady, provider, lastSeenAt: now() };
      const checked = botCheck ? { botCheck: botCheck.status, botCheckAt: now(), ...(botCheck.id ? { botCheckId: botCheck.id } : {}), ...(botCheck.reason ? { botTrap: botCheck.reason } : {}) } : {};
      // A waiting account without proof can still catch up, e.g. after an app update; a
      // caught bot trap is recorded too. Neither undoes a caught trap.
      const catchUp = a?.status === 'pending' && ['missing', 'invalid'].includes(a.botCheck) && ['passed', 'trap'].includes(botCheck?.status);
      a = a ? { ...a, ...fields, ...(catchUp ? checked : {}) } : { uid: identity.uid, personId: null, status: 'pending', role: 'member', createdAt: now(), version: 1, ...fields, ...checked };
      if (!this.store.get('settings', 'bootstrap') && this.bootstrapEmail && a.email.toLowerCase() === this.bootstrapEmail && a.emailVerified && this.store.accounts().every(x => x.role !== 'admin')) {
        const personId = this.nextPersonId();
        const adminRoleId = ensureAdminRole(this.store);
        this.store.put('members', personId, { id: personId, name: a.name, initials: initials(a.name), roleIds: [adminRoleId], active: true, version: 1 });
        a = { ...a, personId, status: 'approved', role: 'admin', permissions: [], approvedAt: now(), approvedBy: 'bootstrap' };
        this.store.put('settings', 'bootstrap', { uid: a.uid, at: now() });
        this.store.audit('bootstrap', 'account.approve', a.uid);
      }
      // Tell admins once per account, as soon as the registration can actually be linked.
      // Provider accounts (e.g. Google) are linkable without a self-supplied name; a later
      // supplied name does not announce the account again.
      // Accounts from before the bot check have no `botCheck` and are announced as before.
      if (a.status === 'pending' && a.identityReady && !a.adminNotifiedAt && !['missing', 'invalid', 'trap'].includes(a.botCheck)) {
        a = { ...a, adminNotifiedAt: now() };
        this.enqueuePush({ title: 'Neue Registrierung', body: `${a.name} wartet auf Zuordnung.`, data: { accountUid: a.uid }, adminsOnly: true });
      }
      this.store.saveAccount(a);
      return this.profile(a);
    });
  }
  profile(a) {
    const m = a.personId == null ? null : this.store.get('members', a.personId);
    return { userId: a.uid, displayName: m?.name ?? a.name, email: a.email, needsRegistrationName: a.status === 'pending' && a.nameProvided === false, avatarId: m?.avatarId ?? null, roleIds: list(m?.roleIds), profileVersion: m?.profileVersion ?? 0, role: a.role, permissions: rightsOf(a), personId: a.personId, status: a.status, emailVerified: a.emailVerified, identityReady: a.identityReady, provider: a.provider, mustChangePassword: false, directorProductionIds: this.store.all('productions').filter(p => list(p.directorMemberIds).includes(a.personId) && this.seesProduction(a, p)).map(p => p.id), runnerEntry: a.personId != null && (this.store.get('runnerScores', a.personId)?.rounds ?? 0) > runnerEntryRounds };
  }
  account(uid, admin = false) {
    const a = this.store.account(uid);
    if (!a || a.status !== 'approved' || !a.personId || !a.identityReady || this.store.get('members', a.personId)?.active !== true) fail(403, 'Dein Theaterzugang ist noch nicht freigegeben oder wurde gesperrt.', 'access');
    if (admin && a.role !== 'admin') fail(403, 'Hierfür ist ein Admin-Zugang erforderlich.');
    return a;
  }
  /** The caller's account if it holds `permission` (admins hold all). */
  permitted(uid, permission) {
    const a = this.account(uid);
    if (!can(a, permission)) fail(403, `Hierfür fehlt das Recht „${permissionTexts[permission].label}“.`);
    return a;
  }
  // Ids of deleted people are never handed out again (see forgetMember).
  nextPersonId() { return Math.max(0, this.store.get('settings', 'lastPersonId')?.id ?? 0, ...this.store.all('members').map(m => m.id)) + 1; }
  snapshot(uid) {
    const a = this.account(uid); const admin = a.role === 'admin', events = can(a, 'events'), member = this.store.get('members', a.personId), nudges = events ? this.nudges() : null;
    const responses = this.store.all('responses');
    const statusOf = new Map(responses.map(r => [`${r.eventId}:${r.personId}`, r.status])), absences = this.store.all('absences'), members = this.store.all('members');
    // Implicit attendance of auto-accepted events stays out of memberAttendanceByEvent: older apps only know real answers there.
    const implicitAttendanceByEvent = {};
    // Those managing events see each series' rhythm (`seriesRepeat.every`), also inferred for older series.
    const rhythms = new Map();
    if (events) for (const e of this.store.all('events')) if (e.seriesId) rhythms.set(e.seriesId, [...rhythms.get(e.seriesId) ?? [], e]);
    for (const [seriesId, occurrences] of rhythms) rhythms.set(seriesId, seriesRhythm(occurrences));
    const withRhythm = e => {
      if (!rhythms.has(e.seriesId)) return e;
      const { seriesRepeat, ...rest } = e, every = rhythms.get(e.seriesId);
      return every ? { ...rest, seriesRepeat: { ...seriesRepeat, every } } : rest;
    };
    const visibleEvents = this.store.all('events').filter(e => this.canSee(a, e, 'events')).map(e => {
      const implicit = this.implicitIds(e, statusOf, absences, members);
      if (events && implicit.length) implicitAttendanceByEvent[e.id] = implicit;
      return { ...this.editors(withRhythm(e), events), eventDate: day(e.startsAt), people: responses.filter(r => r.eventId === e.id && ['yes', 'late'].includes(r.status)).length + implicit.length, ...(e.autoAccept === true ? { implicitPeople: implicit.length, implicitYes: implicit.includes(a.personId) } : {}), addressedToMe: inAudience(member, e, this.store), ...(events ? this.reminded(nudges, 'event', e.id) : {}) };
    });
    const own = responses.filter(r => r.personId === a.personId);
    const checkinsByEvent = {}, memberAttendanceByEvent = {}, arrivalsByEvent = {};
    // Attendance adopted from the own commitments (Termin-Kisten), for the check-in view.
    const autoCheckinsByEvent = events ? autoCheckins(this.store) : {};
    if (events) {
      for (const c of this.store.all('checkins')) (checkinsByEvent[c.eventId] ??= {})[c.personId] = c.present;
      for (const r of responses) {
        (memberAttendanceByEvent[r.eventId] ??= {})[r.personId] = r.status;
        (arrivalsByEvent[r.eventId] ??= {})[r.personId] = r.expectedArrivalAt;
      }
    }
    const inactive = new Set(members.filter(m => m.active === false).map(m => m.id));
    const writes = can(a, 'script'), deletable = p => writes && p.scriptSource === 'app' && !p.scriptEdition && mayDeleteScript(this.store, a, p.id);
    const productions = this.store.all('productions'), written = writersView(this.store, a, productions);
    const receipts = this.store.all('receipts').filter(r => r.personId === a.personId), formSubmissions = this.store.all('formSubmissions');
    return { apiVersion: 1, user: this.profile(a), events: visibleEvents, attendanceByEvent: Object.fromEntries(own.map(r => [r.eventId, r.status])), declineReasons: Object.fromEntries(own.map(r => [r.eventId, r.reason])), expectedArrivals: Object.fromEntries(own.map(r => [r.eventId, r.expectedArrivalAt])), absences: this.store.all('absences').filter(x => x.personId === a.personId), polls: this.polls(a, admin ? nudges : null), slotPools: this.slotPools(a, nudges), personRoles: admin ? personRolesWithPermissions(this.store) : personRolesPublic(this.store), members: members.filter(m => !inactive.has(m.id)), productions: productions.filter(p => this.seesProduction(a, p)).sort(compareProductionsNewestFirst).map(p => ({ ...ensembleProduction(productionView(this.store, a, p), inactive, admin), ...written.get(p.id), ...(deletable(p) ? { canDelete: true } : {}) })), checkinsByEvent, autoCheckinsByEvent, memberAttendanceByEvent, implicitAttendanceByEvent, arrivalsByEvent, checkinVersions: events ? Object.fromEntries(this.store.all('checkins').map(c => [`${c.eventId}:${c.personId}`, c.version])) : {}, reminders: { ...defaultReminders, ...this.store.get('reminders', a.personId) }, messages: this.store.all('messages').filter(m => this.canReadMessage(a, m)).map(m => ({ ...m, ...(inactive.has(m.authorId) ? { authorName: 'Ehemaliges Mitglied', authorId: null } : {}), read: receipts.some(r => r.messageId === m.id) || m.authorId === a.personId, addressedToMe: this.messageAddresses(member, m), ...formStatus(a, m, formSubmissions, this.clock()), ...(admin ? { ...this.messageReach(m), ...this.reminded(nudges, 'message', m.id) } : {}) })).sort((x, y) => y.createdAt.localeCompare(x.createdAt)), pendingAccounts: admin ? this.store.accounts().filter(x => x.status === 'pending') : [], capabilities: { pushConfigured: this.pushEnabled, emailConfigured: this.emailEnabled, firebaseAuth: true, checkins: true, admin: true, sampleData: this.store.get('settings', 'sampleData')?.enabled === true, features: [...apiFeatures] }, serverTime: now() };
  }
  /** A play nobody published yet is a draft of those who write it. */
  seesProduction(a, p) { return p.scriptDraft !== true || seesScript(this.store, a, p); }
  /** The production as an admin may handle it, or null: the draft of an author is not theirs to see. */
  adminProduction(a, productionId) { const p = this.store.get('productions', productionId); return p && this.seesProduction(a, p) ? p : null; }
  /** A production others can be pointed to: by an event, a gallery or an audience. Drafts are not, and nobody learns here of a private one. */
  shownProduction(productionId, message = 'Produktion nicht gefunden.') {
    const p = this.store.get('productions', productionId);
    if (!p || (p.scriptDraft === true && isPrivate(this.store, p))) fail(400, message);
    if (p.scriptDraft === true) fail(400, `„${p.title}“ ist noch ein Entwurf. Erst nach dem Veröffentlichen lässt sich das Stück auswählen.`, 'script_draft');
    return p;
  }
  /** Slot pools ("Terminfinder"): invited people book one time slot each. */
  slotPools(a, nudges = can(a, 'events') ? this.nudges() : null) {
    const bookings = this.store.all('slotBookings'), member = this.store.get('members', a.personId), manager = can(a, 'events');
    return this.store.all('slotPools').filter(p => this.canSee(a, p, 'events')).map(p => {
      const own = bookings.find(b => b.poolId === p.id && b.personId === a.personId);
      return { ...this.editors(p, manager), addressedToMe: inAudience(member, p, this.store), ...(nudges ? this.reminded(nudges, 'slotPool', p.id) : {}), myBooking: own?.slotId ?? null, slots: p.slots.map(slot => {
        const reserved = bookings.filter(b => b.poolId === p.id && b.slotId === slot.id);
        const people = reserved.filter(b => this.store.get('members', b.personId)?.active !== false).map(b => ({ personId: b.personId, name: this.store.get('members', b.personId)?.name ?? 'Ehemaliges Mitglied' })).sort((x, y) => x.name.localeCompare(y.name, 'de'));
        return { ...slot, booked: reserved.length, people };
      }) };
    }).sort((x, y) => y.createdAt.localeCompare(x.createdAt));
  }
  /** Keeps the calendar event of a slot in line with its bookings; booked people respond yes. */
  syncSlotEvent(pool, slot) {
    const s = this.store, eventId = `slot-${pool.id}-${slot.id}`, old = s.get('events', eventId);
    const personIds = s.all('slotBookings').filter(b => b.poolId === pool.id && b.slotId === slot.id).map(b => b.personId).sort((x, y) => x - y);
    for (const kind of ['responses', 'checkins']) for (const x of s.all(kind).filter(x => x.eventId === eventId && !personIds.includes(x.personId))) s.delete(kind, `${eventId}:${x.personId}`);
    if (!personIds.length) { if (old) s.delete('events', eventId); return; }
    s.put('events', eventId, { id: eventId, title: pool.title, description: pool.description, startsAt: slot.startsAt, endsAt: slot.endsAt, place: pool.place, type: pool.type, locked: false, productionId: null, sceneIds: [], roleIds: [], personIds, slotPoolId: pool.id, version: (old?.version ?? 0) + 1, updatedAt: now() });
    for (const personId of personIds) if (s.get('responses', `${eventId}:${personId}`)?.status !== 'yes') s.put('responses', `${eventId}:${personId}`, { eventId, personId, status: 'yes', reason: '', expectedArrivalAt: null, updatedAt: now() });
  }
  bookSlot(pool, personId, slotId) {
    const s = this.store, key = `${pool.id}:${personId}`, previous = s.get('slotBookings', key);
    if (slotId === null) { if (previous) { s.delete('slotBookings', key); this.syncSlotEvent(pool, pool.slots.find(x => x.id === previous.slotId)); } return; }
    const slot = pool.slots.find(x => x.id === slotId);
    if (!slot) fail(404, 'Zeitfenster nicht gefunden.');
    if (Date.parse(slot.startsAt) <= +this.clock()) fail(409, 'Dieses Zeitfenster hat schon begonnen.', 'closed');
    if (previous?.slotId === slotId) return;
    if (s.all('slotBookings').filter(b => b.poolId === pool.id && b.slotId === slotId).length >= slot.capacity) fail(409, 'Dieses Zeitfenster ist schon voll.', 'full');
    s.put('slotBookings', key, { poolId: pool.id, slotId, personId, bookedAt: now() });
    if (previous) this.syncSlotEvent(pool, pool.slots.find(x => x.id === previous.slotId));
    this.syncSlotEvent(pool, slot);
  }
  polls(a, nudges = a.role === 'admin' ? this.nudges() : null) {
    const votes = this.store.all('pollVotes'), member = this.store.get('members', a.personId);
    return this.store.all('polls').filter(p => !p.deleted && this.canSee(a, p)).map(p => {
      const own = votes.find(v => v.pollId === p.id && v.personId === a.personId);
      const responses = votes.filter(v => v.pollId === p.id);
      const anonymous = p.anonymous !== false, eligible = nudges ? new Set(this.audienceIds(p)) : null;
      // Admins see how many can vote and how many of them did; who voted stays hidden for anonymous polls.
      const choices = ballotChoices(own);
      return { ...p, anonymous, allowMultiple: p.allowMultiple === true, closed: this.pollClosed(p), choices, choice: choices[0] ?? null, totalVotes: responses.length, addressedToMe: inAudience(member, p, this.store), ...(nudges ? { eligibleCount: eligible.size, eligibleVotes: responses.filter(v => eligible.has(v.personId)).length, ...this.reminded(nudges, 'poll', p.id) } : {}), options: p.options.map(o => {
        const selected = responses.filter(v => ballotChoices(v).includes(o.id));
        return { id: o.id, label: o.label, votes: selected.length, ...(!anonymous ? { voters: selected.filter(v => this.store.get('members', v.personId)?.active !== false).map(v => ({ personId: v.personId, name: this.store.get('members', v.personId)?.name ?? 'Ehemaliges Mitglied' })).sort((a, b) => a.name.localeCompare(b.name, 'de')) } : {}) };
      }) };
    }).sort((x, y) => y.createdAt.localeCompare(x.createdAt));
  }
  /** Admins see everything; with `permission` its holders do too (e.g. `events` for events and slot pools). */
  canSee(a, item, permission = null) { return a.role === 'admin' || (permission != null && can(a, permission)) || inAudience(this.store.get('members', a.personId), item, this.store); }
  /** Who created and last changed an event or slot pool (person ids) is only for those who manage them. */
  editors(item, manager) {
    if (manager) return item;
    const { createdBy, updatedBy, ...rest } = item;
    return rest;
  }
  // Roles are resolved when reading, so later role members see the message too.
  // A submitted form remains readable by its owner after an audience change.
  // Submission eligibility still uses messageAddresses without this exception.
  canReadMessage(a, m) { return a.role === 'admin' || this.messageAddresses(this.store.get('members', a.personId), m) || (!!m.form && !!this.store.get('formSubmissions', `${m.id}:${a.personId}`)); }
  /** Whether a message is addressed to the member, without the admin bypass. */
  messageAddresses(member, m) {
    if (m.audience === 'all' || (member?.id != null && list(m.recipientPersonIds).includes(member.id))) return true;
    return (list(m.roleIds).length > 0 && inRoles(member, m.roleIds)) || (list(m.productionIds).length > 0 && inAudience(member, { productionIds: m.productionIds }, this.store));
  }
  /** Active members an event, poll or slot pool is addressed to. */
  audienceIds(item) { return this.store.all('members').filter(m => m.active !== false && inAudience(m, item, this.store)).map(m => m.id); }
  /** Invitees who plan to attend event `e`: an own yes or late, or the implicit yes of an auto-accepted event. */
  committedIds(e) {
    const s = this.store;
    const own = this.audienceIds(e).filter(p => ['yes', 'late'].includes(s.get('responses', `${e.id}:${p}`)?.status));
    return [...new Set([...own, ...this.implicitIds(e)])];
  }
  /**
   * People who attend an auto-accepted event implicitly (see `implicitYes`); empty for other events.
   * `statusOf` maps `eventId:personId` to the response status; both arguments may be preloaded.
   */
  implicitIds(e, statusOf = null, absences = null, members = null) {
    if (e?.autoAccept !== true || e.slotPoolId || e.cancelledAt) return [];
    const s = this.store, all = absences ?? s.all('absences');
    const status = personId => (statusOf ? statusOf.get(`${e.id}:${personId}`) : s.get('responses', `${e.id}:${personId}`)?.status) ?? null;
    return (members ?? s.all('members')).filter(m => implicitYes(s, e, m, status(m.id), all)).map(m => m.id);
  }
  pollClosed(p) { return p.closed || (!!p.closesAt && Date.parse(p.closesAt) <= +this.clock()); }
  /** Last admin reminders, keyed `<kind>:<targetId>` (kind: message, event, poll, slotPool). */
  nudges() { return new Map(this.store.db.prepare("SELECT id, data FROM entities WHERE kind = 'nudges'").all().map(r => [r.id, JSON.parse(r.data)])); }
  reminded(nudges, kind, targetId) { const n = nudges.get(`${kind}:${targetId}`); return { lastRemindedAt: n?.at ?? null, remindCount: n?.count ?? 0 }; }
  /** Rejects a reminder within the cooldown; nudges never bump the target's version (queued emails would go stale). */
  checkCooldown(kind, targetId) {
    const last = this.store.get('nudges', `${kind}:${targetId}`);
    if (last && +this.clock() - Date.parse(last.at) < remindCooldownMs) fail(409, 'Die letzte Erinnerung ist gerade erst rausgegangen. Bitte später erneut versuchen.', 'cooldown');
  }
  recordNudge(a, kind, targetId, recipients) {
    const key = `${kind}:${targetId}`, at = new Date(+this.clock()).toISOString();
    this.store.put('nudges', key, { at, by: a.personId, recipients, count: (this.store.get('nudges', key)?.count ?? 0) + 1 });
    return at;
  }
  /** Active members a message or push is addressed to: everyone, or roles, ensembles and named people. */
  messageRecipients(m) {
    const active = this.store.all('members').filter(x => x.active);
    if (m.audience === 'all') return active.map(x => x.id);
    const ensembles = new Set(list(m.productionIds).flatMap(x => productionEnsemble(this.store.get('productions', x))));
    const people = list(m.recipientPersonIds);
    return active.filter(x => (list(m.roleIds).length && inRoles(x, m.roleIds)) || ensembles.has(x.id) || people.includes(x.id)).map(x => x.id);
  }
  /** Who should read a message and who already did; admins only. */
  messageReach(m) {
    const recipientIds = this.messageRecipients(m);
    const read = new Set(this.store.all('receipts').filter(r => r.messageId === m.id).map(r => r.personId));
    // Authors have read their own message (computed, so older messages are covered too).
    return { recipientIds, readerIds: recipientIds.filter(x => read.has(x) || (m.authorId != null && x === m.authorId)) };
  }
  /** Validated audience of an admin message or push. */
  messageTarget(b) {
    const audience = ['selected', 'roles'].includes(b.audience) ? 'selected' : 'all';
    const people = audience === 'all' ? [] : [...new Set(list(b.recipientPersonIds).map(Number))];
    if (people.some(m => !this.store.get('members', m)?.active)) fail(400, 'Bitte gültige Empfänger auswählen.');
    const target = { audience, roleIds: audience === 'all' ? [] : this.audience(b.roleIds), productionIds: audience === 'all' ? [] : this.productionAudience(b.productionIds), recipientPersonIds: people };
    const recipients = this.messageRecipients(target);
    if (!recipients.length) fail(400, audience === 'all' ? 'Bitte gültige Empfänger auswählen.' : 'Bitte mindestens eine Rolle, ein Stück oder eine Person mit aktiven Mitgliedern auswählen.');
    return { target, recipients };
  }
  audience(value) {
    const roleIds = [...new Set(list(value).map(String))];
    if (roleIds.some(x => !this.store.get('personRoles', x))) fail(400, 'Unbekannte Rolle ausgewählt.');
    return roleIds;
  }
  productionAudience(value) {
    const ids = [...new Set(list(value).map(String))];
    if (ids.length > 20) fail(400, 'Unbekanntes Stück ausgewählt.');
    for (const x of ids) this.shownProduction(x, 'Unbekanntes Stück ausgewählt.');
    return ids;
  }
  invitedPeople(value, previous = []) {
    const personIds = [...new Set(list(value).map(Number))];
    // People invited earlier may stay invited after they became inactive.
    if (personIds.length > 200 || personIds.some(x => !(this.store.get('members', x)?.active || list(previous).includes(x)))) fail(400, 'Bitte gültige Personen auswählen.');
    return personIds;
  }
  script(uid, productionId) {
    this.account(uid);
    const p = this.store.get('productions', productionId), doc = this.store.get('scripts', productionId);
    if (!p || !doc) fail(404, 'Das Drehbuch ist nicht verfügbar.');
    const roles = doc.roles.map(r => {
      const personId = p.casting?.[r.id], member = this.store.get('members', personId);
      if (member?.active === false) return { ...r, personId: null, actor: '' };
      return { ...r, personId: personId ?? null, actor: member?.name ?? r.actor ?? '' };
    });
    return { ...doc, roles, fetchedAt: now(), stale: false };
  }
  adminData(uid) { const a = this.account(uid, true); return { accounts: this.store.accounts().map(x => { const stories = storiesOwned(this.store, x.uid); return stories ? { ...x, stories } : x; }), members: this.store.all('members'), productions: this.store.all('productions').filter(p => this.seesProduction(a, p)).sort(compareProductionsNewestFirst).map(p => productionView(this.store, a, p)) }; }
  eventDetails(uid, eventId) {
    this.permitted(uid, 'events');
    const e = this.store.get('events', eventId);
    if (!e) fail(404, 'Termin nicht gefunden.');
    const d = day(e.startsAt), responses = this.store.all('responses').filter(r => r.eventId === eventId), invitedIds = this.audienceIds(e);
    // Only absences of invited people: absence reasons of the rest of the ensemble are none of the event's business.
    const absences = this.store.all('absences').filter(x => x.from <= d && x.to >= d && invitedIds.includes(x.personId));
    const answered = new Set(responses.filter(r => ['yes', 'late', 'no'].includes(r.status)).map(r => r.personId)), absent = new Set(absences.map(x => x.personId));
    const implicitIds = this.implicitIds(e, new Map(responses.map(r => [`${r.eventId}:${r.personId}`, r.status])), absences), implicit = new Set(implicitIds);
    return { responses, checkins: this.store.all('checkins').filter(r => r.eventId === eventId), absences, invitedIds, openIds: e.cancelledAt ? [] : invitedIds.filter(x => !answered.has(x) && !implicit.has(x)), absentIds: invitedIds.filter(x => absent.has(x)), implicitIds, ...this.reminded(this.nudges(), 'event', eventId) };
  }
  // Feedback tickets live in feedback-tickets.mjs; these keep the existing entry points.
  submitFeedback(uid, b) { return submitFeedback(this, uid, b); }
  feedbackList(uid) { return feedbackList(this, uid); }
  feedbackStatus(uid, feedbackId, b) { return setFeedbackStatus(this, uid, feedbackId, b); }
  /**
   * Starts a run of the stage runner for the caller. No cooldown: only a spam guard of `startBurst`
   * starts per `startWindowMs`; the start history keeps no more than that window. Earlier runs stay
   * open (see runner-rounds.mjs), so a quick "Nochmal" does not lose the last result. `weekly`
   * (`{ week, ranked }`) starts a run of the Wochenprobe (runner-weekly.mjs); without it as before.
   */
  runnerStart(uid, b = {}) {
    return this.store.transaction(() => {
      const a = this.account(uid), at = this.clock();
      // Observe readiness before this round starts, so delayed artwork never credits an older run.
      packGoalsView(this, a.personId);
      // The order of the app's starts, for requests that overtake each other (runner-rounds.mjs).
      const order = roundOrder(b?.order);
      const start = extra => startRound(this, a.personId, at, stageRunner, { ...extra, outfit: runnerOutfit(this, a.personId) }, order);
      if (b?.weekly !== undefined && b?.weekly !== null) return startWeeklyRound(this, a.personId, b.weekly, at, start);
      const { roundId, startedAt } = start();
      return { roundId, startedAt };
    });
  }
  /**
   * Ends one of the caller's open runs with its score and keeps the person's best score. The same
   * result sent again gets the first answer and counts no second time. A run of the Wochenprobe
   * (`weekly`, from its start) counts for its week with `ghost` and for the progress; a ranked one
   * also counts for the all-time and the month's list, training does not.
   */
  runnerScore(uid, b) {
    return this.store.transaction(() => {
      const a = this.account(uid), at = +this.clock();
      if (!Number.isInteger(b.score) || b.score < 0) fail(400, 'Ungültiger Punktestand.', 'implausible');
      const { repeat, elapsed, round } = findRound(this, a.personId, b.roundId, b, at, stageRunner);
      if (repeat) return { score: b.score, improved: repeat.improved, leaderboard: this.runnerBoard(a), progress: attachProgressCalendar(this, a.personId, repeat.progress), ...(repeat.weekly ? { weekly: weeklyAnswer(this, a.personId, repeat.weekly) } : {}) };
      if (b.score > runnerMaxScore(elapsed)) fail(400, 'So viele Punkte sind in dieser Zeit nicht möglich.', 'implausible');
      const weekly = round.weekly ?? null;
      if (weekly && !Number.isInteger(b.meters)) fail(400, 'Die Meter des Laufs fehlen.', 'implausible');
      const meters = runMeters(b, elapsed, runnerMaxMeters, stageRunner), points = runPoints(b, meters);
      const ghost = weekly?.ranked ? checkGhost(b.ghost, { meters, elapsed }) : null;
      // Before the round is counted: a first progress record credits only the earlier runs.
      // Tagesmissionen: the run's statistics only count if they are plausible; the run counts anyway.
      const statsSent = b.missionStats !== undefined && b.missionStats !== null;
      // Apps whose obstacles join by metres say so (`course`); the Wochenprobe has only those.
      const stats = checkRunStats(b.missionStats, { meters, score: b.score, metersSent: Number.isInteger(b.meters), course: weekly ? runnerCourse : b.course });
      const outfit = { ...round.outfit };
      if (ghost && b.character) outfit.character = runnerFigure(this, a.personId, b.character, outfit.character);
      const progress = recordRun(this, a.personId, meters, b.hitBy, new Date(at), { score: b.score, points, stats, statsSent, weekly: !!weekly, outfit, startedAt: new Date(round.startedAt) });
      const old = this.store.get('runnerScores', a.personId), when = new Date(at).toISOString();
      // Save the same figure that received the run credit on the ghost.
      // Recorded before leaderboard ranking so a late weekly run downgraded to training stays off
      // the all-time and monthly leaderboards.
      const run = weekly ? recordWeeklyRun(this, a.personId, weekly, { score: b.score, meters, ghost, at: when, character: outfit.character }) : null;
      // Every run counts as one (`rounds`, beside the deaths of `recordRun`); normal runs and
      // ranked runs of the Wochenprobe count for the all-time and the month's list, training does
      // not.
      const ranksBoard = !weekly || run.ranked;
      const improved = ranksBoard && b.score > (old?.best ?? 0);
      // The Monatsrangliste (runner-monthly.mjs) keeps the best of the Berlin month beside it.
      if (ranksBoard) recordMonthRun(this, a.personId, b.score, when, old);
      this.store.put('runnerScores', a.personId, {
        personId: a.personId,
        best: improved ? b.score : old?.best ?? 0,
        bestAt: improved ? when : old?.bestAt ?? null,
        rounds: (old?.rounds ?? 0) + 1,
        lastPlayedAt: when,
      });
      const storedProgress = stripProgressCalendar(progress);
      if (weekly) {
        finishRound(this, a.personId, b.roundId, b, { improved, progress: storedProgress, weekly: run });
        return { score: b.score, improved, leaderboard: this.runnerBoard(a), progress, weekly: weeklyAnswer(this, a.personId, run) };
      }
      // Each run counts once; a repeat of this result gets this answer (see runner-rounds.mjs).
      finishRound(this, a.personId, b.roundId, b, { improved, progress: storedProgress });
      return { score: b.score, improved, leaderboard: this.runnerBoard(a), progress };
    });
  }
  // `period: 'month'` (`runnerMonthlyLeaderboard`) gives the Monatsrangliste (runner-monthly.mjs);
  // without a period the all-time list as before.
  runnerLeaderboard(uid, { period, month } = {}) {
    const a = this.account(uid);
    return period ? periodBoard(this, a, period, month) : this.runnerBoard(a);
  }
  // The Sammel-Rangliste (most complete collection) lives in runner-wardrobe.mjs.
  runnerCollection(uid) { return collectionBoard(this, uid); }
  // The wardrobe (costume crates) lives in runner-wardrobe.mjs.
  // `roles`: the app knows role figures (`runnerRoleFigures`); older apps get role variants.
  // `unique`: the app knows unique figures (`runnerUniqueFigures`); older apps never see them.
  runnerWardrobe(uid, options = {}) { return wardrobe(this, uid, options); }
  runnerCalendar(uid) { return runnerCalendar(this, uid); }
  runnerOpenCrate(uid, requestId, b = {}) { return openCrate(this, uid, requestId, b); }
  runnerTrade(uid, requestId, b) { return tradeGage(this, uid, requestId, b); }
  runnerBuy(uid, requestId, b) { return buyItem(this, uid, requestId, b); }
  runnerEnsembleSeen(uid, b) { return ensembleSeen(this, uid, b); }
  runnerUniqueSeen(uid, b) { return uniqueSeen(this, uid, b); }
  // The Monatsgala lives in runner-gala.mjs.
  runnerGala(uid) { return galaView(this, uid); }
  runnerGalaSeen(uid, b) { return galaSeen(this, uid, b); }
  // The Wochenprobe lives in runner-weekly.mjs.
  runnerWeeklyResults(uid) { return weeklyResults(this, uid); }
  runnerWeekly(uid) { return weeklyView(this, uid); }
  runnerWeeklySeen(uid, b) { return weeklySeen(this, uid, b); }
  // Server notices (app-wide popups whose text comes from the server) live in notices.mjs.
  notices(uid) { return notices(this, uid); }
  noticeSeen(uid, b) { return noticeSeen(this, uid, b); }
  // Tagesmissionen live in runner-missions.mjs.
  runnerMissions(uid) { return missions(this, uid); }
  runnerMissionReroll(uid, requestId, b) { return rerollMission(this, uid, requestId, b); }
  runnerOutfit(uid, b) { return selectOutfit(this, uid, b); }
  runnerSkin(uid, name) { return skinFile(this, uid, name); }
  // The admins' Skin-Viewer (runner-admin-catalog.mjs): every entry and picture, admins only. Its
  // base is the catalog with every release's items, before any is hidden.
  get runnerBaseCatalog() { return this._runnerCatalog; }
  runnerAdminCatalog(uid) { return adminRunnerCatalog(this, uid); }
  runnerAdminSkin(uid, name) { return adminRunnerSkin(this, uid, name); }
  // The admins' Release-Zeitplan (runner-release-schedule.mjs): new dates without a deploy.
  runnerReleaseSchedule(uid) { return adminReleaseSchedule(this, uid); }
  runnerReleaseReschedule(uid, id, b) { return rescheduleRelease(this, uid, id, b); }
  /** Top list of active people with a score above zero; equal scores share a rank, the earlier best comes first. */
  runnerBoard(a) {
    return rankedBoard(this, a, this.store.all('runnerScores').map(x => ({ personId: x.personId, score: x.best, at: x.bestAt })));
  }
  /** Deletes a login and its link; the person and their theater data stay. `deleteIdentity` removes the Firebase user. */
  async deleteAccount(uid, targetUid, version, deleteIdentity = null) {
    const check = () => {
      const a = this.account(uid, true), target = this.store.account(targetUid);
      if (!target || target.version !== version) fail(409, 'Das Konto hat sich geändert. Bitte neu laden.', 'version_conflict');
      if (target.uid === a.uid) fail(409, 'Das eigene Konto hier nicht löschen.');
      if (target.role === 'admin' && target.status === 'approved' && this.store.accounts().filter(x => x.status === 'approved' && x.role === 'admin' && this.store.get('members', x.personId)?.active !== false).length <= 1) fail(409, 'Der letzte Admin muss erhalten bleiben.', 'last_admin');
    };
    check();
    // Remove the login first: a failure leaves a complete, still deletable account.
    if (deleteIdentity) await deleteIdentity(targetUid);
    this.store.transaction(() => { check(); this.forgetAccount(targetUid, uid); });
    return { ok: true };
  }
  forgetAccount(targetUid, actor) {
    for (const d of this.store.all('devices').filter(d => d.uid === targetUid)) this.store.delete('devices', d.id);
    for (const f of this.store.all('calendarFeeds').filter(f => f.uid === targetUid)) this.store.delete('calendarFeeds', f.id);
    this.store.db.prepare('DELETE FROM requests WHERE uid = ?').run(targetUid);
    // Feedback stays with the person; only the deleted login is removed from it.
    forgetFeedbackAccount(this.store, targetUid);
    forgetFormSubmissions(this.store, submission => submission.accountUid === targetUid);
    forgetReviewer(this.store, targetUid);
    forgetAiRunsOf(this.store, targetUid);
    this.store.deleteAccount(targetUid);
    this.store.audit(actor, 'account.delete', targetUid);
  }
  /** Recent response and attendance counts; members see their own, admins see all active people. */
  participation(uid) {
    const a = this.account(uid), at = +this.clock(), since = at - participationWindowDays * 86400000;
    const events = this.store.all('events').filter(e => !e.cancelledAt && !voluntaryEventTypes.includes(e.type) && Date.parse(e.endsAt) < at && Date.parse(e.startsAt) >= since);
    const responses = new Map(this.store.all('responses').map(r => [`${r.eventId}:${r.personId}`, r.status]));
    // Attendance adopted from the own commitments (Termin-Kisten) is no recorded attendance here.
    const checkins = new Map(this.store.all('checkins').filter(c => c.source !== 'auto').map(c => [`${c.eventId}:${c.personId}`, c.present]));
    const linkedSince = new Map(this.store.accounts().filter(x => x.status === 'approved' && x.personId != null).map(x => [x.personId, Date.parse(x.approvedAt ?? x.createdAt)]));
    const absences = this.store.all('absences');
    const summary = member => {
      const counts = { events: 0, answerable: 0, answered: 0, recorded: 0, attended: 0, missedAfterCommitment: 0, missedUnannounced: 0 };
      const ownAbsences = absences.filter(x => x.personId === member.id);
      for (const e of events.filter(e => inAudience(member, e, this.store))) {
        const key = `${e.id}:${member.id}`, status = responses.get(key), present = checkins.get(key);
        // Only people with an app account at that time could respond in the app.
        const answerable = Date.parse(e.startsAt) > (linkedSince.get(member.id) ?? Infinity);
        // Not declining an auto-accepted event is an answer and a commitment ("Du bist eingeplant").
        const implicit = answerable && implicitYes(this.store, e, member, status ?? null, ownAbsences);
        counts.events++;
        if (answerable) { counts.answerable++; if (['yes', 'late', 'no'].includes(status) || implicit) counts.answered++; }
        if (typeof present !== 'boolean') continue;
        // A timely decline is reliable behaviour and never counts as missing.
        counts.recorded++;
        if (present) counts.attended++;
        else if (['yes', 'late'].includes(status) || implicit) counts.missedAfterCommitment++;
        else if (status !== 'no' && answerable) counts.missedUnannounced++;
      }
      return counts;
    };
    const own = summary(this.store.get('members', a.personId));
    const people = a.role === 'admin' ? this.store.all('members').filter(m => m.active).map(m => ({ personId: m.id, name: m.name, ...summary(m) })).sort((x, y) => x.name.localeCompare(y.name, 'de')) : undefined;
    return { since: new Date(since).toISOString(), own, ...(people ? { people } : {}) };
  }
  action(uid, body, requestId) {
    if (!requestId || requestId.length > 150) fail(400, 'Ein gültiger Änderungsschlüssel fehlt.');
    const hash = createHash('sha256').update(JSON.stringify(body)).digest('hex');
    return this.store.transaction(() => {
      const a = this.account(uid);
      if (body.action === 'form.submit') checkFormSubmissionOpen(this, a, body.messageId, body.submissionGeneration);
      const previous = this.store.db.prepare('SELECT hash,result FROM requests WHERE uid=? AND request_id=?').get(uid, requestId);
      if (previous) {
        if (previous.hash !== hash) fail(409, 'Dieser Änderungsschlüssel wurde bereits für andere Daten benutzt.', 'request_reused');
        const result = JSON.parse(previous.result);
        return result;
      }
      const result = { ok: true, ...this.apply(a, body) };
      this.store.db.prepare('INSERT INTO requests VALUES(?,?,?,?,?)').run(uid, requestId, hash, JSON.stringify(result), now());
      // A dry run only counts; it changes nothing worth an audit entry.
      if (result.dryRun !== true) this.store.audit(uid, text(body.action), body.eventId ?? body.messageId ?? body.uid ?? body.id ?? result.id ?? body.productionId ?? '');
      return result;
    });
  }
  apply(a, b) {
    const s = this.store, admin = () => this.account(a.uid, true), events = () => this.permitted(a.uid, 'events');
    switch (b.action) {
      case 'form.save': return saveForm(this, a, b);
      case 'form.archive': return archiveForm(this, a, b);
      case 'form.submit': return submitForm(this, a, b);
      case 'form.withdraw': return withdrawForm(this, a, b);
      case 'attendance': {
        const e = s.get('events', b.eventId);
        if (!e || !this.canSee(a, e)) fail(404, 'Termin nicht gefunden.');
        if (e.slotPoolId) fail(409, 'Diesen Termin bitte im Terminfinder umbuchen oder freigeben.', 'closed');
        if (e.cancelledAt) fail(409, 'Der Termin ist abgesagt.', 'closed');
        if (e.locked || Date.parse(e.endsAt) < +this.clock()) fail(409, 'Die Rückmeldefrist ist vorbei.', 'closed');
        if (!['yes', 'late', 'no', 'open'].includes(b.status)) fail(400, 'Ungültige Rückmeldung.');
        if (['no', 'open'].includes(b.status) && Date.parse(e.startsAt) - declineCutoffMs <= +this.clock()) fail(409, 'Ab einer Stunde vor Beginn ist keine Absage mehr möglich.', 'closed');
        const previous = s.get('responses', `${e.id}:${a.personId}`)?.status;
        // An older client's undo (possibly queued offline) must not erase a commitment.
        if (b.status === 'open' && ['yes', 'late'].includes(previous)) fail(409, 'Du hast zugesagt. Wenn du nicht kommen kannst, wähle im Termin „Kann nicht“.', 'closed');
        const expectedArrivalAt = b.status === 'late' && b.expectedArrivalAt ? date(b.expectedArrivalAt) : null;
        if (expectedArrivalAt && (expectedArrivalAt <= e.startsAt || expectedArrivalAt >= e.endsAt)) fail(400, 'Die Ankunft muss zwischen Beginn und Ende der Probe liegen.');
        const r = { eventId: e.id, personId: a.personId, status: b.status, expectedArrivalAt, reason: b.status === 'no' ? text(b.reason, 600) : '', updatedAt: now() };
        s.put('responses', `${e.id}:${a.personId}`, r);
        if (b.status === 'no' && previous !== 'no') this.notifyLateDecline(e, a.personId);
        // A commitment: a private Termin-Kiste waits once the attendance is confirmed (runner-event-crates.mjs); older apps ignore the field.
        const eventCrate = eventCrateNotice(this, a.personId, e, previous, b.status);
        return { response: r, ...(eventCrate ? { eventCrate } : {}) };
      }
      case 'absence.create': {
        if (!/^\d{4}-\d{2}-\d{2}$/.test(b.from ?? '') || !/^\d{4}-\d{2}-\d{2}$/.test(b.to ?? '') || b.from > b.to || day(`${b.from}T12:00:00Z`) !== b.from || day(`${b.to}T12:00:00Z`) !== b.to) fail(400, 'Bitte einen gültigen Zeitraum angeben.');
        const entry = { id: id(), personId: a.personId, from: b.from, to: b.to, reason: text(b.reason, 600) };
        s.put('absences', entry.id, entry);
        // Declines written here carry the absence id, so deleting the absence can reopen them.
        // A decline that already exists stays the member's own (with its own reason).
        const declinedEventIds = [];
        for (const e of s.all('events')) {
          // Cancelled events are skipped; withdrawing the cancellation declines them (see storeEvent).
          if (e.slotPoolId || e.cancelledAt || !inAudience(s.get('members', a.personId), e, s) || day(e.startsAt) < b.from || day(e.startsAt) > b.to) continue;
          const status = s.get('responses', `${e.id}:${a.personId}`)?.status;
          if (e.locked || Date.parse(e.startsAt) - declineCutoffMs <= +this.clock()) {
            // Too late to decline, but on an auto-accepted event the absence still ends the implicit yes.
            // Record that as a decline, so it outlives the absence (retention deletes absences long before
            // participation stops looking back). Own answers and the declined list stay untouched.
            if (e.autoAccept === true && !['yes', 'late', 'no'].includes(status)) s.put('responses', `${e.id}:${a.personId}`, { eventId: e.id, personId: a.personId, status: 'no', reason: entry.reason, expectedArrivalAt: null, absenceId: entry.id, updatedAt: now() });
            continue;
          }
          if (status === 'no') continue;
          s.put('responses', `${e.id}:${a.personId}`, { eventId: e.id, personId: a.personId, status: 'no', reason: entry.reason, expectedArrivalAt: null, absenceId: entry.id, updatedAt: now() });
          declinedEventIds.push(e.id);
          this.notifyLateDecline(e, a.personId);
        }
        return { id: entry.id, declinedEventIds };
      }
      case 'absence.delete': {
        // An absence that is already gone counts as deleted; `reopen` withdraws the declines it wrote.
        const x = s.get('absences', b.id);
        if (x && x.personId !== a.personId) fail(404, 'Abwesenheit nicht gefunden.');
        if (x) s.delete('absences', b.id);
        if (b.reopen !== true) return {};
        const reopenedEventIds = [];
        if (x) for (const r of s.all('responses').filter(r => r.personId === a.personId && r.absenceId === x.id && r.status === 'no')) {
          const e = s.get('events', r.eventId);
          if (!e || e.locked || e.slotPoolId || Date.parse(e.startsAt) - declineCutoffMs <= +this.clock()) continue;
          // Another absence still covering the day keeps the decline, now on its behalf.
          const other = s.all('absences').find(o => o.personId === a.personId && o.from <= day(e.startsAt) && o.to >= day(e.startsAt));
          if (other) { s.put('responses', `${r.eventId}:${a.personId}`, { ...r, reason: other.reason, absenceId: other.id }); continue; }
          s.delete('responses', `${r.eventId}:${a.personId}`); reopenedEventIds.push(r.eventId);
        }
        return { reopenedEventIds };
      }
      case 'settings.reminders': {
        const v = b.value ?? {}, customMinutes = v.customMinutes ?? null;
        if (customMinutes !== null && (!Number.isInteger(customMinutes) || customMinutes < customReminderMinutes.min || customMinutes > customReminderMinutes.max)) fail(400, 'Bitte eine Vorlaufzeit zwischen 15 Minuten und einer Woche wählen.');
        const emailEnabled = v.emailEnabled === undefined ? s.get('reminders', a.personId)?.emailEnabled === true : v.emailEnabled === true;
        if (emailEnabled && (!this.emailEnabled || !a.emailVerified)) fail(409, 'Termin-E-Mails benötigen einen eingerichteten Versand und eine bestätigte E-Mail-Adresse.');
        // Older clients send the whole record without newer keys; those keep their stored value.
        const kept = key => v[key] === undefined ? s.get('reminders', a.personId)?.[key] !== false : v[key] === true;
        const kinds = Object.fromEntries([...memberPushKinds, ...leadPushKinds].map(key => [key, kept(key)]));
        s.put('reminders', a.personId, { dayBefore: v.dayBefore === true, twoHours: v.twoHours === true, changes: v.changes === true, emailEnabled, customMinutes, ...kinds }); return {};
      }
      case 'account.approve': {
        admin(); const target = s.account(required(b.uid, 'Konto')); const member = s.get('members', Number(b.personId));
        if (!target || target.status !== 'pending' || target.version !== b.version) fail(409, 'Die Kontoanfrage hat sich geändert. Bitte neu laden.', 'version_conflict');
        if (!target.identityReady) fail(409, 'Die E-Mail-Adresse muss zuerst bestätigt werden.');
        // Admins may link accounts whose name only comes from the sign-in provider; nameProvided
        // stays as is so the origin of the name remains visible and a reopened request asks again.
        if (!member?.active) fail(400, 'Bitte eine aktive Person auswählen.');
        if (s.accounts().some(x => x.personId === member.id && x.uid !== target.uid)) fail(409, 'Diese Person ist bereits mit einem Konto verknüpft.');
        if (b.memberVersion !== undefined && b.memberVersion !== null) {
          if (!Number.isInteger(b.memberVersion)) fail(400, 'Ungültige Personenversion.');
          if ((member.version ?? 1) !== b.memberVersion) fail(409, 'Die Person wurde zwischenzeitlich geändert. Bitte neu laden.', 'version_conflict');
        }
        let nextRoleIds;
        if (b.roleIds !== undefined) {
          if (!Array.isArray(b.roleIds)) fail(400, 'Bitte gültige Rollen auswählen.');
          nextRoleIds = [...new Set(b.roleIds)];
          if (nextRoleIds.length > 30 || nextRoleIds.some(r => typeof r !== 'string' || !s.get('personRoles', r))) fail(400, 'Bitte gültige Rollen auswählen.');
        } else {
          if (!['member', 'admin'].includes(b.role)) fail(400, 'Ungültige Berechtigung.');
          const currentRights = effectiveRightsFromRoleIds(s, member.roleIds);
          if (b.role === 'member' && currentRights.role === 'admin') {
            fail(409, 'Diese Person hat bereits eine Admin-Rolle. Bitte aktualisiere die App, um die Rollen bei der Freigabe zu prüfen.', 'role_managed');
          }
          const wantedPerms = b.permissions === undefined ? [] : permissionSet(b.permissions).filter(p => b.role === 'member' || p === 'author');
          nextRoleIds = [...list(member.roleIds)];
          if (b.role === 'admin' && currentRights.role !== 'admin') {
            const adminId = ensureAdminRole(s);
            if (!nextRoleIds.includes(adminId)) nextRoleIds.push(adminId);
          }
          for (const p of wantedPerms) {
            if (!effectiveRightsFromRoleIds(s, nextRoleIds).permissions.includes(p)) {
              const rid = ensureDedicatedRightRole(s, p);
              if (!nextRoleIds.includes(rid)) nextRoleIds.push(rid);
            }
          }
        }
        const beforeRoleIds = list(member.roleIds);
        if (nextRoleIds.length !== beforeRoleIds.length || nextRoleIds.some((r, i) => r !== beforeRoleIds[i])) {
          s.put('members', member.id, { ...member, roleIds: nextRoleIds, version: (member.version ?? 1) + 1 });
        }
        const { role, permissions } = effectiveRightsFromRoleIds(s, nextRoleIds);
        s.saveAccount({ ...target, personId: member.id, status: 'approved', role, permissions, approvedBy: a.uid, approvedAt: now(), version: target.version + 1 });
        if (permissions.includes('author')) authorChanged(s, target.uid);
        else claimDrafts(s, s.account(target.uid));
        // Reaches devices registered while the account was still waiting.
        this.enqueuePush({ title: 'Zugang freigegeben', body: 'Dein Theaterzugang ist jetzt freigeschaltet.', data: {}, recipientPersonIds: [member.id] }); return {};
      }
      case 'account.status': {
        admin(); const target = s.account(b.uid);
        if (!target || target.version !== b.version) fail(409, 'Das Konto hat sich geändert.', 'version_conflict');
        if (target.uid === a.uid) fail(409, 'Den eigenen Zugang hier nicht sperren.');
        if (!['rejected', 'suspended', 'approved'].includes(b.status)) fail(400, 'Ungültiger Kontostatus.');
        if (b.status === 'approved' && (!target.personId || !target.identityReady)) fail(409, 'Das Konto benötigt erst eine bestätigte Identität und Personenzuordnung.');
        if (target.role === 'admin' && target.status === 'approved' && b.status !== 'approved' && s.accounts().filter(x => x.status === 'approved' && x.role === 'admin' && s.get('members', x.personId)?.active !== false).length <= 1) fail(409, 'Der letzte Admin muss erhalten bleiben.', 'last_admin');
        // Suspended accounts keep their rights (resting); rejected accounts drop them until re-approved,
        // and re-approving a linked account re-derives rights from the person's current roles.
        const member = target.personId == null ? null : s.get('members', target.personId);
        const derived = b.status === 'approved' && member ? effectiveRightsFromRoleIds(s, member.roleIds) : null;
        const nextRole = b.status === 'rejected' ? 'member' : (derived ? derived.role : target.role);
        const nextPerms = b.status === 'rejected' ? [] : (derived ? derived.permissions : list(target.permissions));
        const hadAuthor = can(target, 'author');
        const nowAuthor = can({ role: nextRole, permissions: nextPerms }, 'author');
        s.saveAccount({ ...target, status: b.status, role: nextRole, permissions: nextPerms, statusChangedAt: now(), version: target.version + 1 });
        if (b.status === 'approved' || nowAuthor !== hadAuthor) {
          if (nowAuthor !== hadAuthor) authorChanged(s, target.uid);
          else claimDrafts(s, s.account(target.uid));
        }
        return {};
      }
      case 'account.role': {
        // Legacy endpoint kept in sync with unified role-based permissions for <= 0.26 clients.
        admin(); const target = s.account(b.uid);
        if (!target || target.version !== b.version) fail(409, 'Das Konto hat sich geändert.', 'version_conflict');
        if (!['member', 'admin'].includes(b.role)) fail(400, 'Ungültige Berechtigung.');
        if (target.status !== 'approved' || !target.personId) fail(409, 'Admin-Rechte gibt es nur für freigegebene Konten.');
        if (target.role === b.role) return {};
        // Admins have every right but that of an author, which stays as it was unless the app decides about
        // it; a demoted admin keeps only the rights sent along (older apps send none).
        const sent = b.permissions === undefined ? [] : permissionSet(b.permissions), author = staysAuthor(target.permissions, sent, b.known);
        const permissions = [...(b.role === 'admin' ? [] : sent.filter(p => p !== 'author')), ...(author ? ['author'] : [])].sort();
        if (target.role === 'admin' && s.accounts().filter(x => x.status === 'approved' && x.role === 'admin' && s.get('members', x.personId)?.active !== false).length <= 1) fail(409, 'Der letzte Admin muss erhalten bleiben.', 'last_admin');
        // Like suspending or deleting: only another admin takes away one's own rights.
        if (target.uid === a.uid) fail(409, 'Die eigenen Admin-Rechte kann nur ein anderer Admin entziehen.', 'own_admin_protected');
        const member = s.get('members', target.personId);
        if (!member) fail(409, 'Person nicht gefunden.');
        const beforeRoleIds = list(member.roleIds);
        const nextRoleIds = translateLegacyRightsToRoleIds(s, member, b.role, permissions, fail);
        const updatedMember = nextRoleIds.length !== beforeRoleIds.length || nextRoleIds.some((r, i) => r !== beforeRoleIds[i])
          ? s.put('members', member.id, { ...member, roleIds: nextRoleIds, version: (member.version ?? 1) + 1 })
          : member;
        const derived = effectiveRightsFromRoleIds(s, updatedMember.roleIds);
        const updated = { ...target, role: derived.role, permissions: derived.permissions, roleChangedBy: a.uid, roleChangedAt: now(), version: target.version + 1 };
        s.saveAccount(updated);
        if (can(updated, 'author') !== can(target, 'author')) authorChanged(s, target.uid);
        if (updatedMember.active !== false) this.notifyRightsChange(target, updated, target.personId, a.uid);
        return {};
      }
      case 'account.permissions': {
        // Legacy endpoint kept in sync with unified role-based permissions for <= 0.26 clients.
        admin(); const target = s.account(b.uid);
        if (!target || target.version !== b.version) fail(409, 'Das Konto hat sich geändert.', 'version_conflict');
        // An app only decides about the rights it shows. Those up to 0.18.1 do not say which: `events`.
        const sent = permissionSet(b.permissions), before = list(target.permissions), known = b.known ?? ['events'];
        if (!Array.isArray(known)) fail(400, 'Ungültige Angabe der bekannten Rechte.');
        const permissions = permissionSet([...sent, ...before.filter(p => accountPermissions.includes(p) && !known.includes(p))]);
        if (!['approved', 'suspended'].includes(target.status) || !target.personId) fail(409, 'Rechte gibt es nur für freigegebene, verknüpfte Konten.');
        if (target.role === 'admin' && permissions.some(p => ofAdmins.includes(p))) fail(409, 'Admins haben bereits alle Rechte.', 'admin_has_all');
        if (samePermissionSet(before, permissions)) return {};
        const member = s.get('members', target.personId);
        if (!member) fail(409, 'Person nicht gefunden.');
        const beforeRoleIds = list(member.roleIds);
        const nextRoleIds = translateLegacyRightsToRoleIds(s, member, target.role, permissions, fail);
        const updatedMember = nextRoleIds.length !== beforeRoleIds.length || nextRoleIds.some((r, i) => r !== beforeRoleIds[i])
          ? s.put('members', member.id, { ...member, roleIds: nextRoleIds, version: (member.version ?? 1) + 1 })
          : member;
        const derived = effectiveRightsFromRoleIds(s, updatedMember.roleIds);
        const updated = { ...target, role: derived.role, permissions: derived.permissions, permissionsChangedBy: a.uid, permissionsChangedAt: now(), version: target.version + 1 };
        s.saveAccount(updated);
        if (can(updated, 'author') !== can(target, 'author')) authorChanged(s, target.uid);
        if (target.status === 'approved' && updatedMember.active !== false) this.notifyRightsChange(target, updated, target.personId, a.uid);
        return {};
      }
      case 'account.reconsider': {
        admin(); const target = s.account(b.uid);
        if (!target || target.version !== b.version) fail(409, 'Das Konto hat sich geändert.', 'version_conflict');
        if (target.status !== 'rejected') fail(409, 'Nur abgelehnte Konten können erneut geprüft werden.');
        const { approvedAt, approvedBy, ...pending } = target;
        s.saveAccount({ ...pending, status: 'pending', personId: null, role: 'member', permissions: [], version: target.version + 1 }); return {};
      }
      case 'profile.save': {
        const m = s.get('members', a.personId);
        if ((m.profileVersion ?? 0) !== b.profileVersion) fail(409, 'Dein Profil wurde inzwischen geändert. Bitte neu laden.', 'version_conflict');
        const avatarId = b.avatarId || null;
        if (avatarId) {
          const image = s.get('media', avatarId);
          if (!image || image.kind !== 'profile' || image.ownerPersonId !== a.personId) fail(403, 'Dieses Profilbild gehört nicht zu deinem Konto.');
        }
        // Optional profile fields: older clients send neither, which keeps the stored values.
        if (b.about !== undefined && b.about !== null && typeof b.about !== 'string') fail(400, 'Ungültiger Text.');
        if (typeof b.about === 'string' && b.about.trim().length > aboutMaxLength) fail(400, `Bitte höchstens ${aboutMaxLength} Zeichen für „Über mich“ verwenden.`);
        const about = b.about === undefined ? m.about ?? '' : String(b.about ?? '').replace(/\r\n?/g, '\n').replace(/[\u0000-\u0009\u000b-\u001f\u007f]/g, '').replace(/\n{3,}/g, '\n\n').trim();
        const websiteHidden = b.websiteHidden === undefined ? m.websiteHidden === true : b.websiteHidden === true;
        s.put('members', m.id, { ...m, avatarId, tagline: '', about, websiteHidden, profileVersion: (m.profileVersion ?? 0) + 1, version: (m.version ?? 1) + 1 });
        return {};
      }
      case 'member.save': {
        admin(); const memberId = b.id == null ? this.nextPersonId() : Number(b.id), old = s.get('members', memberId);
        if (b.id != null && !old) fail(404, 'Person nicht gefunden.');
        if (old && (old.version ?? 1) !== b.version) fail(409, 'Die Person wurde zwischenzeitlich geändert.', 'version_conflict');
        const name = required(b.name, 'Name');
        if (memberId === a.personId && b.active === false) fail(409, 'Den eigenen Zugang hier nicht deaktivieren.');
        if (b.roleIds !== undefined && !Array.isArray(b.roleIds)) fail(400, 'Bitte gültige Rollen auswählen.');
        const roleIds = b.roleIds === undefined ? list(old?.roleIds) : [...new Set(b.roleIds)];
        if (roleIds.length > 30 || roleIds.some(r => typeof r !== 'string' || !s.get('personRoles', r))) fail(400, 'Bitte gültige Rollen auswählen.');
        const nextActive = b.active !== false;
        const nextRights = effectiveRightsFromRoleIds(s, roleIds);
        // Only another admin may revoke one's own admin role; toggling `Autor` or other roles on self is allowed.
        if (memberId === a.personId && nextRights.role !== 'admin') {
          fail(409, 'Die eigenen Admin-Rechte kann nur ein anderer Admin entziehen.', 'own_admin_protected');
        }
        const linked = s.accounts().find(x => x.personId === memberId && ['approved', 'suspended'].includes(x.status)) ?? null;
        if (linked && linked.status === 'approved' && linked.role === 'admin' && (nextRights.role !== 'admin' || !nextActive)) {
          if (countApprovedActiveAdmins(s, { memberOverride: { id: memberId, roleIds, active: nextActive } }) < 1) {
            fail(409, 'Der letzte Admin muss erhalten bleiben.', 'last_admin');
          }
        }
        const updatedMember = { ...old, id: memberId, name, roleIds, initials: initials(name), active: nextActive, version: old ? (old.version ?? 1) + 1 : 1 };
        s.put('members', memberId, updatedMember);
        if (linked) {
          const synced = this.syncAccountFromMember(linked, updatedMember, { actorUid: a.uid, notify: true, auditIndirect: true });
          if (!synced && old?.active === false && nextActive && can(s.account(linked.uid), 'author')) authorChanged(s, linked.uid);
        }
        // script() puts the name into the roles; the production's version tells stored scripts to fetch again.
        if (old && (old.name !== name || (old.active !== false) !== nextActive)) for (const p of s.all('productions')) if (Object.values(p.casting ?? {}).some(x => Number(x) === memberId)) s.put('productions', p.id, { ...p, version: (p.version ?? 1) + 1 });
        return { id: memberId };
      }
      case 'member.delete': {
        // Linked logins are deleted beforehand via DELETE /admin/accounts/:uid,
        // which also removes the Firebase identity, devices and stored requests.
        admin(); const memberId = Number(b.id), m = s.get('members', memberId);
        if (!m) fail(404, 'Person nicht gefunden.');
        if (memberId === a.personId) fail(409, 'Die eigene Person kann nicht gelöscht werden.');
        if (b.version !== undefined && (m.version ?? 1) !== b.version) fail(409, 'Die Person wurde zwischenzeitlich geändert.', 'version_conflict');
        if (s.accounts().some(x => x.personId === memberId)) fail(409, 'Diese Person ist noch mit einem App-Konto verknüpft. Bitte das Konto zuerst löschen.');
        this.forgetMember(memberId); return {};
      }
      case 'personRole.save': {
        admin(); const roleId = b.id || id(), old = s.get('personRoles', roleId);
        if (b.id && !old) fail(404, 'Rolle nicht gefunden.');
        if (old && (old.version ?? 1) !== b.version) fail(409, 'Die Rolle wurde inzwischen geändert.', 'version_conflict');
        const name = required(b.name, 'Rollenname', 60);
        if (s.all('personRoles').some(r => r.id !== roleId && r.name.toLocaleLowerCase('de') === name.toLocaleLowerCase('de'))) fail(409, 'Diese Rolle gibt es bereits.');
        const beforePerms = old ? rolePermissionsOf(s, roleId) : [];
        let nextPerms;
        if (b.permissions === undefined) {
          // Older apps only edit the name; keep any attached permissions untouched.
          nextPerms = beforePerms;
        } else {
          const sent = normalizeRolePermissions(b.permissions, fail);
          if (b.known !== undefined && !Array.isArray(b.known)) fail(400, 'Ungültige Angabe der bekannten Rechte.');
          const keptUnknown = Array.isArray(b.known) ? beforePerms.filter(p => rolePermissionKeys.includes(p) && !b.known.includes(p)) : [];
          nextPerms = normalizeRolePermissions([...sent, ...keptUnknown], fail);
        }
        const permsChanged = !samePermissionSet(beforePerms, nextPerms);
        const holders = old ? s.all('members').filter(m => list(m.roleIds).includes(roleId)) : [];
        if (old && beforePerms.includes('admin') && !nextPerms.includes('admin')) {
          const selfMember = s.get('members', a.personId);
          if (selfMember && list(selfMember.roleIds).includes(roleId)) {
            const selfAfter = effectiveRightsFromRoleIds(s, selfMember.roleIds, { roleId, permissions: nextPerms });
            if (selfAfter.role !== 'admin') fail(409, 'Die eigenen Admin-Rechte kann nur ein anderer Admin entziehen.', 'own_admin_protected');
          }
          if (countApprovedActiveAdmins(s, { roleOverride: { roleId, permissions: nextPerms } }) < 1) {
            fail(409, 'Der letzte Admin muss erhalten bleiben.', 'last_admin');
          }
        }
        s.put('personRoles', roleId, { id: roleId, name, version: old ? (old.version ?? 1) + 1 : 1 });
        setRolePermissions(s, roleId, nextPerms);
        if (old && permsChanged) {
          for (const m of holders) {
            const linked = s.accounts().find(x => x.personId === m.id && ['approved', 'suspended'].includes(x.status));
            if (linked) this.syncAccountFromMember(linked, m, { actorUid: a.uid, notify: true, auditIndirect: true });
          }
        }
        return { id: roleId };
      }
      case 'personRole.delete': {
        admin(); const r = s.get('personRoles', b.id);
        if (!r) fail(404, 'Rolle nicht gefunden.');
        if ((r.version ?? 1) !== b.version) fail(409, 'Die Rolle wurde inzwischen geändert.', 'version_conflict');
        if (s.all('members').some(m => list(m.roleIds).includes(r.id))) fail(409, 'Diese Rolle ist noch Personen zugeordnet. Bitte die Zuordnungen zuerst entfernen.');
        s.delete('personRoles', r.id);
        deleteRolePermissions(s, r.id);
        return {};
      }
      case 'poll.save': {
        admin(); const pollId = b.id || id(), old = s.get('polls', pollId);
        if (b.id && (!old || old.deleted)) fail(404, 'Abstimmung nicht gefunden.');
        if (old && old.version !== b.version) fail(409, 'Die Abstimmung wurde inzwischen geändert.', 'version_conflict');
        const ballots = old ? s.all('pollVotes').filter(v => v.pollId === pollId) : [];
        const options = pollOptions(b.options, old?.options ?? [], ballots);
        if (b.allowMultiple !== undefined && typeof b.allowMultiple !== 'boolean') fail(400, 'Ungültige Einstellung für die Mehrfachauswahl.');
        const allowMultiple = b.allowMultiple ?? old?.allowMultiple ?? false;
        if (!allowMultiple && ballots.some(v => ballotChoices(v).length > 1)) fail(409, 'Es hat bereits jemand mehrere Antworten gewählt.');
        if (b.anonymous !== undefined && typeof b.anonymous !== 'boolean') fail(400, 'Bitte anonym oder namentlich auswählen.');
        const anonymous = b.anonymous ?? old?.anonymous ?? true;
        if (ballots.length && anonymous !== (old.anonymous !== false)) fail(409, 'Nach der ersten Stimme bleibt die Abstimmung anonym oder namentlich.');
        const closesAt = b.closesAt === undefined ? old?.closesAt ?? null : b.closesAt ? date(b.closesAt) : null;
        if (closesAt && Date.parse(closesAt) <= +this.clock() && Date.parse(closesAt) !== Date.parse(old?.closesAt)) fail(400, 'Das Abstimmungsende muss in der Zukunft liegen.');
        const roleIds = b.roleIds === undefined ? list(old?.roleIds) : this.audience(b.roleIds);
        const personIds = b.personIds === undefined ? list(old?.personIds) : this.invitedPeople(b.personIds, old?.personIds);
        const productionIds = b.productionIds === undefined ? list(old?.productionIds) : this.productionAudience(b.productionIds);
        const poll = s.put('polls', pollId, { id: pollId, title: required(b.title, 'Frage'), description: text(b.description, 3000), roleIds, personIds, productionIds, anonymous, allowMultiple, options, closesAt, closed: old?.closed ?? false, createdAt: old?.createdAt ?? now(), version: (old?.version ?? 0) + 1 });
        // A push announces new polls only; `pollId` data opens the poll and has no email mirror.
        const push = b.push === true && !old;
        if (push) this.enqueuePush({ title: `Neue Abstimmung: ${poll.title}`, body: closesAt ? `Abstimmen bis ${berlinDateTime(closesAt)}` : 'Deine Stimme ist gefragt.', data: { pollId }, roleIds, personIds, productionIds });
        return { id: pollId, pushQueued: push && this.pushEnabled };
      }
      case 'poll.vote': {
        const p = s.get('polls', b.pollId);
        if (!p || p.deleted || !this.canSee(a, p)) fail(404, 'Abstimmung nicht gefunden.');
        if (this.pollClosed(p)) fail(409, 'Die Abstimmung ist bereits beendet.', 'closed');
        if (!p.options.some(o => o.id === b.optionId)) fail(400, 'Diese Antwort gehört nicht zur Abstimmung.');
        const key = `${p.id}:${a.personId}`;
        let optionIds = [b.optionId];
        if (p.allowMultiple && b.selected !== undefined) {
          if (typeof b.selected !== 'boolean') fail(400, 'Ungültige Auswahl.');
          // Set one checkbox explicitly so retries and edits to other choices on another device compose.
          const choices = new Set(ballotChoices(s.get('pollVotes', key)));
          if (b.selected) choices.add(b.optionId);
          else choices.delete(b.optionId);
          optionIds = [...choices];
        } else if (b.selected !== undefined) {
          fail(409, 'Bei dieser Abstimmung ist nur eine Antwort möglich.');
        } else if (p.allowMultiple && ballotChoices(s.get('pollVotes', key)).length > 1) {
          // A legacy radio-button client cannot see the whole ballot it would overwrite.
          fail(409, 'Zum Ändern deiner Mehrfachauswahl brauchst du die aktuelle App.');
        }
        if (optionIds.length) s.put('pollVotes', key, { pollId: p.id, personId: a.personId, ...(p.allowMultiple ? { optionIds } : { optionId: b.optionId }), updatedAt: now() });
        else s.delete('pollVotes', key);
        return {};
      }
      case 'poll.close': {
        admin(); const p = s.get('polls', b.id);
        if (!p || p.deleted) fail(404, 'Abstimmung nicht gefunden.');
        if (p.version !== b.version) fail(409, 'Die Abstimmung wurde inzwischen geändert.', 'version_conflict');
        // Reopening drops the deadline unless a new, future one is given.
        const closesAt = b.closed !== false ? p.closesAt : b.closesAt ? date(b.closesAt) : null;
        if (b.closed === false && closesAt && Date.parse(closesAt) <= +this.clock()) fail(400, 'Das Abstimmungsende muss in der Zukunft liegen.');
        s.put('polls', p.id, { ...p, closed: b.closed !== false, closesAt, version: p.version + 1 }); return {};
      }
      case 'poll.delete': {
        // Soft delete, so older snapshots' filters keep working; the votes go for good.
        admin(); const p = s.get('polls', b.id);
        if (!p || p.deleted) return {};
        if (p.version !== b.version) fail(409, 'Die Abstimmung wurde inzwischen geändert.', 'version_conflict');
        s.put('polls', p.id, { ...p, deleted: true, version: p.version + 1 });
        this.forgetPollVotes(p.id); s.delete('nudges', `poll:${p.id}`); return {};
      }
      case 'poll.remindOpen': {
        // Nudges only the addressed people who have not voted yet.
        admin(); if (!this.pushEnabled) fail(409, 'Der Push-Versand ist noch nicht eingerichtet.', 'push_unavailable');
        const p = s.get('polls', b.id); if (!p || p.deleted) fail(404, 'Abstimmung nicht gefunden.');
        if (this.pollClosed(p)) fail(409, 'Die Abstimmung ist bereits beendet.', 'closed');
        this.checkCooldown('poll', p.id);
        const open = this.audienceIds(p).filter(x => !s.get('pollVotes', `${p.id}:${x}`));
        if (!open.length) fail(409, 'Alle haben schon abgestimmt.', 'nothing_open');
        this.enqueuePush({ title: `Abstimmung offen: ${p.title}`, body: p.closesAt ? `Abstimmen bis ${berlinDateTime(p.closesAt)}` : 'Deine Stimme ist gefragt.', data: { pollId: p.id }, recipientPersonIds: open, remindPoll: true });
        return { queued: true, recipients: open.length, lastRemindedAt: this.recordNudge(a, 'poll', p.id, open.length) };
      }
      case 'event.save': {
        events(); const eventId = b.id || id(), old = s.get('events', eventId);
        if (b.id && !old) fail(404, 'Termin nicht gefunden.');
        if (old?.slotPoolId) fail(409, 'Dieser Termin wird vom Terminfinder verwaltet.', 'closed');
        if (old && (old.version ?? 1) !== b.version) fail(409, 'Der Termin wurde zwischenzeitlich geändert.', 'version_conflict');
        const startsAt = date(b.startsAt), endsAt = date(b.endsAt);
        if (endsAt <= startsAt) fail(400, 'Das Ende muss nach dem Beginn liegen.');
        if (b.productionId) this.shownProduction(b.productionId);
        const sceneIds = [...new Set(list(b.sceneIds).map(String))];
        if (b.productionId && !this.scenesOf(b.productionId, sceneIds, old)) fail(400, 'Eine ausgewählte Szene gehört nicht zur Produktion.');
        if (b.type != null && !eventTypes.includes(b.type)) fail(400, 'Unbekannte Terminart.');
        if (b.autoAccept !== undefined && typeof b.autoAccept !== 'boolean') fail(400, 'Ungültige Angabe für „Alle gelten als zugesagt“.');
        const roleIds = b.roleIds === undefined ? list(old?.roleIds) : this.audience(b.roleIds);
        const personIds = b.personIds === undefined ? list(old?.personIds) : this.invitedPeople(b.personIds, old?.personIds);
        const productionIds = b.productionIds === undefined ? list(old?.productionIds) : this.productionAudience(b.productionIds);
        if (b.repeat != null && old) fail(400, 'Eine Wiederholung lässt sich nur beim Anlegen eines Termins festlegen.');
        if (b.series !== undefined && b.series !== 'following' && b.series !== 'all') fail(400, 'Unbekannte Auswahl für die Terminserie.');
        if (b.series !== undefined && !old?.seriesId) fail(400, 'Dieser Termin gehört zu keiner Terminserie.');
        if (b.until !== undefined && b.series !== 'all') fail(400, 'Das Serienende lässt sich nur für die ganze Serie ändern.');
        const e = { id: eventId, title: required(b.title, 'Titel'), description: text(b.description ?? old?.description, 5000), startsAt, endsAt, place: text(b.place), type: eventTypes.includes(b.type) ? b.type : 'rehearsal', locked: b.locked === true,
          // Older apps do not send the switch; the event keeps its stored value then.
          autoAccept: b.autoAccept === undefined ? old?.autoAccept === true : b.autoAccept, productionId: b.productionId || null, sceneIds: b.productionId ? sceneIds : [], roleIds, personIds, productionIds, ...(old?.seriesId ? { seriesId: old.seriesId } : {}), ...(old?.seriesRepeat ? { seriesRepeat: old.seriesRepeat } : {}),
          // Who planned the event (person ids), shown to everyone who manages events; older events have no creator.
          createdBy: old ? old.createdBy ?? null : a.personId, updatedBy: a.personId, version: (old?.version ?? 0) + 1,
          // Editing a cancelled event keeps it cancelled (see event.cancel).
          ...(old?.cancelledAt ? { cancelledAt: old.cancelledAt, cancelReason: old.cancelReason ?? '', cancelledBy: old.cancelledBy ?? null } : {}) };
        if (b.repeat != null) {
          // A series is a set of independent events sharing a seriesId; each is
          // edited on its own later. Every occurrence gets the usual absence
          // declines, but the invitees hear about the series only once: one push
          // (when requested) and one email job, both for the first occurrence
          // with the series summary. Per-occurrence emails would flood inboxes.
          // The rhythm stays with every occurrence, so the series can be extended later.
          const occurrences = seriesOccurrences(startsAt, endsAt, b.repeat), seriesId = id(), seriesRepeat = { every: b.repeat.every, until: b.repeat.until };
          const events = occurrences.map((o, i) => this.storeEvent({ ...e, id: i ? id() : eventId, ...o, seriesId, seriesRepeat }));
          const series = { id: seriesId, count: events.length, every: b.repeat.every, until: b.repeat.until };
          const notice = { title: `Neue Terminserie: ${e.title}`, body: seriesSummary(occurrences, b.repeat.every), data: { eventId }, roleIds, personIds, productionIds, newEvent: true, series };
          // A series push keeps its summary without "Du bist eingeplant" or the decline action,
          // so the planned reminders of near occurrences still go out (no markPlannedReminders here).
          if (b.push === true) this.enqueuePush({ ...notice, announce: 'new' });
          else this.enqueueEmail(notice);
          return { id: eventId, ids: events.map(x => x.id), pushQueued: b.push === true && this.pushEnabled, pushSkipped: b.push === true && !this.pushEnabled ? 'disabled' : null };
        }
        if (b.series === 'all') return this.saveWholeSeries(a, b, old, e);
        this.storeEvent(e);
        // Switching auto-accept on is silent, also within two days of the start (see markPlannedReminders).
        if (old && switchedOn(old, e)) this.markPlannedReminders([e]);
        // A relevant change (see `moved`) is pushed only with the push switch on and otherwise just mailed (email is opt-in).
        const near = at => this.nearChange(at);
        const pushSkipped = (soon, relevant = true) => this.pushSkipped(b, soon, relevant);
        if (b.series === 'following') {
          // "This and all following": later occurrences take over only the fields changed
          // here, so their own edits survive; times move by the Berlin wall-clock delta.
          const followers = this.seriesFollowers(old, e);
          this.markPlannedReminders(followers.filter(x => switchedOn(x.before, x.after)).map(x => x.after));
          if (followers.length) {
            const touched = [old.startsAt, startsAt, ...followers.flatMap(x => [x.before.startsAt, x.after.startsAt])];
            // Moving a near event far away still concerns those who expect it soon.
            const soon = touched.some(near), relevant = moved(old, e) || followers.some(x => moved(x.before, x.after));
            const notice = { title: `Terminserie geändert: ${e.title}`, body: `Gilt für ${followers.length + 1} Termine ab ${eventNotificationBody(e)}`, data: { eventId }, roleIds, personIds, productionIds, change: true, soon, series: { id: old.seriesId, count: followers.length + 1 } };
            if (relevant && b.push === true) this.enqueuePush({ ...notice, announce: 'changed' });
            else if (relevant) this.enqueueEmail(notice);
            // Like a new series, the summary push replaces no planned reminder.
            return { id: eventId, ids: [eventId, ...followers.map(x => x.after.id)], pushQueued: b.push === true && this.pushEnabled && soon && relevant, pushSkipped: pushSkipped(soon, relevant) };
          }
        }
        // Moving a near event far away still concerns those who expect it soon.
        const soon = !old || near(old.startsAt) || near(startsAt);
        // A cancelled event stays quiet: its invitees already heard of the cancellation.
        const kind = old ? { change: true, soon } : { newEvent: true }, relevant = !old || (!old.cancelledAt && moved(old, e));
        if (relevant && b.push === true) this.enqueuePush({ title: `${old ? 'Termin geändert' : 'Neuer Termin'}: ${e.title}`, body: eventNotificationBody(e), data: { eventId }, roleIds, personIds, productionIds, ...kind, announce: old ? 'changed' : 'new' });
        else if (relevant) this.enqueueEmail({ data: { eventId }, roleIds, personIds, productionIds, ...kind });
        if (relevant && b.push === true && this.pushEnabled && soon) this.markPlannedReminders([e], old ? 'changes' : 'eventAnnouncements');
        return { id: eventId, ...(b.series === 'following' ? { ids: [eventId] } : {}), pushQueued: b.push === true && this.pushEnabled && soon && relevant, pushSkipped: pushSkipped(soon, relevant) };
      }
      case 'event.delete': {
        events(); const e = s.get('events', b.id); if (!e) fail(404, 'Termin nicht gefunden.');
        if (e.slotPoolId) fail(409, 'Dieser Termin wird vom Terminfinder verwaltet.', 'closed');
        if ((e.version ?? 1) !== b.version) fail(409, 'Der Termin wurde zwischenzeitlich geändert.', 'version_conflict');
        if (b.series !== undefined && b.series !== 'following') fail(400, 'Unbekannte Auswahl für die Terminserie.');
        if (b.series !== 'following' || !e.seriesId) {
          // A cancelled event was already announced as cancelled; deleting it later stays quiet.
          if (!e.cancelledAt) {
            this.enqueueEmail({ data: { eventId: e.id }, roleIds: e.roleIds, personIds: e.personIds, productionIds: e.productionIds, cancelled: true, event: cancelledEvent(e) });
            this.pushCancelled(a, [e], `Termin abgesagt: ${e.title}`, eventNotificationBody(e));
          }
          this.removeEvent(e.id);
          return { ids: [e.id] };
        }
        // "This and all following": later occurrences of the series go, too
        // (each was saved independently, so later edits do not protect them).
        const doomed = s.all('events').filter(x => x.seriesId === e.seriesId && !x.slotPoolId && x.startsAt >= e.startsAt).sort((x, y) => x.startsAt.localeCompare(y.startsAt));
        this.cancelSeriesEvents(a, doomed);
        return { ids: doomed.map(x => x.id) };
      }
      case 'event.cancel': {
        // Calls one upcoming event off without deleting it: it stays visible as cancelled, answers
        // are closed and reminders stop. Who had committed hears of it by push (kind `changes`):
        // an own yes or late, or the implicit yes of an auto-accepted event. Only this occurrence
        // of a series; Terminfinder events are managed in their pool.
        events(); const e = s.get('events', b.id); if (!e) fail(404, 'Termin nicht gefunden.');
        if (e.slotPoolId) fail(409, 'Dieser Termin wird vom Terminfinder verwaltet.', 'closed');
        if ((e.version ?? 1) !== b.version) fail(409, 'Der Termin wurde zwischenzeitlich geändert.', 'version_conflict');
        if (e.cancelledAt) fail(409, 'Der Termin ist bereits abgesagt.', 'closed');
        if (Date.parse(e.endsAt) <= +this.clock()) fail(409, 'Vergangene Termine lassen sich nicht mehr absagen.', 'closed');
        if (b.reason != null && typeof b.reason !== 'string') fail(400, 'Ungültiger Absagegrund.');
        // One line: the reason also ends up in the push text.
        const reason = (b.reason ?? '').replace(/\s+/g, ' ').trim();
        if (reason.length > cancelReasonMaxLength) fail(400, `Der Absagegrund darf höchstens ${cancelReasonMaxLength} Zeichen haben.`);
        const recipients = this.committedIds(e).filter(p => p !== a.personId);
        const cancelledAt = new Date(+this.clock()).toISOString();
        this.storeEvent({ ...e, cancelledAt, cancelReason: reason, cancelledBy: a.personId, updatedBy: a.personId, version: (e.version ?? 1) + 1 });
        // The event stays, so the push opens it. Its email mirror is the cancellation email for the
        // same people; both lapse when the cancellation is withdrawn before they go out.
        if (recipients.length) this.enqueuePush({ title: `Termin abgesagt: ${e.title}`, body: `${eventNotificationBody(e)}${reason ? ` · Grund: ${reason}` : ''}`, data: { eventId: e.id }, recipientPersonIds: recipients, fixedText: true, pushKind: 'changes', cancelled: true, cancelledAt, event: cancelledEvent(e), ...(reason ? { reason } : {}) });
        return { id: e.id, recipients: recipients.length, pushQueued: this.pushEnabled && recipients.length > 0, pushSkipped: !this.pushEnabled ? 'disabled' : recipients.length ? null : 'no_recipients' };
      }
      case 'event.uncancel': {
        // Withdraws a cancellation without any notice: answers are open again, reminders resume.
        events(); const e = s.get('events', b.id); if (!e) fail(404, 'Termin nicht gefunden.');
        if (e.slotPoolId) fail(409, 'Dieser Termin wird vom Terminfinder verwaltet.', 'closed');
        if ((e.version ?? 1) !== b.version) fail(409, 'Der Termin wurde zwischenzeitlich geändert.', 'version_conflict');
        if (!e.cancelledAt) fail(409, 'Der Termin ist nicht abgesagt.', 'closed');
        if (Date.parse(e.endsAt) <= +this.clock()) fail(409, 'Vergangene Termine bleiben abgesagt.', 'closed');
        const { cancelledAt, cancelReason, cancelledBy, ...rest } = e;
        const restored = this.storeEvent({ ...rest, updatedBy: a.personId, version: (e.version ?? 1) + 1 });
        // Silent like switching auto-accept on: no "Du bist eingeplant" right away.
        this.markPlannedReminders([restored]);
        return { id: e.id };
      }
      case 'checkin.save': {
        events(); const e = s.get('events', b.eventId); if (!e) fail(404, 'Termin nicht gefunden.');
        if (e.cancelledAt) fail(409, 'Für abgesagte Termine wird keine Anwesenheit erfasst.', 'closed');
        for (const c of list(b.members)) {
          const memberId = Number(c.id), key = `${b.eventId}:${memberId}`, old = s.get('checkins', key);
          if (!s.get('members', memberId)?.active) fail(400, 'Person nicht verfügbar.');
          if (c.present !== null && typeof c.present !== 'boolean') fail(400, 'Anwesenheit muss da, fehlt oder nicht erfasst sein.');
          if ((old?.version ?? 0) !== (c.version ?? 0)) fail(409, 'Ein Anwesenheitseintrag wurde gleichzeitig geändert. Bitte neu laden.', 'version_conflict');
          s.put('checkins', key, { eventId: b.eventId, personId: memberId, present: c.present, version: (old?.version ?? 0) + 1, updatedAt: now() });
          // Recorded as there: a Termin-Kiste; recorded as missing: a waiting one lapses (runner-event-crates.mjs).
          settleCheckinCrate(this, memberId, e, c.present);
        }
        return {};
      }
      case 'event.script': {
        events(); const e = s.get('events', b.eventId); if (!e) fail(404, 'Termin nicht gefunden.');
        // Installed older clients do not yet send an event version.
        if (b.version !== undefined && (e.version ?? 1) !== b.version) fail(409, 'Der Termin wurde zwischenzeitlich geändert.', 'version_conflict');
        const doc = b.productionId ? s.get('scripts', b.productionId) : null;
        if (b.productionId && !doc) fail(400, 'Drehbuch nicht gefunden.');
        const sceneIds = [...new Set(list(b.sceneIds).map(String))];
        if (doc && !this.scenesOf(b.productionId, sceneIds, e)) fail(400, 'Szene nicht gefunden.');
        s.put('events', e.id, { ...e, productionId: b.productionId || null, sceneIds: doc ? sceneIds : [], updatedBy: a.personId, version: (e.version ?? 1) + 1, updatedAt: now() }); return {};
      }
      case 'production.archive': {
        admin(); const p = this.adminProduction(a, b.id);
        if (!p) fail(404, 'Produktion nicht gefunden.');
        if ((p.version ?? 1) !== b.version) fail(409, 'Die Produktion wurde zwischenzeitlich geändert.', 'version_conflict');
        if (typeof b.archived !== 'boolean') fail(400, 'Bitte einen gültigen Archivstatus wählen.');
        s.put('productions', p.id, { ...p, archived: b.archived, version: (p.version ?? 1) + 1 });
        return {};
      }
      case 'production.save': {
        admin(); const productionId = b.id || id(), old = this.adminProduction(a, productionId);
        if (b.id && !old) fail(404, 'Produktion nicht gefunden.');
        if (old && (old.version ?? 1) !== b.version) fail(409, 'Die Produktion wurde zwischenzeitlich geändert.', 'version_conflict');
        // Omitted casting or directors stay as they are (casting is edited with production.cast).
        const casting = b.casting === undefined ? { ...old?.casting } : {};
        for (const [roleId, memberId] of Object.entries(b.casting ?? {})) {
          if (!old?.roles.some(r => r.id === roleId)) fail(400, 'Rolle gehört nicht zur Produktion.');
          if (memberId != null && !s.get('members', Number(memberId))?.active) fail(400, 'Besetzte Person nicht verfügbar.');
          if (memberId != null) casting[roleId] = Number(memberId);
        }
        const directors = b.directorMemberIds === undefined ? list(old?.directorMemberIds).map(Number) : list(b.directorMemberIds).map(Number);
        // Crew and other helpers who belong to the production without a script role.
        const memberIds = b.memberIds === undefined ? list(old?.memberIds) : [...new Set(list(b.memberIds).map(Number))];
        if (b.memberIds !== undefined && memberIds.some(m => !s.get('members', m) || (!s.get('members', m).active && !list(old?.memberIds).includes(m)))) fail(400, 'Mitwirkende Person nicht verfügbar.');
        if (b.directorMemberIds !== undefined && directors.some(m => !s.get('members', m)?.active)) fail(400, 'Regieperson nicht verfügbar.');
        const premiereAt = b.premiereAt === undefined ? old?.premiereAt ?? null : b.premiereAt ? date(b.premiereAt) : null;
        s.put('productions', productionId, { ...old, id: productionId, title: required(b.title, 'Titel'), subtitle: text(b.subtitle), premiereAt, createdAt: old?.createdAt ?? now(), roles: old?.roles ?? [], sceneCount: old?.sceneCount ?? 0, revision: old?.revision ?? '', casting, directorMemberIds: [...new Set(directors)], memberIds, ...(old?.memberFunctions ? { memberFunctions: teamFunctions(old.memberFunctions, memberIds) } : {}), version: (old?.version ?? 0) + 1 });
        return { id: productionId };
      }
      case 'production.cast': {
        // Single casting and team changes, so assigning one role neither needs
        // nor overwrites the whole production. A role change may state the
        // person it expects (`previous`) to catch a parallel recasting.
        admin(); const p = this.adminProduction(a, b.id);
        if (!p) fail(404, 'Produktion nicht gefunden.');
        const changes = list(b.changes);
        if (!changes.length || changes.length > 200) fail(400, 'Bitte 1 bis 200 Änderungen angeben.');
        const casting = { ...p.casting }, directors = new Set(list(p.directorMemberIds).map(Number)), memberIds = new Set(list(p.memberIds).map(Number)), functions = { ...p.memberFunctions };
        const person = (value, previously) => {
          const personId = Number(value);
          if (!Number.isInteger(personId) || !s.get('members', personId) || (!s.get('members', personId).active && !previously)) fail(400, 'Person nicht verfügbar.');
          return personId;
        };
        for (const c of changes) {
          if (c?.on !== undefined && typeof c.on !== 'boolean') fail(400, 'Bitte hinzufügen oder entfernen wählen.');
          switch (c?.kind) {
            case 'role': {
              const role = list(p.roles).find(r => r.id === c.roleId) ?? fail(400, 'Rolle gehört nicht zur Produktion.');
              if (c.previous !== undefined && (casting[role.id] ?? null) !== (c.previous == null ? null : Number(c.previous))) fail(409, `Die Rolle „${role.name || role.id}“ wurde inzwischen anders besetzt. Bitte neu laden.`, 'version_conflict');
              if (c.personId == null) delete casting[role.id];
              else casting[role.id] = person(c.personId, casting[role.id] === Number(c.personId));
              break;
            }
            case 'director': {
              const personId = c.on === false ? Number(c.personId) : person(c.personId, directors.has(Number(c.personId)));
              if (c.on === false) directors.delete(personId); else directors.add(personId);
              break;
            }
            case 'member': {
              const personId = c.on === false ? Number(c.personId) : person(c.personId, memberIds.has(Number(c.personId)));
              if (c.on === false) { memberIds.delete(personId); delete functions[personId]; break; }
              memberIds.add(personId);
              if (c.function !== undefined) {
                if (c.function !== null && typeof c.function !== 'string') fail(400, 'Ungültige Funktion.');
                const label = text(c.function ?? '', 60);
                if (label) functions[personId] = label; else delete functions[personId];
              }
              break;
            }
            default: fail(400, 'Unbekannte Besetzungsänderung.');
          }
        }
        // A person added by hand with `notify` and new to the ensemble may get one push, and only
        // when upcoming events now apply to them. Role casting, removals and undos stay silent.
        const newcomers = [...new Set(changes.filter(c => c.kind === 'member' && c.on !== false && c.notify === true).map(c => Number(c.personId)))].filter(x => !productionEnsemble(p).includes(x));
        const upcoming = personId => s.all('events').filter(e => !e.slotPoolId && Date.parse(e.endsAt) > +this.clock() && inAudience(s.get('members', personId), e, s));
        const before = new Map(newcomers.map(x => [x, new Set(upcoming(x).map(e => e.id))]));
        s.put('productions', p.id, { ...p, casting, directorMemberIds: [...directors], memberIds: [...memberIds], memberFunctions: teamFunctions(functions, [...memberIds]), version: (p.version ?? 1) + 1 });
        const newEvents = {};
        for (const personId of newcomers) {
          const fresh = upcoming(personId).filter(e => !before.get(personId).has(e.id)).sort((x, y) => x.startsAt.localeCompare(y.startsAt));
          if (!fresh.length) continue;
          newEvents[personId] = fresh.length;
          // Opens the first of them; fixed text, no quick answer and no email copy.
          this.enqueuePush({ title: `Ensemble: ${p.title}`, body: `Du gehörst jetzt dazu. ${fresh.length === 1 ? '1 kommender Termin gilt' : `${fresh.length} kommende Termine gelten`} jetzt auch für dich, ab ${eventNotificationBody(fresh[0])}.`, data: { eventId: fresh[0].id }, recipientPersonIds: [personId], fixedText: true, email: false });
        }
        return { ensemble: productionEnsemble(s.get('productions', p.id)), newEvents, notified: this.pushEnabled ? Object.keys(newEvents).map(Number) : [] };
      }
      case 'production.scopeEvents': {
        // Limits the production's not yet ended events without an audience to its ensemble.
        // Silent on purpose: no push or email; whoever is not (yet) in the ensemble just no longer sees them.
        // Events with an audience of their own and Terminfinder events stay as they are.
        admin(); const p = this.adminProduction(a, text(b.productionId));
        if (!p) fail(404, 'Produktion nicht gefunden.');
        const at = +this.clock(), forAll = e => !list(e.roleIds).length && !list(e.personIds).length && !list(e.productionIds).length;
        const events = s.all('events').filter(e => e.productionId === p.id && !e.slotPoolId && forAll(e) && (b.includePast === true || Date.parse(e.endsAt) > at)).sort((x, y) => x.startsAt.localeCompare(y.startsAt));
        // storeEvent adds absence declines as usual; times stay, so arrivals are untouched.
        if (b.dryRun !== true) for (const e of events) this.storeEvent({ ...e, productionIds: [p.id], version: (e.version ?? 1) + 1 });
        return { updated: events.length, eventIds: events.map(e => e.id), ensembleSize: productionEnsemble(p).length, ...(b.dryRun === true ? { dryRun: true } : {}) };
      }
      case 'message.send': {
        // A targeted message reaches everyone with one of the roles, in one of the ensembles, plus the people chosen by name.
        admin(); const { target, recipients } = this.messageTarget(b);
        const form = attachForm(this, b);
        const link = text(b.link, 2000);
        if (link && !/^https?:\/\/[^\s]+$/i.test(link)) fail(400, 'Bitte einen gültigen Link mit https:// angeben.');
        const m = { id: id(), title: required(b.title, 'Betreff'), body: required(b.body, 'Nachricht', 10000), ...(link ? { link, linkLabel: text(b.linkLabel, 80) } : {}), ...(form ? { form } : {}), ...target, authorId: a.personId, authorName: s.get('members', a.personId).name, createdAt: now() };
        s.put('messages', m.id, m);
        if (b.push === true) this.enqueuePush({ title: m.title, body: m.body.slice(0, 200), data: { messageId: m.id }, recipientPersonIds: recipients });
        return { id: m.id, pushQueued: b.push === true && this.pushEnabled, recipients: recipients.length };
      }
      case 'message.remind': {
        // Nudges only the recipients who have not opened the message yet.
        admin(); if (!this.pushEnabled) fail(409, 'Der Push-Versand ist noch nicht eingerichtet.', 'push_unavailable');
        const m = s.get('messages', b.id); if (!m) fail(404, 'Mitteilung nicht gefunden.');
        this.checkCooldown('message', m.id);
        const { recipientIds, readerIds } = this.messageReach(m);
        const open = recipientIds.filter(x => !readerIds.includes(x) && x !== m.authorId);
        if (!open.length) fail(409, 'Alle Empfänger haben die Mitteilung schon gelesen.', 'nothing_open');
        this.enqueuePush({ title: `Erinnerung: ${m.title}`, body: m.body.slice(0, 200), data: { messageId: m.id }, recipientPersonIds: open });
        return { queued: true, recipients: open.length, lastRemindedAt: this.recordNudge(a, 'message', m.id, open.length) };
      }
      case 'event.remindOpen': {
        // Nudges only the invited people who have not answered the event yet.
        events(); if (!this.pushEnabled) fail(409, 'Der Push-Versand ist noch nicht eingerichtet.', 'push_unavailable');
        const e = s.get('events', b.eventId); if (!e) fail(404, 'Termin nicht gefunden.');
        if (e.locked || e.slotPoolId || e.cancelledAt || Date.parse(e.endsAt ?? e.startsAt) < +this.clock()) fail(409, 'Für diesen Termin sind keine Rückmeldungen mehr möglich.', 'closed');
        // Nobody owes an answer here; the invitees are reminded automatically two days ahead.
        if (e.autoAccept === true) fail(409, 'Bei diesem Termin gelten alle Eingeladenen automatisch als zugesagt.', 'nothing_open');
        this.checkCooldown('event', e.id);
        const open = this.audienceIds(e).filter(x => !['yes', 'late', 'no'].includes(s.get('responses', `${e.id}:${x}`)?.status));
        if (!open.length) fail(409, 'Alle Eingeladenen haben sich schon zurückgemeldet.', 'nothing_open');
        this.enqueuePush({ title: `Rückmeldung fehlt: ${e.title}`, body: eventNotificationBody(e), data: { eventId: e.id }, recipientPersonIds: open, remindOpen: true });
        return { queued: true, recipients: open.length, lastRemindedAt: this.recordNudge(a, 'event', e.id, open.length) };
      }
      case 'message.delete': {
        // A message that is already gone counts as deleted.
        admin(); const m = s.get('messages', b.id); if (!m) return {};
        for (const r of s.all('receipts').filter(r => r.messageId === m.id)) s.delete('receipts', `${r.messageId}:${r.personId}`);
        forgetFormSubmissions(s, submission => submission.messageId === m.id);
        forgetFormGenerations(s, marker => marker.messageId === m.id);
        s.delete('messages', m.id); s.delete('nudges', `message:${m.id}`); return {};
      }
      case 'message.readAll': {
        for (const m of s.all('messages').filter(m => this.canReadMessage(a, m))) if (!s.get('receipts', `${m.id}:${a.personId}`)) s.put('receipts', `${m.id}:${a.personId}`, { messageId: m.id, personId: a.personId, readAt: now() });
        return {};
      }
      case 'message.read': {
        // Reading a message deleted meanwhile is done; one that exists but is not addressed stays hidden.
        const m = s.get('messages', b.id); if (!m) return {};
        if (!this.canReadMessage(a, m)) fail(404, 'Mitteilung nicht gefunden.');
        s.put('receipts', `${m.id}:${a.personId}`, { messageId: m.id, personId: a.personId, readAt: now() }); return {};
      }
      case 'comment.save': {
        const doc = s.get('scripts', b.productionId);
        // Scripts written in the app keep the ids of their lines, so an older version will do.
        if (!doc || (doc.revision !== b.revision && !this.keepsIds(b.productionId)) || !doc.cues.some(c => c.id === b.cueId)) fail(409, 'Diese Textstelle gehört nicht zur aktuellen Fassung.', 'version_conflict');
        const commentId = b.id || id(), old = s.get('comments', commentId);
        if (b.id && (!old || old.authorId !== a.personId)) fail(403, 'Du kannst nur eigene Kommentare bearbeiten.');
        const comment = { id: commentId, productionId: b.productionId, cueId: b.cueId, revision: doc.revision, text: required(b.text, 'Kommentar', 3000), authorId: a.personId, authorName: this.profile(a).displayName, createdAt: old?.createdAt ?? now(), updatedAt: now() };
        s.put('comments', commentId, comment); return { id: commentId };
      }
      case 'comment.delete': { const comment = s.get('comments', b.id); if (!comment || (comment.authorId !== a.personId && a.role !== 'admin')) fail(403, 'Diesen Kommentar kannst du nicht entfernen.'); s.delete('comments', b.id); return {}; }
      case 'slotPool.save': {
        events(); const poolId = b.id || id(), old = s.get('slotPools', poolId);
        if (b.id && !old) fail(404, 'Terminfinder nicht gefunden.');
        if (old && old.version !== b.version) fail(409, 'Der Terminfinder wurde inzwischen geändert.', 'version_conflict');
        const input = list(b.slots);
        if (!input.length || input.length > 100) fail(400, 'Bitte 1 bis 100 Zeitfenster anlegen.');
        const slots = input.map(x => {
          const startsAt = date(x?.startsAt), endsAt = date(x?.endsAt);
          if (endsAt <= startsAt) fail(400, 'Ein Zeitfenster muss nach seinem Beginn enden.');
          if (!Number.isInteger(x.capacity) || x.capacity < 1 || x.capacity > 50) fail(400, 'Bitte 1 bis 50 Plätze je Zeitfenster angeben.');
          return { id: old?.slots.some(o => o.id === x.id) ? x.id : id(), startsAt, endsAt, capacity: x.capacity };
        }).sort((x, y) => x.startsAt.localeCompare(y.startsAt));
        const bookings = s.all('slotBookings').filter(x => x.poolId === poolId);
        for (const slot of old?.slots ?? []) {
          const booked = bookings.filter(x => x.slotId === slot.id).length, next = slots.find(x => x.id === slot.id);
          if (booked && (!next || next.capacity < booked)) fail(409, 'Gebuchte Zeitfenster bleiben erhalten und behalten genug Plätze.');
        }
        if (b.type != null && !eventTypes.includes(b.type)) fail(400, 'Unbekannte Terminart.');
        const roleIds = b.roleIds === undefined ? list(old?.roleIds) : this.audience(b.roleIds);
        const personIds = b.personIds === undefined ? list(old?.personIds) : this.invitedPeople(b.personIds, old?.personIds);
        const productionIds = b.productionIds === undefined ? list(old?.productionIds) : this.productionAudience(b.productionIds);
        const pool = { id: poolId, title: required(b.title, 'Titel'), description: text(b.description, 3000), place: text(b.place), type: b.type ?? old?.type ?? 'other', roleIds, personIds, productionIds, slots, closed: old?.closed ?? false, createdAt: old?.createdAt ?? now(), createdBy: old ? old.createdBy ?? null : a.personId, updatedBy: a.personId, version: (old?.version ?? 0) + 1 };
        s.put('slotPools', poolId, pool);
        for (const slot of slots) this.syncSlotEvent(pool, slot);
        if (!old) this.enqueuePush({ title: `Terminfinder: ${pool.title}`, body: 'Bitte wähle dein Zeitfenster.', data: { slotPoolId: poolId }, roleIds, personIds, productionIds });
        // People booked into a future slot hear when its time moves (`slotPoolId` data: no email mirror, own title).
        for (const slot of slots) {
          const before = old?.slots.find(x => x.id === slot.id), booked = bookings.filter(x => x.slotId === slot.id).map(x => x.personId);
          if (before && booked.length && (before.startsAt !== slot.startsAt || before.endsAt !== slot.endsAt) && Date.parse(slot.startsAt) > +this.clock()) this.enqueuePush({ title: `Terminfinder: ${pool.title}`, body: `Zeitfenster verschoben: ${eventNotificationBody({ ...slot, place: pool.place })}`, data: { slotPoolId: poolId }, recipientPersonIds: booked });
        }
        return { id: poolId };
      }
      case 'slotPool.close': {
        events(); const pool = s.get('slotPools', b.id);
        if (!pool) fail(404, 'Terminfinder nicht gefunden.');
        if (pool.version !== b.version) fail(409, 'Der Terminfinder wurde inzwischen geändert.', 'version_conflict');
        s.put('slotPools', pool.id, { ...pool, closed: b.closed !== false, updatedBy: a.personId, version: pool.version + 1 }); return {};
      }
      case 'slotPool.delete': {
        events(); const pool = s.get('slotPools', b.id);
        if (!pool) fail(404, 'Terminfinder nicht gefunden.');
        if (pool.version !== b.version) fail(409, 'Der Terminfinder wurde inzwischen geändert.', 'version_conflict');
        const bookings = s.all('slotBookings').filter(x => x.poolId === pool.id);
        // Future bookings are cancelled with a notice; the pool is gone, so there is no deep link.
        for (const slot of pool.slots.filter(x => Date.parse(x.startsAt) > +this.clock())) {
          const booked = bookings.filter(x => x.slotId === slot.id).map(x => x.personId);
          if (booked.length) this.enqueuePush({ title: `Terminfinder entfällt: ${pool.title}`, body: `Dein Zeitfenster entfällt: ${eventNotificationBody({ ...slot, place: pool.place })}`, data: {}, recipientPersonIds: booked, pushKind: 'slots' });
        }
        for (const x of bookings) s.delete('slotBookings', `${pool.id}:${x.personId}`);
        for (const slot of pool.slots) this.syncSlotEvent(pool, slot);
        s.delete('slotPools', pool.id); s.delete('nudges', `slotPool:${pool.id}`); return {};
      }
      case 'slotPool.remindOpen': {
        // Nudges invitees without a booking while a future slot is still free.
        events(); if (!this.pushEnabled) fail(409, 'Der Push-Versand ist noch nicht eingerichtet.', 'push_unavailable');
        const pool = s.get('slotPools', b.id); if (!pool) fail(404, 'Terminfinder nicht gefunden.');
        const bookings = s.all('slotBookings').filter(x => x.poolId === pool.id);
        if (pool.closed || !pool.slots.some(x => Date.parse(x.startsAt) > +this.clock() && bookings.filter(y => y.slotId === x.id).length < x.capacity)) fail(409, 'In diesem Terminfinder ist kein freies Zeitfenster mehr buchbar.', 'closed');
        this.checkCooldown('slotPool', pool.id);
        const open = this.audienceIds(pool).filter(x => !bookings.some(y => y.personId === x));
        if (!open.length) fail(409, 'Alle Eingeladenen haben schon ein Zeitfenster gebucht.', 'nothing_open');
        this.enqueuePush({ title: `Terminfinder: ${pool.title}`, body: 'Bitte wähle noch dein Zeitfenster.', data: { slotPoolId: pool.id }, recipientPersonIds: open, remindSlot: true });
        return { queued: true, recipients: open.length, lastRemindedAt: this.recordNudge(a, 'slotPool', pool.id, open.length) };
      }
      case 'slot.book': case 'slot.cancel': {
        const pool = s.get('slotPools', b.poolId);
        if (!pool || !inAudience(s.get('members', a.personId), pool, s)) fail(404, 'Terminfinder nicht gefunden.');
        if (pool.closed) fail(409, 'Die Buchung ist geschlossen.', 'closed');
        const own = s.get('slotBookings', `${pool.id}:${a.personId}`), ownSlot = pool.slots.find(x => x.id === own?.slotId);
        if (ownSlot && Date.parse(ownSlot.startsAt) <= +this.clock()) fail(409, 'Dein Zeitfenster hat schon begonnen.', 'closed');
        this.bookSlot(pool, a.personId, b.action === 'slot.book' ? required(b.slotId, 'Zeitfenster') : null); return {};
      }
      case 'slot.assign': {
        events(); const pool = s.get('slotPools', b.poolId), personId = Number(b.personId);
        if (!pool) fail(404, 'Terminfinder nicht gefunden.');
        if (!s.get('members', personId)?.active && b.slotId !== null) fail(400, 'Person nicht verfügbar.');
        const before = s.get('slotBookings', `${pool.id}:${personId}`)?.slotId ?? null, beforeSlot = pool.slots.find(x => x.id === before);
        this.bookSlot(pool, personId, b.slotId === null ? null : required(b.slotId, 'Zeitfenster'));
        // The person hears about an admin's change to their future slot; their own changes stay quiet.
        const after = s.get('slotBookings', `${pool.id}:${personId}`)?.slotId ?? null, slot = pool.slots.find(x => x.id === after);
        let push = null;
        if (personId !== a.personId && after !== before) {
          if (slot) push = `Du bist eingeteilt: ${eventNotificationBody({ ...slot, place: pool.place })}`;
          else if (beforeSlot && Date.parse(beforeSlot.startsAt) > +this.clock()) push = 'Dein Zeitfenster wurde freigegeben.';
        }
        if (push) this.enqueuePush({ title: `Terminfinder: ${pool.title}`, body: push, data: { slotPoolId: pool.id }, recipientPersonIds: [personId] });
        return { pushQueued: !!push && this.pushEnabled };
      }
      case 'email.test': { if (!this.emailEnabled || !a.emailVerified) fail(409, 'Der E-Mail-Versand benötigt eine bestätigte Anmeldeadresse.'); this.enqueueEmail({ test: true, data: {}, recipientPersonIds: [a.personId] }); return { queued: true }; }
      case 'push.send': {
        // An on-demand push without a stored message, e.g. "Probe fällt aus, Details folgen".
        admin(); if (!this.pushEnabled) fail(409, 'Der Push-Versand ist noch nicht eingerichtet.', 'push_unavailable');
        const title = required(b.title, 'Titel', 120), body = required(b.body, 'Text', 500);
        const { recipients } = this.messageTarget(b);
        const reached = new Set(s.accounts().filter(x => x.status === 'approved' && recipients.includes(x.personId)).map(x => x.uid));
        this.enqueuePush({ title, body, data: {}, recipientPersonIds: recipients, manual: true, authorName: s.get('members', a.personId)?.name ?? a.name });
        return { queued: true, recipients: recipients.length, withDevice: new Set(s.all('devices').filter(d => reached.has(d.uid)).map(d => d.uid)).size };
      }
      case 'push.test': { if (!this.pushEnabled) fail(409, 'Der Push-Versand ist noch nicht eingerichtet.', 'push_unavailable'); this.enqueuePush({ title: 'Theater-App', body: 'Deine Testbenachrichtigung ist da.', data: {}, recipientPersonIds: [a.personId] }); return { queued: true }; }
      default: fail(400, 'Diese Aktion wird nicht unterstützt.');
    }
  }
  /** A script written in the app is never replaced by the old service's. */
  importable(productionId) { if (this.keepsIds(productionId)) fail(409, 'Dieses Stück wird in der App geschrieben und lässt sich nicht mehr importieren.', 'already_taken_over'); }
  keepsIds(productionId) { return this.store.get('productions', productionId)?.scriptSource === 'app'; }
  /** Whether `sceneIds` are scenes of the script; ones `event` already has may have been cut since. */
  scenesOf(productionId, sceneIds, event = null) {
    const scenes = new Set(this.store.get('scripts', productionId)?.scenes.map(x => x.id));
    const known = event?.productionId === productionId ? list(event.sceneIds) : [];
    return sceneIds.every(x => scenes.has(x) || known.includes(x));
  }
  importScript(uid, production, source) {
    this.account(uid, true);
    this.importable(production?.id);
    if (!production?.id || !source?.revision || !Array.isArray(source.cues) || !Array.isArray(source.scenes) || !Array.isArray(source.roles)) fail(400, 'Ungültiges Drehbuch.');
    // Already done by the script adapter; repeated here for documents from other sources.
    const { document, unresolved } = splitSharedSpeakers(source);
    return this.store.transaction(() => {
      const old = this.store.get('productions', production.id);
      this.store.put('productions', production.id, { ...production, archived: old?.archived === true, premiereAt: old?.premiereAt ?? (production.premiereAt ? date(production.premiereAt) : null), createdAt: old?.createdAt ?? now(), roles: document.roles, sceneCount: document.scenes.length, revision: document.revision, casting: Object.fromEntries(Object.entries(old?.casting ?? {}).filter(([role]) => document.roles.some(r => r.id === role))), directorMemberIds: old?.directorMemberIds ?? [], ...(old?.memberIds ? { memberIds: old.memberIds } : {}), ...(old?.memberFunctions ? { memberFunctions: old.memberFunctions } : {}), version: (old?.version ?? 0) + 1 });
      this.store.put('scripts', production.id, document);
      this.store.delete('focus', production.id);
      this.store.audit(uid, 'script.import', production.id);
      return { ok: true, id: production.id, sceneCount: document.scenes.length, cueCount: document.cues.length, unresolvedSpeakers: unresolved.map(u => u.roleId) };
    });
  }
  focus(uid, productionId, body = null) {
    const a = this.account(uid), p = this.store.get('productions', productionId), doc = this.store.get('scripts', productionId);
    if (!p || !doc) fail(404, 'Produktion nicht gefunden.');
    const current = this.store.get('focus', productionId) ?? { productionId, revision: doc.revision, sequence: 0, cueId: null, director: null };
    const canDirect = a.role === 'admin' || list(p.directorMemberIds).includes(a.personId);
    if (!body) return { ...current, canDirect };
    if (a.role !== 'admin' && !list(p.directorMemberIds).includes(a.personId)) fail(403, 'Du hast keine Regieberechtigung für dieses Stück.');
    if (body.revision !== doc.revision && p.scriptSource !== 'app') fail(409, 'Die Drehbuchfassung hat sich geändert.', 'version_conflict');
    if (body.cueId != null && !doc.cues.some(c => c.id === body.cueId)) fail(400, 'Textstelle nicht gefunden.');
    if (body.sequence != null && body.sequence !== current.sequence) fail(409, 'Die Regiemarkierung wurde zwischenzeitlich geändert.', 'version_conflict');
    const cue = doc.cues.find(c => c.id === body.cueId);
    return { ...this.store.put('focus', productionId, { productionId, revision: doc.revision, sequence: current.sequence + 1, cueId: body.cueId ?? null, cueOrdinal: cue?.ordinal ?? null, sceneId: cue?.sceneId ?? null, updatedBy: uid, director: { id: uid, name: this.profile(a).displayName }, updatedAt: now() }), canDirect };
  }
  device(uid, token, platform, remove = false, notificationActions = false) {
    if (this.store.account(uid)?.status !== 'pending') this.account(uid);
    if (typeof token !== 'string' || token.length < 20 || token.length > 4096) fail(400, 'Ungültiges Gerätetoken.');
    const key = createHash('sha256').update(token).digest('hex');
    if (remove) { if (this.store.get('devices', key)?.uid === uid) this.store.delete('devices', key); }
    else { if (!['android', 'ios', 'web'].includes(platform)) fail(400, 'Ungültige Plattform.'); this.store.put('devices', key, { id: key, uid, token, platform, notificationActions: platform === 'android' && notificationActions === true, updatedAt: now() }); }
    return { ok: true, pushEnabled: this.pushEnabled };
  }
  /** Saves an event and settles its responses: arrivals outside the new time are cleared, absences decline. */
  storeEvent(e) {
    const s = this.store, eventId = e.id;
    // `updatedAt` is the LAST-MODIFIED of the calendar feed (see calendar-feed.mjs).
    e = { ...e, updatedAt: now() };
    s.put('events', eventId, e);
    for (const r of s.all('responses').filter(r => r.eventId === eventId && r.expectedArrivalAt && (r.expectedArrivalAt <= e.startsAt || r.expectedArrivalAt >= e.endsAt))) s.put('responses', `${eventId}:${r.personId}`, { ...r, expectedArrivalAt: null });
    // On auto-accepted events a withdrawn answer (`open`) means "attending", so a covering absence declines it as well.
    const unanswered = r => !r || (e.autoAccept === true && r.status === 'open');
    for (const absence of s.all('absences')) if (inAudience(s.get('members', absence.personId), e, s) && absence.from <= day(e.startsAt) && absence.to >= day(e.startsAt) && unanswered(s.get('responses', `${eventId}:${absence.personId}`))) s.put('responses', `${eventId}:${absence.personId}`, { eventId, personId: absence.personId, status: 'no', expectedArrivalAt: null, reason: absence.reason, absenceId: absence.id, updatedAt: now() });
    return e;
  }
  /**
   * Marks the "Du bist eingeplant" reminder (see push.mjs) as sent for the implicit attendees of those
   * auto-accepted events that start within its lead time. After a single-event announcement push (`kind`
   * is its push kind) only people who get that push are marked: it already says "Du bist eingeplant" and
   * offers the decline. Series pushes only carry their summary and mark nothing. Without `kind` (auto-accept switched on) everyone is marked, so the switch stays silent.
   */
  markPlannedReminders(events, kind = null) {
    const s = this.store, at = +this.clock(), absences = s.all('absences');
    for (const e of events) {
      const until = Date.parse(e.startsAt) - at;
      if (e.autoAccept !== true || e.locked || until <= 0 || until > plannedReminderLeadMs) continue;
      for (const personId of this.implicitIds(e, null, absences)) {
        if (kind && s.get('reminders', personId)?.[kind] === false) continue;
        s.put('reminderSent', `${e.id}:${e.startsAt}:${personId}:planned`, { at: now(), by: kind ? 'announce' : 'autoAccept' });
      }
    }
  }
  /**
   * Later, not yet ended occurrences of the series take over the fields changed from `old` to `e`.
   * Times move by the Europe/Berlin wall-clock delta (days and minutes), so DST switches keep the time.
   */
  seriesFollowers(old, e) {
    const s = this.store, at = +this.clock();
    const changed = seriesFields.filter(f => !sameValue(f, old[f], e[f]));
    const shift = (from, to) => {
      const x = berlinParts(Date.parse(from)), y = berlinParts(Date.parse(to));
      return { days: Math.round((Date.UTC(y.y, y.m, y.d) - Date.UTC(x.y, x.m, x.d)) / 86400000), minutes: y.h * 60 + y.mi - (x.h * 60 + x.mi) };
    };
    const move = (value, { days, minutes }) => { const p = berlinParts(Date.parse(value)); return new Date(fromBerlin({ ...p, d: p.d + days, h: 0, mi: p.h * 60 + p.mi + minutes })).toISOString(); };
    const start = shift(old.startsAt, e.startsAt), end = shift(old.endsAt, e.endsAt), retime = start.days || start.minutes || end.days || end.minutes;
    // Nothing to take over: the following occurrences keep their versions and nobody hears of a series change.
    if (!changed.length && !retime) return [];
    return s.all('events').filter(x => x.seriesId === old.seriesId && x.id !== e.id && !x.slotPoolId && Date.parse(x.startsAt) > Date.parse(old.startsAt) && Date.parse(x.endsAt) > at)
      .sort((x, y) => x.startsAt.localeCompare(y.startsAt)).map(before => {
        if (!retime) return this.takeOver(before, e, changed);
        const startsAt = move(before.startsAt, start);
        let endsAt = move(before.endsAt, end);
        if (endsAt <= startsAt) endsAt = new Date(Date.parse(startsAt) + Date.parse(e.endsAt) - Date.parse(e.startsAt)).toISOString();
        return this.takeOver(before, e, changed, { startsAt, endsAt });
      });
  }
  /** Saves occurrence `before` with the `changed` fields of `e` and the given times; returns both versions. */
  takeOver(before, e, changed, times = {}) {
    const next = { ...before, ...times, updatedBy: e.updatedBy ?? before.updatedBy ?? null, version: (before.version ?? 1) + 1 };
    for (const f of changed) next[f] = e[f];
    if (changed.includes('productionId')) next.sceneIds = [];
    return { before, after: this.storeEvent(next) };
  }
  /** Changes are pushed only for events in the near future (before or after the change), like the events badge. */
  nearChange(at) { const until = Date.parse(at) - +this.clock(); return until > 0 && until <= changePushWindowDays * 86400000; }
  pushSkipped(b, soon, relevant = true) { return b.push !== true ? null : !this.pushEnabled ? 'disabled' : !relevant ? 'unchanged' : soon ? null : 'far_future'; }
  /**
   * Email is opt-in, so invitees of upcoming events also hear of a cancellation by push (kind
   * `changes`), except who declined them and the person deleting. The event is gone: no deep link.
   */
  pushCancelled(a, events, title, body) {
    // Cancelled events (`event.cancel`) were announced already.
    const s = this.store, upcoming = events.filter(x => !x.cancelledAt && Date.parse(x.endsAt) > +this.clock());
    const recipients = [...new Set(upcoming.flatMap(x => this.audienceIds(x).filter(p => s.get('responses', `${x.id}:${p}`)?.status !== 'no')))].filter(p => p !== a.personId);
    if (recipients.length) this.enqueuePush({ title, body, data: {}, recipientPersonIds: recipients, pushKind: 'changes' });
  }
  /** Removes occurrences of a series with one cancellation email and one push, naming the next affected date. */
  cancelSeriesEvents(a, doomed) {
    const upcoming = doomed.filter(x => !x.cancelledAt && Date.parse(x.endsAt) > +this.clock());
    if (upcoming.length) {
      const first = upcoming[0];
      this.enqueueEmail({ data: { eventId: first.id }, roleIds: first.roleIds, personIds: first.personIds, productionIds: first.productionIds, cancelled: true, event: cancelledEvent(first), ...(upcoming.length > 1 ? { seriesCount: upcoming.length } : {}) });
      this.pushCancelled(a, upcoming, `${upcoming.length > 1 ? 'Termine' : 'Termin'} abgesagt: ${first.title}`, `${upcoming.length > 1 ? `${upcoming.length} Termine entfallen, ab ` : ''}${eventNotificationBody(first)}`);
    }
    for (const x of doomed) this.removeEvent(x.id);
  }
  /**
   * "Ganze Serie" (`series: 'all'`), edited from any occurrence `old`: every occurrence that has
   * not started yet takes over the fields changed from `old` to `e`, so individual edits of other
   * fields survive. Started occurrences, `old` included, stay as they are. A changed start or end
   * time applies on each occurrence's own day in Berlin wall-clock time; moving the date of a
   * whole series is not offered. A later `until` adds occurrences in the series rhythm (limits and
   * absence declines as at creation, one summary push or email); an earlier one ends the series
   * after that day, with the cancellation notices of "this and all following".
   */
  saveWholeSeries(a, b, old, e) {
    const s = this.store, at = +this.clock(), started = x => Date.parse(x.startsAt) <= at;
    const series = () => s.all('events').filter(x => x.seriesId === old.seriesId && !x.slotPoolId).sort((x, y) => x.startsAt.localeCompare(y.startsAt));
    if (berlinDay(e.startsAt) !== berlinDay(old.startsAt)) fail(400, 'Für die ganze Serie lässt sich nur die Uhrzeit ändern, nicht das Datum.');
    const until = b.until === undefined ? null : seriesUntil(b.until);
    const changed = seriesFields.filter(f => !sameValue(f, old[f], e[f])), retime = old.startsAt !== e.startsAt || old.endsAt !== e.endsAt;
    const updated = [];
    if (!started(old)) updated.push({ before: old, after: this.storeEvent(e) });
    if (changed.length || retime) for (const x of series().filter(x => x.id !== old.id && !started(x))) updated.push(this.takeOver(x, e, changed, seriesRetime(x, old, e)));
    updated.sort((x, y) => x.after.startsAt.localeCompare(y.after.startsAt));
    this.markPlannedReminders(updated.filter(x => switchedOn(x.before, x.after)).map(x => x.after));
    // One notice for all changed occurrences, only for a new time or place (see event.save).
    const soon = updated.some(x => this.nearChange(x.before.startsAt) || this.nearChange(x.after.startsAt)), relevant = updated.some(x => moved(x.before, x.after));
    const result = { id: e.id, ids: updated.map(x => x.after.id), added: [], removed: [], pushQueued: b.push === true && this.pushEnabled && soon && relevant, pushSkipped: this.pushSkipped(b, soon, relevant) };
    if (relevant) {
      const first = updated.find(x => moved(x.before, x.after)).after;
      const notice = { title: `Terminserie geändert: ${e.title}`, body: `Gilt für ${updated.length} ${updated.length > 1 ? 'Termine' : 'Termin'} ab ${eventNotificationBody(first)}`, data: { eventId: first.id }, roleIds: e.roleIds, personIds: e.personIds, productionIds: e.productionIds, change: true, soon, series: { id: old.seriesId, count: updated.length } };
      if (b.push === true) this.enqueuePush({ ...notice, announce: 'changed' });
      else this.enqueueEmail(notice);
    }
    if (until == null) return result;
    const all = series(), last = all.at(-1), lastDay = berlinDay(last.startsAt);
    if (until > lastDay) {
      const every = seriesRhythm(all), occurrences = seriesExtension(last, every, until, all.map(x => berlinDay(x.startsAt)), e);
      // New occurrences look like the form: its fields and times, on the rhythm's days.
      const template = { title: e.title, description: e.description, place: e.place, type: e.type, locked: e.locked, autoAccept: e.autoAccept, productionId: e.productionId, sceneIds: e.sceneIds, roleIds: e.roleIds, personIds: e.personIds, productionIds: e.productionIds, seriesId: old.seriesId, seriesRepeat: { every, until }, createdBy: a.personId, updatedBy: a.personId, version: 1 };
      const added = occurrences.map(o => this.storeEvent({ ...template, id: id(), ...o }));
      result.added = added.map(x => x.id);
      const notice = { title: `Terminserie verlängert: ${e.title}`, body: seriesSummary(occurrences, every), data: { eventId: added[0].id }, roleIds: e.roleIds, personIds: e.personIds, productionIds: e.productionIds, newEvent: true, extended: true, series: { id: old.seriesId, count: added.length, every, until } };
      // Like a new series: one summary push when asked for, else one email; no planned reminders are marked.
      if (b.push === true) this.enqueuePush({ ...notice, announce: 'new' });
      else this.enqueueEmail(notice);
      if (b.push === true) { result.pushQueued = this.pushEnabled; result.pushSkipped = this.pushEnabled ? null : 'disabled'; }
    } else if (until < lastDay) {
      if (until < berlinDay(old.startsAt)) fail(400, 'Das Serienende darf nicht vor diesem Termin liegen.');
      if (all.some(x => started(x) && berlinDay(x.startsAt) > until)) fail(400, 'Begonnene Termine bleiben erhalten. Bitte ein späteres Serienende wählen.');
      const doomed = all.filter(x => berlinDay(x.startsAt) > until);
      this.cancelSeriesEvents(a, doomed);
      result.removed = doomed.map(x => x.id);
      result.ids = result.ids.filter(x => !result.removed.includes(x));
    }
    return result;
  }
  /** Tells admins, holders of the events right and the production's directors when someone cancels within a day of the start; once per person and start time. */
  notifyLateDecline(e, personId) {
    const s = this.store, until = Date.parse(e.startsAt) - +this.clock();
    if (!this.pushEnabled || until <= 0 || until > lateDeclineWindowMs) return;
    const key = `${e.id}:${e.startsAt}:${personId}:lateDecline`;
    if (s.get('reminderSent', key)) return;
    const directors = list(s.get('productions', e.productionId)?.directorMemberIds).map(Number);
    const recipients = [...new Set([...s.accounts().filter(x => x.status === 'approved' && x.personId != null && can(x, 'events')).map(x => x.personId), ...directors])]
      .filter(x => x !== personId && s.get('reminders', x)?.lateDeclines !== false);
    if (!recipients.length) return;
    // Never the reason: it may be health information on a lock screen.
    this.enqueuePush({ title: `Kurzfristige Absage: ${e.title}`, body: `${s.get('members', personId)?.name ?? 'Jemand'} kommt nicht · ${eventNotificationBody(e)}`, data: { eventId: e.id }, recipientPersonIds: recipients, fixedText: true, email: false, pushKind: 'lateDeclines' });
    s.put('reminderSent', key, { at: now() });
  }
  forgetPollVotes(pollId) { this.store.db.prepare("DELETE FROM entities WHERE kind = 'pollVotes' AND json_extract(data, '$.pollId') = ?").run(pollId); }
  removeEvent(eventId) {
    const s = this.store;
    s.delete('events', eventId); s.delete('nudges', `event:${eventId}`);
    for (const kind of ['responses', 'checkins']) for (const item of s.all(kind).filter(x => x.eventId === eventId)) s.delete(kind, `${item.eventId}:${item.personId}`);
  }
  /**
   * Deletes a person with their personal data and every reference to them.
   * Anything addressed to them alone goes, too: emptied audiences would otherwise mean "everyone".
   * Anonymous poll votes stay without a person; named votes, comments, receipts and their feedback are removed.
   * Queued push/email jobs keep their recipient lists; delivery only reaches existing accounts.
   */
  forgetMember(personId) {
    const s = this.store, others = ids => list(ids).filter(x => Number(x) !== personId);
    const named = item => list(item.personIds).some(x => Number(x) === personId);
    const onlyThem = item => !list(item.roleIds).length && !list(item.productionIds).length && !others(item.personIds).length;
    const removeBookings = (pool, keep = () => false) => {
      for (const x of s.all('slotBookings').filter(x => x.poolId === pool.id && !keep(x))) {
        s.delete('slotBookings', `${pool.id}:${x.personId}`);
        const slot = pool.slots.find(slot => slot.id === x.slotId);
        if (slot) this.syncSlotEvent(pool, slot);
      }
    };
    for (const pool of s.all('slotPools')) {
      if (!named(pool)) { removeBookings(pool, x => x.personId !== personId); continue; }
      if (onlyThem(pool)) { removeBookings(pool); s.delete('slotPools', pool.id); s.delete('nudges', `slotPool:${pool.id}`); continue; }
      s.put('slotPools', pool.id, { ...pool, personIds: others(pool.personIds), version: pool.version + 1 });
      removeBookings(pool, x => x.personId !== personId);
    }
    for (const e of s.all('events').filter(named)) {
      if (onlyThem(e)) this.removeEvent(e.id);
      else s.put('events', e.id, { ...e, personIds: others(e.personIds), version: (e.version ?? 1) + 1, updatedAt: now() });
    }
    for (const p of s.all('polls').filter(named)) {
      if (onlyThem(p)) { this.forgetPollVotes(p.id); s.delete('polls', p.id); s.delete('nudges', `poll:${p.id}`); }
      else s.put('polls', p.id, { ...p, personIds: others(p.personIds), version: p.version + 1 });
    }
    for (const v of s.all('pollVotes').filter(v => v.personId === personId)) {
      s.delete('pollVotes', `${v.pollId}:${personId}`);
      const p = s.get('polls', v.pollId);
      // Anonymous results keep their counts; a named vote cannot exist without the name.
      if (p && p.anonymous !== false) s.put('pollVotes', `${v.pollId}:former-${id()}`, { pollId: v.pollId, personId: null, optionIds: ballotChoices(v) });
    }
    for (const m of s.all('messages')) {
      const author = m.authorId === personId;
      if (!author && !list(m.recipientPersonIds).includes(personId)) continue;
      const next = { ...m, recipientPersonIds: others(m.recipientPersonIds), ...(author ? { authorId: null, authorName: 'Ehemaliges Mitglied' } : {}) };
      if (m.audience === 'all' || !onlyThem({ ...next, personIds: next.recipientPersonIds })) { s.put('messages', m.id, next); continue; }
      for (const r of s.all('receipts').filter(r => r.messageId === m.id)) s.delete('receipts', `${r.messageId}:${r.personId}`);
      forgetFormSubmissions(s, submission => submission.messageId === m.id);
      forgetFormGenerations(s, marker => marker.messageId === m.id);
      s.delete('messages', m.id); s.delete('nudges', `message:${m.id}`);
    }
    for (const p of s.all('productions')) {
      const casting = Object.fromEntries(Object.entries(p.casting ?? {}).filter(([, x]) => Number(x) !== personId));
      const directorMemberIds = others(p.directorMemberIds), memberIds = others(p.memberIds);
      if (Object.keys(casting).length === Object.keys(p.casting ?? {}).length && directorMemberIds.length === list(p.directorMemberIds).length && memberIds.length === list(p.memberIds).length) continue;
      s.put('productions', p.id, { ...p, casting, directorMemberIds, memberIds, ...(p.memberFunctions ? { memberFunctions: teamFunctions(p.memberFunctions, memberIds) } : {}), version: (p.version ?? 1) + 1 });
    }
    for (const kind of ['responses', 'checkins']) for (const x of s.all(kind).filter(x => x.personId === personId)) s.delete(kind, `${x.eventId}:${personId}`);
    for (const r of s.all('receipts').filter(r => r.personId === personId)) s.delete('receipts', `${r.messageId}:${personId}`);
    for (const x of s.all('absences').filter(x => x.personId === personId)) s.delete('absences', x.id);
    for (const c of s.all('comments').filter(c => c.authorId === personId)) s.delete('comments', c.id);
    // Feedback is personal data of its author and goes with the person (deleting only the login keeps it).
    // Their answers in other people's tickets stay, without their name.
    forgetFeedbackPerson(s, personId);
    forgetFormSubmissions(s, submission => submission.personId === personId);
    forgetFormGenerations(s, marker => marker.personId === personId);
    s.delete('runnerScores', personId); s.delete('runnerRounds', personId); s.delete('runnerProgress', personId); s.delete('runnerMissions', personId);
    forgetMissionLog(s, personId);
    forgetMonthScores(s, personId);
    forgetGala(s, personId);
    forgetWeekly(s, personId);
    forgetNotices(s, personId);
    // Keep anonymous shared progress, remove the deleted member's personal set-goal records.
    for (const x of s.all('runnerPackContributions').filter(x => x.personId === personId)) s.delete('runnerPackContributions', `${x.releaseId}:${personId}`);
    forgetEventCrates(s, personId);
    forgetScriptAuthor(s, personId);
    // Reminder keys are `${eventId}:${startsAt}:${personId}:${kind}`; startsAt contains colons itself.
    for (const { id: key } of s.db.prepare("SELECT id FROM entities WHERE kind = 'reminderSent'").all()) if (key.split(':').at(-2) === String(personId)) s.delete('reminderSent', key);
    s.delete('reminders', personId);
    for (const { id: key, data } of s.db.prepare("SELECT id, data FROM entities WHERE kind = 'nudges'").all()) { const n = JSON.parse(data); if (n.by === personId) s.put('nudges', key, { ...n, by: null }); }
    // Who created or last changed an event or pool is cleared without a version bump, like the nudges' `by`.
    for (const kind of ['events', 'slotPools']) for (const x of s.all(kind).filter(x => x.createdBy === personId || x.updatedBy === personId)) {
      s.put(kind, x.id, { ...x, ...(x.createdBy === personId ? { createdBy: null } : {}), ...(x.updatedBy === personId ? { updatedBy: null } : {}) });
    }
    // An orphaned profile image is purged by the retention job (it also removes the file).
    for (const m of s.all('media').filter(m => m.ownerPersonId === personId)) s.put('media', m.id, { ...m, ownerPersonId: null });
    s.delete('members', personId);
    s.put('settings', 'lastPersonId', { id: Math.max(personId, s.get('settings', 'lastPersonId')?.id ?? 0) });
  }
  /** Recomputes and persists a linked account's materialized `role`/`permissions` from `member.roleIds`. */
  syncAccountFromMember(linked, member, { actorUid, notify = true, auditIndirect = false } = {}) {
    const s = this.store;
    const next = effectiveRightsFromRoleIds(s, member.roleIds);
    const beforePerms = list(linked.permissions);
    if (linked.role === next.role && samePermissionSet(beforePerms, next.permissions)) return false;
    const roleChanged = linked.role !== next.role;
    const permsChanged = !samePermissionSet(beforePerms, next.permissions);
    const at = now();
    const updated = {
      ...linked,
      role: next.role,
      permissions: next.permissions,
      ...(roleChanged ? { roleChangedBy: actorUid, roleChangedAt: at } : {}),
      ...(permsChanged ? { permissionsChangedBy: actorUid, permissionsChangedAt: at } : {}),
      version: (linked.version ?? 1) + 1,
    };
    s.saveAccount(updated);
    if (can(updated, 'author') !== can(linked, 'author')) authorChanged(s, linked.uid);
    if (auditIndirect) s.audit(actorUid, roleChanged ? 'account.role' : 'account.permissions', linked.uid);
    if (notify && updated.status === 'approved' && member.active !== false) {
      this.notifyRightsChange(linked, updated, member.id, actorUid);
    }
    return true;
  }
  /** Sends a push notification for a change of rights, never to the admin performing their own change. */
  notifyRightsChange(beforeAccount, afterAccount, personId, actorUid) {
    if (afterAccount.uid === actorUid) return;
    if (beforeAccount.role !== afterAccount.role) {
      if (afterAccount.role === 'admin') {
        const hadAuthor = can(beforeAccount, 'author'), nowAuthor = can(afterAccount, 'author');
        const body = !hadAuthor && nowAuthor
          ? 'Du kannst jetzt die Verwaltung der Theater-App nutzen und bist Autor.'
          : hadAuthor && !nowAuthor
            ? 'Du kannst jetzt die Verwaltung der Theater-App nutzen. Die Autor-Rolle wurde entzogen.'
            : 'Du kannst jetzt die Verwaltung der Theater-App nutzen.';
        this.enqueuePush({ title: 'Admin-Rechte erhalten', body, data: {}, recipientPersonIds: [personId] });
      } else {
        const shown = minimalDisplayPermissions(afterAccount.permissions);
        const suffix = shown.length ? ` mit ${shown.length === 1 ? 'dem Recht' : 'den Rechten'} ${permissionLabels(shown)}` : '';
        this.enqueuePush({ title: 'Admin-Rechte entzogen', body: `Dein Zugang gilt jetzt als Mitglied${suffix}.`, data: {}, recipientPersonIds: [personId] });
      }
      return;
    }
    const notice = permissionNotice(beforeAccount, afterAccount);
    if (notice) this.enqueuePush({ ...notice, data: {}, recipientPersonIds: [personId] });
  }
  enqueuePush(message) {
    // Event jobs are mirrored to email unless they opt out (`email: false`).
    if (message.data?.eventId && message.email !== false) this.enqueueEmail(message);
    if (!this.pushEnabled) return;
    const job = { id: id(), ...message, attempts: 0, status: 'pending', createdAt: now(), nextAttemptAt: now() };
    this.store.put('pushJobs', job.id, job);
  }
  enqueueEmail(message) {
    if (!this.emailEnabled) return;
    const eventVersion = this.store.get('events', message.data?.eventId)?.version;
    const job = { id: id(), ...message, ...(eventVersion !== undefined ? { eventVersion } : {}), attempts: 0, status: 'pending', createdAt: now(), nextAttemptAt: now() };
    this.store.put('emailJobs', job.id, job);
  }
}
