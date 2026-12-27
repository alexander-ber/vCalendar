import { dayAstronomy, nakshatraInfo, tithiInfo, yogaInfo } from "./astronomy-adapter.js?v=20260701-1";
import {
  addDaysToLocalDate,
  daysInMonth,
  formatDateTime,
  formatTime,
  monthLabel,
  partsInTimeZone,
  toIsoDate,
  weekdayOfIsoDate,
  zonedDateToUtc
} from "./date-utils.js?v=20260528-8";
import { masaForDate } from "./masa-engine.js?v=20260704-1";
import { buildEkadashiEvents } from "./ekadashi-engine.js?v=20261119-1";
import { matchEventsWithReasonsForDay, targetTithiNumber, tithiAtRuleTime } from "./event-matcher.js?v=20261227-2";
import { computeSimpleTithiParana } from "./parana-engine.js?v=20261119-1";
import { calculateAmritaMahendra } from "./amrita-mahendra-engine.js?v=20260704-1";
import { amritaMahendraTemplateForDay } from "./amrita-mahendra-data.js?v=20260711-1";

function buildDay(isoDate, location, rules) {
  const astronomy = dayAstronomy(isoDate, location, rules);
  const sunriseTithi = tithiInfo(astronomy.sunrise);
  const arunodayaTithi = tithiInfo(astronomy.arunodaya);
  const sunriseNakshatra = nakshatraInfo(astronomy.sunrise);
  const sunriseYoga = yogaInfo(astronomy.sunrise);
  const currentTithiBoundary = findTithiStartBefore(astronomy.sunrise, sunriseTithi.number);
  const nextTithiBoundary = findTithiEndAfter(astronomy.sunrise, sunriseTithi.number);
  const masa = masaForDate(astronomy.sunrise);
  return {
    date: isoDate,
    location,
    astronomy,
    masa,
    lunar: {
      masa: masa.name,
      masa_display: masa.display_name,
      masa_type: masa.type,
      bengali_solar_month: masa.bengali_solar_month,
      is_purushottama: masa.is_purushottama,
      paksha: sunriseTithi.paksha,
      tithi_at_sunrise: sunriseTithi,
      tithi_at_arunodaya: arunodayaTithi,
      tithi_angle_at_sunrise: sunriseTithi.angle,
      nakshatra_at_sunrise: sunriseNakshatra,
      yoga_at_sunrise: sunriseYoga,
      current_tithi_boundary: currentTithiBoundary,
      next_tithi_boundary: nextTithiBoundary
    },
    events: [],
    diagnostics: {
      rules_version: rules.rules_version,
      engine_version: "browser-astronomy-engine-ephemeris",
      calculation_note:
        "Runtime astronomy uses local browser calculations with Astronomy Engine apparent geocentric Moon/Sun positions. External Panchang data is not used as runtime source."
    }
  };
}

export function periodMarkerForDate(isoDate, location, rules) {
  const astronomy = dayAstronomy(isoDate, location, rules);
  const sunriseTithi = tithiInfo(astronomy.sunrise);
  const masa = masaForDate(astronomy.sunrise);
  return {
    date: isoDate,
    location,
    masa,
    lunar: {
      masa: masa.name,
      masa_display: masa.display_name,
      masa_type: masa.type,
      is_purushottama: masa.is_purushottama,
      paksha: sunriseTithi.paksha,
      tithi_at_sunrise: sunriseTithi,
      tithi_angle_at_sunrise: sunriseTithi.angle
    }
  };
}

function weekStartForLocation(location) {
  return location.week_start ?? 1;
}

function findTithiStartBefore(start, tithiNumber) {
  let right = new Date(start);
  let left = new Date(right.getTime() - 60 * 60 * 1000);
  const min = start.getTime() - 48 * 60 * 60 * 1000;
  while (left.getTime() >= min) {
    if (tithiInfo(left).number !== tithiNumber && tithiInfo(right).number === tithiNumber) {
      for (let i = 0; i < 42; i += 1) {
        const mid = new Date((left.getTime() + right.getTime()) / 2);
        if (tithiInfo(mid).number === tithiNumber) right = mid;
        else left = mid;
      }
      return right;
    }
    right = left;
    left = new Date(left.getTime() - 60 * 60 * 1000);
  }
  return null;
}

