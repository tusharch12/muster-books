import 'package:flutter_app/src/core/attendance_cycle.dart';
import 'package:flutter_app/src/core/enums.dart';
import 'package:flutter_app/src/models/attendance_entry.dart';
import 'package:flutter_app/src/models/business_settings.dart';
import 'package:flutter_app/src/models/payroll_result.dart';
import 'package:flutter_app/src/models/wage.dart';
import 'package:flutter_app/src/models/worker.dart';
import 'package:flutter_app/src/payroll/payroll_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the non-calendar salary divisors actually pay today.
///
/// BUG (known, see README "Payroll policy"): monthly pay is
/// `salary * (employedDays - lopDays) / divisor`. Eligibility is counted in
/// **calendar** days while the divisor is a smaller number, so every divisor
/// except [SalaryDivisor.calendar] multiplies the worker's salary by a flat
/// `cycleDays / divisor` factor.
///
/// These tests PIN the current, wrong numbers rather than assert the right
/// ones, so the suite stays green and still fails loudly the day somebody
/// changes the arithmetic. Every expectation below carries the figure the
/// calculator produces today *and* the figure a correct implementation would
/// produce, so whoever fixes this does not have to re-derive them.
///
/// Nothing here is a regression if it fails: a failure means the divisor
/// arithmetic moved, and this file is the record of what it moved from.
///
/// October 2026: 31 days, starts Thursday, Sundays on 4/11/18/25 (4 of them),
/// so `workingDays` with no holidays is 27.
/// February 2026: 28 days, starts Sunday, 4 Sundays, so `workingDays` is 24.
final _oct = CycleResolver().cycleFor(DateTime(2026, 10, 15));
final _feb = CycleResolver().cycleFor(DateTime(2026, 2, 15));

final _hired = DateTime(2020, 1, 1);

Worker _worker({DateTime? joiningDate}) => Worker(
      id: 'w1',
      name: 'Ramesh',
      wageType: WageType.monthly,
      joiningDate: joiningDate ?? _hired,
    );

Wage _salary(double amount) => Wage(
      id: 'wage1',
      wageType: WageType.monthly,
      amount: amount,
      effectiveFrom: _hired,
    );

AttendanceEntry _entry(DateTime date, AttendanceStatus status, String key) =>
    AttendanceEntry(
      workerId: 'w1',
      date: date,
      cycleKey: key,
      status: status,
      markedBy: 'owner',
      markedAt: date,
    );

/// Every day of [cycle] the worker was employed for, marked [status], with
/// Sundays marked [AttendanceStatus.weeklyOff] when [weeklyOff] is set. That
/// is what "fully present" looks like on a real muster: nobody marks Sunday
/// as a day worked.
List<AttendanceEntry> _fullAttendance(
  AttendanceCycle cycle, {
  bool weeklyOff = false,
  Set<int> absentOnDays = const {},
  DateTime? from,
}) {
  const offPolicy = BusinessSettings();
  return [
    for (final d in cycle.days)
      if (from == null || !d.isBefore(dateOnly(from)))
        _entry(
          d,
          absentOnDays.contains(d.day)
              ? AttendanceStatus.absent
              : (weeklyOff && offPolicy.isWeeklyOff(d)
                  ? AttendanceStatus.weeklyOff
                  : AttendanceStatus.present),
          cycle.key,
        ),
  ];
}

PayrollResult _run({
  required SalaryDivisor divisor,
  required double salary,
  required AttendanceCycle cycle,
  bool weeklyOff = false,
  Set<int> absentOnDays = const {},
  DateTime? joiningDate,
  double otHours = 0,
}) {
  final worker = _worker(joiningDate: joiningDate);
  var entries = _fullAttendance(
    cycle,
    weeklyOff: weeklyOff,
    absentOnDays: absentOnDays,
    from: joiningDate,
  );
  if (otHours != 0) {
    entries = [
      for (final e in entries)
        AttendanceEntry(
          workerId: e.workerId,
          date: e.date,
          cycleKey: e.cycleKey,
          status: e.status,
          otHours: e.date.day == 2 ? otHours : 0,
          markedBy: e.markedBy,
          markedAt: e.markedAt,
        ),
    ];
  }
  return PayrollCalculator(settings: BusinessSettings(salaryDivisor: divisor))
      .compute(
    worker: worker,
    wages: [_salary(salary)],
    entries: entries,
    cycle: cycle,
    holidays: const [],
  );
}

