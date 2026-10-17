import 'package:intl/intl.dart';

/// Formatting helpers shared by every message builder in this directory.
///
/// Deliberately a second copy of the few `Fmt` helpers
/// (`lib/src/ui/common/formatters.dart`) that a WhatsApp message actually
/// needs, not an import of it. `Fmt` lives in `ui/` and this directory must
/// stay importable with no Flutter widget and no UI dependency behind it -
/// the whole point of a pure message builder is that it is unit-testable
/// with hand-built fixtures, no `WidgetTester`. Keeping the few rupee/day/
/// percent rules in sync by eye across two small files is a far smaller cost
/// than letting a pure-text layer depend on the widget tree.
abstract final class MsgFmt {
  static const String rupee = '₹';

  /// `d MMM yyyy` - "17 Oct 2026". Used wherever a message needs the full,
  /// unambiguous date a worker or customer can't misread.
  static final DateFormat _dayFull = DateFormat('d MMM yyyy');

  /// `d MMM` - "17 Oct", for a date inside a range that already carries its
  /// own year once.
  static final DateFormat _dayShort = DateFormat('d MMM');
  static final DateFormat _monthAbbrev = DateFormat('MMM');

  static String dayFull(DateTime d) => _dayFull.format(d);

  static String daySansYear(DateTime d) => _dayShort.format(d);

  /// `₹18,000` - Indian digit grouping, no paise. Matches `Fmt.money` so a
  /// message and the screen it was composed from never disagree on a whole-
  /// rupee figure.
  static String money(num value) => NumberFormat.currency(
        locale: 'en_IN',
        symbol: rupee,
        decimalDigits: 0,
      ).format(value);

  /// Same, but keeps paise when the value genuinely has them - matches
  /// `Fmt.moneyExact`, used for per-unit rates (a wage's per-day rate, a
  /// bill line's rate) where a rounded-off rate could misstate what was
  /// actually agreed.
  static String moneyExact(num value) {
    final hasPaise = (value * 100).round() % 100 != 0;
    return NumberFormat.currency(
      locale: 'en_IN',
      symbol: rupee,
      decimalDigits: hasPaise ? 2 : 0,
    ).format(value);
  }

  /// `1`, `1.5`, `0.5` - day counts with no trailing zero. Matches `Fmt.days`.
  static String days(num value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toStringAsFixed(1);
  }

  static String hours(num value) => '${days(value)} h';

  /// `18` for a whole rate, `18.5` for a fractional one. Matches the private
  /// `_fmtPercent` in `bill_detail_screen.dart`.
  static String percent(num value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toStringAsFixed(1);

  /// `1–17 Oct` within one month/year, `26 Sep – 17 Oct` across a month
  /// boundary, `26 Sep 2026 – 17 Oct 2027` across a year boundary - the
  /// en dash matches the one already used by `docs/messaging-requirements.md`'s
  /// own examples and by `Fmt.cycleRange`.
  static String dateRange(DateTime start, DateTime end) {
    if (start.year == end.year && start.month == end.month) {
      return '${start.day}–${end.day} ${_monthAbbrev.format(end)}';
    }
    if (start.year == end.year) {
      return '${daySansYear(start)} – ${daySansYear(end)}';
    }
    return '${dayFull(start)} – ${dayFull(end)}';
  }
}
