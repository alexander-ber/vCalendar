import { generateCalendarRange, periodMarkerForDate, viewModelForDay } from "./calendar-engine.js?v=20261227-2";
import { EVENTS } from "./events-data.js?v=20261227-1";
import { LOCATIONS } from "./locations-data.js?v=20260704-1";
import { RULES } from "./rules-data.js?v=20260703-1";
import { formatDateTime } from "./date-utils.js?v=20260528-8";
import { nakshatraJyotishForNumber } from "./nakshatra-data.js?v=20260628-1";
import { tithiMuhurtaForNumber } from "./tithi-muhurta-data.js?v=20260628-1";
import { AMRITA_MAHENDRA_SOURCE } from "./amrita-mahendra-data.js?v=20260711-1";

const locationSelect = document.querySelector("#locationSelect");
const gpsLocationButton = document.querySelector("#gpsLocationButton");
const gpsLocationStatus = document.querySelector("#gpsLocationStatus");
const periodFromInput = document.querySelector("#periodFromInput");
const periodToInput = document.querySelector("#periodToInput");
const compactViewInput = document.querySelector("#compactViewInput");
const controlsPanel = document.querySelector("#controlsPanel");
const mainControlsPanel = document.querySelector("#mainControlsPanel");
const eventsOnlyInput = document.querySelector("#eventsOnlyInput");
const eventFilterSelect = document.querySelector("#eventFilterSelect");
const eventFilterChips = document.querySelector("#eventFilterChips");
const eventJumpSelect = document.querySelector("#eventJumpSelect");
const vaishnavaJumpSelect = document.querySelector("#vaishnavaJumpSelect");
const vaishnavaEventTypeSelect = document.querySelector("#vaishnavaEventTypeSelect");
const vaishnavaSearchButton = document.querySelector("#vaishnavaSearchButton");
const eventSearchInput = document.querySelector("#eventSearchInput");
const eventSearchButton = document.querySelector("#eventSearchButton");
const renderButton = document.querySelector("#renderButton");
const exportIcsButton = document.querySelector("#exportIcsButton");
const thisWeekButton = document.querySelector("#thisWeekButton");
const thisMonthButton = document.querySelector("#thisMonthButton");
const fullYearButton = document.querySelector("#fullYearButton");
const prevMonthTop = document.querySelector("#prevMonthTop");
const nextMonthTop = document.querySelector("#nextMonthTop");
const prevMonthBottom = document.querySelector("#prevMonthBottom");
const nextMonthBottom = document.querySelector("#nextMonthBottom");
const languageToggle = document.querySelector("#languageToggle");
const brandTitleLink = document.querySelector("#brandTitleLink");
const themeToggle = document.querySelector("#themeToggle");
const fontSizeToggle = document.querySelector("#fontSizeToggle");
const calendarTitle = document.querySelector("#calendarTitle");
const calendarMonthPicker = document.querySelector("#calendarMonthPicker");
const calendarMonthPickerButton = document.querySelector("#calendarMonthPickerButton");
const calendarMonthPickerPanel = document.querySelector("#calendarMonthPickerPanel");
const calendarYearPrev = document.querySelector("#calendarYearPrev");
const calendarYearNext = document.querySelector("#calendarYearNext");
const calendarYearLabel = document.querySelector("#calendarYearLabel");
const calendarMonthGrid = document.querySelector("#calendarMonthGrid");
const calendarStatus = document.querySelector("#calendarStatus");
const masaNotice = document.querySelector("#masaNotice");
const calendarHeader = document.querySelector("#calendarHeader");
const calendarGrid = document.querySelector("#calendarGrid");
const dayDetails = document.querySelector("#dayDetails");
const dayEventsBlock = document.querySelector("#dayEventsBlock");

let selectedDate = null;
let currentLanguage = "ru";
let jumpHighlightDates = new Set();
let preferredSelectedDate = null;
let pendingScrollTarget = null;
let vaishnavaTypeaheadText = "";
let vaishnavaTypeaheadTimer = null;
let calendarPickerYear = new Date().getFullYear();
let gpsLocationOverride = null;
const MAX_RENDER_DAYS = 400;
const DEFAULT_LOCATION_ID = "nabadwip";
const COOKIE_MAX_AGE = 60 * 60 * 24 * 365;
const URL_PARAMS = new URLSearchParams(window.location.search);

const LOCATION_GROUP_LABELS = {
  "Израиль": { en: "Israel", ru: "Израиль" },
  "Украина": { en: "Ukraine", ru: "Украина" },
  "Беларусь": { en: "Belarus", ru: "Беларусь" },
  "Россия": { en: "Russia", ru: "Россия" },
  "Европа": { en: "Europe", ru: "Европа" },
  "США": { en: "United States", ru: "США" },
  "Индия": { en: "India", ru: "Индия" },
  "Непал": { en: "Nepal", ru: "Непал" },
  Other: { en: "Other", ru: "Другое" }
};

const LOCATION_LABELS = {
  maalot: { en: "Maalot, Israel", ru: "Маалот, Израиль" },
  "tel-aviv": { en: "Tel Aviv, Israel", ru: "Тель-Авив, Израиль" },
  "beer-sheva": { en: "Beer Sheva, Israel", ru: "Беэр-Шева, Израиль" },
  eilat: { en: "Eilat, Israel", ru: "Эйлат, Израиль" },
  kyiv: { en: "Kyiv, Ukraine", ru: "Киев, Украина" },
  mariupol: { en: "Mariupol, Ukraine", ru: "Мариуполь, Украина" },
  minsk: { en: "Minsk, Belarus", ru: "Минск, Беларусь" },
  voronezh: { en: "Voronezh, Russia", ru: "Воронеж, Россия" },
  orsk: { en: "Orsk, Russia", ru: "Орск, Россия" },
  orenburg: { en: "Orenburg, Russia", ru: "Оренбург, Россия" },
  barnaul: { en: "Barnaul, Russia", ru: "Барнаул, Россия" },
  samara: { en: "Samara, Russia", ru: "Самара, Россия" },
  paris: { en: "Paris, France", ru: "Париж, Франция" },
  london: { en: "London, United Kingdom", ru: "Лондон, Великобритания" },
  bern: { en: "Bern, Switzerland", ru: "Берн, Швейцария" },
  budapest: { en: "Budapest, Hungary", ru: "Будапешт, Венгрия" },
  "new-york": { en: "New York, United States", ru: "Нью-Йорк, США" },
  "washington-dc": { en: "Washington, D.C., United States", ru: "Вашингтон, США" },
  seattle: { en: "Seattle, United States", ru: "Сиэтл, США" },
  "san-diego": { en: "San Diego, United States", ru: "Сан-Диего, США" },
  mayapur: { en: "Mayapur, India", ru: "Маяпур, Индия" },
  nabadwip: { en: "Nabadwip, India", ru: "Навадвип, Индия" },
  kolkata: { en: "Kolkata, India", ru: "Калькутта, Индия" },
  vrindavan: { en: "Vrindavan, India", ru: "Вриндаван, Индия" },
  puri: { en: "Puri, India", ru: "Пури, Индия" },
  kathmandu: { en: "Kathmandu, Nepal", ru: "Катманду, Непал" },
  moscow: { en: "Moscow, Russia", ru: "Москва, Россия" }
};

const I18N = {
  en: {
    appSubtitle: "Gaudiya Vaishnava Panchang POC",
    appTitle: "Sree Caitanya Sridhar Seva Ashram",
    day: "Day",
    night: "Night",
    sepia: "Serpia",
    settings: "Settings",
    viewSettings: "View",
    fontNormal: "Normal font size",
    fontLarge: "Large font size",
    fontExtraLarge: "Extra large font size",
    location: "Location",
    detectGps: "Use current GPS",
    gpsDetecting: "Detecting...",
    gpsUnsupported: "GPS is not available in this browser.",
    gpsSelected: "Calculating by GPS coordinates:",
    gpsTimezoneFallback: "nearest-city fallback",
    gpsFailed: "GPS did not work:",
    periodFrom: "From",
    periodTo: "To",
    generate: "Generate",
    generating: "Generating...",
    periodChanged: "Period changed. Press Generate to recalculate.",
    periodTooLarge: "Selected period is too large. Please choose up to one calendar year.",
    exportCalendar: "Export calendar",
    exportedCalendar: "ICS calendar exported",
    noEventsToExport: "No events match the current period and filters.",
    compactView: "Compact view",
    termsHelp: "Sanskrit terms",
    masaTerm: "Masa",
    masaTermDescription: "Lunar month used for Vaishnava calendar observances.",
    pakshaTerm: "Paksha",
    pakshaTermDescription: "Half of the lunar month: Gaura is waxing, Krishna is waning.",
    tithiTerm: "Tithi",
    tithiTermDescription: "Lunar day, calculated from the Moon-Sun angular distance.",
    varaTerm: "Vara",
    varaTermDescription: "Traditional weekday name in the Panchang order: Ravivara, Somavara, Mangalavara, Budhavara, Guruvara or Brihaspativara, Shukravara, Shanivara.",
    jyotishTerm: "Jyotish",
    jyotishTermDescription: "Traditional Vedic astrology and calendrical timing system used here for muhurta notes.",
    amritaYogaTerm: "AMRITA",
    amritaYogaTermDescription: "A highly favorable Panjika muhurta slot for journeys, worship, and auspicious beginnings. It is treated as capable of neutralizing several travel blemishes.",
    mahendraYogaTerm: "MAHENDRA",
    mahendraYogaTermDescription: "A favorable and supportive Panjika muhurta slot for undertakings and travel, selected from the same month-group and weekday table as AMRITA.",
    vakraYogaTerm: "VAKRA",
    vakraYogaTermDescription: "A crooked or obstructive Panjika slot. It is generally avoided for important beginnings and journeys unless a stronger rule gives permission.",
    shunyaYogaTerm: "SHUNYA",
    shunyaYogaTermDescription: "An empty or void Panjika slot. Traditionally it is not chosen for important beginnings, travel, or auspicious work.",
    yogaResearchNoteTitle: "Amrita / Mahendra-yoga",
    yogaResearchNoteDescription: "Favorable muhurta windows for travel and beginnings. Times are recalculated for the selected city from local sunrise, sunset, and next sunrise.",
    yogaDaytime: "Day",
    yogaNighttime: "Night",
    noYogaWindows: "No calculated windows for this category.",
    yogaCandidateStatus: "Model",
    nakshatraTerm: "Nakshatra",
    nakshatraTermDescription: "One of 27 lunar mansions. Each spans 13°20' of the sidereal zodiac.",
    padaTerm: "Pada",
    padaTermDescription: "Quarter of a nakshatra; each nakshatra has four padas of 3°20'.",
    siderealLongitudeTerm: "Sidereal longitude",
    siderealLongitudeTermDescription: "Moon position measured against the sidereal zodiac after ayanamsha correction.",
    grahaRulerTerm: "Graha ruler",
    grahaRulerTermDescription: "The planetary ruler traditionally associated with a nakshatra.",
    pratipatTerm: "Pratipat",
    pratipatTermDescription: "The first tithi of a paksha, immediately after New Moon or Full Moon.",
    amavasyaTerm: "Amavasya",
    amavasyaTermDescription: "New Moon tithi, the last tithi of Krishna paksha.",
    arunodayaTerm: "Arunodaya",
    arunodayaTermDescription: "Pre-dawn period used for Ekadashi purity rules; it is calculated as one fifteenth of the previous night before sunrise.",
    paranaTerm: "Parana",
    paranaTermDescription: "The proper window for breaking an Ekadashi fast.",
    paranaTomorrow: "Parana tomorrow",
    paranaTomorrowStart: "Parana tomorrow: start",
    timezone: "Timezone",
    loading: "Loading calendar...",
    selectedDay: "Selected Day",
    selectDay: "Select a day in the calendar.",
    calendarDays: "calendar days",
    shownDays: "shown days",
    updated: "updated",
    gregorianDate: "Gregorian date",
    panchangDate: "Panchang date",
    gaurabdaYear: "Gaurabda",
    vedicWeekday: "Panchang weekday",
    isoDate: "ISO date",
    sunrise: "Sunrise",
    sunset: "Sunset",
    moon: "Moon",
    moonrise: "Rise",
    moonset: "Set",
    moonAngle: "Moon-Sun angle",
    arunodaya: "Arunodaya",
    masa: "Masa",
    bengaliSolarMonth: "Bengali solar month",
    paksha: "Paksha",
    tithiSunrise: "Tithi sunrise",
    tithiStarts: "Tithi starts",
    tithiEnds: "Tithi ending",
    jyotishPanel: "Jyotish",
    tithiJyotisha: "Tithi",
    nakshatraJyotisha: "Nakshatra",
    nakshatraAtSunrise: "Nakshatra at sunrise",
    nakshatraPada: "Pada",
    nakshatraRuler: "Ruler",
    nakshatraSymbol: "Symbol",
    nakshatraDeity: "Deity",
    nakshatraSector: "Sector",
    tithiTiming: "Tithi timing",
    favorableActions: "Favorable",
    unfavorableActions: "Avoid",
    muhurtaEvaluation: "Evaluation",
    muhurtaGroup: "Group",
    evaluationExcellent: "excellent",
    evaluationGood: "good",
    evaluationConditional: "conditional",
    evaluationAvoid: "avoid",
    evaluationSpiritualOnly: "spiritual only",
    tithiAngle: "Tithi angle",
    ekadashiName: "Ekadashi name",
    fastDate: "Fast date",
    paranaTime: "Parana time",
    start: "Start",
    preferredEnd: "End by 1/3 day",
    oneFifthEnd: "End by 1/5 day",
    latestEnd: "Latest end",
    events: "Events",
    eventDetails: "Event details",
    biography: "Biography",
    showFullDescription: "Read full description",
    benefits: "Benefits",
    story: "Story",
    descriptionPending: "Description has not been added to the event database yet.",
    biographyPending: "Biography has not been added to the event database yet.",
    noEvents: "No matched events.",
    diagnostic: "This POC calculates locally in browser JS and does not use external Panchang calendars as runtime data.",
    calculationDetails: "Calculation details",
    calculationEngine: "Calculation engine",
    panjikaSource: "Panjika source",
    openPanjikaHtml: "Open Panjika HTML",
    openPanjikaDocx: "Open Panjika DOCX",
    ekadashiRule: "Ekadashi rule",
    shiftReason: "Shift reason",
    shiftCalculation: "Shift calculation",
    festivalEvent: "Festival",
    festivalRule: "Date rule",
    festivalTithi: "Tithi of the rule",
    festivalSunrises: "Tithi at sunrise",
    festivalConclusion: "Why this day",
    checkedTithi: "Checked tithi",
    tithiInterval: "Tithi interval",
    firstSunrise: "First sunrise",
    secondSunrise: "Second sunrise",
    paranaFormula: "Parana formula",
    hariVasaraEnd: "Hari-vasara ends",
    dvadashiStart: "Dvadashi starts",
    dvadashiEnd: "Dvadashi ends",
    tithiAtArunodaya: "Tithi at arunodaya",
    until: "until",
    sun: "Sun",
    moonWaxing: "waxing moon",
    moonWaning: "waning moon",
    moonNew: "new moon",
    moonFull: "full moon",
    moonIllumination: "illumination",
    today: "Today",
    purushottamaNotice: "Purushottama Maas is active",
    purushottamaUpcomingNotice: "Purushottama Maas starts in this period",
    chaturmasyaNotice: "Chaturmasya is active",
    chaturmasyaUpcomingNotice: "Chaturmasya starts in this period",
    karttikNotice: "Karttik / Damodara month is active",
    karttikUpcomingNotice: "Karttik / Damodara month starts in this period",
    bhishmaPanchakaNotice: "Bhishma Panchaka is active",
    bhishmaPanchakaUpcomingNotice: "Bhishma Panchaka starts in this period",
    visibleInMonth: "Visible in this period from",
    from: "from",
    to: "to",
    forLocation: "for the selected location",
    noFast: "no fast",
    parana: "Parana",
    calculationPending: "calculation pending",
    notAvailable: "not available",
    mainControls: "Main controls",
    eventFinder: "Event finder",
    eventsOnly: "Only days with events",
    eventFilters: "Event filters",
    filterEkadashi: "Ekadashi",
    filterParana: "Parana",
    filterPurushottama: "Purushottama",
    filterFestivals: "Festivals",
    filterDivineAppearance: "Divine appearances",
    filterVaishnavaAppearance: "Vaishnava appearances",
    filterVaishnavaDisappearance: "Vaishnava disappearances",
    filterDeityTemple: "Deity / temple days",
    jumpToEvent: "Find event",
    chooseEvent: "Select event",
    chooseVaishnava: "Select Vaishnava",
    vaishnavaFinder: "Find Vaishnava",
    vaishnavaSearch: "Find",
    vaishnavaEventType: "Vaishnava event type",
    vaishnavaTypeAll: "All",
    vaishnavaTypeAppearance: "Appearance",
    vaishnavaTypeDisappearance: "Disappearance",
    eventSearch: "Search event",
    eventSearchPlaceholder: "Search by event name",
    eventSearchFound: "Found matches",
    eventNotFound: "Event was not found in this year.",
    thisWeek: "This week",
    thisMonth: "This month",
    fullYear: "Full year",
    previousMonth: "Previous period",
    nextMonth: "Next period",
    noEventDays: "No event days match this filter.",
    monthPickerMonth: "Month",
    monthPickerYear: "Year"
  },
  ru: {
    appSubtitle: "Гаудия-вайшнавский панчанг POC",
    appTitle: "Шри Чайтанья Шридхар Сева Ашрам",
    day: "День",
    night: "Ночь",
    sepia: "Серпия",
    settings: "Настройки",
    viewSettings: "Вид",
    fontNormal: "Обычный размер шрифта",
    fontLarge: "Крупный шрифт",
    fontExtraLarge: "Очень крупный шрифт",
    location: "Место",
    detectGps: "По GPS-координатам",
    gpsDetecting: "Ищу...",
    gpsUnsupported: "GPS недоступен в этом браузере.",
    gpsSelected: "Расчёт по GPS-координатам:",
    gpsTimezoneFallback: "fallback от ближайшего города",
    gpsFailed: "GPS не сработал:",
    periodFrom: "С",
    periodTo: "По",
    generate: "Рассчитать",
    generating: "Расчёт...",
    periodChanged: "Период изменён. Нажмите «Рассчитать», чтобы обновить календарь.",
    periodTooLarge: "Слишком большой период. Выберите период до одного календарного года.",
    exportCalendar: "Экспорт в календарь",
    exportedCalendar: "ICS календарь экспортирован",
    noEventsToExport: "Нет событий для экспорта с текущим периодом и фильтрами.",
    compactView: "Компактный вид",
    termsHelp: "Санскритские термины",
    masaTerm: "Маса",
    masaTermDescription: "Лунный месяц, по которому определяются вайшнавские календарные события.",
    pakshaTerm: "Пакша",
    pakshaTermDescription: "Половина лунного месяца: Гаура - растущая Луна, Кришна - убывающая.",
    tithiTerm: "Титхи",
    tithiTermDescription: "Лунный день, рассчитывается по угловому расстоянию между Луной и Солнцем.",
    varaTerm: "Вара",
    varaTermDescription: "Традиционное название дня недели в порядке панчанги: Равивара, Сомавара, Мангалавара, Будхавара, Гурувара или Брихаспативара, Шукравара, Шанивара.",
    jyotishTerm: "Джйотиш",
    jyotishTermDescription: "Традиционная ведическая астрология и система выбора времени, здесь используется для заметок по мухурте.",
    amritaYogaTerm: "AMRITA",
    amritaYogaTermDescription: "Очень благоприятное мухурта-окно панжики для поездок, поклонения и добрых начинаний. В традиции считается, что оно может нейтрализовать ряд неблагоприятных факторов для путешествия.",
    mahendraYogaTerm: "MAHENDRA",
    mahendraYogaTermDescription: "Благоприятное поддерживающее мухурта-окно панжики для дел и поездок; выбирается по той же таблице группы месяца и дня недели, что и AMRITA.",
    vakraYogaTerm: "VAKRA",
    vakraYogaTermDescription: "«Кривой», затрудняющий отрезок панжики. Обычно его избегают для важных начинаний и поездок, если нет более сильного разрешающего правила.",
    shunyaYogaTerm: "SHUNYA",
    shunyaYogaTermDescription: "«Пустой» отрезок панжики. Традиционно не выбирается для важных начинаний, поездок и благоприятных дел.",
    yogaResearchNoteTitle: "Амрита / Махендра-йога",
    yogaResearchNoteDescription: "Благоприятные мухурта-окна для поездок и начинаний. Время пересчитывается для выбранного города от местного восхода, заката и следующего восхода.",
    yogaDaytime: "День",
    yogaNighttime: "Ночь",
    noYogaWindows: "Для этой категории нет рассчитанных окон.",
    yogaCandidateStatus: "Модель",
    nakshatraTerm: "Накшатра",
    nakshatraTermDescription: "Одно из 27 лунных созвездий. Каждая накшатра занимает 13°20' сидерического зодиака.",
    padaTerm: "Пада",
    padaTermDescription: "Четверть накшатры; в каждой накшатре четыре пады по 3°20'.",
    siderealLongitudeTerm: "Сидерическая долгота",
    siderealLongitudeTermDescription: "Положение Луны в сидерическом зодиаке после поправки айанамши.",
    grahaRulerTerm: "Граха-управитель",
    grahaRulerTermDescription: "Планетный управитель, традиционно связанный с накшатрой.",
    pratipatTerm: "Пратипад",
    pratipatTermDescription: "Первая титхи пакши, сразу после новолуния или полнолуния.",
    amavasyaTerm: "Амавасья",
    amavasyaTermDescription: "Титхи новолуния, последняя титхи Кришна-пакши.",
    arunodayaTerm: "Арунодая",
    arunodayaTermDescription: "Предрассветный период для правил чистоты Экадаши; считается как одна пятнадцатая предыдущей ночи до восхода.",
    paranaTerm: "Паран",
    paranaTermDescription: "Правильное окно для выхода из поста Экадаши.",
    paranaTomorrow: "Паран завтра",
    paranaTomorrowStart: "Паран завтра: начало",
    timezone: "Часовой пояс",
    loading: "Загрузка календаря...",
    selectedDay: "Выбранный день",
    selectDay: "Выберите день в календаре.",
    calendarDays: "календарных дней",
    shownDays: "показано дней",
    updated: "обновлено",
    gregorianDate: "Григорианская дата",
    panchangDate: "Панчанг дата",
    gaurabdaYear: "Гаурабда",
    vedicWeekday: "День недели панчанги",
    isoDate: "ISO дата",
    sunrise: "Восход",
    sunset: "Закат",
    moon: "Луна",
    moonrise: "Восход",
    moonset: "Заход",
    moonAngle: "Угол Луна-Солнце",
    arunodaya: "Арунодая",
    masa: "Маса",
    bengaliSolarMonth: "Бенгальский солнечный месяц",
    paksha: "Пакша",
    tithiSunrise: "Титхи на восходе",
    tithiStarts: "Начало титхи",
    tithiEnds: "Окончание титхи",
    jyotishPanel: "Джйотиш",
    tithiJyotisha: "Титхи",
    nakshatraJyotisha: "Накшатра",
    nakshatraAtSunrise: "Накшатра на восходе",
    nakshatraPada: "Пада",
    nakshatraRuler: "Управитель",
    nakshatraSymbol: "Символ",
    nakshatraDeity: "Божество",
    nakshatraSector: "Сектор",
    tithiTiming: "Время титхи",
    favorableActions: "Благоприятно",
    unfavorableActions: "Нежелательно",
    muhurtaEvaluation: "Оценка",
    muhurtaGroup: "Группа",
    evaluationExcellent: "отлично",
    evaluationGood: "хорошо",
    evaluationConditional: "условно",
    evaluationAvoid: "избегать",
    evaluationSpiritualOnly: "только духовное",
    tithiAngle: "Угол титхи",
    ekadashiName: "Название экадаши",
    fastDate: "День поста",
    paranaTime: "Время парана",
    start: "Начало",
    preferredEnd: "Окончание по 1/3 дня",
    oneFifthEnd: "Окончание по 1/5 дня",
    latestEnd: "Последний срок",
    events: "События",
    eventDetails: "Подробности событий",
    biography: "Биография",
    showFullDescription: "Показать полное описание",
    benefits: "Блага",
    story: "История",
    descriptionPending: "Описание ещё не добавлено в базу событий.",
    biographyPending: "Биография ещё не добавлена в базу событий.",
    noEvents: "Нет найденных событий.",
    diagnostic: "Этот POC считает локально в браузере и не использует внешние панчанги как источник данных.",
    calculationDetails: "Детали расчёта",
    calculationEngine: "Движок расчёта",
    panjikaSource: "Источник панжики",
    openPanjikaHtml: "Открыть HTML панжики",
    openPanjikaDocx: "Открыть DOCX панжики",
    ekadashiRule: "Правило Экадаши",
    shiftReason: "Причина переноса",
    shiftCalculation: "Расчёт переноса",
    festivalEvent: "Праздник",
    festivalRule: "Правило даты",
    festivalTithi: "Титхи правила",
    festivalSunrises: "Титхи на восходах",
    festivalConclusion: "Почему этот день",
    checkedTithi: "Проверяемая титхи",
    tithiInterval: "Интервал титхи",
    firstSunrise: "Первый восход",
    secondSunrise: "Второй восход",
    paranaFormula: "Формула парана",
    hariVasaraEnd: "Окончание Хари-васары",
    dvadashiStart: "Начало Двадаши",
    dvadashiEnd: "Окончание Двадаши",
    tithiAtArunodaya: "Титхи на арунодае",
    until: "до",
    sun: "Солнце",
    moonWaxing: "растущая Луна",
    moonWaning: "убывающая Луна",
    moonNew: "новолуние",
    moonFull: "полнолуние",
    moonIllumination: "освещённость",
    today: "Сегодня",
    purushottamaNotice: "Идёт Пурушоттама маса",
    purushottamaUpcomingNotice: "Пурушоттама маса начнётся в этом периоде",
    chaturmasyaNotice: "Идёт Чатурмасья",
    chaturmasyaUpcomingNotice: "Чатурмасья начнётся в этом периоде",
    karttikNotice: "Идёт Карттик / Дамодара маса",
    karttikUpcomingNotice: "Карттик / Дамодара маса начнётся в этом периоде",
    bhishmaPanchakaNotice: "Идёт Бхишма Панчака",
    bhishmaPanchakaUpcomingNotice: "Бхишма Панчака начнётся в этом периоде",
    visibleInMonth: "Видимо в этом периоде с",
    from: "с",
    to: "по",
    forLocation: "для выбранного места",
    noFast: "без поста",
    parana: "Паран",
    calculationPending: "расчёт не завершён",
    notAvailable: "нет",
    mainControls: "Параметры",
    eventFinder: "Поиск события",
    eventsOnly: "Только дни с событиями",
    eventFilters: "Фильтры событий",
    filterEkadashi: "Экадаши",
    filterParana: "Паран",
    filterPurushottama: "Пурушоттама",
    filterFestivals: "Праздники",
    filterDivineAppearance: "Явления Господа",
    filterVaishnavaAppearance: "Явления вайшнавов",
    filterVaishnavaDisappearance: "Уходы вайшнавов",
    filterDeityTemple: "Божества / храмы",
    jumpToEvent: "Найти событие",
    chooseEvent: "Выберите событие",
    chooseVaishnava: "Выберите вайшнава",
    vaishnavaFinder: "Поиск вайшнава",
    vaishnavaSearch: "Найти",
    vaishnavaEventType: "Тип события вайшнава",
    vaishnavaTypeAll: "Все",
    vaishnavaTypeAppearance: "Явление",
    vaishnavaTypeDisappearance: "Уход",
    eventSearch: "Поиск события",
    eventSearchPlaceholder: "Например: Нитьянанда",
    eventSearchFound: "Найдено совпадений",
    eventNotFound: "Событие не найдено в этом году.",
    thisWeek: "Неделя",
    thisMonth: "Месяц",
    fullYear: "Год",
    previousMonth: "Предыдущий период",
    nextMonth: "Следующий период",
    noEventDays: "Нет дней с событиями для этого фильтра.",
    monthPickerMonth: "Месяц",
    monthPickerYear: "Год"
  }
};

