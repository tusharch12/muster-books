import 'package:intl/intl.dart';

final DateFormat _dateKeyFormat = DateFormat('yyyy-MM-dd');
final DateFormat _docIdFormat = DateFormat('yyyyMMdd');

/// Strips time so a date can be compared and keyed safely.
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Canonical day key, `2026-10-07`. Used for querying a single day.
String dateKeyOf(DateTime d) => _dateKeyFormat.format(d);

DateTime dateFromKey(String key) => _dateKeyFormat.parse(key);

/// The day half of an attendance document id, `20261007`.
String compactDateOf(DateTime d) => _docIdFormat.format(d);

/// One payroll cycle: an inclusive date range plus the key it is filed under.
class AttendanceCycle {
  const AttendanceCycle({
    required this.start,
    required this.end,
    required this.key,
  });

  /// First day of the cycle, inclusive.
  final DateTime start;

  /// Last day of the cycle, inclusive.
  final DateTime end;

  /// `2026-10`. For a 26th-to-25th cycle this is the month the cycle *ends*
  /// in, which is the month staff think of themselves as being paid for.
  final String key;

  /// Calendar days in the cycle, inclusive of both ends.
  int get dayCount => end.difference(start).inDays + 1;

  bool contains(DateTime date) {
    final d = dateOnly(date);
    return !d.isBefore(start) && !d.isAfter(end);
  }

  /// Every calendar date in the cycle, in order.
  List<DateTime> get days => List.generate(
        dayCount,
        (i) => DateTime(start.year, start.month, start.day + i),
      );

  /// Calendar days of this cycle that fall inside [from]..[to], where either
  /// bound may be null for "open". This is how a mid-cycle joiner or leaver
  /// gets pro-rated: it yields their eligible day count with no special case.
  int eligibleDays({DateTime? from, DateTime? to}) {
    final lower = from == null || dateOnly(from).isBefore(start)
        ? start
        : dateOnly(from);
    final upper =
        to == null || dateOnly(to).isAfter(end) ? end : dateOnly(to);
    if (upper.isBefore(lower)) return 0;
    return upper.difference(lower).inDays + 1;
  }

  @override
  String toString() =>
      'AttendanceCycle($key, ${dateKeyOf(start)}..${dateKeyOf(end)})';
}

/// Maps any date onto the payroll cycle that contains it.
///
/// With [cycleStartDay] of 1 a cycle is a calendar month. With 26 it runs the
/// 26th of one month to the 25th of the next, which is common for wage
/// payroll, and the cycle is keyed by the month it ends in.
class CycleResolver {
  const CycleResolver({this.cycleStartDay = 1});

  final int cycleStartDay;

  AttendanceCycle cycleFor(DateTime date) {
    final d = dateOnly(date);

    if (cycleStartDay <= 1) {
      final start = DateTime(d.year, d.month, 1);
      final end = DateTime(d.year, d.month + 1, 0);
      return AttendanceCycle(
        start: start,
        end: end,
        key: DateFormat('yyyy-MM').format(start),
      );
    }

    // On or after the start day, the cycle began this month and ends next.
    // Before it, the cycle began last month and ends this one.
    final start = d.day >= cycleStartDay
        ? DateTime(d.year, d.month, cycleStartDay)
        : DateTime(d.year, d.month - 1, cycleStartDay);
    final end = DateTime(start.year, start.month + 1, cycleStartDay - 1);
    return AttendanceCycle(
      start: start,
      end: end,
      key: DateFormat('yyyy-MM').format(end),
    );
  }

  String cycleKeyFor(DateTime date) => cycleFor(date).key;
}
