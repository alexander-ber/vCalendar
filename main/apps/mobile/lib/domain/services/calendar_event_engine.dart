import '../models/calendar_location.dart';
import '../models/ekadashi_trace.dart';
import '../models/event_match_trace.dart';
import '../models/mobile_event.dart';
import '../models/panchanga_day.dart';
import '../rules/fact_functions.dart';
import 'ekadashi_classifier.dart';
import 'event_matcher.dart';
import 'generated_calendar_events.dart';
import 'panchanga_calculator.dart';
import 'parana_engine.dart';

/// Assembles the final per-day event list mobile should display, mirroring
/// js/calendar-engine.js's `attachEvents` orchestration: Ekadashi fast/
/// no-fast/parana entries, generic rule-matched events (including the
/// `observance_offset_days` shift), `anchor_event_id`-dependent events, and
/// the Purushottama/Bhishma Panchaka generated notices.
///
/// NOT yet ported: Sankranti + dependent notices (Ganga Sagara Mela, Tulasi
/// Jala Dan) - these need a precise sankranti-crossing-moment bisection
/// that `PanchangaCalculator` doesn't expose yet (it only exposes a
/// sankranti *count*, not the crossing instants). See
/// generated_calendar_events.dart for the text-generation half, already
/// prepared for when that's built.
class CalendarEventEngine {
  CalendarEventEngine(
    Map<String, dynamic> engineRules, {
    required PanchangaCalculator calculator,
  }) : _classifier = EkadashiClassifier(engineRules, calculator: calculator),
       _matcher = EventMatcher(calculator: calculator),
       _generated = const GeneratedCalendarEvents(),
       _parana = ParanaEngine(engineRules),
       _calculator = calculator,
       _search = TithiBoundarySearch(calculator);

  final TithiBoundarySearch _search;
  final EkadashiClassifier _classifier;
  final EventMatcher _matcher;
  final GeneratedCalendarEvents _generated;
  final ParanaEngine _parana;
  final PanchangaCalculator _calculator;

  /// Event ids that fast like Ekadashi (all-day fast, next-day parana using
  /// the identical sunrise-to-min(next-tithi-end, 1/3-daylight) formula) but
  /// are matched as an ordinary rule event rather than through the Ekadashi
  /// classifier - currently only Sri Krishna Janmashtami. The fast day is
  /// whichever day [EventMatcher.matchEventsForDay] actually placed that
  /// event id on (already handles the double-Ashtami tie-break, ksaya
  /// shift, etc.), so this only reads the matched result, it doesn't
  /// re-derive the match. Mirrors js/calendar-engine.js's
  /// `SINGLE_DAY_FAST_EVENT_IDS`/`addSingleDayFastParanaEvents`.
  static const _singleDayFastEventIds = {'janmashtami'};