const WEEKDAYS = {
  en: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"],
  ru: ["Вс", "Пн", "Вт", "Ср", "Чт", "Пт", "Сб"]
};

const VEDIC_WEEKDAYS = {
  en: ["Ravivara", "Somavara", "Mangalavara", "Budhavara", "Guruvara / Brihaspativara", "Shukravara", "Shanivara"],
  ru: ["Равивара", "Сомавара", "Мангалавара", "Будхавара", "Гурувара / Брихаспативара", "Шукравара", "Шанивара"]
};

function weekStartForLocation(location) {
  return location.week_start ?? 1;
}

function orderedWeekdays(location) {
  const labels = WEEKDAYS[currentLanguage];
  const start = weekStartForLocation(location);
  return [...labels.slice(start), ...labels.slice(0, start)];
}

function weekdayOffsetForLocation(isoDate, location) {
  return (weekdayOfIsoDate(isoDate) - weekStartForLocation(location) + 7) % 7;
}

function vedicWeekdayForIsoDate(isoDate) {
  return VEDIC_WEEKDAYS[currentLanguage][weekdayOfIsoDate(isoDate)];
}

const gaurabdaStartCache = new Map();

function gauraPurnimaDateForYear(year, location) {
  const cacheKey = `${location.id}:${year}`;
  if (gaurabdaStartCache.has(cacheKey)) return gaurabdaStartCache.get(cacheKey);
  const { days } = generateCalendarRange(`${year}-02-01`, `${year}-04-30`, location, RULES, EVENTS);
  const gauraPurnima = days.find((day) => day.events.some((event) => event.id === "gaura_purnima"));
  const date = gauraPurnima?.date || null;
  gaurabdaStartCache.set(cacheKey, date);
  return date;
}

function gaurabdaYearForDay(day) {
  const year = Number(day.date.slice(0, 4));
  const start = gauraPurnimaDateForYear(year, day.location);
  if (!start) return year - 1486;
  return day.date >= start ? year - 1486 : year - 1487;
}

const TITHI_RU = {
  Pratipat: "Пратипад",
  Dvitiya: "Двития",
  Tritiya: "Трития",
  Chaturthi: "Чатурти",
  Panchami: "Панчами",
  Shashthi: "Шаштхи",
  Saptami: "Саптами",
  Ashtami: "Аштами",
  Navami: "Навами",
  Dashami: "Дашами",
  Ekadashi: "Экадаши",
  Dvadashi: "Двадаши",
  Trayodashi: "Трайодаши",
  Chaturdashi: "Чатурдаши",
  Purnima: "Пурнима",
  Amavasya: "Амавасья",
  Gaura: "Гаура",
  Krishna: "Кришна"
};

const NAKSHATRA_RU = {
  Ashvini: "Ашвини",
  Bharani: "Бхарани",
  Krittika: "Криттика",
  Rohini: "Рохини",
  Mrigashirsha: "Мригаширша",
  Ardra: "Ардра",
  Punarvasu: "Пунарвасу",
  Pushya: "Пушья",
  Ashlesha: "Ашлеша",
  Magha: "Магха",
  "Purva Phalguni": "Пурва-пхалгуни",
  "Uttara Phalguni": "Уттара-пхалгуни",
  Hasta: "Хаста",
  Chitra: "Читра",
  Swati: "Свати",
  Vishakha: "Вишакха",
  Anuradha: "Анурадха",
  Jyeshtha: "Джйештха",
  Mula: "Мула",
  "Purva Ashadha": "Пурва-ашадха",
  "Uttara Ashadha": "Уттара-ашадха",
  Shravana: "Шравана",
  Dhanishtha: "Дхаништха",
  Shatabhisha: "Сатабхиша",
  "Purva Bhadrapada": "Пурва-бхадра",
  "Uttara Bhadrapada": "Уттара-бхадра",
  Revati: "Ревати"
};

const MASA_RU = {
  Chaitra: "Чайтра",
  Vaishakha: "Вайшакха",
  Jyeshtha: "Джйештха",
  Ashadha: "Ашадха",
  Shravana: "Шравана",
  Bhadra: "Бхадра",
  Bhadrapada: "Бхадрапада",
  Ashvina: "Ашвина",
  Kartika: "Картика",
  Agrahayana: "Аграхаяна",
  Pausha: "Пауша",
  Magha: "Магха",
  Phalguna: "Пхалгуна",
  Purushottama: "Пурушоттама",
  Adhika: "Адхика",
  Vishnu: "Вишну",
  Madhusudan: "Мадхусудан",
  Trivikrama: "Тривикрама",
  Vamana: "Вамана",
  Sridhara: "Шридхара",
  Hrishikesha: "Хришикеша",
  Padmanabha: "Падманабха",
  Damodara: "Дамодара",
  Keshava: "Кешава",
  Narayana: "Нараяна",
  Madhava: "Мадхава",
  Govinda: "Говинда",
  masa: "маса",
  "(1st": "(1-я",
  "half)": "половина)",
  "(2nd": "(2-я"
};

const EVENT_JUMP_TARGETS = [
  {
    id: "janmashtami",
    labels: { en: "Janmashtami", ru: "Джанмаштами" },
    patterns: [/джанмаштами/i, /janmashtami/i]
  },
  {
    id: "radhastami",
    labels: { en: "Radhastami", ru: "Радхаштами" },
    patterns: [/радхаштами/i, /radhastami/i, /radhashtami/i]
  },
  {
    id: "balaramaPurnima",
    labels: { en: "Balarama Purnima", ru: "Баларам Пурнима" },
    patterns: [/balarama_purnima/i, /баларама\s+пурнима/i, /balarama\s+purnima/i]
  },
  {
    id: "rathaYatra",
    labels: { en: "Ratha Yatra", ru: "Ратха Ятра" },
    patterns: [/ратха/i, /ratha/i, /гундича/i, /gundicha/i]
  },
  {
    id: "karttik",
    labels: { en: "Karttik", ru: "Карттик" },
    patterns: [/карт+ик/i, /kart+ik/i, /дамодара/i, /damodara/i],
    matchDay: isKarttikDay
  },
  {
    id: "bhishmaPanchaka",
    labels: { en: "Bhishma Panchaka", ru: "Бхишма Панчака" },
    patterns: [/bhishma/i, /bkhishma/i, /бхишма/i],
    matchDay: isBhishmaPanchakaDay
  },
  {
    id: "chaturmasya",
    labels: { en: "Chaturmasya", ru: "Чатурмасья" },
    patterns: [/чатурмась/i, /chaturmas/i],
    matchDay: isChaturmasyaDay
  },
  {
    id: "chaturmasyaBegin",
    labels: { en: "Beginning of Chaturmasya", ru: "Начало Чатурмасьи" },
    patterns: [/beginning of chaturmasya/i, /начало\s+чатурмась/i, /chaturmasya_begin/i]
  },
  {
    id: "chaturmasyaMonth1",
    labels: { en: "Chaturmasya Month 1", ru: "Чатурмасья Месяц 1" },
    patterns: [/chaturmasya_month_1/i, /chaturmasya month 1/i, /чатурмась[яи]\s+месяц\s+1/i]
  },
  {
    id: "chaturmasyaMonth2",
    labels: { en: "Chaturmasya Month 2", ru: "Чатурмасья Месяц 2" },
    patterns: [/chaturmasya_month_2/i, /chaturmasya month 2/i, /чатурмась[яи]\s+месяц\s+2/i]
  },
  {
    id: "chaturmasyaMonth3",
    labels: { en: "Chaturmasya Month 3", ru: "Чатурмасья Месяц 3" },
    patterns: [/chaturmasya_month_3/i, /chaturmasya month 3/i, /чатурмась[яи]\s+месяц\s+3/i]
  },
  {
    id: "chaturmasyaEnd",
    labels: { en: "End of Chaturmasya", ru: "Окончание Чатурмасьи" },
    patterns: [/end of chaturmasya/i, /окончание\s+чатурмась/i, /chaturmasya_end/i]
  },
  {
    id: "karttikBegin",
    labels: { en: "Beginning of Karttik", ru: "Начало Карттика" },
    patterns: [/beginning of karttik/i, /начало\s+карт+ик/i, /karttik_begin/i]
  },
  {
    id: "karttikEnd",
    labels: { en: "End of Karttik", ru: "Окончание Карттика" },
    patterns: [/end of karttik/i, /окончание\s+карт+ик/i, /karttik_end/i]
  },
  {
    id: "navadvipParikrama",
    labels: { en: "Navadvip Dhama Parikrama", ru: "Навадвип Дхама Парикрама" },
    patterns: [/навадвип/i, /navadvip/i, /парикрам/i, /parikram/i]
  }
];