function findTithiEndAfter(start, tithiNumber) {
  let left = new Date(start);
  let right = new Date(left.getTime() + 60 * 60 * 1000);
  const max = start.getTime() + 48 * 60 * 60 * 1000;
  while (right.getTime() <= max) {
    if (tithiInfo(left).number === tithiNumber && tithiInfo(right).number !== tithiNumber) {
      for (let i = 0; i < 42; i += 1) {
        const mid = new Date((left.getTime() + right.getTime()) / 2);
        if (tithiInfo(mid).number === tithiNumber) left = mid;
        else right = mid;
      }
      return right;
    }
    left = right;
    right = new Date(right.getTime() + 60 * 60 * 1000);
  }
  return null;
}

function tithiDistance(previousNumber, currentNumber) {
  return (currentNumber - previousNumber + 30) % 30;
}

function missingTithisBetween(previousNumber, currentNumber) {
  const distance = tithiDistance(previousNumber, currentNumber);
  if (distance <= 1) return [];
  const missing = [];
  let number = previousNumber;
  for (let i = 1; i < distance; i += 1) {
    number = number === 30 ? 1 : number + 1;
    missing.push(number);
  }
  return missing;
}

function findTithiIntervalBetween(start, end, targetNumber) {
  const step = 30 * 60 * 1000;
  let cursor = new Date(start);
  let insideStart = null;
  while (cursor <= end) {
    const current = tithiInfo(cursor);
    if (current.number === targetNumber && !insideStart) insideStart = new Date(cursor);
    if (insideStart && current.number !== targetNumber) return { start: insideStart, end: new Date(cursor) };
    cursor = new Date(cursor.getTime() + step);
  }
  return insideStart ? { start: insideStart, end } : null;
}

function annotateTithiStatuses(days) {
  for (let i = 1; i < days.length; i += 1) {
    const previous = days[i - 1];
    const current = days[i];
    const previousNumber = previous.lunar.tithi_at_sunrise.number;
    const currentNumber = current.lunar.tithi_at_sunrise.number;
    const missing = missingTithisBetween(previousNumber, currentNumber);
    const vriddhi = previousNumber === currentNumber;
    const ksaya = missing.length > 0;
    current.lunar.tithi_status = {
      type: vriddhi ? "vriddhi_second_day" : ksaya ? "ksaya" : "normal",
      is_vriddhi_second_day: vriddhi,
      is_ksaya: ksaya,
      missing_tithi_numbers: missing,
      missing_tithi_intervals: missing
        .map((number) => {
          const interval = findTithiIntervalBetween(previous.astronomy.sunrise, current.astronomy.sunrise, number);
          return interval ? { number, start: interval.start, end: interval.end } : { number, start: null, end: null };
        })
        .filter(Boolean)
    };
  }
  if (days[0]) {
    days[0].lunar.tithi_status = {
      type: "unknown",
      is_vriddhi_second_day: false,
      is_ksaya: false,
      missing_tithi_numbers: [],
      missing_tithi_intervals: []
    };
  }
}

function annotateAmritaMahendraBoundaries(days) {
  for (let i = 0; i < days.length - 1; i += 1) {
    const current = days[i];
    const next = days[i + 1];
    current.jyotish = {
      ...(current.jyotish || {}),
      amrita_mahendra: calculateAmritaMahendra(
        current.astronomy.sunrise,
        current.astronomy.sunset,
        next.astronomy.sunrise,
        amritaMahendraTemplateForDay(current)
      )
    };
  }
  if (days.at(-1)) {
    days.at(-1).jyotish = {
      ...(days.at(-1).jyotish || {}),
      amrita_mahendra: null
    };
  }
}