  /// [days] should include padding before/after the dates you actually need
  /// results for (Ekadashi/event matching read D-1/D+1 neighbors, and
  /// shifted/anchored events can land outside the requested range's edges
  /// if padding is too thin) - mirrors js/calendar-engine.js's own
  /// generateCalendarRange padding (10 days each side).
  Map<String, List<MobileEvent>> attachEvents({
    required List<PanchangaDay> days,
    required CalendarLocation location,
    required List<MobileEvent> eventRules,
    required bool isRu,
  }) {
    final ekadashi = _classifier.classifyRange(days, location);
    final byDate = <String, List<MobileEvent>>{};
    final shiftedByDate = <String, List<MobileEvent>>{};
    final singleDayFastParanaByDate = <String, List<MobileEvent>>{};
    // The `ekadashi` category rows exist for name/content lookup only
    // (mirrors js/ekadashi-data.js EKADASHI_DB, which js/ekadashi-engine.js
    // reads separately from js/events-data.js's EVENTS) - they must never
    // reach EventMatcher.matchEventsForDay, which web only ever calls with
    // EVENTS, not EKADASHI_DB.
    final ekadashiRecords = eventRules
        .where((e) => e.category == 'ekadashi')
        .toList(growable: false);
    final genericEventRules = eventRules
        .where((e) => e.category != 'ekadashi')
        .toList(growable: false);

    for (var i = 0; i < days.length; i += 1) {
      final day = days[i];
      final key = _dateKey(day.date);
      final nextDay = i + 1 < days.length ? days[i + 1] : null;
      final previousDay = i > 0 ? days[i - 1] : null;

      final matched = _matcher
          .matchEventsWithReasonsForDay(
            day: day,
            events: genericEventRules,
            timezone: location.timezone,
            nextDay: nextDay,
            previousDay: previousDay,
            ekadashiFastsByDate: ekadashi.fastsByFastDate,
          )
          .map(
            (m) => m.event.withMatchTrace(
              _matchTrace(
                m.event,
                m.reason,
                day,
                previousDay,
                nextDay,
                location.timezone,
              ),
            ),
          )
          .toList(growable: false);

      // Mirrors js/calendar-engine.js:410-428 `attachEvents`'s per-day
      // shift: a matched event with observance_offset_days != 0 moves to
      // a different day instead of showing where it matched.
      final currentGenerated = <MobileEvent>[];
      for (final event in matched) {
        final offset = event.observanceOffsetDays;
        if (offset == 0) {
          currentGenerated.add(event);
          continue;
        }
        final targetIndex = i + offset;
        if (targetIndex < 0 || targetIndex >= days.length) continue;
        final targetKey = _dateKey(days[targetIndex].date);
        shiftedByDate.putIfAbsent(targetKey, () => []).add(event);
      }

      // Single-day fasts (Janmashtami) that aren't Ekadashi but get the
      // same next-day parana treatment - scheduled onto nextDay the same
      // way observance_offset_days shifts are (this loop reaches nextDay's
      // own iteration later, since offset is always +1 here).
      if (nextDay != null) {
        for (final event in matched) {
          if (!_singleDayFastEventIds.contains(event.id)) continue;
          final fastTithiNumber = day.tithiAtSunrise.number;
          final paranaTithiNumber = (fastTithiNumber % 30) + 1;
          final parana = _parana.computeSimple(
            fastDate: day.date,
            paranaTithiNumber: paranaTithiNumber,
            location: location,
            calculator: _calculator,
          );
          if (parana.start == null) continue;
          final targetKey = _dateKey(nextDay.date);
          singleDayFastParanaByDate
              .putIfAbsent(targetKey, () => [])
              .add(_singleDayFastParanaEvent(event, day, isRu));
        }
      }

      final vrataEvents = _vrataEventsForDay(
        key: key,
        ekadashi: ekadashi,
        ekadashiRecords: ekadashiRecords,
        days: days,
        isRu: isRu,
      );

      byDate[key] = [
        ...vrataEvents,
        ...currentGenerated,
        ...(shiftedByDate[key] ?? const []),
        ...(singleDayFastParanaByDate[key] ?? const []),
      ];
    }

    _addAnchorDependentEvents(days, byDate, genericEventRules);
    _addBoundaryAndBhishmaEvents(days, byDate, isRu);

    return byDate;
  }

  // ---- Ekadashi fast / no-fast / parana entries ----

  List<MobileEvent> _vrataEventsForDay({
    required String key,
    required EkadashiRangeResult ekadashi,
    required List<MobileEvent> ekadashiRecords,
    required List<PanchangaDay> days,
    required bool isRu,
  }) {
    final events = <MobileEvent>[];

    final fast = ekadashi.fastsByFastDate[key];
    if (fast != null) {
      final trace = _ekadashiTrace(
        days: days,
        targetNumber: fast.targetNumber,
        candidateDate: fast.candidateDate,
        lastDate: _dateKey(fast.parana.date),
      );
      events.add(_ekadashiFastEvent(fast, ekadashiRecords, isRu, trace));
    }

    final notice = ekadashi.noFastByCandidateDate[key];
    if (notice != null) {
      final trace = _ekadashiTrace(
        days: days,
        targetNumber: notice.targetNumber,
        candidateDate: notice.candidateDate,
        lastDate: null,
      );
      events.add(_ekadashiNoFastEvent(notice, isRu, trace));
    }

    // Parana entry is shown on fast_date + 1 - find any fast whose parana
    // date matches this day (mirrors js/ekadashi-engine.js `paranaEventForDate`
    // / `scheduleEkadashi`'s addDaysToLocalDate(fast_date, 1)).
    for (final candidateFast in ekadashi.fastsByFastDate.values) {
      if (_dateKey(candidateFast.parana.date) == key) {
        events.add(_paranaDisplayEvent(candidateFast, ekadashiRecords, isRu));
      }
    }

    return events;
  }

