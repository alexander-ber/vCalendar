import { nakshatraInfo, tithiInfo } from "./astronomy-adapter.js?v=20260701-1";
import { zonedDateToUtc } from "./date-utils.js?v=20260528-8";

function tithiShortName(fullName) {
  if (fullName === "Purnima" || fullName === "Amavasya") return fullName;
  return fullName.replace("Gaura ", "").replace("Krishna ", "");
}

function tithiAtRuleTime(day, event, timezone) {
  if (event.timing_rule === "sunrise_based") return day.lunar.tithi_at_sunrise;
  const [year, month, date] = day.date.split("-").map(Number);
  if (event.timing_rule === "noon_based") return tithiInfo(zonedDateToUtc(year, month, date, 12, 0, 0, timezone));
  if (event.timing_rule === "midnight_based") return tithiInfo(zonedDateToUtc(year, month, date, 0, 0, 0, timezone));
  return day.lunar.tithi_at_sunrise;
}

function tithiMatches(info, event) {
  return info.paksha === event.paksha && tithiShortName(info.name) === event.tithi;
}

const TITHI_SHORT_NUMBERS = {
  Pratipat: 1,
  Dvitiya: 2,
  Tritiya: 3,
  Chaturthi: 4,
  Panchami: 5,
  Shashthi: 6,
  Saptami: 7,
  Ashtami: 8,
  Navami: 9,
  Dashami: 10,
  Ekadashi: 11,
  Dvadashi: 12,
  Trayodashi: 13,
  Chaturdashi: 14,
  Purnima: 15,
  Amavasya: 30
};

function targetTithiNumber(event) {
  if (event.tithi === "Purnima") return 15;
  if (event.tithi === "Amavasya") return 30;
  const base = TITHI_SHORT_NUMBERS[event.tithi];
  if (!base) return null;
  return event.paksha === "Krishna" ? base + 15 : base;
}

function previousTithiNumber(number) {
  return number === 1 ? 30 : number - 1;
}

function nextTithiNumber(number) {
  return number === 30 ? 1 : number + 1;
}

function isPreviousOrEarlierInPaksha(previous, target) {
  if (target === 1) return previous === 30;
  if (target === 16) return previous === 15;
  if (target > 1 && target <= 15) return previous >= 1 && previous < target;
  return previous >= 16 && previous < target;
}

function masaMatches(day, event) {
  if (event.gaudiya_masa) return day.masa.normal_masa_name === event.gaudiya_masa;
  return day.lunar.masa === event.masa;
}

function tithiNumber(day) {
  return day.lunar.tithi_at_sunrise.number;
}

function containsTithiBetween(start, end, targetNumber) {
  const step = 30 * 60 * 1000;
  let cursor = new Date(start);
  while (cursor <= end) {
    if (tithiInfo(cursor).number === targetNumber) return true;
    cursor = new Date(cursor.getTime() + step);
  }
  return false;
}

function midnightNakshatraNumber(day, timezone) {
  const [year, month, date] = day.date.split("-").map(Number);
  return nakshatraInfo(zonedDateToUtc(year, month, date, 0, 0, 0, timezone)).number;
}

function selectJanmashtamiDoubleAstami(day1, day2, timezone) {
  const day1MidnightRohini = midnightNakshatraNumber(day1, timezone) === 4;
  const day2MidnightRohini = midnightNakshatraNumber(day2, timezone) === 4;
  if (day1MidnightRohini && !day2MidnightRohini) return day1;
  if (!day1MidnightRohini && day2MidnightRohini) return day2;

  const day1Rohini = day1.lunar.nakshatra_at_sunrise.number === 4;
  const day2Rohini = day2.lunar.nakshatra_at_sunrise.number === 4;
  if (day1Rohini && !day2Rohini) return day1;
  if (!day1Rohini && day2Rohini) return day2;

  return day1;
}

