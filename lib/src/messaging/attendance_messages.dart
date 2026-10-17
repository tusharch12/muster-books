import '../models/attendance_entry.dart';
import 'message_formatting.dart';

/// The text for "Send today's status" (`docs/messaging-requirements.md` §2.1).
///
/// [entry] is `null` for "no `AttendanceEntry` exists for this worker on
/// this day" - the same condition the muster roll already renders as `--`
/// and the two payroll calculators already treat as "not counted," never as
/// [AttendanceStatus.absent] (see `AttendanceEntry`'s class doc comment).
/// That rule is not re-derived here; it is just read straight through: a
/// `null` entry always produces "Not marked yet," and nothing else in this
/// function may special-case a status code to mean the same thing.
///
/// Every marked status renders as `{AttendanceStatus.label} today.` - the
/// worker-facing label, never the muster roll's short code (`HD`, `WO`).
/// §2.1's own illustrative quotes ("Present today." vs. "Half day.") are not
/// internally consistent about whether "today" is appended, so this picks
/// the one rule that reads naturally for every status in the enum and
/// applies it uniformly, rather than special-casing which status gets the
/// word "today" - see the acceptance criteria's own "(or the equivalent
/// phrasing)" hedge on this exact point.
String buildDailyStatusMessage({
  required String workerName,
  required DateTime date,
  required AttendanceEntry? entry,
}) {
  final dateStr = MsgFmt.dayFull(date);
  final statusText =
      entry == null ? 'Not marked yet.' : '${entry.status.label} today.';
  return '$workerName — $dateStr: $statusText';
}

/// One grouped run of identical consecutive days inside a
/// [buildMonthlyAttendanceMessage] report - exposed only so a caller (or a
/// test) can inspect the grouping independently of the final text if it
/// ever needs to; the message builder below is the only thing that has to
/// run today.
class AttendanceRun {
  const AttendanceRun({
    required this.start,
    required this.end,
    required this.label,
  });

  final DateTime start;
  final DateTime end;

  /// The status's worker-facing label, or `'Not marked yet'` for a run of
  /// missing entries - see [buildMonthlyAttendanceMessage]'s doc comment for
  /// why that string, and not [AttendanceStatus], is what grouping keys on.
  final String label;

  int get dayCount => end.difference(start).inDays + 1;
}

/// The text for "Send this month's attendance" (`docs/messaging-requirements.md`
/// §2.2) - the whole reported range, grouped by run of identical consecutive
/// status, never a running tally.
///
/// [days] must already be the exact set of calendar days to report, in
/// order, with no gaps - the cycle's start date up to today or the cycle's
/// end date, whichever is earlier (§2.2's locked default). Which days that
/// is, and fetching each day's [AttendanceEntry], is deliberately the
/// caller's job: this function only turns an already-resolved list into
/// text, so it stays testable with a hand-built list and never has an
/// opinion on `markableWorkersProvider`/`cycleEntriesProvider` or which
/// cycle is "current."
///
/// [cycleLabel] (e.g. `"Oct 2026"`) is also supplied by the caller rather
/// than derived from [days] - deriving a month name from a date is exactly
/// the kind of guess that goes quietly wrong the one time a cycle spans a
/// month boundary (a 26th-to-25th cycle reported before the 1st), and the
/// caller already has the cycle's own key/label on screen with no guessing
/// required.
///
/// A missing day - `entry == null` - is its own run with label
/// `'Not marked yet'`, grouped exactly like any real status and never
/// folded into, or mislabelled as, [AttendanceStatus.absent]. This is the
/// same invariant [buildDailyStatusMessage] enforces, applied day by day
/// across the whole range rather than to a single day.
String buildMonthlyAttendanceMessage({
  required String businessName,
  required String workerName,
  required String cycleLabel,
  required DateTime cycleStart,
  required DateTime rangeEnd,
  required List<(DateTime date, AttendanceEntry? entry)> days,
}) {
  final sorted = [...days]..sort((a, b) => a.$1.compareTo(b.$1));

  final runs = <AttendanceRun>[];
  // Preserves first-appearance order for the totals line below without a
  // second pass over `runs` - a `LinkedHashMap`-backed `Map` already keeps
  // insertion order in Dart, so summing into it as runs are built is enough.
  final totals = <String, int>{};

  String labelFor((DateTime, AttendanceEntry?) day) =>
      day.$2 == null ? 'Not marked yet' : day.$2!.status.label;

  for (final day in sorted) {
    final label = labelFor(day);
    totals.update(label, (v) => v + 1, ifAbsent: () => 1);

    if (runs.isNotEmpty && runs.last.label == label) {
      runs[runs.length - 1] = AttendanceRun(
        start: runs.last.start,
        end: day.$1,
        label: label,
      );
    } else {
      runs.add(AttendanceRun(start: day.$1, end: day.$1, label: label));
    }
  }

  final lines = <String>[
    'Hazri Khata — $businessName',
    '$workerName — Attendance, $cycleLabel '
        '(${MsgFmt.dateRange(cycleStart, rangeEnd)})',
    '',
    for (final run in runs)
      run.dayCount == 1
          ? '${MsgFmt.daySansYear(run.start)}: ${run.label}'
          : '${MsgFmt.dateRange(run.start, run.end)}: ${run.label} '
              '(${run.dayCount} days)',
    '',
    'Total: ${_totalsLine(totals)}',
  ];
  return lines.join('\n');
}

/// `14 Present, 1 Weekly off, 1 Absent, 1 not marked.` - every status that
/// actually appears, in the order it first appeared, "not marked" kept
/// lowercase (it is a synthetic bucket for a missing record, not a real
/// [AttendanceStatus] with its own capitalised label) while every real
/// status keeps [AttendanceStatus.label]'s own capitalisation verbatim.
///
/// §2.2's own worked example lists these in a slightly different order
/// ("14 Present, 1 Absent, 1 Weekly off, 1 not marked") even though its own
/// days show Weekly off (day 9) occurring before Absent (day 15) - that
/// example is not true first-appearance order, and this function does not
/// reproduce that inconsistency; see this feature's final report.
String _totalsLine(Map<String, int> totals) {
  final parts = totals.entries.map((e) {
    final label = e.key == 'Not marked yet' ? 'not marked' : e.key;
    return '${e.value} $label';
  });
  return '${parts.join(', ')}.';
}