function addPurushottamaBoundaryEvents(days) {
  for (let i = 0; i < days.length; i += 1) {
    const previous = days[i - 1];
    const current = days[i];
    const next = days[i + 1];
    if (current.lunar.masa_type === "adhika" && previous?.lunar.masa_type !== "adhika") {
      current.events.push({
        id: `purushottama_start_${current.date}`,
        name: "Start of Purushottama Masa",
        type: "purushottama_boundary",
        category: "masa",
        description: "Purushottama Masa begins according to the local sunrise-based calendar display.",
        i18n: {
          ru: {
            name: "Начало Пурушоттама",
            description: "Пурушоттама маса начинается по локальному календарному дню на восходе."
          }
        }
      });
    }
    if (current.lunar.masa_type === "adhika" && next?.lunar.masa_type !== "adhika") {
      current.events.push({
        id: `purushottama_end_${current.date}`,
        name: "End of Purushottama Masa",
        type: "purushottama_boundary",
        category: "masa",
        description: "Purushottama Masa ends after this local calendar day.",
        i18n: {
          ru: {
            name: "Окончание Пурушоттама",
            description: "Пурушоттама маса заканчивается после этого локального календарного дня."
          }
        }
      });
    }
  }
}

const RASHI_NAMES = [
  "Mesha",
  "Vrishabha",
  "Mithuna",
  "Karka",
  "Simha",
  "Kanya",
  "Tula",
  "Vrischika",
  "Dhanus",
  "Makara",
  "Kumbha",
  "Mina"
];

function sankrantiDisplayDate(sankranti, timezone, mode = "noon") {
  const date = toIsoDate(sankranti.at, timezone);
  const parts = partsInTimeZone(sankranti.at, timezone);
  const boundaryHour = mode === "midnight" ? 0 : mode === "sunrise" ? 6 : mode === "sunset" ? 18 : 12;
  const boundary = zonedDateToUtc(parts.year, parts.month, parts.day, boundaryHour, 0, 0, timezone);
  return sankranti.at <= boundary ? date : addDaysToLocalDate(date, 1);
}

function sankrantiEvent(sankranti, date, timezone) {
  const rashi = RASHI_NAMES[sankranti.to] || `Rashi ${sankranti.to + 1}`;
  return {
    id: `sankranti_${rashi.toLowerCase()}_${date}`,
    name: `${rashi} Sankranti`,
    type: "sankranti",
    category: "sankranti",
    description: `${rashi} Sankranti occurs at ${formatDateTime(sankranti.at, timezone)}. Display date uses GCAL noon-to-noon default.`,
    i18n: {
      ru: {
        name: `${rashi} санкранти`,
        description: `${rashi} санкранти наступает ${formatDateTime(sankranti.at, timezone)}. Дата показа рассчитана по GCAL-режиму noon-to-noon.`
      }
    }
  };
}

function sankrantiDependentEvent(kind, date) {
  const eventMap = {
    ganga_sagara: {
      name: "Ganga Sagara Mela",
      ruName: "Ганга Сагара Мела",
      description: "Observed on Makara Sankranti."
    },
    tulasi_begin: {
      name: "Tulasi Jala Dan begins",
      ruName: "Начало Туласи Джала Дан",
      description: "Begins on Mesha Sankranti."
    },
    tulasi_end: {
      name: "Tulasi Jala Dan ends",
      ruName: "Окончание Туласи Джала Дан",
      description: "Ends one day before Vrishabha Sankranti."
    }
  };
  const item = eventMap[kind];
  return {
    id: `sankranti_dependent_${kind}_${date}`,
    name: item.name,
    type: "sankranti_dependent",
    category: "sankranti",
    description: item.description,
    i18n: {
      ru: {
        name: item.ruName,
        description: item.description
      }
    }
  };
}

function addEventOnce(day, event) {
  if (!day || day.events.some((existing) => existing.id === event.id)) return;
  day.events.push(event);
}

function cloneAnchoredEvent(event, anchorDay, anchorEvent) {
  return {
    ...event,
    calculated_from_event_id: event.anchor_event_id,
    anchor_date: anchorDay.date,
    match: {
      reason: "anchor",
      anchor_date: anchorDay.date,
      anchor_event: { id: anchorEvent.id, name: anchorEvent.name, i18n: anchorEvent.i18n },
      offset_days: Number(event.observance_offset_days || 0)
    }
  };
}

