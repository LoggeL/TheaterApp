import { berlinDay, fromBerlin } from './event-series.mjs';

// Advent Calendar (`adventCalendar` + `adventSchedule` in server/src/wardrobe/catalog.json):
//
// - Each entry in `adventCalendar` corresponds to one Europe/Berlin calendar day starting at day 1
//   of `adventSchedule.year`-`adventSchedule.month` (default: 1..24 December 2026, 00:00 Berlin).
// - Before Day D (today < entry.date): the item is completely hidden from members (not in catalog,
//   assets return 404, not in crates, trades, purchases, or collection counts).
// - On Day D (today === entry.date): the item appears in the wardrobe for the first time (darkened
//   preview portrait while unowned, normal once earned). It is exclusively earnable on that day by
//   completing all three Tagesmissionen (replacing the Missionskiste). Never in crates, trades or
//   Gage purchases on Day D.
// - Missed on Days D+1..24 (today > entry.date && today < generalDate): stays visible in the
//   wardrobe (darkened if unowned) and locked until after the calendar ends (Dec 25 00:00 Berlin).
// - From generalDate onward (Dec 25 00:00 Berlin): the calendar Unique unlocks with all other
//   calendar skins. Only those other skins join the general Zufallskiste
//   (`random` + mission/ensemble/event/gala/weekly/gage-random) and the standard Gage economy
//   (direct buy for buyable rarities, Tauschvertrag & random crate for Gold), while staying
//   excluded from play-specific crates (`play:*`), play-unique requirements, and starter gifts.
// - The rules popup (`adventNotice`: `{ id, title, points, button? }`, the one place of its text):
//   handed out as a server notice (notices.mjs) from day 1 00:00 Berlin until generalDate,
//   once per person; never before day 1, so neither its text nor its id reaches anyone earlier.

const list = value => Array.isArray(value) ? value : [];
const two = n => String(n).padStart(2, '0');
const monthNames = Object.freeze(['', 'Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember']);

function berlinMidnightIso(year, month, day) {
  const utc = new Date(Date.UTC(year, month - 1, day));
  const y = utc.getUTCFullYear(), m = utc.getUTCMonth(), d = utc.getUTCDate();
  return {
    date: `${y}-${two(m + 1)}-${two(d)}`,
    startsAt: new Date(fromBerlin({ y, m, d, h: 0, mi: 0, s: 0, ms: 0 })).toISOString(),
  };
}

/**
 * Parses `adventCalendar` (and optional `adventSchedule: { year, month }`) from a catalog JSON.
 * Returns null when the catalog declares no `adventSchedule` (keeping synthetic test catalogs
 * without a dated calendar unaffected).
 */
export function parseAdventCalendar(data, rawIds, bad) {
  const schedule = data?.adventSchedule;
  if (schedule === undefined || schedule === null) return null;
  if (typeof schedule !== 'object' || Array.isArray(schedule)) bad('adventSchedule');
  const year = schedule.year, month = schedule.month ?? 12;
  if (!Number.isInteger(year) || year < 2020 || year > 2099) bad('adventSchedule.year');
  if (!Number.isInteger(month) || month < 1 || month > 12) bad('adventSchedule.month');
  const raw = list(data?.adventCalendar);
  if (!raw.length) bad('adventCalendar missing for adventSchedule');
  const seen = new Set();
  const entries = raw.map((entry, index) => {
    const id = entry?.item;
    if (typeof id !== 'string' || !id || !rawIds.has(id) || seen.has(id)) bad(`adventCalendar[${index}]`);
    seen.add(id);
    const day = index + 1;
    const { date, startsAt } = berlinMidnightIso(year, month, day);
    return { day, date, startsAt, item: id, title: typeof entry.title === 'string' && entry.title.trim() ? entry.title.trim() : null };
  });
  const general = berlinMidnightIso(year, month, entries.length + 1);
  const notice = parseAdventNotice(data?.adventNotice, bad);
  return {
    year, month, heading: `${monthNames[month]} ${year}`,
    entries,
    firstDate: entries[0].date,
    lastDate: entries.at(-1).date,
    generalDate: general.date,
    generalStartsAt: general.startsAt,
    byItem: new Map(entries.map(e => [e.item, e])),
    byDate: new Map(entries.map(e => [e.date, e])),
    itemIds: seen,
    firstStartsAt: entries[0].startsAt,
    notice,
  };
}

const noticeText = (v, max) => typeof v === 'string' && v.trim() !== '' && v.trim().length <= max;