  MobileEvent _ekadashiFastEvent(
    EkadashiFast fast,
    List<MobileEvent> ekadashiRecords,
    bool isRu,
    EkadashiTrace? trace,
  ) {
    final record = _resolveEkadashiRecord(fast, ekadashiRecords);
    return MobileEvent(
      id: 'ekadashi_${fast.fastDate}',
      category: 'ekadashi',
      eventType: 'ekadashi',
      masa: fast.masaName,
      masaType: fast.masaType,
      paksha: fast.paksha,
      tithi: 'Ekadashi',
      naksatra: null,
      timingRule: null,
      gaudiyaMasa: null,
      anchorEventId: null,
      observanceOffsetDays: 0,
      disabled: false,
      allowInAdhika: true,
      priority: 10,
      name: record?.name ?? '${fast.paksha} Ekadashi',
      shortDescription: record?.shortDescription,
      fullDescription: record?.fullDescription,
      classification: fast.classification,
      fastDayType: fast.fastDayType,
      candidateDate: fast.candidateDate,
      candidateNoFastReason: fast.candidateNoFastReason,
      paranaType: fast.paranaType,
      paranaStart: fast.parana.start,
      paranaPreferredEnd: fast.parana.preferredEnd,
      paranaOneFifthEnd: fast.parana.oneFifthEnd,
      paranaHariVasaraEnd: fast.parana.hariVasaraEnd,
      paranaDvadashiEnd: fast.parana.dvadashiEnd,
      paranaPratahEnd: fast.parana.pratahEnd,
      paranaDvadashiStart: fast.parana.dvadashiStart,
      ekadashiTrace: trace,
    );
  }

  /// Gathers the tithi intervals and per-day arunodaya/sunrise tithis an
  /// Ekadashi decision was made from. [lastDate] null = stop at the first
  /// sunrise after Ekadashi ended (no-fast notices have no parana day).
  EkadashiTrace? _ekadashiTrace({
    required List<PanchangaDay> days,
    required int targetNumber,
    required String candidateDate,
    required String? lastDate,
  }) {
    final candidateIndex = days.indexWhere(
      (d) => _dateKey(d.date) == candidateDate,
    );
    if (candidateIndex < 0) return null;
    final dvadashiNumber = targetNumber + 1;
    // Ekadashi lasts < 27h, so 36h before the candidate sunrise is always
    // before this Ekadashi began and well after the previous one.
    final ekadashiStart = _search.tithiStartAfter(
      days[candidateIndex].sunrise.subtract(const Duration(hours: 36)),
      targetNumber,
      maxHours: 96,
    );
    final ekadashiEnd = ekadashiStart == null
        ? null
        : _search.tithiEndAfter(ekadashiStart, targetNumber);
    final dvadashiStart = ekadashiStart == null
        ? null
        : _search.tithiStartAfter(ekadashiStart, dvadashiNumber, maxHours: 72);
    final dvadashiEnd = dvadashiStart == null
        ? null
        : _search.tithiEndAfter(dvadashiStart, dvadashiNumber);

    var firstIndex = candidateIndex;
    if (ekadashiStart != null) {
      while (firstIndex > 0 &&
          days[firstIndex].sunrise.isAfter(ekadashiStart)) {
        firstIndex -= 1;
      }
    }
    var lastIndex = candidateIndex;
    if (lastDate != null) {
      final index = days.indexWhere((d) => _dateKey(d.date) == lastDate);
      if (index > lastIndex) lastIndex = index;
    }
    final traceEnd = lastDate != null ? dvadashiEnd : ekadashiEnd;
    if (traceEnd != null) {
      while (lastIndex + 1 < days.length &&
          !days[lastIndex].sunrise.isAfter(traceEnd)) {
        lastIndex += 1;
      }
    }

    return EkadashiTrace(
      targetNumber: targetNumber,
      ekadashiStart: ekadashiStart,
      ekadashiEnd: ekadashiEnd,
      dvadashiStart: dvadashiStart,
      dvadashiEnd: dvadashiEnd,
      days: [
        for (var i = firstIndex; i <= lastIndex; i += 1)
          EkadashiTraceDay(
            date: _dateKey(days[i].date),
            arunodaya: days[i].arunodaya,
            sunrise: days[i].sunrise,
            tithiAtArunodaya: _calculator.tithiInfo(days[i].arunodaya),
            tithiAtSunrise: days[i].tithiAtSunrise,
          ),
      ],
    );
  }