// Interval of the event's target tithi around `day`: the one standing at
// this sunrise, or (ksaya cases) the one falling between the neighbouring
// sunrises. Display-only diagnostics for the calculation-details panel.
function targetTithiIntervalNear(day, previousDay, nextDay, target) {
  let reference = day.lunar.tithi_at_sunrise.number === target ? day.astronomy.sunrise : null;
  if (!reference) {
    const from = (previousDay || day).astronomy.sunrise;
    const to = (nextDay || day).astronomy.sunrise;
    reference = findTithiIntervalBetween(from, to, target)?.start || null;
  }
  if (!reference) return null;
  return { start: findTithiStartBefore(reference, target), end: findTithiEndAfter(reference, target) };
}

function matchTraceDay(day) {
  return {
    date: day.date,
    sunrise: day.astronomy.sunrise,
    tithi: day.lunar.tithi_at_sunrise.name,
    tithi_number: day.lunar.tithi_at_sunrise.number,
    masa: day.masa.normal_masa_name
  };
}

// Why a rule-matched event sits on its day - attached to a per-day copy so
// the shared EVENTS records are never mutated.
function withMatchTrace(event, reason, day, previousDay, nextDay, timezone) {
  const target = targetTithiNumber(event);
  const interval = target ? targetTithiIntervalNear(day, previousDay, nextDay, target) : null;
  const ruleTime = reason === "noon_based" || reason === "midnight_based" ? tithiAtRuleTime(day, event, timezone) : null;
  return {
    ...event,
    match: {
      reason,
      matched_date: day.date,
      offset_days: Number(event.observance_offset_days || 0),
      target_tithi_number: target,
      tithi_start: interval?.start || null,
      tithi_end: interval?.end || null,
      rule_time_tithi: ruleTime?.name || null,
      days: [previousDay, day, nextDay].filter(Boolean).map(matchTraceDay)
    }
  };
}

function addAnchorDependentEvents(days, events) {
  const byDate = new Map(days.map((day) => [day.date, day]));
  const dependentEvents = events.filter((event) => !event.disabled && event.anchor_event_id);
  if (!dependentEvents.length) return;

  for (const anchorDay of days) {
    for (const anchorEvent of anchorDay.events) {
      for (const dependent of dependentEvents) {
        if (dependent.anchor_event_id !== anchorEvent.id) continue;
        const offset = Number(dependent.observance_offset_days || 0);
        const targetDay = byDate.get(addDaysToLocalDate(anchorDay.date, offset));
        addEventOnce(targetDay, cloneAnchoredEvent(dependent, anchorDay, anchorEvent));
      }
    }
  }
}

// Pure tithi-at-sunrise ranges (Ekadashi..Purnima) assume every tithi in
// that span touches a sunrise, which isn't true when Dvadashi is kshaya and
// the Ekadashi fast is shifted a day earlier (see js/ekadashi-engine.js's
// "trisprsa_after_dashami_sunrise" case) - that collapsed Bhishma Panchaka
// to 4 days instead of 5. Anchor to the actual matched Ekadashi fast event
// instead, then mark that day plus the next 4 calendar days, matching how
// Sri Chaitanya Saraswat Math's own calendar lists it (one date per tithi,
// regardless of sunrise contact).
function isBhishmaPanchakaFastDay(day) {
  return (
    day.masa.normal_masa_name === "Damodara" &&
    day.lunar.paksha === "Gaura" &&
    day.events.some((event) => event.type === "ekadashi")
  );
}

function hasBhishmaPanchakaEvent(day) {
  return day.events.some((event) => {
    const haystack = [event.id, event.name, event.subject, event.i18n?.en?.name, event.i18n?.ru?.name].filter(Boolean).join(" ");
    return /bhishma|bkhishma|бхишма/i.test(haystack);
  });
}

