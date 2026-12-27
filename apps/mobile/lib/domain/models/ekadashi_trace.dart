import 'panchanga_day.dart';

/// One solar day of an Ekadashi decision: what tithi stood at arunodaya and
/// at sunrise - the two instants every Ekadashi rule is judged by.
class EkadashiTraceDay {
  const EkadashiTraceDay({
    required this.date,
    required this.arunodaya,
    required this.sunrise,
    required this.tithiAtArunodaya,
    required this.tithiAtSunrise,
  });

  /// yyyy-MM-dd.
  final String date;
  final DateTime arunodaya;
  final DateTime sunrise;
  final TithiInfo tithiAtArunodaya;
  final TithiInfo tithiAtSunrise;
}

/// The raw facts behind an Ekadashi fast-day decision, so the UI can show
/// the reasoning instead of only the rule's name.
class EkadashiTrace {
  const EkadashiTrace({
    required this.targetNumber,
    required this.ekadashiStart,
    required this.ekadashiEnd,
    required this.dvadashiStart,
    required this.dvadashiEnd,
    required this.days,
  });

  /// 11 (Gaura Ekadashi) or 26 (Krishna Ekadashi).
  final int targetNumber;
  final DateTime? ekadashiStart;
  final DateTime? ekadashiEnd;
  final DateTime? dvadashiStart;
  final DateTime? dvadashiEnd;

  /// From the solar day in which Ekadashi began through the parana day.
  final List<EkadashiTraceDay> days;
}
