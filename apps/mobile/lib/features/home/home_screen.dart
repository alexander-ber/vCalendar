import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart' show rootBundle;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../app/app_settings.dart';
import '../../app/app_theme.dart';
import '../../data/local/app_database.dart';
import '../../data/local/preferences_store.dart';
import '../../data/remote/content_update_service.dart';
import '../../data/repositories/mobile_calendar_repository.dart';
import '../../domain/date_utils.dart';
import '../../domain/models/calendar_location.dart';
import '../../domain/models/ekadashi_trace.dart';
import '../../domain/models/event_match_trace.dart';
import '../../domain/models/mobile_event.dart';
import '../../domain/models/month_day.dart';
import '../../domain/models/panchanga_day.dart';
import '../../domain/services/calendar_event_engine.dart';
import '../../domain/services/location_matcher_service.dart';
import '../../domain/services/month_grid_service.dart';
import '../../domain/services/jyotish_info_service.dart';
import '../../domain/services/panjika_yoga_service.dart';
import '../../domain/services/panchanga_calculator.dart';
import '../../domain/services/panchanga_formatter.dart';
import '../../domain/services/parana_engine.dart';

/// Argument bundle for [_computePanchangaRangeIsolate] - both fields are
/// plain data (no closures/native resources), so they cross the isolate
/// boundary safely.
class _PanchangaRangeArgs {
  const _PanchangaRangeArgs({required this.location, required this.dates});

  final CalendarLocation location;
  final List<DateTime> dates;
}

/// Runs in a spawned isolate (via `compute()`), never the UI isolate, so no
/// matter how long real astronomy for a wide date range takes, it can never
/// cause a dropped frame - unlike the chunked-with-yields approach tried
/// first, which measurably still let occasional big blocks slip through
/// under load (confirmed via integration_test/swipe_perf_test.dart and,
/// more importantly, on a real phone). Each spawned isolate has its own
/// fresh memory, so the timezone database (loaded once on the main isolate
/// in main.dart) needs reloading here too.
List<PanchangaDay> _computePanchangaRangeIsolate(_PanchangaRangeArgs args) {
  tzdata.initializeTimeZones();
  const calculator = PanchangaCalculator();
  return [
    for (final date in args.dates)
      calculator.calculateDay(date: date, location: args.location),
  ];
}

const _eventFilterDefinitions = [
  _EventFilterDefinition(
    id: 'ekadashi',
    ruLabel: 'Экадаши',
    enLabel: 'Ekadashi',
  ),
  _EventFilterDefinition(
    id: 'festival',
    ruLabel: 'Праздники',
    enLabel: 'Festivals',
  ),
  _EventFilterDefinition(id: 'avatar', ruLabel: 'Аватары', enLabel: 'Avatars'),
  _EventFilterDefinition(
    id: 'divine_appearance',
    ruLabel: 'Явления Господа',
    enLabel: 'Divine appearances',
  ),
  _EventFilterDefinition(
    id: 'avatar_associate',
    ruLabel: 'Спутники Господа',
    enLabel: 'Lord’s associates',
  ),
  _EventFilterDefinition(
    id: 'mahaprabhu_parsada',
    ruLabel: 'Паршады Махапрабху',
    enLabel: 'Mahaprabhu parsadas',
  ),
  _EventFilterDefinition(
    id: 'vaishnava_appearance',
    ruLabel: 'Явления вайшнавов',
    enLabel: 'Vaishnava appearances',
  ),
  _EventFilterDefinition(
    id: 'vaishnava_disappearance',
    ruLabel: 'Уходы вайшнавов',
    enLabel: 'Vaishnava disappearances',
  ),
  _EventFilterDefinition(
    id: 'deity_temple',
    ruLabel: 'Божества / храмы',
    enLabel: 'Deities / temples',
  ),
  _EventFilterDefinition(id: 'other', ruLabel: 'Другое', enLabel: 'Other'),
];

const _webEventTonePriority = [
  'ekadashi',
  'parana',
  'vaishnava',
  'festival',
  'deity',
  'purushottama',
  'notice',
];

String? _webEventTone(MobileEvent event) {
  if (event.eventType == 'ekadashi') return 'ekadashi';
  if (event.eventType == 'ekadashi_notice') return 'notice';
  if (event.eventType == 'parana' || event.eventType == 'janmashtami_parana') {
    return 'parana';
  }
  if (event.eventType == 'purushottama_boundary') return 'purushottama';
  if (event.eventType == 'festival' || event.eventType == 'divine_appearance') {
    return 'festival';
  }
  if (event.eventType == 'vaishnava_appearance' ||
      event.eventType == 'vaishnava_disappearance') {
    return 'vaishnava';
  }
  if (event.eventType == 'deity_installation' ||
      event.eventType == 'temple_opening' ||
      event.category == 'deity_temple') {
    return 'deity';
  }
  return null;
}