function bhishmaPanchakaActiveEvent(day) {
  return {
    id: `bhishma_panchaka_active_${day.date}`,
    name: "Bhishma Panchaka",
    type: "festival",
    category: "festival",
    description: "Bhishma Panchaka is active: the five-day observance from Damodara/Kartika Gaura Ekadashi through Damodara Purnima.",
    i18n: {
      en: {
        name: "Bhishma Panchaka",
        description: "Bhishma Panchaka is active: the five-day observance from Damodara/Kartika Gaura Ekadashi through Damodara Purnima.",
        full_description:
          "Bhishma Panchaka is active. These are the final five days of Karttik, observed from Gaura Ekadashi through Purnima in Damodara/Kartika masa. Devotees may take a special vrata with increased chanting, hearing, prayer, worship, and a suitable dietary restriction."
      },
      ru: {
        name: "Бхишма Панчака",
        description: "Идёт Бхишма Панчака: пятидневный обет от Дамодара/Картика Гаура Экадаши до Дамодара Пурнимы.",
        full_description:
          "Идёт Бхишма Панчака. Это последние пять дней Карттика, которые соблюдаются от Гаура Экадаши до Пурнимы в Дамодара/Картика масе. Преданные могут принимать особый обет с усиленным повторением Святого Имени, слушанием, молитвой, поклонением и подходящим ограничением в пище."
      }
    }
  };
}

// The "Beginning of Bhishma Panchaka" record (data/events/festival/
// BKHISHMA_PANCHAKA.json, id hkzp_541_бхишма_панчака) is matched
// independently by the generic masa/paksha/tithi event-matcher, which
// doesn't know about the Ekadashi engine's fast-date shift (or Unmilani/
// Vyanjuli-style double-sunrise deferrals) either - so it can land a day
// before OR after the real fast day (observed both ways: "Dashami at
// sunrise, Ekadashi starts later" shifts it a day late; Ekadashi touching
// two consecutive sunrises with the fast deferred to the second one shifts
// it a day early). Relocate it onto the correct fast day instead of
// leaving it on the wrong one (and leaving the real fast day with only
// the generic "active" marker, not the sourced "Beginning" content).
const BHISHMA_PANCHAKA_BEGIN_ID = "hkzp_541_бхишма_панчака";

function relocateBhishmaPanchakaBeginEvent(days, fastDayIndex) {
  const fastDay = days[fastDayIndex];
  if (fastDay.events.some((event) => event.id === BHISHMA_PANCHAKA_BEGIN_ID)) return;
  for (let offset = -1; offset < 5; offset += 1) {
    if (offset === 0) continue;
    const day = days[fastDayIndex + offset];
    if (!day) continue;
    const index = day.events.findIndex((event) => event.id === BHISHMA_PANCHAKA_BEGIN_ID);
    if (index === -1) continue;
    const [event] = day.events.splice(index, 1);
    fastDay.events.push(event);
    return;
  }
}

// Only the start (Ekadashi) and end (Purnima) days get an event card -
// days 2-4 of the five-day span are covered by the masaNotice period
// banner (js/app.js's isBhishmaPanchakaDay/periodNotice), not by a
// separate event on every single day. bhishmaPanchakaActiveEvent() is
// kept as a fallback only for whichever of those two boundary days
// doesn't already carry the real sourced BEGIN/END record (e.g. if a
// date shift ever causes one of them to miss its match).
function addBhishmaPanchakaActiveEvents(days) {
  for (let i = 0; i < days.length; i += 1) {
    if (!isBhishmaPanchakaFastDay(days[i])) continue;
    relocateBhishmaPanchakaBeginEvent(days, i);
    for (const offset of [0, 4]) {
      const day = days[i + offset];
      if (day && !hasBhishmaPanchakaEvent(day)) {
        addEventOnce(day, bhishmaPanchakaActiveEvent(day));
      }
    }
  }
}

function addSankrantiEvents(days, location) {
  const byDate = new Map(days.map((day) => [day.date, day]));
  const seen = new Set();
  for (const day of days) {
    for (const sankranti of day.masa.sankrantis || []) {
      const key = sankranti.at.toISOString();
      if (seen.has(key)) continue;
      seen.add(key);
      const date = sankrantiDisplayDate(sankranti, location.timezone);
      addEventOnce(byDate.get(date), sankrantiEvent(sankranti, date, location.timezone));
      if (sankranti.to === 9) addEventOnce(byDate.get(date), sankrantiDependentEvent("ganga_sagara", date));
      if (sankranti.to === 0) addEventOnce(byDate.get(date), sankrantiDependentEvent("tulasi_begin", date));
      if (sankranti.to === 1) {
        const previousDate = addDaysToLocalDate(date, -1);
        addEventOnce(byDate.get(previousDate), sankrantiDependentEvent("tulasi_end", previousDate));
      }
    }
  }
}