function matchJanmashtami(day, event, timezone, previousDay, nextDay) {
  if (!masaMatches(day, event) || day.lunar.masa_type === "adhika") return false;
  const previous = previousDay ? tithiNumber(previousDay) : null;
  const today = tithiNumber(day);
  const tomorrow = nextDay ? tithiNumber(nextDay) : null;
  const saptami = 22;
  const astami = 23;
  const navami = 24;

  if (today === astami && tomorrow === astami && nextDay) {
    return selectJanmashtamiDoubleAstami(day, nextDay, timezone).date === day.date;
  }
  if (previous === astami && today === astami && previousDay) {
    return selectJanmashtamiDoubleAstami(previousDay, day, timezone).date === day.date;
  }

  if (today === astami) return true;
  if (previous === saptami && today === navami) return true;

  return false;
}

function matchGovardhanaPuja(day, event, previousDay, nextDay) {
  if (!masaMatches(day, event) || day.lunar.paksha !== "Gaura" || day.lunar.masa_type === "adhika") return false;
  const previous = previousDay ? tithiNumber(previousDay) : null;
  const today = tithiNumber(day);
  const tomorrow = nextDay ? tithiNumber(nextDay) : null;
  const pratipat = 1;
  const dvitiya = 2;
  const amavasya = 30;

  if (previous === pratipat && today === pratipat) return true;
  if (today === pratipat && tomorrow === pratipat && nextDay) return false;
  if (today === pratipat) return true;
  return previous === amavasya && today === dvitiya;
}

function matchGauraPurnima(day, event, previousDay) {
  if (!previousDay || day.lunar.masa_type === "adhika") return false;
  const previous = tithiNumber(previousDay);
  const today = tithiNumber(day);
  const previousInGovinda = previousDay.masa.normal_masa_name === "Govinda" || previousDay.lunar.masa === event.masa;
  const todayInGovinda = day.masa.normal_masa_name === "Govinda" || day.lunar.masa === event.masa;
  const todayInVishnu = day.masa.normal_masa_name === "Vishnu";
  if (previous < 15 && today === 15 && todayInGovinda) return true;
  if (previous < 15 && today === 16 && previousInGovinda && todayInVishnu) return true;
  if (previous === 15 && today === 15 && previousInGovinda) return false;
  return false;
}

function tomorrowHasEkadashiFast(nextDay, ekadashiByDate) {
  if (!nextDay || !ekadashiByDate) return false;
  return Boolean((ekadashiByDate.get(nextDay.date) || []).some((event) => event.type === "ekadashi" && event.fast_date === nextDay.date));
}

function matchRamaNavami(day, event, previousDay, nextDay, ekadashiByDate) {
  if (!previousDay || !nextDay || !masaMatches(day, event) || day.lunar.paksha !== "Gaura" || day.lunar.masa_type === "adhika") return false;
  const previous = tithiNumber(previousDay);
  const today = tithiNumber(day);
  const tomorrow = nextDay ? tithiNumber(nextDay) : null;
  if (today === 9 && previous !== 9) return true;

  const hasNavami = containsTithiBetween(day.astronomy.sunrise, nextDay.astronomy.sunrise, 9);
  const hasDashami = containsTithiBetween(day.astronomy.sunrise, nextDay.astronomy.sunrise, 10);
  const nextHasEkadashiFast = tomorrowHasEkadashiFast(nextDay, ekadashiByDate);
  if (today === 8 && hasNavami && hasDashami && tomorrow === 11 && nextHasEkadashiFast) return true;

  return false;
}

function matchRathaYatra(day, event, previousDay) {
  if (!previousDay || !masaMatches(day, event) || day.lunar.paksha !== "Gaura" || day.lunar.masa_type === "adhika") return false;
  const previous = tithiNumber(previousDay);
  const today = tithiNumber(day);
  if (previous < 2 && today === 2) return true;
  if (previous === 1 && today === 3) return true;
  if (previous === 2 && today === 2) return false;
  return false;
}

function isRathaYatraEvent(event) {
  return event.id === "ratha_yatra" || event.id.includes("ratha_yatra") || event.id.includes("ратха_ятра") || /ratha yatra/i.test(event.name || "");
}