/** The optional rules popup `adventNotice`; null without one. */
function parseAdventNotice(raw, bad) {
  if (raw === undefined || raw === null) return null;
  if (typeof raw !== 'object' || Array.isArray(raw)) bad('adventNotice');
  if (typeof raw.id !== 'string' || !/^[a-z0-9][a-z0-9-]{0,63}$/.test(raw.id)) bad('adventNotice.id');
  if (!noticeText(raw.title, 120)) bad('adventNotice.title');
  if (!Array.isArray(raw.points) || !raw.points.length || raw.points.length > 8 || raw.points.some(p => !noticeText(p, 400))) bad('adventNotice.points');
  if (raw.button !== undefined && !noticeText(raw.button, 40)) bad('adventNotice.button');
  return Object.freeze({
    id: raw.id, title: raw.title.trim(), points: Object.freeze(raw.points.map(p => p.trim())),
    ...(raw.button !== undefined ? { button: raw.button.trim() } : {}),
  });
}

/**
 * The rules popup of [calendar] as a server notice (`{ id, title, points, button?, startsAt,
 * endsAt }`) while it is due at instant [at]: from day 1 00:00 Berlin until the general release
 * (Dec 25 00:00 Berlin); null otherwise or without `adventNotice`.
 */
export function adventNotice(calendar, at) {
  const notice = calendar?.notice;
  if (!notice) return null;
  const now = +new Date(at);
  if (now < Date.parse(calendar.firstStartsAt) || now >= Date.parse(calendar.generalStartsAt)) return null;
  return { ...notice, points: [...notice.points], startsAt: calendar.firstStartsAt, endsAt: calendar.generalStartsAt };
}

/**
 * Cache-key phase of [calendar] at instant [at] (Date or ms): changes at exact Europe/Berlin
 * midnight on every calendar day and on the general release day.
 */
export function adventPhase(calendar, at) {
  if (!calendar) return '';
  const today = berlinDay(new Date(at).toISOString());
  if (today < calendar.firstDate) return 'pre';
  if (today >= calendar.generalDate) return 'post';
  return today;
}

/**
 * Visibility and exclusivity sets of [calendar] at instant [at] (Date):
 * - `hiddenIds`: calendar items whose day has not arrived yet (must not appear in catalog or files).
 * - `exclusiveIds`: revealed calendar items before `generalDate` (visible in wardrobe, never in
 *   crates, trades, or Gage purchases).
 * - `todayEntry`: the calendar entry for today (Berlin day), or null outside Dec 1..24.
 */
export function adventState(calendar, at) {
  const hiddenIds = new Set(), exclusiveIds = new Set();
  if (!calendar) return { today: null, hiddenIds, exclusiveIds, todayEntry: null, ended: false };
  const today = berlinDay(new Date(at).toISOString());
  const ended = today >= calendar.generalDate;
  for (const entry of calendar.entries) {
    if (today < entry.date) hiddenIds.add(entry.item);
    else if (!ended) exclusiveIds.add(entry.item);
  }
  return { today, hiddenIds, exclusiveIds, todayEntry: calendar.byDate.get(today) ?? null, ended };
}

/**
 * German UI lock hint (short card label + detail text) for a currently exclusive Advent item,
 * or null once the general release has started (or for non-calendar items).
 */
export function adventLockInfo(calendar, itemId, at) {
  const entry = calendar?.byItem.get(itemId);
  if (!entry) return null;
  const today = berlinDay(new Date(at).toISOString());
  if (today >= calendar.generalDate) return null;
  if (today === entry.date) {
    return {
      hint: 'Heute über Tagesmissionen',
      detail: 'Heute exklusiv über alle drei Tagesmissionen freischaltbar – nicht in Kisten, Tauschverträgen oder für Gage.',
    };
  }
  const generalDay = Number(calendar.generalDate.slice(8, 10));
  const generalMonth = monthNames[Number(calendar.generalDate.slice(5, 7))] ?? 'Dezember';
  return {
    hint: `Ab ${generalDay}.${two(Number(calendar.generalDate.slice(5, 7)))}. in der Zufallskiste`,
    detail: `Diesen Skin gab es an seinem Tag über die Tagesmissionen. Ab dem ${generalDay}. ${generalMonth} ist er über die Zufallskiste, Tauschverträge oder mit Gage erhältlich.`,
  };
}

/**
 * The active Advent calendar item awarded instead of a Missionskiste on Berlin [day] (`YYYY-MM-DD`),
 * or null if [day] is not a calendar day or the item is not active in the live catalog.
 */
export function adventDailyReward(t, day) {
  const c = t.runnerCatalog, calendar = c?.adventCalendar;
  const entry = calendar?.byDate.get(day);
  if (!entry) return null;
  const item = c.byId.get(entry.item);
  if (!item || item.default || item.reward || (item.unique && !item.unlock.allAdventCalendar)) return null;
  return { ...entry, item };
}