// Fasts that behave like Ekadashi (all-day fast, next-day parana using the
// identical sunrise-to-min(next-tithi-end, 1/3-daylight) formula) but are
// matched as an ordinary rule event rather than through the Ekadashi
// classifier - currently only Sri Krishna Janmashtami. Keyed by event id;
// the fast day is whichever day matchEventsForDay actually placed that
// event id on (already handles the double-Ashtami tie-break, ksaya shift,
// etc.), so this only needs to read day.events, not re-derive the match.
const SINGLE_DAY_FAST_EVENT_IDS = ["janmashtami"];

function addSingleDayFastParanaEvents(days, location, rules) {
  const byDate = new Map(days.map((day) => [day.date, day]));
  for (let i = 0; i < days.length - 1; i += 1) {
    const day = days[i];
    const fastEvent = day.events.find((event) => SINGLE_DAY_FAST_EVENT_IDS.includes(event.id));
    if (!fastEvent) continue;
    const nextDay = days[i + 1];
    if (!nextDay) continue;

    const fastTithiNumber = day.lunar.tithi_at_sunrise.number;
    const paranaTithiNumber = (fastTithiNumber % 30) + 1;
    const parana = computeSimpleTithiParana(day.date, paranaTithiNumber, location, rules, tithiInfo);
    if (!parana.start) continue;

    const nameRu = fastEvent.i18n?.ru?.name || fastEvent.name;
    addEventOnce(byDate.get(nextDay.date), {
      id: `parana_${fastEvent.id}_${day.date}`,
      name: `Parana for ${fastEvent.name}`,
      type: "parana",
      category: "vrata",
      parana: {
        start: formatTime(parana.start, location.timezone),
        preferred_end: parana.preferred_end ? formatTime(parana.preferred_end, location.timezone) : "not available",
        one_fifth_end: parana.one_fifth_end ? formatTime(parana.one_fifth_end, location.timezone) : "not available",
        absolute_end: parana.absolute_end ? formatTime(parana.absolute_end, location.timezone) : "not available",
        preferred_window_status: parana.preferred_window_status || "available"
      },
      description: `Parana window calculated the same way as an Ekadashi parana: sunrise to min(next tithi end, 1/3 of daylight), for the fast on ${day.date}.`,
      i18n: {
        ru: {
          name: `Паран для ${nameRu}`,
          description: `Окно парана рассчитано так же, как паран Экадаши: от восхода до минимума из (конец следующей титхи, 1/3 дня), для поста ${day.date}.`
        }
      }
    });
  }
}

function attachEvents(days, location, rules, events) {
  const ekadashiByDate = buildEkadashiEvents(days, location, rules);
  const shiftedEventsByDate = new Map();
  for (let i = 0; i < days.length; i += 1) {
    const day = days[i];
    const generatedEvents = matchEventsWithReasonsForDay(day, events, location.timezone, days[i + 1] || null, days[i - 1] || null, ekadashiByDate).map(
      ({ event, reason }) => withMatchTrace(event, reason, day, days[i - 1] || null, days[i + 1] || null, location.timezone)
    );
    const vrataEvents = ekadashiByDate.get(day.date) || [];
    const currentShiftedEvents = shiftedEventsByDate.get(day.date) || [];
    const currentGeneratedEvents = generatedEvents.filter((event) => {
      const offset = Number(event.observance_offset_days || 0);
      if (!offset) return true;
      const targetDay = days[i + offset];
      if (!targetDay) return false;
      if (!shiftedEventsByDate.has(targetDay.date)) shiftedEventsByDate.set(targetDay.date, []);
      shiftedEventsByDate.get(targetDay.date).push(event);
      return false;
    });
    day.events = [...vrataEvents, ...currentGeneratedEvents, ...currentShiftedEvents];
  }
  addAnchorDependentEvents(days, events);
  addPurushottamaBoundaryEvents(days);
  addBhishmaPanchakaActiveEvents(days);
  addSankrantiEvents(days, location);
  addSingleDayFastParanaEvents(days, location, rules);
}