  MobileEvent _ekadashiNoFastEvent(
    EkadashiNoFast notice,
    bool isRu,
    EkadashiTrace? trace,
  ) {
    final paksha = notice.targetNumber == 11 ? 'Gaura' : 'Krishna';
    final label = isRu
        ? (paksha == 'Gaura' ? 'Гаура Экадаши' : 'Кришна Экадаши')
        : '$paksha Ekadashi';
    return MobileEvent(
      id: 'ekadashi_no_fast_${notice.candidateDate}_${notice.reason}',
      category: 'vrata',
      eventType: 'ekadashi_notice',
      masa: '',
      masaType: null,
      paksha: paksha,
      tithi: 'Ekadashi',
      naksatra: null,
      timingRule: null,
      gaudiyaMasa: null,
      anchorEventId: null,
      observanceOffsetDays: 0,
      disabled: false,
      allowInAdhika: true,
      priority: 10,
      name: isRu ? '$label — без поста' : '$label - no fast',
      shortDescription: null,
      fullDescription: null,
      classification: notice.reason,
      candidateDate: notice.candidateDate,
      ekadashiTrace: trace,
    );
  }

  MobileEvent _paranaDisplayEvent(
    EkadashiFast fast,
    List<MobileEvent> ekadashiRecords,
    bool isRu,
  ) {
    final record = _resolveEkadashiRecord(fast, ekadashiRecords);
    final name = record?.name ?? '${fast.paksha} Ekadashi';
    return MobileEvent(
      id: 'parana_ekadashi_${fast.fastDate}',
      category: 'vrata',
      eventType: 'parana',
      masa: '',
      masaType: null,
      paksha: fast.paksha,
      tithi: 'Dvadashi',
      naksatra: null,
      timingRule: null,
      gaudiyaMasa: null,
      anchorEventId: null,
      observanceOffsetDays: 0,
      disabled: false,
      allowInAdhika: true,
      priority: 10,
      name: isRu ? 'Паран для $name' : 'Parana for $name',
      shortDescription: null,
      fullDescription: null,
    );
  }

  // ---- single-day fast parana entries (Janmashtami) ----

  MobileEvent _singleDayFastParanaEvent(
    MobileEvent fastEvent,
    PanchangaDay fastDay,
    bool isRu,
  ) {
    return MobileEvent(
      id: 'parana_${fastEvent.id}_${_dateKey(fastDay.date)}',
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
    );
  }

  /// Mirrors js/ekadashi-engine.js:40-58 `ekadashiRecord`: this is a
  /// masa+paksha field MATCH against the `ekadashi` rule table, not an id
  /// lookup - `data/ekadashi.json`'s ids (e.g. `utpanna`) don't encode
  /// masa/paksha at all.
  MobileEvent? _resolveEkadashiRecord(
    EkadashiFast fast,
    List<MobileEvent> ekadashiRecords,
  ) {
    if (fast.masaType == 'adhika') {
      for (final record in ekadashiRecords) {
        if (record.masaType == 'adhika' && record.paksha == fast.paksha) {
          return record;
        }
      }
      return null;
    }
    final resolverMasa = EkadashiClassifier.resolverMasaName(
      fast.masaName,
      fast.paksha,
    );
    for (final record in ekadashiRecords) {
      if (record.masaType == 'normal' &&
          record.masa == resolverMasa &&
          record.paksha == fast.paksha) {
        return record;
      }
    }
    return null;
  }

  // ---- calculation-details trace for rule-matched events ----

