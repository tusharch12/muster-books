import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/messaging/attendance_messages.dart';
import 'package:flutter_app/src/models/attendance_entry.dart';
import 'package:flutter_test/flutter_test.dart';

AttendanceEntry _entry(DateTime date, AttendanceStatus status) =>
    AttendanceEntry(
      workerId: 'w1',
      date: date,
      cycleKey: '2026-10',
      status: status,
      markedBy: 'admin',
      markedAt: date,
    );

void main() {
  group('buildDailyStatusMessage', () {
    test('a present mark reads "Present today"', () {
      final msg = buildDailyStatusMessage(
        workerName: 'Ramesh Kumar',
        date: DateTime(2026, 10, 17),
        entry: _entry(DateTime(2026, 10, 17), AttendanceStatus.present),
      );
      expect(msg, 'Ramesh Kumar — 17 Oct 2026: Present today.');
    });

    test('a status renders its full label, never the short code', () {
      final msg = buildDailyStatusMessage(
        workerName: 'Ramesh Kumar',
        date: DateTime(2026, 10, 17),
        entry: _entry(DateTime(2026, 10, 17), AttendanceStatus.halfDay),
      );
      expect(msg, contains('Half day today.'));
      expect(msg, isNot(contains('HD')));
    });

    test('weekly off and holiday also use the full label', () {
      expect(
        buildDailyStatusMessage(
          workerName: 'R',
          date: DateTime(2026, 10, 17),
          entry: _entry(DateTime(2026, 10, 17), AttendanceStatus.weeklyOff),
        ),
        contains('Weekly off today.'),
      );
      expect(
        buildDailyStatusMessage(
          workerName: 'R',
          date: DateTime(2026, 10, 17),
          entry: _entry(DateTime(2026, 10, 17), AttendanceStatus.holiday),
        ),
        contains('Holiday today.'),
      );
    });

    test('a missing entry is "Not marked yet", never "Absent"', () {
      final msg = buildDailyStatusMessage(
        workerName: 'Ramesh Kumar',
        date: DateTime(2026, 10, 17),
        entry: null,
      );
      expect(msg, 'Ramesh Kumar — 17 Oct 2026: Not marked yet.');
      expect(msg, isNot(contains('Absent')));
    });

    test('a real absent mark does say Absent - only a missing one may not',
        () {
      final msg = buildDailyStatusMessage(
        workerName: 'Ramesh Kumar',
        date: DateTime(2026, 10, 17),
        entry: _entry(DateTime(2026, 10, 17), AttendanceStatus.absent),
      );
      expect(msg, contains('Absent today.'));
    });
  });

  group('buildMonthlyAttendanceMessage', () {
    test('a worker present every day of the range collapses to one run', () {
      final days = List.generate(
        17,
        (i) => (
          DateTime(2026, 10, 1 + i),
          _entry(DateTime(2026, 10, 1 + i), AttendanceStatus.present),
        ),
      );
      final msg = buildMonthlyAttendanceMessage(
        businessName: 'Sharma Hardware',
        workerName: 'Ramesh Kumar',
        cycleLabel: 'Oct 2026',
        cycleStart: DateTime(2026, 10, 1),
        rangeEnd: DateTime(2026, 10, 17),
        days: days,
      );
      expect(msg, contains('1–17 Oct: Present (17 days)'));
      expect(msg, contains('Total: 17 Present.'));
      // Exactly one run line, not 17 separate lines.
      expect(msg.split('\n').where((l) => l.contains('Present')).length, 2);
    });

    test('the doc\'s own mixed-status worked example (totals in true '
        'first-appearance order, not the doc\'s own slightly-out-of-order '
        'worked total line - see final report)', () {
      final entries = <AttendanceStatus?>[
        ...List.filled(8, AttendanceStatus.present), // 1-8 Oct
        AttendanceStatus.weeklyOff, // 9 Oct
        ...List.filled(5, AttendanceStatus.present), // 10-14 Oct
        AttendanceStatus.absent, // 15 Oct
        null, // 16 Oct - not marked
        AttendanceStatus.present, // 17 Oct
      ];
      final days = List.generate(entries.length, (i) {
        final date = DateTime(2026, 10, 1 + i);
        final status = entries[i];
        return (date, status == null ? null : _entry(date, status));
      });

      final msg = buildMonthlyAttendanceMessage(
        businessName: 'Sharma Hardware',
        workerName: 'Ramesh Kumar',
        cycleLabel: 'Oct 2026',
        cycleStart: DateTime(2026, 10, 1),
        rangeEnd: DateTime(2026, 10, 17),
        days: days,
      );

      expect(
        msg,
        'Hazri Khata — Sharma Hardware\n'
        'Ramesh Kumar — Attendance, Oct 2026 (1–17 Oct)\n'
        '\n'
        '1–8 Oct: Present (8 days)\n'
        '9 Oct: Weekly off\n'
        '10–14 Oct: Present (5 days)\n'
        '15 Oct: Absent\n'
        '16 Oct: Not marked yet\n'
        '17 Oct: Present\n'
        '\n'
        'Total: 14 Present, 1 Weekly off, 1 Absent, 1 not marked.',
      );
    });

    test('a single day on its own gets no "(N days)" count', () {
      final msg = buildMonthlyAttendanceMessage(
        businessName: 'Biz',
        workerName: 'W',
        cycleLabel: 'Oct 2026',
        cycleStart: DateTime(2026, 10, 1),
        rangeEnd: DateTime(2026, 10, 1),
        days: [(DateTime(2026, 10, 1), _entry(DateTime(2026, 10, 1), AttendanceStatus.present))],
      );
      expect(msg, contains('1 Oct: Present\n'));
      expect(msg, isNot(contains('days)')));
    });

    test('zero days in range produces an empty-but-valid totals line', () {
      final msg = buildMonthlyAttendanceMessage(
        businessName: 'Biz',
        workerName: 'W',
        cycleLabel: 'Oct 2026',
        cycleStart: DateTime(2026, 10, 1),
        rangeEnd: DateTime(2026, 10, 1),
        days: const [],
      );
      expect(msg, contains('Total: .'));
    });

    test('a run of entirely unmarked days reads "not marked" in the totals, '
        'lowercase, never "Absent"', () {
      final days = [
        (DateTime(2026, 10, 1), null),
        (DateTime(2026, 10, 2), null),
      ];
      final msg = buildMonthlyAttendanceMessage(
        businessName: 'Biz',
        workerName: 'W',
        cycleLabel: 'Oct 2026',
        cycleStart: DateTime(2026, 10, 1),
        rangeEnd: DateTime(2026, 10, 2),
        days: days,
      );
      expect(msg, contains('1–2 Oct: Not marked yet (2 days)'));
      expect(msg, contains('Total: 2 not marked.'));
      expect(msg, isNot(contains('Absent')));
    });
  });
}