void main() {
  group('fixed26 at full attendance', () {
    test('a fully-present 31-day month pays 31000 on a 26000 salary', () {
      final r = _run(
        divisor: SalaryDivisor.fixed26,
        salary: 26000,
        cycle: _oct,
      );

      // By hand: 26000 * 31 payable days / 26 = 31000.00.
      // Correct would be 26000.00. The worker is overpaid by 5000.00,
      // which is +19.2308% (31/26 = 1.192307...).
      expect(
        r.basePay,
        31000.0,
        reason: 'BUG: a fully-present monthly worker on fixed26 is paid '
            'Rs 31000 against a stated salary of Rs 26000 - Rs 5000 more '
            '(+19.23%). The business pays an extra 19.23% of payroll every '
            'month it has this divisor selected. Correct value: 26000.00.',
      );
      expect(r.lopDays, 0);
      expect(
        r.eligibleDays,
        31,
        reason: 'this is the mechanism: 31 calendar days of eligibility are '
            'divided by 26, so the ratio is 31/26 instead of 1.0',
      );
      expect(r.perDay, 1000.0, reason: '26000 / 26');
    });

    test('a fully-present 28-day February still overpays, by 7.69%', () {
      final r = _run(
        divisor: SalaryDivisor.fixed26,
        salary: 26000,
        cycle: _feb,
      );

      // 26000 * 28 / 26 = 28000.00. Correct: 26000.00. +2000.00 = +7.6923%.
      expect(
        r.basePay,
        28000.0,
        reason: 'BUG: fixed26 overpays in every month longer than 26 days, so '
            'in practice always. February is the cheapest case at +7.69%; '
            'correct value 26000.00.',
      );
    });
  });

  group('workingDays at full attendance', () {
    test('a fully-present 31-day month pays 31000 on a 27000 salary', () {
      final r = _run(
        divisor: SalaryDivisor.workingDays,
        salary: 27000,
        cycle: _oct,
        weeklyOff: true,
      );

      // October 2026 has 27 working days (31 - 4 Sundays), so the divisor is
      // 27. The four Sundays are marked weeklyOff, which carries zero LOP, so
      // all 31 calendar days still count as payable:
      //   27000 * 31 / 27 = 31000.00.
      // Correct would be 27000.00. Overpaid by 4000.00 = +14.8148% (31/27).
      expect(
        r.basePay,
        31000.0,
        reason: 'BUG: a fully-present monthly worker on workingDays is paid '
            'Rs 31000 against a stated salary of Rs 27000 - Rs 4000 more '
            '(+14.81%). Correct value: 27000.00.',
      );
      expect(r.lopDays, 0);
      expect(
        r.countOf(AttendanceStatus.weeklyOff),
        4,
        reason: 'the four Sundays are excluded from the divisor but still '
            'counted as payable days, which is the whole defect',
      );
      expect(r.perDay, 1000.0, reason: '27000 / 27 working days');
    });

    test('a fully-present 28-day February overpays by 16.67%, the worst case',
        () {
      final r = _run(
        divisor: SalaryDivisor.workingDays,
        salary: 24000,
        cycle: _feb,
        weeklyOff: true,
      );

      // February 2026 starts on a Sunday: 4 Sundays, 24 working days.
      //   24000 * 28 / 24 = 28000.00. Correct: 24000.00. +16.6667%.
      expect(
        r.basePay,
        28000.0,
        reason: 'BUG: the shorter the working month, the worse the overpay - '
            'February on workingDays is +16.67%. Correct value: 24000.00.',
      );
    });
  });

  group('the overpay is a flat factor, not a full-attendance special case',
      () {
    test('five absent days on fixed26 still pay the full salary', () {
      final r = _run(
        divisor: SalaryDivisor.fixed26,
        salary: 26000,
        cycle: _oct,
        absentOnDays: {5, 6, 7, 8, 9},
      );

      // 26000 * (31 - 5) / 26 = 26000.00.
      expect(r.lopDays, 5.0);
      expect(
        r.basePay,
        26000.0,
        reason: 'BUG and this is the sharpest statement of it: a worker who '
            'missed five days is paid the identical full salary a '
            'fully-present worker is owed. On fixed26 the first five absences '
            'of a 31-day month cost the business nothing at all. Correct '
            'value: 26000 * 26/31 = 21806.45.',
      );
    });

    test('the sixth absence on fixed26 is the first one that deducts anything',
        () {
      final r = _run(
        divisor: SalaryDivisor.fixed26,
        salary: 26000,
        cycle: _oct,
        absentOnDays: {5, 6, 7, 8, 9, 10},
      );

      // 26000 * 25 / 26 = 25000.00 - one day's worth docked for six absences.
      expect(r.lopDays, 6.0);
      expect(
        r.basePay,
        25000.0,
        reason: 'BUG: six absences dock one day of pay. Correct value: '
            '26000 * 25/31 = 20967.74.',
      );
    });

    test('four absent days on workingDays also still pay the full salary', () {
      final r = _run(
        divisor: SalaryDivisor.workingDays,
        salary: 27000,
        cycle: _oct,
        weeklyOff: true,
        absentOnDays: {5, 6, 7, 8},
      );

      // 27000 * (31 - 4) / 27 = 27000.00.
      expect(r.lopDays, 4.0);
      expect(
        r.basePay,
        27000.0,
        reason: 'BUG: on workingDays the first four absences of October are '
            'free. Correct value: 27000 * 23/27 = 23000.00.',
      );
    });

    test('a mid-cycle joiner is overpaid by the same 19.23% on fixed26', () {
      final r = _run(
        divisor: SalaryDivisor.fixed26,
        salary: 26000,
        cycle: _oct,
        joiningDate: DateTime(2026, 10, 15),
      );

      // Employed 15..31 Oct = 17 days, all present:
      //   26000 * 17 / 26 = 17000.00.
      // The calendar divisor pro-rates the same person at
      //   26000 * 17 / 31 = 14258.0645.
      // 17000 / 14258.06 = 1.192307... - the same flat 31/26 factor.
      expect(r.eligibleDays, 17);
      expect(
        r.basePay,
        17000.0,
        reason: 'BUG: the overpay is a flat cycleDays/divisor factor applied '
            'to whatever the worker earned, so it scales with eligible days '
            'and is NOT isolated to full attendance. A joiner halfway through '
            'the month is overpaid by the identical 19.23%. Correct value: '
            '14258.06.',
      );
      expect(
        r.basePay / (26000 * 17 / 31),
        closeTo(31 / 26, 1e-12),
        reason: 'the ratio against the correct pro-rata is exactly 31/26 for '
            'any number of eligible days',
      );
    });
  });

  group('fixed30 is broken too, and in the direction that hurts the worker',
      () {
    test('a fully-present 28-day February on fixed30 UNDERPAYS by 6.67%', () {
      final r = _run(
        divisor: SalaryDivisor.fixed30,
        salary: 26000,
        cycle: _feb,
      );

      // 26000 * 28 / 30 = 24266.6667. Correct: 26000.00.
      // The worker is short Rs 1733.33 - and nothing on the payslip explains
      // it, because they were present every single day of the month.
      expect(
        r.basePay,
        closeTo(24266.666666666668, 1e-9),
        reason: 'BUG, and NOT the one the README documents: the open issue '
            'names only fixed26 and workingDays, both of which overpay. '
            'fixed30 has the same calendar-days-over-a-fixed-divisor defect '
            'but in a 28- or 29-day month the factor is less than one, so a '
            'fully-present worker is UNDERPAID - Rs 1733.33 short on a '
            'Rs 26000 salary in February 2026, with nothing on the payslip to '
            'explain it. Correct value: 26000.00.',
      );
    });

    test('the same fixed30 worker is overpaid by 3.33% in a 31-day month', () {
      final r = _run(
        divisor: SalaryDivisor.fixed30,
        salary: 26000,
        cycle: _oct,
      );

      // 26000 * 31 / 30 = 26866.6667. Correct: 26000.00.
      expect(
        r.basePay,
        closeTo(26866.666666666668, 1e-9),
        reason: 'BUG: fixed30 drifts either side of the salary depending on '
            'month length, so the same worker on the same rate is paid a '
            'different amount every month. Correct value: 26000.00.',
      );
    });
  });

  group('what the divisors do to overtime', () {
    test('an inflated per-day rate inflates every overtime hour with it', () {
      final calendar = _run(
        divisor: SalaryDivisor.calendar,
        salary: 26000,
        cycle: _oct,
        otHours: 2,
      );
      final fixed26 = _run(
        divisor: SalaryDivisor.fixed26,
        salary: 26000,
        cycle: _oct,
        otHours: 2,
      );

      // perDay / 8 hours * 1.5 multiplier, per hour.
      expect(calendar.otPay, closeTo(2 * (26000 / 31) / 8 * 1.5, 1e-9));
      expect(
        fixed26.otPay,
        closeTo(375.0, 1e-9),
        reason: 'BUG consequence: overtime is derived from perDay, which is '
            'salary/divisor, so the fixed26 hour costs Rs 187.50 against the '
            'calendar hour at Rs 157.26 - the same +19.23%. Fixing the base '
            'pay without fixing perDay would leave overtime wrong.',
      );
      expect(
        fixed26.otPay / calendar.otPay,
        closeTo(31 / 26, 1e-12),
        reason: 'overtime carries the identical distortion factor',
      );
    });
  });

  group('calendar is the only divisor that honours the stated salary', () {
    test('full attendance equals exactly the salary, and only on calendar',
        () {
      const salary = 26000.0;
      final paid = {
        for (final d in SalaryDivisor.values)
          d: _run(
            divisor: d,
            salary: salary,
            cycle: _oct,
            weeklyOff: d == SalaryDivisor.workingDays,
          ).basePay,
      };

      expect(
        paid[SalaryDivisor.calendar],
        salary,
        reason: 'the one invariant the README claims and the app relies on',
      );
      for (final d in SalaryDivisor.values) {
        if (d == SalaryDivisor.calendar) continue;
        expect(
          paid[d],
          isNot(salary),
          reason: 'BUG: ${d.code} does not pay a fully-present worker their '
              'stated salary (it pays ${paid[d]}). Until the eligibility '
              'count is fixed, Settings must not offer ${d.code} - the label '
              '"${d.label}" reads as a harmless preference.',
        );
      }
    });
  });
}