function matchSpecialEvent(day, event, timezone, nextDay, previousDay, ekadashiByDate) {
  if (event.id === "janmashtami") return matchJanmashtami(day, event, timezone, previousDay, nextDay);
  if (event.id === "gaura_purnima") return matchGauraPurnima(day, event, previousDay);
  if (event.id === "rama_navami") return matchRamaNavami(day, event, previousDay, nextDay, ekadashiByDate);
  if (event.id.includes("govardhana") || event.id.includes("говардхана")) return matchGovardhanaPuja(day, event, previousDay, nextDay);
  if (isRathaYatraEvent(event)) return matchRathaYatra(day, event, previousDay);
  return null;
}

// Returns why the event matches today (a reason code), NO_MATCH when the
// table decided against today, or null when the table doesn't apply.
const NO_MATCH = "-";

function matchGenericGcalTithiEvent(day, event, nextDay, previousDay) {
  if (event.timing_rule && event.timing_rule !== "sunrise_based") return null;
  if (!nextDay || !previousDay) return null;
  const target = targetTithiNumber(event);
  if (!target) return null;

  const previous = previousDay.lunar.tithi_at_sunrise.number;
  const today = day.lunar.tithi_at_sunrise.number;
  const tomorrow = nextDay.lunar.tithi_at_sunrise.number;
  const beforeTarget = previousTithiNumber(target);
  const afterTarget = nextTithiNumber(target);

  if (today === target && previous !== target) return tomorrow === target ? "vriddhi_first" : "sunrise";
  if (today === target && tomorrow === target) return "vriddhi_first";
  if (previous === beforeTarget && today === afterTarget) return "ksaya_next_day";
  // A ksaya target normally moves to the next day (line above), but when
  // that next day already belongs to the following masa (e.g. a ksaya
  // Purnima closing a Gaudiya month) the masa check rejects it there and the
  // event would vanish. Keep it on the day the tithi begins instead - the
  // way Sri Chaitanya Saraswat Math's calendar lists such days.
  if (today === beforeTarget && tomorrow === afterTarget && !masaMatches(nextDay, event)) return "ksaya_masa_boundary";
  if (isPreviousOrEarlierInPaksha(previous, target) && today === target && tomorrow === afterTarget) return "sunrise";
  return NO_MATCH;
}

// Why `event` lands on `day`: "special" (bespoke festival procedure),
// "sunrise", "vriddhi_first", "ksaya_next_day", "ksaya_masa_boundary",
// "noon_based"/"midnight_based" (tithi at that rule time), or null when the
// event does not match this day. The single source for both matching and
// the calculation-details explanation shown in the UI.
export function eventMatchReason(day, event, timezone, nextDay = null, previousDay = null, ekadashiByDate = null) {
  if (event.disabled) return null;
  if (event.anchor_event_id) return null;
  if (event.source_status === "needs_exact_lunar_rule") return null;
  if (!event.masa && !event.gaudiya_masa) return null;
  if (!event.paksha || !event.tithi) return null;
  const special = matchSpecialEvent(day, event, timezone, nextDay, previousDay, ekadashiByDate);
  if (special !== null) return special ? "special" : null;
  if (!masaMatches(day, event)) return null;
  if (day.lunar.masa_type === "adhika" && !event.allow_in_adhika) return null;
  const genericGcal = matchGenericGcalTithiEvent(day, event, nextDay, previousDay);
  if (genericGcal !== null) return genericGcal === NO_MATCH ? null : genericGcal;
  const ruleTithi = tithiAtRuleTime(day, event, timezone);
  if (!tithiMatches(ruleTithi, event)) return null;
  return event.timing_rule === "noon_based" || event.timing_rule === "midnight_based" ? event.timing_rule : "sunrise";
}

export function matchEventsWithReasonsForDay(day, events, timezone, nextDay = null, previousDay = null, ekadashiByDate = null) {
  const matches = [];
  for (const event of events) {
    const reason = eventMatchReason(day, event, timezone, nextDay, previousDay, ekadashiByDate);
    if (reason) matches.push({ event, reason });
  }
  return matches;
}

export function matchEventsForDay(day, events, timezone, nextDay = null, previousDay = null, ekadashiByDate = null) {
  return matchEventsWithReasonsForDay(day, events, timezone, nextDay, previousDay, ekadashiByDate).map((match) => match.event);
}

export { targetTithiNumber, tithiAtRuleTime };