function currentPeriod() {
  const now = new Date();
  const start = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}-01`;
  const endDate = new Date(Date.UTC(now.getFullYear(), now.getMonth() + 1, 0));
  const end = `${endDate.getUTCFullYear()}-${String(endDate.getUTCMonth() + 1).padStart(2, "0")}-${String(endDate.getUTCDate()).padStart(2, "0")}`;
  return { start, end };
}

function queryValue(...names) {
  for (const name of names) {
    if (!URL_PARAMS.has(name)) continue;
    const value = URL_PARAMS.get(name)?.trim();
    if (value) return value;
  }
  return null;
}

function queryBoolean(...names) {
  const value = queryValue(...names);
  if (value === null) return null;
  if (["1", "true", "yes", "y", "on"].includes(value.toLowerCase())) return true;
  if (["0", "false", "no", "n", "off"].includes(value.toLowerCase())) return false;
  return null;
}

function queryIsoDate(...names) {
  const value = queryValue(...names);
  return value && isIsoDate(value) ? value : null;
}

function queryLocationId() {
  const value = queryValue("location", "loc", "place", "city");
  if (!value) return null;
  const normalized = value.toLowerCase();
  return LOCATIONS.find((location) => location.id.toLowerCase() === normalized)?.id || null;
}

function queryLanguage() {
  const value = queryValue("lang", "language")?.toLowerCase();
  return ["ru", "en"].includes(value) ? value : null;
}

function queryTheme() {
  const value = queryValue("theme")?.toLowerCase();
  if (value === "dark") return "night";
  if (value === "serpia") return "sepia";
  return ["day", "night", "sepia"].includes(value) ? value : null;
}

function queryFontSize() {
  const value = queryValue("font", "fontSize", "font-size")?.toLowerCase();
  return ["normal", "large", "xlarge"].includes(value) ? value : null;
}

function queryDisplayMode() {
  const value = queryValue("mode", "display", "layout")?.toLowerCase();
  if (value === "compact") return true;
  if (value === "full") return false;
  return null;
}

function queryPeriodForLocation(location, fallback = currentPeriod()) {
  const from = queryIsoDate("from", "start");
  const to = queryIsoDate("to", "end");
  if (from || to) return normalizePeriod({ start: from || fallback.start, end: to || from || fallback.end });

  const date = queryIsoDate("date") || fallback.start;
  const year = Number(queryValue("year") || date.slice(0, 4));
  const monthValue = queryValue("month");
  const period = queryValue("period", "range", "view")?.toLowerCase();

  if (monthValue) {
    const monthMatch = monthValue.match(/^(\d{4})-(\d{2})$/);
    const month = monthMatch ? Number(monthMatch[2]) : Number(monthValue);
    const monthYear = monthMatch ? Number(monthMatch[1]) : year;
    if (monthYear >= 1800 && monthYear <= 2200 && month >= 1 && month <= 12) {
      return monthPeriod(monthYear, month);
    }
  }

  if (period === "year" && year >= 1800 && year <= 2200) {
    return { start: `${year}-01-01`, end: `${year}-12-31` };
  }

  if (period === "week") {
    const dayOfWeek = weekdayOfIsoDate(date);
    const startDay = weekStartForLocation(location);
    const startOffset = -((dayOfWeek - startDay + 7) % 7);
    const start = shiftIsoDateByDays(date, startOffset);
    return { start, end: shiftIsoDateByDays(start, 6) };
  }

  if (period === "month" || queryIsoDate("date")) {
    const [dateYear, dateMonth] = date.split("-").map(Number);
    return monthPeriod(dateYear, dateMonth);
  }

  if (queryValue("year") && year >= 1800 && year <= 2200) {
    return { start: `${year}-01-01`, end: `${year}-12-31` };
  }

  return fallback;
}

function monthPeriod(year, month) {
  const start = `${year}-${String(month).padStart(2, "0")}-01`;
  const end = isoDateFromDate(new Date(Date.UTC(year, month, 0)));
  return { start, end };
}

function normalizePeriod(period) {
  const start = isIsoDate(period.start) ? period.start : currentPeriod().start;
  const end = isIsoDate(period.end) ? period.end : start;
  return start <= end ? { start, end } : { start: end, end: start };
}

function currentIsoDate() {
  const now = new Date();
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}-${String(now.getDate()).padStart(2, "0")}`;
}

function eventClass(event) {
  if (event.type === "ekadashi") return "ekadashi";
  if (event.type === "ekadashi_notice") return "notice ekadashi-notice";
  if (event.type === "parana") return "parana";
  if (event.type === "purushottama_boundary") return "purushottama";
  if (event.type === "festival" || event.type === "divine_appearance") return "festival";
  if (event.type === "vaishnava_appearance" || event.type === "vaishnava_disappearance") return "vaishnava";
  if (event.type === "deity_installation" || event.type === "temple_opening" || event.category === "deity_temple") return "deity";
  return "";
}

function eventFilterType(event) {
  if (event.type === "ekadashi" || event.type === "ekadashi_notice") return "ekadashi";
  if (event.type === "parana") return "parana";
  if (event.type === "purushottama_boundary") return "purushottama";
  if (event.type === "divine_appearance") return "divineAppearance";
  if (event.type === "vaishnava_appearance") return "vaishnavaAppearance";
  if (event.type === "vaishnava_disappearance") return "vaishnavaDisappearance";
  if (event.type === "deity_installation" || event.type === "temple_opening" || event.category === "deity_temple") return "deityTemple";
  return "festival";
}

function selectedEventFilters() {
  return new Set([...eventFilterSelect.selectedOptions].map((option) => option.value));
}

function setEventFilter(value, selected) {
  const option = [...eventFilterSelect.options].find((item) => item.value === value);
  if (!option) return;
  option.selected = selected;
  renderEventFilterChips();
  renderCalendar();
}

function visibleEventsForDay(day) {
  const filters = selectedEventFilters();
  return day.events.filter((event) => filters.has(eventFilterType(event)));
}

function eventLabel(event) {
  if (event.type === "ekadashi_notice") return localizeEventName(event);
  if (event.type === "ekadashi") {
    const reason = ekadashiReasonLabel(event.classification);
    return reason ? `${localizeEventName(event)} (${reason})` : localizeEventName(event);
  }
  if (event.type === "parana") {
    const hasWindow = event.parana.start !== "not implemented" && event.parana.preferred_end !== "not implemented";
    if (!hasWindow) return `${localizeEventName(event)}: ${tr("calculationPending")}`;
    if (event.parana.preferred_end === "not available") {
      return `${tr("parana")}: ${tr("start").toLowerCase()} ${event.parana.start}; ${tr("oneFifthEnd").toLowerCase()} ${localizeAvailability(event.parana.one_fifth_end)}`;
    }
    return `${tr("parana")}: ${event.parana.start}-${event.parana.preferred_end}`;
  }
  return localizeEventName(event);
}

function ekadashiParanaPreview(event, timezone) {
  if (event.type !== "ekadashi" || !event.parana) return "";
  const start = event.parana.start ? calendarTime(event.parana.start, timezone) : "";
  const preferredEnd = event.parana.preferred_end ? calendarTime(event.parana.preferred_end, timezone) : "";
  const oneFifthEnd = event.parana.one_fifth_end ? calendarTime(event.parana.one_fifth_end, timezone) : "";
  if (start && preferredEnd) return `${tr("paranaTomorrow")}: ${start}-${preferredEnd}`;
  if (start && oneFifthEnd) return `${tr("paranaTomorrowStart")} ${start}; ${tr("oneFifthEnd").toLowerCase()} ${oneFifthEnd}`;
  return "";
}

function renderEkadashiParanaPreview(events, timezone) {
  const previews = events.map((event) => ekadashiParanaPreview(event, timezone)).filter(Boolean);
  if (!previews.length) return "";
  return `
    <div class="ekadashi-parana-preview">
      ${previews.map((line) => `<strong>${line}</strong>`).join("")}
    </div>
  `;
}

function renderDetails(day, options = {}) {
  selectedDate = day.date;
  document.querySelectorAll(".day, .compact-day").forEach((element) => {
    element.classList.toggle("is-selected", element.dataset.date === selectedDate);
  });
  const model = viewModelForDay(day);
  model.events = visibleEventsForDay(day);
  const ekadashiEvents = model.events.filter((event) => event.type === "ekadashi");
  const ekadashiCalculationEvents = model.events.filter((event) => event.type === "ekadashi" || event.type === "ekadashi_notice");
  const paranaEvents = model.events.filter((event) => event.type === "parana");
  const detailEvents = model.events.filter((event) => event.type !== "parana");
  dayEventsBlock.innerHTML = `
    <div class="selected-day-events-block">
      ${renderParanaPanel(paranaEvents)}
      ${detailEvents.length ? renderEventDetails(detailEvents) : paranaEvents.length ? "" : `<div class="events-empty">${tr("noEvents")}</div>`}
    </div>
  `;
  dayDetails.innerHTML = `
    ${renderEkadashiParanaPreview(ekadashiEvents, day.location.timezone)}
    ${renderSanskritTermsHelp()}
    <details id="selectedDayPanel" class="collapsible-panel selected-day-collapsible" ${options.scrollToDetails || options.scrollToEventDetails || options.openSelectedDay ? "open" : ""}>
      <summary>
        <span>${tr("selectedDay")}</span>
        <span class="collapse-icon" aria-hidden="true"></span>
      </summary>
      <section class="selected-day-panel">
        <div class="compact-detail-grid">
          <div class="compact-detail-card compact-detail-card-wide">
            <span>${tr("gregorianDate")}</span>
            <strong>${gregorianLong(model.date)}</strong>
            <small>${tr("isoDate")}: ${model.date}</small>
          </div>
          <div class="compact-detail-card compact-detail-card-wide">
            <span>${tr("panchangDate")}</span>
            <strong>${tr("gaurabdaYear")} ${gaurabdaYearForDay(day)} · ${localizeMasa(model.masa)}</strong>
            <small>${localizeTithi(model.tithi)} · ${tr("vedicWeekday")}: ${vedicWeekdayForIsoDate(model.date)} · ${tr("tithiEnds")}: ${model.tithiEnd} · ${tr("tithiAngle")}: ${model.angle} deg</small>
          </div>
          <div class="compact-detail-card">
            <span>${tr("sun")}</span>
            <strong>${model.sunrise}-${model.sunset}</strong>
            <small>${tr("arunodaya")}: ${model.arunodaya}</small>
          </div>
          <div class="compact-detail-card">
            <span>${tr("moon")}</span>
            ${renderMoonEventList(day, model)}
            <small>${tr("moonAngle")}: ${model.moonAngle} deg</small>
          </div>
        </div>
        ${renderTithiMuhurtaPanel(day, model)}
    ${
      ekadashiEvents.length
        ? `<div class="ekadashi-panel">
            <span>${tr("ekadashiName")}</span>
            <strong>${ekadashiEvents.map((event) => localizeEventName(event)).join(", ")}</strong>
            <p>${ekadashiEvents.map((event) => localizeEventShortDescription(event)).filter(Boolean).join(" ")}</p>
            <small>${ekadashiEvents.map((event) => ekadashiDetailLine(event)).join(" | ")}</small>
          </div>`
        : ""
    }
        ${renderCalculationDetails(day, model, ekadashiCalculationEvents, paranaEvents)}
      </section>
    </details>
  `;
  if (options.scrollToEventDetails) {
    requestAnimationFrame(() => {
      const target = document.querySelector(".event-details-panel") || document.querySelector(".details");
      target?.scrollIntoView({ behavior: "smooth", block: "center" });
      target?.focus?.({ preventScroll: true });
    });
  } else if (options.scrollToDetails) {
    requestAnimationFrame(() => {
      dayDetails.closest(".details")?.scrollIntoView({ behavior: "smooth", block: "start" });
    });
  }
}

function renderParanaPanel(paranaEvents) {
  if (!paranaEvents.length) return "";
  return `
    <div class="parana-panel">
      <span>${tr("paranaTime")}</span>
      ${paranaEvents
        .map(
          (event) => `
            <strong>${localizeEventName(event)}</strong>
            <dl>
              <div><dt>${tr("start")}</dt><dd>${event.parana.start}</dd></div>
              <div><dt>${tr("preferredEnd")}</dt><dd>${localizeAvailability(event.parana.preferred_end)}</dd></div>
              <div><dt>${tr("oneFifthEnd")}</dt><dd>${localizeAvailability(event.parana.one_fifth_end)}</dd></div>
            </dl>
            <small>${localizeEventDescription(event)}</small>
          `
        )
        .join("")}
    </div>
  `;
}

function moonEventsForDay(day, model) {
  const moonset = day.astronomy.moonset_after_moonrise || day.astronomy.moonset;
  return [
    {
      type: "moonrise",
      date: day.astronomy.moonrise,
      full: model?.moonriseFull,
      time: calendarTimeOrDash(day.astronomy.moonrise, day.location.timezone),
      label: tr("moonrise"),
      icon: "↑"
    },
    {
      type: "moonset",
      date: moonset,
      full: model?.moonsetFull,
      time: calendarTimeOrDash(moonset, day.location.timezone),
      label: tr("moonset"),
      icon: "↓"
    }
  ];
}

function renderMoonEventList(day, model) {
  return `
    <strong class="moon-event-list">
      ${moonEventsForDay(day, model)
        .map((event) => `<span>${event.label}: ${event.full || event.time}</span>`)
        .join("")}
    </strong>
  `;
}

function renderMoonTimesInline(day, location) {
  return moonEventsForDay(day)
    .map((event) => `${event.icon}${calendarTimeOrDash(event.date, location.timezone)}`)
    .join(" · ");
}

function renderTithiMuhurtaPanel(day, model) {
  const record = tithiMuhurtaForNumber(day.lunar.tithi_at_sunrise.number);
  const nakshatra = nakshatraJyotishForNumber(day.lunar.nakshatra_at_sunrise.number);
  if (!record && !nakshatra) return "";
  return `
    <section class="tithi-muhurta-panel">
      <div class="tithi-muhurta-header">
        <span>${tr("jyotishPanel")}</span>
        <strong>${localizeTithi(model.tithi)} · ${localizeNakshatra(day.lunar.nakshatra_at_sunrise.name)}</strong>
        <small>${tr("nakshatraAtSunrise")}: ${localizeNakshatra(day.lunar.nakshatra_at_sunrise.name)} · ${tr("nakshatraPada")}: ${day.lunar.nakshatra_at_sunrise.pada}</small>
      </div>
      ${record ? renderTithiJyotishSection(record, model) : ""}
      ${nakshatra ? renderNakshatraJyotishSection(day, nakshatra) : ""}
      ${renderAmritaMahendraSection(day)}
    </section>
  `;
}

function renderAmritaMahendraSection(day) {
  const data = day.jyotish?.amrita_mahendra;
  const source = AMRITA_MAHENDRA_SOURCE.i18n?.[currentLanguage] || AMRITA_MAHENDRA_SOURCE.i18n.en;
  if (!data) return renderYogaResearchNote(source);
  return `
    <div class="jyotish-section amrita-mahendra-section">
      <h4>${source.title}</h4>
      <div class="amrita-mahendra-grid">
        ${renderYogaWindowGroup(tr("amritaYogaTerm"), tr("yogaDaytime"), data.amritaDay, day.location.timezone)}
        ${renderYogaWindowGroup(tr("amritaYogaTerm"), tr("yogaNighttime"), data.amritaNight, day.location.timezone)}
        ${renderYogaWindowGroup(tr("mahendraYogaTerm"), tr("yogaDaytime"), data.mahendraDay, day.location.timezone)}
        ${renderYogaWindowGroup(tr("mahendraYogaTerm"), tr("yogaNighttime"), data.mahendraNight, day.location.timezone)}
      </div>
      <aside class="jyotish-research-note">
        <strong>${source.summary}</strong>
        ${renderYogaBasis(data.basis)}
        <small>${tr("yogaCandidateStatus")}: ${source.status}</small>
      </aside>
    </div>
  `;
}

function renderYogaBasis(basis) {
  if (!basis) return "";
  const items = [
    basis.bengaliSolarMonth,
    basis.monthGroup,
    basis.weekday,
    basis.dayPattern ? `${tr("yogaDaytime")}: ${basis.dayPattern}` : null,
    basis.nightPattern ? `${tr("yogaNighttime")}: ${basis.nightPattern}` : null
  ].filter(Boolean);
  return items.length ? `<small>${items.join(" · ")}</small>` : "";
}

function renderYogaWindowGroup(title, period, ranges, timezone) {
  const values = ranges?.length ? ranges.map((range) => yogaRangeText(range, timezone)).join(", ") : tr("noYogaWindows");
  return `
    <div class="yoga-window-card">
      <span>${title} · ${period}</span>
      <strong>${values}</strong>
    </div>
  `;
}

function yogaRangeText(range, timezone) {
  return `${calendarTime(range.start, timezone)}-${calendarTime(range.end, timezone)}`;
}

function renderYogaResearchNote(source = AMRITA_MAHENDRA_SOURCE.i18n.en) {
  return `
    <aside class="jyotish-research-note">
      <strong>${source.title || tr("yogaResearchNoteTitle")}</strong>
      <span>${tr("yogaResearchNoteDescription")}</span>
    </aside>
  `;
}

function renderTithiJyotishSection(record, model) {
  const text = record.i18n?.[currentLanguage] || record.i18n.en;
  return `
    <div class="jyotish-section">
      <h4>${tr("tithiJyotisha")}: ${localizeTithi(model.tithi)}</h4>
      <div class="tithi-muhurta-timing">
        <div><span>${tr("tithiStarts")}</span><strong>${model.tithiStartFull}</strong></div>
        <div><span>${tr("tithiEnds")}</span><strong>${model.tithiEndFull}</strong></div>
      </div>
      <p>${text.summary}</p>
      ${renderMuhurtaActionGrid(text.plus, text.minus)}
    </div>
  `;
}

function renderNakshatraJyotishSection(day, nakshatra) {
  const groupText = nakshatra.groupInfo.i18n?.[currentLanguage] || nakshatra.groupInfo.i18n.en;
  const nameText = nakshatra.i18n?.[currentLanguage] || nakshatra.i18n.en;
  const technical = nakshatra.technical || {};
  return `
    <div class="jyotish-section">
      <h4>${tr("nakshatraJyotisha")}: ${nameText.name}</h4>
      <div class="nakshatra-meta-line">
        <span>${tr("muhurtaGroup")}: <strong>${groupText.name}</strong></span>
        <span>${tr("nakshatraPada")}: <strong>${day.lunar.nakshatra_at_sunrise.pada}</strong></span>
        <span>${tr("nakshatraSector")}: <strong>${nakshatraSector(nakshatra.number)}</strong></span>
        <span>${tr("nakshatraRuler")}: <strong>${localizedTechnical(technical.ruler)}</strong></span>
      </div>
      <p>${groupText.summary}</p>
      <div class="nakshatra-technical-line">
        <span>${tr("nakshatraSymbol")}: ${localizedTechnical(technical.symbol)}</span>
        <span>${tr("nakshatraDeity")}: ${localizedTechnical(technical.deity)}</span>
      </div>
      ${renderMuhurtaActionGrid(groupText.plus, groupText.minus)}
    </div>
  `;
}

function renderMuhurtaActionGrid(plus, minus) {
  return `
    <div class="tithi-muhurta-actions">
      <div class="muhurta-plus">
        <span aria-hidden="true">+</span>
        <section>
          <strong>${tr("favorableActions")}</strong>
          <ul>${renderMuhurtaItems(plus)}</ul>
        </section>
      </div>
      <div class="muhurta-minus">
        <span aria-hidden="true">-</span>
        <section>
          <strong>${tr("unfavorableActions")}</strong>
          <ul>${renderMuhurtaItems(minus)}</ul>
        </section>
      </div>
    </div>
  `;
}

