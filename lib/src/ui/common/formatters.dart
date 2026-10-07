import 'package:intl/intl.dart';

import '../../core/attendance_cycle.dart';

/// All user-visible formatting lives here so the whole app speaks one dialect.
abstract final class Fmt {
  static final DateFormat dayFull = DateFormat('EEE, d MMM yyyy');
  static final DateFormat dayShort = DateFormat('d MMM');
  static final DateFormat dayMedium = DateFormat('d MMM yyyy');
  static final DateFormat monthYear = DateFormat('MMMM yyyy');
  static final DateFormat weekdayLetter = DateFormat('E');
  static final DateFormat timeOfDay = DateFormat('d MMM, h:mm a');

  /// `₹18,000` - Indian grouping, no paise. Owners read lakhs, not cents.
  static String money(num value, String symbol) {
    final f = NumberFormat.currency(
      locale: 'en_IN',
      symbol: symbol,
      decimalDigits: 0,
    );
    return f.format(value);
  }

  /// Same, but keeps paise when the number genuinely has them.
  static String moneyExact(num value, String symbol) {
    final hasPaise = (value * 100).round() % 100 != 0;
    return NumberFormat.currency(
      locale: 'en_IN',
      symbol: symbol,
      decimalDigits: hasPaise ? 2 : 0,
    ).format(value);
  }

  /// `1`, `1.5`, `0.5` - day counts without trailing zeroes.
  static String days(num value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toStringAsFixed(1);
  }

  static String hours(num value) => '${days(value)} h';

  /// `26 Sep - 25 Oct 2026`
  static String cycleRange(AttendanceCycle cycle) {
    final sameYear = cycle.start.year == cycle.end.year;
    final left = sameYear ? dayShort.format(cycle.start) : dayMedium.format(cycle.start);
    return '$left - ${dayMedium.format(cycle.end)}';
  }

  /// `October 2026` from a `2026-10` cycle key.
  static String cycleLabel(String cycleKey) {
    final parts = cycleKey.split('-');
    if (parts.length != 2) return cycleKey;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    if (year == null || month == null) return cycleKey;
    return monthYear.format(DateTime(year, month));
  }

  /// "Today" / "Yesterday" / the date, for headers.
  static String relativeDay(DateTime date, {DateTime? now}) {
    final today = dateOnly(now ?? DateTime.now());
    final d = dateOnly(date);
    final diff = d.difference(today).inDays;
    return switch (diff) {
      0 => 'Today',
      -1 => 'Yesterday',
      1 => 'Tomorrow',
      _ => dayFull.format(d),
    };
  }

  static String weekdayName(int weekday) =>
      DateFormat('EEEE').format(DateTime(2024, 1, weekday));
}