/** Readable German display title of an unlocked daily skin (e.g. "Elena als Johanna · Ritterin"). */
export function adventRewardDisplayName(item) {
  if (!item) return '';
  if (!item.role) return item.name;
  if (item.role.startsWith(item.name)) return item.role;
  return `${item.name} als ${item.role}`;
}

/**
 * Admin Skin-Viewer release metadata for a calendar skin (so admins see its scheduled Berlin
 * midnight date and live status without polluting `releases.json`).
 */
export function adventAdminRelease(calendar, itemId, isLive) {
  const entry = calendar?.byItem.get(itemId);
  if (!entry) return null;
  return {
    id: `advent-day-${two(entry.day)}`,
    name: `Adventskalender · Türchen ${entry.day}`,
    startsAt: entry.startsAt,
    active: isLive,
    ready: true,
    part: 'calendar',
  };
}

const dateParts = isoDate => {
  const month = Number(isoDate.slice(5, 7));
  const day = Number(isoDate.slice(8, 10));
  return {
    day,
    month,
    label: `${day}. ${monthNames[month] ?? ''}`.trim(),
    short: `${day}.${two(month)}.`,
  };
};

/**
 * Spoiler-safe, server-driven visual calendar payload for [personId] at instant [at]
 * (Europe/Berlin). Returns null before Day 1 00:00 Berlin or when the catalog declares no
 * `adventSchedule`, so pre-launch clients never see calendar copy, doors, or notices.
 *
 * All ownership checks derive strictly from [owned] (the player's real wardrobe ownership)
 * and the released catalog (`t.runnerCatalog`). Future locked doors never expose item IDs,
 * names, roles, descriptions, rarities, or asset links.
 */