function localizedTechnical(value) {
  return value?.[currentLanguage] || value?.en || "";
}

function nakshatraSector(number) {
  const start = (number - 1) * (360 / 27);
  const end = number * (360 / 27);
  return `${formatNakshatraDegree(start)}-${formatNakshatraDegree(end)}`;
}

function formatNakshatraDegree(value) {
  const degrees = Math.floor(value);
  const minutes = Math.round((value - degrees) * 60);
  if (minutes === 60) return `${degrees + 1}°00'`;
  return `${degrees}°${String(minutes).padStart(2, "0")}'`;
}

function renderMuhurtaItems(items = []) {
  return items.map((item) => `<li>${item}</li>`).join("");
}

function localizeMuhurtaEvaluation(value) {
  const map = {
    excellent: tr("evaluationExcellent"),
    good: tr("evaluationGood"),
    conditional: tr("evaluationConditional"),
    avoid: tr("evaluationAvoid"),
    spiritual_only: tr("evaluationSpiritualOnly")
  };
  return map[value] || value;
}

function renderCalculationDetails(day, model, ekadashiEvents, paranaEvents) {
  const baseRows = [
    [tr("sunrise"), model.sunrise],
    [tr("arunodaya"), model.arunodaya],
    [tr("tithiSunrise"), localizeTithi(model.tithi)],
    [tr("tithiAtArunodaya"), localizeTithi(model.arunodayaTithi)],
    [tr("tithiStarts"), model.tithiStartFull],
    [tr("tithiEnds"), model.tithiEndFull],
    [tr("tithiAngle"), `${model.angle} deg`],
    [tr("calculationEngine"), tr("diagnostic")],
    [tr("panjikaSource"), renderPanjikaDocLink()]
  ];
  const ekadashiRows = ekadashiEvents.flatMap((event) => [
    [tr("ekadashiName"), localizeEventName(event)],
    [tr("ekadashiRule"), localizeClassification(event.diagnostics?.rule_applied || event.classification || event.fast_day_type || "standard")],
    [tr("shiftReason"), ekadashiCalculationExplanation(event)],
    [tr("fastDate"), event.fast_date || event.diagnostics?.shifted_fast_date || ""],
    event.candidate_no_fast_reason
      ? [tr("noFast"), localizeClassification(event.candidate_no_fast_reason)]
      : null
  ]).filter(Boolean);
  const shiftRows = ekadashiEvents.flatMap((event) => renderShiftDiagnosticRows(event, day.location.timezone));
  const ekadashiParanaRows = ekadashiEvents.flatMap((event) => {
    const diagnostics = event.parana?.diagnostics || {};
    return [
      [tr("paranaFormula"), event.parana_type ? localizeClassification(event.parana_type) : ""],
      [tr("dvadashiStart"), diagnosticTime(diagnostics.dvadashi_start, day.location.timezone)],
      [tr("hariVasaraEnd"), diagnosticTime(diagnostics.hari_vasara_end, day.location.timezone)],
      [tr("dvadashiEnd"), diagnosticTime(diagnostics.dvadashi_end, day.location.timezone)],
      [tr("preferredEnd"), diagnosticTime(diagnostics.pratah_end, day.location.timezone)],
      [tr("oneFifthEnd"), diagnosticTime(diagnostics.one_fifth_end, day.location.timezone)]
    ].filter(([, value]) => value);
  });
  const paranaRows = paranaEvents.flatMap((event) => [
    [tr("parana"), localizeEventName(event)],
    [tr("start"), localizeAvailability(event.parana?.start)],
    [tr("preferredEnd"), localizeAvailability(event.parana?.preferred_end)],
    [tr("oneFifthEnd"), localizeAvailability(event.parana?.one_fifth_end)],
    [tr("latestEnd"), localizeAvailability(event.parana?.absolute_end)]
  ]);

  const festivalRows = (day.events || []).filter((event) => event.match).flatMap((event) => festivalMatchRows(event, day.location.timezone));

  return `
    <details class="diagnostic diagnostic-panel">
      <summary>${tr("calculationDetails")}</summary>
      <dl class="diagnostic-grid">
        ${renderDiagnosticRows([...baseRows, ...ekadashiRows, ...shiftRows, ...ekadashiParanaRows, ...paranaRows, ...festivalRows])}
      </dl>
    </details>
  `;
}

// Calculation-details rows explaining why a rule-matched festival sits on
// this day - reads the `match` trace calendar-engine attaches from the
// matcher's own decision (js/event-matcher.js eventMatchReason).
function festivalMatchRows(event, timezone) {
  const match = event.match;
  const ru = currentLanguage === "ru";
  const shortDate = (iso) => (iso ? `${iso.slice(8, 10)}.${iso.slice(5, 7)}` : "");
  const name = localizeEventName(event);
  if (match.reason === "anchor") {
    const anchorName = localizeEventName(match.anchor_event || {});
    const offset = match.offset_days;
    const n = Math.abs(offset);
    const ruDays = n % 10 === 1 && n % 100 !== 11 ? "день" : [2, 3, 4].includes(n % 10) && ![12, 13, 14].includes(n % 100) ? "дня" : "дней";
    const offsetText = offset === 0 ? (ru ? "в тот же день" : "on the same day") : `${offset > 0 ? "+" : "−"}${n} ${ru ? ruDays : n === 1 ? "day" : "days"}`;
    return [
      [tr("festivalEvent"), name],
      [
        tr("festivalConclusion"),
        ru
          ? `Дата считается от события «${anchorName}» (${shortDate(match.anchor_date)}): ${offsetText}.`
          : `Dated from “${anchorName}” (${shortDate(match.anchor_date)}): ${offsetText}.`
      ]
    ];
  }
  const tithiLabel = event.tithi === "Purnima" || event.tithi === "Amavasya" ? event.tithi : `${event.paksha} ${event.tithi}`;
  const masaLabel = event.gaudiya_masa ? `${event.gaudiya_masa} masa` : event.masa || "";
  const timing =
    event.timing_rule === "noon_based"
      ? ru ? "в полдень" : "at noon"
      : event.timing_rule === "midnight_based"
        ? ru ? "в полночь" : "at midnight"
        : ru ? "на восходе" : "at sunrise";
  const tithi = localizeTithi(tithiLabel);
  const interval = match.tithi_start && match.tithi_end ? `${tithi}: ${diagnosticDateTime(match.tithi_start, timezone)} → ${diagnosticDateTime(match.tithi_end, timezone)}` : "";
  const sunrises = (match.days || [])
    .map((d) => {
      const line = `${shortDate(d.date)} ${calendarTime(d.sunrise, timezone)} — ${localizeTithi(d.tithi)} · ${localizeMasa(`${d.masa} masa`)}`;
      return d.date === match.matched_date ? `<strong>${line}</strong>` : line;
    })
    .join("<br>");
  const days = match.days || [];
  const prev = days[0];
  const next = days[days.length - 1];
  const reasons = {
    sunrise: ru ? `На восходе этого дня стоит ${tithi} — праздник ставится на этот день.` : `${tithi} stands at this day's sunrise, so the festival is observed today.`,
    vriddhi_first: ru
      ? `${tithi} стоит на двух восходах подряд (вриддхи) — праздник ставится на первый из них.`
      : `${tithi} stands at two consecutive sunrises (vriddhi); the festival goes to the first of them.`,
    ksaya_next_day: ru
      ? `${tithi} не застаёт ни одного восхода (кшая): начинается после восхода ${shortDate(prev?.date)} и заканчивается до восхода этого дня. По правилу GCAL праздник переносится на следующий день — этот.`
      : `${tithi} touches no sunrise (ksaya): it begins after the ${shortDate(prev?.date)} sunrise and ends before this day's sunrise. By the GCAL rule the festival moves to the following day — this one.`,
    ksaya_masa_boundary: ru
      ? `${tithi} не застаёт ни одного восхода (кшая). Обычно праздник переносится на следующий день, но ${shortDate(next?.date)} — уже ${localizeMasa(`${next?.masa} masa`)}. Поэтому праздник остаётся на день, когда ${tithi} начинается, — как в календаре Шри Чайтанья Сарасват Матха.`
      : `${tithi} touches no sunrise (ksaya). It would normally move to the next day, but ${shortDate(next?.date)} already belongs to ${next?.masa} masa, so the festival stays on the day ${tithi} begins — as in the Sri Chaitanya Saraswat Math calendar.`,
    noon_based: ru ? `Правило по полудню: в 12:00 этого дня стоит ${localizeTithi(match.rule_time_tithi || tithiLabel)}.` : `Noon rule: ${match.rule_time_tithi || tithiLabel} stands at 12:00 on this day.`,
    midnight_based: ru ? `Правило по полуночи: в 00:00 этого дня стоит ${localizeTithi(match.rule_time_tithi || tithiLabel)}.` : `Midnight rule: ${match.rule_time_tithi || tithiLabel} stands at 00:00 on this day.`,
    special: ru
      ? "День выбран особой процедурой для этого праздника (учитывает кшаю, вриддхи и соседние дни), а не общей таблицей."
      : "This day is chosen by the festival's own procedure (accounting for ksaya, vriddhi and neighbouring days), not by the generic table."
  };
  let conclusion = reasons[match.reason] || "";
  if (match.offset_days) {
    conclusion += ru
      ? ` Затем праздник сдвигается на ${match.offset_days} дн. от дня совпадения (${shortDate(match.matched_date)}).`
      : ` It is then shifted by ${match.offset_days} day(s) from the matched day (${shortDate(match.matched_date)}).`;
  }
  return [
    [tr("festivalEvent"), name],
    [tr("festivalRule"), `${localizeMasa(masaLabel)} · ${tithi} · ${timing}`],
    [tr("festivalTithi"), interval],
    [tr("festivalSunrises"), sunrises],
    [tr("festivalConclusion"), conclusion]
  ];
}

function renderShiftDiagnosticRows(event, timezone) {
  const transfer = event.diagnostics?.transfer;
  if (!transfer) return [];
  if (transfer.type === "paksavardhini") {
    const tithiName = localizeTithi(transfer.target_tithi_name || "");
    const interval = [diagnosticDateTime(transfer.target_tithi_start, timezone), diagnosticDateTime(transfer.target_tithi_end, timezone)]
      .filter(Boolean)
      .join(" - ");
    return [
      [tr("shiftCalculation"), localizeClassification("paksavardhini_mahadvadashi")],
      [tr("checkedTithi"), `${tithiName} (#${transfer.target_tithi_number})`],
      [tr("tithiInterval"), interval],
      [tr("firstSunrise"), `${transfer.first_sunrise_date}: ${diagnosticDateTime(transfer.first_sunrise, timezone)} · ${localizeTithi(transfer.first_sunrise_tithi)}`],
      [tr("secondSunrise"), `${transfer.second_sunrise_date}: ${diagnosticDateTime(transfer.second_sunrise, timezone)} · ${localizeTithi(transfer.second_sunrise_tithi)}`]
    ];
  }
  return [];
}

function renderDiagnosticRows(rows) {
  return rows
    .filter(([, value]) => value !== undefined && value !== null && value !== "")
    .map(([label, value]) => `<div><dt>${label}</dt><dd>${value}</dd></div>`)
    .join("");
}

function renderPanjikaDocLink() {
  const paths =
    currentLanguage === "ru"
      ? {
          html: "docs/panjika/Ponjika_Sri_Gourabda_540_RU_full.html",
          docx: "docs/panjika/Sri_Navadvipa_Panjika_Gaurabda_540_RU_v2.docx"
        }
      : {
          html: "docs/panjika/Ponjika_Sri_Gourabda_540_EN_full.html",
          docx: "docs/panjika/Sri_Navadvipa_Panjika_Gaurabda_540_EN_v2.docx"
        };
  return `
    <span class="diagnostic-links">
      <a class="diagnostic-link" href="${paths.html}" target="_blank" rel="noopener">${tr("openPanjikaHtml")}</a>
      <a class="diagnostic-link" href="${paths.docx}" target="_blank" rel="noopener">${tr("openPanjikaDocx")}</a>
    </span>
  `;
}

function diagnosticTime(value, timezone) {
  if (!value) return "";
  if (value instanceof Date) return calendarTime(value, timezone);
  return String(value);
}

function diagnosticDateTime(value, timezone) {
  if (!value) return "";
  if (value instanceof Date) return formatDateTime(value, timezone);
  return String(value);
}

function renderSanskritTermsHelp() {
  const terms = [
    ["jyotishTerm", "jyotishTermDescription"],
    ["varaTerm", "varaTermDescription"],
    ["masaTerm", "masaTermDescription"],
    ["pakshaTerm", "pakshaTermDescription"],
    ["tithiTerm", "tithiTermDescription"],
    ["nakshatraTerm", "nakshatraTermDescription"],
    ["padaTerm", "padaTermDescription"],
    ["amritaYogaTerm", "amritaYogaTermDescription"],
    ["mahendraYogaTerm", "mahendraYogaTermDescription"],
    ["vakraYogaTerm", "vakraYogaTermDescription"],
    ["shunyaYogaTerm", "shunyaYogaTermDescription"],
    ["siderealLongitudeTerm", "siderealLongitudeTermDescription"],
    ["grahaRulerTerm", "grahaRulerTermDescription"],
    ["pratipatTerm", "pratipatTermDescription"],
    ["amavasyaTerm", "amavasyaTermDescription"],
    ["arunodayaTerm", "arunodayaTermDescription"],
    ["paranaTerm", "paranaTermDescription"]
  ];
  return `
    <details class="terms-help">
      <summary aria-label="${tr("termsHelp")}" title="${tr("termsHelp")}">
        <span aria-hidden="true">i</span>
      </summary>
      <dl>
        ${terms.map(([term, description]) => `<div><dt>${tr(term)}</dt><dd>${tr(description)}</dd></div>`).join("")}
      </dl>
    </details>
  `;
}

function renderCalendar() {
  normalizePeriodInputs();
  if (!ensureRenderablePeriod()) return;
  const location = selectedCalendarLocation();
  if (!gpsLocationOverride) locationSelect.value = location.id;
  syncCalendarPicker();
  const calendar = generateCalendarRange(periodFromInput.value, periodToInput.value, location, RULES, EVENTS);

  renderMasaNotice(calendar.days);
  calendarHeader.innerHTML = "";
  calendarGrid.innerHTML = "";
  calendarGrid.classList.add("is-range");
  calendarGrid.classList.toggle("is-compact", compactViewInput.checked);

  const today = currentIsoDate();
  const visibleDays =
    eventsOnlyInput.checked && !compactViewInput.checked
      ? calendar.days.filter((day) => visibleEventsForDay(day).length > 0)
      : calendar.days;
  calendarTitle.textContent = periodTitle(periodFromInput.value, periodToInput.value);
  calendarStatus.textContent = "";
  if (!visibleDays.length) {
    calendarGrid.innerHTML = `<div class="calendar-loading">${tr("noEventDays")}</div>`;
    dayEventsBlock.textContent = tr("selectDay");
    dayDetails.textContent = "";
    return;
  }

  const monthGroups = [...groupDaysByMonth(visibleDays)];
  const showMonthSectionTitles = monthGroups.length > 1;
  for (const [monthKey, days] of monthGroups) {
    const section = document.createElement("section");
    section.className = `month-section${eventsOnlyInput.checked && !compactViewInput.checked ? " is-event-list" : ""}${compactViewInput.checked ? " is-compact" : ""}`;
    section.innerHTML = `
      ${showMonthSectionTitles ? `<h3 class="month-section-title">${capitalizeFirst(monthTitle(Number(monthKey.slice(0, 4)), Number(monthKey.slice(5, 7))))}</h3>` : ""}
      <div class="calendar-header">${orderedWeekdays(location).map((label) => `<span>${label}</span>`).join("")}</div>
      <div class="month-section-grid"></div>
    `;
    const grid = section.querySelector(".month-section-grid");
    if (!eventsOnlyInput.checked || compactViewInput.checked) {
      for (let i = 0; i < weekdayOffsetForLocation(days[0].date, location); i += 1) {
        const spacer = document.createElement("div");
        spacer.className = "day-spacer";
        grid.append(spacer);
      }
    }
    for (const day of days) {
      grid.append(compactViewInput.checked ? renderCompactDayButton(day, today) : renderDayButton(day, today, location));
    }
    calendarGrid.append(section);
  }

  const preferredDay = preferredSelectedDate ? visibleDays.find((day) => day.date === preferredSelectedDate) : null;
  preferredSelectedDate = null;
  const todayInView = visibleDays.find((day) => day.date === today);
  const firstCurrentDay = visibleDays[0];
  if (preferredDay) renderDetails(preferredDay);
  else if (todayInView) renderDetails(todayInView);
  else if (firstCurrentDay) renderDetails(firstCurrentDay);
  if (pendingScrollTarget) {
    const targetSelector = pendingScrollTarget;
    pendingScrollTarget = null;
    requestAnimationFrame(() => {
      const target = document.querySelector(targetSelector);
      target?.scrollIntoView({ behavior: "smooth", block: "start" });
      target?.focus?.({ preventScroll: true });
    });
  }
}

function exportCurrentCalendarIcs() {
  normalizePeriodInputs();
  if (!ensureRenderablePeriod()) return;
  const location = selectedCalendarLocation();
  const calendar = generateCalendarRange(periodFromInput.value, periodToInput.value, location, RULES, EVENTS);
  const entries = [];

  for (const day of calendar.days) {
    for (const event of visibleEventsForDay(day)) {
      entries.push({ day, event });
    }
  }

  if (!entries.length) {
    calendarStatus.textContent = tr("noEventsToExport");
    return;
  }

  const ics = buildIcsCalendar(entries, location);
  const fileName = `vcalendar-${periodFromInput.value}-${periodToInput.value}-${location.id}.ics`;
  downloadTextFile(fileName, ics, "text/calendar;charset=utf-8");
  calendarStatus.textContent = `${tr("exportedCalendar")}: ${entries.length}`;
}

function buildIcsCalendar(entries, location) {
  const stamp = icsDateTimeUtc(new Date());
  const lines = [
    "BEGIN:VCALENDAR",
    "VERSION:2.0",
    "PRODID:-//vCalendar//Gaudiya Vaishnava Panchang//EN",
    "CALSCALE:GREGORIAN",
    "METHOD:PUBLISH",
    `X-WR-CALNAME:${icsEscape(`vCalendar ${periodFromInput.value} - ${periodToInput.value}`)}`,
    `X-WR-TIMEZONE:${icsEscape(location.timezone)}`
  ];

  entries.forEach(({ day, event }, index) => {
    lines.push(
      "BEGIN:VEVENT",
      `UID:${icsEscape(`${event.id || event.name}-${day.date}-${index}@vcalendar.local`)}`,
      `DTSTAMP:${stamp}`,
      `DTSTART;VALUE=DATE:${icsDate(day.date)}`,
      `DTEND;VALUE=DATE:${icsDate(shiftIsoDateByDays(day.date, 1))}`,
      `SUMMARY:${icsEscape(localizeEventName(event))}`,
      `DESCRIPTION:${icsEscape(icsEventDescription(day, event))}`,
      `LOCATION:${icsEscape(`${location.name} (${location.timezone})`)}`,
      event.source_url ? `URL:${icsEscape(event.source_url)}` : null,
      "END:VEVENT"
    );
  });

  lines.push("END:VCALENDAR");
  return lines.filter(Boolean).map(foldIcsLine).join("\r\n") + "\r\n";
}

