import 'panchanga_day.dart';

/// One neighbouring sunrise looked at when placing a festival.
class EventMatchTraceDay {
  const EventMatchTraceDay({
    required this.date,
    required this.sunrise,
    required this.tithi,
    required this.masa,
  });

  /// yyyy-MM-dd.
  final String date;
  final DateTime sunrise;
  final TithiInfo tithi;

  /// Gaudiya display masa name (e.g. "Madhava").
  final String masa;
}

/// Why a rule-matched (non-Ekadashi) event sits on its day - mirrors the
/// `match` object js/calendar-engine.js attaches. [reason] comes straight
/// from [EventMatcher.matchReason], the same decision that placed the event.
class EventMatchTrace {
  const EventMatchTrace({
    required this.reason,
    this.matchedDate,
    this.offsetDays = 0,
    this.targetTithiNumber,
    this.tithiStart,
    this.tithiEnd,
    this.ruleTimeTithi,
    this.days = const [],
    this.anchorDate,
    this.anchorEventName,
  });

  /// `special`, `sunrise`, `vriddhi_first`, `ksaya_next_day`,
  /// `ksaya_masa_boundary`, `noon_based`, `midnight_based` or `anchor`.
  final String reason;
  final String? matchedDate;
  final int offsetDays;
  final int? targetTithiNumber;
  final DateTime? tithiStart;
  final DateTime? tithiEnd;

  /// Tithi at the rule time for noon/midnight-based events.
  final TithiInfo? ruleTimeTithi;

  /// Previous, matched and next day.
  final List<EventMatchTraceDay> days;

  /// For `anchor`: the anchor event's day and display name.
  final String? anchorDate;
  final String? anchorEventName;
}