/// Single source of truth for event-category colors, shared by the day
/// details view (`_EventTile`) and the month-grid day cell (`_DayCell`) so
/// both agree with each other and with web's `--ekadashi`/`--parana`/
/// `--vaishnava`/`--festival`/`--deity` CSS custom properties (styles.css)
/// for the 3 themes web actually has (day/night/sepia) - `isDark`/`isSepia`
/// select which of web's 3 palettes to use; any other mobile-only theme
/// (ocean/forest/lotus/icon) falls back to the day palette, since those
/// have no web equivalent to align with.
_EventVisualStyle _eventVisualStyleForTone(
  String tone, {
  required bool isDark,
  required bool isSepia,
  required Color surface,
  required Color primary,
  required Color mutedText,
}) {
  switch (tone) {
    case 'ekadashi':
      return _EventVisualStyle(
        tone: tone,
        background: isDark
            ? const Color(0xFF3949AB).withValues(alpha: 0.24)
            : const Color(0xFFEEF1FF),
        foreground: isDark ? const Color(0xFFC7D2FE) : const Color(0xFF3949AB),
        border: const Color(0xFFD4A017),
      );
    case 'notice':
      return _EventVisualStyle(
        tone: tone,
        background: surface,
        foreground: mutedText,
        border: mutedText.withValues(alpha: 0.34),
      );
    case 'parana':
      return _EventVisualStyle(
        tone: tone,
        background: isDark
            ? const Color(0xFF6EE7B7).withValues(alpha: 0.13)
            : isSepia
            ? const Color(0xFFE6F5EE)
            : const Color(0xFFEEFAF5),
        foreground: isDark
            ? const Color(0xFF6EE7B7)
            : isSepia
            ? const Color(0xFF23705F)
            : const Color(0xFF3B8A78),
        border: isDark
            ? const Color(0xFF6EE7B7)
            : isSepia
            ? const Color(0xFF23705F)
            : const Color(0xFF3B8A78),
      );
    case 'vaishnava':
      return _EventVisualStyle(
        tone: tone,
        background: isDark
            ? const Color(0xFFC4B5FD).withValues(alpha: 0.14)
            : isSepia
            ? const Color(0xFFF3EBF8)
            : const Color(0xFFF6F1FB),
        foreground: isDark
            ? const Color(0xFFC4B5FD)
            : isSepia
            ? const Color(0xFF7A4CA0)
            : const Color(0xFF8667B8),
        border: isDark
            ? const Color(0xFFC4B5FD)
            : isSepia
            ? const Color(0xFF7A4CA0)
            : const Color(0xFF8667B8),
      );
    case 'deity':
      return _EventVisualStyle(
        tone: tone,
        background: isDark
            ? const Color(0xFF5EEAD4).withValues(alpha: 0.13)
            : isSepia
            ? const Color(0xFFF1F4D7)
            : const Color(0xFFF5F8E8),
        foreground: isDark
            ? const Color(0xFF5EEAD4)
            : isSepia
            ? const Color(0xFF626C1F)
            : const Color(0xFF6F8A38),
        border: isDark
            ? const Color(0xFF5EEAD4)
            : isSepia
            ? const Color(0xFF626C1F)
            : const Color(0xFF6F8A38),
      );
    case 'purushottama':
      return _EventVisualStyle(
        tone: tone,
        background: primary.withValues(alpha: isDark ? 0.14 : 0.10),
        foreground: primary,
        border: primary.withValues(alpha: 0.60),
      );
    case 'festival':
    default:
      return _EventVisualStyle(
        tone: tone,
        background: isDark
            ? const Color(0xFFFBBF24).withValues(alpha: 0.28)
            : isSepia
            ? const Color(0xFFFFDFAD)
            : const Color(0xFFFFE5BF),
        foreground: isDark
            ? const Color(0xFFFBBF24)
            : isSepia
            ? const Color(0xFF9A3412)
            : const Color(0xFFA66A2B),
        border: isDark
            ? const Color(0xFFFBBF24).withValues(alpha: 0.72)
            : isSepia
            ? const Color(0xFF9A3412).withValues(alpha: 0.42)
            : const Color(0xFFA66A2B).withValues(alpha: 0.36),
      );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.settings,
    required this.onSettingsChanged,
  });

  final AppSettings settings;
  final ValueChanged<AppSettings> onSettingsChanged;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final MonthGridService _monthGridService = const MonthGridService();
  final PanchangaCalculator _panchangaCalculator = const PanchangaCalculator();
  final LocationMatcherService _locationMatcherService =
      LocationMatcherService();
  final PreferencesStore _preferences = PreferencesStore();
  late final AppDatabase _database;
  late final MobileCalendarRepository _repository;
  late final ContentUpdateService _contentUpdateService;
  late CalendarEventEngine _calendarEventEngine;
  late Future<_HomeState> _state;
  late DateTime _visibleMonth;
  late DateTime _selectedDate;
  late DateTime _periodFrom;
  late DateTime _periodTo;
  final Map<String, PanchangaDay> _panchangaCache = {};
  final Map<String, List<PanchangaDay>> _periodBoundaryCache = {};
  final Set<String> _periodBoundaryLoading = {};
  final Map<String, _MonthPageData> _monthPageCache = {};
  final Set<String> _monthPageLoading = {};
  DateTime? _lastPrefetchedMonth;
  CalendarLocation? _gpsLocation;
  String? _gpsNearestLocationId;

  bool get _isRu => widget.settings.lang == 'ru';

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _visibleMonth = DateTime(today.year, today.month);
    _selectedDate = DateTime(today.year, today.month, today.day);
    _periodFrom = DateTime(today.year, today.month);
    _periodTo = DateTime(today.year, today.month + 1, 0);
    _database = AppDatabase();
    _repository = MobileCalendarRepository(_database);
    _contentUpdateService = ContentUpdateService(_database);
    // Load from the bundled SQLite seed immediately - the calendar should
    // never wait on a network round-trip just to show data that's already
    // on disk. The content-update check (manifest fetch + possibly an
    // events.json download, each its own network round-trip) used to run
    // *before* this, blocking the first paint for ~seconds on a normal
    // connection and far longer on a slow one. It now runs after, in the
    // background, and only triggers a reload if it actually installed
    // something.
    _state = _load();
    if (widget.settings.contentAutoUpdate) {
      _runStartupContentUpdateInBackground();
    }
  }

  Future<void> _runStartupContentUpdateInBackground() async {
    final installed = await _checkStartupContentUpdates();
    // Only reload (which resets _state to a fresh Future, dropping the
    // FutureBuilder back to its full-screen spinner, plus clears the
    // calendar grid's astronomy caches) when something actually changed.
    // Calling it unconditionally - the previous bug here - made every
    // startup show a pointless second "reload flash" a couple of seconds
    // after the first paint, even when the content check found nothing
    // new to install.
    if (mounted && installed) _reload();
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings.lang != widget.settings.lang ||
        oldWidget.settings.locationId != widget.settings.locationId) {
      _monthPageCache.clear();
      _periodBoundaryCache.clear();
      _state = _load();
    }
  }

  Future<_HomeState> _load() async {
    // Six independent reads (five SQLite queries plus a bundled-asset file
    // read) - kick them all off before awaiting any of them instead of
    // paying for them one after another.
    final summaryFuture = _repository.loadSummary(lang: widget.settings.lang);
    final locationsFuture = _repository.loadLocations(
      lang: widget.settings.lang,
    );
    final eventsFuture = _repository.loadRuleEvents(lang: widget.settings.lang);
    final languagesFuture = _repository.loadAvailableLanguages();
    final glossaryFuture = _repository.loadGlossary(lang: widget.settings.lang);
    final engineRulesFuture = _loadEngineRules();

    final summary = await summaryFuture;
    final locations = await locationsFuture;
    final events = await eventsFuture;
    final languages = await languagesFuture;
    final glossary = await glossaryFuture;
    final engineRules = await engineRulesFuture;
    _calendarEventEngine = CalendarEventEngine(
      engineRules,
      calculator: _panchangaCalculator,
    );
    return _HomeState(
      summary: summary,
      locations: locations,
      events: events,
      languages: languages,
      glossary: glossary,
    );
  }

  Future<Map<String, dynamic>> _loadEngineRules() async {
    final raw = await rootBundle.loadString('assets/engine-rules.json');
    return Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  void _reload() {
    setState(() {
      _monthPageCache.clear();
      _periodBoundaryCache.clear();
      _state = _load();
    });
  }

  void _changeSettings(AppSettings settings) {
    if (settings.locationId != widget.settings.locationId) {
      if (_gpsLocation != null &&
          settings.locationId != _gpsNearestLocationId) {
        _gpsLocation = null;
        _gpsNearestLocationId = null;
      }
      _panchangaCache.clear();
    }
    widget.onSettingsChanged(settings);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isTablet = width >= 700;

    return Scaffold(
      body: SafeArea(
        child: FutureBuilder<_HomeState>(
          future: _state,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return _ErrorState(
                error: snapshot.error.toString(),
                onRetry: _reload,
              );
            }
            final state = snapshot.requireData;
            final storedLocation = _storedLocation(state.locations);
            final selectedLocation = _gpsLocation ?? storedLocation;
            _prefetchAdjacentMonths(
              month: _visibleMonth,
              selectedLocation: selectedLocation,
              events: state.events,
            );
            final compactMode = widget.settings.compactMode && !isTablet;
            // Non-blocking: same cache/async-load _MonthCalendarCard's
            // PageView pages use (see _MonthPageData's doc) - a null here
            // just means _visibleMonth's astronomy hasn't finished warming
            // yet, so the selected-day card/Masa banner briefly show empty
            // instead of freezing a frame on ~60 days of real computation.
            final monthPageData = _monthPageDataIfReady(
              month: _visibleMonth,
              selectedLocation: selectedLocation,
              events: state.events,
            );
            final eventMap =
                monthPageData?.eventMap ?? <String, List<MobileEvent>>{};
            final panchangaMonthDays =
                monthPageData?.panchangaDays ?? <PanchangaDay>[];
            final selectedPanchanga = selectedLocation == null
                ? null
                : _calculateDay(
                    date: _selectedDate,
                    location: selectedLocation,
                  );
            final nextSelectedPanchanga = selectedLocation == null
                ? null
                : _calculateDay(
                    date: addCalendarDays(_selectedDate, 1),
                    location: selectedLocation,
                  );
            final selectedEvents = eventMap[_dateKey(_selectedDate)] ?? [];
            final paranaForSelectedDay = selectedLocation == null
                ? null
                : _paranaResultForDay(
                    location: selectedLocation,
                    date: _selectedDate,
                  );
            final paranaForNextDay = selectedLocation == null
                ? null
                : _paranaResultForDay(
                    location: selectedLocation,
                    date: addCalendarDays(_selectedDate, 1),
                  );
            final janmashtamiParanaForSelectedDay = selectedLocation == null
                ? null
                : _singleDayFastParanaResultForDay(
                    location: selectedLocation,
                    date: _selectedDate,
                    eventRules: state.events,
                  );
            final janmashtamiParanaForNextDay = selectedLocation == null
                ? null
                : _singleDayFastParanaResultForDay(
                    location: selectedLocation,
                    date: addCalendarDays(_selectedDate, 1),
                    eventRules: state.events,
                  );

            return CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(isTablet ? 28 : 16),
                    child: _Header(
                      isRu: _isRu,
                      onSearchTap: () => _openSearchSheet(
                        selectedLocation: selectedLocation,
                        events: state.events,
                      ),
                      onSettingsTap: () => _openSettingsSheet(
                        locations: state.locations,
                        selectedLocation: storedLocation,
                        exportLocation: selectedLocation,
                        events: state.events,
                        languages: state.languages,
                      ),
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    isTablet ? 28 : 16,
                    0,
                    isTablet ? 28 : 16,
                    32,
                  ),
                  sliver: SliverList.list(
                    children: [
                      if (selectedLocation == null) ...[
                        _LocationPromptCard(
                          onTap: () => _openSettingsSheet(
                            locations: state.locations,
                            selectedLocation: storedLocation,
                            exportLocation: selectedLocation,
                            events: state.events,
                            languages: state.languages,
                          ),
                          isRu: _isRu,
                        ),
                        const SizedBox(height: 16),
                      ],
                      _MonthCalendarCard(
                        month: _visibleMonth,
                        selectedDate: _selectedDate,
                        compactMode: compactMode,
                        weekStart: selectedLocation?.weekStart ?? 1,
                        isRu: _isRu,
                        pageDataFor: (month) => _monthPageDataIfReady(
                          month: month,
                          selectedLocation: selectedLocation,
                          events: state.events,
                        ),
                        onlyDaysWithEvents: widget.settings.onlyDaysWithEvents,
                        digitFont: widget.settings.calendarDigitFont,
                        digitBold: widget.settings.calendarDigitBold,
                        digitItalic: widget.settings.calendarDigitItalic,
                        digitScale: widget.settings.calendarDigitScale,
                        onMonthPickerRequested: () =>
                            _openMonthPicker(initialMonth: _visibleMonth),
                        onMonthChanged: (month) {
                          setState(() => _visibleMonth = month);
                        },
                        onDaySelected: (date) {
                          setState(() => _selectedDate = date);
                        },
                      ),
                      const SizedBox(height: 16),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 240),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) {
                          final offset = Tween<Offset>(
                            begin: const Offset(0, 0.035),
                            end: Offset.zero,
                          ).animate(animation);
                          return FadeTransition(
                            opacity: animation,
                            child: SlideTransition(
                              position: offset,
                              child: child,
                            ),
                          );
                        },
                        child: _SelectedDayCard(
                          key: ValueKey(
                            'selected-${_dateKey(_selectedDate)}-${selectedLocation?.id}',
                          ),
                          date: _selectedDate,
                          location: selectedLocation,
                          events: selectedEvents,
                          panchanga: selectedPanchanga,
                          nextPanchanga: nextSelectedPanchanga,
                          paranaForSelectedDay: paranaForSelectedDay,
                          paranaForNextDay: paranaForNextDay,
                          janmashtamiParanaForSelectedDay:
                              janmashtamiParanaForSelectedDay,
                          janmashtamiParanaForNextDay:
                              janmashtamiParanaForNextDay,
                          bengaliSolarMonth: selectedPanchanga == null
                              ? null
                              : _panchangaCalculator.bengaliSolarMonth(
                                  selectedPanchanga.sunrise,
                                ),
                          isRu: _isRu,
                          periodNotice: panchangaMonthDays.isEmpty
                              ? null
                              : _MasaPeriodNoticeCard(
                                  days: panchangaMonthDays,
                                  location: selectedLocation,
                                  calculateDay: (date, location) =>
                                      _calculateDay(
                                        date: date,
                                        location: location,
                                      ),
                                  boundaryCache: _periodBoundaryCache,
                                  boundaryLoading: _periodBoundaryLoading,
                                  onBoundaryReady: () {
                                    if (mounted) setState(() {});
                                  },
                                  isRu: _isRu,
                                ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _SeedSummaryCard(summary: state.summary, isRu: _isRu),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _openSettingsSheet({
    required List<CalendarLocation> locations,
    required CalendarLocation? selectedLocation,
    required CalendarLocation? exportLocation,
    required List<MobileEvent> events,
    required List<String> languages,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return _SettingsSheet(
          settings: widget.settings,
          locations: locations,
          languages: languages,
          selectedLocation: selectedLocation,
          periodFrom: _periodFrom,
          periodTo: _periodTo,
          isRu: _isRu,
          onSettingsChanged: _changeSettings,
          onPeriodChanged: _setPeriod,
          onDetectLocation: () => _detectGpsLocation(locations),
          onCheckUpdates: _checkContentUpdates,
          onExportRequested: exportLocation == null
              ? null
              : (from, to) => _exportCalendar(
                  location: exportLocation,
                  events: events,
                  from: from,
                  to: to,
                ),
        );
      },
    );
  }

  Future<ContentUpdateResult> _checkContentUpdates() async {
    final result = await _contentUpdateService.checkAndInstall();
    await _preferences.markContentUpdateChecked(result.checkedAt);
    if (mounted) _reload();
    return result;
  }

  Future<bool> _checkStartupContentUpdates() async {
    try {
      final result = await _contentUpdateService.checkAndInstall();
      await _preferences.markContentUpdateChecked(result.checkedAt);
      return result.installedFiles > 0;
    } catch (error) {
      await _preferences.markContentUpdateChecked(DateTime.now().toUtc());
      debugPrint('Startup content update skipped: $error');
      return false;
    }
  }

  Future<void> _openSearchSheet({
    required CalendarLocation? selectedLocation,
    required List<MobileEvent> events,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) {
        return _EventSearchSheet(
          settings: widget.settings,
          events: events,
          isRu: _isRu,
          onSettingsChanged: _changeSettings,
          onJumpToEvent: selectedLocation == null
              ? null
              : (event) => _jumpToEvent(event, selectedLocation, events),
        );
      },
    );
  }

  Future<void> _openMonthPicker({required DateTime initialMonth}) async {
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      showDragHandle: true,
      builder: (context) =>
          _MonthYearPickerSheet(initialMonth: initialMonth, isRu: _isRu),
    );
    if (picked == null) return;
    setState(() {
      _visibleMonth = DateTime(picked.year, picked.month);
    });
  }

  void _setPeriod(DateTime from, DateTime to) {
    setState(() {
      _periodFrom = from;
      _periodTo = to;
      _visibleMonth = DateTime(from.year, from.month);
      _selectedDate = from;
    });
  }

  Future<String?> _exportCalendar({
    required CalendarLocation location,
    required List<MobileEvent> events,
    required DateTime from,
    required DateTime to,
  }) async {
    final lines = <String>[
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//Sree Caitanya Sridhar Seva Ashram//vCalendar Mobile//EN',
      'CALSCALE:GREGORIAN',
    ];

    final eventsMap = _computeEventsMap(
      from: from,
      to: to,
      location: location,
      events: events,
    );
    for (
      var date = DateTime(from.year, from.month, from.day);
      !date.isAfter(to);
      date = addCalendarDays(date, 1)
    ) {
      final matched = (eventsMap[_dateKey(date)] ?? const <MobileEvent>[])
          .where(_eventAllowedBySettings)
          .toList(growable: false);
      for (final event in matched) {
        final stamp = DateTime.now().toUtc();
        lines
          ..add('BEGIN:VEVENT')
          ..add('UID:${event.id}-${_dateKey(date)}@vcalendar-mobile')
          ..add('DTSTAMP:${_icsDateTime(stamp)}')
          ..add('DTSTART;VALUE=DATE:${_icsDate(date)}')
          ..add('DTEND;VALUE=DATE:${_icsDate(addCalendarDays(date, 1))}')
          ..add('SUMMARY:${_icsText(event.name)}');
        final description = event.shortDescription ?? event.fullDescription;
        if (description != null && description.trim().isNotEmpty) {
          lines.add('DESCRIPTION:${_icsText(description)}');
        }
        lines.add('END:VEVENT');
      }
    }
    lines.add('END:VCALENDAR');

    final dir = await getApplicationDocumentsDirectory();
    final file = File(
      '${dir.path}/vcalendar_${_dateKey(from)}_${_dateKey(to)}.ics',
    );
    await file.writeAsString(lines.join('\r\n'), flush: true);
    return file.path;
  }

  String _icsDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}${date.month.toString().padLeft(2, '0')}${date.day.toString().padLeft(2, '0')}';

  String _icsDateTime(DateTime date) =>
      '${_icsDate(date)}T${date.hour.toString().padLeft(2, '0')}${date.minute.toString().padLeft(2, '0')}${date.second.toString().padLeft(2, '0')}Z';

  String _icsText(String value) {
    return value
        .replaceAll(r'\', r'\\')
        .replaceAll('\n', r'\n')
        .replaceAll(',', r'\,')
        .replaceAll(';', r'\;');
  }

  void _jumpToEvent(
    MobileEvent event,
    CalendarLocation location,
    List<MobileEvent> allEvents,
  ) {
    final year = _selectedDate.year;
    final eventsMap = _computeEventsMap(
      from: DateTime(year, 1, 1),
      to: DateTime(year, 12, 31),
      location: location,
      events: allEvents,
    );
    for (
      var date = DateTime(year);
      date.year == year;
      date = addCalendarDays(date, 1)
    ) {
      final matched = eventsMap[_dateKey(date)] ?? const <MobileEvent>[];
      if (!matched.any((e) => e.id == event.id)) {
        continue;
      }
      setState(() {
        _visibleMonth = DateTime(date.year, date.month);
        _selectedDate = date;
        _periodFrom = DateTime(date.year, date.month);
        _periodTo = DateTime(date.year, date.month + 1, 0);
      });
      Navigator.of(context).maybePop();
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isRu
              ? 'Событие не найдено в $year году для выбранного места.'
              : 'Event was not found in $year for the selected location.',
        ),
      ),
    );
  }

  Future<LocationMatchResult> _detectGpsLocation(
    List<CalendarLocation> locations,
  ) async {
    final result = await _locationMatcherService.detectNearest(locations);
    final gpsLocation = CalendarLocation(
      id: 'gps-${result.latitude.toStringAsFixed(5)}-${result.longitude.toStringAsFixed(5)}-${result.location.id}',
      name: _isRu ? 'Текущая GPS-позиция' : 'Current GPS position',
      countryName: '${result.location.name}, ${result.location.countryName}',
      timezone: result.timezone,
      latitude: result.latitude,
      longitude: result.longitude,
      weekStart: result.location.weekStart,
    );
    if (mounted) {
      setState(() {
        _gpsLocation = gpsLocation;
        _gpsNearestLocationId = result.location.id;
        _panchangaCache.clear();
      });
    }
    return result;
  }

  CalendarLocation? _storedLocation(List<CalendarLocation> locations) {
    if (locations.isEmpty) return null;
    return locations
            .where((item) => item.id == widget.settings.locationId)
            .firstOrNull ??
        locations.first;
  }

  /// Warms [_monthPageCache] for the months next to [month] once it's
  /// settled as `_visibleMonth`, so swiping there usually finds it already
  /// cached. Runs once per month (guarded by [_lastPrefetchedMonth]),
  /// deferred to after the current frame so it never competes with the
  /// frame that's actually animating/settling.
  ///
  /// This is a head start, not a guarantee - swiping sooner than the
  /// background warm-up can finish is normal (confirmed with
  /// integration_test/swipe_perf_test.dart's real FrameTiming capture) and
  /// is handled by [_monthPageDataIfReady] showing a placeholder instead of
  /// computing live, not by this prefetch racing to win.
  void _prefetchAdjacentMonths({
    required DateTime month,
    required CalendarLocation? selectedLocation,
    required List<MobileEvent> events,
  }) {
    final key = DateTime(month.year, month.month);
    if (_lastPrefetchedMonth != null &&
        _lastPrefetchedMonth!.year == key.year &&
        _lastPrefetchedMonth!.month == key.month) {
      return;
    }
    _lastPrefetchedMonth = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // +-2, not just +-1: PageView's `allowImplicitScrolling` only
      // pre-builds one page past the edge, so a quick multi-month swipe
      // (or a fast fling) can still outrun a +-1 warm-up and land on an
      // uncached page. Going out to +-2 gives swiping enough of a head
      // start to stay ahead of that in normal use.
      for (final offset in [-2, -1, 1, 2]) {
        _ensureMonthPageWarm(
          month: DateTime(key.year, key.month + offset),
          selectedLocation: selectedLocation,
          events: events,
        );
      }
    });
  }

  /// Non-blocking read for live [PageView] builds: returns the cached page
  /// instantly, or `null` on a miss - [_MonthCalendarCard] shows a
  /// lightweight placeholder for `null` instead of blocking a frame on
  /// real astronomy. Also kicks off (deduped via [_monthPageLoading]) the
  /// same background warm-up [_prefetchAdjacentMonths] uses, so whichever
  /// finishes first - background prefetch or this on-demand load - the
  /// page rebuilds with real data once it's ready.
  _MonthPageData? _monthPageDataIfReady({
    required DateTime month,
    required CalendarLocation? selectedLocation,
    required List<MobileEvent> events,
  }) {
    final cacheKey = '${month.year}-${month.month}-${selectedLocation?.id}';
    final cached = _monthPageCache[cacheKey];
    if (cached != null) return cached;
    _ensureMonthPageWarm(
      month: month,
      selectedLocation: selectedLocation,
      events: events,
    );
    return null;
  }

  /// Starts [_prefetchMonthAsync] for [month] unless it's already cached or
  /// already loading (tracked in [_monthPageLoading], shared between
  /// [_prefetchAdjacentMonths] and [_monthPageDataIfReady] so the two never
  /// duplicate work for the same page) - rebuilds once it completes so any
  /// placeholder currently showing that page picks up the real data.
  void _ensureMonthPageWarm({
    required DateTime month,
    required CalendarLocation? selectedLocation,
    required List<MobileEvent> events,
  }) {
    final cacheKey = '${month.year}-${month.month}-${selectedLocation?.id}';
    if (_monthPageCache.containsKey(cacheKey)) return;
    if (!_monthPageLoading.add(cacheKey)) return;
    _prefetchMonthAsync(
      month: month,
      selectedLocation: selectedLocation,
      events: events,
    ).then((_) {
      _monthPageLoading.remove(cacheKey);
      if (mounted) setState(() {});
    });
  }

  /// Warms [_panchangaCache] for every day [_monthPageDataFor] will need
  /// for [month], genuinely off the UI thread via [_computePanchangaRangeIsolate]
  /// (unlike the day-by-day chunked-with-yields version this replaced,
  /// which still measurably let big blocks through under load - confirmed
  /// on a real device, not just guessed).
  ///
  /// Only the visible month's own ~30-42 days are computed and awaited
  /// here, so the grid can render as soon as that (fast) isolate call
  /// returns. The much wider +-200 day window [_MasaPeriodNoticeCard]'s
  /// period-boundary walk needs (Chaturmasya spans ~4 months) is then
  /// warmed separately in the background (fired via [unawaited]), so a
  /// cold start isn't stuck computing ~400 days of real astronomy before
  /// showing anything - that one-shot blocking call was the actual ~3-4s
  /// startup stall (confirmed on a real device: the day-info card, which
  /// doesn't go through this path, already rendered instantly while the
  /// grid sat on a spinner waiting for the full window).
  Future<void> _prefetchMonthAsync({
    required DateTime month,
    required CalendarLocation? selectedLocation,
    required List<MobileEvent> events,
  }) async {
    final cacheKey = '${month.year}-${month.month}-${selectedLocation?.id}';
    if (_monthPageCache.containsKey(cacheKey)) return;

    if (selectedLocation != null) {
      final days = _monthGridService.buildMonth(
        month: month,
        weekStart: selectedLocation.weekStart,
      );
      final visibleDays = days.where((d) => d.inCurrentMonth).toList();
      if (visibleDays.isNotEmpty) {
        await _ensurePanchangaRangeCached(
          selectedLocation: selectedLocation,
          from: visibleDays.first.date,
          to: visibleDays.last.date,
        );
        if (!mounted) return;
        unawaited(
          _ensurePanchangaRangeCached(
            selectedLocation: selectedLocation,
            from: addCalendarDays(visibleDays.first.date, -200),
            to: addCalendarDays(visibleDays.last.date, 200),
          ).then((_) {
            if (mounted) setState(() {});
          }),
        );
      }
    }
    if (!mounted) return;
    _monthPageDataFor(
      month: month,
      selectedLocation: selectedLocation,
      events: events,
    );
  }

  /// Computes and caches every [from]..[to] day not already in
  /// [_panchangaCache], in one spawned isolate - already-cached dates are
  /// filtered out first, so repeated/overlapping calls only ever compute
  /// what's genuinely new.
  Future<void> _ensurePanchangaRangeCached({
    required CalendarLocation selectedLocation,
    required DateTime from,
    required DateTime to,
  }) async {
    final missingDates = <DateTime>[];
    var cursor = from;
    while (!cursor.isAfter(to)) {
      final panchangaKey = '${selectedLocation.id}:${_dateKey(cursor)}';
      if (!_panchangaCache.containsKey(panchangaKey)) {
        missingDates.add(cursor);
      }
      cursor = addCalendarDays(cursor, 1);
    }
    if (missingDates.isEmpty) return;
    final computed = await compute(
      _computePanchangaRangeIsolate,
      _PanchangaRangeArgs(location: selectedLocation, dates: missingDates),
    );
    if (!mounted) return;
    for (var i = 0; i < missingDates.length; i += 1) {
      final panchangaKey =
          '${selectedLocation.id}:${_dateKey(missingDates[i])}';
      _panchangaCache[panchangaKey] = computed[i];
    }
  }

  /// Computes (and caches) the day grid + event dots for one calendar page
  /// (an arbitrary month, not just [_visibleMonth]) - [_MonthCalendarCard]
  /// calls this per page as the user swipes, including for the
  /// not-yet-current neighbor page while a drag is in flight. Cached by
  /// month+location since it re-runs real astronomy for every visible day;
  /// cleared wherever [_state] is reassigned (content changed) - see
  /// [_reload]/[didUpdateWidget].
  _MonthPageData _monthPageDataFor({
    required DateTime month,
    required CalendarLocation? selectedLocation,
    required List<MobileEvent> events,
  }) {
    final cacheKey = '${month.year}-${month.month}-${selectedLocation?.id}';
    final cached = _monthPageCache[cacheKey];
    if (cached != null) return cached;

    final days = _monthGridService.buildMonth(
      month: month,
      weekStart: selectedLocation?.weekStart ?? 1,
    );
    final eventMap = selectedLocation == null
        ? <String, List<MobileEvent>>{}
        : _eventsForVisibleDays(
            days: days,
            location: selectedLocation,
            events: events,
          );
    final panchangaDays = selectedLocation == null
        ? <PanchangaDay>[]
        : [
            for (final day in days)
              if (day.inCurrentMonth)
                _calculateDay(date: day.date, location: selectedLocation),
          ];
    final tones = _calendarDayTones(
      panchangaDays: panchangaDays,
      eventMap: eventMap,
    );
    final data = _MonthPageData(
      days: days,
      eventCounts: {
        for (final entry in tones.entries) entry.key: entry.value.length,
      },
      eventCategories: {
        for (final entry in tones.entries) entry.key: entry.value.first,
      },
      panchangaDays: panchangaDays,
      eventMap: eventMap,
    );
    _monthPageCache[cacheKey] = data;
    return data;
  }

  Map<String, List<MobileEvent>> _eventsForVisibleDays({
    required List<MonthDay> days,
    required CalendarLocation location,
    required List<MobileEvent> events,
  }) {
    final visibleDays = days.where((item) => item.inCurrentMonth).toList();
    if (visibleDays.isEmpty) return const {};
    final eventsMap = _computeEventsMap(
      from: visibleDays.first.date,
      to: visibleDays.last.date,
      location: location,
      events: events,
    );
    final result = <String, List<MobileEvent>>{};
    for (final day in visibleDays) {
      final key = _dateKey(day.date);
      final filtered = (eventsMap[key] ?? const <MobileEvent>[])
          .where(_eventAllowedBySettings)
          .toList(growable: false);
      if (filtered.isNotEmpty) result[key] = filtered;
    }
    return result;
  }

  bool _eventAllowedBySettings(MobileEvent event) {
    final filters = widget.settings.enabledEventCategories;
    if (filters.isEmpty) return true;
    return filters.contains(_eventFilterType(event)) ||
        filters.contains(event.category) ||
        filters.contains(_eventCategoryGroup(event.category));
  }

  Map<String, List<String>> _calendarDayTones({
    required List<PanchangaDay> panchangaDays,
    required Map<String, List<MobileEvent>> eventMap,
  }) {
    final tonesByDate = <String, List<String>>{};
    for (final panchanga in panchangaDays) {
      final key = _dateKey(panchanga.date);
      final events = eventMap[key];
      if (events != null && events.isNotEmpty) {
        final tones = _eventTones(events);
        if (tones.isNotEmpty) {
          tonesByDate[key] = tones;
        }
      }
    }
    return tonesByDate;
  }

  List<String> _eventTones(List<MobileEvent> events) {
    final tones = events.map(_webEventTone).whereType<String>().toSet();
    return [
      for (final tone in _webEventTonePriority)
        if (tones.contains(tone)) tone,
    ];
  }

  String _eventFilterType(MobileEvent event) {
    if (event.eventType == 'ekadashi' || event.eventType == 'ekadashi_notice') {
      return 'ekadashi';
    }
    if (event.eventType == 'parana' ||
        event.eventType == 'janmashtami_parana') {
      return 'parana';
    }
    if (event.eventType == 'purushottama_boundary') return 'purushottama';
    if (event.eventType == 'divine_appearance') return 'divineAppearance';
    if (event.eventType == 'vaishnava_appearance') {
      return 'vaishnavaAppearance';
    }
    if (event.eventType == 'vaishnava_disappearance') {
      return 'vaishnavaDisappearance';
    }
    if (event.eventType == 'deity_installation' ||
        event.eventType == 'temple_opening' ||
        event.category == 'deity_temple') {
      return 'deityTemple';
    }
    return 'festival';
  }

  String _eventCategoryGroup(String category) {
    if (category == 'ekadashi') return 'ekadashi';
    if (category.contains('appearance')) return 'appearance';
    if (category.contains('disappearance')) return 'disappearance';
    if (category == 'avatar' ||
        category == 'avatar_associate' ||
        category == 'festival' ||
        category == 'mahaprabhu_parsada') {
      return 'festival';
    }
    if (category == 'deity_temple') return 'deity_temple';
    return 'other';
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  PanchangaDay _calculateDay({
    required DateTime date,
    required CalendarLocation location,
  }) {
    final key = '${location.id}:${_dateKey(date)}';
    final cached = _panchangaCache[key];
    if (cached != null) return cached;
    final calculated = _panchangaCalculator.calculateDay(
      date: date,
      location: location,
    );
    _panchangaCache[key] = calculated;
    return calculated;
  }

  /// Builds a [PanchangaDay] list covering [from]..[to] inclusive, using
  /// the memoized [_calculateDay] per day. Ekadashi classification and
  /// event matching both need neighbor days (and, for Ekadashi, a full
  /// lunar-month-ish window for the forward Paksavardhini scan), so callers
  /// should pad [from]/[to] generously - see [_computeEventsMap] and
  /// [_paranaResultForDay].
  List<PanchangaDay> _dayRange({
    required DateTime from,
    required DateTime to,
    required CalendarLocation location,
  }) {
    final days = <PanchangaDay>[];
    var cursor = DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day);
    while (!cursor.isAfter(end)) {
      days.add(_calculateDay(date: cursor, location: location));
      cursor = addCalendarDays(cursor, 1);
    }
    return days;
  }

  /// Computes the full day-event map (Ekadashi fast/notice/parana display,
  /// rule-matched festivals with shift/anchor resolution, Purushottama/
  /// Bhishma notices) for [from]..[to], mirrors
  /// js/calendar-engine.js's generateCalendarRange - including its 10ish
  /// day padding on each side so boundary-day classification stays correct.
  Map<String, List<MobileEvent>> _computeEventsMap({
    required DateTime from,
    required DateTime to,
    required CalendarLocation location,
    required List<MobileEvent> events,
  }) {
    final days = _dayRange(
      from: addCalendarDays(from, -15),
      to: addCalendarDays(to, 15),
      location: location,
    );
    return _calendarEventEngine.attachEvents(
      days: days,
      location: location,
      eventRules: events,
      isRu: _isRu,
    );
  }

  /// Looks up the raw [ParanaResult] (for the detailed formula breakdown
  /// UI) whose Parana date is [date]. Separate from [_computeEventsMap]
  /// because the day's displayed "parana" event only carries a
  /// pre-formatted summary string, not the underlying DateTimes.
  ParanaResult? _paranaResultForDay({
    required CalendarLocation location,
    required DateTime date,
  }) {
    final days = _dayRange(
      from: addCalendarDays(date, -35),
      to: addCalendarDays(date, 2),
      location: location,
    );
    return _calendarEventEngine
        .findFastByParanaDate(days: days, location: location, paranaDate: date)
        ?.parana;
  }

  /// Same idea as [_paranaResultForDay], but for single-day fasts that
  /// aren't Ekadashi (currently only Sri Krishna Janmashtami) - these need
  /// [eventRules] since, unlike Ekadashi, they're matched as an ordinary
  /// rule event rather than classified purely from astronomy.
  ParanaResult? _singleDayFastParanaResultForDay({
    required CalendarLocation location,
    required DateTime date,
    required List<MobileEvent> eventRules,
  }) {
    final days = _dayRange(
      from: addCalendarDays(date, -2),
      to: addCalendarDays(date, 2),
      location: location,
    );
    return _calendarEventEngine.findSingleDayFastParanaByDate(
      days: days,
      location: location,
      eventRules: eventRules,
      paranaDate: date,
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.isRu,
    required this.onSearchTap,
    required this.onSettingsTap,
  });

  final bool isRu;
  final VoidCallback onSearchTap;
  final VoidCallback onSettingsTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Image.asset(
              'assets/images/scsashram-logo.png',
              width: 66,
              height: 66,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _HeaderTitleLine(
                    lines: isRu
                        ? const ['Вайшнавский', 'календарь']
                        : const ['Vaishnava', 'Calendar'],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _AnimatedHeaderIconButton(
              tooltip: isRu ? 'Поиск' : 'Search',
              onPressed: onSearchTap,
              icon: const Icon(Icons.search),
              spin: false,
            ),
            const SizedBox(width: 6),
            _AnimatedHeaderIconButton(
              tooltip: isRu ? 'Настройки' : 'Settings',
              onPressed: onSettingsTap,
              icon: const Icon(Icons.settings),
              spin: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _AnimatedHeaderIconButton extends StatefulWidget {
  const _AnimatedHeaderIconButton({
    required this.tooltip,
    required this.onPressed,
    required this.icon,
    required this.spin,
  });

  final String tooltip;
  final VoidCallback onPressed;
  final Icon icon;
  final bool spin;

  @override
  State<_AnimatedHeaderIconButton> createState() =>
      _AnimatedHeaderIconButtonState();
}

class _AnimatedHeaderIconButtonState extends State<_AnimatedHeaderIconButton> {
  double _turns = 0;
  double _scale = 1;

  void _tap() {
    setState(() {
      _turns += widget.spin ? 1 : 0.0;
      _scale = 0.82;
    });
    Future<void>.delayed(const Duration(milliseconds: 130), () {
      if (mounted) setState(() => _scale = 1);
    });
    Future<void>.delayed(const Duration(milliseconds: 150), () {
      if (mounted) widget.onPressed();
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _scale,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutBack,
      child: IconButton.filledTonal(
        tooltip: widget.tooltip,
        onPressed: _tap,
        icon: AnimatedRotation(
          turns: _turns,
          duration: const Duration(milliseconds: 520),
          curve: Curves.easeOutBack,
          child: widget.icon,
        ),
      ),
    );
  }
}

class _HeaderTitleLine extends StatelessWidget {
  const _HeaderTitleLine({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Text(
              line,
              maxLines: 1,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
                height: 0.98,
              ),
            ),
        ],
      ),
    );
  }
}

class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet({
    required this.settings,
    required this.locations,
    required this.languages,
    required this.selectedLocation,
    required this.periodFrom,
    required this.periodTo,
    required this.isRu,
    required this.onSettingsChanged,
    required this.onPeriodChanged,
    required this.onDetectLocation,
    required this.onCheckUpdates,
    required this.onExportRequested,
  });

  final AppSettings settings;
  final List<CalendarLocation> locations;
  final List<String> languages;
  final CalendarLocation? selectedLocation;
  final DateTime periodFrom;
  final DateTime periodTo;
  final bool isRu;
  final ValueChanged<AppSettings> onSettingsChanged;
  final void Function(DateTime from, DateTime to) onPeriodChanged;
  final Future<LocationMatchResult> Function() onDetectLocation;
  final Future<ContentUpdateResult> Function() onCheckUpdates;
  final Future<String?> Function(DateTime from, DateTime to)? onExportRequested;

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  late AppSettings _settings;
  late DateTime _periodFrom;
  late DateTime _periodTo;
  bool _detectingLocation = false;
  bool _checkingUpdates = false;
  String? _locationStatus;
  String? _updateStatus;
  late final Future<PackageInfo> _packageInfoFuture;
  bool get _isRu => _settings.lang == 'ru';

  @override
  void initState() {
    super.initState();
    _settings = widget.settings;
    _periodFrom = widget.periodFrom;
    _periodTo = widget.periodTo;
    _packageInfoFuture = PackageInfo.fromPlatform();
  }

  void _change(AppSettings settings) {
    setState(() => _settings = settings);
    widget.onSettingsChanged(settings);
  }

  String _themeLabel(AppThemeMode mode) {
    return switch (mode) {
      AppThemeMode.day => _isRu ? 'День' : 'Day',
      AppThemeMode.night => _isRu ? 'Ночь' : 'Night',
      AppThemeMode.sepia => _isRu ? 'Серпия' : 'Sepia',
      AppThemeMode.ocean => _isRu ? 'Океан' : 'Ocean',
      AppThemeMode.forest => _isRu ? 'Лес' : 'Forest',
      AppThemeMode.lotus => _isRu ? 'Лотос' : 'Lotus',
      AppThemeMode.icon => _isRu ? 'Иконка' : 'Icon',
    };
  }

  String _intervalLabel(int hours) {
    if (!_isRu) {
      if (hours < 24) return '${hours}h';
      return '${hours ~/ 24}d';
    }
    if (hours < 24) return '$hours ч';
    return '${hours ~/ 24} д';
  }

  List<_LocationOption> _groupedLocationOptions() {
    final options = <_LocationOption>[];
    String? currentGroup;
    for (final location in widget.locations) {
      final group = location.countryName.trim().isEmpty
          ? (_isRu ? 'Другие' : 'Other')
          : location.countryName.trim();
      if (group != currentGroup) {
        currentGroup = group;
        options.add(_LocationOption.header(group));
      }
      options.add(_LocationOption.location(location));
    }
    return options;
  }

  String _locationCityLabel(CalendarLocation location) {
    final name = location.name.trim();
    final country = location.countryName.trim();
    if (country.isEmpty) return name;
    final suffix = ', $country';
    if (name.endsWith(suffix)) {
      return name.substring(0, name.length - suffix.length).trim();
    }
    return name;
  }

  String _locationFullLabel(CalendarLocation location) {
    final city = _locationCityLabel(location);
    final country = location.countryName.trim();
    if (country.isEmpty) return city;
    return '$city, $country';
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.viewInsetsOf(context).bottom;
    final locationOptions = _groupedLocationOptions();

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 4, 20, bottomPadding + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _isRu ? 'Настройки' : 'Settings',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontSize: 19,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: _isRu ? 'Закрыть' : 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _SettingsGroup(
              title: _isRu ? 'Вид' : 'View',
              children: [
                Text(_isRu ? 'Язык' : 'Language'),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    for (final lang in widget.languages)
                      ButtonSegment(
                        value: lang,
                        label: Text(lang.toUpperCase()),
                      ),
                  ],
                  selected: {
                    widget.languages.contains(_settings.lang)
                        ? _settings.lang
                        : widget.languages.first,
                  },
                  onSelectionChanged: (value) {
                    _change(_settings.copyWith(lang: value.first));
                  },
                ),
                const SizedBox(height: 14),
                SwitchListTile.adaptive(
                  value: _settings.compactMode,
                  onChanged: (value) {
                    _change(_settings.copyWith(compactMode: value));
                  },
                  title: Text(_isRu ? 'Компактный вид' : 'Compact view'),
                  contentPadding: EdgeInsets.zero,
                ),
                const SizedBox(height: 8),
                Text(_isRu ? 'Тема' : 'Theme'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: AppThemeMode.values.map((mode) {
                    return ChoiceChip(
                      label: Text(_themeLabel(mode)),
                      selected: _settings.themeMode == mode,
                      onSelected: (_) {
                        _change(_settings.copyWith(themeMode: mode));
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Text(_isRu ? 'Размер текста' : 'Text size'),
                const SizedBox(height: 8),
                SegmentedButton<double>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 0.94, label: Text('A')),
                    ButtonSegment(value: 1, label: Text('A+')),
                    ButtonSegment(value: 1.12, label: Text('A++')),
                  ],
                  selected: {_settings.fontScale},
                  onSelectionChanged: (value) {
                    _change(_settings.copyWith(fontScale: value.first));
                  },
                ),
                const SizedBox(height: 14),
                Text(_isRu ? 'Шрифт цифр в календаре' : 'Calendar digit font'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: CalendarDigitFont.values.map((id) {
                    final selected = _settings.calendarDigitFont == id;
                    return ChoiceChip(
                      label: Text(
                        CalendarDigitFont.label(id, isRu: _isRu),
                        style: TextStyle(
                          fontFamily: id == CalendarDigitFont.system
                              ? null
                              : id,
                        ),
                      ),
                      selected: selected,
                      onSelected: (_) {
                        _change(_settings.copyWith(calendarDigitFont: id));
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    FilterChip(
                      label: Text(_isRu ? 'Жирный' : 'Bold'),
                      selected: _settings.calendarDigitBold,
                      onSelected: (value) {
                        _change(_settings.copyWith(calendarDigitBold: value));
                      },
                    ),
                    FilterChip(
                      label: Text(_isRu ? 'Курсив' : 'Italic'),
                      selected: _settings.calendarDigitItalic,
                      onSelected: (value) {
                        _change(_settings.copyWith(calendarDigitItalic: value));
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _isRu
                      ? 'Размер цифр: ${(_settings.calendarDigitScale * 100).round()}%'
                      : 'Digit size: ${(_settings.calendarDigitScale * 100).round()}%',
                ),
                Slider(
                  value: _settings.calendarDigitScale,
                  min: 0.7,
                  max: 1.6,
                  divisions: 18,
                  label: '${(_settings.calendarDigitScale * 100).round()}%',
                  onChanged: (value) {
                    _change(_settings.copyWith(calendarDigitScale: value));
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            _SettingsGroup(
              title: _isRu ? 'Параметры' : 'Main controls',
              children: [
                Text(_isRu ? 'Место' : 'Location'),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue:
                      widget.selectedLocation?.id ?? widget.settings.locationId,
                  selectedItemBuilder: (context) => [
                    for (final option in locationOptions)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: option.location == null
                            ? const SizedBox.shrink()
                            : Text(
                                _locationFullLabel(option.location!),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                      ),
                  ],
                  items: [
                    for (final option in locationOptions)
                      if (option.location == null)
                        DropdownMenuItem<String>(
                          value: option.headerValue,
                          enabled: false,
                          child: Text(
                            option.label,
                            style: Theme.of(context).textTheme.labelLarge
                                ?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: Theme.of(
                                    context,
                                  ).extension<VCalendarColors>()!.mutedText,
                                ),
                          ),
                        )
                      else
                        DropdownMenuItem<String>(
                          value: option.location!.id,
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(
                              start: 14,
                            ),
                            child: Text(
                              _locationCityLabel(option.location!),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                  ],
                  onChanged: (value) {
                    if (value == null || value.startsWith('__group_')) return;
                    _change(_settings.copyWith(locationId: value));
                  },
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: _detectingLocation ? null : _detectLocation,
                  icon: _detectingLocation
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location),
                  label: Text(
                    _isRu
                        ? 'Рассчитать по текущей GPS-позиции'
                        : 'Calculate by current GPS position',
                  ),
                ),
                if (_locationStatus != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _locationStatus!,
                    style: TextStyle(
                      color: Theme.of(
                        context,
                      ).extension<VCalendarColors>()!.mutedText,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _pickPeriodDate(isFrom: true),
                        child: Text(
                          '${_isRu ? 'С' : 'From'} ${_dateButtonLabel(_periodFrom)}',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _pickPeriodDate(isFrom: false),
                        child: Text(
                          '${_isRu ? 'По' : 'To'} ${_dateButtonLabel(_periodTo)}',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _setThisWeek,
                      child: Text(_isRu ? 'Неделя' : 'This week'),
                    ),
                    OutlinedButton(
                      onPressed: _setThisMonth,
                      child: Text(_isRu ? 'Месяц' : 'This month'),
                    ),
                    OutlinedButton(
                      onPressed: _setThisYear,
                      child: Text(_isRu ? 'Год' : 'Full year'),
                    ),
                    FilledButton.tonal(
                      onPressed: _exportCalendar,
                      child: Text(
                        _isRu ? 'Экспорт в календарь' : 'Export calendar',
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            _SettingsGroup(
              title: _isRu ? 'Обновления' : 'Updates',
              children: [
                FutureBuilder<PackageInfo>(
                  future: _packageInfoFuture,
                  builder: (context, snapshot) {
                    final packageInfo = snapshot.data;
                    final version = packageInfo == null
                        ? '0.1.0+1'
                        : '${packageInfo.version}+${packageInfo.buildNumber}';
                    return Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                      ),
                      child: Text(
                        _isRu
                            ? 'Версия приложения: $version'
                            : 'App version: $version',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),
                SwitchListTile.adaptive(
                  value: _settings.contentAutoUpdate,
                  onChanged: (value) {
                    _change(_settings.copyWith(contentAutoUpdate: value));
                  },
                  title: Text(
                    _isRu ? 'Проверять автоматически' : 'Check automatically',
                  ),
                  contentPadding: EdgeInsets.zero,
                ),
                const SizedBox(height: 8),
                Text(_isRu ? 'Интервал проверки' : 'Check interval'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final hours in const [6, 12, 24, 72])
                      ChoiceChip(
                        label: Text(_intervalLabel(hours)),
                        selected: _settings.contentUpdateIntervalHours == hours,
                        onSelected: (_) {
                          _change(
                            _settings.copyWith(
                              contentUpdateIntervalHours: hours,
                            ),
                          );
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  _isRu
                      ? 'Языки, события и биографии можно обновлять из удалённой папки без пересборки приложения.'
                      : 'Languages, events, and biographies can be updated from a remote folder without rebuilding the app.',
                  style: TextStyle(
                    color: Theme.of(
                      context,
                    ).extension<VCalendarColors>()!.mutedText,
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _checkingUpdates ? null : _checkUpdates,
                  icon: _checkingUpdates
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync),
                  label: Text(_isRu ? 'Проверить обновления' : 'Check updates'),
                ),
                if (_updateStatus != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _updateStatus!,
                    style: TextStyle(
                      color: Theme.of(
                        context,
                      ).extension<VCalendarColors>()!.mutedText,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _detectLocation() async {
    setState(() {
      _detectingLocation = true;
      _locationStatus = null;
    });
    try {
      final result = await widget.onDetectLocation();
      _change(_settings.copyWith(locationId: result.location.id));
      setState(() {
        final coords =
            '${result.latitude.toStringAsFixed(5)}, ${result.longitude.toStringAsFixed(5)}';
        final timezoneSource = result.timezoneFromNearestLocation
            ? (_isRu
                  ? 'fallback от ближайшего города'
                  : 'nearest-city fallback')
            : (_isRu ? 'по координатам' : 'by coordinates');
        _locationStatus = _isRu
            ? 'Расчёт по GPS-координатам: $coords. Часовой пояс: ${result.timezone} ($timezoneSource). Ближайший город: ${result.location.name}, ${result.location.countryName} (${result.distanceKm.toStringAsFixed(1)} км).'
            : 'Calculating by GPS coordinates: $coords. Timezone: ${result.timezone} ($timezoneSource). Nearest city: ${result.location.name}, ${result.location.countryName} (${result.distanceKm.toStringAsFixed(1)} km).';
      });
    } catch (error) {
      setState(() {
        _locationStatus = _isRu
            ? 'GPS не сработал: $error'
            : 'GPS did not work: $error';
      });
    } finally {
      if (mounted) setState(() => _detectingLocation = false);
    }
  }

  Future<void> _checkUpdates() async {
    setState(() {
      _checkingUpdates = true;
      _updateStatus = null;
    });
    try {
      final result = await widget.onCheckUpdates();
      setState(() {
        _updateStatus = result.installedFiles == 0
            ? (_isRu ? 'Новых обновлений нет.' : 'No new updates.')
            : (_isRu
                  ? 'Обновлено файлов пакетов: ${result.installedFiles}.'
                  : 'Updated package files: ${result.installedFiles}.');
      });
    } catch (error) {
      setState(() {
        _updateStatus = _isRu
            ? 'Не удалось проверить обновления: $error'
            : 'Could not check updates: $error';
      });
    } finally {
      if (mounted) setState(() => _checkingUpdates = false);
    }
  }

  Future<void> _pickPeriodDate({required bool isFrom}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isFrom ? _periodFrom : _periodTo,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        _periodFrom = picked;
        if (_periodTo.isBefore(_periodFrom)) _periodTo = _periodFrom;
      } else {
        _periodTo = picked;
        if (_periodFrom.isAfter(_periodTo)) _periodFrom = _periodTo;
      }
    });
    widget.onPeriodChanged(_periodFrom, _periodTo);
  }

  void _setThisWeek() {
    final today = DateTime.now();
    final from = addCalendarDays(today, -(today.weekday - 1));
    final to = addCalendarDays(from, 6);
    _setPeriod(from, to);
  }

  void _setThisMonth() {
    final today = DateTime.now();
    _setPeriod(
      DateTime(today.year, today.month),
      DateTime(today.year, today.month + 1, 0),
    );
  }

  void _setThisYear() {
    final today = DateTime.now();
    _setPeriod(DateTime(today.year), DateTime(today.year, 12, 31));
  }

  void _setPeriod(DateTime from, DateTime to) {
    setState(() {
      _periodFrom = from;
      _periodTo = to;
    });
    widget.onPeriodChanged(from, to);
    Navigator.of(context).maybePop();
  }

  Future<void> _exportCalendar() async {
    final export = widget.onExportRequested;
    if (export == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_isRu ? 'Выберите место.' : 'Choose a location.'),
        ),
      );
      return;
    }
    widget.onPeriodChanged(_periodFrom, _periodTo);
    final path = await export(_periodFrom, _periodTo);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          path == null
              ? (_isRu ? 'Экспорт не выполнен.' : 'Export failed.')
              : (_isRu ? 'ICS сохранён: $path' : 'ICS saved: $path'),
        ),
      ),
    );
  }

  String _dateButtonLabel(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
  }
}

class _EventSearchSheet extends StatefulWidget {
  const _EventSearchSheet({
    required this.settings,
    required this.events,
    required this.isRu,
    required this.onSettingsChanged,
    required this.onJumpToEvent,
  });

  final AppSettings settings;
  final List<MobileEvent> events;
  final bool isRu;
  final ValueChanged<AppSettings> onSettingsChanged;
  final ValueChanged<MobileEvent>? onJumpToEvent;

  @override
  State<_EventSearchSheet> createState() => _EventSearchSheetState();
}

class _EventSearchSheetState extends State<_EventSearchSheet> {
  late AppSettings _settings;
  String? _selectedEventId;
  String? _selectedVaishnavaEventId;

  bool get _isRu => _settings.lang == 'ru';

  @override
  void initState() {
    super.initState();
    _settings = widget.settings;
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 4, 20, bottomPadding + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _isRu ? 'Поиск события' : 'Event finder',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontSize: 19,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: _isRu ? 'Закрыть' : 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _SettingsGroup(
              title: _isRu ? 'Событие' : 'Event',
              children: [
                _SearchableSelectField<String>(
                  value: _selectedEventId,
                  hint: _isRu ? 'Выберите событие' : 'Choose event',
                  searchHint: _isRu ? 'Название события' : 'Event name',
                  emptyText: _isRu ? 'Не найдено' : 'Nothing found',
                  options: [
                    for (final event in widget.events)
                      _SearchSelectOption(value: event.id, label: event.name),
                  ],
                  onSelected: (value) {
                    setState(() => _selectedEventId = value);
                  },
                ),
                const SizedBox(height: 12),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: 'any',
                      label: Text(_isRu ? 'Все' : 'All'),
                    ),
                    ButtonSegment(
                      value: 'appearance',
                      label: Text(_isRu ? 'Явление' : 'Appearance'),
                    ),
                    ButtonSegment(
                      value: 'disappearance',
                      label: Text(_isRu ? 'Уход' : 'Disappearance'),
                    ),
                  ],
                  selected: {_settings.vaishnavaEventKind},
                  onSelectionChanged: (value) {
                    final next = _settings.copyWith(
                      vaishnavaEventKind: value.first,
                    );
                    setState(() {
                      _settings = next;
                      _selectedVaishnavaEventId = null;
                    });
                    widget.onSettingsChanged(next);
                  },
                ),
                const SizedBox(height: 12),
                _SearchableSelectField<String>(
                  value: _selectedVaishnavaEventId,
                  hint: _isRu ? 'Выберите вайшнава' : 'Choose Vaishnava',
                  searchHint: _isRu ? 'Имя вайшнава' : 'Vaishnava name',
                  emptyText: _isRu ? 'Не найдено' : 'Nothing found',
                  options: [
                    for (final event in _vaishnavaEvents())
                      _SearchSelectOption(value: event.id, label: event.name),
                  ],
                  onSelected: (value) {
                    setState(() => _selectedVaishnavaEventId = value);
                  },
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _jumpToSelectedEvent,
                  icon: const Icon(Icons.search),
                  label: Text(_isRu ? 'Найти в году' : 'Find in year'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _SettingsGroup(
              title: _isRu ? 'Фильтры событий' : 'Event filters',
              children: [
                SwitchListTile.adaptive(
                  value: _settings.onlyDaysWithEvents,
                  onChanged: (value) {
                    _change(_settings.copyWith(onlyDaysWithEvents: value));
                  },
                  title: Text(
                    _isRu ? 'Только дни с событиями' : 'Only days with events',
                  ),
                  contentPadding: EdgeInsets.zero,
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final filter in _availableEventFilters())
                      _FilterChipButton(
                        id: filter.id,
                        label: filter.label(isRu: _isRu),
                        settings: _settings,
                        onChanged: _toggleCategory,
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _change(AppSettings settings) {
    setState(() => _settings = settings);
    widget.onSettingsChanged(settings);
  }

  List<MobileEvent> _vaishnavaEvents() {
    return widget.events
        .where((event) {
          if (!event.category.contains('vaishnava')) return false;
          final kind = _settings.vaishnavaEventKind;
          if (kind == 'appearance') {
            return event.category.contains('appearance');
          }
          if (kind == 'disappearance') {
            return event.category.contains('disappearance');
          }
          return true;
        })
        .toList(growable: false);
  }

  List<_EventFilterDefinition> _availableEventFilters() {
    final categories = widget.events.map((event) => event.category).toSet();
    final known = _eventFilterDefinitions
        .where((filter) => categories.contains(filter.id))
        .toList();
    final knownIds = known.map((filter) => filter.id).toSet();
    for (final category in categories) {
      if (knownIds.contains(category)) continue;
      known.add(
        _EventFilterDefinition(
          id: category,
          ruLabel: category,
          enLabel: category,
        ),
      );
    }
    return known;
  }

  void _toggleCategory(String id) {
    final next = {..._settings.enabledEventCategories};
    if (next.contains(id)) {
      next.remove(id);
    } else {
      next.add(id);
    }
    _change(_settings.copyWith(enabledEventCategories: next));
  }

  void _jumpToSelectedEvent() {
    final id = _selectedVaishnavaEventId ?? _selectedEventId;
    if (id == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_isRu ? 'Выберите событие.' : 'Choose an event.'),
        ),
      );
      return;
    }
    final event = widget.events.firstWhere((item) => item.id == id);
    widget.onJumpToEvent?.call(event);
  }
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _LocationOption {
  const _LocationOption._({
    required this.label,
    required this.location,
    required this.headerValue,
  });

  factory _LocationOption.header(String label) {
    final key = label.toLowerCase().replaceAll(RegExp(r'[^a-zа-яё0-9]+'), '-');
    return _LocationOption._(
      label: label,
      location: null,
      headerValue: '__group_$key',
    );
  }

  factory _LocationOption.location(CalendarLocation location) {
    return _LocationOption._(
      label: location.name,
      location: location,
      headerValue: null,
    );
  }

  final String label;
  final CalendarLocation? location;
  final String? headerValue;
}

class _FilterChipButton extends StatelessWidget {
  const _FilterChipButton({
    required this.id,
    required this.label,
    required this.settings,
    required this.onChanged,
  });

  final String id;
  final String label;
  final AppSettings settings;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final active = settings.enabledEventCategories.isEmpty
        ? true
        : settings.enabledEventCategories.contains(id);
    return FilterChip(
      selected: active,
      label: Text(label),
      onSelected: (_) => onChanged(id),
    );
  }
}

class _SearchSelectOption<T> {
  const _SearchSelectOption({required this.value, required this.label});

  final T value;
  final String label;
}

class _SearchableSelectField<T> extends StatelessWidget {
  const _SearchableSelectField({
    required this.value,
    required this.hint,
    required this.searchHint,
    required this.emptyText,
    required this.options,
    required this.onSelected,
  });

  final T? value;
  final String hint;
  final String searchHint;
  final String emptyText;
  final List<_SearchSelectOption<T>> options;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final selectedLabel = _selectedLabel();
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final selected = await showModalBottomSheet<T>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (context) {
            return _SearchableOptionSheet<T>(
              title: hint,
              searchHint: searchHint,
              emptyText: emptyText,
              options: options,
            );
          },
        );
        if (selected != null) onSelected(selected);
      },
      child: InputDecorator(
        decoration: InputDecoration(
          suffixIcon: const Icon(Icons.arrow_drop_down),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Text(
          selectedLabel ?? hint,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            color: selectedLabel == null
                ? Theme.of(context).hintColor
                : Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
    );
  }

  String? _selectedLabel() {
    for (final option in options) {
      if (option.value == value) return option.label;
    }
    return null;
  }
}

class _SearchableOptionSheet<T> extends StatefulWidget {
  const _SearchableOptionSheet({
    required this.title,
    required this.searchHint,
    required this.emptyText,
    required this.options,
  });

  final String title;
  final String searchHint;
  final String emptyText;
  final List<_SearchSelectOption<T>> options;

  @override
  State<_SearchableOptionSheet<T>> createState() =>
      _SearchableOptionSheetState<T>();
}

class _SearchableOptionSheetState<T> extends State<_SearchableOptionSheet<T>> {
  final TextEditingController _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.viewInsetsOf(context).bottom;
    final filtered = widget.options
        .where((option) {
          return option.label.toLowerCase().contains(
            _query.toLowerCase().trim(),
          );
        })
        .toList(growable: false);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPadding + 20),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: Column(
            children: [
              Container(
                width: 46,
                height: 5,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outline,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _controller,
                autofocus: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: widget.searchHint,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: filtered.isEmpty
                    ? Center(child: Text(widget.emptyText))
                    : ListView.separated(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final option = filtered[index];
                          return ListTile(
                            title: Text(option.label),
                            onTap: () =>
                                Navigator.of(context).pop(option.value),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LocationPromptCard extends StatelessWidget {
  const _LocationPromptCard({required this.onTap, required this.isRu});

  final VoidCallback onTap;
  final bool isRu;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.place_outlined),
        title: Text(isRu ? 'Выберите место' : 'Choose location'),
        subtitle: Text(
          isRu
              ? 'Расчёт зависит от координат и часового пояса.'
              : 'Calculation depends on coordinates and timezone.',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

class _MasaPeriodNoticeCard extends StatelessWidget {
  /// How many days of [_discoverPeriodBoundaryAsync]'s walk run
  /// synchronously between real-frame yields - see that method's doc.
  static const _walkBatchSize = 8;

  const _MasaPeriodNoticeCard({
    required this.days,
    required this.location,
    required this.calculateDay,
    required this.boundaryCache,
    required this.boundaryLoading,
    required this.onBoundaryReady,
    required this.isRu,
  });

  final List<PanchangaDay> days;
  final CalendarLocation? location;
  final PanchangaDay Function(DateTime date, CalendarLocation location)
  calculateDay;

  /// Owned by `_HomeScreenState`, keyed by `'<notice type>:<location id>'`,
  /// so the boundary of a multi-month observance (Chaturmasya spans ~4
  /// months) is discovered once and reused across every rebuild/swipe
  /// while it's still the visible season, instead of [_expandPeriod]
  /// re-walking up to 370 days each way on every build - that re-walk,
  /// not [calculateDay]'s own per-day cache, was the real cost: measured
  /// at ~340ms mid-swipe via integration_test/swipe_perf_test.dart.
  final Map<String, List<PanchangaDay>> boundaryCache;

  /// Dedup guard (also owned by `_HomeScreenState`) so a still-in-flight
  /// async discovery for a given key doesn't get started a second time by
  /// an unrelated rebuild before it finishes.
  final Set<String> boundaryLoading;

  /// Called once a background discovery finishes filling [boundaryCache] -
  /// `_HomeScreenState` just does `setState((){})` so this card (and
  /// anything else) rebuilds with the now-accurate range.
  final VoidCallback onBoundaryReady;
  final bool isRu;

  @override
  Widget build(BuildContext context) {
    final notices = _notices();
    if (notices.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;

    return Card(
      color: scheme.secondaryContainer.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var index = 0; index < notices.length; index += 1) ...[
              if (index > 0) const Divider(height: 18),
              Text(
                notices[index].title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSecondaryContainer,
                ),
              ),
              if (notices[index].subtitle.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  notices[index].subtitle,
                  style: TextStyle(
                    fontSize: 9.5,
                    color: scheme.onSecondaryContainer.withValues(alpha: 0.76),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  List<_PeriodNotice> _notices() {
    return [
      _notice(
        'adhika',
        days.where((day) => day.masaType == 'adhika').toList(growable: false),
        predicate: (day) => day.masaType == 'adhika',
        activeTitle: isRu
            ? 'Идёт Пурушоттама маса'
            : 'Purushottama Maas is active',
        upcomingTitle: isRu
            ? 'Пурушоттама маса начнётся'
            : 'Purushottama Maas starts',
      ),
      _notice(
        'chaturmasya',
        days.where(_isChaturmasyaDay).toList(growable: false),
        predicate: _isChaturmasyaDay,
        activeTitle: isRu ? 'Идёт Чатурмасья' : 'Chaturmasya is active',
        upcomingTitle: isRu ? 'Чатурмасья начнётся' : 'Chaturmasya starts',
      ),
      _notice(
        'karttik',
        days.where(_isKarttikDay).toList(growable: false),
        predicate: _isKarttikDay,
        activeTitle: isRu
            ? 'Идёт Карттик / Дамодара маса'
            : 'Karttik / Damodara month is active',
        upcomingTitle: isRu
            ? 'Карттик / Дамодара маса начнётся'
            : 'Karttik / Damodara month starts',
      ),
      _notice(
        'bhishma_panchaka',
        days.where(_isBhishmaPanchakaDay).toList(growable: false),
        predicate: _isBhishmaPanchakaDay,
        activeTitle: isRu
            ? 'Идёт Бхишма-панчака'
            : 'Bhishma Panchaka is active',
        upcomingTitle: isRu
            ? 'Бхишма-панчака начнётся'
            : 'Bhishma Panchaka starts',
      ),
    ].whereType<_PeriodNotice>().toList(growable: false);
  }

  _PeriodNotice? _notice(
    String noticeType,
    List<PanchangaDay> periodDays, {
    required bool Function(PanchangaDay day) predicate,
    required String activeTitle,
    required String upcomingTitle,
  }) {
    if (periodDays.isEmpty) return null;
    final expanded = _expandPeriod(noticeType, periodDays, predicate);
    final today = _dateOnly(DateTime.now());
    final first = _dateOnly(expanded.first.date);
    final last = _dateOnly(expanded.last.date);
    if (last.isBefore(today)) return null;

    final baseTitle = today.isBefore(first) ? upcomingTitle : activeTitle;
    final range = isRu
        ? 'с ${_shortDate(first)} по ${_shortDate(last)}'
        : 'from ${_shortDate(first)} to ${_shortDate(last)}';
    return _PeriodNotice(title: '$baseTitle $range', subtitle: '');
  }

  List<PanchangaDay> _expandPeriod(
    String noticeType,
    List<PanchangaDay> visibleDays,
    bool Function(PanchangaDay day) predicate,
  ) {
    final currentLocation = location;
    if (currentLocation == null) return visibleDays;

    final cacheKey = '$noticeType:${currentLocation.id}';
    final cachedBoundary = boundaryCache[cacheKey];
    if (cachedBoundary != null) {
      final cachedStart = cachedBoundary.first.date;
      final cachedEnd = cachedBoundary.last.date;
      // Reuse only while the currently visible days still fall inside the
      // previously discovered season - otherwise this is a different
      // occurrence (e.g. jumped far away) and needs a fresh walk.
      if (!visibleDays.first.date.isBefore(cachedStart) &&
          !visibleDays.last.date.isAfter(cachedEnd)) {
        return cachedBoundary;
      }
    }

    // Not cached (or a different season) - the full walk can be expensive
    // (Chaturmasya spans ~4 months, so up to ~120 real astronomy calls) so
    // it never runs synchronously in build(). Kick off an async discovery
    // (deduped via boundaryLoading) and show the currently visible month
    // as a rough placeholder range meanwhile - the real range replaces it
    // within about a second once discovery finishes and calls
    // [onBoundaryReady].
    if (boundaryLoading.add(cacheKey)) {
      _discoverPeriodBoundaryAsync(
        cacheKey: cacheKey,
        seedFirst: visibleDays.first,
        seedLast: visibleDays.last,
        location: currentLocation,
        predicate: predicate,
      );
    }
    return visibleDays;
  }

  Future<void> _discoverPeriodBoundaryAsync({
    required String cacheKey,
    required PanchangaDay seedFirst,
    required PanchangaDay seedLast,
    required CalendarLocation location,
    required bool Function(PanchangaDay day) predicate,
  }) async {
    // This is called from build() (via _expandPeriod), fire-and-forget. An
    // `async` function body runs synchronously up to its first `await` -
    // so if the boundary is already at seedFirst/seedLast (predicate false
    // on the very first check in both loops below, no `await` ever
    // reached), onBoundaryReady()'s setState() would fire synchronously
    // *during* this same build, which Flutter forbids ("setState() or
    // markNeedsBuild() called during build"). Confirmed as a real crash
    // via integration_test/swipe_perf_test.dart while flinging through
    // several months in a row. Force a yield first so the rest of this
    // function - onBoundaryReady() included - always lands after the
    // current frame's build phase has finished.
    //
    // The loops below yield to a real rendered frame (SchedulerBinding.
    // endOfFrame) every _walkBatchSize days, not a zero-duration Timer
    // and not every single day. A zero-duration Timer only yields at the
    // Dart event-loop level: with no frame actually pending, many of them
    // can drain back-to-back inside a single engine frame, so their
    // per-day calculateDay() costs (~10-25ms each on a real device/
    // simulator, confirmed via integration_test/swipe_perf_test.dart's
    // FrameTiming capture) piled up into single frames over 300ms long
    // during a multi-month fling - genuinely janky, not just measurement
    // noise. But yielding to a real frame on *every* day is too slow in
    // aggregate for a long walk (Chaturmasya spans ~120 days): that many
    // real frame-pumps blew past pumpAndSettle's budget in the same test.
    // Batching keeps each yielded chunk's synchronous cost bounded
    // (_walkBatchSize days * ~10-25ms) while cutting the total number of
    // real frames a long walk needs by the same factor.
    await SchedulerBinding.instance.endOfFrame;
    var first = seedFirst;
    var last = seedLast;
    for (var i = 0; i < 370; i += 1) {
      final previousDate = addCalendarDays(first.date, -1);
      final previous = calculateDay(previousDate, location);
      if (!predicate(previous)) break;
      first = previous;
      if ((i + 1) % _walkBatchSize == 0) {
        await SchedulerBinding.instance.endOfFrame;
      }
    }
    for (var i = 0; i < 370; i += 1) {
      final nextDate = addCalendarDays(last.date, 1);
      final next = calculateDay(nextDate, location);
      if (!predicate(next)) break;
      last = next;
      if ((i + 1) % _walkBatchSize == 0) {
        await SchedulerBinding.instance.endOfFrame;
      }
    }
    boundaryCache[cacheKey] = [first, last];
    boundaryLoading.remove(cacheKey);
    onBoundaryReady();
  }

  bool _isChaturmasyaDay(PanchangaDay day) {
    if ([
      'Sridhara',
      'Hrishikesha',
      'Padmanabha',
      'Damodara',
    ].contains(day.normalMasaName)) {
      return true;
    }
    return day.normalMasaName == 'Vamana' &&
        day.tithiAtSunrise.paksha == 'Gaura' &&
        day.tithiAtSunrise.number == 15;
  }

  bool _isKarttikDay(PanchangaDay day) {
    final isOpeningPurnima =
        day.normalMasaName == 'Padmanabha' &&
        day.tithiAtSunrise.paksha == 'Gaura' &&
        day.tithiAtSunrise.number == 15;
    return isOpeningPurnima || day.normalMasaName == 'Damodara';
  }

  bool _isBhishmaPanchakaDay(PanchangaDay day) {
    final tithi = day.tithiAtSunrise.number;
    final inDamodaraGaura =
        day.normalMasaName == 'Damodara' &&
        day.tithiAtSunrise.paksha == 'Gaura';
    if (inDamodaraGaura && tithi >= 11 && tithi <= 15) return true;
    // Kshaya-Dvadashi edge case: Ekadashi begins after this day's own
    // sunrise (Dashami is still present here), so the Ekadashi engine
    // shifts the fast - and with it Bhishma Panchaka's start - onto this
    // day instead of the day Ekadashi reaches a sunrise. Mirrors
    // CalendarEventEngine's isBhishmaPanchakaFastDay / EkadashiClassifier's
    // trisprsa_after_dashami_sunrise, but re-derived from bare tithi facts
    // since this predicate runs on standalone days with no attached events.
    final currentLocation = location;
    if (inDamodaraGaura && tithi == 10 && currentLocation != null) {
      final next = calculateDay(addCalendarDays(day.date, 1), currentLocation);
      if (next.tithiAtSunrise.number != 11) return false;
      final dayAfterNext = calculateDay(
        addCalendarDays(day.date, 2),
        currentLocation,
      );
      return dayAfterNext.tithiAtSunrise.number == 13;
    }
    return false;
  }

  DateTime _dateOnly(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  String _shortDate(DateTime date) {
    final monthsRu = [
      'янв.',
      'февр.',
      'мар.',
      'апр.',
      'мая',
      'июн.',
      'июл.',
      'авг.',
      'сент.',
      'окт.',
      'нояб.',
      'дек.',
    ];
    final monthsEn = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final month = isRu ? monthsRu[date.month - 1] : monthsEn[date.month - 1];
    return isRu
        ? '${date.day} $month ${date.year}'
        : '$month ${date.day}, ${date.year}';
  }
}

class _PeriodNotice {
  const _PeriodNotice({required this.title, required this.subtitle});

  final String title;
  final String subtitle;
}

/// Everything [_HomeScreenState] needs for one calendar month - the day
/// grid + event dots for [_MonthCalendarCard]'s PageView pages, and the
/// full [panchangaDays]/[eventMap] the "selected day" card,
/// [_MasaPeriodNoticeCard], and the Chaturmasya-style banners need for
/// `_visibleMonth` specifically. Both consumers share one cache/async-load
/// path (`_HomeScreenState._monthPageDataFor`/`_monthPageDataIfReady`) so
/// a month never gets computed twice, and *nothing* that depends on
/// `_visibleMonth` blocks a frame on real astronomy - not just the grid.
class _MonthPageData {
  const _MonthPageData({
    required this.days,
    required this.eventCounts,
    required this.eventCategories,
    required this.panchangaDays,
    required this.eventMap,
  });

  final List<MonthDay> days;
  final Map<String, int> eventCounts;
  final Map<String, String> eventCategories;
  final List<PanchangaDay> panchangaDays;
  final Map<String, List<MobileEvent>> eventMap;
}

/// Month calendar card with a real, native swipe: the day grid is a
/// [PageView] (via a virtual month-index scheme, so any offset just falls
/// out of `DateTime`'s own month-overflow normalization), giving Flutter's
/// own finger-tracking/fling physics instead of a hand-rolled drag - no
/// custom state machine to get wrong. The header (prev/next buttons, month
/// label, weekday row) stays outside the pager and never itself slides, so
/// it can't end up half off-screen mid-swipe.
///
/// [pageDataFor] is called per page, including for the neighbor page while
/// a drag is in flight - the parent memoizes it (see
/// `_HomeScreenState._monthPageDataFor`) so repeated calls for the same
/// month/location are cheap; only an actual month change pays for
/// recomputing astronomy for that month's visible days.
class _MonthCalendarCard extends StatefulWidget {
  const _MonthCalendarCard({
    required this.month,
    required this.selectedDate,
    required this.compactMode,
    required this.weekStart,
    required this.isRu,
    required this.pageDataFor,
    required this.onlyDaysWithEvents,
    required this.digitFont,
    required this.digitBold,
    required this.digitItalic,
    required this.digitScale,
    required this.onMonthPickerRequested,
    required this.onMonthChanged,
    required this.onDaySelected,
  });

  final DateTime month;
  final DateTime selectedDate;
  final bool compactMode;
  final int weekStart;
  final bool isRu;
  final _MonthPageData? Function(DateTime month) pageDataFor;
  final bool onlyDaysWithEvents;
  final String digitFont;
  final bool digitBold;
  final bool digitItalic;
  final double digitScale;
  final VoidCallback onMonthPickerRequested;
  final ValueChanged<DateTime> onMonthChanged;
  final ValueChanged<DateTime> onDaySelected;

  @override
  State<_MonthCalendarCard> createState() => _MonthCalendarCardState();
}

class _MonthCalendarCardState extends State<_MonthCalendarCard> {
  static const _basePage = 6000;
  late final PageController _controller;
  late final DateTime _baseline;
  bool _internalChange = false;

  @override
  void initState() {
    super.initState();
    _baseline = DateTime(widget.month.year, widget.month.month);
    _controller = PageController(initialPage: _basePage);
  }

  @override
  void didUpdateWidget(covariant _MonthCalendarCard old) {
    super.didUpdateWidget(old);
    final changed =
        widget.month.year != old.month.year ||
        widget.month.month != old.month.month;
    if (!changed) return;
    if (_internalChange) {
      // We drove this change ourselves via onPageChanged - the controller
      // is already sitting on the right page.
      _internalChange = false;
      return;
    }
    // External jump (month picker, search jump-to-event, day tap that
    // crosses a month boundary) - resync without animating through every
    // month in between.
    final target = _indexForMonth(widget.month);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_controller.hasClients) _controller.jumpToPage(target);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int _indexForMonth(DateTime month) =>
      _basePage +
      (month.year - _baseline.year) * 12 +
      (month.month - _baseline.month);

  DateTime _monthForIndex(int index) {
    final offset = index - _basePage;
    return DateTime(_baseline.year, _baseline.month + offset);
  }

  void _handlePageChanged(int index) {
    _internalChange = true;
    widget.onMonthChanged(_monthForIndex(index));
  }

  void _goToPreviousMonth() {
    _controller.previousPage(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void _goToNextMonth() {
    _controller.nextPage(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final labels = _weekdayLabels(widget.weekStart, widget.isRu);
    final aspectRatio = widget.compactMode ? 0.88 : 1.04;

    return Card(
      child: Padding(
        padding: EdgeInsets.all(widget.compactMode ? 14 : 18),
        child: Column(
          children: [
            Row(
              children: [
                IconButton.filledTonal(
                  onPressed: _goToPreviousMonth,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Center(
                    child: _MonthPickerButton(
                      label: _monthLabel(widget.month, widget.isRu),
                      onPressed: widget.onMonthPickerRequested,
                      compactMode: widget.compactMode,
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  onPressed: _goToNextMonth,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 7,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                childAspectRatio: 1.7,
              ),
              itemBuilder: (context, index) {
                return Center(
                  child: Text(
                    labels[index],
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: Theme.of(
                        context,
                      ).extension<VCalendarColors>()!.mutedText,
                    ),
                  ),
                );
              },
            ),
            LayoutBuilder(
              builder: (context, constraints) {
                final cellWidth = constraints.maxWidth / 7;
                // Rows actually needed by the visible month (5 for most,
                // 6 when the month spans 6 weeks) - was hardcoded to 6,
                // leaving a blank row of empty space under 5-row months.
                final visibleData = widget.pageDataFor(widget.month);
                final rowCount = visibleData == null
                    ? 6
                    : (visibleData.days.length / 7).ceil();
                final gridHeight = (cellWidth / aspectRatio) * rowCount;
                return SizedBox(
                  height: gridHeight,
                  child: PageView.builder(
                    controller: _controller,
                    onPageChanged: _handlePageChanged,
                    // Pre-builds the next/previous page off-screen instead
                    // of only when it scrolls into view, so the page's own
                    // GridView build cost doesn't land on the drag frame
                    // itself - that cold-build-mid-gesture was the main
                    // source of the swipe stutter.
                    allowImplicitScrolling: true,
                    itemBuilder: (context, index) {
                      final month = _monthForIndex(index);
                      final data = widget.pageDataFor(month);
                      if (data == null) {
                        // Cache miss and not ready yet - never block this
                        // frame on real astronomy; a rebuild lands once
                        // the background load (kicked off by pageDataFor
                        // itself) finishes.
                        return const Center(child: CircularProgressIndicator());
                      }
                      return GridView.builder(
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: data.days.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 7,
                          childAspectRatio: aspectRatio,
                        ),
                        itemBuilder: (context, i) {
                          final day = data.days[i];
                          return _DayCell(
                            day: day,
                            selected: _sameDate(day.date, widget.selectedDate),
                            compactMode: widget.compactMode,
                            eventCount:
                                data.eventCounts[_dateKey(day.date)] ?? 0,
                            eventCategory:
                                data.eventCategories[_dateKey(day.date)],
                            dimEmptyEventDay:
                                widget.onlyDaysWithEvents &&
                                day.inCurrentMonth &&
                                (data.eventCounts[_dateKey(day.date)] ?? 0) ==
                                    0,
                            digitFont: widget.digitFont,
                            digitBold: widget.digitBold,
                            digitItalic: widget.digitItalic,
                            digitScale: widget.digitScale,
                            onTap: () => widget.onDaySelected(day.date),
                          );
                        },
                      );
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  List<String> _weekdayLabels(int weekStart, bool isRu) {
    final base = isRu
        ? ['ВС', 'ПН', 'ВТ', 'СР', 'ЧТ', 'ПТ', 'СБ']
        : ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];
    return [for (var i = 0; i < 7; i += 1) base[(weekStart + i) % 7]];
  }

  String _monthLabel(DateTime date, bool isRu) {
    final names = isRu
        ? [
            'Январь',
            'Февраль',
            'Март',
            'Апрель',
            'Май',
            'Июнь',
            'Июль',
            'Август',
            'Сентябрь',
            'Октябрь',
            'Ноябрь',
            'Декабрь',
          ]
        : [
            'January',
            'February',
            'March',
            'April',
            'May',
            'June',
            'July',
            'August',
            'September',
            'October',
            'November',
            'December',
          ];
    return '${names[date.month - 1]} ${date.year}';
  }

  bool _sameDate(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

class _MonthPickerButton extends StatelessWidget {
  const _MonthPickerButton({
    required this.label,
    required this.onPressed,
    required this.compactMode,
  });

  final String label;
  final VoidCallback onPressed;
  final bool compactMode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        padding: EdgeInsets.symmetric(
          horizontal: compactMode ? 14 : 18,
          vertical: compactMode ? 9 : 11,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        side: BorderSide(color: theme.colorScheme.outline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: compactMode ? 17 : 19,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.keyboard_arrow_down, size: 22),
        ],
      ),
    );
  }
}

class _MonthYearPickerSheet extends StatefulWidget {
  const _MonthYearPickerSheet({required this.initialMonth, required this.isRu});

  final DateTime initialMonth;
  final bool isRu;

  @override
  State<_MonthYearPickerSheet> createState() => _MonthYearPickerSheetState();
}

class _MonthYearPickerSheetState extends State<_MonthYearPickerSheet> {
  late int _year = widget.initialMonth.year;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final months = widget.isRu
        ? [
            'Январь',
            'Февраль',
            'Март',
            'Апрель',
            'Май',
            'Июнь',
            'Июль',
            'Август',
            'Сентябрь',
            'Октябрь',
            'Ноябрь',
            'Декабрь',
          ]
        : [
            'January',
            'February',
            'March',
            'April',
            'May',
            'June',
            'July',
            'August',
            'September',
            'October',
            'November',
            'December',
          ];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  widget.isRu ? 'Выберите месяц' : 'Choose month',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                IconButton.filledTonal(
                  onPressed: () => setState(() => _year -= 1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Center(
                    child: Text(
                      '$_year',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontSize: 25,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  onPressed: () => setState(() => _year += 1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 14),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 2.25,
              children: [
                for (var index = 0; index < months.length; index += 1)
                  _MonthChoiceButton(
                    label: months[index],
                    selected:
                        _year == widget.initialMonth.year &&
                        index + 1 == widget.initialMonth.month,
                    onPressed: () {
                      Navigator.of(context).pop(DateTime(_year, index + 1));
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthChoiceButton extends StatelessWidget {
  const _MonthChoiceButton({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: selected
            ? theme.colorScheme.primary.withValues(alpha: 0.12)
            : Colors.transparent,
        foregroundColor: theme.colorScheme.onSurface,
        side: BorderSide(
          color: selected
              ? theme.colorScheme.primary
              : theme.colorScheme.outline,
          width: selected ? 2 : 1,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelLarge?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.selected,
    required this.compactMode,
    required this.eventCount,
    required this.eventCategory,
    required this.dimEmptyEventDay,
    required this.digitFont,
    required this.digitBold,
    required this.digitItalic,
    required this.digitScale,
    required this.onTap,
  });

  final MonthDay day;
  final bool selected;
  final bool compactMode;
  final int eventCount;
  final String? eventCategory;
  final bool dimEmptyEventDay;
  final String digitFont;
  final bool digitBold;
  final bool digitItalic;
  final double digitScale;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<VCalendarColors>()!;
    final textColor = day.inCurrentMonth
        ? theme.colorScheme.onSurface
        : colors.mutedText.withValues(alpha: 0.45);
    final style = eventCategory == null
        ? null
        : _eventVisualStyleForTone(
            eventCategory!,
            isDark: theme.brightness == Brightness.dark,
            isSepia: theme.scaffoldBackgroundColor == const Color(0xFFF7EFDF),
            surface: theme.colorScheme.surface,
            primary: theme.colorScheme.primary,
            mutedText: colors.mutedText,
          );
    final eventFillColor = eventCategory == 'notice' ? null : style?.background;
    final borderColor = eventCategory == 'ekadashi'
        ? style?.border
        : (selected ? theme.colorScheme.primary : null);
    final eventMarkerColor = style?.foreground ?? const Color(0xFFD4A017);
    final markerCount = eventCount > 3 ? 3 : eventCount;
    final cellSize = compactMode ? 46.0 : 56.0;
    final dayTextColor = eventCategory == 'ekadashi'
        ? style!.foreground
        : (selected ? theme.colorScheme.primary : textColor);

    // Mirrors styles.css .compact-day.is-selected: an outer accent-tinted
    // outline (2px, ~42% opacity, offset ~3px) around the inner event-tone
    // border, giving the "double ring" look web uses for the selected day -
    // kept even on Ekadashi days, since .compact-day.compact-ekadashi
    // .is-selected only overrides border-color/box-shadow, not the outline.
    final outerRingDiameter = cellSize + 10;

    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Center(
        child: Container(
          width: selected ? outerRingDiameter : cellSize,
          height: selected ? outerRingDiameter : cellSize,
          decoration: selected
              ? BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: theme.colorScheme.primary.withValues(alpha: 0.42),
                    width: 2,
                  ),
                )
              : null,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: cellSize,
              height: cellSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: day.inCurrentMonth ? eventFillColor : null,
                border: Border.all(
                  color: borderColor ?? Colors.transparent,
                  width: borderColor == null
                      ? 0
                      : eventCategory == 'ekadashi'
                      ? 2.6
                      : 2,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Text(
                    '${day.date.day}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: digitFont == CalendarDigitFont.system
                          ? null
                          : digitFont,
                      fontSize: (compactMode ? 18 : 20) * digitScale,
                      fontWeight: digitBold ? FontWeight.w900 : FontWeight.w400,
                      fontStyle: digitItalic
                          ? FontStyle.italic
                          : FontStyle.normal,
                      color: dimEmptyEventDay
                          ? textColor.withValues(alpha: 0.32)
                          : dayTextColor,
                    ),
                  ),
                  if (day.isToday)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: EdgeInsets.only(bottom: compactMode ? 9 : 10),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.todayMarker,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const SizedBox(width: 18, height: 2),
                        ),
                      ),
                    ),
                  if (eventCount > 0)
                    Positioned(
                      right: compactMode ? 4 : 5,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var index = 0; index < markerCount; index += 1)
                              Padding(
                                padding: EdgeInsets.only(
                                  bottom: index == markerCount - 1 ? 0 : 2,
                                ),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: eventMarkerColor,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const SizedBox(width: 4, height: 4),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectedDayCard extends StatelessWidget {
  const _SelectedDayCard({
    super.key,
    required this.date,
    required this.location,
    required this.events,
    required this.panchanga,
    required this.nextPanchanga,
    required this.paranaForSelectedDay,
    required this.paranaForNextDay,
    required this.janmashtamiParanaForSelectedDay,
    required this.janmashtamiParanaForNextDay,
    required this.bengaliSolarMonth,
    required this.isRu,
    this.periodNotice,
  });

  final DateTime date;
  final CalendarLocation? location;
  final List<MobileEvent> events;
  final PanchangaDay? panchanga;
  final PanchangaDay? nextPanchanga;
  final ParanaResult? paranaForSelectedDay;
  final ParanaResult? paranaForNextDay;
  final ParanaResult? janmashtamiParanaForSelectedDay;
  final ParanaResult? janmashtamiParanaForNextDay;
  final String? bengaliSolarMonth;
  final bool isRu;
  final Widget? periodNotice;

  @override
  Widget build(BuildContext context) {
    final currentLocation = location;
    final currentPanchanga = panchanga;
    final paranaTomorrow = currentLocation == null
        ? null
        : _paranaTomorrowDetails(
            events: events,
            nextPanchanga: nextPanchanga,
            parana: paranaForNextDay,
            timezone: currentLocation.timezone,
          );
    final janmashtamiParanaTomorrow = currentLocation == null
        ? null
        : _janmashtamiParanaTomorrowDetails(
            events: events,
            nextPanchanga: nextPanchanga,
            parana: janmashtamiParanaForNextDay,
            timezone: currentLocation.timezone,
          );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (currentLocation == null || currentPanchanga == null)
              Text(isRu ? 'Выберите место.' : 'Select a location.')
            else ...[
              if (events.isNotEmpty) ...[
                _EventsSection(
                  events: events,
                  panchanga: currentPanchanga,
                  parana: paranaForSelectedDay,
                  janmashtamiParana: janmashtamiParanaForSelectedDay,
                  timezone: currentLocation.timezone,
                  isRu: isRu,
                ),
                const SizedBox(height: 14),
              ],
              if (periodNotice != null) ...[
                periodNotice!,
                const SizedBox(height: 14),
              ],
              if (paranaTomorrow != null) ...[
                _EventTile(
                  event: paranaTomorrow.event,
                  paranaWindow: paranaTomorrow.window,
                ),
                const SizedBox(height: 12),
              ],
              if (janmashtamiParanaTomorrow != null) ...[
                _EventTile(
                  event: janmashtamiParanaTomorrow.event,
                  paranaWindow: janmashtamiParanaTomorrow.window,
                ),
                const SizedBox(height: 12),
              ],
              _PanchangaSummaryGrid(
                panchanga: currentPanchanga,
                timezone: currentLocation.timezone,
                isRu: isRu,
                masaLabel: _masaLabel(currentPanchanga, isRu),
                tithiLabel: _tithiLabel(
                  currentPanchanga.tithiAtSunrise.number,
                  isRu,
                ),
              ),
              const SizedBox(height: 14),
              _JyotishDaySection(
                panchanga: currentPanchanga,
                nextSunrise: nextPanchanga?.sunrise,
                bengaliSolarMonth: bengaliSolarMonth ?? '-',
                timezone: currentLocation.timezone,
                isRu: isRu,
              ),
              const SizedBox(height: 14),
              _CalculationDetailsCard(
                panchanga: currentPanchanga,
                events: events,
                timezone: currentLocation.timezone,
                isRu: isRu,
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _masaLabel(PanchangaDay panchanga, bool isRu) {
    final masa = _localizeMasa(panchanga.normalMasaName, isRu);
    if (panchanga.masaType == 'adhika') {
      return isRu ? 'Пурушоттама ($masa)' : 'Purushottama ($masa)';
    }
    return masa;
  }

  String _localizeMasa(String value, bool isRu) {
    if (!isRu) return value;
    const ru = {
      'Vishnu': 'Вишну',
      'Madhusudan': 'Мадхусудан',
      'Trivikrama': 'Тривикрама',
      'Vamana': 'Вамана',
      'Sridhara': 'Шридхара',
      'Hrishikesha': 'Хришикеша',
      'Padmanabha': 'Падманабха',
      'Damodara': 'Дамодара',
      'Keshava': 'Кешава',
      'Narayana': 'Нараяна',
      'Madhava': 'Мадхава',
      'Govinda': 'Говинда',
    };
    return ru[value] ?? value;
  }

  String _tithiLabel(int number, bool isRu) {
    final names = isRu
        ? [
            'Гаура Пратипад',
            'Гаура Двития',
            'Гаура Трития',
            'Гаура Чатуртхи',
            'Гаура Панчами',
            'Гаура Шаштхи',
            'Гаура Саптами',
            'Гаура Аштами',
            'Гаура Навами',
            'Гаура Дашами',
            'Гаура Экадаши',
            'Гаура Двадаши',
            'Гаура Трайодаши',
            'Гаура Чатурдаши',
            'Пурнима',
            'Кришна Пратипад',
            'Кришна Двития',
            'Кришна Трития',
            'Кришна Чатуртхи',
            'Кришна Панчами',
            'Кришна Шаштхи',
            'Кришна Саптами',
            'Кришна Аштами',
            'Кришна Навами',
            'Кришна Дашами',
            'Кришна Экадаши',
            'Кришна Двадаши',
            'Кришна Трайодаши',
            'Кришна Чатурдаши',
            'Амавасья',
          ]
        : const [
            'Gaura Pratipat',
            'Gaura Dvitiya',
            'Gaura Tritiya',
            'Gaura Chaturthi',
            'Gaura Panchami',
            'Gaura Shashthi',
            'Gaura Saptami',
            'Gaura Ashtami',
            'Gaura Navami',
            'Gaura Dashami',
            'Gaura Ekadashi',
            'Gaura Dvadashi',
            'Gaura Trayodashi',
            'Gaura Chaturdashi',
            'Purnima',
            'Krishna Pratipat',
            'Krishna Dvitiya',
            'Krishna Tritiya',
            'Krishna Chaturthi',
            'Krishna Panchami',
            'Krishna Shashthi',
            'Krishna Saptami',
            'Krishna Ashtami',
            'Krishna Navami',
            'Krishna Dashami',
            'Krishna Ekadashi',
            'Krishna Dvadashi',
            'Krishna Trayodashi',
            'Krishna Chaturdashi',
            'Amavasya',
          ];
    return names[number - 1];
  }

  _ParanaTomorrowInfo? _paranaTomorrowDetails({
    required List<MobileEvent> events,
    required PanchangaDay? nextPanchanga,
    required ParanaResult? parana,
    required String timezone,
  }) {
    final fastEvent = events.where(_isEkadashiFastEvent).firstOrNull;
    if (fastEvent == null) return null;
    final next = nextPanchanga;
    if (next == null || parana == null || parana.start == null) return null;
    final window = _formatParanaWindow(
      parana: parana,
      dvadashiDay: next,
      timezone: timezone,
      isRu: isRu,
    );
    return _ParanaTomorrowInfo(
      // Reuses _EventTile (the same widget the actual parana day uses) so
      // this notice on the fast day renders as an identical block.
      event: MobileEvent(
        id: 'parana_tomorrow_notice_${fastEvent.id}',
        category: 'vrata',
        eventType: 'parana',
        masa: '',
        masaType: null,
        paksha: fastEvent.paksha,
        tithi: 'Dvadashi',
        naksatra: null,
        timingRule: null,
        gaudiyaMasa: null,
        anchorEventId: null,
        observanceOffsetDays: 0,
        disabled: false,
        allowInAdhika: true,
        priority: 10,
        name: isRu
            ? 'Паран для ${fastEvent.name}'
            : 'Parana for ${fastEvent.name}',
        shortDescription: null,
        fullDescription: null,
      ),
      window: window,
    );
  }

  bool _isEkadashiFastEvent(MobileEvent event) {
    return event.category == 'ekadashi' && event.eventType == 'ekadashi';
  }

  /// Same idea as [_paranaTomorrowDetails], but for single-day fasts that
  /// aren't Ekadashi (currently only Sri Krishna Janmashtami).
  _ParanaTomorrowInfo? _janmashtamiParanaTomorrowDetails({
    required List<MobileEvent> events,
    required PanchangaDay? nextPanchanga,
    required ParanaResult? parana,
    required String timezone,
  }) {
    final fastEvent = events.where((e) => e.id == 'janmashtami').firstOrNull;
    if (fastEvent == null) return null;
    final next = nextPanchanga;
    if (next == null || parana == null || parana.start == null) return null;
    final window = _formatParanaWindow(
      parana: parana,
      dvadashiDay: next,
      timezone: timezone,
      isRu: isRu,
    );
    return _ParanaTomorrowInfo(
      event: MobileEvent(
        id: 'janmashtami_parana_tomorrow_notice_${fastEvent.id}',
        category: 'vrata',
        eventType: 'janmashtami_parana',
        masa: '',
        masaType: null,
        paksha: fastEvent.paksha,
        tithi: '',
        naksatra: null,
        timingRule: null,
        gaudiyaMasa: null,
        anchorEventId: null,
        observanceOffsetDays: 0,
        disabled: false,
        allowInAdhika: true,
        priority: 10,
        name: isRu
            ? 'Паран для ${fastEvent.name}'
            : 'Parana for ${fastEvent.name}',
        shortDescription: null,
        fullDescription: null,
      ),
      window: window,
    );
  }
}

class _ParanaTomorrowInfo {
  const _ParanaTomorrowInfo({required this.event, required this.window});

  final MobileEvent event;
  final _ParanaWindowLabel window;
}

class _PanchangaSummaryGrid extends StatelessWidget {
  const _PanchangaSummaryGrid({
    required this.panchanga,
    required this.timezone,
    required this.isRu,
    required this.masaLabel,
    required this.tithiLabel,
  });

  final PanchangaDay panchanga;
  final String timezone;
  final bool isRu;
  final String masaLabel;
  final String tithiLabel;

  @override
  Widget build(BuildContext context) {
    final formatter = const PanchangaFormatter();
    final sun =
        '${formatter.time(panchanga.sunrise, timezone)}-${formatter.time(panchanga.sunset, timezone)}';
    final nakshatra =
        '${panchanga.nakshatraAtSunrise.name} · ${isRu ? 'пада' : 'pada'} ${panchanga.nakshatraAtSunrise.pada}';
    final tithiPeriod =
        '${formatter.dateTime(panchanga.tithiStart, timezone)} - ${formatter.dateTime(panchanga.tithiEnd, timezone)}';
    final textStyle = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: DefaultTextStyle.merge(
          style: textStyle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _PanchangaSummaryLine(
                label: isRu ? 'Дата панчанга' : 'Panchanga date',
                value:
                    '$masaLabel · ${_pakshaLabel(panchanga.tithiAtSunrise.paksha)} · $tithiLabel',
              ),
              _PanchangaSummaryLine(
                label: isRu ? 'Накшатра' : 'Nakshatra',
                value: nakshatra,
              ),
              _PanchangaSummaryLine(
                label: isRu ? 'Солнце / арунодая' : 'Sun / arunodaya',
                value:
                    '$sun · ${formatter.time(panchanga.arunodaya, timezone)}',
              ),
              _PanchangaSummaryLine(
                label: isRu ? 'Титхи' : 'Tithi',
                value:
                    '$tithiPeriod · ${panchanga.tithiAtSunrise.angle.toStringAsFixed(2)}°',
                isLast: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _pakshaLabel(String value) {
    if (!isRu) return value;
    return value == 'Gaura' ? 'Гаура' : 'Кришна';
  }
}

class _PanchangaSummaryLine extends StatelessWidget {
  const _PanchangaSummaryLine({
    required this.label,
    required this.value,
    this.isLast = false,
  });

  final String label;
  final String value;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<VCalendarColors>()!;
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 7),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: TextStyle(
                color: colors.mutedText,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(
              text: value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _JyotishDaySection extends StatelessWidget {
  const _JyotishDaySection({
    required this.panchanga,
    required this.nextSunrise,
    required this.bengaliSolarMonth,
    required this.timezone,
    required this.isRu,
  });

  final PanchangaDay panchanga;
  final DateTime? nextSunrise;
  final String bengaliSolarMonth;
  final String timezone;
  final bool isRu;

  @override
  Widget build(BuildContext context) {
    final service = const JyotishInfoService();
    final tithi = service.tithiInfo(panchanga.tithiAtSunrise, isRu: isRu);
    final nakshatra = service.nakshatraInfo(
      panchanga.nakshatraAtSunrise,
      isRu: isRu,
    );
    final formatter = const PanchangaFormatter();
    final yoga = nextSunrise == null
        ? null
        : const PanjikaYogaService().calculate(
            date: panchanga.date,
            bengaliSolarMonth: bengaliSolarMonth,
            sunrise: panchanga.sunrise,
            sunset: panchanga.sunset,
            nextSunrise: nextSunrise!,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isRu ? 'Джйотиш' : 'Jyotish',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        _JyotishTermsHelpCard(isRu: isRu),
        const SizedBox(height: 8),
        _JyotishInfoCard(
          title: isRu ? 'Титхи' : 'Tithi',
          headline: tithi.name,
          meta: '${tithi.groupLabel} · ${tithi.quality}',
          isRu: isRu,
          lines: [
            _JyotishLine(isRu ? 'Оценка' : 'Evaluation', tithi.evaluation),
            _JyotishLine(
              isRu ? 'Начало' : 'Start',
              formatter.dateTime(panchanga.tithiStart, timezone),
            ),
            _JyotishLine(
              isRu ? 'Окончание' : 'End',
              formatter.dateTime(panchanga.tithiEnd, timezone),
            ),
            _JyotishLine(isRu ? 'Смысл' : 'Meaning', tithi.summary),
          ],
          favorable: tithi.plus,
          unfavorable: tithi.minus,
        ),
        const SizedBox(height: 8),
        _JyotishInfoCard(
          title: isRu ? 'Накшатра' : 'Nakshatra',
          headline: nakshatra.name,
          meta:
              '${nakshatra.group} · ${isRu ? 'пада' : 'pada'} ${nakshatra.pada} · ${nakshatra.sector}',
          isRu: isRu,
          lines: [
            _JyotishLine(isRu ? 'Группа' : 'Group', nakshatra.group),
            _JyotishLine(
              isRu ? 'Пада / сектор' : 'Pada / sector',
              '${nakshatra.pada} · ${nakshatra.sector}',
            ),
            _JyotishLine(isRu ? 'Управитель' : 'Ruler', nakshatra.ruler),
            _JyotishLine(isRu ? 'Символ' : 'Symbol', nakshatra.symbol),
            _JyotishLine(isRu ? 'Божество' : 'Deity', nakshatra.deity),
            _JyotishLine(isRu ? 'Смысл' : 'Meaning', nakshatra.summary),
          ],
          favorable: nakshatra.plus,
          unfavorable: nakshatra.minus,
        ),
        if (yoga != null) ...[
          const SizedBox(height: 8),
          _PanjikaYogaCard(yoga: yoga, timezone: timezone, isRu: isRu),
        ],
      ],
    );
  }
}

class _JyotishInfoCard extends StatelessWidget {
  const _JyotishInfoCard({
    required this.title,
    required this.headline,
    required this.meta,
    required this.isRu,
    required this.lines,
    this.favorable = const [],
    this.unfavorable = const [],
  });

  final String title;
  final String headline;
  final String meta;
  final bool isRu;
  final List<_JyotishLine> lines;
  final List<String> favorable;
  final List<String> unfavorable;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<VCalendarColors>()!;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: colors.mutedText,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              headline,
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 2),
            Text(meta, style: TextStyle(color: colors.mutedText)),
            const SizedBox(height: 8),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${line.label}: ',
                        style: TextStyle(
                          color: colors.mutedText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextSpan(text: line.value),
                    ],
                  ),
                ),
              ),
            if (favorable.isNotEmpty || unfavorable.isNotEmpty) ...[
              const SizedBox(height: 8),
              if (favorable.isNotEmpty)
                _JyotishAdviceBlock(
                  title: isRu ? 'Благоприятно' : 'Favorable',
                  values: favorable,
                  tone: _AdviceTone.good,
                ),
              if (favorable.isNotEmpty && unfavorable.isNotEmpty)
                const SizedBox(height: 8),
              if (unfavorable.isNotEmpty)
                _JyotishAdviceBlock(
                  title: isRu ? 'Нежелательно' : 'Unfavorable',
                  values: unfavorable,
                  tone: _AdviceTone.bad,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _JyotishLine {
  const _JyotishLine(this.label, this.value);

  final String label;
  final String value;
}

class _JyotishTermsHelpCard extends StatelessWidget {
  const _JyotishTermsHelpCard({required this.isRu});

  final bool isRu;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<VCalendarColors>()!;
    final terms = _jyotishTerms(isRu);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        leading: CircleAvatar(
          radius: 14,
          backgroundColor: colors.festival,
          foregroundColor: Theme.of(context).colorScheme.onSurface,
          child: const Text(
            'i',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
          ),
        ),
        title: Text(
          isRu ? 'Термины' : 'Terms',
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          isRu ? 'Справка по терминам панчанга' : 'Panchang term reference',
          style: TextStyle(color: colors.mutedText),
        ),
        children: [
          for (final term in terms)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    term.title,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(term.description),
                ],
              ),
            ),
        ],
      ),
    );
  }

  List<_TermDefinition> _jyotishTerms(bool isRu) {
    if (!isRu) {
      return const [
        _TermDefinition(
          'Jyotish',
          'Traditional Vedic astrology and calendrical timing system used here for muhurta notes.',
        ),
        _TermDefinition(
          'Vara',
          'Traditional weekday name in the Panchang order: Ravivara, Somavara, Mangalavara, Budhavara, Guruvara or Brihaspativara, Shukravara, Shanivara.',
        ),
        _TermDefinition(
          'Masa',
          'Lunar month used for Vaishnava calendar observances.',
        ),
        _TermDefinition(
          'Paksha',
          'Half of the lunar month: Gaura is waxing, Krishna is waning.',
        ),
        _TermDefinition(
          'Tithi',
          'Lunar day, calculated from the Moon-Sun angular distance.',
        ),
        _TermDefinition(
          'Nakshatra',
          'One of 27 lunar mansions. Each spans 13°20\' of the sidereal zodiac.',
        ),
        _TermDefinition(
          'Pada',
          'Quarter of a nakshatra; each nakshatra has four padas of 3°20\'.',
        ),
        _TermDefinition(
          'AMRITA',
          'A highly favorable Panjika muhurta slot for journeys, worship, and auspicious beginnings. It is treated as capable of neutralizing several travel blemishes.',
        ),
        _TermDefinition(
          'MAHENDRA',
          'A favorable and supportive Panjika muhurta slot for undertakings and travel, selected from the same month-group and weekday table as AMRITA.',
        ),
        _TermDefinition(
          'VAKRA',
          'A crooked or obstructive Panjika slot. It is generally avoided for important beginnings and journeys unless a stronger rule gives permission.',
        ),
        _TermDefinition(
          'SHUNYA',
          'An empty or void Panjika slot. Traditionally it is not chosen for important beginnings, travel, or auspicious work.',
        ),
        _TermDefinition(
          'Sidereal longitude',
          'Moon position measured against the sidereal zodiac after ayanamsha correction.',
        ),
        _TermDefinition(
          'Graha ruler',
          'The planetary ruler traditionally associated with a nakshatra.',
        ),
        _TermDefinition(
          'Pratipat',
          'The first tithi of a paksha, immediately after New Moon or Full Moon.',
        ),
        _TermDefinition(
          'Amavasya',
          'New Moon tithi, the last tithi of Krishna paksha.',
        ),
        _TermDefinition(
          'Arunodaya',
          'Pre-dawn period used for Ekadashi purity rules; it is calculated as one fifteenth of the previous night before sunrise.',
        ),
        _TermDefinition(
          'Parana',
          'The proper window for breaking an Ekadashi fast.',
        ),
      ];
    }

    return const [
      _TermDefinition(
        'Джйотиш',
        'Традиционная ведическая астрология и система выбора времени, здесь используется для заметок по мухурте.',
      ),
      _TermDefinition(
        'Вара',
        'Традиционное название дня недели в порядке панчанги: Равивара, Сомавара, Мангалавара, Будхавара, Гурувара или Брихаспативара, Шукравара, Шанивара.',
      ),
      _TermDefinition(
        'Маса',
        'Лунный месяц, по которому определяются вайшнавские календарные события.',
      ),
      _TermDefinition(
        'Пакша',
        'Половина лунного месяца: Гаура - растущая Луна, Кришна - убывающая.',
      ),
      _TermDefinition(
        'Титхи',
        'Лунный день, рассчитывается по угловому расстоянию между Луной и Солнцем.',
      ),
      _TermDefinition(
        'Накшатра',
        'Одно из 27 лунных созвездий. Каждая накшатра занимает 13°20\' сидерического зодиака.',
      ),
      _TermDefinition(
        'Пада',
        'Четверть накшатры; в каждой накшатре четыре пады по 3°20\'.',
      ),
      _TermDefinition(
        'AMRITA',
        'Очень благоприятное мухурта-окно панжики для поездок, поклонения и добрых начинаний. В традиции считается, что оно может нейтрализовать ряд неблагоприятных факторов для путешествия.',
      ),
      _TermDefinition(
        'MAHENDRA',
        'Благоприятное поддерживающее мухурта-окно панжики для дел и поездок; выбирается по той же таблице группы месяца и дня недели, что и AMRITA.',
      ),
      _TermDefinition(
        'VAKRA',
        '«Кривой», затрудняющий отрезок панжики. Обычно его избегают для важных начинаний и поездок, если нет более сильного разрешающего правила.',
      ),
      _TermDefinition(
        'SHUNYA',
        '«Пустой» отрезок панжики. Традиционно не выбирается для важных начинаний, поездок и благоприятных дел.',
      ),
      _TermDefinition(
        'Сидерическая долгота',
        'Положение Луны в сидерическом зодиаке после поправки айанамши.',
      ),
      _TermDefinition(
        'Граха-управитель',
        'Планетный управитель, традиционно связанный с накшатрой.',
      ),
      _TermDefinition(
        'Пратипад',
        'Первая титхи пакши, сразу после новолуния или полнолуния.',
      ),
      _TermDefinition(
        'Амавасья',
        'Титхи новолуния, последняя титхи Кришна-пакши.',
      ),
      _TermDefinition(
        'Арунодая',
        'Предрассветный период для правил чистоты Экадаши; считается как одна пятнадцатая предыдущей ночи до восхода.',
      ),
      _TermDefinition('Паран', 'Правильное окно для выхода из поста Экадаши.'),
    ];
  }
}

class _TermDefinition {
  const _TermDefinition(this.title, this.description);

  final String title;
  final String description;
}

class _PanjikaYogaCard extends StatelessWidget {
  const _PanjikaYogaCard({
    required this.yoga,
    required this.timezone,
    required this.isRu,
  });

  final PanjikaYogaDay yoga;
  final String timezone;
  final bool isRu;

  @override
  Widget build(BuildContext context) {
    final formatter = const PanchangaFormatter();
    final favorable = [
      ..._windowLines(
        title: isRu ? 'Амрита' : 'Amrita',
        windows: yoga.amrita,
        formatter: formatter,
      ),
      ..._windowLines(
        title: isRu ? 'Махендра' : 'Mahendra',
        windows: yoga.mahendra,
        formatter: formatter,
      ),
    ];
    final unfavorable = [
      ..._windowLines(
        title: isRu ? 'Вакра' : 'Vakra',
        windows: yoga.vakra,
        formatter: formatter,
      ),
      ..._windowLines(
        title: isRu ? 'Шунья' : 'Shunya',
        windows: yoga.shunya,
        formatter: formatter,
      ),
    ];

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isRu ? 'Амрита / Махендра-йога' : 'Amrita / Mahendra-yoga',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              isRu
                  ? 'День и ночь делятся на 15 частей; таблица панжики выбирает окна для текущего солнечного месяца и дня недели.'
                  : 'Day and night are divided into 15 parts; the Panjika table selects windows for the current solar month and weekday.',
              style: TextStyle(
                color: Theme.of(
                  context,
                ).extension<VCalendarColors>()!.mutedText,
              ),
            ),
            const SizedBox(height: 10),
            if (favorable.isNotEmpty)
              _JyotishAdviceBlock(
                title: isRu ? 'Благоприятно' : 'Favorable',
                values: favorable,
                tone: _AdviceTone.good,
              ),
            if (favorable.isNotEmpty && unfavorable.isNotEmpty)
              const SizedBox(height: 8),
            if (unfavorable.isNotEmpty)
              _JyotishAdviceBlock(
                title: isRu ? 'Нежелательно' : 'Unfavorable',
                values: unfavorable,
                tone: _AdviceTone.bad,
              ),
          ],
        ),
      ),
    );
  }

  List<String> _windowLines({
    required String title,
    required List<PanjikaYogaWindow> windows,
    required PanchangaFormatter formatter,
  }) {
    return windows
        .map((window) {
          final phase = window.isNight
              ? (isRu ? 'ночь' : 'night')
              : (isRu ? 'день' : 'day');
          return '$title · $phase ${formatter.time(window.start, timezone)}-${formatter.time(window.end, timezone)}';
        })
        .toList(growable: false);
  }
}

enum _AdviceTone { good, bad }

class _JyotishAdviceBlock extends StatelessWidget {
  const _JyotishAdviceBlock({
    required this.title,
    required this.values,
    required this.tone,
  });

  final String title;
  final List<String> values;
  final _AdviceTone tone;

  @override
  Widget build(BuildContext context) {
    final isGood = tone == _AdviceTone.good;
    final baseColor = isGood
        ? const Color(0xFF188654)
        : const Color(0xFFC83E35);
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: baseColor.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: baseColor.withValues(alpha: 0.55)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: baseColor,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final value in values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '• ',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: baseColor,
                                fontWeight: FontWeight.w600,
                                height: 1.22,
                              ),
                        ),
                        Expanded(
                          child: Text(
                            value,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: onSurface,
                                  fontWeight: FontWeight.w500,
                                  height: 1.22,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EventsSection extends StatelessWidget {
  const _EventsSection({
    required this.events,
    required this.panchanga,
    required this.parana,
    required this.janmashtamiParana,
    required this.timezone,
    required this.isRu,
  });

  final List<MobileEvent> events;
  final PanchangaDay panchanga;
  final ParanaResult? parana;
  final ParanaResult? janmashtamiParana;
  final String timezone;
  final bool isRu;

  @override
  Widget build(BuildContext context) {
    final paranaWindow = _paranaWindowLabel(parana);
    final janmashtamiParanaWindow = _paranaWindowLabel(janmashtamiParana);
    if (events.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final event in events)
          _EventTile(
            event: event,
            paranaWindow: event.eventType == 'parana'
                ? paranaWindow
                : event.eventType == 'janmashtami_parana'
                ? janmashtamiParanaWindow
                : null,
          ),
      ],
    );
  }

  _ParanaWindowLabel? _paranaWindowLabel(ParanaResult? result) {
    if (result == null || result.start == null) return null;
    return _formatParanaWindow(
      parana: result,
      dvadashiDay: panchanga,
      timezone: timezone,
      isRu: isRu,
    );
  }
}

/// Mirrors js/app.js's `renderCalculationDetails` - the day's raw tithi/
/// sunrise readings plus, for any Ekadashi/Ekadashi-notice event on the
/// day, which classification/shift rule fired and the Parana formula's
/// inputs. Placed last on the selected-day card, same as web's placement
/// at the end of the "Выбранный день" panel.
class _CalculationDetailsCard extends StatelessWidget {
  const _CalculationDetailsCard({
    required this.panchanga,
    required this.events,
    required this.timezone,
    required this.isRu,
  });

  final PanchangaDay panchanga;
  final List<MobileEvent> events;
  final String timezone;
  final bool isRu;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<VCalendarColors>()!;
    final formatter = const PanchangaFormatter();
    final tithiSpan = panchanga.tithiStart != null && panchanga.tithiEnd != null
        ? '${_dayTime(panchanga.tithiStart!)} → ${_dayTime(panchanga.tithiEnd!)}'
        : null;
    final children = <Widget>[
      _row(
        colors,
        isRu ? 'Арунодая' : 'Arunodaya',
        formatter.time(panchanga.arunodaya, timezone),
      ),
      _row(
        colors,
        isRu ? 'Восход' : 'Sunrise',
        formatter.time(panchanga.sunrise, timezone),
      ),
      _row(
        colors,
        isRu ? 'Титхи на восходе' : 'Tithi at sunrise',
        '${_tithiName(panchanga.tithiAtSunrise)} · ${panchanga.tithiAtSunrise.angle.toStringAsFixed(2)}°',
      ),
      if (tithiSpan != null)
        _row(colors, isRu ? 'Это титхи длится' : 'This tithi lasts', tithiSpan),
    ];

    final ekadashiEvents = events.where(
      (event) =>
          event.eventType == 'ekadashi' || event.eventType == 'ekadashi_notice',
    );
    for (final event in ekadashiEvents) {
      children.addAll(_ekadashiSection(context, colors, event));
    }
    for (final event in events.where((e) => e.matchTrace != null)) {
      children.addAll(
        _festivalSection(context, colors, event, event.matchTrace!),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        expandedAlignment: Alignment.centerLeft,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: Text(
          isRu ? 'Детали расчёта' : 'Calculation details',
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        children: children,
      ),
    );
  }

  Widget _row(VCalendarColors colors, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: TextStyle(
                color: colors.mutedText,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(text: value),
          ],
        ),
      ),
    );
  }

  Widget _heading(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }

  List<Widget> _ekadashiSection(
    BuildContext context,
    VCalendarColors colors,
    MobileEvent event,
  ) {
    final isFast = event.eventType == 'ekadashi';
    final fastDate = isFast ? event.id.replaceFirst('ekadashi_', '') : null;
    final trace = event.ekadashiTrace;
    final widgets = <Widget>[
      const Divider(height: 24),
      Text(
        event.name,
        style: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
    ];

    if (trace != null) {
      final ekadashiLabel = _tithiNameByNumber(trace.targetNumber);
      final dvadashiLabel = _tithiNameByNumber(trace.targetNumber + 1);
      widgets.add(
        _heading(context, isRu ? '1. Когда было титхи' : '1. Tithi intervals'),
      );
      if (trace.ekadashiStart != null && trace.ekadashiEnd != null) {
        widgets.add(
          _row(
            colors,
            ekadashiLabel,
            '${_dayTime(trace.ekadashiStart!)} → ${_dayTime(trace.ekadashiEnd!)} '
            '(${_duration(trace.ekadashiEnd!.difference(trace.ekadashiStart!))})',
          ),
        );
      }
      if (trace.dvadashiStart != null && trace.dvadashiEnd != null) {
        widgets.add(
          _row(
            colors,
            dvadashiLabel,
            '${_dayTime(trace.dvadashiStart!)} → ${_dayTime(trace.dvadashiEnd!)}',
          ),
        );
      }

      widgets.add(
        _heading(
          context,
          isRu
              ? '2. Что было на арунодае и восходе'
              : '2. Tithi at arunodaya and sunrise',
        ),
      );
      final paranaDate = event.paranaStart != null && isFast
          ? _localIsoDate(event.paranaStart!)
          : null;
      for (final day in trace.days) {
        widgets.add(
          _traceDay(
            context,
            colors,
            trace,
            day,
            isCandidate:
                day.date == event.candidateDate && day.date != fastDate,
            isFast: day.date == fastDate,
            isParana: day.date == paranaDate,
          ),
        );
      }
    }

    widgets.add(_heading(context, isRu ? '3. Вывод' : '3. Conclusion'));
    final rule = event.classification ?? event.fastDayType ?? '';
    final ruleLabel = _ekadashiReasonLabel(rule);
    widgets.add(
      _row(
        colors,
        isRu ? 'Правило' : 'Rule',
        ruleLabel.isEmpty
            ? (isRu
                  ? 'обычная Экадаши, без переноса'
                  : 'ordinary Ekadashi, no shift')
            : ruleLabel,
      ),
    );
    final reasoning = trace == null
        ? ''
        : _specificReasoning(rule, trace, event.candidateDate, fastDate);
    final explanation = reasoning.isNotEmpty
        ? reasoning
        : _ekadashiExplanation(
            rule: rule,
            candidateDate: event.candidateDate,
            fastDate: fastDate,
          );
    if (explanation.isNotEmpty) {
      widgets.add(_row(colors, isRu ? 'Почему' : 'Why', explanation));
    }
    if (fastDate != null) {
      widgets.add(
        _row(
          colors,
          isRu ? 'Пост' : 'Fast',
          _dayLabel(fastDate, withYear: true),
        ),
      );
    }

    if (isFast && event.paranaStart != null) {
      final paranaEnd = event.paranaPreferredEnd;
      widgets.add(
        _row(
          colors,
          isRu ? 'Парана' : 'Parana',
          paranaEnd == null
              ? '${_dayTime(event.paranaStart!)} →'
              : '${_dayTime(event.paranaStart!)} – ${const PanchangaFormatter().time(paranaEnd, timezone)}',
        ),
      );
      widgets.add(
        _heading(context, isRu ? 'Формула параны' : 'Parana formula'),
      );
      if (event.paranaType != null) {
        widgets.add(
          _row(
            colors,
            isRu ? 'Тип' : 'Type',
            _localizeClassification(event.paranaType!),
          ),
        );
      }
      if (event.paranaDvadashiStart != null) {
        widgets.add(
          _row(
            colors,
            isRu ? 'Начало Двадаши' : 'Dvadashi starts',
            _dayTime(event.paranaDvadashiStart!),
          ),
        );
      }
      if (event.paranaDvadashiEnd != null) {
        widgets.add(
          _row(
            colors,
            isRu ? 'Окончание Двадаши' : 'Dvadashi ends',
            _dayTime(event.paranaDvadashiEnd!),
          ),
        );
      }
      if (event.paranaHariVasaraEnd != null) {
        widgets.add(
          _row(
            colors,
            isRu
                ? 'Окончание Хари-васары (1-я четверть Двадаши)'
                : 'Hari-vasara ends (first quarter of Dvadashi)',
            _dayTime(event.paranaHariVasaraEnd!),
          ),
        );
      }
      if (event.paranaPreferredEnd != null) {
        widgets.add(
          _row(
            colors,
            isRu ? 'Окончание по 1/3 дня' : 'End by 1/3 of daylight',
            _dayTime(event.paranaPreferredEnd!),
          ),
        );
      }
      if (event.paranaOneFifthEnd != null) {
        widgets.add(
          _row(
            colors,
            isRu ? 'Окончание по 1/5 дня' : 'End by 1/5 of daylight',
            _dayTime(event.paranaOneFifthEnd!),
          ),
        );
      }
    }
    return widgets;
  }

  Widget _traceDay(
    BuildContext context,
    VCalendarColors colors,
    EkadashiTrace trace,
    EkadashiTraceDay day, {
    required bool isCandidate,
    required bool isFast,
    required bool isParana,
  }) {
    final formatter = const PanchangaFormatter();
    final tag = isFast
        ? (isRu ? 'ДЕНЬ ПОСТА' : 'FAST DAY')
        : isParana
        ? (isRu ? 'ПАРАНА' : 'PARANA')
        : isCandidate
        ? (isRu ? 'отклонённый кандидат' : 'rejected candidate')
        : null;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isFast ? scheme.primary : scheme.outlineVariant,
          width: isFast ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: _dayLabel(day.date),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (tag != null)
                  TextSpan(
                    text: '  · $tag',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: isFast ? scheme.primary : colors.mutedText,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${isRu ? 'Арунодая' : 'Arunodaya'} ${formatter.time(day.arunodaya, timezone)} — ${_tithiName(day.tithiAtArunodaya)}',
          ),
          Text(
            '${isRu ? 'Восход' : 'Sunrise'} ${formatter.time(day.sunrise, timezone)} — ${_tithiName(day.tithiAtSunrise)}',
          ),
          const SizedBox(height: 4),
          Text(
            _dayVerdict(trace, day),
            style: TextStyle(
              color: colors.mutedText,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }

  /// What a single solar day's arunodaya/sunrise tithi means for Ekadashi.
  String _dayVerdict(EkadashiTrace trace, EkadashiTraceDay day) {
    final t = trace.targetNumber;
    final sun = day.tithiAtSunrise.number;
    final aru = day.tithiAtArunodaya.number;
    final start = trace.ekadashiStart;
    final end = trace.ekadashiEnd;
    final formatter = const PanchangaFormatter();
    String at(DateTime value) => formatter.time(value, timezone);

    if (sun == t - 1) {
      final startsToday =
          start != null &&
          start.isAfter(day.sunrise) &&
          start.difference(day.sunrise) < const Duration(hours: 25);
      if (startsToday) {
        return isRu
            ? 'На восходе ещё Дашами — по восходу это день Дашами. Экадаши началась только в ${at(start)}, после восхода.'
            : 'Dashami at sunrise, so by sunrise this is a Dashami day. Ekadashi began only at ${at(start)}, after sunrise.';
      }
      return isRu ? 'На восходе Дашами.' : 'Dashami at sunrise.';
    }
    if (sun == t && aru == t - 1) {
      return isRu
          ? 'Экадаши есть на восходе, но на арунодае ещё Дашами — Экадаши «задета» Дашами (Дашами-виддха).'
          : 'Ekadashi at sunrise, but Dashami still at arunodaya: Ekadashi is touched by Dashami (Dashami-viddha).';
    }
    if (sun == t) {
      return isRu
          ? 'Экадаши и на арунодае, и на восходе — чистая (шуддха) Экадаши.'
          : 'Ekadashi at both arunodaya and sunrise: a pure (suddha) Ekadashi.';
    }
    if (sun == t + 1) {
      final endedBeforeSunrise =
          end != null &&
          end.isBefore(day.sunrise) &&
          day.sunrise.difference(end) < const Duration(hours: 25);
      if (endedBeforeSunrise) {
        return isRu
            ? 'На восходе уже Двадаши — Экадаши закончилась в ${at(end)}, до восхода.'
            : 'Dvadashi at sunrise: Ekadashi ended at ${at(end)}, before sunrise.';
      }
      return isRu ? 'На восходе Двадаши.' : 'Dvadashi at sunrise.';
    }
    if (sun == t + 2) {
      final dvEnd = trace.dvadashiEnd;
      if (dvEnd != null &&
          dvEnd.isBefore(day.sunrise) &&
          day.sunrise.difference(dvEnd) < const Duration(hours: 25)) {
        return isRu
            ? 'На восходе уже Трайодаши — Двадаши закончилась в ${at(dvEnd)}, до восхода.'
            : 'Trayodashi at sunrise: Dvadashi ended at ${at(dvEnd)}, before sunrise.';
      }
      return isRu ? 'На восходе Трайодаши.' : 'Trayodashi at sunrise.';
    }
    return isRu
        ? 'На восходе ${_tithiName(day.tithiAtSunrise)}.'
        : '${_tithiName(day.tithiAtSunrise)} at sunrise.';
  }

  /// Rule explanation with this Ekadashi's actual dates/times filled in,
  /// for rules whose generic text is hard to follow. Empty = use generic.
  String _specificReasoning(
    String rule,
    EkadashiTrace trace,
    String? candidateDate,
    String? fastDate,
  ) {
    if (trace.ekadashiStart == null ||
        trace.ekadashiEnd == null ||
        candidateDate == null ||
        fastDate == null) {
      return '';
    }
    EkadashiTraceDay? find(String date) {
      for (final day in trace.days) {
        if (day.date == date) return day;
      }
      return null;
    }

    final formatter = const PanchangaFormatter();
    String at(DateTime value) => formatter.time(value, timezone);
    final start = _dayTime(trace.ekadashiStart!);
    final end = _dayTime(trace.ekadashiEnd!);

    if (rule == 'no_sunrise') {
      final before = find(candidateDate);
      final after = find(fastDate);
      if (before == null || after == null) return '';
      final d1 = _dayLabel(before.date);
      final d2 = _dayLabel(after.date);
      return isRu
          ? 'Экадаши длилась с $start до $end и не застала ни одного восхода: '
                'на восходе $d1 (${at(before.sunrise)}) ещё была Дашами, '
                'на восходе $d2 (${at(after.sunrise)}) — уже Двадаши. '
                'Ни один солнечный день не начинается с Экадаши, поэтому $d1 '
                'днём Экадаши не считается (по восходу это день Дашами). '
                'По правилу «Экадаши без восхода» пост переносится на следующий '
                'солнечный день — $d2, хотя на его восходе уже Двадаши.'
          : 'Ekadashi lasted from $start to $end and did not touch any sunrise: '
                'at sunrise on $d1 (${at(before.sunrise)}) it was still Dashami, '
                'at sunrise on $d2 (${at(after.sunrise)}) it was already Dvadashi. '
                'No solar day begins with Ekadashi, so $d1 is not an Ekadashi day '
                '(by its sunrise it is a Dashami day). '
                'By the "Ekadashi without sunrise" rule the fast moves to the next '
                'solar day, $d2, even though Dvadashi is already present at its sunrise.';
    }

    if (rule == 'trisprsa_after_dashami_sunrise') {
      final fastDay = find(fastDate);
      final dvStart = trace.dvadashiStart;
      final dvEnd = trace.dvadashiEnd;
      if (fastDay == null || dvStart == null || dvEnd == null) return '';
      final d1 = _dayLabel(fastDay.date);
      return isRu
          ? 'Экадаши длилась с $start до $end. Двадаши '
                '(${_dayTime(dvStart)} → ${_dayTime(dvEnd)}) не застала ни одного восхода, поэтому Экадаши, Двадаши и '
                'Трайодаши сходятся в один солнечный день — это Триспрша. '
                'На восходе $d1 (${at(fastDay.sunrise)}) ещё Дашами, а Экадаши '
                'началась позже, в тот же день. По конвенции SCS Math в таком '
                'случае пост соблюдается в этот более ранний день — $d1.'
          : 'Ekadashi lasted from $start to $end. Dvadashi '
                '(${_dayTime(dvStart)} → ${_dayTime(dvEnd)}) '
                'did not touch any sunrise, so Ekadashi, Dvadashi and Trayodashi '
                'meet within one solar day: Trisprsa. '
                'At sunrise on $d1 (${at(fastDay.sunrise)}) it was still Dashami, '
                'and Ekadashi began later that day. By the SCS Math convention the '
                'fast is then observed on that earlier day, $d1.';
    }
    return '';
  }

  // ---- festival (rule-matched event) explanation ----

  static const _masaRu = {
    'Vishnu': 'Вишну',
    'Madhusudan': 'Мадхусудан',
    'Trivikrama': 'Тривикрама',
    'Vamana': 'Вамана',
    'Sridhara': 'Шридхара',
    'Hrishikesha': 'Хришикеша',
    'Padmanabha': 'Падманабха',
    'Damodara': 'Дамодара',
    'Keshava': 'Кешава',
    'Narayana': 'Нараяна',
    'Madhava': 'Мадхава',
    'Govinda': 'Говинда',
  };

  String _masaName(String value) =>
      '${isRu ? (_masaRu[value] ?? value) : value} ${isRu ? 'маса' : 'masa'}';

  /// Mirrors js/app.js `festivalMatchRows`: why a rule-matched festival
  /// sits on this day, from the matcher's own decision ([trace.reason]).
  List<Widget> _festivalSection(
    BuildContext context,
    VCalendarColors colors,
    MobileEvent event,
    EventMatchTrace trace,
  ) {
    final widgets = <Widget>[
      const Divider(height: 24),
      Text(
        event.name,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
    ];
    String shortDay(String? iso) => iso == null ? '' : _dayLabel(iso);

    if (trace.reason == 'anchor') {
      final offset = trace.offsetDays;
      final n = offset.abs();
      final ruDays = n % 10 == 1 && n % 100 != 11
          ? 'день'
          : [2, 3, 4].contains(n % 10) && ![12, 13, 14].contains(n % 100)
          ? 'дня'
          : 'дней';
      final offsetText = offset == 0
          ? (isRu ? 'в тот же день' : 'on the same day')
          : '${offset > 0 ? '+' : '−'}$n ${isRu ? ruDays : (n == 1 ? 'day' : 'days')}';
      widgets.add(
        _row(
          colors,
          isRu ? 'Почему этот день' : 'Why this day',
          isRu
              ? 'Дата считается от события «${trace.anchorEventName ?? ''}» (${shortDay(trace.anchorDate)}): $offsetText.'
              : 'Dated from “${trace.anchorEventName ?? ''}” (${shortDay(trace.anchorDate)}): $offsetText.',
        ),
      );
      return widgets;
    }

    final target = trace.targetTithiNumber;
    final tithi = target != null ? _tithiNameByNumber(target) : event.tithi;
    final masaLabel = event.gaudiyaMasa != null
        ? _masaName(event.gaudiyaMasa!)
        : event.masa;
    final timing = event.timingRule == 'noon_based'
        ? (isRu ? 'в полдень' : 'at noon')
        : event.timingRule == 'midnight_based'
        ? (isRu ? 'в полночь' : 'at midnight')
        : (isRu ? 'на восходе' : 'at sunrise');
    widgets.add(
      _row(
        colors,
        isRu ? 'Правило даты' : 'Date rule',
        '$masaLabel · $tithi · $timing',
      ),
    );
    if (trace.tithiStart != null && trace.tithiEnd != null) {
      widgets.add(
        _row(
          colors,
          isRu ? 'Титхи правила' : 'Tithi of the rule',
          '$tithi: ${_dayTime(trace.tithiStart!)} → ${_dayTime(trace.tithiEnd!)}',
        ),
      );
    }
    if (trace.days.isNotEmpty) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 4),
          child: Text(
            isRu ? 'Титхи на восходах:' : 'Tithi at sunrise:',
            style: TextStyle(
              color: colors.mutedText,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      );
      for (final d in trace.days) {
        final isMatched = d.date == trace.matchedDate;
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 2),
            child: Text(
              '${_dayLabel(d.date)} ${const PanchangaFormatter().time(d.sunrise, timezone)} — ${_tithiName(d.tithi)} · ${_masaName(d.masa)}',
              style: isMatched
                  ? const TextStyle(fontWeight: FontWeight.w700)
                  : null,
            ),
          ),
        );
      }
    }

    final prev = trace.days.isNotEmpty ? trace.days.first : null;
    final next = trace.days.isNotEmpty ? trace.days.last : null;
    final ruleTimeTithi = trace.ruleTimeTithi != null
        ? _tithiName(trace.ruleTimeTithi!)
        : tithi;
    var conclusion = switch (trace.reason) {
      'sunrise' =>
        isRu
            ? 'На восходе этого дня стоит $tithi — праздник ставится на этот день.'
            : '$tithi stands at this day\'s sunrise, so the festival is observed today.',
      'vriddhi_first' =>
        isRu
            ? '$tithi стоит на двух восходах подряд (вриддхи) — праздник ставится на первый из них.'
            : '$tithi stands at two consecutive sunrises (vriddhi); the festival goes to the first of them.',
      'ksaya_next_day' =>
        isRu
            ? '$tithi не застаёт ни одного восхода (кшая): начинается после восхода ${shortDay(prev?.date)} и заканчивается до восхода этого дня. По правилу GCAL праздник переносится на следующий день — этот.'
            : '$tithi touches no sunrise (ksaya): it begins after the ${shortDay(prev?.date)} sunrise and ends before this day\'s sunrise. By the GCAL rule the festival moves to the following day — this one.',
      'ksaya_masa_boundary' =>
        isRu
            ? '$tithi не застаёт ни одного восхода (кшая). Обычно праздник переносится на следующий день, но ${shortDay(next?.date)} — уже ${next == null ? '' : _masaName(next.masa)}. Поэтому праздник остаётся на день, когда $tithi начинается, — как в календаре Шри Чайтанья Сарасват Матха.'
            : '$tithi touches no sunrise (ksaya). It would normally move to the next day, but ${shortDay(next?.date)} already belongs to ${next == null ? '' : _masaName(next.masa)}, so the festival stays on the day $tithi begins — as in the Sri Chaitanya Saraswat Math calendar.',
      'noon_based' =>
        isRu
            ? 'Правило по полудню: в 12:00 этого дня стоит $ruleTimeTithi.'
            : 'Noon rule: $ruleTimeTithi stands at 12:00 on this day.',
      'midnight_based' =>
        isRu
            ? 'Правило по полуночи: в 00:00 этого дня стоит $ruleTimeTithi.'
            : 'Midnight rule: $ruleTimeTithi stands at 00:00 on this day.',
      'special' =>
        isRu
            ? 'День выбран особой процедурой для этого праздника (учитывает кшаю, вриддхи и соседние дни), а не общей таблицей.'
            : 'This day is chosen by the festival\'s own procedure (accounting for ksaya, vriddhi and neighbouring days), not by the generic table.',
      _ => '',
    };
    if (trace.offsetDays != 0) {
      conclusion += isRu
          ? ' Затем праздник сдвигается на ${trace.offsetDays} дн. от дня совпадения (${shortDay(trace.matchedDate)}).'
          : ' It is then shifted by ${trace.offsetDays} day(s) from the matched day (${shortDay(trace.matchedDate)}).';
    }
    widgets.add(
      _row(colors, isRu ? 'Почему этот день' : 'Why this day', conclusion),
    );
    return widgets;
  }

  String _tithiName(TithiInfo tithi) =>
      const JyotishInfoService().tithiInfo(tithi, isRu: isRu).name;

  String _tithiNameByNumber(int number) => _tithiName(
    TithiInfo(number: number, name: '', paksha: '', shortName: '', angle: 0),
  );

  static const _weekdaysRu = ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'вс'];
  static const _weekdaysEn = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  String _formatDay(int year, int month, int day, {bool withYear = false}) {
    final weekday = DateTime.utc(year, month, day).weekday;
    final names = isRu ? _weekdaysRu : _weekdaysEn;
    final dd = day.toString().padLeft(2, '0');
    final mm = month.toString().padLeft(2, '0');
    return '${names[weekday - 1]} $dd.$mm${withYear ? '.$year' : ''}';
  }

  String _dayLabel(String isoDate, {bool withYear = false}) => _formatDay(
    int.parse(isoDate.substring(0, 4)),
    int.parse(isoDate.substring(5, 7)),
    int.parse(isoDate.substring(8, 10)),
    withYear: withYear,
  );

  String _localIsoDate(DateTime utc) {
    final local = tz.TZDateTime.from(utc, tz.getLocation(timezone));
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }

  String _dayTime(DateTime utc) {
    final local = tz.TZDateTime.from(utc, tz.getLocation(timezone));
    return '${_formatDay(local.year, local.month, local.day)} '
        '${const PanchangaFormatter().time(utc, timezone)}';
  }

  String _duration(Duration value) {
    final hours = value.inMinutes ~/ 60;
    final minutes = value.inMinutes % 60;
    return isRu ? '$hours ч $minutes мин' : '${hours}h ${minutes}m';
  }

  String _ekadashiReasonLabel(String classification) {
    const skip = {'', 'standard', 'suddha_ekadashi', 'normal_ekadashi'};
    if (skip.contains(classification)) return '';
    if (classification == 'suddha_after_dashami_sunrise') return '';
    if (classification == 'trisprsa_after_dashami_sunrise') {
      return _localizeClassification('trisprsa');
    }
    return _localizeClassification(classification);
  }

  String _localizeClassification(String value) {
    const en = {
      'viddha': 'viddha',
      'double_sunrise': 'two sunrises',
      'no_sunrise': 'no sunrise',
      'dashami_viddha_at_arunodaya': 'Dashami at arunodaya',
      'dashami_viddha_at_sunrise': 'Dashami at sunrise',
      'next_full_or_new_moon_is_vriddhi': 'next Pratipat/Amavasya is vriddhi',
      'vyanjuli_mahadvadashi': 'Vyanjuli Mahadvadashi',
      'paksavardhini_mahadvadashi': 'Paksavardhini Mahadvadashi',
      'dvadashi_suitable_for_ekadashi_fasting': 'Dvadashi fasting day',
      'unmilani': 'Unmilani Mahadvadashi',
      'trisprsa': 'Trisprsa Mahadvadashi',
      'unmilani_trisprsa': 'Unmilani Trisprsa Mahadvadashi',
      'trisprsa_after_dashami_viddha': 'shifted after Dashami at arunodaya',
      'suddha_after_dashami_viddha': 'shifted after Dashami at arunodaya',
      'trisprsa_after_dashami_sunrise':
          'shifted from previous day: Dashami at sunrise',
      'suddha_after_dashami_sunrise':
          'shifted from previous day: Dashami at sunrise',
      'nakshatra_mahadvadashi': 'nakshatra Mahadvadashi',
      'not_suitable_for_fast': 'not suitable for fast',
      'dashami_viddha_at_arunodaya ': 'Dashami at arunodaya',
      'tomorrow_is_unmilani': 'tomorrow is Unmilani',
      'ekadashi_has_no_sunrise': 'Ekadashi has no sunrise',
      'next_day_is_vyanjuli_mahadvadashi': 'tomorrow is Vyanjuli Mahadvadashi',
      'next_full_or_new_moon_is_vriddhi ': 'next Pratipat/Amavasya is vriddhi',
      'today_is_unmilani': 'today is Unmilani',
      'today_is_unmilani_trisprsa': 'today is Unmilani Trisprsa',
    };
    const ru = {
      'viddha': 'виддха',
      'double_sunrise': 'два восхода',
      'no_sunrise': 'без восхода',
      'dashami_viddha_at_arunodaya': 'Дашами на арунодае',
      'dashami_viddha_at_sunrise': 'Дашами на восходе',
      'next_full_or_new_moon_is_vriddhi':
          'следующая Пратипад/Амавасья - вриддхи',
      'vyanjuli_mahadvadashi': 'Вьянджули махадвадаши',
      'paksavardhini_mahadvadashi': 'Пакшавардхини махадвадаши',
      'dvadashi_suitable_for_ekadashi_fasting': 'пост на Двадаши',
      'unmilani': 'Унмилани махадвадаши',
      'trisprsa': 'Триспрша махадвадаши',
      'unmilani_trisprsa': 'Унмилани триспрша махадвадаши',
      'trisprsa_after_dashami_viddha': 'перенос: Дашами на арунодае',
      'suddha_after_dashami_viddha': 'перенос: Дашами на арунодае',
      'trisprsa_after_dashami_sunrise':
          'перенос с предыдущего дня: Дашами на восходе',
      'suddha_after_dashami_sunrise':
          'перенос с предыдущего дня: Дашами на восходе',
      'nakshatra_mahadvadashi': 'накшатра махадвадаши',
      'not_suitable_for_fast': 'не подходит для поста',
      'tomorrow_is_unmilani': 'завтра Унмилани',
      'ekadashi_has_no_sunrise': 'Экадаши без восхода',
      'next_day_is_vyanjuli_mahadvadashi': 'завтра Вьянджули махадвадаши',
      'today_is_unmilani': 'сегодня Унмилани',
      'today_is_unmilani_trisprsa': 'сегодня Унмилани Триспрша',
    };
    final map = isRu ? ru : en;
    return map[value] ?? value;
  }

  String _ekadashiExplanation({
    required String rule,
    String? candidateDate,
    String? fastDate,
  }) {
    final hasSpan =
        candidateDate != null && fastDate != null && candidateDate != fastDate;
    final spanRu = hasSpan ? ' ($candidateDate и $fastDate)' : '';
    final spanEn = hasSpan ? ' ($candidateDate and $fastDate)' : '';
    final en = <String, String>{
      'unmilani':
          'Ekadashi is present at two consecutive sunrises$spanEn; by the Unmilani rule the fast is observed on the second solar day.',
      'unmilani_trisprsa':
          'Ekadashi is present at two consecutive sunrises$spanEn, and the following Dvadashi/Trayodashi condition makes it Unmilani Trisprsa; the fast is observed on the second solar day.',
      'trisprsa':
          'Dvadashi is not available at the next sunrise in the normal way, so the fast follows the Trisprsa Mahadvadashi rule.',
      'trisprsa_after_dashami_viddha':
          'The previous Ekadashi candidate was Dashami-viddha at arunodaya; the fast shifts to the next suitable Trisprsa day.',
      'suddha_after_dashami_viddha':
          'The previous Ekadashi candidate was Dashami-viddha at arunodaya; the fast shifts to the next clean Ekadashi day.',
      'trisprsa_after_dashami_sunrise':
          'The previous solar day began with Dashami at sunrise and Ekadashi started later; the fast is observed on the next suitable Trisprsa day.',
      'suddha_after_dashami_sunrise':
          'The previous solar day began with Dashami at sunrise and Ekadashi started later; the fast is observed on the next clean Ekadashi day.',
      'vyanjuli_mahadvadashi':
          'Dvadashi extends across two sunrises, so the fast follows the Vyanjuli Mahadvadashi rule.',
      'paksavardhini_mahadvadashi':
          'The next Pratipat after Gaura paksha or Amavasya after Krishna paksha is vriddhi, so the fast follows the Paksavardhini Mahadvadashi rule.',
      'dvadashi_suitable_for_ekadashi_fasting':
          'Ekadashi was affected by Dashami at arunodaya; the suitable fasting day is Dvadashi.',
      'no_sunrise':
          'Ekadashi does not touch sunrise on a solar day, so the fast shifts to the next suitable day.',
    };
    final ru = <String, String>{
      'unmilani':
          'Экадаши присутствует на двух восходах подряд$spanRu; по правилу Унмилани пост соблюдается во второй солнечный день.',
      'unmilani_trisprsa':
          'Экадаши присутствует на двух восходах подряд$spanRu, а следующее условие Двадаши/Трайодаши делает случай Унмилани Триспрша; пост соблюдается во второй солнечный день.',
      'trisprsa':
          'Двадаши не доступна на следующем восходе обычным образом, поэтому пост определяется по правилу Триспрша Махадвадаши.',
      'trisprsa_after_dashami_viddha':
          'Предыдущий кандидат Экадаши был Дашами-виддха на арунодае; пост переносится на следующий подходящий день Триспрша.',
      'suddha_after_dashami_viddha':
          'Предыдущий кандидат Экадаши был Дашами-виддха на арунодае; пост переносится на следующий чистый день Экадаши.',
      'trisprsa_after_dashami_sunrise':
          'Предыдущий солнечный день начался с Дашами на восходе, а Экадаши началась позже; пост соблюдается в следующий подходящий день Триспрша.',
      'suddha_after_dashami_sunrise':
          'Предыдущий солнечный день начался с Дашами на восходе, а Экадаши началась позже; пост соблюдается в следующий чистый день Экадаши.',
      'vyanjuli_mahadvadashi':
          'Двадаши растянулась на два восхода подряд, поэтому пост определяется по правилу Вьянджули Махадвадаши.',
      'paksavardhini_mahadvadashi':
          'Следующая Пратипад после Гаура-пакши или Амавасья после Кришна-пакши является вриддхи, поэтому пост определяется по правилу Пакшавардхини Махадвадаши.',
      'dvadashi_suitable_for_ekadashi_fasting':
          'Экадаши была затронута Дашами на арунодае; подходящим днём поста становится Двадаши.',
      'no_sunrise':
          'Экадаши не попала на восход ни одного солнечного дня, поэтому пост переносится на следующий подходящий день.',
    };
    final map = isRu ? ru : en;
    return map[rule] ?? '';
  }
}

class _EventTile extends StatefulWidget {
  const _EventTile({required this.event, this.paranaWindow});

  final MobileEvent event;
  final _ParanaWindowLabel? paranaWindow;

  @override
  State<_EventTile> createState() => _EventTileState();
}

class _EventTileState extends State<_EventTile> {
  bool _expanded = false;

  MobileEvent get event => widget.event;
  _ParanaWindowLabel? get paranaWindow => widget.paranaWindow;

  @override
  Widget build(BuildContext context) {
    final description = _cleanDescription(
      event.fullDescription ?? event.shortDescription,
    );
    final colors = Theme.of(context).extension<VCalendarColors>()!;
    final eventStyle = _eventStyle(context, colors);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: eventStyle.background,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            color: eventStyle.border,
            width: eventStyle.tone == 'ekadashi' ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        event.name,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: eventStyle.foreground,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      _expanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      color: eventStyle.foreground.withValues(
                        alpha: _expanded ? 0.74 : 0.64,
                      ),
                    ),
                  ],
                ),
                if (paranaWindow != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    paranaWindow!.summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: eventStyle.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                // Same description text either way, just two pre-laid-out
                // states cross-fading - AnimatedSize around a single Text
                // whose maxLines jumps discretely (3 <-> unbounded) doesn't
                // animate the text's own relayout, only the box around it,
                // so the two visibly fall out of sync as a flicker/jump.
                if (description != null) ...[
                  const SizedBox(height: 4),
                  AnimatedCrossFade(
                    duration: const Duration(milliseconds: 160),
                    alignment: Alignment.topLeft,
                    crossFadeState: _expanded
                        ? CrossFadeState.showSecond
                        : CrossFadeState.showFirst,
                    firstChild: Text(
                      description,
                      maxLines: 3,
                      overflow: TextOverflow.fade,
                      softWrap: true,
                      style: TextStyle(
                        color: eventStyle.foreground.withValues(alpha: 0.78),
                      ),
                    ),
                    secondChild: Text(
                      description,
                      style: TextStyle(
                        color: eventStyle.foreground.withValues(alpha: 0.78),
                      ),
                    ),
                  ),
                ],
                if (_expanded && paranaWindow != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    paranaWindow!.formulaTitle,
                    style: TextStyle(
                      color: eventStyle.foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final line in paranaWindow!.formulaLines)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        line,
                        style: TextStyle(
                          color: eventStyle.foreground.withValues(alpha: 0.86),
                          fontWeight: FontWeight.w500,
                          height: 1.25,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Background/text always follow the active app theme (day/night/sepia) -
  // only the border keeps the event-category color, matching the calendar
  // grid's dots. Per-tone background/foreground from _eventVisualStyleForTone
  // is designed for small color chips, not a full-size readable text card,
  // and could land on low-contrast pairs (e.g. reddish text on a reddish
  // festival background) depending on theme.
  _EventVisualStyle _eventStyle(BuildContext context, VCalendarColors colors) {
    final theme = Theme.of(context);
    final toneStyle = _eventVisualStyleForTone(
      _webEventTone(event) ?? 'festival',
      isDark: theme.brightness == Brightness.dark,
      isSepia: theme.scaffoldBackgroundColor == const Color(0xFFF7EFDF),
      surface: theme.colorScheme.surface,
      primary: theme.colorScheme.primary,
      mutedText: colors.mutedText,
    );
    return _EventVisualStyle(
      tone: toneStyle.tone,
      background: theme.colorScheme.surface,
      foreground: theme.colorScheme.onSurface,
      border: toneStyle.border,
    );
  }

  String? _cleanDescription(String? value) {
    final text = value?.trim();
    if (text == null || text.isEmpty) return null;
    return text
        .replaceAllMapped(
          RegExp(r'\[([^\]]+)\]\([^)]+\)'),
          (match) => match.group(1) ?? '',
        )
        .replaceAll('**', '')
        .replaceAll('__', '')
        .trim();
  }
}

class _ParanaWindowLabel {
  const _ParanaWindowLabel({
    required this.summary,
    required this.formulaTitle,
    required this.formulaLines,
  });

  final String summary;
  final String formulaTitle;
  final List<String> formulaLines;
}

_ParanaWindowLabel _formatParanaWindow({
  required ParanaResult parana,
  required PanchangaDay dvadashiDay,
  required String timezone,
  required bool isRu,
}) {
  final formatter = const PanchangaFormatter();
  final start = formatter.time(parana.start!, timezone);
  final preferredEnd = parana.preferredEnd;
  final preferred = preferredEnd != null
      ? formatter.time(preferredEnd, timezone)
      : (isRu ? 'недоступно' : 'not available');
  final oneFifthEndValue = parana.oneFifthEnd;
  final oneFifthEnd = oneFifthEndValue != null
      ? formatter.time(oneFifthEndValue, timezone)
      : '-';
  final oneThirdValue = parana.pratahEnd;
  final oneThird = oneThirdValue != null
      ? formatter.time(oneThirdValue, timezone)
      : '-';
  final tithiEndValue = parana.dvadashiEnd;
  final tithiEnd = tithiEndValue != null
      ? formatter.time(tithiEndValue, timezone)
      : '-';
  final sunrise = formatter.time(dvadashiDay.sunrise, timezone);

  final isTrisprsa =
      parana.fastDayType == 'trisprsa' ||
      parana.fastDayType == 'unmilani_trisprsa';
  final formula = isTrisprsa
      ? (isRu ? 'Окончание = 1/3 дня' : 'End = 1/3 of daylight')
      : (isRu
            ? 'Окончание = min(конец титхи, 1/3 дня)'
            : 'End = min(tithi end, 1/3 of daylight)');

  return _ParanaWindowLabel(
    summary: isRu ? 'с $start по $preferred' : '$start to $preferred',
    formulaTitle: isRu ? 'Окно парана' : 'Parana window',
    formulaLines: preferredEnd == null
        ? [
            isRu
                ? 'Предпочтительное окно недоступно'
                : 'Preferred window unavailable',
          ]
        : [
            isRu ? 'Восход: $sunrise' : 'Sunrise: $sunrise',
            isRu ? 'Окончание титхи: $tithiEnd' : 'Tithi end: $tithiEnd',
            '1/3: $oneThird',
            '1/5: $oneFifthEnd',
            isRu ? 'Формула: $formula' : 'Formula: $formula',
          ],
  );
}

class _EventVisualStyle {
  const _EventVisualStyle({
    required this.tone,
    required this.background,
    required this.foreground,
    required this.border,
  });

  final String tone;
  final Color background;
  final Color foreground;
  final Color border;
}

class _SeedSummaryCard extends StatelessWidget {
  const _SeedSummaryCard({required this.summary, required this.isRu});

  final MobileSeedSummary summary;
  final bool isRu;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isRu ? 'Офлайн-база готова' : 'Offline database is ready',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontSize: 19,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _Metric(
                  label: isRu ? 'События' : 'Events',
                  value: summary.eventCount.toString(),
                ),
                _Metric(
                  label: isRu ? 'Локации' : 'Locations',
                  value: summary.locationCount.toString(),
                ),
                _Metric(
                  label: isRu ? 'Экадаши' : 'Ekadashi',
                  value: summary.ekadashiCount.toString(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 2),
            Text(
              value,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onRetry});

  final String error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Не удалось открыть офлайн-базу',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Повторить')),
          ],
        ),
      ),
    );
  }
}

class _HomeState {
  const _HomeState({
    required this.summary,
    required this.locations,
    required this.events,
    required this.languages,
    required this.glossary,
  });

  final MobileSeedSummary summary;
  final List<CalendarLocation> locations;
  final List<MobileEvent> events;
  final List<String> languages;
  final List<GlossaryTerm> glossary;
}

class _EventFilterDefinition {
  const _EventFilterDefinition({
    required this.id,
    required this.ruLabel,
    required this.enLabel,
  });

  final String id;
  final String ruLabel;
  final String enLabel;

  String label({required bool isRu}) => isRu ? ruLabel : enLabel;
}