  /// Mirrors js/calendar-engine.js `withMatchTrace`: display-only data
  /// explaining why [event] sits on [day]; [reason] is the matcher's own.
  EventMatchTrace _matchTrace(
    MobileEvent event,
    String reason,
    PanchangaDay day,
    PanchangaDay? previousDay,
    PanchangaDay? nextDay,
    String timezone,
  ) {
    final target = _matcher.targetTithiNumber(event);
    DateTime? start;
    DateTime? end;
    if (target != null) {
      DateTime? reference = day.tithiAtSunrise.number == target
          ? day.sunrise
          : null;
      reference ??= _search
          .tithiIntervalBetween(
            (previousDay ?? day).sunrise,
            (nextDay ?? day).sunrise,
            target,
          )
          ?.start;
      if (reference != null) {
        start = _search.tithiStartBefore(reference, target, maxHours: 48);
        end = _search.tithiEndAfter(reference, target, maxHours: 48);
      }
    }
    final ruleTime = reason == 'noon_based' || reason == 'midnight_based'
        ? _matcher.tithiAtRuleTime(day, event, timezone)
        : null;
    return EventMatchTrace(
      reason: reason,
      matchedDate: _dateKey(day.date),
      offsetDays: event.observanceOffsetDays,
      targetTithiNumber: target,
      tithiStart: start,
      tithiEnd: end,
      ruleTimeTithi: ruleTime,
      days: [
        for (final d in [previousDay, day, nextDay])
          if (d != null)
            EventMatchTraceDay(
              date: _dateKey(d.date),
              sunrise: d.sunrise,
              tithi: d.tithiAtSunrise,
              masa: d.normalMasaName,
            ),
      ],
    );
  }

  // ---- anchor-dependent events (js/calendar-engine.js:321-344) ----

  void _addAnchorDependentEvents(
    List<PanchangaDay> days,
    Map<String, List<MobileEvent>> byDate,
    List<MobileEvent> eventRules,
  ) {
    final dependents = eventRules
        .where((e) => !e.disabled && e.anchorEventId != null)
        .toList(growable: false);
    if (dependents.isEmpty) return;
    final dayKeys = days.map((d) => _dateKey(d.date)).toList(growable: false);
    final keyIndex = {for (var i = 0; i < dayKeys.length; i++) dayKeys[i]: i};

    for (var i = 0; i < days.length; i += 1) {
      final anchorKey = dayKeys[i];
      final anchorEvents = byDate[anchorKey] ?? const [];
      for (final anchorEvent in anchorEvents) {
        for (final dependent in dependents) {
          if (dependent.anchorEventId != anchorEvent.id) continue;
          final targetIndex =
              keyIndex[anchorKey]! + dependent.observanceOffsetDays;
          if (targetIndex < 0 || targetIndex >= days.length) continue;
          final targetKey = dayKeys[targetIndex];
          final list = byDate.putIfAbsent(targetKey, () => []);
          if (list.any((e) => e.id == dependent.id)) continue;
          list.add(
            dependent.withMatchTrace(
              EventMatchTrace(
                reason: 'anchor',
                offsetDays: dependent.observanceOffsetDays,
                anchorDate: anchorKey,
                anchorEventName: anchorEvent.name,
              ),
            ),
          );
        }
      }
    }
  }

  // ---- Purushottama boundary + Bhishma Panchaka ----

  static const _bhishmaPanchakaBeginId = 'hkzp_541_бхишма_панчака';

  bool _hasBhishmaPanchakaEvent(List<MobileEvent> list) {
    return list.any(
      (e) => RegExp(
        'bhishma|bkhishma|бхишма',
        caseSensitive: false,
      ).hasMatch('${e.id} ${e.name}'),
    );
  }

  /// The "Beginning of Bhishma Panchaka" record (id hkzp_541_бхишма_панчака)
  /// is matched independently by the generic event-matcher, which doesn't
  /// know about the Ekadashi fast-date shift (or Unmilani/Vyanjuli-style
  /// double-sunrise deferrals) either - so it can land a day before or
  /// after the real fast day. Relocate it onto the correct fast day.
  /// Mirrors js/calendar-engine.js's relocateBhishmaPanchakaBeginEvent.
  void _relocateBhishmaPanchakaBeginEvent(
    List<PanchangaDay> days,
    Map<String, List<MobileEvent>> byDate,
    int fastDayIndex,
  ) {
    final fastKey = _dateKey(days[fastDayIndex].date);
    final fastList = byDate.putIfAbsent(fastKey, () => []);
    if (fastList.any((e) => e.id == _bhishmaPanchakaBeginId)) return;
    for (var offset = -1; offset < 5; offset += 1) {
      if (offset == 0) continue;
      final index = fastDayIndex + offset;
      if (index < 0 || index >= days.length) continue;
      final key = _dateKey(days[index].date);
      final list = byDate[key];
      if (list == null) continue;
      final eventIndex = list.indexWhere(
        (e) => e.id == _bhishmaPanchakaBeginId,
      );
      if (eventIndex == -1) continue;
      final event = list.removeAt(eventIndex);
      fastList.add(event);
      return;
    }
  }