export function stageCalendarView(t, personId, { owned = new Set(), at = t.clock(), missionsRec = null } = {}) {
  const c = t?.runnerCatalog, calendar = c?.adventCalendar;
  if (!calendar) return null;
  const nowDate = new Date(at);
  const today = berlinDay(nowDate.toISOString());
  if (today < calendar.firstDate) return null;

  const ended = today >= calendar.generalDate;
  const active = !ended;
  const visibleInMenu = active || today.slice(0, 7) === `${calendar.year}-${two(calendar.month)}`;
  const rawNotice = adventNotice(calendar, nowDate);
  const notice = rawNotice ? {
    id: rawNotice.id,
    title: rawNotice.title,
    points: [...rawNotice.points],
    ...(rawNotice.button !== undefined ? { button: rawNotice.button } : {}),
  } : null;
  const general = dateParts(calendar.generalDate);
  const missionsEnabled = t.missionRules !== null;

  let todayMissions = null;
  if (active && missionsEnabled) {
    const rec = missionsRec ?? (personId != null ? t.store?.get('runnerMissions', personId) : null);
    if (rec?.day === today && Array.isArray(rec.missions) && rec.missions.length) {
      const done = rec.missions.filter(m => m.done).length, total = rec.missions.length;
      todayMissions = { done, total, allDone: done >= total };
    } else {
      todayMissions = { done: 0, total: 3, allDone: false };
    }
  }

  const todayEarnedViaMissions = Boolean(todayMissions?.allDone);
  let openedCount = 0, collectedCount = 0, missedCount = 0;
  let todayDay = null, todayStatus = null, missedUnique = false;

  const doors = calendar.entries.map(entry => {
    const dp = dateParts(entry.date);
    const label = `Türchen ${entry.day}`;
    const base = {
      day: entry.day,
      date: entry.date,
      dateLabel: dp.label,
      opensAt: entry.startsAt,
      label,
    };

    if (today < entry.date) {
      return {
        ...base,
        status: 'future_locked',
        isToday: false,
        collected: false,
        statusLabel: 'Noch zu',
        hint: `Öffnet am ${dp.short}`,
        detailTitle: `${label} · ${dp.label}`,
        detailBody: `Dieses Türchen öffnet sich am ${dp.label} um 00:00 Uhr (Berliner Zeit). Bis dahin bleibt der Skin ein Geheimnis.`,
        canOpenMissions: false,
        canOpenFigure: false,
        canOpenRules: notice !== null,
      };
    }

    openedCount++;
    const isToday = entry.date === today;
    if (isToday) todayDay = entry.day;
    const item = c.byId.get(entry.item) ?? null;
    const isOwned = Boolean(item && owned?.has(entry.item));

    if (isOwned) {
      collectedCount++;
      const status = isToday ? 'today_collected' : 'collected';
      if (isToday) todayStatus = status;
      const playLine = [item.play, item.year].filter(v => v !== undefined && v !== null && v !== '').join(' · ');
      return {
        ...base,
        status,
        isToday,
        collected: true,
        statusLabel: isToday ? (todayEarnedViaMissions ? 'Heute geschafft' : 'Bereits im Besitz') : 'Gesammelt',
        hint: isToday ? (todayEarnedViaMissions ? 'Heute freigeschaltet' : 'Bereits in deiner Garderobe') : 'In deiner Garderobe',
        detailTitle: isToday ? `${label} · ${todayEarnedViaMissions ? 'Heute geschafft' : 'Bereits im Besitz'}` : `${label} · ${dp.label}`,
        detailBody: isToday
          ? (todayEarnedViaMissions
            ? 'Stark! Du hast heute alle drei Tagesmissionen geschafft – der Skin ist in deiner Garderobe.'
            : 'Du hast den Skin des heutigen Türchens bereits in deiner Garderobe.')
          : 'Dieser Skin ist in deiner Garderobe und wartet auf seinen Auftritt.',
        canOpenMissions: false,
        canOpenFigure: true,
        canOpenRules: false,
        itemId: item.id,
        itemName: item.name,
        ...(item.role ? { roleLine: item.role } : {}),
        ...(playLine ? { playLine } : {}),
        displayName: adventRewardDisplayName(item),
        rarity: item.rarity,
        ...(item.portrait ? { portrait: item.portrait } : {}),
        ...(item.thumb ? { thumb: item.thumb } : {}),
      };
    }

    if (isToday) {
      todayStatus = 'today_earnable';
      return {
        ...base,
        status: 'today_earnable',
        isToday: true,
        collected: false,
        statusLabel: 'Heute erspielbar',
        hint: 'Heute über Tagesmissionen',
        detailTitle: `${label} · Heute`,
        detailBody: 'Schaff heute alle drei Tagesmissionen, um diesen Skin freizuschalten – statt der Missionskiste. Nicht in Kisten, Tauschverträgen oder für Gage.',
        canOpenMissions: missionsEnabled,
        canOpenFigure: false,
        canOpenRules: notice !== null,
      };
    }

    missedCount++;
    if (item?.unlock?.allAdventCalendar) {
      missedUnique = true;
      return {
        ...base,
        status: 'missed', isToday: false, collected: false, statusLabel: 'Verpasst',
        hint: 'Alle anderen Türchen sammeln',
        detailTitle: `${label} · ${dp.label}`,
        detailBody: `Sammle die anderen ${item.unlock.items.length} Kalender-Skins. Dann bekommst du die Unique-Figur automatisch dazu.`,
        canOpenMissions: false, canOpenFigure: false, canOpenRules: false,
      };
    }
    if (!ended) {
      return {
        ...base,
        status: 'missed',
        isToday: false,
        collected: false,
        statusLabel: 'Verpasst',
        hint: `Ab ${general.short} in der Zufallskiste`,
        detailTitle: `${label} · ${dp.label}`,
        detailBody: `Diesen Skin gab es am ${dp.label} über die Tagesmissionen. Ab dem ${general.label} ist er über die Zufallskiste, Tauschverträge oder mit Gage erhältlich.`,
        canOpenMissions: false,
        canOpenFigure: false,
        canOpenRules: notice !== null,
      };
    }

    const rarity = item ? c.rarity.get(item.rarity) : null;
    const buyable = rarity ? (rarity.buyable !== false && (rarity.gage ?? 0) > 0) : true;
    return {
      ...base,
      status: 'missed',
      isToday: false,
      collected: false,
      statusLabel: 'Verpasst',
      hint: buyable ? 'Jetzt in Kiste oder mit Gage' : 'Jetzt in Kiste oder Tausch',
      detailTitle: `${label} · ${dp.label}`,
      detailBody: buyable
        ? `Diesen Skin gab es am ${dp.label} über die Tagesmissionen. Jetzt ist er über die Zufallskiste oder mit Gage erhältlich.`
        : `Diesen Skin gab es am ${dp.label} über die Tagesmissionen. Jetzt ist er über die Zufallskiste oder über einen Tauschvertrag erhältlich.`,
      canOpenMissions: false,
      canOpenFigure: Boolean(item),
      canOpenRules: false,
      ...(item ? { itemId: item.id } : {}),
    };
  });

  const totalDays = calendar.entries.length;
  const recap = missedUnique
    ? 'Fehlende Skins bekommst du aus Kisten, im Tausch oder mit Gage. Mit allen anderen Türchen schaltest du die Unique-Figur frei.'
    : 'Fehlende Skins sind jetzt über die Zufallskiste, Tauschverträge oder mit Gage erhältlich.';
  const todayPreOwned = todayStatus === 'today_collected' && !todayEarnedViaMissions;
  const entrySubtitle = active
    ? (todayStatus === 'today_collected'
      ? (todayEarnedViaMissions
        ? `Türchen ${todayDay} heute geschafft · ${collectedCount} von ${totalDays} gesammelt`
        : `Türchen ${todayDay} bereits im Besitz · ${collectedCount} von ${totalDays} gesammelt`)
      : todayMissions && todayMissions.done > 0
        ? `Türchen ${todayDay} · ${todayMissions.done} von ${todayMissions.total} Tagesmissionen geschafft`
        : `Türchen ${todayDay} heute über die Tagesmissionen erspielbar`)
    : `Beendet · ${collectedCount} von ${totalDays} Türchen gesammelt`;

  const todayMissionsSummary = active && todayMissions
    ? (todayEarnedViaMissions
      ? `Alle ${todayMissions.total} Tagesmissionen geschafft`
      : todayStatus === 'today_collected'
        ? `Heutiger Skin bereits in deiner Garderobe · ${todayMissions.done} von ${todayMissions.total} Tagesmissionen`
        : `${todayMissions.done} von ${todayMissions.total} Tagesmissionen heute geschafft`)
    : '';

  return {
    year: calendar.year,
    month: calendar.month,
    title: 'Adventskalender',
    eyebrow: `Bühnenlauf · ${calendar.heading}`,
    subtitle: active
      ? 'Jeden Tag ein neues Türchen über alle drei Tagesmissionen.'
      : (missedCount === 0
        ? `Der Adventskalender ${calendar.year} ist beendet – alle ${totalDays} Skins sind in deiner Garderobe.`
        : `Der Adventskalender ${calendar.year} ist beendet. ${recap}`),
    heading: calendar.heading,
    firstDate: calendar.firstDate,
    lastDate: calendar.lastDate,
    generalDate: calendar.generalDate,
    todayDate: today,
    todayDay,
    serverNow: nowDate.toISOString(),
    active,
    ended,
    visibleInMenu,
    totalDays,
    openedCount,
    collectedCount,
    missedCount,
    todayStatus,
    todayMissions,
    notice,
    copy: {
      doorPrefix: 'Türchen',
      progressSummary: `${collectedCount} von ${totalDays} Türchen gesammelt`,
      progressShort: `${collectedCount} / ${totalDays}`,
      todayBadge: 'HEUTE',
      statusCollected: 'Gesammelt',
      statusTodayCollected: todayPreOwned ? 'Bereits im Besitz' : 'Heute geschafft',
      statusTodayEarnable: 'Heute erspielbar',
      statusMissed: 'Verpasst',
      statusFutureLocked: 'Noch zu',
      entryTitle: 'Adventskalender',
      entrySubtitle,
      entryCta: 'Kalender öffnen',
      missionsCta: 'Zu den Tagesmissionen',
      figureDetailCta: 'Figur ansehen',
      rulesCta: 'Regeln ansehen',
      todayHint: 'Schaff heute alle drei Tagesmissionen, um das heutige Türchen freizuschalten.',
      todayCollectedHint: todayPreOwned
        ? 'Du hast den heutigen Skin bereits in deiner Garderobe.'
        : 'Alle drei Tagesmissionen geschafft – das heutige Türchen gehört dir!',
      todayMissionsSummary,
      missedDetail: active
        ? `Diesen Skin gab es an seinem Tag über die Tagesmissionen. Ab dem ${general.label} ist er über die Zufallskiste, Tauschverträge oder mit Gage erhältlich.`
        : recap,
      futureLockedTitle: 'Noch verschlossen',
      futureLockedDetail: 'Dieses Türchen öffnet sich erst an seinem Tag um 00:00 Uhr (Berliner Zeit). Bis dahin bleibt der Skin geheim.',
      endedBanner: missedCount === 0
        ? `Der Adventskalender ${calendar.year} ist beendet – alle ${totalDays} Skins sind in deiner Garderobe.`
        : `Der Adventskalender ${calendar.year} ist beendet. ${recap}`,
    },
    doors,
  };
}

/** Optional `stageCalendar` field for wardrobe and missions payloads; empty before Day 1. */
export function stageCalendarFields(t, personId, options = {}) {
  const stageCalendar = stageCalendarView(t, personId, options);
  return stageCalendar ? { stageCalendar } : {};
}