function icsEventDescription(day, event) {
  const lines = [
    `${tr("gregorianDate")}: ${gregorianLong(day.date)}`,
    `${tr("masa")}: ${localizeMasa(day.masa.display_name)}`,
    `${tr("tithiSunrise")}: ${localizeTithi(day.lunar.tithi_at_sunrise.name)}`,
    `${tr("sun")}: ${calendarTime(day.astronomy.sunrise, day.location.timezone)}-${calendarTime(day.astronomy.sunset, day.location.timezone)}`
  ];

  if (event.type === "parana" && event.parana) {
    lines.push(
      `${tr("paranaTime")}: ${event.parana.start}-${localizeAvailability(event.parana.preferred_end)}`,
      `${tr("oneFifthEnd")}: ${localizeAvailability(event.parana.one_fifth_end)}`
    );
  }

  const description = stripHtml(localizeEventDescription(event));
  if (description) lines.push("", description);
  if (event.source_url) lines.push("", event.source_url);
  return lines.join("\n");
}

function icsDate(isoDate) {
  return isoDate.replaceAll("-", "");
}

function icsDateTimeUtc(date) {
  return date.toISOString().replace(/[-:]/g, "").replace(/\.\d{3}Z$/, "Z");
}

function icsEscape(value) {
  return String(value || "")
    .replaceAll("\\", "\\\\")
    .replaceAll("\r\n", "\n")
    .replaceAll("\r", "\n")
    .replaceAll("\n", "\\n")
    .replaceAll(";", "\\;")
    .replaceAll(",", "\\,");
}

function foldIcsLine(line) {
  const chunks = [];
  let remaining = line;
  while (remaining.length > 72) {
    chunks.push(remaining.slice(0, 72));
    remaining = ` ${remaining.slice(72)}`;
  }
  chunks.push(remaining);
  return chunks.join("\r\n");
}

function stripHtml(value) {
  return String(value || "").replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim();
}

function escapeHtml(value) {
  return String(value || "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#039;");
}

function renderInlineMarkdown(value) {
  return escapeHtml(value).replace(/\*\*([^*]+)\*\*/g, "<strong>$1</strong>");
}

function renderDescriptionMarkdown(value) {
  const lines = String(value || "").replaceAll("\r\n", "\n").split("\n");
  const blocks = [];
  let paragraph = [];
  let list = [];

  const flushParagraph = () => {
    if (!paragraph.length) return;
    blocks.push(`<p>${paragraph.map(renderInlineMarkdown).join("<br>")}</p>`);
    paragraph = [];
  };

  const flushList = () => {
    if (!list.length) return;
    blocks.push(`<ul>${list.map((item) => `<li>${renderInlineMarkdown(item)}</li>`).join("")}</ul>`);
    list = [];
  };

  for (const line of lines) {
    const trimmed = line.trim();
    if (!trimmed) {
      flushParagraph();
      flushList();
      continue;
    }
    const listMatch = trimmed.match(/^-\s+(.+)$/);
    if (listMatch) {
      flushParagraph();
      list.push(listMatch[1]);
      continue;
    }
    flushList();
    paragraph.push(trimmed);
  }

  flushParagraph();
  flushList();
  return blocks.join("");
}

function downloadTextFile(fileName, contents, type) {
  const blob = new Blob([contents], { type });
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = fileName;
  document.body.append(link);
  link.click();
  link.remove();
  URL.revokeObjectURL(url);
}

function renderDayButton(day, today, location) {
  const isToday = day.date === today;
  const isJumpTarget = jumpHighlightDates.has(day.date);
  const events = visibleEventsForDay(day);
  const button = document.createElement("button");
  button.type = "button";
  button.className = `day${isToday ? " is-today" : ""}${isJumpTarget ? " is-jump-target" : ""}`;
  button.dataset.date = day.date;
  button.innerHTML = `
    <div class="day-topline">
      <span class="gregorian-main">${gregorianDayLine(day.date)}</span>
      ${moonPhaseIcon(day)}
    </div>
    ${isToday ? `<div class="today-pill">${tr("today")}</div>` : ""}
    <div class="lunar-line">
      <span class="lunar-masa">${localizeMasaCompact(day.lunar.masa_display)}</span>
      <span class="lunar-tithi">${tithiDisplayLine(day)} ${tr("until")} ${tithiEndLabel(day)}</span>
    </div>
    <div class="times"><span class="time-icon" aria-label="${tr("sun")}">☀</span>${calendarTime(day.astronomy.sunrise, location.timezone)}-${calendarTime(day.astronomy.sunset, location.timezone)}</div>
    <div class="times"><span class="time-icon" aria-label="${tr("moon")}">☾</span>${renderMoonTimesInline(day, location)} · ${Math.round(day.lunar.tithi_angle_at_sunrise)}°</div>
    ${renderDayEventBadges(events, location.timezone)}
  `;
  button.addEventListener("click", () => renderDetails(day, { scrollToEventDetails: true }));
  return button;
}

function renderCompactDayButton(day, today) {
  const isToday = day.date === today;
  const isJumpTarget = jumpHighlightDates.has(day.date);
  const events = visibleEventsForDay(day);
  const tone = dayEventTone(events);
  const button = document.createElement("button");
  button.type = "button";
  button.className = `compact-day compact-${tone}${isToday ? " is-today" : ""}${isJumpTarget ? " is-jump-target" : ""}`;
  button.dataset.date = day.date;
  button.setAttribute("aria-label", `${gregorianLong(day.date)}${events.length ? `, ${events.map(eventLabel).join(", ")}` : ""}`);
  button.innerHTML = `
    <span class="compact-day-number">${Number(day.date.slice(8, 10))}</span>
    ${events.length ? `<span class="compact-event-dots" aria-hidden="true">${eventTones(events).slice(0, 3).map((item) => `<span class="compact-dot compact-${item}"></span>`).join("")}</span>` : ""}
  `;
  button.addEventListener("click", () => renderDetails(day, { scrollToDetails: true }));
  return button;
}

function dayEventTone(events) {
  return eventTones(events)[0] || "plain";
}

function eventTones(events) {
  const priority = ["ekadashi", "parana", "vaishnava", "festival", "deity", "purushottama", "notice"];
  const tones = new Set(
    events
      .map((event) => eventClass(event).split(" ")[0])
      .filter(Boolean)
  );
  return priority.filter((tone) => tones.has(tone));
}

function renderDayEventBadges(events, timezone) {
  const maxVisibleEvents = 2;
  const visible = events.slice(0, maxVisibleEvents);
  const hiddenCount = events.length - visible.length;
  return `
    <div class="events">
      ${visible
        .map((event) => {
          const paranaPreview = ekadashiParanaPreview(event, timezone);
          return `<div class="event ${eventClass(event)}"><span class="event-main">${eventLabel(event)}</span>${paranaPreview ? `<span class="event-subline">${paranaPreview}</span>` : ""}</div>`;
        })
        .join("")}
      ${hiddenCount > 0 ? `<div class="event-more">+${hiddenCount}</div>` : ""}
    </div>
  `;
}

function tithiDisplayLine(day) {
  const base = day.lunar.tithi_at_sunrise.name;
  const extraTithis = visibleEventsForDay(day)
    .map((event) => eventTithiName(event))
    .filter((tithiName) => tithiName && tithiName !== base);
  const uniqueExtraTithis = [...new Set(extraTithis)];
  return [base, ...uniqueExtraTithis].map((tithiName) => localizeTithi(tithiName)).join(" → ");
}

function eventTithiName(event) {
  if (!event.paksha || !event.tithi) return "";
  if (event.tithi === "Purnima" || event.tithi === "Amavasya") return event.tithi;
  return `${event.paksha} ${event.tithi}`;
}

function groupDaysByMonth(days) {
  const groups = new Map();
  for (const day of days) {
    const key = day.date.slice(0, 7);
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(day);
  }
  return groups;
}

function weekdayOfIsoDate(isoDate) {
  const [year, month, day] = isoDate.split("-").map(Number);
  return new Date(Date.UTC(year, month - 1, day)).getUTCDay();
}

function normalizePeriodInputs() {
  const fallback = currentPeriod();
  if (!isIsoDate(periodFromInput.value)) periodFromInput.value = fallback.start;
  if (!isIsoDate(periodToInput.value)) periodToInput.value = fallback.end;
  if (periodFromInput.value > periodToInput.value) {
    periodToInput.value = periodFromInput.value;
  }
}

function ensureRenderablePeriod() {
  if (daysBetweenInclusive(periodFromInput.value, periodToInput.value) <= MAX_RENDER_DAYS) return true;
  calendarGrid.innerHTML = `<div class="calendar-loading">${tr("periodTooLarge")}</div>`;
  calendarStatus.textContent = tr("periodTooLarge");
  dayEventsBlock.textContent = tr("selectDay");
  dayDetails.textContent = "";
  return false;
}

function isIsoDate(value) {
  return /^\d{4}-\d{2}-\d{2}$/.test(value);
}

function tithiEndLabel(day) {
  if (!day.lunar.next_tithi_boundary) return "not implemented";
  const endDate = day.lunar.next_tithi_boundary;
  const endIso = new Intl.DateTimeFormat("en-CA", {
    timeZone: day.location.timezone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit"
  }).format(endDate);
  const time = calendarTime(endDate, day.location.timezone);
  return endIso === day.date ? time : `${gregorianShort(endIso)} ${time}`;
}

function isKarttikDay(day) {
  const isOpeningPurnima =
    day.masa.normal_masa_name === "Padmanabha" && day.lunar.paksha === "Gaura" && day.lunar.tithi_at_sunrise.number === 15;
  return isOpeningPurnima || day.masa.normal_masa_name === "Damodara";
}

function isBhishmaPanchakaDay(day) {
  const tithi = day.lunar.tithi_at_sunrise.number;
  const inDamodaraGaura = day.masa.normal_masa_name === "Damodara" && day.lunar.paksha === "Gaura";
  if (inDamodaraGaura && tithi >= 11 && tithi <= 15) return true;
  // Kshaya-Dvadashi edge case: Ekadashi begins after this day's own sunrise
  // (Dashami is still present here), so the Ekadashi engine shifts the
  // fast - and with it Bhishma Panchaka's start - onto this day instead of
  // the day Ekadashi reaches a sunrise. Mirrors js/calendar-engine.js's
  // isBhishmaPanchakaFastDay / js/ekadashi-engine.js's
  // trisprsa_after_dashami_sunrise classification, but re-derived from bare
  // tithi facts since this predicate runs on lightweight period markers
  // with no attached events.
  if (inDamodaraGaura && tithi === 10) {
    const location = selectedCalendarLocation();
    const next = calculatePeriodMarker(shiftIsoDateByDays(day.date, 1), location);
    if (next.lunar.tithi_at_sunrise.number !== 11) return false;
    const dayAfterNext = calculatePeriodMarker(shiftIsoDateByDays(day.date, 2), location);
    return dayAfterNext.lunar.tithi_at_sunrise.number === 13;
  }
  return false;
}

function isChaturmasyaDay(day) {
  if (["Sridhara", "Hrishikesha", "Padmanabha", "Damodara"].includes(day.masa.normal_masa_name)) return true;
  return day.masa.normal_masa_name === "Vamana" && day.lunar.paksha === "Gaura" && day.lunar.tithi_at_sunrise.number === 15;
}

function selectedCalendarLocation() {
  return gpsLocationOverride || LOCATIONS.find((item) => item.id === locationSelect.value) || LOCATIONS[0];
}

function localizedLocationName(location) {
  return LOCATION_LABELS[location.id]?.[currentLanguage] || location.name;
}

function clearGpsLocationOverride() {
  gpsLocationOverride = null;
  if (gpsLocationStatus) gpsLocationStatus.textContent = "";
}

function formatDistanceKm(distanceKm) {
  const value = distanceKm.toFixed(1);
  return currentLanguage === "ru" ? `${value} км` : `${value} km`;
}