export function generateCalendar(year, month, location, rules, events) {
  const first = `${year}-${String(month).padStart(2, "0")}-01`;
  const startOffset = (weekdayOfIsoDate(first) - weekStartForLocation(location) + 7) % 7;
  const visibleStart = addDaysToLocalDate(first, -startOffset);
  const total = Math.ceil((startOffset + daysInMonth(year, month)) / 7) * 7;
  const days = [];

  for (let i = -10; i < total + 10; i += 1) {
    days.push(buildDay(addDaysToLocalDate(visibleStart, i), location, rules));
  }

  annotateTithiStatuses(days);
  annotateAmritaMahendraBoundaries(days);
  attachEvents(days, location, rules, events);

  return {
    title: monthLabel(year, month),
    days: days.slice(10, total + 10),
    location,
    meta: {
      year,
      month,
      visibleStart,
      timezone: location.timezone
    }
  };
}

export function generateCalendarRange(startDate, endDate, location, rules, events) {
  const days = [];
  let cursor = addDaysToLocalDate(startDate, -10);
  const last = addDaysToLocalDate(endDate, 10);
  while (cursor <= last) {
    days.push(buildDay(cursor, location, rules));
    cursor = addDaysToLocalDate(cursor, 1);
  }

  annotateTithiStatuses(days);
  annotateAmritaMahendraBoundaries(days);
  attachEvents(days, location, rules, events);
  const visibleDays = days.filter((day) => day.date >= startDate && day.date <= endDate);
  return {
    title: `${startDate} - ${endDate}`,
    days: visibleDays,
    location,
    meta: {
      startDate,
      endDate,
      timezone: location.timezone
    }
  };
}

export function viewModelForDay(day) {
  const tithiStart = day.lunar.current_tithi_boundary;
  const tithiEnd = day.lunar.next_tithi_boundary;
  const moonset = day.astronomy.moonset_after_moonrise || day.astronomy.moonset;
  return {
    date: day.date,
    gregorian: new Intl.DateTimeFormat("en", {
      weekday: "long",
      year: "numeric",
      month: "long",
      day: "numeric",
      timeZone: "UTC"
    }).format(new Date(`${day.date}T12:00:00Z`)),
    sunrise: formatTime(day.astronomy.sunrise, day.location.timezone),
    sunset: formatTime(day.astronomy.sunset, day.location.timezone),
    moonrise: formatTime(day.astronomy.moonrise, day.location.timezone),
    moonset: formatTime(moonset, day.location.timezone),
    moonriseFull: formatDateTime(day.astronomy.moonrise, day.location.timezone),
    moonsetFull: formatDateTime(moonset, day.location.timezone),
    moonAngle: day.lunar.tithi_angle_at_sunrise.toFixed(2),
    arunodaya: formatTime(day.astronomy.arunodaya, day.location.timezone),
    masa: day.masa.display_name,
    bengaliSolarMonth: day.masa.bengali_solar_month?.name || "not implemented",
    tithi: day.lunar.tithi_at_sunrise.name,
    tithiStart: tithiStart ? formatBoundary(tithiStart, day.date, day.location.timezone) : "not implemented",
    tithiStartFull: tithiStart ? formatDateTime(tithiStart, day.location.timezone) : "not implemented",
    tithiEnd: tithiEnd ? formatBoundary(tithiEnd, day.date, day.location.timezone) : "not implemented",
    tithiEndFull: tithiEnd ? formatDateTime(tithiEnd, day.location.timezone) : "not implemented",
    arunodayaTithi: day.lunar.tithi_at_arunodaya.name,
    paksha: day.lunar.paksha,
    angle: day.lunar.tithi_angle_at_sunrise.toFixed(2),
    events: day.events
  };
}

function formatBoundary(date, isoDate, timezone) {
  return toIsoDate(date, timezone) === isoDate ? formatTime(date, timezone) : formatDateTime(date, timezone);
}