  void _addBoundaryAndBhishmaEvents(
    List<PanchangaDay> days,
    Map<String, List<MobileEvent>> byDate,
    bool isRu,
  ) {
    for (var i = 0; i < days.length; i += 1) {
      final day = days[i];
      final key = _dateKey(day.date);
      final previousDay = i > 0 ? days[i - 1] : null;
      final nextDay = i + 1 < days.length ? days[i + 1] : null;
      final list = byDate.putIfAbsent(key, () => []);

      for (final event in _generated.boundaryEventsFor(
        day: day,
        previousDay: previousDay,
        nextDay: nextDay,
        isRu: isRu,
      )) {
        if (!list.any((e) => e.id == event.id)) list.add(event);
      }

      if (!_generated.isBhishmaPanchakaFastDay(day, list)) continue;
      _relocateBhishmaPanchakaBeginEvent(days, byDate, i);
      // Only the start (offset 0) and end (offset 4) days get an event
      // card; days 2-4 of the five-day span are covered by the period
      // notice banner, not by a separate event on every single day.
      for (final offset in [0, 4]) {
        final index = i + offset;
        if (index >= days.length) continue;
        final dayKey = _dateKey(days[index].date);
        final dayList = byDate.putIfAbsent(dayKey, () => []);
        if (!_hasBhishmaPanchakaEvent(dayList)) {
          dayList.add(
            _generated.bhishmaPanchakaActiveEvent(day: days[index], isRu: isRu),
          );
        }
      }
    }
  }

  /// Looks up the [EkadashiFast] whose Parana falls on [paranaDate] within
  /// [days] (should include enough padding before [paranaDate] to cover a
  /// full lunar month, since Ekadashi classification is a range scan, not
  /// a single-day computation). Used by UI that wants the raw window
  /// (start/preferred_end/diagnostics) rather than the pre-formatted
  /// display string already in the day's event list.
  EkadashiFast? findFastByParanaDate({
    required List<PanchangaDay> days,
    required CalendarLocation location,
    required DateTime paranaDate,
  }) {
    final result = _classifier.classifyRange(days, location);
    final key = _dateKey(paranaDate);
    for (final fast in result.fastsByFastDate.values) {
      if (_dateKey(fast.parana.date) == key) return fast;
    }
    return null;
  }

  /// Looks up the raw [ParanaResult] for the single-day-fast (Janmashtami)
  /// parana that falls on [paranaDate] within [days]. Mirrors
  /// [findFastByParanaDate] above, but for the Janmashtami-style fast,
  /// which isn't tracked by [EkadashiClassifier] - so this re-runs
  /// [EventMatcher.matchEventsForDay] instead of reading a classifier
  /// result.
  ParanaResult? findSingleDayFastParanaByDate({
    required List<PanchangaDay> days,
    required CalendarLocation location,
    required List<MobileEvent> eventRules,
    required DateTime paranaDate,
  }) {
    final ekadashi = _classifier.classifyRange(days, location);
    final genericEventRules = eventRules
        .where((e) => e.category != 'ekadashi')
        .toList(growable: false);
    final targetKey = _dateKey(paranaDate);

    for (var i = 0; i < days.length - 1; i += 1) {
      final day = days[i];
      final nextDay = days[i + 1];
      if (_dateKey(nextDay.date) != targetKey) continue;
      final previousDay = i > 0 ? days[i - 1] : null;
      final matched = _matcher.matchEventsForDay(
        day: day,
        events: genericEventRules,
        timezone: location.timezone,
        nextDay: nextDay,
        previousDay: previousDay,
        ekadashiFastsByDate: ekadashi.fastsByFastDate,
      );
      final hasSingleDayFast = matched.any(
        (event) => _singleDayFastEventIds.contains(event.id),
      );
      if (!hasSingleDayFast) continue;
      final fastTithiNumber = day.tithiAtSunrise.number;
      final paranaTithiNumber = (fastTithiNumber % 30) + 1;
      return _parana.computeSimple(
        fastDate: day.date,
        paranaTithiNumber: paranaTithiNumber,
        location: location,
        calculator: _calculator,
      );
    }
    return null;
  }

  String _dateKey(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}