function distanceKmBetween(lat1, lon1, lat2, lon2) {
  const toRad = (value) => (value * Math.PI) / 180;
  const earthRadiusKm = 6371.0088;
  const dLat = toRad(lat2 - lat1);
  const dLon = toRad(lon2 - lon1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLon / 2) ** 2;
  return 2 * earthRadiusKm * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function nearestKnownLocation(latitude, longitude) {
  return LOCATIONS.reduce((best, location) => {
    const distanceKm = distanceKmBetween(latitude, longitude, location.lat, location.lon);
    return !best || distanceKm < best.distanceKm ? { location, distanceKm } : best;
  }, null);
}

async function timezoneByCoordinates(latitude, longitude) {
  const controller = new AbortController();
  const timeout = window.setTimeout(() => controller.abort(), 5000);
  const url = new URL("https://timeapi.io/api/TimeZone/coordinate");
  url.searchParams.set("latitude", latitude.toFixed(6));
  url.searchParams.set("longitude", longitude.toFixed(6));
  try {
    const response = await fetch(url, { signal: controller.signal });
    if (!response.ok) return null;
    const payload = await response.json();
    return typeof payload.timeZone === "string" && payload.timeZone.trim()
      ? payload.timeZone.trim()
      : null;
  } catch (_) {
    return null;
  } finally {
    window.clearTimeout(timeout);
  }
}

function detectGpsLocation() {
  if (!navigator.geolocation) {
    if (gpsLocationStatus) gpsLocationStatus.textContent = tr("gpsUnsupported");
    return;
  }
  if (gpsLocationButton) gpsLocationButton.textContent = tr("gpsDetecting");
  navigator.geolocation.getCurrentPosition(
    async (position) => {
      const latitude = position.coords.latitude;
      const longitude = position.coords.longitude;
      const nearest = nearestKnownLocation(latitude, longitude);
      if (!nearest) return;
      const resolvedTimezone = await timezoneByCoordinates(latitude, longitude);
      const timezone = resolvedTimezone || nearest.location.timezone;
      locationSelect.value = nearest.location.id;
      gpsLocationOverride = {
        ...nearest.location,
        id: `gps-${latitude.toFixed(5)}-${longitude.toFixed(5)}-${nearest.location.id}`,
        name: currentLanguage === "ru" ? "Текущая GPS-позиция" : "Current GPS position",
        lat: latitude,
        lon: longitude,
        timezone,
        week_start: nearest.location.week_start
      };
      writePersistedSetting("vcalendar-location", nearest.location.id);
      if (gpsLocationStatus) {
        const timezoneSource = resolvedTimezone ? "" : ` (${tr("gpsTimezoneFallback")})`;
        gpsLocationStatus.textContent = `${tr("gpsSelected")} ${latitude.toFixed(5)}, ${longitude.toFixed(5)}; ${tr("timezone")}: ${timezone}${timezoneSource}; ${localizedLocationName(nearest.location)} (${formatDistanceKm(nearest.distanceKm)}).`;
      }
      if (gpsLocationButton) gpsLocationButton.textContent = tr("detectGps");
      periodMarkerCache.clear();
      renderCalendar();
    },
    (error) => {
      if (gpsLocationButton) gpsLocationButton.textContent = tr("detectGps");
      if (gpsLocationStatus) gpsLocationStatus.textContent = `${tr("gpsFailed")} ${error.message}`;
    },
    { enableHighAccuracy: false, timeout: 12000, maximumAge: 300000 }
  );
}

const periodMarkerCache = new Map();

function calculatePeriodMarker(isoDate, location) {
  const key = `${location.id}:${isoDate}`;
  if (!periodMarkerCache.has(key)) {
    periodMarkerCache.set(key, periodMarkerForDate(isoDate, location, RULES));
  }
  return periodMarkerCache.get(key);
}

function expandPeriodDays(visibleDays, predicate) {
  if (!visibleDays.length) return [];
  const location = selectedCalendarLocation();
  let first = visibleDays[0];
  let last = visibleDays.at(-1);

  for (let i = 0; i < 370; i += 1) {
    const previousDate = shiftIsoDateByDays(first.date, -1);
    const previous = calculatePeriodMarker(previousDate, location);
    if (!predicate(previous)) break;
    first = previous;
  }

  for (let i = 0; i < 370; i += 1) {
    const nextDate = shiftIsoDateByDays(last.date, 1);
    const next = calculatePeriodMarker(nextDate, location);
    if (!predicate(next)) break;
    last = next;
  }

  return [first, last];
}

function periodNotice(activeLabelKey, upcomingLabelKey, days, predicate) {
  if (!days.length) return "";
  const [firstDay, lastDay] = expandPeriodDays(days, predicate);
  const today = currentIsoDate();
  if (lastDay.date < today) return "";
  const labelKey = today < firstDay.date ? upcomingLabelKey : activeLabelKey;
  return `
    <div>
      ${tr(labelKey)} ${tr("from")} ${gregorianShort(firstDay.date)} ${tr("to")} ${gregorianShort(lastDay.date)}
    </div>
  `;
}

function renderMasaNotice(days) {
  const notices = [];
  const adhikaDays = days.filter((day) => day.lunar.masa_type === "adhika");
  if (adhikaDays.length) notices.push(periodNotice(
    "purushottamaNotice",
    "purushottamaUpcomingNotice",
    adhikaDays,
    (day) => day.lunar.masa_type === "adhika"
  ));

  const chaturmasyaDays = days.filter(isChaturmasyaDay);
  if (chaturmasyaDays.length) notices.push(periodNotice("chaturmasyaNotice", "chaturmasyaUpcomingNotice", chaturmasyaDays, isChaturmasyaDay));

  const karttikDays = days.filter(isKarttikDay);
  if (karttikDays.length) notices.push(periodNotice("karttikNotice", "karttikUpcomingNotice", karttikDays, isKarttikDay));

  const bhishmaPanchakaDays = days.filter(isBhishmaPanchakaDay);
  if (bhishmaPanchakaDays.length) notices.push(periodNotice("bhishmaPanchakaNotice", "bhishmaPanchakaUpcomingNotice", bhishmaPanchakaDays, isBhishmaPanchakaDay));

  const visibleNotices = notices.filter(Boolean);
  if (!visibleNotices.length) {
    masaNotice.hidden = true;
    masaNotice.innerHTML = "";
    return;
  }
  masaNotice.hidden = false;
  masaNotice.innerHTML = visibleNotices.join("");
}

function gregorianShort(isoDate) {
  return new Intl.DateTimeFormat(dateLocale(), {
    weekday: "short",
    month: "short",
    day: "numeric",
    timeZone: "UTC"
  }).format(new Date(`${isoDate}T12:00:00Z`));
}

function gregorianDayLine(isoDate) {
  return new Intl.DateTimeFormat(dateLocale(), {
    day: "numeric",
    month: "short",
    weekday: "short",
    year: "numeric",
    timeZone: "UTC"
  }).format(new Date(`${isoDate}T12:00:00Z`));
}

function moonPhaseIcon(day) {
  const phase = normalizedMoonAngle(day.lunar.tithi_angle_at_sunrise);
  const illumination = moonIllumination(phase);
  const percent = Math.round(illumination * 100);
  const label = moonPhaseLabel(phase, percent);
  return `<span class="moon-symbol" title="${label}" aria-label="${label}">${moonPhaseSvg(phase, illumination)}</span>`;
}

function normalizedMoonAngle(angle) {
  return ((Number(angle) % 360) + 360) % 360;
}

function moonIllumination(phase) {
  return (1 - Math.cos((phase * Math.PI) / 180)) / 2;
}

function moonPhaseLabel(phase, percent) {
  if (isNewMoonPhase(phase)) return `${tr("moonNew")} · ${tr("moonIllumination")} ${percent}%`;
  if (isFullMoonPhase(phase)) return `${tr("moonFull")} · ${tr("moonIllumination")} ${percent}%`;
  const direction = phase < 180 ? tr("moonWaxing") : tr("moonWaning");
  return `${direction} · ${tr("moonIllumination")} ${percent}%`;
}

function isNewMoonPhase(phase) {
  return phase <= 1 || phase >= 359;
}

function isFullMoonPhase(phase) {
  return Math.abs(phase - 180) <= 1;
}

function moonPhaseSvg(phase, illumination) {
  const waxing = phase < 180;
  const clamped = Math.max(0, Math.min(1, illumination));
  if (isNewMoonPhase(phase)) {
    return `<svg class="moon-svg" viewBox="0 0 32 32" aria-hidden="true"><circle class="moon-dark" cx="16" cy="16" r="14"></circle></svg>`;
  }
  if (isFullMoonPhase(phase)) {
    return `<svg class="moon-svg" viewBox="0 0 32 32" aria-hidden="true"><circle class="moon-lit moon-full-disc" cx="16" cy="16" r="14"></circle></svg>`;
  }

  if (clamped <= 0.5) {
    const controlX = waxing ? 30 - clamped * 28 : 2 + clamped * 28;
    const sweep = waxing ? 1 : 0;
    return `
      <svg class="moon-svg" viewBox="0 0 32 32" aria-hidden="true">
        <circle class="moon-dark" cx="16" cy="16" r="14"></circle>
        <path class="moon-lit" d="M16 2 A14 14 0 0 ${sweep} 16 30 Q ${controlX.toFixed(2)} 16 16 2 Z"></path>
      </svg>
    `;
  }

  const darkFraction = 1 - clamped;
  const controlX = waxing ? 2 + darkFraction * 28 : 30 - darkFraction * 28;
  const sweep = waxing ? 0 : 1;
  return `
    <svg class="moon-svg" viewBox="0 0 32 32" aria-hidden="true">
      <circle class="moon-lit moon-full-disc" cx="16" cy="16" r="14"></circle>
      <path class="moon-dark" d="M16 2 A14 14 0 0 ${sweep} 16 30 Q ${controlX.toFixed(2)} 16 16 2 Z"></path>
    </svg>
  `;
}

function gregorianLong(isoDate) {
  return new Intl.DateTimeFormat(dateLocale(), {
    weekday: "long",
    year: "numeric",
    month: "long",
    day: "numeric",
    timeZone: "UTC"
  }).format(new Date(`${isoDate}T12:00:00Z`));
}

function monthTitle(year, month) {
  return new Intl.DateTimeFormat(dateLocale(), { month: "long", year: "numeric", timeZone: "UTC" }).format(
    new Date(Date.UTC(year, month - 1, 1))
  );
}

function monthName(month) {
  return new Intl.DateTimeFormat(dateLocale(), { month: "long", timeZone: "UTC" }).format(new Date(Date.UTC(2026, month - 1, 1)));
}

function syncCalendarPicker() {
  const [year, month] = periodFromInput.value.split("-").map(Number);
  calendarPickerYear = year;
  renderCalendarMonthPicker(year, month);
}

function setPeriodFromCalendarPicker(month, year = calendarPickerYear) {
  if (!year || !month) return;
  if (year < 1800 || year > 2200) return;
  const monthStart = `${year}-${String(month).padStart(2, "0")}-01`;
  const monthEndDate = new Date(Date.UTC(year, month, 0));
  periodFromInput.value = monthStart;
  periodToInput.value = isoDateFromDate(monthEndDate);
  pendingScrollTarget = ".calendar-wrap";
  closeCalendarMonthPicker();
  renderCalendar();
}

function periodTitle(startDate, endDate) {
  const mode = periodShiftMode(startDate, endDate);
  if (mode.type === "year") return String(startDate.slice(0, 4));
  if (mode.type === "month") {
    const [year, month] = startDate.split("-").map(Number);
    return monthTitle(year, month);
  }
  return `${gregorianShort(startDate)} - ${gregorianShort(endDate)}`;
}

function dateLocale() {
  return currentLanguage === "ru" ? "ru-RU" : "en";
}

function calendarTime(date, timezone) {
  return new Intl.DateTimeFormat("en-GB", {
    timeZone: timezone,
    hour: "2-digit",
    minute: "2-digit",
    hour12: false
  }).format(date);
}

function calendarTimeOrDash(date, timezone) {
  return date ? calendarTime(date, timezone) : "-";
}

function init() {
  if (controlsPanel) controlsPanel.open = false;
  initLocationSelect();
  const location = selectedCalendarLocation();
  const period = queryPeriodForLocation(location);
  periodFromInput.value = period.start;
  periodToInput.value = period.end;
  initEventsOnly();
  initCompactView();
  initEventFiltersFromQuery();
  initLanguage();
  initTheme();
  initFontSize();
  initSettingsPopupDismiss();
  renderButton.addEventListener("click", () => {
    renderButton.disabled = true;
    renderButton.textContent = tr("generating");
    requestAnimationFrame(() => {
      renderCalendar();
      renderButton.disabled = false;
      renderButton.textContent = tr("generate");
    });
  });
  exportIcsButton.addEventListener("click", exportCurrentCalendarIcs);
  periodFromInput.addEventListener("change", markPeriodChanged);
  periodToInput.addEventListener("change", markPeriodChanged);
  eventsOnlyInput.addEventListener("change", renderCalendar);
  compactViewInput.addEventListener("change", renderCalendar);
  eventFilterSelect.addEventListener("change", renderCalendar);
  eventJumpSelect.addEventListener("change", () => jumpToEventMonth(eventJumpSelect.value));
  vaishnavaJumpSelect.addEventListener("keydown", handleVaishnavaSelectTypeahead);
  vaishnavaSearchButton.addEventListener("click", () => jumpToVaishnava(vaishnavaJumpSelect.value));
  eventSearchButton.addEventListener("click", jumpToEventSearch);
  if (gpsLocationButton) gpsLocationButton.addEventListener("click", detectGpsLocation);
  eventSearchInput.addEventListener("keydown", (event) => {
    if (event.key !== "Enter") return;
    event.preventDefault();
    jumpToEventSearch();
  });
  calendarMonthPickerButton.addEventListener("click", toggleCalendarMonthPicker);
  calendarYearPrev.addEventListener("click", () => shiftCalendarPickerYear(-1));
  calendarYearNext.addEventListener("click", () => shiftCalendarPickerYear(1));
  document.addEventListener("click", closeCalendarMonthPickerOnOutsideClick);
  thisWeekButton.addEventListener("click", () => setCurrentWeekPeriod());
  thisMonthButton.addEventListener("click", () => setCurrentMonthPeriod());
  fullYearButton.addEventListener("click", () => setFullYearPeriod());
  prevMonthTop.addEventListener("click", () => shiftPeriod(-1));
  nextMonthTop.addEventListener("click", () => shiftPeriod(1));
  prevMonthBottom.addEventListener("click", () => shiftPeriod(-1));
  nextMonthBottom.addEventListener("click", () => shiftPeriod(1));
  renderCalendar();
}

function initSettingsPopupDismiss() {
  if (!controlsPanel) return;

  document.addEventListener("click", (event) => {
    if (!controlsPanel.open) return;
    if (controlsPanel.contains(event.target)) return;
    controlsPanel.open = false;
  });

  document.addEventListener("keydown", (event) => {
    if (event.key !== "Escape" || !controlsPanel.open) return;
    controlsPanel.open = false;
  });
}

function markPeriodChanged() {
  calendarStatus.textContent = tr("periodChanged");
  syncCalendarPicker();
}

function setCurrentWeekPeriod() {
  normalizePeriodInputs();
  const location = selectedCalendarLocation();
  const dayOfWeek = weekdayOfIsoDate(periodFromInput.value);
  const startDay = weekStartForLocation(location);
  const startOffset = -((dayOfWeek - startDay + 7) % 7);
  const weekStart = shiftIsoDateByDays(periodFromInput.value, startOffset);
  periodFromInput.value = weekStart;
  periodToInput.value = shiftIsoDateByDays(weekStart, 6);
  pendingScrollTarget = ".calendar-wrap";
  renderCalendar();
}

function setCurrentMonthPeriod() {
  const [year, month] = periodFromInput.value.split("-").map(Number);
  const monthStart = `${year}-${String(month).padStart(2, "0")}-01`;
  const monthEndDate = new Date(Date.UTC(year, month, 0));
  periodFromInput.value = monthStart;
  periodToInput.value = isoDateFromDate(monthEndDate);
  pendingScrollTarget = ".calendar-wrap";
  renderCalendar();
}

function setMonthPeriodForIsoDate(isoDate) {
  const [year, month] = isoDate.split("-").map(Number);
  const monthStart = `${year}-${String(month).padStart(2, "0")}-01`;
  const monthEndDate = new Date(Date.UTC(year, month, 0));
  periodFromInput.value = monthStart;
  periodToInput.value = isoDateFromDate(monthEndDate);
  renderCalendar();
}

function setFullYearPeriod() {
  const [year] = periodFromInput.value.split("-").map(Number);
  periodFromInput.value = `${year}-01-01`;
  periodToInput.value = `${year}-12-31`;
  pendingScrollTarget = ".calendar-wrap";
  renderCalendar();
}

function shiftPeriod(direction) {
  normalizePeriodInputs();
  const mode = periodShiftMode(periodFromInput.value, periodToInput.value);
  if (mode.type === "week") {
    periodFromInput.value = shiftIsoDateByDays(periodFromInput.value, 7 * direction);
    periodToInput.value = shiftIsoDateByDays(periodToInput.value, 7 * direction);
  } else if (mode.type === "month") {
    periodFromInput.value = shiftIsoDateByMonths(periodFromInput.value, direction);
    const [year, month] = periodFromInput.value.split("-").map(Number);
    periodToInput.value = isoDateFromDate(new Date(Date.UTC(year, month, 0)));
  } else if (mode.type === "year") {
    const year = Number(periodFromInput.value.slice(0, 4)) + direction;
    periodFromInput.value = `${year}-01-01`;
    periodToInput.value = `${year}-12-31`;
  } else {
    const deltaDays = mode.days * direction;
    periodFromInput.value = shiftIsoDateByDays(periodFromInput.value, deltaDays);
    periodToInput.value = shiftIsoDateByDays(periodToInput.value, deltaDays);
  }
  renderCalendar();
}

function periodShiftMode(startDate, endDate) {
  const [startYear, startMonth] = startDate.split("-").map(Number);
  const monthStart = `${startYear}-${String(startMonth).padStart(2, "0")}-01`;
  const monthEnd = isoDateFromDate(new Date(Date.UTC(startYear, startMonth, 0)));
  if (startDate === monthStart && endDate === monthEnd) return { type: "month" };
  if (startDate === `${startYear}-01-01` && endDate === `${startYear}-12-31`) return { type: "year" };
  const days = daysBetweenInclusive(startDate, endDate);
  if (days === 7) return { type: "week" };
  return { type: "custom", days };
}

function daysBetweenInclusive(startDate, endDate) {
  const start = Date.parse(`${startDate}T00:00:00Z`);
  const end = Date.parse(`${endDate}T00:00:00Z`);
  return Math.max(1, Math.round((end - start) / (24 * 60 * 60 * 1000)) + 1);
}

function shiftIsoDateByMonths(isoDate, deltaMonths) {
  const [year, month, day] = isoDate.split("-").map(Number);
  const targetMonthFirst = new Date(Date.UTC(year, month - 1 + deltaMonths, 1));
  const lastDay = new Date(Date.UTC(targetMonthFirst.getUTCFullYear(), targetMonthFirst.getUTCMonth() + 1, 0)).getUTCDate();
  const next = new Date(Date.UTC(targetMonthFirst.getUTCFullYear(), targetMonthFirst.getUTCMonth(), Math.min(day, lastDay)));
  return isoDateFromDate(next);
}

function shiftIsoDateByDays(isoDate, deltaDays) {
  const [year, month, day] = isoDate.split("-").map(Number);
  return isoDateFromDate(new Date(Date.UTC(year, month - 1, day + deltaDays)));
}

function isoDateFromDate(date) {
  return `${date.getUTCFullYear()}-${String(date.getUTCMonth() + 1).padStart(2, "0")}-${String(date.getUTCDate()).padStart(2, "0")}`;
}

function initLanguage() {
  const requestedLanguage = queryLanguage();
  const savedLanguage = localStorage.getItem("vcalendar-language");
  currentLanguage = requestedLanguage || (savedLanguage === "en" ? "en" : "ru");
  languageToggle.addEventListener("click", () => {
    setLanguage(currentLanguage === "ru" ? "en" : "ru");
    renderCalendar();
  });
  setLanguage(currentLanguage);
}

function setLanguage(language) {
  const selectedLocation = locationSelect.value;
  currentLanguage = language;
  localStorage.setItem("vcalendar-language", language);
  document.documentElement.lang = language;
  languageToggle.textContent = language === "ru" ? "EN" : "RU";
  languageToggle.setAttribute("aria-pressed", String(language === "ru"));
  eventJumpSelect.setAttribute("aria-label", tr("eventFinder"));
  vaishnavaJumpSelect.setAttribute("aria-label", tr("vaishnavaFinder"));
  vaishnavaEventTypeSelect.setAttribute("aria-label", tr("vaishnavaEventType"));
  vaishnavaSearchButton.setAttribute("aria-label", tr("vaishnavaSearch"));
  vaishnavaSearchButton.setAttribute("title", tr("vaishnavaSearch"));
  eventSearchInput.setAttribute("aria-label", tr("eventSearch"));
  eventSearchButton.setAttribute("aria-label", tr("eventSearch"));
  eventSearchButton.setAttribute("title", tr("eventSearch"));
  calendarMonthPickerButton.setAttribute("aria-label", `${tr("monthPickerMonth")} / ${tr("monthPickerYear")}`);
  document.querySelector(".eyebrow").textContent = tr("appSubtitle");
  brandTitleLink.textContent = tr("appTitle");
  document.title = tr("appTitle");
  renderButton.textContent = tr("generate");
  document.querySelectorAll("[data-i18n]").forEach((element) => {
    element.textContent = tr(element.dataset.i18n);
  });
  document.querySelectorAll("[data-i18n-placeholder]").forEach((element) => {
    element.setAttribute("placeholder", tr(element.dataset.i18nPlaceholder));
  });
  document.querySelectorAll("[data-i18n-title]").forEach((element) => {
    element.setAttribute("title", tr(element.dataset.i18nTitle));
  });
  renderEventFilterChips();
  locationSelect.innerHTML = renderLocationOptions();
  locationSelect.value = LOCATIONS.some((location) => location.id === selectedLocation) ? selectedLocation : DEFAULT_LOCATION_ID;
  renderEventJumpOptions();
  renderVaishnavaJumpOptions();
  syncCalendarPicker();
  updateFontSizeButtons();
  if (!selectedDate) {
    dayEventsBlock.textContent = tr("selectDay");
    dayDetails.textContent = "";
  }
  updateThemeButtons();
}

function renderCalendarMonthPicker(year = calendarPickerYear, selectedMonth = Number(periodFromInput.value.slice(5, 7))) {
  calendarPickerYear = year;
  calendarYearLabel.textContent = String(year);
  calendarMonthPickerButton.textContent = capitalizeFirst(monthTitle(year, selectedMonth));
  calendarMonthGrid.innerHTML = Array.from({ length: 12 }, (_, index) => {
    const month = index + 1;
    const selected = month === selectedMonth;
    return `<button class="month-option${selected ? " is-selected" : ""}" type="button" data-month="${month}" aria-pressed="${String(selected)}">${capitalizeFirst(monthName(month))}</button>`;
  }).join("");
  calendarMonthGrid.querySelectorAll("[data-month]").forEach((button) => {
    button.addEventListener("click", () => setPeriodFromCalendarPicker(Number(button.dataset.month), calendarPickerYear));
  });
}

function toggleCalendarMonthPicker() {
  const expanded = calendarMonthPickerButton.getAttribute("aria-expanded") === "true";
  if (expanded) closeCalendarMonthPicker();
  else openCalendarMonthPicker();
}

function openCalendarMonthPicker() {
  const selectedMonth = Number(periodFromInput.value.slice(5, 7));
  renderCalendarMonthPicker(calendarPickerYear, selectedMonth);
  calendarMonthPickerPanel.hidden = false;
  calendarMonthPickerButton.setAttribute("aria-expanded", "true");
}

function closeCalendarMonthPicker() {
  calendarMonthPickerPanel.hidden = true;
  calendarMonthPickerButton.setAttribute("aria-expanded", "false");
}

function closeCalendarMonthPickerOnOutsideClick(event) {
  if (calendarMonthPickerPanel.hidden || calendarMonthPicker.contains(event.target)) return;
  closeCalendarMonthPicker();
}

function shiftCalendarPickerYear(delta) {
  calendarPickerYear = Math.min(2200, Math.max(1800, calendarPickerYear + delta));
  const selectedYear = Number(periodFromInput.value.slice(0, 4));
  const selectedMonth = calendarPickerYear === selectedYear ? Number(periodFromInput.value.slice(5, 7)) : 0;
  renderCalendarMonthPicker(calendarPickerYear, selectedMonth);
}

function capitalizeFirst(value) {
  return value ? value.charAt(0).toLocaleUpperCase(dateLocale()) + value.slice(1) : value;
}

function eventFilterLabels() {
  return {
    ekadashi: tr("filterEkadashi"),
    parana: tr("filterParana"),
    purushottama: tr("filterPurushottama"),
    festival: tr("filterFestivals"),
    divineAppearance: tr("filterDivineAppearance"),
    vaishnavaAppearance: tr("filterVaishnavaAppearance"),
    vaishnavaDisappearance: tr("filterVaishnavaDisappearance"),
    deityTemple: tr("filterDeityTemple")
  };
}

function renderLocationOptions() {
  const groups = new Map();
  for (const location of LOCATIONS) {
    const group = location.group || "Other";
    if (!groups.has(group)) groups.set(group, []);
    groups.get(group).push(location);
  }
  return [...groups]
    .map(([label, locations]) => {
      const options = locations.map((location) => `<option value="${location.id}">${locationLabel(location)}</option>`).join("");
      return `<optgroup label="${locationGroupLabel(label)}">${options}</optgroup>`;
    })
    .join("");
}

function locationLabel(location) {
  return LOCATION_LABELS[location.id]?.[currentLanguage] || location.name;
}

function locationGroupLabel(group) {
  return LOCATION_GROUP_LABELS[group]?.[currentLanguage] || group;
}

function renderEventJumpOptions() {
  const selected = eventJumpSelect.value;
  eventJumpSelect.innerHTML = `
    <option value="">${tr("chooseEvent")}</option>
    ${EVENT_JUMP_TARGETS.map((target) => `<option value="${target.id}">${target.labels[currentLanguage] || target.labels.en}</option>`).join("")}
  `;
  eventJumpSelect.value = EVENT_JUMP_TARGETS.some((target) => target.id === selected) ? selected : "";
}

function renderVaishnavaJumpOptions() {
  const selected = vaishnavaJumpSelect.value;
  const targets = vaishnavaJumpTargets();
  vaishnavaJumpSelect.innerHTML = `
    <option value="">${tr("chooseVaishnava")}</option>
    ${targets.map((target) => `<option value="${target.id}">${target.label}</option>`).join("")}
  `;
  vaishnavaJumpSelect.value = targets.some((target) => target.id === selected) ? selected : "";
}

function jumpToEventMonth(targetId) {
  if (!targetId) return;
  normalizePeriodInputs();
  const target = EVENT_JUMP_TARGETS.find((item) => item.id === targetId);
  if (!target) return;
  const year = Number(periodFromInput.value.slice(0, 4));
  const location = selectedCalendarLocation();
  const calendar = generateCalendarRange(`${year}-01-01`, `${year}-12-31`, location, RULES, EVENTS);
  const foundDays = calendar.days.filter((day) => eventJumpMatchesDay(day, target));
  renderVaishnavaJumpOptions();
  vaishnavaJumpSelect.value = "";
  jumpToFoundDays(foundDays, `${target.labels[currentLanguage] || target.labels.en} ${year}`);
  eventJumpSelect.value = targetId;
}

function jumpToVaishnava(targetId) {
  if (!targetId) return;
  normalizePeriodInputs();
  const target = vaishnavaJumpTargets().find((item) => item.id === targetId);
  if (!target) return;
  ensureVaishnavaFiltersEnabled();
  const year = Number(periodFromInput.value.slice(0, 4));
  const location = selectedCalendarLocation();
  const calendar = generateCalendarRange(`${year}-01-01`, `${year}-12-31`, location, RULES, EVENTS);
  const selectedType = vaishnavaEventTypeSelect.value;
  const foundDays = calendar.days.filter((day) =>
    day.events.some(
      (event) =>
        vaishnavaEventTypeMatches(event, selectedType) &&
        (target.eventIds.has(event.id) || target.keys.has(vaishnavaPersonKey(event)))
    )
  );
  eventJumpSelect.value = "";
  jumpToFoundDays(foundDays, `${target.label} ${vaishnavaTypeLabel(selectedType)} ${year}`);
  vaishnavaJumpSelect.value = targetId;
}

function vaishnavaEventTypeMatches(event, selectedType) {
  if (selectedType === "appearance") return event.type === "vaishnava_appearance";
  if (selectedType === "disappearance") return event.type === "vaishnava_disappearance";
  return isVaishnavaEvent(event);
}

function vaishnavaTypeLabel(selectedType) {
  if (selectedType === "appearance") return tr("vaishnavaTypeAppearance");
  if (selectedType === "disappearance") return tr("vaishnavaTypeDisappearance");
  return tr("vaishnavaTypeAll");
}

function jumpToEventSearch() {
  normalizePeriodInputs();
  const query = eventSearchInput.value.trim();
  if (!query) return;
  const year = Number(periodFromInput.value.slice(0, 4));
  const location = selectedCalendarLocation();
  const calendar = generateCalendarRange(`${year}-01-01`, `${year}-12-31`, location, RULES, EVENTS);
  const needle = normalizeSearchText(query);
  const foundDays = calendar.days.filter((day) => dayMatchesSearch(day, needle));
  eventJumpSelect.value = "";
  renderVaishnavaJumpOptions();
  vaishnavaJumpSelect.value = "";
  jumpToFoundDays(foundDays, `"${query}" ${year}`);
}

function jumpToFoundDays(foundDays, label) {
  if (!foundDays.length) {
    calendarStatus.textContent = `${tr("eventNotFound")} ${label}`;
    return;
  }
  const foundDay = foundDays[0];
  jumpHighlightDates = new Set(foundDays.map((day) => day.date));
  preferredSelectedDate = foundDay.date;
  pendingScrollTarget = `.day[data-date="${foundDay.date}"]`;
  setMonthPeriodForIsoDate(foundDay.date);
  calendarStatus.textContent = `${tr("eventSearchFound")}: ${foundDays.length}`;
}

function eventJumpMatchesDay(day, target) {
  if (target.matchDay?.(day)) return true;
  return day.events.some((event) => {
    const haystack = [
      event.id,
      event.runtime_id,
      event.subject,
      event.name,
      event.i18n?.en?.name,
      event.i18n?.ru?.name
    ]
      .filter(Boolean)
      .join(" ");
    return target.patterns.some((pattern) => pattern.test(haystack));
  });
}

function handleVaishnavaSelectTypeahead(event) {
  if (event.key === "Enter" && vaishnavaJumpSelect.value) {
    event.preventDefault();
    jumpToVaishnava(vaishnavaJumpSelect.value);
    return;
  }
  if (event.key === "Escape") {
    vaishnavaTypeaheadText = "";
    return;
  }
  if (event.key === "Backspace") {
    event.preventDefault();
    vaishnavaTypeaheadText = vaishnavaTypeaheadText.slice(0, -1);
    selectVaishnavaTypeaheadMatch();
    return;
  }
  if (event.key.length !== 1 || event.metaKey || event.ctrlKey || event.altKey) return;
  event.preventDefault();
  vaishnavaTypeaheadText += event.key;
  selectVaishnavaTypeaheadMatch();
}

function selectVaishnavaTypeaheadMatch() {
  clearTimeout(vaishnavaTypeaheadTimer);
  vaishnavaTypeaheadTimer = setTimeout(() => {
    vaishnavaTypeaheadText = "";
  }, 1200);
  const needle = normalizeSearchText(vaishnavaTypeaheadText);
  if (!needle) return;
  const target = vaishnavaJumpTargets().find((item) => normalizeSearchText(`${item.label} ${item.id} ${item.searchText}`).includes(needle));
  if (!target) return;
  vaishnavaJumpSelect.value = target.id;
  calendarStatus.textContent = `${tr("vaishnavaFinder")}: ${target.label}`;
}

function vaishnavaJumpTargets() {
  const targets = new Map();
  for (const event of EVENTS.filter(isVaishnavaEvent)) {
    const key = vaishnavaPersonKey(event);
    if (!key) continue;
    const label = vaishnavaPersonLabel(event);
    const searchText = normalizeSearchText(`${key} ${label} ${event.subject || ""} ${event.name || ""} ${event.i18n?.en?.name || ""} ${event.i18n?.ru?.name || ""}`);
    if (!targets.has(key)) {
      targets.set(key, {
        id: key,
        label,
        searchText,
        eventIds: new Set(),
        keys: new Set([key])
      });
    }
    const target = targets.get(key);
    target.eventIds.add(event.id);
    target.keys.add(key);
    target.searchText = `${target.searchText} ${searchText}`;
    if (label.length < target.label.length) target.label = label;
  }
  return [...targets.values()].sort((a, b) => a.label.localeCompare(b.label, currentLanguage === "ru" ? "ru" : "en"));
}

function isVaishnavaEvent(event) {
  return event.type === "vaishnava_appearance" || event.type === "vaishnava_disappearance";
}

function vaishnavaPersonKey(event) {
  return normalizeSearchText(cleanVaishnavaPersonLabel(event.subject || event.name || event.i18n?.en?.name || event.id));
}

function vaishnavaPersonLabel(event) {
  return nominativeVaishnavaPersonLabel(cleanVaishnavaPersonLabel(localizeEventName(event) || event.subject || event.name || event.id));
}

function cleanVaishnavaPersonLabel(value) {
  return String(value || "")
    .replace(/^День\s+(явления|ухода)\s+/i, "")
    .replace(/^Празднование\s+(явления|ухода)\s+/i, "")
    .replace(/^Фестиваль\s+ухода\s+/i, "")
    .replace(/^Явление\s+/i, "")
    .replace(/^Уход\s+/i, "")
    .replace(/^Appearance festival of\s+/i, "")
    .replace(/^Disappearance festival of\s+/i, "")
    .replace(/^Appearance day celebration of\s+/i, "")
    .replace(/^Disappearance day celebration of\s+/i, "")
    .replace(/^Appearance of\s+/i, "")
    .replace(/^Disappearance of\s+/i, "")
    .replace(/\s+/g, " ")
    .trim();
}

function nominativeVaishnavaPersonLabel(value) {
  if (currentLanguage !== "ru") return value;
  const exact = new Map([
    ["Абхирамы Тхакура", "Абхирам Тхакур"],
    ["Бхугарбхи Госвами", "Бхугарбха Госвами"],
    ["Вамшидаса Бабаджи", "Вамшидас Бабаджи"],
    ["Вамшиваданы Тхакура", "Вамшивадан Тхакур"],
    ["Васудевы Гхоша", "Васудев Гхош"],
    ["Вишванатхи Чакраварти Тхакура", "Вишванатх Чакраварти Тхакур"],
    ["Вишнуприи Деви", "Вишнуприя Деви"],
    ["Вриндавана Даса Тхакура", "Вриндаван Дас Тхакур"],
    ["Вриндавана даса Тхакура", "Вриндаван Дас Тхакур"],
    ["Гададхары Даса Госвами", "Гададхар Дас Госвами"],
    ["Гададхары Пандита", "Гададхар Пандит"],
    ["Гауры Кишоры Даса Бабаджи", "Гаура Кишор Дас Бабаджи"],
    ["Гауридаса Пандита", "Гауридас Пандит"],
    ["Гопалы Бхатты Госвами", "Гопал Бхатта Госвами"],
    ["Джаядевы Госвами", "Джаядев Госвами"],
    ["Дхананджая Пандита", "Дхананджай Пандит"],
    ["Калии Кришнадаса", "Калия Кришнадас"],
    ["Кашишвары Пандита", "Кашишвар Пандит"],
    ["Кришнадаса Кавираджа Госвами", "Кришнадас Кавирадж Госвами"],
    ["Локанатхи Госвами", "Локанатх Госвами"],
    ["Лочаны Даса Тхакура", "Лочан Дас Тхакур"],
    ["Мадхавендры Пури", "Мадхавендра Пури"],
    ["Мадхавы Ачарьи", "Мадхава Ачарья"],
    ["Мукунды Датты", "Мукунда Датта"],
    ["Мурари Гупты", "Мурари Гупта"],
    ["Нароттамы Даса Тхакура", "Нароттам Дас Тхакур"],
    ["Нимбарки Ачарьи", "Нимбарка Ачарья"],
    ["Парамешвары Даса Тхакура", "Парамешвар Дас Тхакур"],
    ["Пундарики Видьянидхи", "Пундарика Видьянидхи"],
    ["Пурушоттамы Даса Тхакура", "Пурушоттам Дас Тхакур"],
    ["Радха Кунды, Снана Дана", "Радха Кунда, Снана Дана"],
    ["Радхаштами - день явления Шримати Радхарани", "Шримати Радхарани"],
    ["Рагхунанданы Тхакура", "Рагхунандан Тхакур"],
    ["Рагхунатхи Бхатты Госвами", "Рагхунатх Бхатта Госвами"],
    ["Рагхунатхи Даса Госвами", "Рагхунатх Дас Госвами"],
    ["Рамананды Рая", "Рамананда Рай"],
    ["Рамануджи Ачарьи", "Рамануджа Ачарья"],
    ["Расикананды", "Расикананда"],
    ["Сварупы Дамодары Госвами", "Сваруп Дамодар Госвами"],
    ["Шанкарачарьи", "Шанкарачарья"],
    ["Шаранги Тхакура", "Шаранга Тхакур"],
    ["Шивананды Сены", "Шивананда Сен"],
    ["Шри Адвайты Ачарьи", "Шри Адвайта Ачарья"],
    ["Шри Ганги Маты Госвамини", "Шри Ганга Мата Госвамини"],
    ["Шривасы Пандита", "Шривас Пандит"],
    ["Шридхары Пандита", "Шридхар Пандит"],
    ["Шримати Гангаматы Госвамини", "Шримати Гангамата Госвамини"],
    ["Шримати Джахнавы Деви", "Шримати Джахнава Деви"],
    ["Шримати Ситы Деви", "Шримати Сита Деви"],
    ["Шрилы Баладева Видьябхушана Прабху", "Шрила Баладев Видьябхушан Прабху"],
    [
      "Шрилы Бхакти Ракшака Шридхара Дев-Госвами Махараджа",
      "Шрила Бхакти Ракшак Шридхар Дев-Госвами Махарадж"
    ],
    [
      "Шрилы Бхакти Сундара Говинды Дев-Госвами Махараджа",
      "Шрила Бхакти Сундар Говинда Дев-Госвами Махарадж"
    ],
    [
      "Шрилы Бхакти Прамода Пури Дев Госвами Махараджа",
      "Шрила Бхакти Прамод Пури Дев Госвами Махарадж"
    ],
    [
      "Шрилы Бхакти Даиты Мадхавы Госвами Махараджа",
      "Шрила Бхакти Даита Мадхава Госвами Махарадж"
    ],
    [
      "Шрилы Бхакти Валлабхи Тиртхи Госвами Махараджа",
      "Шрила Бхакти Валлабха Тиртха Госвами Махарадж"
    ],
    [
      "Шрилы Бхакти Прапанны Тиртхи Госвами Махараджа",
      "Шрила Бхакти Прапанна Тиртха Госвами Махарадж"
    ],
    [
      "Шрилы Бхакти Сиддханты Сарасвати Госвами Прабхупада",
      "Шрила Бхакти Сиддханта Сарасвати Госвами Прабхупад"
    ],
    ["Шрилы Бхакти Винода Тхакура", "Шрила Бхакти Винод Тхакур"],
    ["Шрилы Бхактиведанты Свами Махараджа Прабхупада", "Шрила Бхактиведанта Свами Махарадж Прабхупад"],
    ["Шрилы Вакрешвара Пандита", "Шрила Вакрешвар Пандит"],
    ["Шрилы Вриндавана Даса Тхакура", "Шрила Вриндаван Дас Тхакур"],
    ["Шрилы Вьясадева", "Шрила Вьясадев"],
    ["Шрилы Гададхара Пандита", "Шрила Гададхар Пандит"],
    ["Шрилы Говинды Гхоша Тхакура", "Шрила Говинда Гхош Тхакур"],
    ["Шрилы Гопала Бхатты Госвами Прабху", "Шрила Гопал Бхатта Госвами Прабху"],
    ["Шрилы Джаганнатха Даса Бабаджи Махараджа", "Шрила Джаганнатх Дас Бабаджи Махарадж"],
    ["Шрилы Дживы Госвами Прабху", "Шрила Джива Госвами Прабху"],
    ["Шрилы Нарахари Саркара Тхакура", "Шрила Нарахари Саркар Тхакур"],
    ["Шрилы Нароттама Даса Тхакура", "Шрила Нароттам Дас Тхакур"],
    ["Шрилы Прабхупады", "Шрила Прабхупада"],
    [
      "Шрилы Рагхунатха Даса Госвами, Шрилы Рагхунатха Бхатты Госвами и Шрилы Кришнадаса Кавираджа Госвами",
      "Шрила Рагхунатх Дас Госвами, Шрила Рагхунатх Бхатта Госвами и Шрила Кришнадас Кавирадж Госвами"
    ],
    ["Шрилы Рамачандры Кавираджа", "Шрила Рамачандра Кавирадж"],
    ["Шрилы Рупы Госвами и Шрилы Гаури Даса Пандита Госвами", "Шрила Рупа Госвами и Шрила Гаури Дас Пандит Госвами"],
    ["Шрилы Санатана Госвами Прабху", "Шрила Санатан Госвами Прабху"],
    ["Шрилы Харидаса Тхакура", "Шрила Харидас Тхакур"],
    ["Шрилы Шриниваса Ачарьи", "Шрила Шринивас Ачарья"],
    ["Шрилы Гададхара Пандита и Шрилы Бхакти Винода Тхакура", "Шрила Гададхар Пандит и Шрила Бхакти Винод Тхакур"],
    ["Шьямананды Прабху", "Шьямананда Прабху"]
  ]);
  if (exact.has(value)) return exact.get(value);
  return value
    .replace(/^Шрилы\b/, "Шрила")
    .replace(/\bГосвами Махараджа\b/g, "Госвами Махарадж")
    .replace(/\bМахараджа\b/g, "Махарадж")
    .replace(/\bТхакура\b/g, "Тхакур")
    .replace(/\bПандита\b/g, "Пандит")
    .replace(/\bАчарьи\b/g, "Ачарья")
    .replace(/\s+/g, " ")
    .trim();
}

function ensureVaishnavaFiltersEnabled() {
  setFilterSelectedWithoutRender("vaishnavaAppearance", true);
  setFilterSelectedWithoutRender("vaishnavaDisappearance", true);
  renderEventFilterChips();
}

function setFilterSelectedWithoutRender(value, selected) {
  const option = [...eventFilterSelect.options].find((item) => item.value === value);
  if (option) option.selected = selected;
}

function dayMatchesSearch(day, needle) {
  const dayText = [
    day.date,
    day.masa.display_name,
    day.masa.normal_masa_name,
    day.lunar.paksha,
    day.lunar.tithi_at_sunrise.name,
    localizeMasa(day.masa.display_name),
    localizePaksha(day.lunar.paksha),
    localizeTithi(day.lunar.tithi_at_sunrise.name)
  ].join(" ");
  const eventText = day.events.map(eventSearchText).join(" ");
  return normalizeSearchText(`${dayText} ${eventText}`).includes(needle);
}

function eventSearchText(event) {
  return [
    event.id,
    event.runtime_id,
    event.subject,
    event.name,
    event.description,
    event.full_description,
    event.ekadashi_id,
    event.i18n?.en?.name,
    event.i18n?.en?.description,
    event.i18n?.en?.full_description,
    event.i18n?.ru?.name,
    event.i18n?.ru?.description,
    event.i18n?.ru?.full_description
  ]
    .filter(Boolean)
    .join(" ");
}

function normalizeSearchText(value) {
  return String(value || "")
    .toLowerCase()
    .replaceAll("ё", "е")
    .replace(/\s+/g, " ")
    .trim();
}

function renderEventFilterChips() {
  const labels = {
    ...eventFilterLabels()
  };
  eventFilterChips.innerHTML = "";
  [...eventFilterSelect.options].forEach((option) => {
    option.textContent = labels[option.value] || option.value;
    const chip = document.createElement("button");
    chip.type = "button";
    chip.className = `filter-chip${option.selected ? " is-active" : ""}`;
    chip.textContent = option.textContent;
    chip.setAttribute("aria-pressed", String(option.selected));
    chip.addEventListener("click", () => setEventFilter(option.value, !option.selected));
    eventFilterChips.append(chip);
  });
}

function initLocationSelect() {
  locationSelect.innerHTML = renderLocationOptions();
  const requestedLocation = queryLocationId();
  const savedLocation = readPersistedSetting("vcalendar-location");
  const locationId = requestedLocation || (LOCATIONS.some((location) => location.id === savedLocation) ? savedLocation : DEFAULT_LOCATION_ID);
  locationSelect.value = locationId;
  writePersistedSetting("vcalendar-location", locationId);
  locationSelect.addEventListener("change", () => {
    clearGpsLocationOverride();
    writePersistedSetting("vcalendar-location", locationSelect.value);
    periodMarkerCache.clear();
    renderCalendar();
  });
}

function readCookie(name) {
  const prefix = `${encodeURIComponent(name)}=`;
  return document.cookie
    .split(";")
    .map((part) => part.trim())
    .find((part) => part.startsWith(prefix))
    ?.slice(prefix.length);
}

function writeCookie(name, value) {
  document.cookie = `${encodeURIComponent(name)}=${encodeURIComponent(value)}; path=/; max-age=${COOKIE_MAX_AGE}; SameSite=Lax`;
}

function readPersistedSetting(key) {
  const localValue = localStorage.getItem(key);
  if (localValue !== null) return localValue;
  const cookieValue = readCookie(key);
  return cookieValue ? decodeURIComponent(cookieValue) : null;
}

function writePersistedSetting(key, value) {
  localStorage.setItem(key, value);
  writeCookie(key, value);
}

function initTheme() {
  const requestedTheme = queryTheme();
  const savedTheme = readPersistedSetting("vcalendar-theme");
  const userThemeSelected = localStorage.getItem("vcalendar-theme-user-set") === "true" || (savedTheme && savedTheme !== "sepia");
  const defaultVersion = localStorage.getItem("vcalendar-theme-default-version");
  const theme = requestedTheme || (userThemeSelected && savedTheme ? savedTheme : defaultVersion === "sepia-20260606" ? savedTheme || "sepia" : "sepia");
  setTheme(theme, Boolean(requestedTheme));
  localStorage.setItem("vcalendar-theme-default-version", "sepia-20260606");
  themeToggle.querySelectorAll("[data-theme-choice]").forEach((button) => {
    button.addEventListener("click", () => setTheme(button.dataset.themeChoice, true));
  });
}

function setTheme(theme, userSelected = false) {
  const nextTheme = ["day", "night", "sepia"].includes(theme) ? theme : "sepia";
  document.documentElement.dataset.theme = nextTheme;
  writePersistedSetting("vcalendar-theme", nextTheme);
  if (userSelected) localStorage.setItem("vcalendar-theme-user-set", "true");
  updateThemeButtons();
}

function updateThemeButtons() {
  const currentTheme = document.documentElement.dataset.theme || "sepia";
  themeToggle.querySelectorAll("[data-theme-choice]").forEach((button) => {
    const selected = button.dataset.themeChoice === currentTheme;
    button.classList.toggle("is-active", selected);
    button.setAttribute("aria-pressed", String(selected));
  });
}

function initFontSize() {
  const requestedFontSize = queryFontSize();
  const savedFontSize = readPersistedSetting("vcalendar-font-size");
  const userFontSelected = localStorage.getItem("vcalendar-font-size-user-set") === "true" || (savedFontSize && savedFontSize !== "large");
  setFontSize(requestedFontSize || (userFontSelected && savedFontSize ? savedFontSize : "normal"), Boolean(requestedFontSize));
  fontSizeToggle.querySelectorAll("[data-font-size-choice]").forEach((button) => {
    button.addEventListener("click", () => setFontSize(button.dataset.fontSizeChoice, true));
  });
}

function setFontSize(size, userSelected = false) {
  const nextSize = ["normal", "large", "xlarge"].includes(size) ? size : "normal";
  document.documentElement.dataset.fontSize = nextSize;
  writePersistedSetting("vcalendar-font-size", nextSize);
  if (userSelected) localStorage.setItem("vcalendar-font-size-user-set", "true");
  updateFontSizeButtons();
}

function updateFontSizeButtons() {
  const labels = {
    normal: tr("fontNormal"),
    large: tr("fontLarge"),
    xlarge: tr("fontExtraLarge")
  };
  const currentSize = document.documentElement.dataset.fontSize || "normal";
  fontSizeToggle.querySelectorAll("[data-font-size-choice]").forEach((button) => {
    const selected = button.dataset.fontSizeChoice === currentSize;
    const label = labels[button.dataset.fontSizeChoice] || button.dataset.fontSizeChoice;
    button.classList.toggle("is-active", selected);
    button.setAttribute("aria-pressed", String(selected));
    button.setAttribute("aria-label", label);
    button.setAttribute("title", label);
  });
}

function initEventsOnly() {
  const requested = queryBoolean("eventsOnly", "events-only", "onlyEvents", "only-events");
  const saved = localStorage.getItem("vcalendar-events-only");
  eventsOnlyInput.checked = requested === null ? saved === null ? true : saved === "true" : requested;
  eventsOnlyInput.addEventListener("change", () => {
    localStorage.setItem("vcalendar-events-only", String(eventsOnlyInput.checked));
  });
}

function initCompactView() {
  const requested = queryDisplayMode() ?? queryBoolean("compact", "compactView", "compact-view");
  const saved = localStorage.getItem("vcalendar-compact-view");
  const mobileDefault = window.matchMedia("(max-width: 700px)").matches;
  compactViewInput.checked = requested === null ? saved === null ? mobileDefault : saved === "true" : requested;
  syncCompactViewControls();
  compactViewInput.addEventListener("change", () => {
    localStorage.setItem("vcalendar-compact-view", String(compactViewInput.checked));
    syncCompactViewControls();
  });
}

function initEventFiltersFromQuery() {
  const value = queryValue("filters", "filter");
  if (!value) return;
  const requested = value
    .split(",")
    .map((item) => item.trim())
    .filter(Boolean);
  const options = [...eventFilterSelect.options];
  if (requested.some((item) => item.toLowerCase() === "all")) {
    options.forEach((option) => {
      option.selected = true;
    });
    return;
  }
  if (requested.some((item) => ["none", "off"].includes(item.toLowerCase()))) {
    options.forEach((option) => {
      option.selected = false;
    });
    return;
  }
  const normalized = new Set(requested.map((item) => item.toLowerCase()));
  options.forEach((option) => {
    option.selected = normalized.has(option.value.toLowerCase());
  });
}

function syncCompactViewControls() {
  if (compactViewInput.checked && mainControlsPanel) mainControlsPanel.open = false;
}

function tr(key) {
  return I18N[currentLanguage][key] || I18N.en[key] || key;
}

function localizeTithi(value) {
  if (currentLanguage !== "ru") return value;
  return value
    .split(" ")
    .map((part) => TITHI_RU[part] || part)
    .join(" ");
}

function localizePaksha(value) {
  if (currentLanguage !== "ru") return value;
  return TITHI_RU[value] || value;
}

function localizeNakshatra(value) {
  if (currentLanguage !== "ru") return value;
  return NAKSHATRA_RU[value] || value;
}

function localizeMasa(value) {
  if (currentLanguage !== "ru") return value;
  return value
    .split(" / ")
    .map((segment) =>
      segment
        .split(" ")
        .map((part) => MASA_RU[part] || part)
        .join(" ")
    )
    .join(" / ");
}

function localizeMasaCompact(value) {
  return localizeMasa(value)
    .replace(/\s+маса/gi, "")
    .replace(/\s+masa/gi, "");
}

function localizedEventField(event, field) {
  return event.i18n?.[currentLanguage]?.[field] || event[field] || "";
}

function localizeEventName(event) {
  return localizedEventField(event, "name");
}

function localizeEventDescription(event) {
  return localizeEventFullDescription(event) || localizeEventShortDescription(event);
}

function localizeEventShortDescription(event) {
  return localizedEventField(event, "description");
}

function localizeEventFullDescription(event) {
  return localizedEventField(event, "full_description");
}

function localizeClassification(value) {
  const map = {
    en: {
      viddha: "viddha",
      double_sunrise: "two sunrises",
      no_sunrise: "no sunrise",
      dashami_viddha_at_arunodaya: "Dashami at arunodaya",
      dashami_viddha_at_sunrise: "Dashami at sunrise",
      next_full_or_new_moon_is_vriddhi: "next Pratipat/Amavasya is vriddhi",
      vyanjuli_mahadvadashi: "Vyanjuli Mahadvadashi",
      paksavardhini_mahadvadashi: "Paksavardhini Mahadvadashi",
      dvadashi_suitable_for_ekadashi_fasting: "Dvadashi fasting day",
      unmilani: "Unmilani Mahadvadashi",
      trisprsa: "Trisprsa Mahadvadashi",
      unmilani_trisprsa: "Unmilani Trisprsa Mahadvadashi",
      trisprsa_after_dashami_viddha: "shifted after Dashami at arunodaya",
      suddha_after_dashami_viddha: "shifted after Dashami at arunodaya",
      trisprsa_after_dashami_sunrise: "shifted from previous day: Dashami at sunrise",
      suddha_after_dashami_sunrise: "shifted from previous day: Dashami at sunrise"
    },
    ru: {
      viddha: "виддха",
      double_sunrise: "два восхода",
      no_sunrise: "без восхода",
      dashami_viddha_at_arunodaya: "Дашами на арунодае",
      dashami_viddha_at_sunrise: "Дашами на восходе",
      next_full_or_new_moon_is_vriddhi: "следующая Пратипад/Амавасья - вриддхи",
      vyanjuli_mahadvadashi: "Вьянджули махадвадаши",
      paksavardhini_mahadvadashi: "Пакшавардхини махадвадаши",
      dvadashi_suitable_for_ekadashi_fasting: "пост на Двадаши",
      unmilani: "Унмилани махадвадаши",
      trisprsa: "Триспрша махадвадаши",
      unmilani_trisprsa: "Унмилани триспрша махадвадаши",
      trisprsa_after_dashami_viddha: "перенос: Дашами на арунодае",
      suddha_after_dashami_viddha: "перенос: Дашами на арунодае",
      trisprsa_after_dashami_sunrise: "перенос с предыдущего дня: Дашами на восходе",
      suddha_after_dashami_sunrise: "перенос с предыдущего дня: Дашами на восходе"
    }
  };
  return (map[currentLanguage] || map.en)[value] || value;
}

function ekadashiCalculationExplanation(event) {
  const rule = event.diagnostics?.rule_applied || event.classification || event.fast_day_type || "";
  const firstDate = event.candidate_date && event.candidate_date !== event.fast_date ? event.candidate_date : "";
  const fastDate = event.fast_date || "";
  const spanRu = firstDate && fastDate ? ` (${firstDate} и ${fastDate})` : "";
  const spanEn = firstDate && fastDate ? ` (${firstDate} and ${fastDate})` : "";
  const map = {
    en: {
      unmilani: `Ekadashi is present at two consecutive sunrises${spanEn}; by the Unmilani rule the fast is observed on the second solar day.`,
      unmilani_trisprsa: `Ekadashi is present at two consecutive sunrises${spanEn}, and the following Dvadashi/Trayodashi condition makes it Unmilani Trisprsa; the fast is observed on the second solar day.`,
      trisprsa: "Dvadashi is not available at the next sunrise in the normal way, so the fast follows the Trisprsa Mahadvadashi rule.",
      trisprsa_after_dashami_viddha: "The previous Ekadashi candidate was Dashami-viddha at arunodaya; the fast shifts to the next suitable Trisprsa day.",
      suddha_after_dashami_viddha: "The previous Ekadashi candidate was Dashami-viddha at arunodaya; the fast shifts to the next clean Ekadashi day.",
      trisprsa_after_dashami_sunrise: "The previous solar day began with Dashami at sunrise and Ekadashi started later; the fast is observed on the next suitable Trisprsa day.",
      suddha_after_dashami_sunrise: "The previous solar day began with Dashami at sunrise and Ekadashi started later; the fast is observed on the next clean Ekadashi day.",
      vyanjuli_mahadvadashi: "Dvadashi extends across two sunrises, so the fast follows the Vyanjuli Mahadvadashi rule.",
      paksavardhini_mahadvadashi: "The next Pratipat after Gaura paksha or Amavasya after Krishna paksha is vriddhi, so the fast follows the Paksavardhini Mahadvadashi rule.",
      dvadashi_suitable_for_ekadashi_fasting: "Ekadashi was affected by Dashami at arunodaya; the suitable fasting day is Dvadashi.",
      no_sunrise: "Ekadashi does not touch sunrise on a solar day, so the fast shifts to the next suitable day."
    },
    ru: {
      unmilani: `Экадаши присутствует на двух восходах подряд${spanRu}; по правилу Унмилани пост соблюдается во второй солнечный день.`,
      unmilani_trisprsa: `Экадаши присутствует на двух восходах подряд${spanRu}, а следующее условие Двадаши/Трайодаши делает случай Унмилани Триспрша; пост соблюдается во второй солнечный день.`,
      trisprsa: "Двадаши не доступна на следующем восходе обычным образом, поэтому пост определяется по правилу Триспрша Махадвадаши.",
      trisprsa_after_dashami_viddha: "Предыдущий кандидат Экадаши был Дашами-виддха на арунодае; пост переносится на следующий подходящий день Триспрша.",
      suddha_after_dashami_viddha: "Предыдущий кандидат Экадаши был Дашами-виддха на арунодае; пост переносится на следующий чистый день Экадаши.",
      trisprsa_after_dashami_sunrise: "Предыдущий солнечный день начался с Дашами на восходе, а Экадаши началась позже; пост соблюдается в следующий подходящий день Триспрша.",
      suddha_after_dashami_sunrise: "Предыдущий солнечный день начался с Дашами на восходе, а Экадаши началась позже; пост соблюдается в следующий чистый день Экадаши.",
      vyanjuli_mahadvadashi: "Двадаши растянулась на два восхода подряд, поэтому пост определяется по правилу Вьянджули Махадвадаши.",
      paksavardhini_mahadvadashi: "Следующая Пратипад после Гаура-пакши или Амавасья после Кришна-пакши является вриддхи, поэтому пост определяется по правилу Пакшавардхини Махадвадаши.",
      dvadashi_suitable_for_ekadashi_fasting: "Экадаши была затронута Дашами на арунодае; подходящим днём поста становится Двадаши.",
      no_sunrise: "Экадаши не попала на восход ни одного солнечного дня, поэтому пост переносится на следующий подходящий день."
    }
  };
  return (map[currentLanguage] || map.en)[rule] || "";
}

function ekadashiReasonLabel(classification) {
  if (!classification || classification === "standard" || classification === "suddha_ekadashi" || classification === "normal_ekadashi") return "";
  if (classification === "suddha_after_dashami_sunrise") return "";
  if (classification === "trisprsa_after_dashami_sunrise") return localizeClassification("trisprsa");
  return localizeClassification(classification);
}

function ekadashiDetailLine(event) {
  const reason = ekadashiReasonLabel(event.classification);
  if (reason && event.candidate_date && event.candidate_date !== event.fast_date) {
    return `${tr("fastDate")} ${event.fast_date}, ${reason} (${event.candidate_date})`;
  }
  return reason ? `${tr("fastDate")} ${event.fast_date}, ${reason}` : `${tr("fastDate")} ${event.fast_date}`;
}

function renderEventDetails(events) {
  return `
    <section class="event-details-panel" tabindex="-1">
      ${events.map((event) => renderEventDetail(event)).join("")}
    </section>
  `;
}

function renderEventDetail(event) {
  const isBioEvent = event.type === "vaishnava_appearance" || event.type === "vaishnava_disappearance";
  const shortDescription = localizeEventShortDescription(event) || eventNarrativeFallback(event, isBioEvent);
  const rawFullDescription = localizeEventFullDescription(event);
  const fullDescription = rawFullDescription ? renderDescriptionMarkdown(rawFullDescription) : "";
  const structuredNotes = renderEventStructuredNotes(event);
  return `
    <details class="event-detail-card ${eventClass(event)}">
      <summary class="event-detail-summary">
        <strong>${localizeEventName(event)}</strong>
        <span class="full-description-icon" aria-hidden="true"></span>
      </summary>
      <div class="event-detail-body">
        ${structuredNotes}
        ${structuredNotes || fullDescription ? "" : `<p>${shortDescription}</p>`}
        ${fullDescription ? `<div class="full-description-body">${fullDescription}</div>` : ""}
      </div>
    </details>
  `;
}

function renderFullDescription(description) {
  return `
    <details class="full-description">
      <summary aria-label="${tr("showFullDescription")}" title="${tr("showFullDescription")}">
        <span class="full-description-icon" aria-hidden="true"></span>
      </summary>
      <div class="full-description-body">${renderDescriptionMarkdown(description)}</div>
    </details>
  `;
}

function eventNarrativeFallback(event, isBioEvent) {
  if (isBioEvent) return tr("biographyPending");
  return tr("descriptionPending");
}

function renderEventStructuredNotes(event) {
  const benefits = localizedEventField(event, "benefits");
  const story = localizedEventField(event, "story");
  if (!benefits && !story) return "";
  return `
    <dl class="event-notes">
      ${benefits ? `<div><dt>${tr("benefits")}</dt><dd>${benefits}</dd></div>` : ""}
      ${story ? `<div><dt>${tr("story")}</dt><dd>${story}</dd></div>` : ""}
    </dl>
  `;
}

function localizeAvailability(value) {
  if (currentLanguage !== "ru") return value;
  return value === "not available" ? tr("notAvailable") : value;
}

try {
  init();
} catch (error) {
  console.error(error);
  calendarStatus.textContent = "Calculation failed";
  calendarGrid.innerHTML = `<div class="calendar-loading">Calendar failed to load. ${error.message}</div>`;
}
